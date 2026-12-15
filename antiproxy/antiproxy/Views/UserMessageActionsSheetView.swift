import SwiftUI

/// 长按用户消息弹出的操作面板（复制全文、编辑重发、撤回至此步）
struct UserMessageActionsSheetView: View {
    let step: ConversationStep
    let onCopy: () -> Void
    let onEdit: () -> Void
    let onRevert: () -> Void
    let onDismiss: () -> Void

    private var previewText: String {
        let trimmed = step.userText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        if step.attachmentCount > 0 {
            return "[包含 \(step.attachmentCount) 个附件]"
        }
        return "消息"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("消息操作")
                    .font(.headline)
                    .foregroundStyle(AgyTheme.primaryText)
                Text(previewText)
                    .font(.caption)
                    .foregroundStyle(AgyTheme.secondaryText)
                    .lineLimit(2)
            }
            .padding(.horizontal, 4)

            VStack(spacing: 8) {
                if !step.userText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    actionRow(
                        icon: "doc.on.doc",
                        title: "复制消息",
                        subtitle: "复制文字内容到剪贴板",
                        tint: AgyTheme.primaryText,
                        action: {
                            onCopy()
                            onDismiss()
                        }
                    )
                }

                actionRow(
                    icon: "pencil",
                    title: "编辑并重发",
                    subtitle: step.status == CortexStepStatus.queued ? "取消排队并填入输入框" : "撤回后续步骤并重新编辑此消息",
                    tint: AgyTheme.brandAccent,
                    action: {
                        onDismiss()
                        onEdit()
                    }
                )

                actionRow(
                    icon: "arrow.uturn.backward",
                    title: step.status == CortexStepStatus.queued ? "取消排队消息" : "撤回至此消息前",
                    subtitle: step.status == CortexStepStatus.queued ? "从发送队列中移除" : "恢复对话与工作区文件至此位置",
                    tint: AgyTheme.statusRed,
                    action: {
                        onDismiss()
                        onRevert()
                    }
                )
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 22)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .presentationDetents([.height(280)])
        .presentationDragIndicator(.visible)
    }

    private func actionRow(
        icon: String,
        title: String,
        subtitle: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.body.weight(.medium))
                    .foregroundStyle(tint)
                    .frame(width: 34, height: 34)
                    .background(tint.opacity(0.12), in: Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(tint == AgyTheme.statusRed ? tint : AgyTheme.primaryText)
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(AgyTheme.secondaryText)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(AgyTheme.tertiaryText)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(AgyTheme.glassSheetCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(AgyTheme.glassHighlightEdge.opacity(0.45), lineWidth: 0.5)
            )
        }
        .buttonStyle(SubtleScaleButtonStyle())
    }
}
