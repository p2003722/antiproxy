import Foundation

/// 会话摘要与活跃轨迹状态归并器（含任务进度清单、聚焦标题、上下文与后台任务）
nonisolated final class ConversationStore {
    private var summaryMap: [String: ConversationSummary] = [:]
    private var stepMap: [Int: ConversationStep] = [:]

    private(set) var activeCascadeId: String = ""
    private(set) var trajectoryId: String = ""
    private(set) var runStatus: Int = CascadeRunStatus.unspecified
    private(set) var totalLength: Int = 0
    private(set) var pageStart: Int = 0
    private(set) var pageEnd: Int = 0

    private(set) var contextWindowUsage: ContextWindowUsageInfo? = nil
    private(set) var executionStatus: ExecutionStatusInfo? = nil
    private(set) var backgroundTasks: [BackgroundTaskInfo] = []
    private(set) var turns: [TurnHeaderInfo] = []
    private(set) var turnsTotalLength: Int = 0
    private(set) var latestObservedModelConfig: ObservedModelConfig? = nil

    func clearAll() {
        summaryMap.removeAll()
        resetActiveSession("")
    }

    func resetActiveSession(_ cascadeId: String) {
        activeCascadeId = cascadeId
        trajectoryId = ""
        runStatus = CascadeRunStatus.unspecified
        totalLength = 0
        pageStart = 0
        pageEnd = 0
        contextWindowUsage = nil
        executionStatus = nil
        backgroundTasks = []
        turns = []
        turnsTotalLength = 0
        latestObservedModelConfig = nil
        stepMap.removeAll()
    }

    @discardableResult
    func applySummariesUpdate(
        updates: [ConversationSummary],
        deletes: [String]
    ) -> [ConversationSummary] {
        for item in updates {
            summaryMap[item.cascadeId] = item
        }
        for delId in deletes {
            summaryMap.removeValue(forKey: delId)
        }
        return getSortedSummaries()
    }

    func getRawSummaryCount() -> Int {
        summaryMap.count
    }

    func findRawSummary(_ cascadeId: String) -> ConversationSummary? {
        summaryMap[cascadeId]
    }

    func getSortedSummaries() -> [ConversationSummary] {
        summaryMap.values
            .filter { $0.isVisibleTopLevel }
            .sorted { a, b in
                if a.lastModifiedSec != b.lastModifiedSec {
                    return a.lastModifiedSec > b.lastModifiedSec
                }
                return a.createdSec > b.createdSec
            }
    }

    func getAllSubagentsByParent() -> [String: [ConversationSummary]] {
        var grouped: [String: [ConversationSummary]] = [:]
        var seenIdsByParent: [String: Set<String>] = [:]
        for item in summaryMap.values {
            guard item.isSubagentOrInternal else { continue }
            let directParent = item.effectiveParentId
            let rootParent = item.rootConversationId.trimmingCharacters(in: .whitespacesAndNewlines)
            var targetParents: [String] = []
            if !directParent.isEmpty { targetParents.append(directParent) }
            if !rootParent.isEmpty && rootParent != directParent { targetParents.append(rootParent) }

            for parentId in targetParents {
                if seenIdsByParent[parentId, default: []].insert(item.cascadeId).inserted {
                    grouped[parentId, default: []].append(item)
                }
            }
        }
        for key in grouped.keys {
            grouped[key]?.sort { a, b in
                if a.isWorking != b.isWorking {
                    return a.isWorking
                }
                if a.lastModifiedSec != b.lastModifiedSec {
                    return a.lastModifiedSec > b.lastModifiedSec
                }
                return a.createdSec > b.createdSec
            }
        }
        return grouped
    }

    func applyAgentStateUpdate(_ update: AgentStateUpdateData) {
        if !update.conversationId.isEmpty &&
            !activeCascadeId.isEmpty &&
            update.conversationId != activeCascadeId {
            return
        }

        if !update.trajectoryId.isEmpty {
            trajectoryId = update.trajectoryId
        }
        if update.status > 0 {
            runStatus = update.status
        } else if update.fullyIdle {
            runStatus = CascadeRunStatus.idle
        }

        if let cw = update.contextWindowUsage { contextWindowUsage = cw }
        if let es = update.executionStatus { executionStatus = es }
        if let bt = update.backgroundTasks { backgroundTasks = bt }
        if let t = update.turns { turns = t }
        if update.turnsTotalLength > 0 {
            turnsTotalLength = update.turnsTotalLength
        }

        if let obsFromUpdate = update.observedModelConfig, obsFromUpdate.hasAnySignal {
            if let prev = latestObservedModelConfig,
               prev.planModelEnum > 0,
               prev.planModelEnum != prev.executionModelEnum,
               obsFromUpdate.planModelEnum > 0,
               obsFromUpdate.executionModelEnum > 0,
               obsFromUpdate.planModelEnum == obsFromUpdate.executionModelEnum,
               obsFromUpdate.executionModelEnum == prev.executionModelEnum {
                var preserved = obsFromUpdate
                preserved.planModelEnum = prev.planModelEnum
                latestObservedModelConfig = preserved
            } else {
                latestObservedModelConfig = obsFromUpdate
            }
        }

        if let su = update.stepsUpdate {
            if su.totalLength > 0 {
                totalLength = su.totalLength
            }
            if su.hasPageBounds {
                pageStart = su.pageStart
                pageEnd = su.pageEnd
            }
            for step in su.steps {
                stepMap[step.stepIndex] = step
            }
            if let latestStepUserObs = resolveObservedModelFromSteps(), latestStepUserObs.hasAnySignal {
                if latestObservedModelConfig == nil || su.steps.contains(where: { $0.kind == .userInput && ($0.userModelConfig?.hasAnySignal == true) }) {
                    latestObservedModelConfig = latestStepUserObs
                }
            }
        }

        // 使用 waiting_steps 补充或覆盖当前处于 WAITING 的交互详情
        for ws in update.waitingSteps {
            if var existing = stepMap[ws.stepIndex] {
                if let pending = ws.step.pendingInteraction {
                    existing.pendingInteraction = pending
                    if !ws.step.askQuestions.isEmpty {
                        existing.askQuestions = ws.step.askQuestions
                    }
                }
                existing.status = CortexStepStatus.waiting
                stepMap[ws.stepIndex] = existing
            } else {
                stepMap[ws.stepIndex] = ws.step
            }
        }
    }

    func getOrderedSteps() -> [ConversationStep] {
        stepMap.values.sorted { $0.stepIndex < $1.stepIndex }
    }

    /// 计算当前最新一轮对话的起点索引（以最后一条非排队的用户输入为准），避免跨轮回显历史已完成进度
    private func currentTurnStartIndex(_ ordered: [ConversationStep]) -> Int {
        for i in stride(from: ordered.count - 1, through: 0, by: -1) {
            let step = ordered[i]
            if step.kind == .userInput && step.status != CortexStepStatus.queued {
                return i
            }
        }
        for i in stride(from: ordered.count - 1, through: 0, by: -1) {
            if ordered[i].kind == .userInput {
                return i
            }
        }
        return 0
    }

    /// 撤回/回退到指定步骤索引之后，乐观截断本地缓存步骤（仅保留 <= keepUpToIndex 的步骤）
    func truncateAfterStepIndex(_ keepUpToIndex: Int) {
        for key in stepMap.keys where key > keepUpToIndex {
            stepMap.removeValue(forKey: key)
        }
        let nextTotal = max(0, keepUpToIndex + 1)
        if totalLength > nextTotal { totalLength = nextTotal }
        if pageEnd > nextTotal { pageEnd = nextTotal }
        if pageStart > nextTotal { pageStart = nextTotal }
    }

    private func resolveObservedModelFromSteps() -> ObservedModelConfig? {
        let ordered = getOrderedSteps()
        for i in stride(from: ordered.count - 1, through: 0, by: -1) {
            let s = ordered[i]
            if s.kind == .userInput, let ucfg = s.userModelConfig, ucfg.hasAnySignal {
                return ucfg
            }
        }
        for i in stride(from: ordered.count - 1, through: 0, by: -1) {
            let s = ordered[i]
            if s.stepRequestedModelEnum > 0 || s.stepRequestedAliasEnum > 0 || s.stepGeneratorModelEnum > 0 {
                return ObservedModelConfig(
                    requestedModelEnum: s.stepRequestedModelEnum,
                    requestedAliasEnum: s.stepRequestedAliasEnum,
                    generatorModelEnum: s.stepGeneratorModelEnum
                )
            }
        }
        return nil
    }

    func getWaitingInteractions() -> [PendingInteractionInfo] {
        let ordered = getOrderedSteps()
        var out: [PendingInteractionInfo] = []
        for step in ordered {
            if step.status == CortexStepStatus.waiting, let interaction = step.pendingInteraction {
                out.append(interaction)
            }
        }
        return out
    }

    func getLatestChecklist() -> [ChecklistStepItem] {
        let ordered = getOrderedSteps()
        guard !ordered.isEmpty else { return [] }
        let turnStart = currentTurnStartIndex(ordered)
        for i in stride(from: ordered.count - 1, through: turnStart, by: -1) {
            let step = ordered[i]
            if step.kind == .checklistUpdate && !step.checklistItems.isEmpty {
                return step.checklistItems
            }
        }
        return []
    }

    func getLatestFocusText() -> String {
        let ordered = getOrderedSteps()
        guard !ordered.isEmpty else { return "" }
        let turnStart = currentTurnStartIndex(ordered)
        for i in stride(from: ordered.count - 1, through: turnStart, by: -1) {
            let step = ordered[i]
            if step.kind == .focusUpdate && !step.focusText.isEmpty {
                return step.focusText
            }
        }
        return ""
    }

    func getLatestTaskBoundary() -> TaskBoundaryInfo? {
        let ordered = getOrderedSteps()
        guard !ordered.isEmpty else { return nil }
        let turnStart = currentTurnStartIndex(ordered)
        for i in stride(from: ordered.count - 1, through: turnStart, by: -1) {
            let step = ordered[i]
            if step.kind == .taskBoundary, let tb = step.taskBoundary {
                return tb
            }
        }
        return nil
    }
}
