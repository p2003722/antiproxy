import SwiftUI

/// 子智能体独立实时轨迹检视弹窗（订阅子会话流，不干扰主对话状态）
struct SubagentInspectorSheetView: View {
    let controller: RemoteWorkspaceController
    let onOpenFile: (String) -> Void
    let onPreviewImages: ([StepAttachmentInfo], Int) -> Void

    @State private var audioPlayer = VoiceClipAudioPlayer()

    private var isSubagentWorking: Bool {
        controller.inspectedSubagentStatus == CascadeRunStatus.running ||
        controller.inspectedSubagentStatus == CascadeRunStatus.busy ||
        controller.inspectedSubagentStatus == CascadeRunStatus.canceling
    }

    var body: some View {
        let grouped = TimelineGrouper.groupSteps(controller.inspectedSubagentSteps)

        NavigationStack {
            VStack(spacing: 0) {
                subagentStatusBanner
                Divider().overlay(AgyTheme.divider)

                if controller.isLoadingSubagent && controller.inspectedSubagentSteps.isEmpty {
                    VStack(spacing: 12) {
                        Spacer()
                        AgentLoadingIndicator(size: 24, color: AgyTheme.primaryText)
                        Text("正在加载子智能体执行轨迹...")
                            .font(.subheadline)
                            .foregroundStyle(AgyTheme.secondaryText)
                        Spacer()
                    }
                } else if grouped.isEmpty {
                    ContentUnavailableView {
                        Label("暂无执行步骤", systemImage: "person.2")
                    } description: {
                        Text("子智能体尚未产生可展示的时间轴记录")
                    }
                } else {
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            ForEach(grouped) { item in
                                TimelineDisplayRowView(
                                    item: item,
                                    controller: controller,
                                    audioPlayer: audioPlayer,
                                    onOpenFile: onOpenFile,
                                    onPreviewImages: onPreviewImages,
                                    onLongPressUserStep: { _ in },
                                    onOpenTurnDiff: { _ in },
                                    onOpenSubagent: { _ in },
                                    onRespondInteraction: { interaction, allow, _ in
                                        Task { await controller.respondSubagentInteraction(interaction, allow: allow) }
                                    },
                                    onRespondAskQuestion: { _, _, _, _ in }
                                )
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                    }
                }
            }
            .background(AgyTheme.pageBackground)
            .navigationTitle(controller.inspectedSubagentTitle.isEmpty ? "子智能体执行详情" : controller.inspectedSubagentTitle)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") {
                        audioPlayer.stop()
                        controller.closeSubagentInspector()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onDisappear {
            audioPlayer.stop()
        }
    }

    private var subagentStatusBanner: some View {
        HStack(spacing: 10) {
            if isSubagentWorking {
                AgentLoadingIndicator(size: 14, color: AgyTheme.brandAccent)
                Text("运行中")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(AgyTheme.brandAccent)
            } else {
                Image(systemName: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(AgyTheme.statusGreen)
                Text("已停止 / 完成")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(AgyTheme.secondaryText)
            }

            if !controller.inspectedSubagentModelLabel.isEmpty {
                Text(controller.inspectedSubagentModelLabel)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(AgyTheme.primaryText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(AgyTheme.glassInnerControl, in: Capsule())
                    .lineLimit(1)
            }

            Spacer()

            if let ctx = controller.inspectedSubagentContextUsage, ctx.maxContextTokens > 0 {
                let pct = min(100, Int((Double(ctx.estimatedTokensUsed) / Double(ctx.maxContextTokens) * 100.0).rounded()))
                Text("上下文 \(pct)%")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(AgyTheme.tertiaryText)
            } else if controller.inspectedSubagentTotalSteps > 0 {
                Text("\(controller.inspectedSubagentTotalSteps) 步")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(AgyTheme.tertiaryText)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}
