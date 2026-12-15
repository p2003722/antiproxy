import SwiftUI

/// 原生工作台右上角「更多操作」底部圆角分组弹窗（原生系统 Liquid Glass 承底，无多余实底背景）
struct WorkspaceMoreSheetView: View {
    let appState: AppState
    let controller: RemoteWorkspaceController
    let onMeasureLatency: () -> Void
    let onOpenModelPicker: () -> Void
    let onRefreshSync: () -> Void
    let onToggleWorkspaceMode: () -> Void
    let onOpenSettings: () -> Void
    let onDismiss: () -> Void

    private var contextStats: (pct: Int, usedK: Int, maxK: Int)? {
        guard let u = controller.contextWindowUsage,
              u.maxContextTokens > 0,
              u.estimatedTokensUsed > 0 else { return nil }
        let ratio = Double(u.estimatedTokensUsed) / Double(u.maxContextTokens)
        let pct = min(100, max(1, Int((ratio * 100.0).rounded())))
        return (pct, u.estimatedTokensUsed / 1000, u.maxContextTokens / 1000)
    }

    private var latencyLabel: String {
        if case .connected(let ms) = appState.tunnelStatus, let ms {
            return "\(ms)ms"
        }
        return appState.tunnelStatus.compactLabel
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Text("更多操作")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(AgyTheme.primaryText)
                Spacer()
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AgyTheme.secondaryText)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(SubtleScaleButtonStyle())
                .agyGlassCircle(interactive: true, shadowed: false)
                .accessibilityLabel("关闭")
            }

            Button {
                onDismiss()
                onMeasureLatency()
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "speedometer")
                        .font(.body.weight(.medium))
                        .foregroundStyle(AgyTheme.brandAccent)
                        .frame(width: 36, height: 36)
                        .background(AgyTheme.glassInnerControl, in: Circle())

                    VStack(alignment: .leading, spacing: 2) {
                        if let stats = contextStats {
                            Text("延迟 \(latencyLabel) · 上下文 \(stats.pct)%")
                                .font(.subheadline.weight(.medium).monospacedDigit())
                                .foregroundStyle(AgyTheme.primaryText)
                            Text("已用 \(stats.usedK)k / \(stats.maxK)k · 点击测速")
                                .font(.caption2)
                                .foregroundStyle(AgyTheme.tertiaryText)
                                .lineLimit(1)
                        } else {
                            Text("通道延迟 \(latencyLabel)")
                                .font(.subheadline.weight(.medium).monospacedDigit())
                                .foregroundStyle(AgyTheme.primaryText)
                            Text("点击立即测量代理通道延迟")
                                .font(.caption2)
                                .foregroundStyle(AgyTheme.tertiaryText)
                                .lineLimit(1)
                        }
                    }

                    Spacer()

                    Image(systemName: "arrow.clockwise")
                        .font(.caption)
                        .foregroundStyle(AgyTheme.tertiaryText)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(AgyTheme.glassSheetCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(AgyTheme.glassHighlightEdge.opacity(0.45), lineWidth: 0.5)
                }
            }
            .buttonStyle(SubtleScaleButtonStyle())

            VStack(spacing: 0) {
                actionRow(
                    icon: "sparkles",
                    title: "切换模型",
                    trailing: controller.selectedModelSelection?.compactBadge ?? "",
                    action: {
                        onDismiss()
                        onOpenModelPicker()
                    }
                )
                Divider().overlay(AgyTheme.divider).padding(.horizontal, 14)
                actionRow(
                    icon: "arrow.clockwise",
                    title: "刷新同步连接",
                    trailing: "",
                    action: {
                        onDismiss()
                        onRefreshSync()
                    }
                )
                Divider().overlay(AgyTheme.divider).padding(.horizontal, 14)
                actionRow(
                    icon: "globe",
                    title: "切换网页工作台",
                    trailing: "",
                    action: {
                        onDismiss()
                        onToggleWorkspaceMode()
                    }
                )
                Divider().overlay(AgyTheme.divider).padding(.horizontal, 14)
                actionRow(
                    icon: "slider.horizontal.3",
                    title: "代理节点与外观设置",
                    trailing: "",
                    action: {
                        onDismiss()
                        onOpenSettings()
                    }
                )
            }
            .background(AgyTheme.glassSheetCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(AgyTheme.glassHighlightEdge.opacity(0.45), lineWidth: 0.5)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 20)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .presentationDetents([.height(344)])
        .presentationDragIndicator(.visible)
    }

    private func actionRow(
        icon: String,
        title: String,
        trailing: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(AgyTheme.primaryText)
                    .frame(width: 24)
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(AgyTheme.primaryText)
                Spacer()
                if !trailing.isEmpty {
                    Text(trailing)
                        .font(.caption)
                        .foregroundStyle(AgyTheme.tertiaryText)
                        .lineLimit(1)
                        .frame(maxWidth: 140, alignment: .trailing)
                }
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(AgyTheme.tertiaryText)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
