import ImageIO
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import WebKit
#if canImport(UIKit)
import UIKit
#endif

/// 主工作台三栏 Tab 路由枚举
enum WorkspaceTab: Int, Hashable {
    case task = 0
    case settings = 1
    case profile = 2
}

/// 全屏图片附件查看器载体
private struct ImageViewerPayload: Identifiable {
    let id = UUID()
    let attachments: [StepAttachmentInfo]
    let initialIndex: Int
}

/// 应用三栏根工作台（原生极速工作台 / 网页兜底 / Antigravity 远端设置 / 我的）
struct MainWorkspaceView: View {
    @Bindable var appState: AppState
    @Environment(\.colorScheme) private var systemColorScheme

    @State private var coordinator = WebCoordinator()
    @State private var voiceController = VoiceInputController()
    @State private var remoteController: RemoteWorkspaceController? = nil
    @State private var selectedTab: WorkspaceTab = .task

    @State private var showSettingsSheet: Bool = false
    @State private var showModelPickerSheet: Bool = false
    @State private var showWorkspaceMoreSheet: Bool = false
    @State private var showAttachmentPickerSheet: Bool = false
    @State private var showWebLoginSheet: Bool = false
    @State private var showCameraSheet: Bool = false
    @State private var showPhotoPicker: Bool = false
    @State private var showFileImporter: Bool = false
    @State private var selectedPhotoItems: [PhotosPickerItem] = []

    @State private var actionUserStep: ConversationStep? = nil
    @State private var imageViewerPayload: ImageViewerPayload? = nil
    @State private var scrollTriggerNonce: Int = 0
    @State private var drawerDragOffset: CGFloat = 0

    private let drawerWidth: CGFloat = 308

    /// 统计未读任务 + 当前待确认交互作为任务栏角标数（为 0 时自动隐藏）
    private var taskBadgeCount: Int {
        if appState.useNativeWorkspace, let rc = remoteController {
            let unreadCount = rc.summaries.filter { rc.isSummaryUnread($0) }.count
            return unreadCount + rc.waitingInteractions.count
        }
        return appState.hasPendingApproval ? 1 : 0
    }

    private var remainingAttachmentSlots: Int {
        let current: Int
        if appState.useNativeWorkspace, let rc = remoteController {
            current = rc.pendingAttachments.count
        } else {
            current = appState.pendingAttachments.count
        }
        return max(0, AppConstants.maxAttachmentCount - current)
    }

    var body: some View {
        ZStack(alignment: .top) {
            TabView(selection: $selectedTab) {
                Tab("任务", systemImage: "bubble.left.and.text.bubble.right", value: WorkspaceTab.task) {
                    taskTabContent
                }
                .badge(taskBadgeCount)

                Tab("设置", systemImage: "slider.horizontal.3", value: WorkspaceTab.settings) {
                    settingsTabContent
                }

                Tab("我的", systemImage: "person.crop.circle", value: WorkspaceTab.profile) {
                    profileTabContent
                }
            }

            // 左侧滑出历史任务抽屉（常驻图层 + 物理偏移驱动 + 弹簧过渡，避免条件插入导致丢失滑入/滑出动画）
            if appState.useNativeWorkspace, let rc = remoteController {
                let baseX: CGFloat = rc.showConversationDrawer ? 0 : -drawerWidth
                let currentX: CGFloat = min(0, max(-drawerWidth, baseX + drawerDragOffset))
                let progress: Double = max(0, min(1, 1.0 + Double(currentX / drawerWidth)))

                ZStack(alignment: .leading) {
                    Color.black
                        .opacity(0.36 * progress)
                        .ignoresSafeArea()
                        .allowsHitTesting(rc.showConversationDrawer || drawerDragOffset > 0)
                        .onTapGesture {
                            dismissDrawer(rc)
                        }

                    ConversationDrawerView(
                        controller: rc,
                        onDismissDrawer: {
                            dismissDrawer(rc)
                        }
                    )
                    .offset(x: currentX)
                    .shadow(
                        color: .black.opacity(0.18 * progress),
                        radius: 20,
                        x: 6,
                        y: 0
                    )
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .gesture(drawerCloseDragGesture(controller: rc))
                .allowsHitTesting(progress > 0.001)
                .accessibilityHidden(progress <= 0.001)
                .animation(.spring(response: 0.30, dampingFraction: 0.86), value: rc.showConversationDrawer)
                .zIndex(30)
            }

            // 录音中全屏波形浮卡
            if voiceController.isRecording {
                VoiceRecordingOverlay(voiceController: voiceController)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    .zIndex(50)
            }

            // 全局顶部轻提示胶囊
            if let toast = appState.toastMessage, !toast.isEmpty {
                toastCapsule(toast)
                    .padding(.top, 12)
                    .zIndex(80)
                    .allowsHitTesting(false)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 620)
        #endif
        .preferredColorScheme(appState.appColorScheme.swiftUIScheme)
        .onChange(of: remoteController?.showConversationDrawer ?? false) { _, isOpen in
            if isOpen {
                hideActiveKeyboard()
            }
        }
        .animation(.spring(response: 0.30, dampingFraction: 0.86), value: remoteController?.showConversationDrawer ?? false)
        .animation(.spring(response: 0.25, dampingFraction: 0.85), value: voiceController.isRecording)
        .animation(.spring(response: 0.28, dampingFraction: 0.84), value: appState.toastMessage)
        .onChange(of: appState.appColorScheme) { _, newScheme in
            coordinator.syncWebColorScheme(newScheme, systemColorScheme: systemColorScheme)
        }
        .onChange(of: systemColorScheme) { _, newSys in
            coordinator.syncWebColorScheme(appState.appColorScheme, systemColorScheme: newSys)
        }
        .onChange(of: selectedPhotoItems) { _, items in
            guard !items.isEmpty else { return }
            selectedPhotoItems = []
            Task { await handlePickedPhotos(items) }
        }
        .task {
            await bootstrapWorkspace()
        }
        // MARK: - 代理节点与引导 Sheet
        .sheet(isPresented: $showSettingsSheet) {
            SettingsSheetView(appState: appState, coordinator: coordinator)
                .preferredColorScheme(appState.appColorScheme.swiftUIScheme)
        }
        .sheet(isPresented: $appState.showOnboardingSheet) {
            OnboardingSheetView(appState: appState, coordinator: coordinator)
                .preferredColorScheme(appState.appColorScheme.swiftUIScheme)
        }
        // MARK: - 原生工作台关联 Sheet 与弹窗
        .sheet(isPresented: devicePickerBinding) {
            if let rc = remoteController {
                DevicePickerSheetView(controller: rc) {
                    rc.showDevicePicker = false
                }
                .preferredColorScheme(appState.appColorScheme.swiftUIScheme)
            }
        }
        .sheet(isPresented: $showModelPickerSheet) {
            modelPickerSheetContent
        }
        .sheet(isPresented: $showWorkspaceMoreSheet) {
            if let rc = remoteController {
                WorkspaceMoreSheetView(
                    appState: appState,
                    controller: rc,
                    onMeasureLatency: {
                        Task { await coordinator.refreshLatency() }
                    },
                    onOpenModelPicker: {
                        showModelPickerSheet = true
                    },
                    onRefreshSync: {
                        Task { await rc.startOrRefresh() }
                    },
                    onToggleWorkspaceMode: toggleWorkspaceMode,
                    onOpenSettings: {
                        showSettingsSheet = true
                    },
                    onDismiss: {
                        showWorkspaceMoreSheet = false
                    }
                )
                .preferredColorScheme(appState.appColorScheme.swiftUIScheme)
            }
        }
        .sheet(isPresented: $showAttachmentPickerSheet) {
            let currentAttCount: Int = {
                if appState.useNativeWorkspace, let rc = remoteController {
                    return rc.pendingAttachments.count
                }
                return appState.pendingAttachments.count
            }()
            AttachmentPickerSheetView(
                currentCount: currentAttCount,
                maxCount: AppConstants.maxAttachmentCount,
                onPickCamera: handlePickCamera,
                onPickGallery: handlePickGallery,
                onPickFiles: handlePickFiles,
                onDismiss: { showAttachmentPickerSheet = false }
            )
            .preferredColorScheme(appState.appColorScheme.swiftUIScheme)
        }
        .sheet(isPresented: diffSheetBinding) {
            if let rc = remoteController {
                TurnDiffSheetView(controller: rc) {
                    rc.closeTurnDiff()
                }
                .preferredColorScheme(appState.appColorScheme.swiftUIScheme)
            }
        }
        .sheet(isPresented: filePreviewBinding) {
            if let rc = remoteController {
                RemoteFilePreviewView(controller: rc)
                    .preferredColorScheme(appState.appColorScheme.swiftUIScheme)
            }
        }
        .sheet(isPresented: subagentSheetBinding) {
            if let rc = remoteController {
                SubagentInspectorSheetView(
                    controller: rc,
                    onOpenFile: { rawUrl in
                        rc.openFilePreview(rawUrl: rawUrl)
                    },
                    onPreviewImages: { atts, idx in
                        imageViewerPayload = ImageViewerPayload(attachments: atts, initialIndex: idx)
                    }
                )
                .preferredColorScheme(appState.appColorScheme.swiftUIScheme)
            }
        }
        .sheet(item: $actionUserStep) { step in
            UserMessageActionsSheetView(
                step: step,
                onCopy: {
                    let copied = AgyClipboard.copy(step.userText)
                    appState.showToast(copied ? "已复制消息文本" : "当前消息无文本内容")
                },
                onEdit: {
                    remoteController?.requestRevertOrEditUserStep(step, editMode: true)
                },
                onRevert: {
                    remoteController?.requestRevertOrEditUserStep(step, editMode: false)
                },
                onDismiss: {
                    actionUserStep = nil
                }
            )
            .preferredColorScheme(appState.appColorScheme.swiftUIScheme)
        }
        .sheet(isPresented: revertConfirmBinding) {
            if let rc = remoteController {
                RevertConfirmSheetView(controller: rc)
                    .preferredColorScheme(appState.appColorScheme.swiftUIScheme)
            }
        }
        // MARK: - 媒体选择器与全屏覆层
        .photosPicker(
            isPresented: $showPhotoPicker,
            selection: $selectedPhotoItems,
            maxSelectionCount: max(1, remainingAttachmentSlots),
            matching: .images
        )
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: true
        ) { result in
            Task { await handleFileImportResult(result) }
        }
        #if os(iOS)
        .fullScreenCover(item: $imageViewerPayload) { payload in
            if let rc = remoteController {
                ImageAttachmentsViewerView(
                    attachments: payload.attachments,
                    initialIndex: payload.initialIndex,
                    controller: rc
                ) {
                    imageViewerPayload = nil
                }
            }
        }
        .fullScreenCover(isPresented: $showWebLoginSheet, onDismiss: {
            coordinator.cancelAuthLoginFlow()
        }) {
            webLoginSheetContent
        }
        .fullScreenCover(isPresented: $showCameraSheet) {
            CameraCapturePickerView(
                onCapture: { imageData in
                    showCameraSheet = false
                    Task { await attachCapturedCameraData(imageData) }
                },
                onCancel: {
                    showCameraSheet = false
                }
            )
            .ignoresSafeArea()
        }
        #else
        .sheet(item: $imageViewerPayload) { payload in
            if let rc = remoteController {
                ImageAttachmentsViewerView(
                    attachments: payload.attachments,
                    initialIndex: payload.initialIndex,
                    controller: rc
                ) {
                    imageViewerPayload = nil
                }
                .frame(minWidth: 720, minHeight: 540)
            }
        }
        .sheet(isPresented: $showWebLoginSheet, onDismiss: {
            coordinator.cancelAuthLoginFlow()
        }) {
            webLoginSheetContent
                .frame(minWidth: 520, minHeight: 680)
        }
        #endif
    }

    // MARK: - 1. 任务 Tab 主区（原生协议工作台 + 网页兜底 + 左缘滑出抽屉）

    @ViewBuilder
    private var taskTabContent: some View {
        if appState.useNativeWorkspace, let rc = remoteController {
            let showNativeInputBar = !rc.selectedInstanceUuid.isEmpty && !rc.isAuthRequired

            ZStack {
                NativeWorkspaceView(
                    appState: appState,
                    controller: rc,
                    topContentPadding: 62,
                    bottomContentPadding: showNativeInputBar ? 124 : 24,
                    scrollTriggerNonce: scrollTriggerNonce,
                    onRequestWebLogin: { openWebLoginFlow() },
                    onSwitchToWeb: { toggleWorkspaceMode() },
                    onOpenSettings: { showSettingsSheet = true },
                    onSendSuggestion: { prompt in
                        Task {
                            if await rc.sendMessage(prompt) {
                                scrollTriggerNonce &+= 1
                            }
                        }
                    },
                    onPreviewImages: { atts, idx in
                        imageViewerPayload = ImageViewerPayload(attachments: atts, initialIndex: idx)
                    },
                    onLongPressUserStep: { step in
                        actionUserStep = step
                    }
                )

                VStack(spacing: 0) {
                    TopStatusCapsule(
                        appState: appState,
                        coordinator: coordinator,
                        controller: rc,
                        isShowingWebLogin: showWebLoginSheet,
                        onOpenSettings: { showSettingsSheet = true },
                        onToggleWorkspaceMode: { toggleWorkspaceMode() },
                        onScrollToApproval: {
                            scrollTriggerNonce &+= 1
                        },
                        onOpenModelPicker: {
                            showModelPickerSheet = true
                        },
                        onOpenMoreMenu: {
                            showWorkspaceMoreSheet = true
                        }
                    )
                    .padding(.top, 4)

                    Spacer()

                    if showNativeInputBar {
                        VoiceInputBar(
                            appState: appState,
                            coordinator: coordinator,
                            remoteController: rc,
                            voiceController: voiceController,
                            onOpenModelPicker: {
                                showModelPickerSheet = true
                            },
                            onOpenAttachmentPicker: {
                                showAttachmentPickerSheet = true
                            },
                            onAfterSend: {
                                scrollTriggerNonce &+= 1
                            }
                        )
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
            }
            .simultaneousGesture(drawerOpenDragGesture(controller: rc))
        } else {
            webFallbackTaskView
        }
    }

    private var webFallbackTaskView: some View {
        ZStack {
            RemoteWebView(appState: appState, coordinator: coordinator)
                .ignoresSafeArea(edges: .bottom)

            VStack(spacing: 0) {
                TopStatusCapsule(
                    appState: appState,
                    coordinator: coordinator,
                    controller: remoteController,
                    isShowingWebLogin: showWebLoginSheet,
                    onOpenSettings: { showSettingsSheet = true },
                    onToggleWorkspaceMode: { toggleWorkspaceMode() },
                    onScrollToApproval: { coordinator.scrollToApprovalOrBottom() },
                    onOpenModelPicker: { showModelPickerSheet = true },
                    onOpenMoreMenu: { showWorkspaceMoreSheet = true }
                )
                .padding(.top, 6)

                Spacer()

                if appState.useNativeInputBar && !appState.isOnAuthPage && appState.hasDetectedRemoteInput {
                    VoiceInputBar(
                        appState: appState,
                        coordinator: coordinator,
                        remoteController: nil,
                        voiceController: voiceController,
                        onOpenModelPicker: { showModelPickerSheet = true },
                        onOpenAttachmentPicker: { showAttachmentPickerSheet = true }
                    )
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }

            if let loadError = appState.pageLoadError {
                webLoadErrorCard(loadError)
            }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.84), value: appState.useNativeInputBar)
        .animation(.spring(response: 0.28, dampingFraction: 0.84), value: appState.isOnAuthPage)
        .animation(.spring(response: 0.28, dampingFraction: 0.84), value: appState.hasDetectedRemoteInput)
    }

    private func webLoadErrorCard(_ loadError: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Circle()
                    .fill(AgyTheme.statusRed)
                    .frame(width: 7, height: 7)
                Text("连接受阻")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AgyTheme.secondaryText)
            }

            Text("无法连接至远程工作台")
                .font(.headline)
                .foregroundStyle(AgyTheme.primaryText)

            Text(loadError)
                .font(.footnote)
                .foregroundStyle(AgyTheme.secondaryText)
                .lineSpacing(3)

            if appState.proxyConfig.protocolType == .direct {
                Text("当前处于系统直连模式。若本机未开启全局代理，请导入机场节点后重试。")
                    .font(.caption)
                    .foregroundStyle(AgyTheme.tertiaryText)
            }

            HStack(spacing: 10) {
                Button {
                    showSettingsSheet = true
                } label: {
                    Text("配置代理节点")
                        .font(.footnote.weight(.semibold))
                }
                .buttonStyle(.glassProminent)

                Button {
                    coordinator.reloadPage()
                } label: {
                    Text("重新加载")
                        .font(.footnote.weight(.medium))
                }
                .buttonStyle(.glass)
            }
        }
        .padding(20)
        .frame(maxWidth: 340, alignment: .leading)
        .agyGlassCard(cornerRadius: 22, tint: AgyTheme.glassSurfaceTint)
        .padding(.horizontal, 24)
    }

    // MARK: - 2. 设置与我的 Tab 内容

    @ViewBuilder
    private var settingsTabContent: some View {
        if let rc = remoteController {
            AntigravitySettingsTabView(
                appState: appState,
                controller: rc,
                onOpenModelPicker: {
                    showModelPickerSheet = true
                },
                onToggleWorkspaceMode: {
                    toggleWorkspaceMode()
                }
            )
        } else {
            loadingPlaceholderView
        }
    }

    @ViewBuilder
    private var profileTabContent: some View {
        if let rc = remoteController {
            ProfileTabView(
                appState: appState,
                coordinator: coordinator,
                controller: rc,
                voiceController: voiceController,
                onRequestLogin: { openWebLoginFlow() },
                onOpenProxySettings: { showSettingsSheet = true },
                onToggleWorkspaceMode: { toggleWorkspaceMode() },
                onReopenOnboarding: { appState.showOnboardingSheet = true }
            )
        } else {
            loadingPlaceholderView
        }
    }

    private var loadingPlaceholderView: some View {
        VStack(spacing: 12) {
            AgentLoadingIndicator(size: 24, color: AgyTheme.primaryText)
            Text("正在初始化工作台...")
                .font(.subheadline)
                .foregroundStyle(AgyTheme.secondaryText)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AgyTheme.pageBackground)
    }

    // MARK: - 3. 辅助 Sheet 与覆层

    @ViewBuilder
    private var modelPickerSheetContent: some View {
        if appState.useNativeWorkspace, let rc = remoteController {
            ModelPickerSheetView(
                roots: rc.modelMenuRoots,
                fallbackModels: rc.models,
                activeSelection: rc.selectedModelSelection,
                activeModelLabel: appState.activeModelName,
                quotaGroups: rc.quotaGroups,
                onSelectSelection: { selection in
                    rc.selectModelSelection(selection)
                },
                onRefreshModels: {
                    rc.refreshModels()
                },
                onDismiss: {
                    showModelPickerSheet = false
                }
            )
            .preferredColorScheme(appState.appColorScheme.swiftUIScheme)
        } else {
            let fallbackOpts = appState.availableModels.map { label in
                RemoteModelOption(
                    label: label,
                    modelId: label,
                    modelEnum: 0,
                    aliasEnum: 0,
                    disabled: false,
                    isRecommended: false,
                    supportsImages: true,
                    remainingFraction: 1.0,
                    description: ""
                )
            }
            ModelPickerSheetView(
                roots: [],
                fallbackModels: fallbackOpts,
                activeSelection: nil,
                activeModelLabel: appState.activeModelName,
                quotaGroups: [],
                onSelectSelection: { sel in
                    coordinator.selectModel(sel.primaryModel.label)
                },
                onRefreshModels: {
                    coordinator.refreshModelOptions()
                },
                onDismiss: {
                    showModelPickerSheet = false
                }
            )
            .preferredColorScheme(appState.appColorScheme.swiftUIScheme)
        }
    }

    private var webLoginSheetContent: some View {
        NavigationStack {
            RemoteWebView(
                appState: appState,
                coordinator: coordinator,
                customInitialURL: AppConstants.officialPortalURL
            )
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle("登录 Google 账号")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") {
                        showWebLoginSheet = false
                        coordinator.cancelAuthLoginFlow()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        showWebLoginSheet = false
                        coordinator.cancelAuthLoginFlow()
                        if let rc = remoteController {
                            Task { await rc.startOrRefresh() }
                        }
                    }
                }
            }
        }
        .preferredColorScheme(appState.appColorScheme.swiftUIScheme)
    }

    private func toastCapsule(_ message: String) -> some View {
        Text(message)
            .font(.footnote.weight(.medium))
            .foregroundStyle(AgyTheme.primaryText)
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .agyGlassCapsule(interactive: false, tint: AgyTheme.glassSurfaceTint)
            .padding(.horizontal, 20)
    }

    // MARK: - 4. Sheet 绑定助手

    private var devicePickerBinding: Binding<Bool> {
        Binding(
            get: { remoteController?.showDevicePicker ?? false },
            set: { remoteController?.showDevicePicker = $0 }
        )
    }

    private var diffSheetBinding: Binding<Bool> {
        Binding(
            get: { remoteController?.showDiffSheet ?? false },
            set: { newVal in
                if !newVal { remoteController?.closeTurnDiff() }
            }
        )
    }

    private var filePreviewBinding: Binding<Bool> {
        Binding(
            get: { remoteController?.filePreviewState.isVisible ?? false },
            set: { newVal in
                if !newVal { remoteController?.closeFilePreview() }
            }
        )
    }

    private var subagentSheetBinding: Binding<Bool> {
        Binding(
            get: { remoteController?.showSubagentSheet ?? false },
            set: { newVal in
                if !newVal { remoteController?.closeSubagentInspector() }
            }
        )
    }

    private var revertConfirmBinding: Binding<Bool> {
        Binding(
            get: { remoteController?.revertConfirmState.isVisible ?? false },
            set: { newVal in
                if !newVal { remoteController?.dismissRevertConfirm() }
            }
        )
    }

    // MARK: - 5. 初始化、模式切换与手势

    private func bootstrapWorkspace() async {
        if remoteController == nil {
            let rc = RemoteWorkspaceController(
                appState: appState,
                proxyProvider: { [weak coordinator] in
                    coordinator?.currentProxySnapshot() ?? (nil, 0)
                },
                onRequestWebAuth: {
                    showWebLoginSheet = true
                    coordinator.beginAuthLoginFlow()
                },
                onLogoutWebCleanup: {
                    clearWebCookiesAndCache()
                }
            )
            remoteController = rc
        }

        coordinator.onProxyReady = { [weak remoteController] in
            guard let rc = remoteController, appState.useNativeWorkspace else { return }
            Task { @MainActor in
                await rc.startOrRefresh()
            }
        }
        coordinator.onAuthPageCompleted = { [weak remoteController] in
            showWebLoginSheet = false
            guard let rc = remoteController else { return }
            Task { @MainActor in
                await rc.startOrRefresh()
            }
        }
        coordinator.onRequestNativeAttachments = {
            showAttachmentPickerSheet = true
        }

        await coordinator.ensureTunnelReady()
        if appState.useNativeWorkspace, let rc = remoteController {
            await rc.startOrRefresh()
        }
    }

    private func clearWebCookiesAndCache() {
        let store = WKWebsiteDataStore.default()
        store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) { }
    }

    private func openWebLoginFlow() {
        showWebLoginSheet = true
        coordinator.beginAuthLoginFlow()
    }

    private func toggleWorkspaceMode() {
        let nextNative = !appState.useNativeWorkspace
        appState.useNativeWorkspace = nextNative
        selectedTab = .task

        if nextNative {
            appState.showToast("已切换至原生极速工作台")
            if let rc = remoteController {
                Task { await rc.startOrRefresh() }
            }
        } else {
            appState.showToast("已切回官方网页工作台")
            coordinator.loadURL(appState.activeURLString)
        }
    }

    private func dismissDrawer(_ controller: RemoteWorkspaceController) {
        withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
            controller.showConversationDrawer = false
            drawerDragOffset = 0
        }
    }

    private func hideActiveKeyboard() {
        #if canImport(UIKit)
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        #endif
    }

    private func drawerOpenDragGesture(controller: RemoteWorkspaceController) -> some Gesture {
        DragGesture(minimumDistance: 16, coordinateSpace: .local)
            .onChanged { value in
                guard !controller.showConversationDrawer,
                      value.startLocation.x < 28 else {
                    return
                }
                if drawerDragOffset == 0 {
                    guard value.translation.width > 12,
                          abs(value.translation.width) > abs(value.translation.height) * 1.15 else {
                        return
                    }
                    hideActiveKeyboard()
                }
                drawerDragOffset = max(0, min(drawerWidth, value.translation.width))
            }
            .onEnded { value in
                guard !controller.showConversationDrawer else { return }
                let dragging = drawerDragOffset > 0
                let shouldOpen = dragging && (drawerDragOffset > 68 || value.predictedEndTranslation.width > 120)
                if shouldOpen {
                    AgyHaptics.light()
                }
                withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                    if shouldOpen {
                        controller.showConversationDrawer = true
                    }
                    drawerDragOffset = 0
                }
            }
    }

    private func drawerCloseDragGesture(controller: RemoteWorkspaceController) -> some Gesture {
        DragGesture(minimumDistance: 16, coordinateSpace: .local)
            .onChanged { value in
                guard controller.showConversationDrawer else { return }
                if drawerDragOffset == 0 {
                    guard value.translation.width < -12,
                          abs(value.translation.width) > abs(value.translation.height) * 1.15 else {
                        return
                    }
                }
                drawerDragOffset = min(0, max(-drawerWidth, value.translation.width))
            }
            .onEnded { value in
                guard controller.showConversationDrawer else { return }
                let shouldClose = drawerDragOffset < -64 || value.predictedEndTranslation.width < -110
                withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                    if shouldClose {
                        controller.showConversationDrawer = false
                    }
                    drawerDragOffset = 0
                }
            }
    }

    // MARK: - 6. 媒体与文件附件选取及 9 个 / 15MB 校验

    private func handlePickCamera() {
        guard ensureAttachmentQuotaAvailable() else { return }
        #if os(iOS)
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            appState.showToast("当前设备不支持相机拍照")
            return
        }
        showCameraSheet = true
        #else
        appState.showToast("当前平台请从图库或文件选择照片")
        #endif
    }

    private func handlePickGallery() {
        guard ensureAttachmentQuotaAvailable() else { return }
        showPhotoPicker = true
    }

    private func handlePickFiles() {
        guard ensureAttachmentQuotaAvailable() else { return }
        showFileImporter = true
    }

    private func ensureAttachmentQuotaAvailable() -> Bool {
        if remainingAttachmentSlots <= 0 {
            appState.showToast("最多只能添加 \(AppConstants.maxAttachmentCount) 个附件")
            return false
        }
        return true
    }

    private func attachCapturedCameraData(_ imageData: Data) async {
        guard let item = makePendingAttachment(
            data: imageData,
            name: "photo_\(Int(Date.now.timeIntervalSince1970)).jpg",
            mime: "image/jpeg",
            isImage: true
        ) else {
            appState.showToast("拍摄照片体积超过 15MB 限制")
            return
        }
        commitAttachments([item])
    }

    private func handlePickedPhotos(_ items: [PhotosPickerItem]) async {
        var collected: [NativePendingAttachment] = []
        var skippedTooLarge = false
        let limit = max(0, remainingAttachmentSlots)

        for (idx, pickerItem) in items.prefix(limit).enumerated() {
            guard let data = try? await pickerItem.loadTransferable(type: Data.self), !data.isEmpty else {
                continue
            }
            let contentType = pickerItem.supportedContentTypes.first
            let mime = contentType?.preferredMIMEType ?? "image/jpeg"
            let ext = contentType?.preferredFilenameExtension ?? "jpg"
            let name = "image_\(Int(Date.now.timeIntervalSince1970))_\(idx + 1).\(ext)"
            if let att = makePendingAttachment(data: data, name: name, mime: mime, isImage: true) {
                collected.append(att)
            } else {
                skippedTooLarge = true
            }
        }

        if items.count > limit {
            appState.showToast("最多只能添加 \(AppConstants.maxAttachmentCount) 个附件，已自动截断")
        } else if skippedTooLarge {
            appState.showToast("部分图片体积超过 15MB，已自动跳过")
        }
        commitAttachments(collected)
    }

    private func handleFileImportResult(_ result: Result<[URL], Error>) async {
        switch result {
        case .failure(let error):
            appState.showToast("选择文件失败：\(error.localizedDescription)")
        case .success(let urls):
            guard !urls.isEmpty else { return }
            let limit = max(0, remainingAttachmentSlots)
            var collected: [NativePendingAttachment] = []
            var skippedTooLarge = false

            for url in urls.prefix(limit) {
                let didAccess = url.startAccessingSecurityScopedResource()
                defer {
                    if didAccess { url.stopAccessingSecurityScopedResource() }
                }
                guard let data = try? Data(contentsOf: url), !data.isEmpty else { continue }
                let fileName = url.lastPathComponent.isEmpty ? "attachment.bin" : url.lastPathComponent
                let utType = UTType(filenameExtension: url.pathExtension)
                let mime = utType?.preferredMIMEType ?? "application/octet-stream"
                let isImage = mime.lowercased().hasPrefix("image/") || (utType?.conforms(to: .image) ?? false)
                if let att = makePendingAttachment(data: data, name: fileName, mime: mime, isImage: isImage) {
                    collected.append(att)
                } else {
                    skippedTooLarge = true
                }
            }

            if urls.count > limit {
                appState.showToast("最多只能添加 \(AppConstants.maxAttachmentCount) 个附件，已自动截断")
            } else if skippedTooLarge {
                appState.showToast("部分文件体积超过 15MB，已自动跳过")
            }
            commitAttachments(collected)
        }
    }

    private func makePendingAttachment(
        data: Data,
        name: String,
        mime: String,
        isImage: Bool
    ) -> NativePendingAttachment? {
        guard !data.isEmpty, data.count <= AppConstants.maxAttachmentBytes else {
            return nil
        }
        let thumbURL = isImage ? makeThumbnailDataURL(from: data, fallbackMime: mime) : ""
        return NativePendingAttachment(
            id: UUID().uuidString,
            name: name,
            mime: mime,
            data: data,
            thumbnailDataURL: thumbURL,
            isImage: isImage,
            durationSec: 0
        )
    }

    private func makeThumbnailDataURL(from imageData: Data, fallbackMime: String) -> String {
        if let cgImage = AgyImageDecoder.decodeCGImage(from: imageData, maxPixelSize: 220) {
            let outData = NSMutableData()
            if let dest = CGImageDestinationCreateWithData(outData, UTType.jpeg.identifier as CFString, 1, nil) {
                let props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.72]
                CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
                if CGImageDestinationFinalize(dest), outData.length > 0 {
                    let b64 = (outData as Data).base64EncodedString()
                    return "data:image/jpeg;base64,\(b64)"
                }
            }
        }
        if imageData.count <= 120 * 1024 {
            return "data:\(fallbackMime);base64,\(imageData.base64EncodedString())"
        }
        return ""
    }

    private func commitAttachments(_ items: [NativePendingAttachment]) {
        guard !items.isEmpty else { return }
        if appState.useNativeWorkspace, let rc = remoteController {
            rc.addNativeAttachments(items)
        } else {
            coordinator.attachNativeFiles(items)
        }
    }
}

#if os(iOS)
/// iOS 相机拍照 UIImagePickerController 封装
private struct CameraCapturePickerView: UIViewControllerRepresentable {
    let onCapture: (Data) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onCapture: onCapture, onCancel: onCancel)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onCapture: (Data) -> Void
        let onCancel: () -> Void

        init(onCapture: @escaping (Data) -> Void, onCancel: @escaping () -> Void) {
            self.onCapture = onCapture
            self.onCancel = onCancel
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = info[.originalImage] as? UIImage,
               let jpeg = image.jpegData(compressionQuality: 0.86) {
                onCapture(jpeg)
            } else {
                onCancel()
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onCancel()
        }
    }
}
#endif
