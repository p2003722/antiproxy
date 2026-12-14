package top.pengyg.antiproxy.ui

import android.view.ViewGroup
import android.webkit.WebView
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.DrawerValue
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.ModalNavigationDrawer
import androidx.compose.material3.Text
import androidx.compose.material3.rememberDrawerState
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import com.kyant.backdrop.backdrops.layerBackdrop
import com.kyant.backdrop.backdrops.rememberLayerBackdrop
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.launch
import top.pengyg.antiproxy.protocol.RemoteWorkspaceController
import top.pengyg.antiproxy.speech.VoiceInputController
import top.pengyg.antiproxy.state.AppState
import top.pengyg.antiproxy.ui.components.AntigravitySettingSection
import top.pengyg.antiproxy.ui.components.AntigravitySettingsTab
import top.pengyg.antiproxy.ui.components.AttachmentPickerSheet
import top.pengyg.antiproxy.ui.components.DevicePickerSheet
import top.pengyg.antiproxy.ui.components.EdgeMistDirection
import top.pengyg.antiproxy.ui.components.LiquidGlassCapsule
import top.pengyg.antiproxy.ui.components.LiquidGlassTabBar
import top.pengyg.antiproxy.ui.components.LoadErrorCard
import top.pengyg.antiproxy.ui.components.MainTab
import top.pengyg.antiproxy.ui.components.ModelPickerSheet
import top.pengyg.antiproxy.ui.components.NativeWorkspaceView
import top.pengyg.antiproxy.ui.components.OnboardingSheet
import top.pengyg.antiproxy.ui.components.ProfileTabView
import top.pengyg.antiproxy.ui.components.ProgressiveScrollEdgeMist
import top.pengyg.antiproxy.ui.components.SettingsSheet
import top.pengyg.antiproxy.ui.components.SherpaFirstUsePromptDialog
import top.pengyg.antiproxy.ui.components.TopStatusBar
import top.pengyg.antiproxy.ui.components.VoiceInputBar
import top.pengyg.antiproxy.ui.components.VoiceRecordingOverlay
import top.pengyg.antiproxy.ui.components.WorkBuddyDrawerContent
import top.pengyg.antiproxy.ui.components.WorkspaceMoreSheet
import top.pengyg.antiproxy.ui.components.formatCompactModelBadge
import top.pengyg.antiproxy.ui.theme.LocalAgyPalette
import top.pengyg.antiproxy.web.WebCoordinator

/**
 * WorkBuddy 同款主工作台全屏页面（左侧真实侧滑抽屉 + 无边框双行顶栏 + 自适应对话流 + 悬浮全圆角大药丸输入栏）
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun MainWorkspaceScreen(
    appState: AppState,
    coordinator: WebCoordinator,
    remoteController: RemoteWorkspaceController,
    voiceController: VoiceInputController,
    showLoginWebView: Boolean,
    onRequestLogin: () -> Unit,
    onExitLoginToNative: () -> Unit,
    onToggleWorkspaceMode: () -> Unit,
    onSwitchToWeb: () -> Unit,
    onPickCamera: () -> Unit = {},
    onPickGallery: () -> Unit = {},
    onPickFiles: () -> Unit = {}
) {
    val palette = LocalAgyPalette.current
    val scope = rememberCoroutineScope()
    val density = LocalDensity.current
    val focusManager = LocalFocusManager.current
    val keyboardController = LocalSoftwareKeyboardController.current
    var selectedTab by remember { mutableStateOf(MainTab.TASKS) }
    var settingsSection by remember { mutableStateOf<AntigravitySettingSection?>(null) }
    var selectedSettingsProjectId by remember { mutableStateOf<String?>(null) }
    var showSettingsSheet by remember { mutableStateOf(false) }
    var showModelPickerSheet by remember { mutableStateOf(false) }
    var showAttachmentSheet by remember { mutableStateOf(false) }
    var showMoreSheet by remember { mutableStateOf(false) }
    var showSherpaPromptDialog by remember { mutableStateOf(false) }
    var scrollSignal by remember { mutableIntStateOf(0) }
    var inputBarHeightPx by remember { mutableIntStateOf(0) }
    var isTabBarInteracting by remember { mutableStateOf(false) }

    val showingNative = appState.useNativeWorkspace && !showLoginWebView
    val isImeVisible = WindowInsets.ime.getBottom(density) > 0
    val showFloatingTabBar = !showLoginWebView && !isImeVisible
    val showInputBar = (showingNative &&
        remoteController.selectedInstanceUuid.isNotEmpty() &&
        !remoteController.isAuthRequired) ||
        (!showingNative &&
            appState.useNativeInputBar &&
            !appState.isOnAuthPage &&
            appState.hasDetectedRemoteInput)
    val currentPageBg by rememberUpdatedState(palette.pageBackground)
    val backdrop = rememberLayerBackdrop {
        drawRect(currentPageBg)
        drawContent()
    }
    val navBarBottomDp = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()
    val imeBottomDp = with(density) { WindowInsets.ime.getBottom(density).toDp() }
    val bottomSystemInsetDp = maxOf(navBarBottomDp, imeBottomDp)
    val inputBarDp = if (showInputBar) {
        with(density) { inputBarHeightPx.toDp() }
    } else {
        0.dp
    }
    val tabBarReserveDp = if (showFloatingTabBar) 70.dp else 0.dp
    val nativeBottomOverlayDp = bottomSystemInsetDp + tabBarReserveDp + inputBarDp

    LaunchedEffect(showLoginWebView) {
        if (showLoginWebView && selectedTab != MainTab.TASKS) {
            selectedTab = MainTab.TASKS
        }
    }

    BackHandler(
        enabled = !showLoginWebView &&
            !remoteController.showConversationDrawer &&
            !remoteController.showDevicePicker &&
            !remoteController.showDiffSheet &&
            !showSettingsSheet &&
            !showModelPickerSheet &&
            !showAttachmentSheet &&
            !showMoreSheet &&
            !appState.showOnboardingSheet &&
            selectedTab != MainTab.TASKS
    ) {
        if (selectedTab == MainTab.SETTINGS && (settingsSection != null || selectedSettingsProjectId != null)) {
            settingsSection = null
            selectedSettingsProjectId = null
        } else {
            selectedTab = MainTab.TASKS
        }
    }

    val drawerState = rememberDrawerState(initialValue = DrawerValue.Closed)
    LaunchedEffect(remoteController.showConversationDrawer) {
        val targetOpen = remoteController.showConversationDrawer
        if (targetOpen) {
            focusManager.clearFocus(force = true)
            keyboardController?.hide()
            if (drawerState.currentValue != DrawerValue.Open) {
                drawerState.open()
            }
        } else if (drawerState.currentValue != DrawerValue.Closed) {
            drawerState.close()
        }
    }
    LaunchedEffect(drawerState) {
        snapshotFlow { drawerState.targetValue }
            .collect { target ->
                if (target == DrawerValue.Open) {
                    focusManager.clearFocus(force = true)
                    keyboardController?.hide()
                }
            }
    }
    LaunchedEffect(drawerState) {
        snapshotFlow { drawerState.currentValue }
            .drop(1)
            .collect { value ->
                val isOpen = value == DrawerValue.Open
                if (isOpen) {
                    focusManager.clearFocus(force = true)
                    keyboardController?.hide()
                }
                if (remoteController.showConversationDrawer != isOpen) {
                    remoteController.showConversationDrawer = isOpen
                }
            }
    }
    LaunchedEffect(selectedTab, showModelPickerSheet, showMoreSheet, remoteController.showDevicePicker) {
        if (selectedTab != MainTab.TASKS || showModelPickerSheet || showMoreSheet || remoteController.showDevicePicker) {
            focusManager.clearFocus(force = true)
            keyboardController?.hide()
        }
    }

    ModalNavigationDrawer(
        drawerState = drawerState,
        gesturesEnabled = showingNative && selectedTab == MainTab.TASKS && !isTabBarInteracting,
        scrimColor = if (palette.isDark) Color.Black.copy(alpha = 0.56f) else Color.Black.copy(alpha = 0.24f),
        drawerContent = {
            WorkBuddyDrawerContent(
                controller = remoteController,
                onDismissDrawer = {
                    remoteController.showConversationDrawer = false
                },
                onOpenSettings = { showSettingsSheet = true },
                onSwitchToWeb = onSwitchToWeb
            )
        }
    ) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(palette.pageBackground)
        ) {
            // 1. 底层背景采样源：包含任务主工作台以及覆盖在其上的设置/个人页，供底部液态玻璃实时折射采样
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .layerBackdrop(backdrop)
            ) {
                if (showingNative) {
                    val workspaceBackdrop = rememberLayerBackdrop {
                        drawRect(currentPageBg)
                        drawContent()
                    }
                    val statusBarTopDp = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()

                    Box(modifier = Modifier.fillMaxSize()) {
                        // 原生工作台采样源层：正文延伸至悬浮顶栏与底部输入舱下方，提供实时折射样本
                        Box(
                            modifier = Modifier
                                .fillMaxSize()
                                .layerBackdrop(workspaceBackdrop)
                        ) {
                            NativeWorkspaceView(
                                appState = appState,
                                controller = remoteController,
                                scrollSignal = scrollSignal,
                                onRequestLogin = onRequestLogin,
                                onSwitchToWeb = onSwitchToWeb,
                                onOpenSettings = { showSettingsSheet = true },
                                topContentPadding = statusBarTopDp + 58.dp,
                                bottomContentPadding = nativeBottomOverlayDp,
                                modifier = Modifier.fillMaxSize()
                            )
                        }

                        // 顶部渐隐柔雾护盾 + 悬浮液态玻璃顶栏
                        ProgressiveScrollEdgeMist(
                            direction = EdgeMistDirection.TOP,
                            edgeColor = palette.pageBackground,
                            modifier = Modifier
                                .align(Alignment.TopCenter)
                                .fillMaxWidth()
                                .height(statusBarTopDp + 74.dp)
                        )

                        TopStatusBar(
                            appState = appState,
                            coordinator = coordinator,
                            onOpenSettings = { showSettingsSheet = true },
                            remoteController = remoteController,
                            isShowingWebLogin = showLoginWebView,
                            onToggleWorkspaceMode = onToggleWorkspaceMode,
                            onScrollToApproval = { scrollSignal++ },
                            onOpenModelPicker = { showModelPickerSheet = true },
                            onOpenMoreMenu = { showMoreSheet = true },
                            glassBackdrop = workspaceBackdrop,
                            modifier = Modifier
                                .align(Alignment.TopCenter)
                                .statusBarsPadding()
                        )

                        AnimatedVisibility(
                            visible = showInputBar,
                            enter = slideInVertically(initialOffsetY = { it / 2 }) + fadeIn(),
                            exit = slideOutVertically(targetOffsetY = { it / 2 }) + fadeOut(),
                            modifier = Modifier
                                .align(Alignment.BottomCenter)
                                .imePadding()
                        ) {
                            Column(modifier = Modifier.fillMaxWidth()) {
                                VoiceInputBar(
                                    appState = appState,
                                    voiceController = voiceController,
                                    coordinator = coordinator,
                                    nativeMode = true,
                                    isNativeRunning = remoteController.isRunning(),
                                    isNativeSending = remoteController.isSending,
                                    nativeAttachments = remoteController.toRemoteAttachments(),
                                    onNativeSend = { text ->
                                        scope.launch { remoteController.sendMessage(text) }
                                    },
                                    onNativeStop = {
                                        scope.launch { remoteController.cancelGeneration() }
                                    },
                                    onNativePickAttachment = {
                                        coordinator.triggerAttachmentPicker()
                                    },
                                    onNativeRemoveAttachment = { index ->
                                        remoteController.removeNativeAttachment(index)
                                    },
                                    onNativeSelectModel = { label ->
                                        remoteController.selectModelByLabel(label)
                                    },
                                    onNativeRefreshModels = {
                                        remoteController.refreshModels()
                                    },
                                    modelBadgeText = formatCompactModelBadge(
                                        selectedSelection = remoteController.selectedModelSelection,
                                        selectedModel = remoteController.selectedModel,
                                        families = remoteController.modelFamilies,
                                        fallbackName = appState.activeModelName
                                    ),
                                    onNativeOpenModelPicker = {
                                        showModelPickerSheet = true
                                    },
                                    onOpenAttachmentSheet = {
                                        showAttachmentSheet = true
                                    },
                                    onPromptSherpaFirstUse = {
                                        showSherpaPromptDialog = true
                                    },
                                    onNativeVoiceAudioCaptured = { wavBytes, durationSec, fileName ->
                                        scope.launch {
                                            remoteController.handleRecordedVoiceAudio(
                                                wavBytes = wavBytes,
                                                durationSec = durationSec,
                                                fileName = fileName,
                                                autoSend = appState.autoSendOnVoiceRelease
                                            )
                                        }
                                    },
                                    prefillDraft = remoteController.draftPrefillRequest,
                                    onConsumePrefillDraft = { nonce ->
                                        remoteController.consumeDraftPrefill(nonce)
                                    },
                                    isImeVisible = isImeVisible,
                                    transparentBackdrop = true,
                                    glassBackdrop = workspaceBackdrop,
                                    modifier = Modifier.onGloballyPositioned { coords ->
                                        inputBarHeightPx = coords.size.height
                                    }
                                )
                                // 输入舱下方至屏幕底边（含悬浮底栏与系统导航栏）：接缝处浓雾防止漏字，底栏后方渐弱透出背景纹理供玻璃折射
                                Box(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .background(
                                            androidx.compose.ui.graphics.Brush.verticalGradient(
                                                0f to palette.pageBackground.copy(alpha = 0.98f),
                                                0.32f to palette.pageBackground.copy(alpha = 0.86f),
                                                1f to palette.pageBackground.copy(alpha = 0.30f)
                                            )
                                        )
                                        .navigationBarsPadding()
                                        .height(if (showFloatingTabBar) 70.dp else 0.dp)
                                )
                            }
                        }
                    }
                } else {
                    Column(
                        modifier = Modifier
                            .fillMaxSize()
                            .statusBarsPadding()
                            .navigationBarsPadding()
                            .imePadding()
                    ) {
                        TopStatusBar(
                            appState = appState,
                            coordinator = coordinator,
                            onOpenSettings = { showSettingsSheet = true },
                            remoteController = remoteController,
                            isShowingWebLogin = showLoginWebView,
                            onToggleWorkspaceMode = onToggleWorkspaceMode,
                            onScrollToApproval = { scrollSignal++ },
                            onOpenModelPicker = { showModelPickerSheet = true },
                            onOpenMoreMenu = { showMoreSheet = true }
                        )

                        Box(
                            modifier = Modifier
                                .weight(1f)
                                .fillMaxWidth()
                        ) {
                            Column(modifier = Modifier.fillMaxSize()) {
                                if (showLoginWebView) {
                                    Row(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .background(palette.surfaceElevated)
                                            .padding(horizontal = 14.dp, vertical = 8.dp),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                                    ) {
                                        Text(
                                            text = "请在此完成 Google 账号登录，授权后将自动返回原生工作台",
                                            fontSize = 12.sp,
                                            color = palette.secondaryText,
                                            modifier = Modifier.weight(1f)
                                        )
                                        Text(
                                            text = "返回原生",
                                            fontSize = 12.sp,
                                            fontWeight = FontWeight.Medium,
                                            color = palette.primaryText,
                                            modifier = Modifier
                                                .clip(CircleShape)
                                                .background(palette.surfaceGroup)
                                                .border(0.6.dp, palette.border, CircleShape)
                                                .clickable { onExitLoginToNative() }
                                                .padding(horizontal = 10.dp, vertical = 4.dp)
                                        )
                                    }
                                }

                                Box(
                                    modifier = Modifier
                                        .weight(1f)
                                        .fillMaxWidth()
                                ) {
                                    var mountedWebView by remember { mutableStateOf<WebView?>(null) }

                                    AndroidView(
                                        factory = { ctx ->
                                            WebView(ctx).apply {
                                                layoutParams = ViewGroup.LayoutParams(
                                                    ViewGroup.LayoutParams.MATCH_PARENT,
                                                    ViewGroup.LayoutParams.MATCH_PARENT
                                                )
                                                coordinator.attachWebView(this)
                                                mountedWebView = this
                                            }
                                        },
                                        modifier = Modifier.fillMaxSize()
                                    )

                                    DisposableEffect(Unit) {
                                        onDispose {
                                            mountedWebView?.let { coordinator.detachWebView(it) }
                                            mountedWebView = null
                                        }
                                    }

                                    if (appState.isPageLoading && appState.pageProgress > 0.02f && appState.pageProgress < 0.90f) {
                                        Box(
                                            modifier = Modifier
                                                .fillMaxWidth(appState.pageProgress.coerceIn(0.02f, 0.90f))
                                                .height(1.5.dp)
                                                .align(Alignment.TopStart)
                                                .background(palette.brandAccent)
                                        )
                                    }
                                }
                            }

                            appState.pageLoadError?.let { errText ->
                                Box(
                                    modifier = Modifier.fillMaxSize(),
                                    contentAlignment = Alignment.Center
                                ) {
                                    LoadErrorCard(
                                        errorText = errText,
                                        protocolType = appState.proxyConfig.protocolType,
                                        onOpenSettings = { showSettingsSheet = true },
                                        onRetry = {
                                            scope.launch {
                                                coordinator.applyProxyAndLoad(appState.proxyConfig)
                                            }
                                        }
                                    )
                                }
                            }
                        }

                        AnimatedVisibility(
                            visible = showInputBar,
                            enter = slideInVertically(initialOffsetY = { it / 2 }) + fadeIn(),
                            exit = slideOutVertically(targetOffsetY = { it / 2 }) + fadeOut()
                        ) {
                            VoiceInputBar(
                                appState = appState,
                                voiceController = voiceController,
                                coordinator = coordinator,
                                nativeMode = false,
                                isNativeRunning = remoteController.isRunning(),
                                isNativeSending = remoteController.isSending,
                                nativeAttachments = remoteController.toRemoteAttachments(),
                                onNativeSend = { text ->
                                    scope.launch { remoteController.sendMessage(text) }
                                },
                                onNativeStop = {
                                    scope.launch { remoteController.cancelGeneration() }
                                },
                                onNativePickAttachment = {
                                    coordinator.triggerAttachmentPicker()
                                },
                                onNativeRemoveAttachment = { index ->
                                    remoteController.removeNativeAttachment(index)
                                },
                                onNativeSelectModel = { label ->
                                    remoteController.selectModelByLabel(label)
                                },
                                onNativeRefreshModels = {
                                    remoteController.refreshModels()
                                },
                                modelBadgeText = formatCompactModelBadge(
                                    selectedSelection = remoteController.selectedModelSelection,
                                    selectedModel = remoteController.selectedModel,
                                    families = remoteController.modelFamilies,
                                    fallbackName = appState.activeModelName
                                ),
                                onNativeOpenModelPicker = {
                                    showModelPickerSheet = true
                                },
                                onOpenAttachmentSheet = {
                                    showAttachmentSheet = true
                                },
                                onPromptSherpaFirstUse = {
                                    showSherpaPromptDialog = true
                                },
                                onNativeVoiceAudioCaptured = { wavBytes, durationSec, fileName ->
                                    scope.launch {
                                        remoteController.handleRecordedVoiceAudio(
                                            wavBytes = wavBytes,
                                            durationSec = durationSec,
                                            fileName = fileName,
                                            autoSend = appState.autoSendOnVoiceRelease
                                        )
                                    }
                                }
                            )
                        }

                        if (showFloatingTabBar) {
                            Spacer(modifier = Modifier.height(70.dp))
                        }
                    }
                }

                // 1.5 非任务分栏时覆盖呈现「设置」或「我的」，保活底层任务页滚动位置与输入框草稿
                if (selectedTab != MainTab.TASKS && !showLoginWebView) {
                    val coverInteraction = remember { MutableInteractionSource() }
                    Box(
                        modifier = Modifier
                            .fillMaxSize()
                            .background(palette.pageBackground)
                            .clickable(interactionSource = coverInteraction, indication = null) {}
                            .statusBarsPadding()
                            .imePadding()
                    ) {
                        when (selectedTab) {
                            MainTab.SETTINGS -> {
                                AntigravitySettingsTab(
                                    appState = appState,
                                    controller = remoteController,
                                    activeSection = settingsSection,
                                    onSelectSection = { sec ->
                                        settingsSection = sec
                                        if (sec != null) selectedSettingsProjectId = null
                                    },
                                    activeProjectId = selectedSettingsProjectId,
                                    onSelectProject = { pid ->
                                        selectedSettingsProjectId = pid
                                        if (pid != null) settingsSection = null
                                    },
                                    onOpenModelPicker = { showModelPickerSheet = true },
                                    onToggleWorkspaceMode = onToggleWorkspaceMode,
                                    modifier = Modifier.fillMaxSize()
                                )
                            }
                            MainTab.PROFILE -> {
                                ProfileTabView(
                                    appState = appState,
                                    coordinator = coordinator,
                                    controller = remoteController,
                                    sherpaModelManager = voiceController.sherpaModelManager,
                                    onRequestLogin = {
                                        selectedTab = MainTab.TASKS
                                        onRequestLogin()
                                    },
                                    onOpenProxySettings = { showSettingsSheet = true },
                                    onToggleWorkspaceMode = onToggleWorkspaceMode,
                                    onReopenOnboarding = { appState.showOnboardingSheet = true },
                                    modifier = Modifier.fillMaxSize()
                                )
                            }
                            MainTab.TASKS -> Unit
                        }
                    }
                }
            }

            // 1.8 iOS 26 液态玻璃三栏悬浮底部 TabBar（置于 layerBackdrop 容器之外的同级前景，避免自采样循环）
            AnimatedVisibility(
                visible = showFloatingTabBar,
                enter = slideInVertically(initialOffsetY = { it }) + fadeIn(),
                exit = slideOutVertically(targetOffsetY = { it }) + fadeOut(),
                modifier = Modifier.align(Alignment.BottomCenter)
            ) {
                LiquidGlassTabBar(
                    selectedTab = selectedTab,
                    backdrop = backdrop,
                    hasTaskBadge = appState.hasPendingApproval,
                    onSelectTab = { targetTab ->
                        focusManager.clearFocus()
                        keyboardController?.hide()
                        selectedTab = targetTab
                    },
                    onReselectTab = { targetTab ->
                        focusManager.clearFocus()
                        keyboardController?.hide()
                        when (targetTab) {
                            MainTab.SETTINGS -> {
                                settingsSection = null
                                selectedSettingsProjectId = null
                            }
                            MainTab.TASKS -> scrollSignal++
                            MainTab.PROFILE -> Unit
                        }
                    },
                    onInteractingChange = { isTabBarInteracting = it }
                )
            }

        // 2. 顶部灵动液态玻璃轻提示 Toast（位于顶栏正下方，不遮挡会话标题）
        AnimatedVisibility(
            visible = appState.toastMessage != null,
            enter = slideInVertically(initialOffsetY = { -it }) + scaleIn(initialScale = 0.92f) + fadeIn(),
            exit = slideOutVertically(targetOffsetY = { -it }) + scaleOut(targetScale = 0.92f) + fadeOut(),
            modifier = Modifier
                .align(Alignment.TopCenter)
                .statusBarsPadding()
                .padding(top = 62.dp, start = 18.dp, end = 18.dp)
        ) {
            val msg = appState.toastMessage.orEmpty()
            LiquidGlassCapsule(
                backdrop = backdrop,
                tintColor = if (palette.isDark) Color(0xFF282B36).copy(alpha = 0.68f)
                else Color(0xFFFFFFFF).copy(alpha = 0.72f),
                contentPaddingHorizontal = 14.dp,
                contentPaddingVertical = 7.dp
            ) {
                Text(
                    text = msg,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Medium,
                    color = palette.primaryText
                )
            }
        }

        // 3. 中央实时语音声波浮卡（录制中与离线转写期间平滑过渡）
        AnimatedVisibility(
            visible = voiceController.isRecording || voiceController.isTranscribing,
            enter = scaleIn(initialScale = 0.92f) + fadeIn(),
            exit = scaleOut(targetScale = 0.92f) + fadeOut(),
            modifier = Modifier.fillMaxSize()
        ) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(Color.Black.copy(alpha = 0.16f)),
                contentAlignment = Alignment.Center
            ) {
                VoiceRecordingOverlay(voiceController = voiceController)
            }
        }
        }
    }

    // 4. 设置面板 BottomSheet
    if (showSettingsSheet) {
        val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
        ModalBottomSheet(
            onDismissRequest = { showSettingsSheet = false },
            sheetState = sheetState,
            containerColor = palette.sheetBackground,
            dragHandle = null
        ) {
            SettingsSheet(
                appState = appState,
                coordinator = coordinator,
                onDismiss = { showSettingsSheet = false },
                onReopenOnboarding = {
                    showSettingsSheet = false
                    scope.launch {
                        delay(220L)
                        appState.showOnboardingSheet = true
                    }
                }
            )
        }
    }

    // 5. 首次使用指引 BottomSheet
    if (appState.showOnboardingSheet) {
        val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
        ModalBottomSheet(
            onDismissRequest = { appState.completeOnboarding() },
            sheetState = sheetState,
            containerColor = palette.sheetBackground,
            dragHandle = null
        ) {
            OnboardingSheet(
                appState = appState,
                coordinator = coordinator,
                onDismiss = { appState.completeOnboarding() }
            )
        }
    }

    // 6. 多级模型与思考深度选择器 BottomSheet（含完整 Claude 额度及用量明细）
    if (showModelPickerSheet) {
        val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
        ModalBottomSheet(
            onDismissRequest = { showModelPickerSheet = false },
            sheetState = sheetState,
            containerColor = palette.sheetBackground,
            shape = RoundedCornerShape(topStart = 24.dp, topEnd = 24.dp),
            dragHandle = null
        ) {
            ModelPickerSheet(
                roots = remoteController.modelMenuRoots,
                fallbackModels = remoteController.models,
                activeSelection = remoteController.selectedModelSelection,
                activeModelLabel = appState.activeModelName,
                quotaGroups = remoteController.quotaGroups,
                onSelectSelection = { sel ->
                    remoteController.selectModelSelection(sel)
                    appState.showToast("已切换模型：${sel.compactBadge}")
                },
                onRefreshModels = {
                    remoteController.refreshModels()
                },
                onDismiss = { showModelPickerSheet = false }
            )
        }
    }

    // 7. 底部「选择设备」弹窗
    if (remoteController.showDevicePicker) {
        val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
        ModalBottomSheet(
            onDismissRequest = { remoteController.showDevicePicker = false },
            sheetState = sheetState,
            containerColor = palette.sheetBackground,
            shape = RoundedCornerShape(topStart = 24.dp, topEnd = 24.dp),
            dragHandle = null
        ) {
            DevicePickerSheet(
                controller = remoteController,
                onDismiss = { remoteController.showDevicePicker = false }
            )
        }
    }

    // 8. 点击「+」弹出的附件抽屉（拍照 / 图库多选 / 文件多选）
    if (showAttachmentSheet) {
        val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
        val currentAttachCount = if (showingNative) {
            remoteController.pendingAttachments.size
        } else {
            appState.pendingAttachments.size
        }
        ModalBottomSheet(
            onDismissRequest = { showAttachmentSheet = false },
            sheetState = sheetState,
            containerColor = palette.sheetBackground,
            shape = RoundedCornerShape(topStart = 24.dp, topEnd = 24.dp),
            dragHandle = null
        ) {
            AttachmentPickerSheet(
                currentCount = currentAttachCount,
                onPickCamera = onPickCamera,
                onPickGallery = onPickGallery,
                onPickFiles = onPickFiles,
                onDismiss = { showAttachmentSheet = false }
            )
        }
    }

    // 9. 定制「更多操作」底部圆角分组弹窗（替代系统默认 DropdownMenu）
    if (showMoreSheet) {
        val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
        ModalBottomSheet(
            onDismissRequest = { showMoreSheet = false },
            sheetState = sheetState,
            containerColor = palette.sheetBackground,
            shape = RoundedCornerShape(topStart = 24.dp, topEnd = 24.dp),
            dragHandle = null
        ) {
            WorkspaceMoreSheet(
                appState = appState,
                controller = remoteController,
                onMeasureLatency = {
                    scope.launch { coordinator.refreshLatency() }
                },
                onOpenModelPicker = { showModelPickerSheet = true },
                onRefreshSync = {
                    scope.launch {
                        remoteController.startOrRefresh()
                        coordinator.refreshLatency()
                    }
                },
                onToggleWorkspaceMode = onToggleWorkspaceMode,
                onOpenSettings = { showSettingsSheet = true },
                onDismiss = { showMoreSheet = false }
            )
        }
    }

    // 10. 首次使用语音时弹出的 Sherpa-ONNX 离线模型按需下载提示弹窗
    if (showSherpaPromptDialog) {
        SherpaFirstUsePromptDialog(
            appState = appState,
            modelManager = voiceController.sherpaModelManager,
            onDismiss = { showSherpaPromptDialog = false }
        )
    }
}
