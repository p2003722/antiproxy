import SwiftUI

/// 原生三段式液态玻璃悬浮顶栏 & 网页模式紧凑顶栏
struct TopStatusCapsule: View {
    let appState: AppState
    let coordinator: WebCoordinator
    var controller: RemoteWorkspaceController? = nil
    var isShowingWebLogin: Bool = false
    var onOpenSettings: () -> Void
    var onToggleWorkspaceMode: () -> Void = {}
    var onScrollToApproval: () -> Void = {}
    var onOpenModelPicker: () -> Void = {}
    var onOpenMoreMenu: () -> Void = {}

    private var isNativeActive: Bool {
        appState.useNativeWorkspace && !isShowingWebLogin && controller != nil
    }

    var body: some View {
        VStack(spacing: 0) {
            if isNativeActive, let controller {
                NativeTopHeaderRow(
                    appState: appState,
                    controller: controller,
                    onScrollToApproval: onScrollToApproval,
                    onOpenMoreMenu: onOpenMoreMenu
                )
            } else {
                WebTopHeaderRow(
                    appState: appState,
                    coordinator: coordinator,
                    isShowingWebLogin: isShowingWebLogin,
                    onOpenSettings: onOpenSettings,
                    onToggleWorkspaceMode: onToggleWorkspaceMode
                )
                Divider().overlay(AgyTheme.divider)
            }
        }
    }
}

private struct NativeTopHeaderRow: View {
    let appState: AppState
    let controller: RemoteWorkspaceController
    let onScrollToApproval: () -> Void
    let onOpenMoreMenu: () -> Void

    private var statusDotColor: Color {
        if controller.isConnecting || appState.tunnelStatus.isConnecting {
            return AgyTheme.statusOrange
        }
        if controller.selectedInstanceOnline && controller.errorMessage == nil {
            return AgyTheme.statusGreen
        }
        if case .failed = appState.tunnelStatus {
            return AgyTheme.statusRed
        }
        if controller.errorMessage != nil {
            return AgyTheme.statusRed
        }
        return AgyTheme.tertiaryText
    }

    private var isWelcomeBlank: Bool {
        controller.activeCascadeId.isEmpty && controller.steps.isEmpty
    }

    private var titleText: String {
        if isWelcomeBlank { return "Antigravity" }
        let title = controller.activeTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty && title != "加载会话中..." {
            return title
        }
        return "Antigravity"
    }

    private var deviceLabel: String {
        controller.selectedInstanceName.isEmpty ? "等待连接主机" : controller.selectedInstanceName
    }

    var body: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    AgyHaptics.light()
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                        controller.showConversationDrawer = true
                    }
                } label: {
                    WorkBuddyMenuGlyph(color: AgyTheme.primaryText, size: 16)
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(SubtleScaleButtonStyle())
                .agyGlassCircle(interactive: true, tint: AgyTheme.glassSurfaceTint)
                .accessibilityLabel("打开任务抽屉")

                Button {
                    AgyHaptics.light()
                    controller.showDevicePicker = true
                } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 6) {
                            Text(titleText)
                                .font(.system(size: 14.5, weight: .semibold))
                                .foregroundStyle(AgyTheme.primaryText)
                                .lineLimit(1)

                            if appState.hasPendingApproval {
                                Button {
                                    onScrollToApproval()
                                } label: {
                                    Text("待审批")
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .foregroundStyle(AgyTheme.statusOrange)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1.5)
                                        .background(AgyTheme.statusOrange.opacity(0.16), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        HStack(spacing: 4) {
                            WorkBuddyMonitorBadgeIcon(
                                iconColor: AgyTheme.secondaryText,
                                dotColor: statusDotColor,
                                badgeRingColor: AgyTheme.pageBackground,
                                size: 13
                            )
                            Text(deviceLabel)
                                .font(.system(size: 11))
                                .foregroundStyle(AgyTheme.secondaryText)
                                .lineLimit(1)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(AgyTheme.tertiaryText)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .frame(height: 42)
                }
                .buttonStyle(SubtleScaleButtonStyle())
                .agyGlassCapsule(interactive: true, tint: AgyTheme.glassSurfaceTint)

                if !isWelcomeBlank {
                    HStack(spacing: 2) {
                        Button {
                            AgyHaptics.light()
                            controller.startDraftConversation()
                        } label: {
                            WorkBuddyChatPlusGlyph(color: AgyTheme.primaryText, size: 18)
                                .frame(width: 34, height: 34)
                        }
                        .buttonStyle(SubtleScaleButtonStyle())
                        .accessibilityLabel("新建任务")

                        Button {
                            AgyHaptics.light()
                            onOpenMoreMenu()
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.body.weight(.medium))
                                .foregroundStyle(AgyTheme.primaryText)
                                .frame(width: 34, height: 34)
                        }
                        .buttonStyle(SubtleScaleButtonStyle())
                        .accessibilityLabel("更多操作")
                    }
                    .padding(.horizontal, 4)
                    .frame(height: 40)
                    .agyGlassCapsule(interactive: true, tint: AgyTheme.glassSurfaceTint)
                } else {
                    Button {
                        AgyHaptics.light()
                        onOpenMoreMenu()
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.body.weight(.medium))
                            .foregroundStyle(AgyTheme.primaryText)
                            .frame(width: 40, height: 40)
                    }
                    .buttonStyle(SubtleScaleButtonStyle())
                    .agyGlassCircle(interactive: true, tint: AgyTheme.glassSurfaceTint)
                    .accessibilityLabel("更多操作")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }
}

private struct WebTopHeaderRow: View {
    let appState: AppState
    let coordinator: WebCoordinator
    let isShowingWebLogin: Bool
    let onOpenSettings: () -> Void
    let onToggleWorkspaceMode: () -> Void

    private var statusDotColor: Color {
        switch appState.tunnelStatus {
        case .connected: AgyTheme.statusGreen
        case .idle: AgyTheme.secondaryText
        case .connecting: AgyTheme.statusOrange
        case .failed: AgyTheme.statusRed
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onOpenSettings) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(statusDotColor)
                        .frame(width: 6, height: 6)
                    Text(appState.tunnelStatus.compactLabel)
                        .font(.caption.weight(.medium).monospacedDigit())
                        .foregroundStyle(AgyTheme.primaryText)
                        .lineLimit(1)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(AgyTheme.surfaceElevated, in: Capsule())
            }
            .buttonStyle(.plain)

            if isShowingWebLogin {
                Text("Google 账号授权登录")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(AgyTheme.primaryText)
                    .lineLimit(1)
                Spacer()
            } else {
                Menu {
                    if appState.rememberedDevices.isEmpty {
                        Button("Antigravity 设备大厅") {
                            coordinator.loadURL(AppConstants.officialPortalURL)
                        }
                    } else {
                        ForEach(appState.rememberedDevices) { dev in
                            Button {
                                coordinator.loadURL(dev.lastURLString)
                            } label: {
                                Label(
                                    dev.displayName,
                                    systemImage: dev.deviceSlug == appState.currentActiveDevice?.deviceSlug
                                        ? "checkmark"
                                        : "desktopcomputer"
                                )
                            }
                        }
                    }
                    Divider()
                    Button("打开设备大厅") {
                        coordinator.loadURL(AppConstants.officialPortalURL)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "desktopcomputer")
                            .font(.caption2)
                            .foregroundStyle(AgyTheme.secondaryText)
                        Text(appState.currentActiveDevice?.displayName ?? "设备大厅")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(AgyTheme.primaryText)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(AgyTheme.tertiaryText)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                }

                Spacer()
            }

            if appState.useNativeWorkspace && !isShowingWebLogin {
                Button(action: onToggleWorkspaceMode) {
                    Text("返回原生")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(AgyTheme.brandAccent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(AgyTheme.brandAccentSoft, in: Capsule())
                }
                .buttonStyle(.plain)
            } else if !isShowingWebLogin {
                Button(action: onToggleWorkspaceMode) {
                    Text("原生工作台")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(AgyTheme.brandAccent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(AgyTheme.brandAccentSoft, in: Capsule())
                }
                .buttonStyle(.plain)
            }

            if !isShowingWebLogin {
                Button {
                    coordinator.reloadPage()
                    Task { await coordinator.refreshLatency() }
                } label: {
                    Group {
                        if appState.isPageLoading {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AgyTheme.secondaryText)
                        }
                    }
                    .frame(width: 28, height: 28)
                    .background(AgyTheme.surfaceElevated, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("刷新网页与代理测速")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(AgyTheme.pageBackground)
    }
}

private extension TunnelStatus {
    var isConnecting: Bool {
        if case .connecting = self { return true }
        return false
    }
}
