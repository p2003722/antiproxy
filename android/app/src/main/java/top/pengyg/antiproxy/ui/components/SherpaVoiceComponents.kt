package top.pengyg.antiproxy.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.DeleteOutline
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.CloudDownload
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.RadioButtonUnchecked
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.kyant.shapes.RoundedRectangle as KyantRoundedRectangle
import top.pengyg.antiproxy.speech.SherpaDownloadPhase
import top.pengyg.antiproxy.speech.SherpaModelCatalog
import top.pengyg.antiproxy.speech.SherpaModelManager
import top.pengyg.antiproxy.speech.SherpaModelSpec
import top.pengyg.antiproxy.speech.VoiceRecognitionEngine
import top.pengyg.antiproxy.state.AppState
import top.pengyg.antiproxy.ui.theme.LocalAgyPalette

/**
 * 首次使用语音入口时弹出的 Sherpa-ONNX 离线模型按需下载提示弹窗
 */
@Composable
fun SherpaFirstUsePromptDialog(
    appState: AppState,
    modelManager: SherpaModelManager,
    onDismiss: () -> Unit
) {
    val palette = LocalAgyPalette.current
    var selectedModelId by remember { mutableStateOf(appState.sherpaModelId) }
    val selectedSpec = remember(selectedModelId) { SherpaModelCatalog.findById(selectedModelId) }
    val isDownloading = modelManager.isDownloading
    val isExtracting = modelManager.downloadPhase == SherpaDownloadPhase.EXTRACTING

    Dialog(
        onDismissRequest = {
            if (!isDownloading) {
                appState.markSherpaDownloadPrompted(true)
            }
            onDismiss()
        },
        properties = DialogProperties(usePlatformDefaultWidth = false)
    ) {
        val cardShape = KyantRoundedRectangle(26.dp)
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 22.dp)
                .clip(cardShape)
                .background(palette.surfaceGroup)
                .border(0.8.dp, palette.border, cardShape)
                .padding(horizontal = 20.dp, vertical = 20.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            // 顶部图标与标题
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                Box(
                    modifier = Modifier
                        .size(42.dp)
                        .clip(CircleShape)
                        .background(palette.brandAccentSoft),
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        imageVector = Icons.Rounded.GraphicEq,
                        contentDescription = null,
                        tint = palette.brandAccent,
                        modifier = Modifier.size(22.dp)
                    )
                }
                Column(
                    modifier = Modifier.weight(1f),
                    verticalArrangement = Arrangement.spacedBy(2.dp)
                ) {
                    Text(
                        text = "启用 Sherpa-ONNX 离线语音？",
                        fontSize = 16.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = palette.primaryText
                    )
                    Text(
                        text = "按需下载模型，无需系统语音服务",
                        fontSize = 12.sp,
                        color = palette.secondaryText
                    )
                }
            }

            Text(
                text = "已内置 Sherpa-ONNX 端侧识别引擎。下载离线模型后可在本地快速将语音转为文字；如暂不下载，仍可使用系统识别或直发语音消息，后续可随时在「我的」中配置。",
                fontSize = 13.sp,
                lineHeight = 19.sp,
                color = palette.secondaryText
            )

            // 模型二选一列表
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                SherpaModelCatalog.MODELS.forEach { spec ->
                    val picked = selectedModelId == spec.id
                    val installed = modelManager.isModelInstalled(spec.id)
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(14.dp))
                            .background(
                                if (picked) palette.brandAccent.copy(alpha = if (palette.isDark) 0.18f else 0.09f)
                                else palette.pillBackground
                            )
                            .border(
                                width = if (picked) 1.dp else 0.6.dp,
                                color = if (picked) palette.brandAccent.copy(alpha = 0.6f) else palette.border,
                                shape = RoundedCornerShape(14.dp)
                            )
                            .clickable(enabled = !isDownloading) {
                                selectedModelId = spec.id
                            }
                            .padding(horizontal = 12.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        Icon(
                            imageVector = if (picked) Icons.Rounded.CheckCircle else Icons.Rounded.RadioButtonUnchecked,
                            contentDescription = null,
                            tint = if (picked) palette.brandAccent else palette.tertiaryText,
                            modifier = Modifier.size(19.dp)
                        )
                        Column(
                            modifier = Modifier.weight(1f),
                            verticalArrangement = Arrangement.spacedBy(2.dp)
                        ) {
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(6.dp)
                            ) {
                                Text(
                                    text = spec.displayName,
                                    fontSize = 13.5.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = palette.primaryText,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis
                                )
                                Text(
                                    text = if (installed) "已就绪" else spec.badge,
                                    fontSize = 10.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = if (installed) palette.statusGreen else palette.brandAccent,
                                    modifier = Modifier
                                        .clip(CircleShape)
                                        .background(
                                            if (installed) palette.statusGreen.copy(alpha = 0.14f)
                                            else palette.brandAccentSoft
                                        )
                                        .padding(horizontal = 6.dp, vertical = 1.dp)
                                )
                            }
                            Text(
                                text = "${spec.description} · 约 ${spec.approximateSizeMb} MB",
                                fontSize = 11.5.sp,
                                lineHeight = 16.sp,
                                color = palette.secondaryText
                            )
                        }
                    }
                }
            }

            // 下载实时进度区
            if (isDownloading || modelManager.downloadPhase == SherpaDownloadPhase.FAILED) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(12.dp))
                        .background(palette.pillBackground)
                        .padding(horizontal = 12.dp, vertical = 10.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(
                            text = modelManager.statusMessage.ifEmpty { "准备下载..." },
                            fontSize = 12.sp,
                            color = if (modelManager.downloadPhase == SherpaDownloadPhase.FAILED) {
                                palette.statusRed
                            } else {
                                palette.primaryText
                            },
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f)
                        )
                        if (isDownloading && !isExtracting) {
                            Text(
                                text = "${(modelManager.downloadProgress * 100).toInt()}%",
                                fontSize = 11.5.sp,
                                fontFamily = FontFamily.Monospace,
                                fontWeight = FontWeight.SemiBold,
                                color = palette.brandAccent
                            )
                        }
                    }
                    if (isDownloading) {
                        if (isExtracting) {
                            LinearProgressIndicator(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .height(5.dp)
                                    .clip(CircleShape),
                                color = palette.brandAccent,
                                trackColor = palette.border
                            )
                        } else {
                            LinearProgressIndicator(
                                progress = { modelManager.downloadProgress.coerceIn(0f, 1f) },
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .height(5.dp)
                                    .clip(CircleShape),
                                color = palette.brandAccent,
                                trackColor = palette.border
                            )
                        }
                    }
                }
            }

            // 底部行动按钮
            if (isDownloading) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    LiquidGlassButton(
                        onClick = { modelManager.cancelDownload() },
                        tintColor = palette.pillBackground,
                        height = 42.dp,
                        modifier = Modifier.weight(1f)
                    ) {
                        Text(
                            text = "取消下载",
                            fontSize = 13.5.sp,
                            fontWeight = FontWeight.Medium,
                            color = palette.statusRed
                        )
                    }
                    LiquidGlassButton(
                        onClick = {
                            appState.markSherpaDownloadPrompted(true)
                            onDismiss()
                        },
                        prominent = true,
                        tintColor = palette.brandAccent,
                        height = 42.dp,
                        modifier = Modifier.weight(1f)
                    ) {
                        Text("后台继续下载", fontSize = 13.5.sp, fontWeight = FontWeight.SemiBold)
                    }
                }
            } else {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    LiquidGlassButton(
                        onClick = {
                            appState.markSherpaDownloadPrompted(true)
                            onDismiss()
                        },
                        tintColor = palette.pillBackground,
                        height = 42.dp,
                        modifier = Modifier.weight(1f)
                    ) {
                        Text(
                            text = "暂不下载",
                            fontSize = 13.5.sp,
                            fontWeight = FontWeight.Medium,
                            color = palette.secondaryText
                        )
                    }
                    LiquidGlassButton(
                        onClick = {
                            appState.updateSherpaModelId(selectedSpec.id)
                            appState.updateVoiceRecognitionEngine(VoiceRecognitionEngine.SHERPA_ONNX)
                            appState.markSherpaDownloadPrompted(true)
                            modelManager.startDownload(selectedSpec.id) { ok, msg ->
                                appState.showToast(msg)
                                if (ok) {
                                    onDismiss()
                                }
                            }
                        },
                        prominent = true,
                        tintColor = palette.brandAccent,
                        height = 42.dp,
                        horizontalPadding = 12.dp,
                        modifier = Modifier.weight(1.45f)
                    ) {
                        Text(
                            text = "立即下载（${selectedSpec.approximateSizeMb}MB）",
                            fontSize = 13.sp,
                            fontWeight = FontWeight.SemiBold,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }
            }
        }
    }
}

/**
 * 「我的」页面中的语音识别引擎与 Sherpa-ONNX 离线模型管理分组卡片
 */
@Composable
fun VoiceRecognitionSettingsSection(
    appState: AppState,
    modelManager: SherpaModelManager,
    modifier: Modifier = Modifier
) {
    val palette = LocalAgyPalette.current
    val currentEngine = appState.voiceRecognitionEngine

    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Text(
            text = "语音识别与离线模型",
            fontSize = 12.sp,
            fontWeight = FontWeight.Medium,
            color = palette.secondaryText,
            modifier = Modifier.padding(horizontal = 4.dp)
        )

        SettingsGroupCard {
            // 1. 语音识别引擎分段选择
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 16.dp, vertical = 12.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        text = "语音识别方式",
                        fontSize = 14.sp,
                        fontWeight = FontWeight.Medium,
                        color = palette.primaryText,
                        modifier = Modifier.weight(1f)
                    )
                    Text(
                        text = currentEngine.fullTitle,
                        fontSize = 11.5.sp,
                        color = palette.tertiaryText,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }

                LiquidGlassSegmentedControl(
                    options = VoiceRecognitionEngine.entries.map { it to it.shortLabel },
                    selectedKey = currentEngine,
                    onSelect = { engine ->
                        appState.updateVoiceRecognitionEngine(engine)
                        if (engine == VoiceRecognitionEngine.SHERPA_ONNX && !modelManager.hasAnyInstalledModel()) {
                            appState.showToast("已选 Sherpa-ONNX 离线转写，请在下方按需下载模型")
                        } else {
                            appState.showToast("语音模式已切换为：${engine.fullTitle}")
                        }
                    }
                )

                Text(
                    text = currentEngine.description,
                    fontSize = 11.5.sp,
                    lineHeight = 16.sp,
                    color = palette.tertiaryText
                )
            }

            HorizontalDivider(
                thickness = 0.5.dp,
                color = palette.divider,
                modifier = Modifier.padding(horizontal = 16.dp)
            )

            // 2. 松手自动发送开关
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable { appState.updateAutoSendOnVoiceRelease(!appState.autoSendOnVoiceRelease) }
                    .padding(horizontal = 16.dp, vertical = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                Column(
                    modifier = Modifier.weight(1f),
                    verticalArrangement = Arrangement.spacedBy(2.dp)
                ) {
                    Text(
                        text = "语音松手自动发送",
                        fontSize = 14.5.sp,
                        color = palette.primaryText
                    )
                    Text(
                        text = "关闭后将先填入输入框供编辑确认",
                        fontSize = 11.5.sp,
                        color = palette.tertiaryText
                    )
                }
                LiquidGlassSwitch(
                    checked = appState.autoSendOnVoiceRelease,
                    onCheckedChange = { appState.updateAutoSendOnVoiceRelease(it) }
                )
            }

            HorizontalDivider(
                thickness = 0.5.dp,
                color = palette.divider,
                modifier = Modifier.padding(horizontal = 16.dp)
            )

            // 3. Sherpa-ONNX 离线模型按需下载与管理列表
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 16.dp, vertical = 12.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        text = "Sherpa-ONNX 离线语音模型",
                        fontSize = 13.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = palette.primaryText,
                        modifier = Modifier.weight(1f)
                    )
                    Text(
                        text = if (modelManager.hasAnyInstalledModel()) "已安装 ${modelManager.installedModelIds.size} 个" else "未下载",
                        fontSize = 11.5.sp,
                        color = if (modelManager.hasAnyInstalledModel()) palette.statusGreen else palette.tertiaryText
                    )
                }

                SherpaModelCatalog.MODELS.forEach { spec ->
                    SherpaModelItemRow(
                        spec = spec,
                        isSelected = appState.sherpaModelId == spec.id,
                        isInstalled = modelManager.isModelInstalled(spec.id),
                        installedSizeBytes = modelManager.installedSizesBytes[spec.id] ?: 0L,
                        isThisDownloading = modelManager.activeDownloadModelId == spec.id && modelManager.isDownloading,
                        isAnyDownloading = modelManager.isDownloading,
                        downloadPhase = modelManager.downloadPhase,
                        downloadProgress = modelManager.downloadProgress,
                        statusMessage = modelManager.statusMessage,
                        onSelect = {
                            appState.updateSherpaModelId(spec.id)
                            appState.updateVoiceRecognitionEngine(VoiceRecognitionEngine.SHERPA_ONNX)
                            if (modelManager.isModelInstalled(spec.id)) {
                                appState.showToast("已切换离线模型：${spec.displayName}")
                            }
                        },
                        onDownload = {
                            appState.updateSherpaModelId(spec.id)
                            appState.updateVoiceRecognitionEngine(VoiceRecognitionEngine.SHERPA_ONNX)
                            appState.markSherpaDownloadPrompted(true)
                            modelManager.startDownload(spec.id) { _, msg ->
                                appState.showToast(msg)
                            }
                        },
                        onCancelDownload = { modelManager.cancelDownload() },
                        onDelete = {
                            modelManager.deleteModel(spec.id)
                            appState.showToast("已删除模型：${spec.displayName}")
                        }
                    )
                }

                if (modelManager.downloadPhase == SherpaDownloadPhase.FAILED && !modelManager.errorMessage.isNullOrBlank()) {
                    Text(
                        text = modelManager.errorMessage!!,
                        fontSize = 11.5.sp,
                        color = palette.statusRed
                    )
                }
            }
        }
    }
}

@Composable
private fun SherpaModelItemRow(
    spec: SherpaModelSpec,
    isSelected: Boolean,
    isInstalled: Boolean,
    installedSizeBytes: Long,
    isThisDownloading: Boolean,
    isAnyDownloading: Boolean,
    downloadPhase: SherpaDownloadPhase,
    downloadProgress: Float,
    statusMessage: String,
    onSelect: () -> Unit,
    onDownload: () -> Unit,
    onCancelDownload: () -> Unit,
    onDelete: () -> Unit
) {
    val palette = LocalAgyPalette.current

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(13.dp))
            .background(
                if (isSelected && isInstalled) palette.brandAccent.copy(alpha = if (palette.isDark) 0.18f else 0.09f)
                else palette.pillBackground
            )
            .border(
                width = if (isSelected && isInstalled) 0.9.dp else 0.5.dp,
                color = if (isSelected && isInstalled) palette.brandAccent.copy(alpha = 0.55f) else palette.border,
                shape = RoundedCornerShape(13.dp)
            )
            .clickable(enabled = isInstalled && !isAnyDownloading, onClick = onSelect)
            .padding(horizontal = 12.dp, vertical = 10.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(3.dp)
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    Text(
                        text = spec.displayName,
                        fontSize = 13.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = palette.primaryText,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    val tagText = when {
                        isInstalled && isSelected -> "当前使用"
                        isInstalled -> "已下载"
                        else -> spec.badge
                    }
                    val tagColor = if (isInstalled) palette.statusGreen else palette.brandAccent
                    Text(
                        text = tagText,
                        fontSize = 10.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = tagColor,
                        modifier = Modifier
                            .clip(CircleShape)
                            .background(tagColor.copy(alpha = 0.14f))
                            .padding(horizontal = 6.dp, vertical = 1.dp)
                    )
                }
                val sizeLabel = if (isInstalled && installedSizeBytes > 0L) {
                    "已占用 ${SherpaModelManager.formatBytes(installedSizeBytes)}"
                } else {
                    "下载包约 ${spec.approximateSizeMb} MB"
                }
                Text(
                    text = "$sizeLabel · ${spec.description}",
                    fontSize = 11.5.sp,
                    lineHeight = 15.5.sp,
                    color = palette.secondaryText
                )
            }

            when {
                isThisDownloading -> {
                    Box(
                        modifier = Modifier
                            .size(32.dp)
                            .clip(CircleShape)
                            .background(palette.statusRed.copy(alpha = 0.14f))
                            .clickable(onClick = onCancelDownload),
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.Close,
                            contentDescription = "取消下载",
                            tint = palette.statusRed,
                            modifier = Modifier.size(16.dp)
                        )
                    }
                }
                isInstalled -> {
                    Box(
                        modifier = Modifier
                            .size(32.dp)
                            .clip(CircleShape)
                            .background(palette.surfaceGroup)
                            .clickable(onClick = onDelete),
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            imageVector = Icons.Outlined.DeleteOutline,
                            contentDescription = "删除模型",
                            tint = palette.statusRed,
                            modifier = Modifier.size(17.dp)
                        )
                    }
                }
                else -> {
                    Row(
                        modifier = Modifier
                            .clip(CircleShape)
                            .background(
                                if (isAnyDownloading) palette.surfaceGroup else palette.brandAccent
                            )
                            .clickable(enabled = !isAnyDownloading, onClick = onDownload)
                            .padding(horizontal = 11.dp, vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(4.dp)
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.CloudDownload,
                            contentDescription = null,
                            tint = if (isAnyDownloading) palette.tertiaryText else Color.White,
                            modifier = Modifier.size(14.dp)
                        )
                        Text(
                            text = "下载",
                            fontSize = 12.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = if (isAnyDownloading) palette.tertiaryText else Color.White
                        )
                    }
                }
            }
        }

        if (isThisDownloading) {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        text = statusMessage.ifEmpty { "正在下载..." },
                        fontSize = 11.sp,
                        color = palette.secondaryText,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f)
                    )
                    if (downloadPhase != SherpaDownloadPhase.EXTRACTING) {
                        Spacer(modifier = Modifier.size(6.dp))
                        Text(
                            text = "${(downloadProgress * 100).toInt()}%",
                            fontSize = 11.sp,
                            fontFamily = FontFamily.Monospace,
                            fontWeight = FontWeight.SemiBold,
                            color = palette.brandAccent
                        )
                    }
                }
                if (downloadPhase == SherpaDownloadPhase.EXTRACTING) {
                    LinearProgressIndicator(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(4.dp)
                            .clip(CircleShape),
                        color = palette.brandAccent,
                        trackColor = palette.border
                    )
                } else {
                    LinearProgressIndicator(
                        progress = { downloadProgress.coerceIn(0f, 1f) },
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(4.dp)
                            .clip(CircleShape),
                        color = palette.brandAccent,
                        trackColor = palette.border
                    )
                }
            }
        }
    }
}
