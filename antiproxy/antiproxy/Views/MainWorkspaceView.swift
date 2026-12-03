import SwiftUI

/// 主工作台视图：全幅无割裂画布 + 底部居中收敛悬浮输入岛（不截断左侧项目栏，不产生全宽灰条）
struct MainWorkspaceView: View {
    @Bindable var appState: AppState
    @State private var coordinator = WebCoordinator()
    @State private var voiceController = VoiceInputController()
    @State private var showSettingsSheet: Bool = false

    var body: some View {
        ZStack {
            // 1. 底层全幅画布（iOS 顶部留出独立窄状态带，macOS 100% 铺满并融合原生标题栏）
            VStack(spacing: 0) {
                #if !os(macOS)
                TopStatusCapsule(
                    appState: appState,
                    coordinator: coordinator,
                    onOpenSettings: { showSettingsSheet = true }
                )
                #endif

                ZStack(alignment: .top) {
                    RemoteWebView(appState: appState, coordinator: coordinator)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .ignoresSafeArea(edges: .bottom)

                    // 顶部 1.5pt 极细单色进度丝（到达 90% 即自动隐退）
                    if appState.isPageLoading && appState.pageProgress > 0.02 && appState.pageProgress < 0.90 {
                        GeometryReader { geo in
                            Rectangle()
                                .fill(Color.primary.opacity(0.65))
                                .frame(width: geo.size.width * appState.pageProgress, height: 1.5)
                                .animation(.easeOut(duration: 0.18), value: appState.pageProgress)
                        }
                        .frame(height: 1.5)
                        .allowsHitTesting(false)
                    }
                }
            }

            // 2. 顶部轻提示微胶囊与底部居中收敛悬浮输入岛
            VStack(spacing: 0) {
                if let toast = appState.toastMessage {
                    Text(toast)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(light: .white, dark: .black))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Color.primary.opacity(0.9), in: .capsule)
                        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
                        .padding(.top, 12)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                Spacer()

                if appState.useNativeInputBar && !appState.isOnAuthPage && appState.hasDetectedRemoteInput {
                    VoiceInputBar(
                        appState: appState,
                        voiceController: voiceController,
                        coordinator: coordinator
                    )
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }

            // 3. 断网或代理异常卡片（克制中性排版 + 单色实心主按钮）
            if let loadError = appState.pageLoadError {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(.red)
                            .frame(width: 7, height: 7)
                        Text("连接受阻")
                            .font(.system(size: 11, weight: .semibold))
                            .tracking(1.0)
                            .foregroundStyle(.secondary)
                    }

                    Text("无法连接至远程工作台")
                        .font(.system(size: 17, weight: .semibold))

                    Text(loadError)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .lineSpacing(3)

                    if appState.proxyConfig.protocolType == .direct {
                        Text("当前处于系统直连模式。若本机未开启全局代理，请导入机场节点后重试。")
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                    }

                    HStack(spacing: 10) {
                        Button {
                            showSettingsSheet = true
                        } label: {
                            Text("配置代理节点")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Color(light: .white, dark: .black))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .background(Color.primary, in: .capsule)
                        }
                        .buttonStyle(SubtleScaleButtonStyle())

                        Button {
                            coordinator.reloadPage()
                        } label: {
                            Text("重试")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .background(.primary.opacity(0.06), in: .capsule)
                        }
                        .buttonStyle(SubtleScaleButtonStyle())
                    }
                    .padding(.top, 4)
                }
                .frame(maxWidth: 320, alignment: .leading)
                .padding(24)
                .background(.ultraThickMaterial, in: .rect(cornerRadius: 22))
                .overlay {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(.primary.opacity(0.1), lineWidth: 0.75)
                }
                .shadow(color: .black.opacity(0.1), radius: 24, y: 8)
                .padding(.horizontal, 24)
            }

            // 4. 中央实时语音声波浮层
            if voiceController.isRecording {
                Color.black.opacity(0.08)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .transition(.opacity)

                VoiceRecordingOverlay(voiceController: voiceController)
                    .allowsHitTesting(false)
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
            }
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 540)
        #endif
        .animation(.spring(response: 0.28, dampingFraction: 0.84), value: appState.toastMessage)
        .animation(.spring(response: 0.30, dampingFraction: 0.84), value: appState.useNativeInputBar)
        .animation(.spring(response: 0.30, dampingFraction: 0.84), value: appState.isOnAuthPage)
        .animation(.spring(response: 0.30, dampingFraction: 0.84), value: appState.hasDetectedRemoteInput)
        .animation(.spring(response: 0.22, dampingFraction: 0.82), value: voiceController.isRecording)
        #if os(macOS)
        .toolbar {
            ToolbarItemGroup(placement: .automatic) {
                // 已捕获的远程设备记忆快速切换菜单
                Menu {
                    if !appState.rememberedDevices.isEmpty {
                        Section("已自动记忆的远程设备") {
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
                            Label("返回远程设备总览大厅", systemImage: "square.grid.2x2")
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "desktopcomputer")
                            .font(.system(size: 11))
                        Text(appState.currentActiveDevice?.displayName ?? "设备大厅")
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                    }
                }
                .help("切换已记忆的远程主机设备")

                Button {
                    showSettingsSheet = true
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(macStatusColor)
                            .frame(width: 6.5, height: 6.5)
                        Text(appState.tunnelStatus.statusLabel)
                            .font(.system(size: 12, weight: .medium))
                            .monospacedDigit()
                    }
                    .padding(.horizontal, 8)
                }
                .help("查看或修改内置代理节点")

                if appState.hasPendingApproval {
                    Button {
                        coordinator.scrollToApprovalOrBottom()
                    } label: {
                        Label("待审批", systemImage: "exclamationmark.circle.fill")
                    }
                    .tint(.orange)
                }

                Button("刷新会话", systemImage: "arrow.clockwise") {
                    coordinator.reloadPage()
                    Task { await coordinator.refreshLatency() }
                }

                Button(
                    appState.useNativeInputBar ? "切回网页原装输入框" : "启用原生悬浮输入岛",
                    systemImage: appState.useNativeInputBar ? "waveform.circle.fill" : "waveform.circle"
                ) {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                        appState.useNativeInputBar.toggle()
                        coordinator.syncNativeInputBarMode(appState.useNativeInputBar)
                    }
                }

                Button("连接设置", systemImage: "slider.horizontal.3") {
                    showSettingsSheet = true
                }
            }
        }
        #endif
        .sheet(isPresented: $showSettingsSheet) {
            SettingsSheetView(appState: appState, coordinator: coordinator)
                .preferredColorScheme(appState.appColorScheme.swiftUIScheme)
        }
        .sheet(isPresented: $appState.showOnboardingSheet) {
            OnboardingSheetView(appState: appState, coordinator: coordinator)
                .preferredColorScheme(appState.appColorScheme.swiftUIScheme)
        }
        .preferredColorScheme(appState.appColorScheme.swiftUIScheme)
    }

    #if os(macOS)
    private var macStatusColor: Color {
        switch appState.tunnelStatus {
        case .connected: return .green
        case .idle: return .secondary
        case .connecting: return .orange
        case .failed: return .red
        }
    }
    #endif
}
