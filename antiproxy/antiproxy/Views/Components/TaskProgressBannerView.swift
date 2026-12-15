import SwiftUI

/// 原生工作台顶部轮次隔离吸顶进度横幅（聚焦标题 + 可折叠任务检查清单 + 子智能体与后台任务快捷入口）
struct TaskProgressBannerView: View {
    let checklist: [ChecklistStepItem]
    let focusText: String
    let taskBoundary: TaskBoundaryInfo?
    let backgroundTasks: [BackgroundTaskInfo]
    let subagents: [ConversationSummary]
    let isRunning: Bool
    let executionRetryText: String
    let onOpenSubagent: (ConversationSummary) -> Void

    @State private var expanded: Bool = false

    static func shouldShow(
        checklist: [ChecklistStepItem],
        focusText: String,
        taskBoundary: TaskBoundaryInfo?,
        backgroundTasks: [BackgroundTaskInfo],
        subagents: [ConversationSummary],
        isRunning: Bool,
        executionRetryText: String
    ) -> Bool {
        let doneCount = checklist.count(where: { $0.status == .done })
        let hasPendingChecklist = !checklist.isEmpty && doneCount < checklist.count
        let hasBg = !backgroundTasks.isEmpty
        let hasRunningSub = subagents.contains(where: { $0.isWorking })
        if !isRunning && !hasPendingChecklist && !hasBg && !hasRunningSub && executionRetryText.isEmpty {
            return false
        }
        let hasBoundary = taskBoundary.map { !$0.taskName.isEmpty || !$0.taskStatus.isEmpty } ?? false
        let hasFocus = !focusText.isEmpty && isRunning
        return !checklist.isEmpty || hasBoundary || hasFocus || hasBg || !subagents.isEmpty || !executionRetryText.isEmpty
    }

    var body: some View {
        let shouldDisplay = Self.shouldShow(
            checklist: checklist,
            focusText: focusText,
            taskBoundary: taskBoundary,
            backgroundTasks: backgroundTasks,
            subagents: subagents,
            isRunning: isRunning,
            executionRetryText: executionRetryText
        )

        if shouldDisplay {
            let doneCount = checklist.count(where: { $0.status == .done })
            let totalCount = checklist.count
            let activeItem = checklist.first(where: { $0.status == .inProgress })
            let hasRunningSub = subagents.contains(where: { $0.isWorking })
            let canExpand = !checklist.isEmpty || taskBoundary != nil || !backgroundTasks.isEmpty || !subagents.isEmpty

            let modeBadge: String = switch taskBoundary?.mode {
            case TaskBoundaryMode.planning: "规划"
            case TaskBoundaryMode.execution: "执行"
            case TaskBoundaryMode.verification: "验证"
            default: ""
            }

            let headline: String = {
                if !executionRetryText.isEmpty { return executionRetryText }
                if let activeItem { return activeItem.title }
                if !focusText.isEmpty { return focusText }
                if let tb = taskBoundary, !tb.taskName.isEmpty { return tb.taskName }
                if !checklist.isEmpty { return "已完成全部检查项" }
                if let workingSub = subagents.first(where: { $0.isWorking }) {
                    return "子智能体协作中：\(workingSub.subagentDisplayName)"
                }
                let bgSummary = backgroundTasks.first?.toolSummary ?? ""
                return bgSummary.isEmpty ? "后台任务运行中" : bgSummary
            }()

            VStack(spacing: 0) {
                Button {
                    if canExpand {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                            expanded.toggle()
                        }
                    }
                } label: {
                    VStack(spacing: 6) {
                        HStack(spacing: 8) {
                            if isRunning || hasRunningSub {
                                AgentLoadingIndicator(size: 13, color: AgyTheme.brandAccent)
                            } else {
                                Image(systemName: "checklist")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(AgyTheme.statusGreen)
                            }

                            if !modeBadge.isEmpty {
                                Text(modeBadge)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(AgyTheme.brandAccent)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(AgyTheme.brandAccentSoft, in: Capsule())
                            }

                            Text(headline)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(AgyTheme.primaryText)
                                .lineLimit(1)

                            Spacer(minLength: 4)

                            if totalCount > 0 {
                                Text("\(doneCount)/\(totalCount)")
                                    .font(.caption2.monospacedDigit().weight(.medium))
                                    .foregroundStyle(AgyTheme.secondaryText)
                            }

                            if canExpand {
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(AgyTheme.tertiaryText)
                                    .rotationEffect(.degrees(expanded ? 180 : 0))
                            }
                        }

                        if totalCount > 0 && (isRunning || doneCount < totalCount) {
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(AgyTheme.divider)
                                    Capsule()
                                        .fill(AgyTheme.brandAccent)
                                        .frame(width: geo.size.width * CGFloat(Double(doneCount) / Double(max(1, totalCount))))
                                }
                            }
                            .frame(height: 2.5)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)

                if expanded {
                    Divider().overlay(AgyTheme.divider).padding(.horizontal, 12)
                    VStack(alignment: .leading, spacing: 8) {
                        if let tb = taskBoundary, !tb.taskSummary.isEmpty {
                            Text(tb.taskSummary)
                                .font(.caption2)
                                .foregroundStyle(AgyTheme.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        if !checklist.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(checklist) { item in
                                    HStack(alignment: .top, spacing: 7) {
                                        checklistIcon(for: item.status)
                                            .padding(.top, 1)
                                        Text(item.title)
                                            .font(.caption)
                                            .foregroundStyle(item.status == .done || item.status == .skipped ? AgyTheme.secondaryText : AgyTheme.primaryText)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                        }

                        if !subagents.isEmpty {
                            Divider().overlay(AgyTheme.divider)
                            VStack(alignment: .leading, spacing: 6) {
                                Text("关联子智能体")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(AgyTheme.tertiaryText)
                                ForEach(subagents) { sub in
                                    Button {
                                        onOpenSubagent(sub)
                                    } label: {
                                        HStack(spacing: 6) {
                                            if sub.isWorking {
                                                AgentLoadingIndicator(size: 11, color: AgyTheme.brandAccent)
                                            } else {
                                                Image(systemName: "checkmark.circle.fill")
                                                    .font(.caption2)
                                                    .foregroundStyle(AgyTheme.statusGreen)
                                            }
                                            Text(sub.subagentDisplayName)
                                                .font(.caption)
                                                .foregroundStyle(AgyTheme.primaryText)
                                                .lineLimit(1)
                                            Spacer()
                                            Text("\(sub.stepCount) 步")
                                                .font(.caption2.monospacedDigit())
                                                .foregroundStyle(AgyTheme.tertiaryText)
                                            Image(systemName: "chevron.right")
                                                .font(.system(size: 9))
                                                .foregroundStyle(AgyTheme.tertiaryText)
                                        }
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 5)
                                        .background(AgyTheme.glassInnerControl, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        if !backgroundTasks.isEmpty {
                            Divider().overlay(AgyTheme.divider)
                            ForEach(backgroundTasks) { bg in
                                HStack(spacing: 6) {
                                    AgentLoadingIndicator(size: 11, color: AgyTheme.statusOrange)
                                    Text(bg.toolSummary.isEmpty ? bg.toolName : bg.toolSummary)
                                        .font(.caption2)
                                        .foregroundStyle(AgyTheme.secondaryText)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            }
            .agyGlassCard(cornerRadius: 18, interactive: false, tint: AgyTheme.glassSurfaceTint)
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder
    private func checklistIcon(for status: ChecklistStatus) -> some View {
        switch status {
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(AgyTheme.statusGreen)
        case .inProgress:
            AgentLoadingIndicator(size: 12, color: AgyTheme.brandAccent)
        case .failed:
            Image(systemName: "xmark.circle.fill")
                .font(.caption)
                .foregroundStyle(AgyTheme.statusRed)
        case .skipped:
            Image(systemName: "minus.circle")
                .font(.caption)
                .foregroundStyle(AgyTheme.tertiaryText)
        case .pending:
            Image(systemName: "circle")
                .font(.caption)
                .foregroundStyle(AgyTheme.tertiaryText)
        }
    }
}
