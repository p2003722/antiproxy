package top.pengyg.antiproxy.protocol

/**
 * 对话流时间轴聚合器（模仿手机版 CodeBuddy：突出用户气泡与 AI 回复，折叠连续中间工具过程步骤）
 */
sealed class TimelineDisplayItem {
    abstract val itemKey: String

    data class UserMessage(
        val step: ConversationStep
    ) : TimelineDisplayItem() {
        override val itemKey: String =
            if (step.isOptimistic && step.clientMessageId.isNotEmpty()) {
                "opt_${step.clientMessageId}"
            } else {
                "user_${step.stepIndex}"
            }
    }

    data class AssistantReply(
        val step: ConversationStep
    ) : TimelineDisplayItem() {
        override val itemKey: String = "reply_${step.stepIndex}"
    }

    data class TaskBoundaryCard(
        val step: ConversationStep,
        val info: TaskBoundaryInfo
    ) : TimelineDisplayItem() {
        override val itemKey: String = "tb_${step.stepIndex}"
    }

    data class SubagentCard(
        val step: ConversationStep,
        val calls: List<SubagentInvocationItem>
    ) : TimelineDisplayItem() {
        override val itemKey: String = "subagent_${step.stepIndex}"
    }

    data class AskQuestionCard(
        val step: ConversationStep,
        val questions: List<AskQuestionEntryInfo>
    ) : TimelineDisplayItem() {
        override val itemKey: String = "ask_${step.stepIndex}"
    }

    data class ApprovalCard(
        val step: ConversationStep,
        val interaction: PendingInteractionInfo
    ) : TimelineDisplayItem() {
        override val itemKey: String = "wait_${step.stepIndex}"
    }

    data class ProcessGroup(
        val groupId: String,
        val steps: List<ConversationStep>,
        val isRunning: Boolean,
        val hasError: Boolean,
        val summaryTitle: String,
        val statsText: String
    ) : TimelineDisplayItem() {
        override val itemKey: String = groupId
    }
}

object TimelineGrouper {

    fun groupSteps(steps: List<ConversationStep>): List<TimelineDisplayItem> {
        val out = mutableListOf<TimelineDisplayItem>()
        val processBuffer = mutableListOf<ConversationStep>()

        fun flushProcessBuffer() {
            if (processBuffer.isEmpty()) return
            val snapshot = processBuffer.toList()
            processBuffer.clear()
            out.add(buildProcessGroup(snapshot))
        }

        for (step in steps) {
            val isWaiting = step.status == CortexStepStatus.WAITING && step.pendingInteraction != null
            if (step.kind == StepVisualKind.CHECKLIST_UPDATE || step.kind == StepVisualKind.FOCUS_UPDATE) {
                // 任务进度与焦点已由顶部吸顶进度横幅呈现，不占用对话主列表；若有未处理异常或待审批仍展露
                if (isWaiting) {
                    flushProcessBuffer()
                    out.add(TimelineDisplayItem.ApprovalCard(step, step.pendingInteraction!!))
                } else if (step.errorMessage.isNotEmpty()) {
                    processBuffer.add(step)
                }
                continue
            }

            if (step.genericHidden && !isWaiting && step.errorMessage.isEmpty()) {
                continue
            }

            when {
                step.kind == StepVisualKind.USER_INPUT -> {
                    flushProcessBuffer()
                    out.add(TimelineDisplayItem.UserMessage(step))
                }

                isWaiting -> {
                    flushProcessBuffer()
                    val pending = step.pendingInteraction!!
                    if (pending.kind == InteractionKind.ASK_QUESTION && pending.askQuestions.isNotEmpty()) {
                        out.add(TimelineDisplayItem.AskQuestionCard(step, pending.askQuestions))
                    } else {
                        out.add(TimelineDisplayItem.ApprovalCard(step, pending))
                    }
                }

                step.kind == StepVisualKind.ASK_QUESTION && step.askQuestions.isNotEmpty() -> {
                    flushProcessBuffer()
                    out.add(TimelineDisplayItem.AskQuestionCard(step, step.askQuestions))
                }

                step.kind == StepVisualKind.TASK_BOUNDARY && step.taskBoundary != null -> {
                    flushProcessBuffer()
                    out.add(TimelineDisplayItem.TaskBoundaryCard(step, step.taskBoundary!!))
                }

                step.kind == StepVisualKind.SUBAGENT_CALL && step.subagentCalls.isNotEmpty() -> {
                    flushProcessBuffer()
                    out.add(TimelineDisplayItem.SubagentCard(step, step.subagentCalls))
                }

                step.kind == StepVisualKind.PLANNER_RESPONSE -> {
                    val hasBody = step.responseText.isNotBlank()
                    val generating = step.status == CortexStepStatus.GENERATING || step.status == CortexStepStatus.RUNNING
                    if (hasBody || generating) {
                        flushProcessBuffer()
                        out.add(TimelineDisplayItem.AssistantReply(step))
                    } else {
                        // 纯思考/工具调用中间步骤归入当前执行过程折叠组
                        processBuffer.add(step)
                    }
                }

                else -> {
                    processBuffer.add(step)
                }
            }
        }

        flushProcessBuffer()
        return out
    }

    private fun buildProcessGroup(groupSteps: List<ConversationStep>): TimelineDisplayItem.ProcessGroup {
        val firstIdx = groupSteps.first().stepIndex
        val lastIdx = groupSteps.last().stepIndex
        val runningStep = groupSteps.lastOrNull {
            it.status == CortexStepStatus.RUNNING || it.status == CortexStepStatus.GENERATING
        }
        val isRunning = runningStep != null
        val hasError = groupSteps.any { it.status == CortexStepStatus.ERROR || it.errorMessage.isNotEmpty() }

        var cmdCount = 0
        var editCount = 0
        var readOrSearchCount = 0
        var thinkingCount = 0
        var otherCount = 0

        for (s in groupSteps) {
            when (s.kind) {
                StepVisualKind.RUN_COMMAND -> cmdCount++
                StepVisualKind.CODE_ACTION -> editCount++
                StepVisualKind.PLANNER_RESPONSE -> {
                    if (s.thinkingText.isNotBlank()) thinkingCount++
                    if (s.toolCallNames.isNotEmpty()) readOrSearchCount += s.toolCallNames.size else if (s.thinkingText.isBlank()) otherCount++
                }
                else -> {
                    val tool = s.genericToolName.ifEmpty { s.toolCallNames.firstOrNull().orEmpty() }
                    if (tool in READ_OR_SEARCH_TOOLS || s.toolSummary.startsWith("阅读") || s.toolSummary.startsWith("代码检索") ||
                        s.toolSummary.startsWith("浏览目录") || s.toolSummary.startsWith("查找文件") || s.toolSummary.startsWith("网络检索")
                    ) {
                        readOrSearchCount++
                    } else {
                        otherCount++
                    }
                }
            }
        }

        val statsParts = mutableListOf<String>()
        if (thinkingCount > 0) statsParts.add("思考 $thinkingCount 次")
        if (readOrSearchCount > 0) statsParts.add("查阅 $readOrSearchCount 项")
        if (editCount > 0) statsParts.add("改动 $editCount 文件")
        if (cmdCount > 0) statsParts.add("运行 $cmdCount 命令")
        if (otherCount > 0 && statsParts.isEmpty()) statsParts.add("$otherCount 个步骤")

        val statsText = statsParts.joinToString(" · ").ifEmpty { "共 ${groupSteps.size} 个步骤" }
        val activeStep = runningStep ?: groupSteps.last()
        val activeLabel = describeCompactStep(activeStep)

        val summaryTitle = when {
            isRunning -> if (activeLabel.isNotEmpty()) "正在执行：$activeLabel" else "正在执行 ${groupSteps.size} 个步骤"
            hasError -> "执行遇到异常 · $statsText"
            else -> "已完成 ${groupSteps.size} 个执行步骤"
        }

        return TimelineDisplayItem.ProcessGroup(
            groupId = "proc_${firstIdx}_$lastIdx",
            steps = groupSteps,
            isRunning = isRunning,
            hasError = hasError,
            summaryTitle = summaryTitle,
            statsText = statsText
        )
    }

    fun describeCompactStep(step: ConversationStep): String {
        if (step.toolSummary.isNotEmpty()) return step.toolSummary
        return when (step.kind) {
            StepVisualKind.RUN_COMMAND -> step.commandLine.ifEmpty { step.proposedCommandLine }.ifEmpty { "终端命令" }
            StepVisualKind.CODE_ACTION -> step.editTargetUri.ifEmpty { step.editInstruction }.ifEmpty { "代码编辑" }
            StepVisualKind.PLANNER_RESPONSE -> {
                if (step.toolCallNames.isNotEmpty()) {
                    "调用 ${step.toolCallNames.joinToString(", ")}"
                } else {
                    "深度思考"
                }
            }
            else -> step.genericTitle.ifEmpty { step.toolAction }.ifEmpty { step.genericToolName }.ifEmpty { "步骤 #${step.stepIndex + 1}" }
        }
    }

    private val READ_OR_SEARCH_TOOLS = setOf(
        "read_file", "view_file", "grep_search", "find_by_name", "list_dir", "search_web", "view_file_outline"
    )
}
