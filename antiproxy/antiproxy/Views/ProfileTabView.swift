import SwiftUI

/// 「我的」Tab 页面：展示 Google 账号资料、代理通道与主机管理、三模式语音引擎及应用偏好
struct ProfileTabView: View {
    @Bindable var appState: AppState
    let coordinator: WebCoordinator
    let controller: RemoteWorkspaceController
    let voiceController: VoiceInputController
    let onRequestLogin: () -> Void
    let onOpenProxySettings: () -> Void
    let onToggleWorkspaceMode: () -> Void
    let onReopenOnboarding: () -> Void

    @State private var showLogoutConfirm: Bool = false

    private var user: UserStatusInfo {
        controller.userStatus
    }

    private var isSignedIn: Bool {
        !controller.isAuthRequired && (
            !user.email.isEmpty ||
            !user.name.isEmpty ||
            !controller.selectedInstanceUuid.isEmpty
        )
    }

    private var tierBadgeText: String {
        !user.planName.isEmpty ? user.planName : user.tierName
    }

    private var tunnelDotColor: Color {
        switch appState.tunnelStatus {
        case .connected: return AgyTheme.statusGreen
        case .connecting: return AgyTheme.statusOrange
        case .failed: return AgyTheme.statusRed
        case .idle:
            return appState.proxyConfig.protocolType == .direct ? AgyTheme.statusGreen : AgyTheme.tertiaryText
        }
    }

    private var latencyDisplay: String {
        switch appState.tunnelStatus {
        case .connected(let ms):
            return ms.map { "\($0) ms" } ?? "已连接"
        case .connecting:
            return "连接中..."
        case .failed:
            return "异常"
        case .idle:
            return appState.proxyConfig.protocolType == .direct ? "系统直连" : "待测速"
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    accountSectionCard
                    proxyAndHostSectionCard
                    voiceEngineSectionCard
                    preferencesSectionCard
                    versionFooter
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .background(AgyTheme.pageBackground)
            .navigationTitle("我的")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.large)
            #endif
            .toolbar {
                ToolbarItem(placement: .automatic) {
                    Button {
                        AgyHaptics.light()
                        Task {
                            await controller.startOrRefresh()
                            await coordinator.refreshLatency()
                        }
                    } label: {
                        if controller.isConnecting {
                            AgentLoadingIndicator(size: 16, color: AgyTheme.primaryText)
                                .frame(width: 22, height: 22)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.body.weight(.medium))
                                .foregroundStyle(AgyTheme.primaryText)
                        }
                    }
                    .help("刷新账号与连接状态")
                }
            }
            .alert("退出当前 Google 账号", isPresented: $showLogoutConfirm) {
                Button("确认退出", role: .destructive) {
                    controller.logoutAccount()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("退出后将清除本机 Google 会话凭据并暂停远程工作台连接，代理节点配置会保留。")
            }
        }
    }

    // MARK: - 1. Google 账号资料卡

    private var accountSectionCard: some View {
        VStack(spacing: 0) {
            if !isSignedIn {
                VStack(spacing: 12) {
                    Image(systemName: "person.crop.circle.badge.exclamationmark")
                        .font(.system(size: 36))
                        .foregroundStyle(AgyTheme.tertiaryText)

                    Text("尚未登录 Google 账号")
                        .font(.headline)
                        .foregroundStyle(AgyTheme.primaryText)

                    Text("登录后可实时同步个人资料、AI Credits 余额以及名下全部远程 Antigravity 主机。")
                        .font(.footnote)
                        .foregroundStyle(AgyTheme.secondaryText)
                        .multilineTextAlignment(.center)

                    Button {
                        AgyHaptics.medium()
                        onRequestLogin()
                    } label: {
                        Text("登录 Google 账号")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: 220)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.glassProminent)
                    .padding(.top, 4)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 18)
                .padding(.vertical, 22)
            } else {
                HStack(spacing: 14) {
                    avatarView

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text(user.name.isEmpty ? "已登录 Google 账号" : user.name)
                                .font(.headline)
                                .foregroundStyle(AgyTheme.primaryText)
                                .lineLimit(1)

                            if !tierBadgeText.isEmpty {
                                Text(tierBadgeText)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(AgyTheme.brandAccent)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2.5)
                                    .background(AgyTheme.brandAccentSoft, in: Capsule())
                            }
                        }

                        if !user.email.isEmpty {
                            Text(user.email)
                                .font(.footnote)
                                .foregroundStyle(AgyTheme.secondaryText)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 16)

                if user.availableAiCredits > 0 || !controller.selectedInstanceName.isEmpty {
                    Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)

                    HStack(spacing: 12) {
                        if !controller.selectedInstanceName.isEmpty {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(controller.selectedInstanceOnline ? AgyTheme.statusGreen : AgyTheme.tertiaryText)
                                    .frame(width: 7, height: 7)
                                Text(controller.selectedInstanceName)
                                    .font(.caption)
                                    .foregroundStyle(AgyTheme.secondaryText)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            Spacer()
                        }

                        if user.availableAiCredits > 0 {
                            Text("AI Credits: \(user.availableAiCredits)")
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(AgyTheme.secondaryText)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                }

                Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)

                HStack(spacing: 0) {
                    Button {
                        AgyHaptics.light()
                        onRequestLogin()
                    } label: {
                        Label("切换账号", systemImage: "arrow.left.arrow.right")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(AgyTheme.brandAccent)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Divider()
                        .frame(width: 0.5, height: 22)
                        .overlay(AgyTheme.divider)

                    Button {
                        showLogoutConfirm = true
                    } label: {
                        Label("退出登录", systemImage: "rectangle.portrait.and.arrow.right")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(AgyTheme.statusRed)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .background(AgyTheme.surfaceGroup, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(AgyTheme.border.opacity(0.45), lineWidth: 0.5)
        }
    }

    @ViewBuilder
    private var avatarView: some View {
        if let bytes = controller.userAvatarBytes,
           let img = AgyImageDecoder.decodeImage(from: bytes, maxPixelSize: 256) {
            img
                .resizable()
                .scaledToFill()
                .frame(width: 54, height: 54)
                .clipShape(Circle())
                .overlay {
                    Circle().strokeBorder(AgyTheme.border, lineWidth: 0.8)
                }
        } else {
            let sourceChar = user.name.first ?? user.email.first ?? Character("G")
            let initial = String(sourceChar).uppercased()
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [AgyTheme.brandAccent, Color(hex: 0x6366F1)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Text(initial)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 54, height: 54)
        }
    }

    // MARK: - 2. 代理与远程主机

    private var proxyAndHostSectionCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("代理与远程主机")
                .font(.caption.weight(.medium))
                .foregroundStyle(AgyTheme.secondaryText)
                .padding(.horizontal, 4)

            VStack(spacing: 0) {
                Button {
                    AgyHaptics.light()
                    Task { await coordinator.refreshLatency() }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "speedometer")
                            .font(.body.weight(.medium))
                            .foregroundStyle(AgyTheme.brandAccent)
                            .frame(width: 34, height: 34)
                            .background(AgyTheme.glassInnerControl, in: Circle())

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(tunnelDotColor)
                                    .frame(width: 6.5, height: 6.5)
                                Text(appState.proxyConfig.summaryText)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(AgyTheme.primaryText)
                                    .lineLimit(1)
                            }
                            Text("通道延迟 \(latencyDisplay) · 点击测速")
                                .font(.caption)
                                .foregroundStyle(AgyTheme.tertiaryText)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Image(systemName: "arrow.clockwise")
                            .font(.caption)
                            .foregroundStyle(AgyTheme.tertiaryText)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Divider().overlay(AgyTheme.divider).padding(.leading, 56).padding(.trailing, 16)

                profileActionRow(
                    iconName: "network",
                    title: "代理节点与订阅配置",
                    trailing: "\(appState.cachedNodes.count) 节点",
                    action: onOpenProxySettings
                )

                Divider().overlay(AgyTheme.divider).padding(.leading, 56).padding(.trailing, 16)

                profileActionRow(
                    iconName: "desktopcomputer",
                    title: "切换远程电脑主机",
                    trailing: controller.selectedInstanceName.isEmpty ? "未选" : controller.selectedInstanceName,
                    action: { controller.showDevicePicker = true }
                )
            }
            .background(AgyTheme.surfaceGroup, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(AgyTheme.border.opacity(0.45), lineWidth: 0.5)
            }
        }
    }

    // MARK: - 3. 语音识别引擎管理

    private var voiceEngineSectionCard: some View {
        let onDeviceSupported = voiceController.isOnDeviceRecognitionSupported()

        return VStack(alignment: .leading, spacing: 8) {
            Text("语音识别引擎")
                .font(.caption.weight(.medium))
                .foregroundStyle(AgyTheme.secondaryText)
                .padding(.horizontal, 4)

            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("语音识别引擎", selection: $appState.voiceRecognitionEngine) {
                        ForEach(VoiceRecognitionEngine.allCases) { engine in
                            Text(engine.shortLabel).tag(engine)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    Text(appState.voiceRecognitionEngine.description)
                        .font(.caption)
                        .foregroundStyle(AgyTheme.secondaryText)
                        .lineSpacing(2)

                    if appState.voiceRecognitionEngine == .onDevice {
                        HStack(spacing: 7) {
                            Circle()
                                .fill(onDeviceSupported ? AgyTheme.statusGreen : AgyTheme.statusOrange)
                                .frame(width: 7, height: 7)
                            Text(
                                onDeviceSupported
                                ? "当前设备系统语言支持端侧离线识别"
                                : "当前设备暂不支持端侧离线模型，录音时将自动降级为系统语音识别"
                            )
                            .font(.caption2)
                            .foregroundStyle(onDeviceSupported ? AgyTheme.statusGreen : AgyTheme.statusOrange)
                        }
                        .padding(.top, 2)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)

                Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)

                Toggle(isOn: $appState.autoSendOnVoiceRelease) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("松开语音后直接发送指令")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(AgyTheme.primaryText)
                        Text("关闭后语音文本将填入输入框方便二次修改")
                            .font(.caption)
                            .foregroundStyle(AgyTheme.tertiaryText)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .background(AgyTheme.surfaceGroup, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(AgyTheme.border.opacity(0.45), lineWidth: 0.5)
            }
        }
    }

    // MARK: - 4. 应用偏好与引导

    private var preferencesSectionCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("应用偏好与引导")
                .font(.caption.weight(.medium))
                .foregroundStyle(AgyTheme.secondaryText)
                .padding(.horizontal, 4)

            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("外观主题")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AgyTheme.primaryText)

                    Picker(
                        "外观主题",
                        selection: Binding(
                            get: { appState.appColorScheme },
                            set: { scheme in
                                AgyHaptics.light()
                                appState.appColorScheme = scheme
                                controller.syncLocalColorSchemeToRemote(scheme)
                            }
                        )
                    ) {
                        ForEach(AppColorScheme.allCases) { scheme in
                            Text(scheme.rawValue).tag(scheme)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)

                Toggle(
                    isOn: Binding(
                        get: { appState.useNativeWorkspace },
                        set: { desired in
                            if desired != appState.useNativeWorkspace {
                                AgyHaptics.light()
                                onToggleWorkspaceMode()
                            }
                        }
                    )
                ) {
                    Text("使用原生工作台")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AgyTheme.primaryText)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                Divider().overlay(AgyTheme.divider).padding(.leading, 56).padding(.trailing, 16)

                profileActionRow(
                    iconName: "questionmark.circle",
                    title: "重新查看首次使用指引",
                    trailing: "",
                    action: onReopenOnboarding
                )
            }
            .background(AgyTheme.surfaceGroup, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(AgyTheme.border.opacity(0.45), lineWidth: 0.5)
            }
        }
    }

    // MARK: - 5. 版本注脚

    private var versionFooter: some View {
        Button {
            AgyHaptics.light()
            AgyClipboard.copy(AppConstants.versionDisplay)
            appState.showToast("已复制版本号：\(AppConstants.versionDisplay)")
        } label: {
            Text(AppConstants.versionDisplay)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(AgyTheme.tertiaryText)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
        }
        .buttonStyle(.plain)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }

    private func profileActionRow(
        iconName: String,
        title: String,
        trailing: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: iconName)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(AgyTheme.primaryText)
                    .frame(width: 28, height: 28)
                    .background(AgyTheme.glassInnerControl, in: RoundedRectangle(cornerRadius: 7.5, style: .continuous))

                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(AgyTheme.primaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if !trailing.isEmpty {
                    Text(trailing)
                        .font(.caption)
                        .foregroundStyle(AgyTheme.tertiaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AgyTheme.tertiaryText)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
