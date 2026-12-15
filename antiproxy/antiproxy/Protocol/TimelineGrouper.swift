import Foundation

/// 对话流时间轴展示条目（突出用户气泡与 AI 回复，折叠连续中间工具过程步骤）
nonisolated enum TimelineDisplayItem: Identifiable, Equatable, Sendable {
    case userMessage(step: ConversationStep)
    case assistantReply(step: ConversationStep)
    case taskBoundaryCard(step: ConversationStep, info: TaskBoundaryInfo)
    case subagentCard(step: ConversationStep, calls: [SubagentInvocationItem])
    case askQuestionCard(step: ConversationStep, questions: [AskQuestionEntryInfo])
    case approvalCard(step: ConversationStep, interaction: PendingInteractionInfo)
    case processGroup(ProcessGroupData)

    nonisolated struct ProcessGroupData: Equatable, Sendable {
        let groupId: String
        let steps: [ConversationStep]
        let isRunning: Bool
        let hasError: Bool
        let summaryTitle: String
        let statsText: String
    }

    var id: String { itemKey }

    var itemKey: String {
        switch self {
        case .userMessage(let step):
            if step.isOptimistic && !step.clientMessageId.isEmpty {
                return "opt_\(step.clientMessageId)"
            }
            return "user_\(step.stepIndex)"
        case .assistantReply(let step):
            return "reply_\(step.stepIndex)"
        case .taskBoundaryCard(let step, _):
            return "tb_\(step.stepIndex)"
        case .subagentCard(let step, _):
            return "subagent_\(step.stepIndex)"
        case .askQuestionCard(let step, _):
            return "ask_\(step.stepIndex)"
        case .approvalCard(let step, _):
            return "wait_\(step.stepIndex)"
        case .processGroup(let group):
            return group.groupId
        }
    }
}

nonisolated enum TimelineGrouper {
    private static let readOrSearchTools: Set<String> = [
        "read_file", "view_file", "grep_search", "find_by_name", "list_dir", "search_web", "view_file_outline"
    ]

    static func groupSteps(_ steps: [ConversationStep]) -> [TimelineDisplayItem] {
        var out: [TimelineDisplayItem] = []
        var processBuffer: [ConversationStep] = []

        func flushProcessBuffer() {
            guard !processBuffer.isEmpty else { return }
            let snapshot = processBuffer
            processBuffer.removeAll(keepingCapacity: true)
            out.append(.processGroup(buildProcessGroup(snapshot)))
        }

        for step in steps {
            let isWaiting = step.status == CortexStepStatus.waiting && step.pendingInteraction != nil
            if step.kind == .checklistUpdate || step.kind == .focusUpdate {
                if isWaiting, let pending = step.pendingInteraction {
                    flushProcessBuffer()
                    out.append(.approvalCard(step: step, interaction: pending))
                } else if !step.errorMessage.isEmpty {
                    processBuffer.append(step)
                }
                continue
            }

            if step.genericHidden && !isWaiting && step.errorMessage.isEmpty {
                continue
            }

            if step.kind == .userInput {
                flushProcessBuffer()
                out.append(.userMessage(step: step))
            } else if isWaiting, let pending = step.pendingInteraction {
                flushProcessBuffer()
                if pending.kind == .askQuestion && !pending.askQuestions.isEmpty {
                    out.append(.askQuestionCard(step: step, questions: pending.askQuestions))
                } else {
                    out.append(.approvalCard(step: step, interaction: pending))
                }
            } else if step.kind == .askQuestion && !step.askQuestions.isEmpty {
                flushProcessBuffer()
                out.append(.askQuestionCard(step: step, questions: step.askQuestions))
            } else if step.kind == .taskBoundary, let tb = step.taskBoundary {
                flushProcessBuffer()
                out.append(.taskBoundaryCard(step: step, info: tb))
            } else if step.kind == .subagentCall && !step.subagentCalls.isEmpty {
                flushProcessBuffer()
                out.append(.subagentCard(step: step, calls: step.subagentCalls))
            } else if step.kind == .plannerResponse {
                let hasBody = !step.responseText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                let generating = step.status == CortexStepStatus.generating || step.status == CortexStepStatus.running
                if hasBody || generating {
                    flushProcessBuffer()
                    out.append(.assistantReply(step: step))
                } else {
                    processBuffer.append(step)
                }
            } else {
                processBuffer.append(step)
            }
        }

        flushProcessBuffer()
        return out
    }

    private static func buildProcessGroup(_ groupSteps: [ConversationStep]) -> TimelineDisplayItem.ProcessGroupData {
        let firstIdx = groupSteps.first!.stepIndex
        let lastIdx = groupSteps.last!.stepIndex
        let runningStep = groupSteps.last {
            $0.status == CortexStepStatus.running || $0.status == CortexStepStatus.generating
        }
        let isRunning = runningStep != nil
        let hasError = groupSteps.contains { $0.status == CortexStepStatus.error || !$0.errorMessage.isEmpty }

        var cmdCount = 0
        var editCount = 0
        var readOrSearchCount = 0
        var thinkingCount = 0
        var otherCount = 0

        for s in groupSteps {
            switch s.kind {
            case .runCommand:
                cmdCount += 1
            case .codeAction:
                editCount += 1
            case .plannerResponse:
                if !s.thinkingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    thinkingCount += 1
                }
                if !s.toolCallNames.isEmpty {
                    readOrSearchCount += s.toolCallNames.count
                } else if s.thinkingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    otherCount += 1
                }
            default:
                let tool = !s.genericToolName.isEmpty ? s.genericToolName : (s.toolCallNames.first ?? "")
                if readOrSearchTools.contains(tool) ||
                    s.toolSummary.hasPrefix("阅读") ||
                    s.toolSummary.hasPrefix("代码检索") ||
                    s.toolSummary.hasPrefix("浏览目录") ||
                    s.toolSummary.hasPrefix("查找文件") ||
                    s.toolSummary.hasPrefix("网络检索") {
                    readOrSearchCount += 1
                } else {
                    otherCount += 1
                }
            }
        }

        var statsParts: [String] = []
        if thinkingCount > 0 { statsParts.append("思考 \(thinkingCount) 次") }
        if readOrSearchCount > 0 { statsParts.append("查阅 \(readOrSearchCount) 项") }
        if editCount > 0 { statsParts.append("改动 \(editCount) 文件") }
        if cmdCount > 0 { statsParts.append("运行 \(cmdCount) 命令") }
        if otherCount > 0 && statsParts.isEmpty { statsParts.append("\(otherCount) 个步骤") }

        let statsText = statsParts.isEmpty ? "共 \(groupSteps.count) 个步骤" : statsParts.joined(separator: " · ")
        let activeStep = runningStep ?? groupSteps.last!
        let activeLabel = describeCompactStep(activeStep)

        let summaryTitle: String
        if isRunning {
            summaryTitle = activeLabel.isEmpty ? "正在执行 \(groupSteps.count) 个步骤" : "正在执行：\(activeLabel)"
        } else if hasError {
            summaryTitle = "执行遇到异常 · \(statsText)"
        } else {
            summaryTitle = "已完成 \(groupSteps.count) 个执行步骤"
        }

        return TimelineDisplayItem.ProcessGroupData(
            groupId: "proc_\(firstIdx)_\(lastIdx)",
            steps: groupSteps,
            isRunning: isRunning,
            hasError: hasError,
            summaryTitle: summaryTitle,
            statsText: statsText
        )
    }

    static func describeCompactStep(_ step: ConversationStep) -> String {
        if !step.toolSummary.isEmpty { return step.toolSummary }
        switch step.kind {
        case .runCommand:
            if !step.commandLine.isEmpty { return step.commandLine }
            if !step.proposedCommandLine.isEmpty { return step.proposedCommandLine }
            return "终端命令"
        case .codeAction:
            if !step.editTargetUri.isEmpty { return step.editTargetUri }
            if !step.editInstruction.isEmpty { return step.editInstruction }
            return "代码编辑"
        case .plannerResponse:
            if !step.toolCallNames.isEmpty {
                return "调用 \(step.toolCallNames.joined(separator: ", "))"
            }
            return "深度思考"
        default:
            if !step.genericTitle.isEmpty { return step.genericTitle }
            if !step.toolAction.isEmpty { return step.toolAction }
            if !step.genericToolName.isEmpty { return step.genericToolName }
            return "步骤 #\(step.stepIndex + 1)"
        }
    }
}
