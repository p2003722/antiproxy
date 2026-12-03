import SwiftUI

/// iOS 端紧凑顶栏（严格控制窄屏横向预算，防挤压断行）
struct TopStatusCapsule: View {
    @Bindable var appState: AppState
    let coordinator: WebCoordinator
    let onOpenSettings: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            // 1. 左侧：精简链路状态与等宽毫秒延迟
            Button {
                onOpenSettings()
            } label: {
                HStack(spacing: 5) {
                    Circle()
                        .fill(statusDotColor)
                        .frame(width: 6.5, height: 6.5)

                    Text(appState.tunnelStatus.compactLabel)
                        .font(.system(size: 12, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.primary.opacity(0.06), in: .capsule)
            }
            .buttonStyle(SubtleScaleButtonStyle())

            // 2. 中部：远程设备记忆快速切换菜单（自适应弹性宽度，不撑爆窄屏）
            Menu {
                if !appState.rememberedDevices.isEmpty {
                    Section("已记忆的远程设备") {
                        ForEach(appState.rememberedDevices) { dev in
                            Button {
                                coordinator.loadURL(dev.lastURLString)
                            } label: {
                                if appState.currentActiveDevice?.deviceSlug == dev.deviceSlug {
                                    Label(dev.displayName, systemImage: "checkmark")
                                } else {
                                    Label(dev.displayName, systemImage: "desktopcomputer")
                                }
                            }
                        }
                    }
                }

                Section {
                    Button {
                        coordinator.loadURL(RememberedDevice.officialPortalURL)
                    } label: {
                        Label("所有远程设备大厅", systemImage: "square.grid.2x2")
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "desktopcomputer")
                        .font(.system(size: 10.5, weight: .medium))
                    Text(appState.currentActiveDevice?.displayName ?? "设备大厅")
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.tertiary)
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(maxWidth: 148, alignment: .leading)
                .fixedSize(horizontal: true, vertical: false)
                .background(.primary.opacity(0.04), in: .capsule)
            }

            if appState.hasPendingApproval {
                Button {
                    coordinator.scrollToApprovalOrBottom()
                } label: {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(.orange)
                            .frame(width: 6, height: 6)
                        Text("待审批")
                            .font(.system(size: 11, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(Color.orange.opacity(0.14), in: .capsule)
                }
                .buttonStyle(SubtleScaleButtonStyle())
            }

            Spacer(minLength: 4)

            // 3. 右侧操作触发器（符合 iOS 34pt 舒适点击间距）
            HStack(spacing: 2) {
                iconTrigger(label: "刷新远程页面", systemImage: "arrow.clockwise") {
                    coordinator.reloadPage()
                    Task { await coordinator.refreshLatency() }
                }

                iconTrigger(
                    label: appState.useNativeInputBar ? "切回网页输入框" : "启用原生输入岛",
                    systemImage: appState.useNativeInputBar ? "waveform.circle.fill" : "waveform.circle"
                ) {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                        appState.useNativeInputBar.toggle()
                        coordinator.syncNativeInputBarMode(appState.useNativeInputBar)
                    }
                    appState.showToast(appState.useNativeInputBar ? "已启用原生悬浮输入岛" : "已恢复网页原生输入框")
                }

                iconTrigger(label: "打开连接与设备设置", systemImage: "slider.horizontal.3") {
                    onOpenSettings()
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.background)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(.primary.opacity(0.08))
                .frame(height: 0.5)
        }
        .sensoryFeedback(.warning, trigger: appState.hasPendingApproval) { _, newValue in
            newValue
        }
    }

    private func iconTrigger(label: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 34, height: 34)
                .contentShape(.circle)
        }
        .buttonStyle(SubtleScaleButtonStyle())
        .accessibilityLabel(label)
    }

    private var statusDotColor: Color {
        switch appState.tunnelStatus {
        case .connected: return .green
        case .idle: return .secondary
        case .connecting: return .orange
        case .failed: return .red
        }
    }
}
