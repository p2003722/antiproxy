package top.pengyg.antiproxy.ui

import android.view.ViewGroup
import android.webkit.WebView
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import top.pengyg.antiproxy.speech.VoiceInputController
import top.pengyg.antiproxy.state.AppState
import top.pengyg.antiproxy.ui.components.LoadErrorCard
import top.pengyg.antiproxy.ui.components.OnboardingSheet
import top.pengyg.antiproxy.ui.components.SettingsSheet
import top.pengyg.antiproxy.ui.components.TopStatusBar
import top.pengyg.antiproxy.ui.components.VoiceInputBar
import top.pengyg.antiproxy.ui.components.VoiceRecordingOverlay
import top.pengyg.antiproxy.ui.theme.LocalAgyPalette
import top.pengyg.antiproxy.web.WebCoordinator

/**
 * 主工作台全屏页面（紧凑顶栏 + 全幅 WebView + 悬浮双模输入岛 + 异常卡片 + 录音浮层 + 设置/引导 Sheet）
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun MainWorkspaceScreen(
    appState: AppState,
    coordinator: WebCoordinator,
    voiceController: VoiceInputController
) {
    val palette = LocalAgyPalette.current
    val scope = rememberCoroutineScope()
    var showSettingsSheet by remember { mutableStateOf(false) }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(palette.pageBackground)
            .statusBarsPadding()
    ) {
        // 1. 底层全幅布局：顶部窄状态栏 + 全幅远程 WebView
        Column(modifier = Modifier.fillMaxSize()) {
            TopStatusBar(
                appState = appState,
                coordinator = coordinator,
                onOpenSettings = { showSettingsSheet = true }
            )

            Box(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxWidth()
            ) {
                AndroidView(
                    factory = { ctx ->
                        WebView(ctx).apply {
                            layoutParams = ViewGroup.LayoutParams(
                                ViewGroup.LayoutParams.MATCH_PARENT,
                                ViewGroup.LayoutParams.MATCH_PARENT
                            )
                            coordinator.attachWebView(this)
                        }
                    },
                    modifier = Modifier.fillMaxSize()
                )

                // 顶部 1.5dp 极细单色进度丝（到达 90% 自动隐退）
                if (appState.isPageLoading && appState.pageProgress > 0.02f && appState.pageProgress < 0.90f) {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth(appState.pageProgress.coerceIn(0.02f, 0.90f))
                            .height(1.5.dp)
                            .align(Alignment.TopStart)
                            .background(palette.primaryText.copy(alpha = 0.65f))
                    )
                }
            }
        }

        // 2. 顶部轻提示 Toast 与底部悬浮输入岛（自动随导航栏与软键盘抬起）
        Box(
            modifier = Modifier
                .fillMaxSize()
                .navigationBarsPadding()
                .imePadding()
        ) {
            AnimatedVisibility(
                visible = appState.toastMessage != null,
                enter = slideInVertically(initialOffsetY = { -it }) + fadeIn(),
                exit = slideOutVertically(targetOffsetY = { -it }) + fadeOut(),
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .padding(top = 56.dp, start = 18.dp, end = 18.dp)
            ) {
                val msg = appState.toastMessage.orEmpty()
                Text(
                    text = msg,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Medium,
                    color = palette.onAccentText,
                    modifier = Modifier
                        .shadow(elevation = 10.dp, shape = CircleShape, ambientColor = Color.Black.copy(alpha = 0.14f))
                        .clip(CircleShape)
                        .background(palette.accentFill.copy(alpha = 0.92f))
                        .padding(horizontal = 14.dp, vertical = 7.dp)
                )
            }

            AnimatedVisibility(
                visible = appState.useNativeInputBar && !appState.isOnAuthPage && appState.hasDetectedRemoteInput,
                enter = slideInVertically(initialOffsetY = { it / 2 }) + fadeIn(),
                exit = slideOutVertically(targetOffsetY = { it / 2 }) + fadeOut(),
                modifier = Modifier.align(Alignment.BottomCenter)
            ) {
                VoiceInputBar(
                    appState = appState,
                    voiceController = voiceController,
                    coordinator = coordinator
                )
            }
        }

        // 3. 断网或代理受阻卡片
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

        // 4. 中央实时语音声波浮卡
        AnimatedVisibility(
            visible = voiceController.isRecording,
            enter = scaleIn(initialScale = 0.92f) + fadeIn(),
            exit = scaleOut(targetScale = 0.92f) + fadeOut(),
            modifier = Modifier.fillMaxSize()
        ) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(Color.Black.copy(alpha = 0.12f)),
                contentAlignment = Alignment.Center
            ) {
                VoiceRecordingOverlay(voiceController = voiceController)
            }
        }
    }

    // 5. 设置面板 BottomSheet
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

    // 6. 首次使用指引 BottomSheet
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
}
