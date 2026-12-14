package top.pengyg.antiproxy.ui.components

import android.content.ClipboardManager
import android.content.Context
import android.graphics.BitmapFactory
import android.util.Base64
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.FolderOpen
import androidx.compose.material.icons.outlined.PhotoCamera
import androidx.compose.material.icons.outlined.PhotoLibrary
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.ArrowUpward
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.Keyboard
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material.icons.rounded.Stop
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import top.pengyg.antiproxy.common.AppConstants
import top.pengyg.antiproxy.model.RemoteAttachment
import top.pengyg.antiproxy.speech.VoiceCaptureResult
import top.pengyg.antiproxy.speech.VoiceInputController
import top.pengyg.antiproxy.state.AppState
import top.pengyg.antiproxy.ui.theme.LocalAgyPalette
import top.pengyg.antiproxy.util.Haptics
import top.pengyg.antiproxy.web.WebCoordinator

/**
 * WorkBuddy 同款一体式实体圆角输入舱（内部集成待发附件缩略图 + 文本/语音输入区 + 底部声波/模型/+附件/发送停止工具行）
 */
@Composable
fun VoiceInputBar(
    appState: AppState,
    voiceController: VoiceInputController,
    coordinator: WebCoordinator,
    modifier: Modifier = Modifier,
    nativeMode: Boolean = false,
    isNativeRunning: Boolean = false,
    isNativeSending: Boolean = false,
    nativeAttachments: List<RemoteAttachment> = emptyList(),
    onNativeSend: (String) -> Unit = {},
    onNativeStop: () -> Unit = {},
    onNativePickAttachment: () -> Unit = {},
    onNativeRemoveAttachment: (Int) -> Unit = {},
    onNativeSelectModel: (String) -> Unit = {},
    onNativeRefreshModels: () -> Unit = {},
    modelBadgeText: String = "",
    onNativeOpenModelPicker: () -> Unit = {},
    onOpenAttachmentSheet: () -> Unit = {},
    onNativeVoiceAudioCaptured: (ByteArray, Int, String) -> Unit = { _, _, _ -> },
    prefillDraft: Pair<Long, String>? = null,
    onConsumePrefillDraft: (Long) -> Unit = {},
    isImeVisible: Boolean = false,
    transparentBackdrop: Boolean = false
) {
    val palette = LocalAgyPalette.current
    val context = LocalContext.current
    val density = LocalDensity.current
    val focusManager = LocalFocusManager.current
    val keyboardController = LocalSoftwareKeyboardController.current
    val scope = rememberCoroutineScope()

    var isVoiceHoldMode by remember { mutableStateOf(false) }
    var draftText by remember { mutableStateOf("") }
    var showModelMenu by remember { mutableStateOf(false) }
    val focusRequester = remember { FocusRequester() }

    LaunchedEffect(prefillDraft) {
        val req = prefillDraft ?: return@LaunchedEffect
        isVoiceHoldMode = false
        draftText = req.second
        onConsumePrefillDraft(req.first)
        delay(80)
        runCatching { focusRequester.requestFocus() }
        keyboardController?.show()
    }

    val cancelThresholdPx = remember(density) {
        with(density) { AppConstants.CANCEL_SLIDE_THRESHOLD_DP.dp.toPx() }
    }

    val modelOptions = if (appState.availableModels.isNotEmpty()) {
        appState.availableModels
    } else {
        AppConstants.DEFAULT_FALLBACK_MODELS
    }
    val displayedAttachments = if (nativeMode) nativeAttachments else appState.pendingAttachments

    val canSend = !isVoiceHoldMode &&
        (draftText.trim().isNotEmpty() || (nativeMode && displayedAttachments.isNotEmpty()))

    fun openAttachmentDrawer() {
        focusManager.clearFocus(force = true)
        keyboardController?.hide()
        onOpenAttachmentSheet()
    }

    fun openModelMenu() {
        focusManager.clearFocus(force = true)
        keyboardController?.hide()
        if (nativeMode) {
            onNativeOpenModelPicker()
        } else {
            coordinator.openRemoteModelMenu()
            showModelMenu = true
        }
    }

    fun submitDraft() {
        val text = draftText.trim()
        val hasAtt = nativeMode && displayedAttachments.isNotEmpty()
        if ((text.isEmpty() && !hasAtt) || (nativeMode && isNativeSending)) return
        if (nativeMode) {
            onNativeSend(text)
        } else {
            coordinator.sendMessageToRemote(text, autoSubmit = true)
        }
        draftText = ""
        Haptics.success(context)
    }

    // 软键盘弹出或非透明底栏时使用实色页面托底，彻底消除底层文字从输入舱四周漏出
    val useSolidDockBackdrop = isImeVisible || !transparentBackdrop
    val cardShape = RoundedCornerShape(22.dp)
    val cardBg = if (palette.isDark) Color(0xFF212126) else Color(0xFFF4F5F8)
    val cardBorder = when {
        voiceController.isRecording && voiceController.isCancellingBySlideUp ->
            palette.statusRed.copy(alpha = 0.65f)
        voiceController.isRecording -> palette.brandAccent.copy(alpha = 0.65f)
        else -> palette.border
    }

    val activeLabel = if (nativeMode && modelBadgeText.isNotEmpty()) {
        modelBadgeText
    } else {
        appState.activeModelName.ifEmpty { "选择模型" }
    }

    Column(
        modifier = modifier.fillMaxWidth()
    ) {
        // 顶部轻柔渐隐过渡带，让对话流与输入舱自然衔接不生硬
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(10.dp)
                .background(
                    Brush.verticalGradient(
                        colors = listOf(
                            Color.Transparent,
                            if (useSolidDockBackdrop) palette.pageBackground else palette.pageBackground.copy(alpha = 0.72f)
                        )
                    )
                )
        )

        Box(
            modifier = Modifier
                .fillMaxWidth()
                .then(
                    if (useSolidDockBackdrop) {
                        Modifier.background(palette.pageBackground)
                    } else {
                        Modifier.background(
                            Brush.verticalGradient(
                                colors = listOf(
                                    palette.pageBackground.copy(alpha = 0.72f),
                                    Color.Transparent
                                )
                            )
                        )
                    }
                )
                .padding(start = 14.dp, end = 14.dp, top = 2.dp, bottom = 10.dp)
        ) {
            // WorkBuddy 一体式实体圆角大卡片（附件 + 输入 + 底部工具行全部收拢在内）
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .shadow(
                        elevation = if (palette.isDark) 6.dp else 4.dp,
                        shape = cardShape,
                        ambientColor = Color.Black.copy(alpha = if (palette.isDark) 0.42f else 0.08f),
                        spotColor = Color.Black.copy(alpha = if (palette.isDark) 0.45f else 0.10f)
                    )
                    .clip(cardShape)
                    .background(cardBg)
                    .border(0.7.dp, cardBorder, cardShape)
                    .padding(start = 14.dp, end = 10.dp, top = 11.dp, bottom = 9.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                // 1. 卡片内置待发附件缩略图区（不再飘在外面透字）
                if (displayedAttachments.isNotEmpty()) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .horizontalScroll(rememberScrollState()),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        displayedAttachments.forEachIndexed { idx, item ->
                            AttachmentThumbnailItem(
                                item = item,
                                onRemove = {
                                    if (nativeMode) {
                                        onNativeRemoveAttachment(idx)
                                    } else {
                                        coordinator.removeAttachment(idx)
                                    }
                                }
                            )
                        }
                    }
                }

                // 2. 中部输入区（打字框或按住说话条）
                if (!isVoiceHoldMode) {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .heightIn(min = 26.dp, max = 116.dp)
                            .padding(end = 4.dp),
                        contentAlignment = Alignment.CenterStart
                    ) {
                        if (draftText.isEmpty()) {
                            Text(
                                text = "发消息...",
                                fontSize = 15.5.sp,
                                color = palette.tertiaryText,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                        BasicTextField(
                            value = draftText,
                            onValueChange = { draftText = it },
                            textStyle = TextStyle(
                                fontSize = 15.5.sp,
                                lineHeight = 22.sp,
                                color = palette.primaryText
                            ),
                            cursorBrush = SolidColor(palette.brandAccent),
                            maxLines = 5,
                            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Send),
                            keyboardActions = KeyboardActions(onSend = { submitDraft() }),
                            modifier = Modifier
                                .fillMaxWidth()
                                .focusRequester(focusRequester)
                        )
                    }
                } else {
                    val active = voiceController.isRecording
                    val cancelling = voiceController.isCancellingBySlideUp
                    val surfaceBg = when {
                        active && cancelling -> palette.statusRed.copy(alpha = 0.16f)
                        active -> palette.brandAccentSoft
                        else -> palette.pageBackground.copy(alpha = 0.55f)
                    }
                    val surfaceText = when {
                        active && cancelling -> "松开取消发送"
                        active -> "松开发送 · 上滑取消"
                        else -> "按住 说话"
                    }

                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(end = 4.dp)
                            .height(40.dp)
                            .clip(RoundedCornerShape(14.dp))
                            .background(surfaceBg)
                            .border(0.5.dp, palette.border, RoundedCornerShape(14.dp))
                            .pointerInput(Unit) {
                                awaitEachGesture {
                                    val down = awaitFirstDown(requireUnconsumed = false)
                                    val startY = down.position.y
                                    Haptics.impact(context)
                                    voiceController.updateCancellingBySlideUp(false)
                                    scope.launch { voiceController.startHoldToTalk() }

                                    var cancelled = false
                                    while (true) {
                                        val event = awaitPointerEvent(PointerEventPass.Initial)
                                        val pointer = event.changes.firstOrNull { it.id == down.id } ?: break
                                        if (!pointer.pressed) break
                                        val dy = pointer.position.y - startY
                                        val nextCancel = dy < cancelThresholdPx
                                        if (nextCancel != cancelled) {
                                            cancelled = nextCancel
                                            voiceController.updateCancellingBySlideUp(nextCancel)
                                            if (nextCancel) Haptics.warning(context)
                                        }
                                        pointer.consume()
                                    }

                                    val captured = voiceController.finishHoldToTalk(cancelled = cancelled)
                                    when (captured) {
                                        is VoiceCaptureResult.Transcript -> {
                                            if (appState.autoSendOnVoiceRelease) {
                                                if (nativeMode) {
                                                    onNativeSend(captured.text)
                                                } else {
                                                    coordinator.sendMessageToRemote(captured.text, autoSubmit = true)
                                                }
                                                Haptics.success(context)
                                            } else {
                                                isVoiceHoldMode = false
                                                draftText = captured.text
                                            }
                                        }
                                        is VoiceCaptureResult.AudioClip -> {
                                            if (nativeMode) {
                                                onNativeVoiceAudioCaptured(
                                                    captured.wavBytes,
                                                    captured.durationSec,
                                                    captured.fileName
                                                )
                                                Haptics.success(context)
                                            } else {
                                                appState.showToast("网页工作台暂不支持直发语音文件，请切换原生工作台")
                                            }
                                        }
                                        null -> {
                                            if (!voiceController.errorMessage.isNullOrEmpty()) {
                                                appState.showToast(voiceController.errorMessage!!)
                                            }
                                        }
                                    }
                                }
                            },
                        contentAlignment = Alignment.Center
                    ) {
                        Text(
                            text = surfaceText,
                            fontSize = 14.5.sp,
                            fontWeight = FontWeight.Medium,
                            color = if (active && cancelling) palette.statusRed else palette.primaryText
                        )
                    }
                }

                // 3. 底部统一工具行（左：声波/键盘 + 模型选择器；右：+ 附件 + 发送/停止）
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    // 声波 / 键盘模式切换
                    Box(
                        modifier = Modifier
                            .size(32.dp)
                            .clip(CircleShape)
                            .clickable {
                                isVoiceHoldMode = !isVoiceHoldMode
                                if (!isVoiceHoldMode) {
                                    focusRequester.requestFocus()
                                } else {
                                    focusManager.clearFocus(force = true)
                                    keyboardController?.hide()
                                }
                            },
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            imageVector = if (isVoiceHoldMode) Icons.Rounded.Keyboard else Icons.Rounded.GraphicEq,
                            contentDescription = if (isVoiceHoldMode) "切换为键盘输入" else "切换为按住说话",
                            tint = palette.secondaryText,
                            modifier = Modifier.size(19.dp)
                        )
                    }

                    // 嵌入式模型选择器（完全对齐 WorkBuddy 底部左置样式）
                    Box(modifier = Modifier.weight(1f)) {
                        Row(
                            modifier = Modifier
                                .clip(RoundedCornerShape(10.dp))
                                .clickable { openModelMenu() }
                                .padding(horizontal = 6.dp, vertical = 5.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(5.dp)
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.AutoAwesome,
                                contentDescription = null,
                                tint = palette.brandAccent,
                                modifier = Modifier.size(14.dp)
                            )
                            Text(
                                text = activeLabel,
                                fontSize = 13.sp,
                                fontWeight = FontWeight.Medium,
                                color = palette.secondaryText,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier.widthIn(max = 190.dp)
                            )
                            Icon(
                                imageVector = Icons.Rounded.KeyboardArrowDown,
                                contentDescription = "切换模型",
                                tint = palette.tertiaryText,
                                modifier = Modifier.size(15.dp)
                            )
                        }

                        if (!nativeMode) {
                            DropdownMenu(
                                expanded = showModelMenu,
                                onDismissRequest = { showModelMenu = false }
                            ) {
                                modelOptions.forEach { name ->
                                    val selected = name == appState.activeModelName
                                    DropdownMenuItem(
                                        text = {
                                            Text(
                                                text = name,
                                                fontSize = 13.sp,
                                                fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal
                                            )
                                        },
                                        trailingIcon = {
                                            if (selected) {
                                                Icon(
                                                    imageVector = Icons.Rounded.Check,
                                                    contentDescription = null,
                                                    modifier = Modifier.size(16.dp)
                                                )
                                            }
                                        },
                                        onClick = {
                                            showModelMenu = false
                                            coordinator.selectRemoteModel(name)
                                            appState.showToast("已切换模型：$name")
                                        }
                                    )
                                }
                            }
                        }
                    }

                    // 始终保留的「+」附件入口（任何时候都能追加图片或文件）
                    Box(
                        modifier = Modifier
                            .size(34.dp)
                            .clip(CircleShape)
                            .clickable { openAttachmentDrawer() },
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.Add,
                            contentDescription = "添加附件",
                            tint = palette.secondaryText,
                            modifier = Modifier.size(22.dp)
                        )
                    }

                    // 右下角主行动按钮（运行中且无待发内容 -> 红色停止；有内容 -> 高亮发送；空白 -> 柔和发送态）
                    if (!canSend && nativeMode && isNativeRunning) {
                        Box(
                            modifier = Modifier
                                .size(34.dp)
                                .clip(CircleShape)
                                .background(palette.statusRed)
                                .clickable { onNativeStop() },
                            contentAlignment = Alignment.Center
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.Stop,
                                contentDescription = "停止生成",
                                tint = Color.White,
                                modifier = Modifier.size(17.dp)
                            )
                        }
                    } else {
                        val sendEnabled = canSend && !(nativeMode && isNativeSending)
                        Box(
                            modifier = Modifier
                                .size(34.dp)
                                .clip(CircleShape)
                                .background(
                                    if (sendEnabled) palette.accentFill
                                    else palette.accentFill.copy(alpha = if (palette.isDark) 0.22f else 0.14f)
                                )
                                .clickable(enabled = sendEnabled) { submitDraft() },
                            contentAlignment = Alignment.Center
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.ArrowUpward,
                                contentDescription = "发送消息",
                                tint = if (sendEnabled) palette.onAccentText else palette.tertiaryText,
                                modifier = Modifier.size(18.dp)
                            )
                        }
                    }
                }
            }
        }
    }
}

/**
 * 点击「+」弹出的底部附件抽屉（简洁三入口：拍照 / 图库多选 / 文件多选）
 */
@Composable
fun AttachmentPickerSheet(
    currentCount: Int,
    maxCount: Int = AppConstants.MAX_ATTACHMENT_COUNT,
    onPickCamera: () -> Unit,
    onPickGallery: () -> Unit,
    onPickFiles: () -> Unit,
    onDismiss: () -> Unit
) {
    val palette = LocalAgyPalette.current

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .navigationBarsPadding()
            .padding(start = 18.dp, end = 18.dp, top = 10.dp, bottom = 22.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp)
    ) {
        Box(
            modifier = Modifier.fillMaxWidth(),
            contentAlignment = Alignment.Center
        ) {
            Box(
                modifier = Modifier
                    .size(width = 36.dp, height = 4.dp)
                    .clip(CircleShape)
                    .background(palette.border)
            )
        }

        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            AttachmentGridActionCard(
                icon = Icons.Outlined.PhotoCamera,
                title = "拍照",
                subtitle = "拍摄照片",
                modifier = Modifier.weight(1f),
                onClick = {
                    onDismiss()
                    onPickCamera()
                }
            )
            AttachmentGridActionCard(
                icon = Icons.Outlined.PhotoLibrary,
                title = "图库",
                subtitle = "支持多选",
                modifier = Modifier.weight(1f),
                onClick = {
                    onDismiss()
                    onPickGallery()
                }
            )
            AttachmentGridActionCard(
                icon = Icons.Outlined.FolderOpen,
                title = "文件",
                subtitle = "支持多选",
                modifier = Modifier.weight(1f),
                onClick = {
                    onDismiss()
                    onPickFiles()
                }
            )
        }

        val hintText = if (currentCount > 0) {
            "已添加 $currentCount / $maxCount 个附件 · 支持继续多选追加"
        } else {
            "支持一次多选图库照片或任意文件 · 最多 $maxCount 个（单文件 ≤ 15MB）"
        }
        Text(
            text = hintText,
            fontSize = 11.5.sp,
            color = palette.tertiaryText,
            modifier = Modifier.align(Alignment.CenterHorizontally)
        )
    }
}

@Composable
private fun AttachmentGridActionCard(
    icon: ImageVector,
    title: String,
    subtitle: String,
    modifier: Modifier = Modifier,
    onClick: () -> Unit
) {
    val palette = LocalAgyPalette.current
    Column(
        modifier = modifier
            .clip(RoundedCornerShape(18.dp))
            .background(palette.surfaceGroup)
            .clickable { onClick() }
            .padding(vertical = 20.dp, horizontal = 8.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Box(
            modifier = Modifier
                .size(46.dp)
                .clip(CircleShape)
                .background(palette.pillBackground),
            contentAlignment = Alignment.Center
        ) {
            Icon(
                imageVector = icon,
                contentDescription = title,
                tint = palette.primaryText,
                modifier = Modifier.size(23.dp)
            )
        }
        Text(
            text = title,
            fontSize = 14.5.sp,
            fontWeight = FontWeight.SemiBold,
            color = palette.primaryText
        )
        Text(
            text = subtitle,
            fontSize = 11.sp,
            color = palette.tertiaryText
        )
    }
}

@Composable
private fun AttachmentThumbnailItem(
    item: RemoteAttachment,
    onRemove: () -> Unit
) {
    val palette = LocalAgyPalette.current
    val bitmap: ImageBitmap? = remember(item.thumbnailDataURL) {
        decodeThumbnailDataUrl(item.thumbnailDataURL)
    }

    Box(modifier = Modifier.size(56.dp)) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(56.dp)
                .clip(RoundedCornerShape(12.dp))
                .background(palette.pageBackground)
                .border(0.6.dp, palette.border, RoundedCornerShape(12.dp)),
            contentAlignment = Alignment.Center
        ) {
            if (bitmap != null) {
                Image(
                    bitmap = bitmap,
                    contentDescription = item.name,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.size(56.dp)
                )
            } else {
                Text(
                    text = item.name.ifEmpty { "附件" },
                    fontSize = 10.sp,
                    color = palette.secondaryText,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.padding(5.dp)
                )
            }
        }

        Box(
            modifier = Modifier
                .align(Alignment.TopEnd)
                .padding(3.dp)
                .size(18.dp)
                .clip(CircleShape)
                .background(Color.Black.copy(alpha = 0.72f))
                .clickable { onRemove() },
            contentAlignment = Alignment.Center
        ) {
            Icon(
                imageVector = Icons.Rounded.Close,
                contentDescription = "移除附件",
                tint = Color.White,
                modifier = Modifier.size(11.dp)
            )
        }
    }
}

private fun decodeThumbnailDataUrl(dataUrl: String): ImageBitmap? {
    if (!dataUrl.startsWith("data:image/")) return null
    val commaIdx = dataUrl.indexOf(',')
    if (commaIdx < 0 || commaIdx + 1 >= dataUrl.length) return null
    return try {
        val raw = Base64.decode(dataUrl.substring(commaIdx + 1), Base64.DEFAULT)
        BitmapFactory.decodeByteArray(raw, 0, raw.size)?.asImageBitmap()
    } catch (_: Throwable) {
        null
    }
}

internal fun readClipboardText(context: Context): String? {
    return try {
        val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager ?: return null
        val clip = cm.primaryClip ?: return null
        if (clip.itemCount <= 0) return null
        clip.getItemAt(0)?.coerceToText(context)?.toString()
    } catch (_: Throwable) {
        null
    }
}
