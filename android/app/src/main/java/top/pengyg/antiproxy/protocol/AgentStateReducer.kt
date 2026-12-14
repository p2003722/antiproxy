package top.pengyg.antiproxy.protocol

/**
 * 纯 Kotlin/JVM 会话摘要与活跃轨迹状态归并器（含任务进度清单、聚焦标题、上下文与后台任务）
 */
class ConversationStore {
    private val summaryMap = LinkedHashMap<String, ConversationSummary>()
    private val stepMap = LinkedHashMap<Int, ConversationStep>()

    var activeCascadeId: String = ""
        private set
    var trajectoryId: String = ""
        private set
    var runStatus: Int = CascadeRunStatus.UNSPECIFIED
        private set
    var totalLength: Int = 0
        private set
    var pageStart: Int = 0
        private set
    var pageEnd: Int = 0
        private set

    var contextWindowUsage: ContextWindowUsageInfo? = null
        private set
    var executionStatus: ExecutionStatusInfo? = null
        private set
    var backgroundTasks: List<BackgroundTaskInfo> = emptyList()
        private set
    var turns: List<TurnHeaderInfo> = emptyList()
        private set
    var turnsTotalLength: Int = 0
        private set
    var latestObservedModelConfig: ObservedModelConfig? = null
        private set

    fun clearAll() {
        summaryMap.clear()
        resetActiveSession("")
    }

    fun resetActiveSession(cascadeId: String) {
        activeCascadeId = cascadeId
        trajectoryId = ""
        runStatus = CascadeRunStatus.UNSPECIFIED
        totalLength = 0
        pageStart = 0
        pageEnd = 0
        contextWindowUsage = null
        executionStatus = null
        backgroundTasks = emptyList()
        turns = emptyList()
        turnsTotalLength = 0
        latestObservedModelConfig = null
        stepMap.clear()
    }

    fun applySummariesUpdate(
        updates: List<ConversationSummary>,
        deletes: List<String>
    ): List<ConversationSummary> {
        for (item in updates) {
            summaryMap[item.cascadeId] = item
        }
        for (delId in deletes) {
            summaryMap.remove(delId)
        }
        return getSortedSummaries()
    }

    fun getRawSummaryCount(): Int = summaryMap.size

    fun findRawSummary(cascadeId: String): ConversationSummary? = summaryMap[cascadeId]

    fun getSortedSummaries(): List<ConversationSummary> {
        return summaryMap.values
            .asSequence()
            .filter { it.isVisibleTopLevel }
            .sortedWith { a, b ->
                if (a.lastModifiedSec != b.lastModifiedSec) {
                    b.lastModifiedSec.compareTo(a.lastModifiedSec)
                } else {
                    b.createdSec.compareTo(a.createdSec)
                }
            }
            .toList()
    }

    fun getAllSubagentsByParent(): Map<String, List<ConversationSummary>> {
        val grouped = LinkedHashMap<String, MutableList<ConversationSummary>>()
        val seenIdsByParent = HashMap<String, HashSet<String>>()
        for (item in summaryMap.values) {
            if (!item.isSubagentOrInternal) continue
            val directParent = item.effectiveParentId
            val rootParent = item.rootConversationId.trim()
            val targetParents = buildList {
                if (directParent.isNotEmpty()) add(directParent)
                if (rootParent.isNotEmpty() && rootParent != directParent) add(rootParent)
            }
            for (parentId in targetParents) {
                val seen = seenIdsByParent.getOrPut(parentId) { HashSet() }
                if (seen.add(item.cascadeId)) {
                    grouped.getOrPut(parentId) { mutableListOf() }.add(item)
                }
            }
        }
        for (list in grouped.values) {
            list.sortWith { a, b ->
                if (a.isWorking != b.isWorking) {
                    if (a.isWorking) -1 else 1
                } else if (a.lastModifiedSec != b.lastModifiedSec) {
                    b.lastModifiedSec.compareTo(a.lastModifiedSec)
                } else {
                    b.createdSec.compareTo(a.createdSec)
                }
            }
        }
        return grouped
    }

    fun applyAgentStateUpdate(update: AgentStateUpdateData) {
        if (update.conversationId.isNotEmpty() &&
            activeCascadeId.isNotEmpty() &&
            update.conversationId != activeCascadeId
        ) {
            return
        }

        if (update.trajectoryId.isNotEmpty()) {
            trajectoryId = update.trajectoryId
        }
        if (update.status > 0) {
            runStatus = update.status
        } else if (update.fullyIdle) {
            runStatus = CascadeRunStatus.IDLE
        }

        update.contextWindowUsage?.let { contextWindowUsage = it }
        update.executionStatus?.let { executionStatus = it }
        update.backgroundTasks?.let { backgroundTasks = it }
        update.turns?.let { turns = it }
        if (update.turnsTotalLength > 0) {
            turnsTotalLength = update.turnsTotalLength
        }
        val obsFromUpdate = update.observedModelConfig
        if (obsFromUpdate != null && obsFromUpdate.hasAnySignal) {
            val prev = latestObservedModelConfig
            val isTempExecutorOverride = prev != null &&
                prev.planModelEnum > 0 &&
                prev.planModelEnum != prev.executionModelEnum &&
                obsFromUpdate.planModelEnum > 0 &&
                obsFromUpdate.executionModelEnum > 0 &&
                obsFromUpdate.planModelEnum == obsFromUpdate.executionModelEnum &&
                obsFromUpdate.executionModelEnum == prev.executionModelEnum
            latestObservedModelConfig = if (isTempExecutorOverride) {
                obsFromUpdate.copy(planModelEnum = prev!!.planModelEnum)
            } else {
                obsFromUpdate
            }
        }

        val su = update.stepsUpdate
        if (su != null) {
            if (su.totalLength > 0) {
                totalLength = su.totalLength
            }
            if (su.hasPageBounds) {
                pageStart = su.pageStart
                pageEnd = su.pageEnd
            }
            for (step in su.steps) {
                stepMap[step.stepIndex] = step
            }
            val latestStepUserObs = resolveObservedModelFromSteps()
            if (latestStepUserObs != null && latestStepUserObs.hasAnySignal) {
                if (latestObservedModelConfig == null || su.steps.any { it.kind == StepVisualKind.USER_INPUT && it.userModelConfig?.hasAnySignal == true }) {
                    latestObservedModelConfig = latestStepUserObs
                }
            }
        }

        // 使用 waiting_steps 补充或覆盖当前处于 WAITING 的交互详情
        for (ws in update.waitingSteps) {
            val existing = stepMap[ws.stepIndex]
            if (existing != null) {
                if (ws.step.pendingInteraction != null) {
                    existing.pendingInteraction = ws.step.pendingInteraction
                    if (ws.step.askQuestions.isNotEmpty()) {
                        existing.askQuestions = ws.step.askQuestions
                    }
                }
                existing.status = CortexStepStatus.WAITING
            } else {
                stepMap[ws.stepIndex] = ws.step
            }
        }
    }

    fun getOrderedSteps(): List<ConversationStep> = stepMap.values.sortedBy { it.stepIndex }

    /**
     * 计算当前最新一轮对话的起点索引（以最后一条非排队的用户输入为准），避免跨轮回显历史已完成进度
     */
    private fun currentTurnStartIndex(ordered: List<ConversationStep>): Int {
        for (i in ordered.lastIndex downTo 0) {
            val step = ordered[i]
            if (step.kind == StepVisualKind.USER_INPUT && step.status != CortexStepStatus.QUEUED) {
                return i
            }
        }
        for (i in ordered.lastIndex downTo 0) {
            if (ordered[i].kind == StepVisualKind.USER_INPUT) {
                return i
            }
        }
        return 0
    }

    /**
     * 撤回/回退到指定步骤索引之后，乐观截断本地缓存步骤（仅保留 <= keepUpToIndex 的步骤）
     */
    fun truncateAfterStepIndex(keepUpToIndex: Int) {
        val toRemove = stepMap.keys.filter { it > keepUpToIndex }
        for (k in toRemove) {
            stepMap.remove(k)
        }
        val nextTotal = (keepUpToIndex + 1).coerceAtLeast(0)
        if (totalLength > nextTotal) {
            totalLength = nextTotal
        }
        if (pageEnd > nextTotal) {
            pageEnd = nextTotal
        }
        if (pageStart > nextTotal) {
            pageStart = nextTotal
        }
    }

    private fun resolveObservedModelFromSteps(): ObservedModelConfig? {
        val ordered = getOrderedSteps()
        for (i in ordered.lastIndex downTo 0) {
            val s = ordered[i]
            if (s.kind == StepVisualKind.USER_INPUT) {
                val ucfg = s.userModelConfig
                if (ucfg != null && ucfg.hasAnySignal) return ucfg
            }
        }
        for (i in ordered.lastIndex downTo 0) {
            val s = ordered[i]
            if (s.stepRequestedModelEnum > 0 || s.stepRequestedAliasEnum > 0 || s.stepGeneratorModelEnum > 0) {
                return ObservedModelConfig(
                    requestedModelEnum = s.stepRequestedModelEnum,
                    requestedAliasEnum = s.stepRequestedAliasEnum,
                    generatorModelEnum = s.stepGeneratorModelEnum
                )
            }
        }
        return null
    }

    fun getWaitingInteractions(): List<PendingInteractionInfo> {
        val ordered = getOrderedSteps()
        val out = mutableListOf<PendingInteractionInfo>()
        for (step in ordered) {
            val interaction = step.pendingInteraction
            if (step.status == CortexStepStatus.WAITING && interaction != null) {
                out.add(interaction)
            }
        }
        return out
    }

    fun getLatestChecklist(): List<ChecklistStepItem> {
        val ordered = getOrderedSteps()
        if (ordered.isEmpty()) return emptyList()
        val turnStart = currentTurnStartIndex(ordered)
        for (i in ordered.lastIndex downTo turnStart) {
            val step = ordered[i]
            if (step.kind == StepVisualKind.CHECKLIST_UPDATE && step.checklistItems.isNotEmpty()) {
                return step.checklistItems
            }
        }
        return emptyList()
    }

    fun getLatestFocusText(): String {
        val ordered = getOrderedSteps()
        if (ordered.isEmpty()) return ""
        val turnStart = currentTurnStartIndex(ordered)
        for (i in ordered.lastIndex downTo turnStart) {
            val step = ordered[i]
            if (step.kind == StepVisualKind.FOCUS_UPDATE && step.focusText.isNotEmpty()) {
                return step.focusText
            }
        }
        return ""
    }

    fun getLatestTaskBoundary(): TaskBoundaryInfo? {
        val ordered = getOrderedSteps()
        if (ordered.isEmpty()) return null
        val turnStart = currentTurnStartIndex(ordered)
        for (i in ordered.lastIndex downTo turnStart) {
            val step = ordered[i]
            val tb = step.taskBoundary
            if (step.kind == StepVisualKind.TASK_BOUNDARY && tb != null) {
                return tb
            }
        }
        return null
    }
}
