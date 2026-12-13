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
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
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
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.ArrowUpward
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.ContentPaste
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.Keyboard
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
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
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch
import top.pengyg.antiproxy.common.AppConstants
import top.pengyg.antiproxy.model.QuickSlashCommand
import top.pengyg.antiproxy.model.RemoteAttachment
import top.pengyg.antiproxy.speech.VoiceInputController
import top.pengyg.antiproxy.state.AppState
import top.pengyg.antiproxy.ui.theme.LocalAgyPalette
import top.pengyg.antiproxy.util.Haptics
import top.pengyg.antiproxy.web.WebCoordinator

/**
 * 悬浮收敛式双模输入岛（待发送附件缩略图条、模型切换与快捷指令胶囊、对讲机按住说话 / 键盘输入切换）
 */
@Composable
fun VoiceInputBar(
    appState: AppState,
    voiceController: VoiceInputController,
    coordinator: WebCoordinator,
    modifier: Modifier = Modifier
) {
    val palette = LocalAgyPalette.current
    val context = LocalContext.current
    val density = LocalDensity.current
    val scope = rememberCoroutineScope()

    var isKeyboardMode by remember { mutableStateOf(false) }
    var draftText by remember { mutableStateOf("") }
    var showModelMenu by remember { mutableStateOf(false) }
    val focusRequester = remember { FocusRequester() }

    val cancelThresholdPx = remember(density) {
        with(density) { AppConstants.CANCEL_SLIDE_THRESHOLD_DP.dp.toPx() }
    }

    val modelOptions = if (appState.availableModels.isNotEmpty()) {
        appState.availableModels
    } else {
        AppConstants.DEFAULT_FALLBACK_MODELS
    }

    fun submitDraft() {
        val text = draftText.trim()
        if (text.isEmpty()) return
        coordinator.sendMessageToRemote(text, autoSubmit = true)
        draftText = ""
        Haptics.success(context)
    }

    Column(
        modifier = modifier
            .fillMaxWidth()
            .padding(bottom = 8.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        // 0. 附件缩略图预览条
        if (appState.pendingAttachments.isNotEmpty()) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .horizontalScroll(rememberScrollState())
                    .padding(horizontal = 14.dp),
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                appState.pendingAttachments.forEachIndexed { idx, item ->
                    AttachmentThumbnailItem(
                        item = item,
                        onRemove = { coordinator.removeAttachment(idx) }
                    )
                }
            }
        }

        // 1. 远端模型切换 + 快捷指令微胶囊 + 剪贴板粘贴
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .horizontalScroll(rememberScrollState())
                .padding(horizontal = 14.dp),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Box {
                val activeLabel = appState.activeModelName.ifEmpty { "模型" }
                Row(
                    modifier = Modifier
                        .clip(CircleShape)
                        .background(palette.surfaceMaterial)
                        .border(0.5.dp, palette.border, CircleShape)
                        .clickable {
                            coordinator.openRemoteModelMenu()
                            showModelMenu = true
                        }
                        .padding(horizontal = 11.dp, vertical = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    Icon(
                        imageVector = Icons.Rounded.AutoAwesome,
                        contentDescription = null,
                        tint = palette.secondaryText,
                        modifier = Modifier.size(12.dp)
                    )
                    Text(
                        text = activeLabel,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Medium,
                        color = palette.primaryText,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.widthIn(max = 128.dp)
                    )
                    Icon(
                        imageVector = Icons.Rounded.KeyboardArrowDown,
                        contentDescription = null,
                        tint = palette.tertiaryText,
                        modifier = Modifier.size(12.dp)
                    )
                }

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

            QuickSlashCommand.PRESETS.forEach { cmd ->
                Text(
                    text = cmd.label,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Medium,
                    fontFamily = if (cmd.label.startsWith("/")) FontFamily.Monospace else FontFamily.Default,
                    color = palette.secondaryText,
                    modifier = Modifier
                        .clip(CircleShape)
                        .background(palette.surfaceMaterial)
                        .border(0.5.dp, palette.border, CircleShape)
                        .clickable {
                            if (cmd.autoSubmit) {
                                coordinator.sendMessageToRemote(cmd.commandText, autoSubmit = true)
                                Haptics.success(context)
                            } else {
                                isKeyboardMode = true
                                draftText = cmd.commandText
                                Haptics.impact(context)
                            }
                        }
                        .padding(horizontal = 11.dp, vertical = 6.dp)
                )
            }

            Row(
                modifier = Modifier
                    .clip(CircleShape)
                    .background(palette.surfaceMaterial)
                    .border(0.5.dp, palette.border, CircleShape)
                    .clickable {
                        val pasted = readClipboardText(context)?.trim().orEmpty()
                        if (pasted.isEmpty()) {
                            appState.showToast("剪贴板中暂无文本")
                        } else {
                            isKeyboardMode = true
                            draftText = if (draftText.isEmpty()) pasted else "$draftText $pasted"
                            Haptics.impact(context)
                        }
                    }
                    .padding(horizontal = 11.dp, vertical = 6.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp)
            ) {
                Icon(
                    imageVector = Icons.Rounded.ContentPaste,
                    contentDescription = null,
                    tint = palette.secondaryText,
                    modifier = Modifier.size(12.dp)
                )
                Text(
                    text = "粘贴",
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Medium,
                    color = palette.secondaryText
                )
            }
        }

        // 2. 核心一体式悬浮输入岛
        val islandStroke = when {
            voiceController.isRecording && voiceController.isCancellingBySlideUp ->
                palette.statusRed.copy(alpha = 0.45f)
            voiceController.isRecording -> palette.primaryText.copy(alpha = 0.28f)
            else -> palette.border
        }

        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 12.dp)
                .shadow(elevation = 14.dp, shape = RoundedCornerShape(26.dp), ambientColor = Color.Black.copy(alpha = 0.14f))
                .clip(RoundedCornerShape(26.dp))
                .background(palette.surfaceMaterial)
                .border(0.75.dp, islandStroke, RoundedCornerShape(26.dp))
                .padding(5.dp),
            verticalAlignment = Alignment.Bottom,
            horizontalArrangement = Arrangement.spacedBy(6.dp)
        ) {
            // + 选择图片或文件
            Box(
                modifier = Modifier
                    .size(44.dp)
                    .clip(RoundedCornerShape(21.dp))
                    .background(palette.pillBackground)
                    .clickable { coordinator.triggerAttachmentPicker() },
                contentAlignment = Alignment.Center
            ) {
                Icon(
                    imageVector = Icons.Rounded.Add,
                    contentDescription = "选择图片或文件",
                    tint = palette.secondaryText,
                    modifier = Modifier.size(20.dp)
                )
            }

            // 语音 / 键盘模式切换
            Box(
                modifier = Modifier
                    .size(44.dp)
                    .clip(RoundedCornerShape(21.dp))
                    .background(palette.pillBackground)
                    .clickable {
                        isKeyboardMode = !isKeyboardMode
                        if (isKeyboardMode) {
                            focusRequester.requestFocus()
                        }
                    },
                contentAlignment = Alignment.Center
            ) {
                Icon(
                    imageVector = if (isKeyboardMode) Icons.Rounded.GraphicEq else Icons.Rounded.Keyboard,
                    contentDescription = if (isKeyboardMode) "切换为按住说话" else "切换为键盘输入",
                    tint = palette.secondaryText,
                    modifier = Modifier.size(19.dp)
                )
            }

            if (isKeyboardMode) {
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .heightIn(min = 44.dp, max = 128.dp)
                        .padding(horizontal = 6.dp, vertical = 10.dp),
                    contentAlignment = Alignment.CenterStart
                ) {
                    if (draftText.isEmpty()) {
                        Text(
                            text = "输入指令...",
                            fontSize = 15.sp,
                            color = palette.tertiaryText
                        )
                    }
                    BasicTextField(
                        value = draftText,
                        onValueChange = { draftText = it },
                        textStyle = TextStyle(
                            fontSize = 15.sp,
                            color = palette.primaryText
                        ),
                        cursorBrush = SolidColor(palette.primaryText),
                        maxLines = 5,
                        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Send),
                        keyboardActions = KeyboardActions(onSend = { submitDraft() }),
                        modifier = Modifier
                            .fillMaxWidth()
                            .focusRequester(focusRequester)
                    )
                }

                val canSend = draftText.trim().isNotEmpty()
                Box(
                    modifier = Modifier
                        .size(44.dp)
                        .clip(RoundedCornerShape(21.dp))
                        .background(if (canSend) palette.accentFill else palette.pillBackground)
                        .clickable(enabled = canSend) { submitDraft() },
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        imageVector = Icons.Rounded.ArrowUpward,
                        contentDescription = "发送消息",
                        tint = if (canSend) palette.onAccentText else palette.secondaryText.copy(alpha = 0.45f),
                        modifier = Modifier.size(19.dp)
                    )
                }
            } else {
                // 按住说话表面（支持精确上滑撤回）
                val active = voiceController.isRecording
                val cancelling = voiceController.isCancellingBySlideUp
                val surfaceBg = when {
                    active && cancelling -> palette.statusRed.copy(alpha = 0.14f)
                    active -> palette.pillBackground.copy(alpha = (palette.pillBackground.alpha * 1.6f).coerceAtMost(0.32f))
                    else -> palette.pillBackground.copy(alpha = palette.pillBackground.alpha * 0.72f)
                }
                val surfaceText = when {
                    active && cancelling -> "松开取消发送"
                    active -> "松开发送 · 上滑取消"
                    else -> "按住 说话"
                }

                Box(
                    modifier = Modifier
                        .weight(1f)
                        .height(44.dp)
                        .clip(RoundedCornerShape(21.dp))
                        .background(surfaceBg)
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
                                if (captured != null) {
                                    if (appState.autoSendOnVoiceRelease) {
                                        coordinator.sendMessageToRemote(captured, autoSubmit = true)
                                        Haptics.success(context)
                                    } else {
                                        isKeyboardMode = true
                                        draftText = captured
                                    }
                                } else if (!voiceController.errorMessage.isNullOrEmpty()) {
                                    appState.showToast(voiceController.errorMessage!!)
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
        }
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

    Box(modifier = Modifier.size(62.dp)) {
        Box(
            modifier = Modifier
                .align(Alignment.BottomStart)
                .size(54.dp)
                .clip(RoundedCornerShape(10.dp))
                .background(palette.pillBackground)
                .border(0.5.dp, palette.border, RoundedCornerShape(10.dp)),
            contentAlignment = Alignment.Center
        ) {
            if (bitmap != null) {
                Image(
                    bitmap = bitmap,
                    contentDescription = item.name,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.size(54.dp)
                )
            } else {
                Text(
                    text = item.name.ifEmpty { "附件" },
                    fontSize = 10.sp,
                    color = palette.secondaryText,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.padding(4.dp)
                )
            }
        }

        Box(
            modifier = Modifier
                .align(Alignment.TopEnd)
                .offset(x = 2.dp, y = (-2).dp)
                .size(20.dp)
                .clip(CircleShape)
                .background(palette.accentFill)
                .clickable { onRemove() },
            contentAlignment = Alignment.Center
        ) {
            Icon(
                imageVector = Icons.Rounded.Close,
                contentDescription = "移除附件",
                tint = palette.onAccentText,
                modifier = Modifier.size(12.dp)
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
