package top.pengyg.antiproxy.ui.components

import android.content.ClipData
import android.content.ClipboardManager
import android.content.ContentValues
import android.content.Context
import android.graphics.BitmapFactory
import android.media.MediaScannerConnection
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.util.Base64
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.InsertDriveFile
import androidx.compose.material.icons.automirrored.rounded.Subject
import androidx.compose.material.icons.automirrored.rounded.Undo
import androidx.compose.material.icons.rounded.ChevronLeft
import androidx.compose.material.icons.rounded.ChevronRight
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Code
import androidx.compose.material.icons.rounded.ContentCopy
import androidx.compose.material.icons.rounded.Description
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.Folder
import androidx.compose.material.icons.rounded.MyLocation
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import top.pengyg.antiproxy.protocol.ConversationStep
import top.pengyg.antiproxy.protocol.CortexStepStatus
import top.pengyg.antiproxy.protocol.RemoteFileContentKind
import top.pengyg.antiproxy.protocol.RemoteFilePreviewState
import top.pengyg.antiproxy.protocol.RemoteWorkspaceController
import top.pengyg.antiproxy.protocol.RevertConfirmDialogState
import top.pengyg.antiproxy.protocol.StepAttachmentInfo
import top.pengyg.antiproxy.protocol.formatReadableFileSize
import top.pengyg.antiproxy.protocol.inferCodeLanguageFromFileName
import top.pengyg.antiproxy.protocol.parseFileLink
import top.pengyg.antiproxy.ui.theme.LocalAgyPalette
import java.io.File

/**
 * 按目标最大边像素安全采样解码图片，防止高分辨率截图在移动端触发 OOM
 */
internal fun decodeSampledImageBitmap(bytes: ByteArray?, maxDimPx: Int): ImageBitmap? {
    if (bytes == null || bytes.isEmpty()) return null
    return try {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        val rawW = bounds.outWidth
        val rawH = bounds.outHeight
        if (rawW <= 0 || rawH <= 0) return null

        var sampleSize = 1
        var curMax = maxOf(rawW, rawH)
        while (curMax / (sampleSize * 2) >= maxDimPx) {
            sampleSize *= 2
        }

        val decodeOpts = BitmapFactory.Options().apply {
            inSampleSize = sampleSize
        }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, decodeOpts)?.asImageBitmap()
    } catch (_: Throwable) {
        null
    }
}

/**
 * 解析 data:image/...;base64,... 字符串并按限幅采样解码为 ImageBitmap
 */
internal fun decodeSampledImageFromDataUrl(dataUrl: String, maxDimPx: Int): ImageBitmap? {
    val bytes = decodeImageBytesFromDataUrl(dataUrl) ?: return null
    return decodeSampledImageBitmap(bytes, maxDimPx)
}

private fun decodeImageBytesFromDataUrl(dataUrl: String): ByteArray? {
    if (!dataUrl.startsWith("data:image/", ignoreCase = true)) return null
    val commaIdx = dataUrl.indexOf(',')
    if (commaIdx < 0 || commaIdx + 1 >= dataUrl.length) return null
    return try {
        Base64.decode(dataUrl.substring(commaIdx + 1), Base64.DEFAULT)
    } catch (_: Throwable) {
        null
    }
}

private fun copyPlainTextToClipboard(context: Context, label: String, text: String): Boolean {
    return try {
        val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager ?: return false
        cm.setPrimaryClip(ClipData.newPlainText(label, text))
        true
    } catch (_: Throwable) {
        false
    }
}

private suspend fun saveImageBytesToGallery(
    context: Context,
    bytes: ByteArray,
    displayName: String,
    mimeType: String
): Boolean = withContext(Dispatchers.IO) {
    if (bytes.isEmpty()) return@withContext false
    val safeMime = mimeType.takeIf { it.startsWith("image/", ignoreCase = true) } ?: "image/png"
    val defaultExt = when (safeMime.lowercase()) {
        "image/jpeg", "image/jpg" -> "jpg"
        "image/webp" -> "webp"
        "image/gif" -> "gif"
        else -> "png"
    }
    val rawBase = displayName.trim().ifEmpty { "antigravity_${System.currentTimeMillis()}.$defaultExt" }
    val sanitized = rawBase.replace(Regex("[\\\\/:*?\"<>|]"), "_")
    val finalName = if (sanitized.contains('.')) sanitized else "$sanitized.$defaultExt"

    return@withContext try {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = context.contentResolver
            val values = ContentValues().apply {
                put(MediaStore.Images.Media.DISPLAY_NAME, finalName)
                put(MediaStore.Images.Media.MIME_TYPE, safeMime)
                put(MediaStore.Images.Media.RELATIVE_PATH, "${Environment.DIRECTORY_PICTURES}/Antigravity")
                put(MediaStore.Images.Media.IS_PENDING, 1)
            }
            val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                ?: return@withContext false
            resolver.openOutputStream(uri)?.use { out ->
                out.write(bytes)
                out.flush()
            } ?: return@withContext false
            values.clear()
            values.put(MediaStore.Images.Media.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
            true
        } else {
            val dir = File(
                context.getExternalFilesDir(Environment.DIRECTORY_PICTURES),
                "Antigravity"
            ).apply { mkdirs() }
            val outFile = File(dir, finalName)
            outFile.writeBytes(bytes)
            MediaScannerConnection.scanFile(context, arrayOf(outFile.absolutePath), arrayOf(safeMime), null)
            true
        }
    } catch (_: Throwable) {
        false
    }
}

/**
 * 全屏沉浸式多图附件查看器（支持双指缩放、平移、多图切换、自动拉取远端原图及保存相册）
 */
@Composable
fun ImageAttachmentsViewerDialog(
    attachments: List<StepAttachmentInfo>,
    initialIndex: Int,
    controller: RemoteWorkspaceController,
    onFeedback: (String) -> Unit,
    onDismiss: () -> Unit
) {
    if (attachments.isEmpty()) return
    val context = LocalContext.current
    val scope = rememberCoroutineScope()

    var currentIndex by remember(attachments.size, initialIndex) {
        mutableIntStateOf(initialIndex.coerceIn(0, attachments.lastIndex))
    }
    var showOverlay by remember { mutableStateOf(true) }
    var isFetchingHd by remember { mutableStateOf(false) }
    var loadFailed by remember { mutableStateOf(false) }
    var reloadNonce by remember { mutableIntStateOf(0) }

    val currentAtt = attachments[currentIndex]
    val cacheVer = controller.attachmentCacheVersion
    val cachedBytes = remember(currentAtt.uri, cacheVer) {
        if (currentAtt.uri.isNotEmpty()) controller.getCachedAttachmentBytes(currentAtt.uri) else null
    }
    val thumbBytes = remember(currentAtt.thumbnailDataURL) {
        decodeImageBytesFromDataUrl(currentAtt.thumbnailDataURL)
    }
    val displayBitmap = remember(cachedBytes, thumbBytes) {
        decodeSampledImageBitmap(cachedBytes, 2200)
            ?: decodeSampledImageBitmap(thumbBytes, 2200)
    }
    val saveableBytes = cachedBytes ?: thumbBytes

    LaunchedEffect(currentAtt.uri, reloadNonce) {
        loadFailed = false
        if (currentAtt.uri.isNotEmpty() && controller.getCachedAttachmentBytes(currentAtt.uri) == null) {
            isFetchingHd = true
            val res = controller.loadRemoteAttachmentBytes(currentAtt.uri, userInitiated = true)
            isFetchingHd = false
            loadFailed = (res == null || res.isEmpty())
        } else {
            isFetchingHd = false
        }
    }

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)
    ) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(Color.Black)
        ) {
            when {
                displayBitmap != null -> {
                    ZoomableImageStage(
                        bitmap = displayBitmap,
                        contentDescription = currentAtt.displayName,
                        resetKey = "${currentIndex}_${cachedBytes?.size ?: 0}",
                        onTap = { showOverlay = !showOverlay },
                        modifier = Modifier.fillMaxSize()
                    )
                }

                isFetchingHd -> {
                    Column(
                        modifier = Modifier.align(Alignment.Center),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        AgentLoadingIndicator(
                            size = 26.dp,
                            color = Color.White
                        )
                        Text(
                            text = "正在从远程电脑加载原图...",
                            fontSize = 13.sp,
                            color = Color.White.copy(alpha = 0.78f)
                        )
                    }
                }

                else -> {
                    Column(
                        modifier = Modifier
                            .align(Alignment.Center)
                            .padding(24.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        Text(
                            text = if (loadFailed) "加载图片失败" else "暂无可预览的图像数据",
                            fontSize = 14.sp,
                            color = Color.White.copy(alpha = 0.85f)
                        )
                        if (currentAtt.uri.isNotEmpty()) {
                            Text(
                                text = "重新加载",
                                fontSize = 13.sp,
                                fontWeight = FontWeight.Medium,
                                color = Color.White,
                                modifier = Modifier
                                    .clip(CircleShape)
                                    .background(Color.White.copy(alpha = 0.18f))
                                    .clickable { reloadNonce++ }
                                    .padding(horizontal = 18.dp, vertical = 8.dp)
                            )
                        }
                    }
                }
            }

            // 已有缩略图同时正在后台拉取高清原图时的轻柔角标提示
            if (displayBitmap != null && isFetchingHd && cachedBytes == null) {
                Row(
                    modifier = Modifier
                        .align(Alignment.TopCenter)
                        .statusBarsPadding()
                        .padding(top = 64.dp)
                        .clip(CircleShape)
                        .background(Color.Black.copy(alpha = 0.65f))
                        .padding(horizontal = 12.dp, vertical = 5.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    AgentLoadingIndicator(
                        size = 13.dp,
                        color = Color.White
                    )
                    Text(
                        text = "正在加载高清原图...",
                        fontSize = 11.5.sp,
                        color = Color.White.copy(alpha = 0.9f)
                    )
                }
            }

            AnimatedVisibility(
                visible = showOverlay,
                enter = fadeIn(),
                exit = fadeOut(),
                modifier = Modifier.align(Alignment.TopCenter)
            ) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .background(Color.Black.copy(alpha = 0.56f))
                        .statusBarsPadding()
                        .padding(horizontal = 14.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Column(
                        modifier = Modifier.weight(1f),
                        verticalArrangement = Arrangement.spacedBy(1.dp)
                    ) {
                        Text(
                            text = currentAtt.displayName.ifEmpty { "图片附件" },
                            fontSize = 14.sp,
                            fontWeight = FontWeight.Medium,
                            color = Color.White,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                        if (attachments.size > 1) {
                            Text(
                                text = "${currentIndex + 1} / ${attachments.size}",
                                fontSize = 11.sp,
                                color = Color.White.copy(alpha = 0.72f)
                            )
                        }
                    }

                    if (saveableBytes != null) {
                        ViewerIconCircleButton(
                            icon = Icons.Rounded.Download,
                            contentDescription = "保存到相册",
                            onClick = {
                                scope.launch {
                                    val ok = saveImageBytesToGallery(
                                        context = context,
                                        bytes = saveableBytes,
                                        displayName = currentAtt.displayName,
                                        mimeType = currentAtt.mimeType
                                    )
                                    onFeedback(if (ok) "已保存到相册" else "保存失败")
                                }
                            }
                        )
                    }

                    if (currentAtt.uri.isNotEmpty()) {
                        ViewerIconCircleButton(
                            icon = Icons.Rounded.ContentCopy,
                            contentDescription = "复制路径",
                            onClick = {
                                val readable = parseFileLink(currentAtt.uri).displayPath
                                val ok = copyPlainTextToClipboard(context, "attachment_path", readable)
                                onFeedback(if (ok) "已复制路径" else "复制失败")
                            }
                        )
                    }

                    ViewerIconCircleButton(
                        icon = Icons.Rounded.Close,
                        contentDescription = "关闭预览",
                        onClick = onDismiss
                    )
                }
            }

            if (attachments.size > 1) {
                AnimatedVisibility(
                    visible = showOverlay,
                    enter = fadeIn(),
                    exit = fadeOut(),
                    modifier = Modifier.align(Alignment.BottomCenter)
                ) {
                    Row(
                        modifier = Modifier
                            .navigationBarsPadding()
                            .padding(bottom = 22.dp)
                            .clip(CircleShape)
                            .background(Color.Black.copy(alpha = 0.68f))
                            .border(0.6.dp, Color.White.copy(alpha = 0.16f), CircleShape)
                            .padding(horizontal = 10.dp, vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        Box(
                            modifier = Modifier
                                .size(30.dp)
                                .clip(CircleShape)
                                .clickable(enabled = currentIndex > 0) {
                                    currentIndex--
                                },
                            contentAlignment = Alignment.Center
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.ChevronLeft,
                                contentDescription = "上一张",
                                tint = Color.White.copy(alpha = if (currentIndex > 0) 0.95f else 0.3f),
                                modifier = Modifier.size(20.dp)
                            )
                        }

                        Row(horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                            attachments.indices.forEach { idx ->
                                Box(
                                    modifier = Modifier
                                        .size(if (idx == currentIndex) 7.dp else 5.dp)
                                        .clip(CircleShape)
                                        .background(
                                            if (idx == currentIndex) Color.White else Color.White.copy(alpha = 0.35f)
                                        )
                                )
                            }
                        }

                        Box(
                            modifier = Modifier
                                .size(30.dp)
                                .clip(CircleShape)
                                .clickable(enabled = currentIndex < attachments.lastIndex) {
                                    currentIndex++
                                },
                            contentAlignment = Alignment.Center
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.ChevronRight,
                                contentDescription = "下一张",
                                tint = Color.White.copy(alpha = if (currentIndex < attachments.lastIndex) 0.95f else 0.3f),
                                modifier = Modifier.size(20.dp)
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun ViewerIconCircleButton(
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    contentDescription: String,
    onClick: () -> Unit
) {
    Box(
        modifier = Modifier
            .size(34.dp)
            .clip(CircleShape)
            .background(Color.White.copy(alpha = 0.16f))
            .clickable { onClick() },
        contentAlignment = Alignment.Center
    ) {
        Icon(
            imageVector = icon,
            contentDescription = contentDescription,
            tint = Color.White,
            modifier = Modifier.size(18.dp)
        )
    }
}

/**
 * 支持双指缩放、缩放后平移及双击还原的图片画布
 */
@Composable
fun ZoomableImageStage(
    bitmap: ImageBitmap,
    contentDescription: String,
    resetKey: Any,
    onTap: () -> Unit,
    modifier: Modifier = Modifier
) {
    var scale by remember(resetKey) { mutableFloatStateOf(1f) }
    var offsetX by remember(resetKey) { mutableFloatStateOf(0f) }
    var offsetY by remember(resetKey) { mutableFloatStateOf(0f) }

    Box(
        modifier = modifier
            .clipToBounds()
            .pointerInput(resetKey) {
                detectTapGestures(
                    onTap = { onTap() },
                    onDoubleTap = {
                        if (scale > 1.25f) {
                            scale = 1f
                            offsetX = 0f
                            offsetY = 0f
                        } else {
                            scale = 2.4f
                        }
                    }
                )
            }
            .pointerInput(resetKey) {
                detectTransformGestures { _, pan, zoom, _ ->
                    val nextScale = (scale * zoom).coerceIn(1f, 4f)
                    if (nextScale <= 1.01f) {
                        scale = 1f
                        offsetX = 0f
                        offsetY = 0f
                    } else {
                        scale = nextScale
                        val maxShiftX = (size.width * (nextScale - 1f)) / 2f
                        val maxShiftY = (size.height * (nextScale - 1f)) / 2f
                        offsetX = (offsetX + pan.x).coerceIn(-maxShiftX, maxShiftX)
                        offsetY = (offsetY + pan.y).coerceIn(-maxShiftY, maxShiftY)
                    }
                }
            },
        contentAlignment = Alignment.Center
    ) {
        Image(
            bitmap = bitmap,
            contentDescription = contentDescription,
            contentScale = ContentScale.Fit,
            modifier = Modifier
                .fillMaxSize()
                .graphicsLayer(
                    scaleX = scale,
                    scaleY = scale,
                    translationX = offsetX,
                    translationY = offsetY
                )
        )
    }
}

/**
 * 内置远端文件预览全屏弹窗（支持代码行号定位与高亮、Markdown 渲染/源码切换、图片缩放预览与复制）
 */
@Composable
fun RemoteFilePreviewDialog(
    state: RemoteFilePreviewState,
    onFeedback: (String) -> Unit,
    onOpenNestedFile: (String) -> Unit,
    onBack: () -> Unit,
    onRetry: () -> Unit,
    onDismiss: () -> Unit
) {
    if (!state.isVisible) return
    val link = state.link ?: return
    val palette = LocalAgyPalette.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()

    val hasLineAnchor = link.startLine != null
    var showRawMarkdown by remember(link.cleanUri, link.startLine) {
        mutableStateOf(hasLineAnchor)
    }
    var softWrap by remember { mutableStateOf(false) }

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)
    ) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .background(palette.pageBackground)
                .statusBarsPadding()
                .navigationBarsPadding()
        ) {
            // 顶栏
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 12.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                Box(
                    modifier = Modifier
                        .size(34.dp)
                        .clip(CircleShape)
                        .background(palette.surfaceElevated)
                        .border(0.5.dp, palette.border, CircleShape)
                        .clickable {
                            if (state.historyStack.isNotEmpty()) onBack() else onDismiss()
                        },
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        imageVector = if (state.historyStack.isNotEmpty()) {
                            Icons.AutoMirrored.Rounded.ArrowBack
                        } else {
                            Icons.Rounded.Close
                        },
                        contentDescription = if (state.historyStack.isNotEmpty()) "返回上一文件" else "关闭文件预览",
                        tint = palette.primaryText,
                        modifier = Modifier.size(18.dp)
                    )
                }

                Column(
                    modifier = Modifier.weight(1f),
                    verticalArrangement = Arrangement.spacedBy(2.dp)
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        Text(
                            text = link.fileName,
                            fontSize = 15.5.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = palette.primaryText,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f, fill = false)
                        )
                        if (link.startLine != null) {
                            val lineTag = if (link.endLine != null && link.endLine != link.startLine) {
                                "L${link.startLine}-${link.endLine}"
                            } else {
                                "L${link.startLine}"
                            }
                            Text(
                                text = lineTag,
                                fontSize = 10.5.sp,
                                fontWeight = FontWeight.Medium,
                                fontFamily = FontFamily.Monospace,
                                color = palette.brandAccent,
                                modifier = Modifier
                                    .clip(CircleShape)
                                    .background(palette.brandAccentSoft)
                                    .padding(horizontal = 6.dp, vertical = 1.5.dp)
                            )
                        }
                    }

                    val sizeText = formatReadableFileSize(state.sizeBytes)
                    val subMeta = if (sizeText.isNotEmpty()) "${link.displayPath} · $sizeText" else link.displayPath
                    Text(
                        text = subMeta,
                        fontSize = 11.sp,
                        color = palette.tertiaryText,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }

                if (!state.isLoading && state.errorMessage == null && state.kind == RemoteFileContentKind.MARKDOWN) {
                    Text(
                        text = if (showRawMarkdown) "渲染" else "源码",
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Medium,
                        color = palette.brandAccent,
                        modifier = Modifier
                            .clip(CircleShape)
                            .background(palette.brandAccentSoft)
                            .clickable { showRawMarkdown = !showRawMarkdown }
                            .padding(horizontal = 10.dp, vertical = 6.dp)
                    )
                }

                if (!state.isLoading && state.errorMessage == null &&
                    (state.kind == RemoteFileContentKind.TEXT ||
                        (state.kind == RemoteFileContentKind.MARKDOWN && showRawMarkdown))
                ) {
                    Box(
                        modifier = Modifier
                            .size(32.dp)
                            .clip(CircleShape)
                            .background(if (softWrap) palette.brandAccentSoft else palette.surfaceElevated)
                            .border(
                                0.5.dp,
                                if (softWrap) palette.brandAccent.copy(alpha = 0.5f) else palette.border,
                                CircleShape
                            )
                            .clickable { softWrap = !softWrap },
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            imageVector = Icons.AutoMirrored.Rounded.Subject,
                            contentDescription = if (softWrap) "关闭自动换行" else "开启自动换行",
                            tint = if (softWrap) palette.brandAccent else palette.secondaryText,
                            modifier = Modifier.size(16.dp)
                        )
                    }
                }

                if (!state.isLoading && state.errorMessage == null &&
                    state.kind == RemoteFileContentKind.IMAGE &&
                    state.rawBytes != null
                ) {
                    Box(
                        modifier = Modifier
                            .size(32.dp)
                            .clip(CircleShape)
                            .background(palette.surfaceElevated)
                            .border(0.5.dp, palette.border, CircleShape)
                            .clickable {
                                scope.launch {
                                    val ok = saveImageBytesToGallery(
                                        context = context,
                                        bytes = state.rawBytes,
                                        displayName = link.fileName,
                                        mimeType = state.mimeType
                                    )
                                    onFeedback(if (ok) "已保存到相册" else "保存失败")
                                }
                            },
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.Download,
                            contentDescription = "保存到相册",
                            tint = palette.secondaryText,
                            modifier = Modifier.size(16.dp)
                        )
                    }
                }

                Box(
                    modifier = Modifier
                        .size(32.dp)
                        .clip(CircleShape)
                        .background(palette.surfaceElevated)
                        .border(0.5.dp, palette.border, CircleShape)
                        .clickable {
                            val ok = copyPlainTextToClipboard(context, "file_path", link.displayPath)
                            onFeedback(if (ok) "已复制路径：${link.fileName}" else "复制失败")
                        },
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        imageVector = Icons.Rounded.ContentCopy,
                        contentDescription = "复制文件路径",
                        tint = palette.secondaryText,
                        modifier = Modifier.size(15.dp)
                    )
                }

                if (!state.isLoading && state.errorMessage == null &&
                    (state.kind == RemoteFileContentKind.TEXT || state.kind == RemoteFileContentKind.MARKDOWN) &&
                    state.textContent.isNotEmpty()
                ) {
                    Box(
                        modifier = Modifier
                            .size(32.dp)
                            .clip(CircleShape)
                            .background(palette.surfaceElevated)
                            .border(0.5.dp, palette.border, CircleShape)
                            .clickable {
                                val ok = copyPlainTextToClipboard(context, link.fileName, state.textContent)
                                onFeedback(if (ok) "已复制文件内容" else "复制失败")
                            },
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.Code,
                            contentDescription = "复制文件内容",
                            tint = palette.secondaryText,
                            modifier = Modifier.size(16.dp)
                        )
                    }
                }
            }

            HorizontalDivider(thickness = 0.5.dp, color = palette.divider)

            // 正文区
            when {
                state.isLoading -> {
                    Column(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxWidth(),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(12.dp, Alignment.CenterVertically)
                    ) {
                        AgentLoadingIndicator(
                            size = 24.dp,
                            color = palette.primaryText
                        )
                        Text(
                            text = "正在从远程电脑读取文件...",
                            fontSize = 13.5.sp,
                            color = palette.secondaryText
                        )
                    }
                }

                state.errorMessage != null -> {
                    Column(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxWidth()
                            .padding(28.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(12.dp, Alignment.CenterVertically)
                    ) {
                        Box(
                            modifier = Modifier
                                .size(48.dp)
                                .clip(RoundedCornerShape(14.dp))
                                .background(palette.statusRed.copy(alpha = 0.12f)),
                            contentAlignment = Alignment.Center
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.Description,
                                contentDescription = null,
                                tint = palette.statusRed,
                                modifier = Modifier.size(24.dp)
                            )
                        }
                        Text(
                            text = "无法打开文件预览",
                            fontSize = 16.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = palette.primaryText
                        )
                        Text(
                            text = state.errorMessage,
                            fontSize = 13.sp,
                            lineHeight = 19.sp,
                            textAlign = TextAlign.Center,
                            color = palette.secondaryText
                        )
                        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            Row(
                                modifier = Modifier
                                    .clip(CircleShape)
                                    .background(palette.brandAccent)
                                    .clickable { onRetry() }
                                    .padding(horizontal = 18.dp, vertical = 9.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(5.dp)
                            ) {
                                Icon(
                                    imageVector = Icons.Rounded.Refresh,
                                    contentDescription = null,
                                    tint = Color.White,
                                    modifier = Modifier.size(15.dp)
                                )
                                Text(
                                    text = "重试",
                                    fontSize = 13.5.sp,
                                    fontWeight = FontWeight.Medium,
                                    color = Color.White
                                )
                            }
                            Text(
                                text = "复制路径",
                                fontSize = 13.5.sp,
                                fontWeight = FontWeight.Medium,
                                color = palette.primaryText,
                                modifier = Modifier
                                    .clip(CircleShape)
                                    .background(palette.surfaceElevated)
                                    .border(0.6.dp, palette.border, CircleShape)
                                    .clickable {
                                        val ok = copyPlainTextToClipboard(context, "file_path", link.displayPath)
                                        onFeedback(if (ok) "已复制路径：${link.fileName}" else "复制失败")
                                    }
                                    .padding(horizontal = 16.dp, vertical = 9.dp)
                            )
                        }
                    }
                }

                state.kind == RemoteFileContentKind.DIRECTORY -> {
                    Column(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxWidth()
                            .padding(28.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(12.dp, Alignment.CenterVertically)
                    ) {
                        Box(
                            modifier = Modifier
                                .size(52.dp)
                                .clip(RoundedCornerShape(14.dp))
                                .background(palette.brandAccentSoft),
                            contentAlignment = Alignment.Center
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.Folder,
                                contentDescription = null,
                                tint = palette.brandAccent,
                                modifier = Modifier.size(26.dp)
                            )
                        }
                        Text(
                            text = "这是一个文件夹路径",
                            fontSize = 16.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = palette.primaryText
                        )
                        Text(
                            text = link.displayPath,
                            fontSize = 12.5.sp,
                            fontFamily = FontFamily.Monospace,
                            textAlign = TextAlign.Center,
                            color = palette.secondaryText
                        )
                        Text(
                            text = "复制路径",
                            fontSize = 13.5.sp,
                            fontWeight = FontWeight.Medium,
                            color = palette.primaryText,
                            modifier = Modifier
                                .clip(CircleShape)
                                .background(palette.surfaceElevated)
                                .border(0.6.dp, palette.border, CircleShape)
                                .clickable {
                                    val ok = copyPlainTextToClipboard(context, "folder_path", link.displayPath)
                                    onFeedback(if (ok) "已复制路径" else "复制失败")
                                }
                                .padding(horizontal = 18.dp, vertical = 9.dp)
                        )
                    }
                }

                state.kind == RemoteFileContentKind.BINARY -> {
                    Column(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxWidth()
                            .padding(28.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(12.dp, Alignment.CenterVertically)
                    ) {
                        Box(
                            modifier = Modifier
                                .size(52.dp)
                                .clip(RoundedCornerShape(14.dp))
                                .background(palette.surfaceElevated),
                            contentAlignment = Alignment.Center
                        ) {
                            Icon(
                                imageVector = Icons.AutoMirrored.Rounded.InsertDriveFile,
                                contentDescription = null,
                                tint = palette.secondaryText,
                                modifier = Modifier.size(26.dp)
                            )
                        }
                        Text(
                            text = "二进制文件暂不支持文本预览",
                            fontSize = 16.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = palette.primaryText
                        )
                        val infoText = buildList {
                            if (state.mimeType.isNotEmpty()) add(state.mimeType)
                            val sz = formatReadableFileSize(state.sizeBytes)
                            if (sz.isNotEmpty()) add(sz)
                        }.joinToString(" · ")
                        if (infoText.isNotEmpty()) {
                            Text(
                                text = infoText,
                                fontSize = 12.5.sp,
                                color = palette.secondaryText
                            )
                        }
                        Text(
                            text = "复制路径",
                            fontSize = 13.5.sp,
                            fontWeight = FontWeight.Medium,
                            color = palette.primaryText,
                            modifier = Modifier
                                .clip(CircleShape)
                                .background(palette.surfaceElevated)
                                .border(0.6.dp, palette.border, CircleShape)
                                .clickable {
                                    val ok = copyPlainTextToClipboard(context, "file_path", link.displayPath)
                                    onFeedback(if (ok) "已复制路径：${link.fileName}" else "复制失败")
                                }
                                .padding(horizontal = 18.dp, vertical = 9.dp)
                        )
                    }
                }

                state.kind == RemoteFileContentKind.IMAGE -> {
                    val bmp = remember(state.rawBytes) {
                        decodeSampledImageBitmap(state.rawBytes, 2200)
                    }
                    if (bmp != null) {
                        Box(
                            modifier = Modifier
                                .weight(1f)
                                .fillMaxWidth()
                                .background(if (palette.isDark) Color(0xFF0B0B0D) else Color(0xFF141518))
                        ) {
                            ZoomableImageStage(
                                bitmap = bmp,
                                contentDescription = link.fileName,
                                resetKey = link.cleanUri,
                                onTap = {},
                                modifier = Modifier.fillMaxSize()
                            )
                        }
                    } else {
                        Box(
                            modifier = Modifier
                                .weight(1f)
                                .fillMaxWidth(),
                            contentAlignment = Alignment.Center
                        ) {
                            Text(
                                text = "无法解码该图片格式",
                                fontSize = 14.sp,
                                color = palette.secondaryText
                            )
                        }
                    }
                }

                state.kind == RemoteFileContentKind.MARKDOWN && !showRawMarkdown -> {
                    Column(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxWidth()
                            .verticalScroll(rememberScrollState())
                            .padding(horizontal = 18.dp, vertical = 16.dp)
                    ) {
                        if (state.truncated) {
                            TruncatedPreviewBanner()
                            Spacer(modifier = Modifier.height(10.dp))
                        }
                        MarkdownContent(
                            markdown = state.textContent,
                            onOpenFile = { nestedUrl -> onOpenNestedFile(nestedUrl) },
                            onFeedback = onFeedback
                        )
                        Spacer(modifier = Modifier.height(24.dp))
                    }
                }

                else -> {
                    val codeLanguage = remember(link.fileName) {
                        inferCodeLanguageFromFileName(link.fileName)
                    }
                    CodePreviewPane(
                        code = state.textContent,
                        language = codeLanguage,
                        startLine = link.startLine,
                        endLine = link.endLine,
                        truncated = state.truncated,
                        softWrap = softWrap,
                        scrollKey = "${link.cleanUri}_${link.startLine ?: 0}_${showRawMarkdown}",
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxWidth()
                    )
                }
            }
        }
    }
}

@Composable
private fun TruncatedPreviewBanner() {
    val palette = LocalAgyPalette.current
    Text(
        text = "文件体积较大，当前仅展示前段内容预览",
        fontSize = 11.5.sp,
        color = palette.statusOrange,
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(8.dp))
            .background(palette.statusOrange.copy(alpha = 0.12f))
            .padding(horizontal = 10.dp, vertical = 6.dp)
    )
}

@Composable
private fun CodePreviewPane(
    code: String,
    language: String,
    startLine: Int?,
    endLine: Int?,
    truncated: Boolean,
    softWrap: Boolean,
    scrollKey: String,
    modifier: Modifier = Modifier
) {
    val palette = LocalAgyPalette.current
    val scope = rememberCoroutineScope()
    val lines = remember(code) {
        if (code.isEmpty()) listOf("") else code.split('\n').map { it.trimEnd('\r') }
    }
    val lineDigits = remember(lines.size) {
        lines.size.coerceAtLeast(1).toString().length.coerceIn(2, 5)
    }
    val gutterWidth = remember(lineDigits) { (18 + lineDigits * 8).dp }
    val listState = rememberLazyListState()
    val horizontalScrollState = rememberScrollState()

    val highlightStart = startLine?.coerceIn(1, lines.size)
    val highlightEnd = endLine?.coerceIn(highlightStart ?: 1, lines.size) ?: highlightStart

    LaunchedEffect(scrollKey, lines.size) {
        if (highlightStart != null && highlightStart > 1) {
            listState.scrollToItem((highlightStart - 4).coerceAtLeast(0))
        }
    }

    val lineHighlightBg = palette.brandAccent.copy(alpha = if (palette.isDark) 0.16f else 0.09f)
    val gutterBg = if (palette.isDark) Color(0xFF151518) else Color(0xFFF7F8FA)

    Box(modifier = modifier) {
        SelectionContainer {
            LazyColumn(
                state = listState,
                modifier = Modifier.fillMaxSize(),
                contentPadding = PaddingValues(top = 6.dp, bottom = 28.dp)
            ) {
                if (truncated) {
                    item(key = "__truncated__") {
                        Box(modifier = Modifier.padding(horizontal = 12.dp, vertical = 6.dp)) {
                            TruncatedPreviewBanner()
                        }
                    }
                }

                itemsIndexed(
                    items = lines,
                    key = { index, _ -> index }
                ) { index, rawLine ->
                    val lineNo = index + 1
                    val inHighlightRange = highlightStart != null &&
                        highlightEnd != null &&
                        lineNo in highlightStart..highlightEnd
                    val highlighted = remember(rawLine, language, palette.isDark) {
                        highlightCodeSnippet(rawLine, language, palette.isDark)
                    }

                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .background(if (inHighlightRange) lineHighlightBg else Color.Transparent),
                        verticalAlignment = Alignment.Top
                    ) {
                        // 固定宽度左侧行号槽（含品牌色目标行竖标）
                        Row(
                            modifier = Modifier
                                .width(gutterWidth)
                                .background(if (inHighlightRange) lineHighlightBg else gutterBg),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Box(
                                modifier = Modifier
                                    .width(2.5.dp)
                                    .height(20.dp)
                                    .background(if (inHighlightRange) palette.brandAccent else Color.Transparent)
                            )
                            Text(
                                text = lineNo.toString(),
                                fontSize = 11.sp,
                                lineHeight = 20.sp,
                                fontFamily = FontFamily.Monospace,
                                color = if (inHighlightRange) palette.brandAccent else palette.tertiaryText,
                                textAlign = TextAlign.End,
                                modifier = Modifier
                                    .weight(1f)
                                    .padding(end = 8.dp)
                            )
                        }

                        // 右侧源码正文（非换行模式共享同一横滑轨道）
                        Box(
                            modifier = Modifier
                                .weight(1f)
                                .then(
                                    if (softWrap) {
                                        Modifier
                                    } else {
                                        Modifier.horizontalScroll(horizontalScrollState)
                                    }
                                )
                                .padding(horizontal = 10.dp)
                        ) {
                            Text(
                                text = highlighted,
                                style = TextStyle(
                                    fontSize = 12.5.sp,
                                    lineHeight = 20.sp,
                                    fontFamily = FontFamily.Monospace,
                                    color = palette.primaryText
                                ),
                                softWrap = softWrap
                            )
                        }
                    }
                }
            }
        }

        // 有行号锚点时在右下角提供快速跳回目标行的小浮标
        if (highlightStart != null) {
            Row(
                modifier = Modifier
                    .align(Alignment.BottomEnd)
                    .padding(end = 16.dp, bottom = 16.dp)
                    .clip(CircleShape)
                    .background(palette.surfaceElevated.copy(alpha = 0.94f))
                    .border(0.6.dp, palette.border, CircleShape)
                    .clickable {
                        scope.launch {
                            listState.animateScrollToItem((highlightStart - 4).coerceAtLeast(0))
                        }
                    }
                    .padding(horizontal = 11.dp, vertical = 7.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(5.dp)
            ) {
                Icon(
                    imageVector = Icons.Rounded.MyLocation,
                    contentDescription = "定位到目标行",
                    tint = palette.brandAccent,
                    modifier = Modifier.size(14.dp)
                )
                Text(
                    text = "L$highlightStart",
                    fontSize = 11.5.sp,
                    fontWeight = FontWeight.Medium,
                    fontFamily = FontFamily.Monospace,
                    color = palette.primaryText
                )
            }
        }
    }
}

/**
 * 点击/长按用户消息气泡弹出的底部操作菜单（编辑并重发 / 撤回到此处 / 复制消息）
 */
@Composable
fun UserMessageActionsSheet(
    step: ConversationStep,
    onEditAndResend: () -> Unit,
    onRevertHere: () -> Unit,
    onFeedback: (String) -> Unit,
    onDismiss: () -> Unit
) {
    val palette = LocalAgyPalette.current
    val context = LocalContext.current
    val cleanText = remember(step.userText) {
        val raw = step.userText.trim()
        if (raw.startsWith("[发送了 ") && raw.endsWith(" 个附件]")) "" else raw
    }
    val isQueued = step.status == CortexStepStatus.QUEUED

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .navigationBarsPadding()
            .padding(start = 16.dp, end = 16.dp, top = 10.dp, bottom = 20.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)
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

        if (cleanText.isNotEmpty()) {
            Text(
                text = cleanText,
                fontSize = 13.sp,
                lineHeight = 19.sp,
                color = palette.secondaryText,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.padding(horizontal = 4.dp)
            )
        }

        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(16.dp))
                .background(palette.surfaceGroup)
                .border(0.5.dp, palette.border, RoundedCornerShape(16.dp))
        ) {
            UserMessageActionRow(
                icon = Icons.Rounded.Edit,
                iconTint = palette.brandAccent,
                title = if (isQueued) "编辑排队消息" else "编辑并重发",
                subtitle = if (isQueued) "取消排队并填回输入框修改" else "撤回到此消息前，并将原文填回输入框修改",
                onClick = {
                    onDismiss()
                    onEditAndResend()
                }
            )
            HorizontalDivider(
                thickness = 0.5.dp,
                color = palette.divider,
                modifier = Modifier.padding(start = 52.dp)
            )
            UserMessageActionRow(
                icon = Icons.AutoMirrored.Rounded.Undo,
                iconTint = palette.statusOrange,
                title = if (isQueued) "取消排队发送" else "撤回到此处",
                subtitle = if (isQueued) "从发送队列移除该消息" else "移除该条消息及之后的对话步骤",
                onClick = {
                    onDismiss()
                    onRevertHere()
                }
            )
            if (cleanText.isNotEmpty()) {
                HorizontalDivider(
                    thickness = 0.5.dp,
                    color = palette.divider,
                    modifier = Modifier.padding(start = 52.dp)
                )
                UserMessageActionRow(
                    icon = Icons.Rounded.ContentCopy,
                    iconTint = palette.secondaryText,
                    title = "复制消息",
                    subtitle = "复制该条消息文字到剪贴板",
                    onClick = {
                        val ok = copyPlainTextToClipboard(context, "user_message", cleanText)
                        onFeedback(if (ok) "已复制消息内容" else "复制失败")
                        onDismiss()
                    }
                )
            }
        }
    }
}

@Composable
private fun UserMessageActionRow(
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    iconTint: Color,
    title: String,
    subtitle: String,
    onClick: () -> Unit
) {
    val palette = LocalAgyPalette.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable { onClick() }
            .padding(horizontal = 14.dp, vertical = 13.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Box(
            modifier = Modifier
                .size(32.dp)
                .clip(RoundedCornerShape(9.dp))
                .background(iconTint.copy(alpha = 0.12f)),
            contentAlignment = Alignment.Center
        ) {
            Icon(
                imageVector = icon,
                contentDescription = null,
                tint = iconTint,
                modifier = Modifier.size(17.dp)
            )
        }
        Column(
            modifier = Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(2.dp)
        ) {
            Text(
                text = title,
                fontSize = 14.5.sp,
                fontWeight = FontWeight.Medium,
                color = palette.primaryText
            )
            Text(
                text = subtitle,
                fontSize = 11.5.sp,
                color = palette.tertiaryText,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
    }
}

/**
 * 撤回 / 编辑消息确认弹窗（展示 GetRevertPreview 受影响代码文件列表与「仅撤回对话」选项）
 */
@Composable
fun RevertConfirmSheet(
    state: RevertConfirmDialogState,
    onToggleConversationOnly: (Boolean) -> Unit,
    onConfirm: () -> Unit,
    onDismiss: () -> Unit
) {
    val palette = LocalAgyPalette.current

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .navigationBarsPadding()
            .padding(start = 18.dp, end = 18.dp, top = 10.dp, bottom = 22.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp)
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

        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(
                text = if (state.isEditMode) "确认撤回并编辑消息" else "确认撤回到该消息之前",
                fontSize = 17.5.sp,
                fontWeight = FontWeight.SemiBold,
                color = palette.primaryText
            )
            Text(
                text = if (state.isEditMode) {
                    "将回退该消息及之后的对话步骤，并将原消息文字自动填回底部输入框。"
                } else {
                    "将回退该消息及之后的对话步骤，此操作与电脑端 Antigravity 实时同步。"
                },
                fontSize = 12.5.sp,
                lineHeight = 18.sp,
                color = palette.secondaryText
            )
        }

        if (state.isLoadingPreview) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(12.dp))
                    .background(palette.surfaceGroup)
                    .border(0.5.dp, palette.border, RoundedCornerShape(12.dp))
                    .padding(horizontal = 14.dp, vertical = 11.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                AgentLoadingIndicator(
                    size = 15.dp,
                    color = palette.primaryText
                )
                Text(
                    text = "正在检查电脑端将被回滚的文件变更...",
                    fontSize = 12.5.sp,
                    color = palette.secondaryText
                )
            }
        } else if (state.affectedFiles.isNotEmpty() && !state.conversationOnly) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(14.dp))
                    .background(palette.surfaceGroup)
                    .border(0.5.dp, palette.border, RoundedCornerShape(14.dp))
                    .padding(horizontal = 14.dp, vertical = 10.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                Text(
                    text = "以下 ${state.affectedFiles.size} 个文件的代码修改也将同步回滚：",
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Medium,
                    color = palette.statusOrange
                )
                state.affectedFiles.take(6).forEach { f ->
                    val (tagText, tagColor) = when (f.actionType) {
                        2 -> "移除新建" to palette.statusRed
                        3 -> "恢复删除" to palette.statusGreen
                        else -> "还原修改" to palette.statusOrange
                    }
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Text(
                            text = f.displayPath,
                            fontSize = 12.sp,
                            fontFamily = FontFamily.Monospace,
                            color = palette.primaryText,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f)
                        )
                        Text(
                            text = tagText,
                            fontSize = 10.5.sp,
                            color = tagColor,
                            modifier = Modifier
                                .clip(CircleShape)
                                .background(tagColor.copy(alpha = 0.12f))
                                .padding(horizontal = 7.dp, vertical = 1.5.dp)
                        )
                    }
                }
                if (state.affectedFiles.size > 6) {
                    Text(
                        text = "其余 ${state.affectedFiles.size - 6} 个文件省略显示",
                        fontSize = 11.sp,
                        color = palette.tertiaryText
                    )
                }
            }
        }

        // 仅撤回对话、保留代码改动开关
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(14.dp))
                .background(palette.surfaceGroup)
                .border(0.5.dp, palette.border, RoundedCornerShape(14.dp))
                .clickable(enabled = !state.isSubmitting) {
                    onToggleConversationOnly(!state.conversationOnly)
                }
                .padding(horizontal = 14.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(2.dp)
            ) {
                Text(
                    text = "仅撤回对话记录",
                    fontSize = 14.sp,
                    fontWeight = FontWeight.Medium,
                    color = palette.primaryText
                )
                Text(
                    text = "开启后将保留电脑端工作区已完成的代码修改",
                    fontSize = 11.5.sp,
                    color = palette.tertiaryText
                )
            }
            Switch(
                checked = state.conversationOnly,
                enabled = !state.isSubmitting,
                onCheckedChange = { onToggleConversationOnly(it) }
            )
        }

        if (!state.errorMessage.isNullOrEmpty()) {
            Text(
                text = state.errorMessage,
                fontSize = 12.sp,
                color = palette.statusRed,
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(10.dp))
                    .background(palette.statusRed.copy(alpha = 0.1f))
                    .padding(horizontal = 12.dp, vertical = 8.dp)
            )
        }

        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Box(
                modifier = Modifier
                    .weight(1f)
                    .height(42.dp)
                    .clip(CircleShape)
                    .background(palette.surfaceGroup)
                    .border(0.6.dp, palette.border, CircleShape)
                    .clickable(enabled = !state.isSubmitting) { onDismiss() },
                contentAlignment = Alignment.Center
            ) {
                Text(
                    text = "取消",
                    fontSize = 14.sp,
                    fontWeight = FontWeight.Medium,
                    color = palette.primaryText
                )
            }

            Box(
                modifier = Modifier
                    .weight(1f)
                    .height(42.dp)
                    .clip(CircleShape)
                    .background(if (state.isEditMode) palette.brandAccent else palette.statusOrange)
                    .clickable(enabled = !state.isSubmitting) { onConfirm() },
                contentAlignment = Alignment.Center
            ) {
                if (state.isSubmitting) {
                    AgentLoadingIndicator(
                        size = 18.dp,
                        color = Color.White
                    )
                } else {
                    Text(
                        text = if (state.isEditMode) "撤回并编辑" else "确认撤回",
                        fontSize = 14.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = Color.White
                    )
                }
            }
        }
    }
}
