package top.pengyg.antiproxy.ui.components

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.ChevronRight
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Computer
import androidx.compose.material.icons.rounded.Dashboard
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material.icons.rounded.Language
import androidx.compose.material.icons.rounded.MoreHoriz
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Speed
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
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
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.kyant.backdrop.Backdrop
import com.kyant.shapes.Capsule
import com.kyant.shapes.RoundedRectangle as KyantRoundedRectangle
import kotlinx.coroutines.launch
import top.pengyg.antiproxy.common.AppConstants
import top.pengyg.antiproxy.model.TunnelStateKind
import top.pengyg.antiproxy.protocol.RemoteWorkspaceController
import top.pengyg.antiproxy.state.AppState
import top.pengyg.antiproxy.ui.theme.LocalAgyPalette
import top.pengyg.antiproxy.util.Haptics
import top.pengyg.antiproxy.web.WebCoordinator
import kotlin.math.roundToInt

/**
 * 无边界双行工作台顶栏（左圆错落双横线 + 左对齐会话标题/带状态点设备行 + 右侧合并胶囊，零底部分割线）
 */
@Composable
fun TopStatusBar(
    appState: AppState,
    coordinator: WebCoordinator,
    onOpenSettings: () -> Unit,
    modifier: Modifier = Modifier,
    remoteController: RemoteWorkspaceController? = null,
    isShowingWebLogin: Boolean = false,
    onToggleWorkspaceMode: () -> Unit = {},
    onScrollToApproval: () -> Unit = {},
    onOpenModelPicker: () -> Unit = {},
    onOpenMoreMenu: () -> Unit = {},
    glassBackdrop: Backdrop? = null
) {
    val palette = LocalAgyPalette.current
    val scope = rememberCoroutineScope()

    val isNativeActive = appState.useNativeWorkspace && !isShowingWebLogin && remoteController != null

    Column(
        modifier = modifier
            .fillMaxWidth()
            .background(if (isNativeActive && glassBackdrop != null) Color.Transparent else palette.pageBackground)
    ) {
        if (isNativeActive) {
            NativeTopHeaderRow(
                appState = appState,
                controller = remoteController!!,
                onScrollToApproval = onScrollToApproval,
                onOpenMoreMenu = onOpenMoreMenu,
                glassBackdrop = glassBackdrop
            )
        } else {
            WebTopHeaderRow(
                appState = appState,
                coordinator = coordinator,
                isShowingWebLogin = isShowingWebLogin,
                onOpenSettings = onOpenSettings,
                onToggleWorkspaceMode = onToggleWorkspaceMode,
                onRefresh = {
                    coordinator.reloadPage()
                    scope.launch { coordinator.refreshLatency() }
                }
            )
            HorizontalDivider(thickness = 0.5.dp, color = palette.divider)
        }
    }
}

@Composable
private fun NativeTopHeaderRow(
    appState: AppState,
    controller: RemoteWorkspaceController,
    onScrollToApproval: () -> Unit,
    onOpenMoreMenu: () -> Unit,
    glassBackdrop: Backdrop? = null
) {
    val palette = LocalAgyPalette.current
    val navCtx = androidx.compose.ui.platform.LocalContext.current

    val statusDotColor = when {
        controller.isConnecting || appState.tunnelStatus.kind == TunnelStateKind.Connecting -> palette.statusOrange
        controller.selectedInstanceOnline && controller.errorMessage == null -> palette.statusGreen
        appState.tunnelStatus.kind == TunnelStateKind.Failed || controller.errorMessage != null -> palette.statusRed
        else -> palette.tertiaryText
    }

    val isWelcomeBlank = controller.activeCascadeId.isEmpty() && controller.steps.isEmpty()
    val titleText = when {
        isWelcomeBlank -> "Antigravity"
        controller.activeTitle.isNotEmpty() && controller.activeTitle != "加载会话中..." -> controller.activeTitle
        else -> "Antigravity"
    }

    val deviceLabel = controller.selectedInstanceName.ifEmpty { "等待连接主机" }

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .height(58.dp)
            .padding(horizontal = 16.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        // 左侧 40dp 悬浮圆形液态玻璃菜单钮（左对齐长短错落双横线）
        LiquidGlassIconButton(
            size = 40.dp,
            backdrop = glassBackdrop,
            onClick = { controller.showConversationDrawer = true }
        ) {
            WorkBuddyMenuGlyph(color = palette.primaryText, size = 16.dp)
        }

        // 中部柔和磨砂液态玻璃标题胶囊（防止底层滚动文字穿越碰撞，保持主标题与设备状态 100% 锐利可读）
        val centerGlassTint = if (glassBackdrop != null) {
            if (palette.isDark) Color(0xFF1A1B21).copy(alpha = 0.82f)
            else Color(0xFFFAFBFD).copy(alpha = 0.86f)
        } else {
            palette.pillBackground
        }
        Row(
            modifier = Modifier
                .weight(1f)
                .height(42.dp)
                .applyLiquidGlassSurface(
                    shape = { Capsule() },
                    backdrop = glassBackdrop,
                    tintColor = centerGlassTint,
                    blurRadius = 16.dp,
                    refractionHeight = 6.dp,
                    refractionAmount = 10.dp,
                    shadowRadius = 12.dp
                )
                .clickable { controller.showDevicePicker = true }
                .padding(horizontal = 14.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Column(
                modifier = Modifier.fillMaxWidth(),
                verticalArrangement = Arrangement.spacedBy(0.dp)
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    Text(
                        text = titleText,
                        fontSize = 14.5.sp,
                        lineHeight = 18.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = palette.primaryText,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f, fill = false)
                    )

                    if (appState.hasPendingApproval) {
                        Text(
                            text = "待审批",
                            fontSize = 9.5.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = palette.statusOrange,
                            modifier = Modifier
                                .clip(CircleShape)
                                .background(palette.statusOrange.copy(alpha = 0.16f))
                                .clickable { onScrollToApproval() }
                                .padding(horizontal = 6.dp, vertical = 1.dp)
                        )
                    }
                }

                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    WorkBuddyMonitorBadgeIcon(
                        iconColor = palette.secondaryText,
                        dotColor = statusDotColor,
                        badgeRingColor = if (palette.isDark) Color(0xFF1A1B21) else Color(0xFFFAFBFD),
                        size = 13.dp
                    )
                    Text(
                        text = deviceLabel,
                        fontSize = 11.sp,
                        lineHeight = 14.sp,
                        color = palette.secondaryText,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f, fill = false)
                    )
                    Icon(
                        imageVector = Icons.Rounded.ChevronRight,
                        contentDescription = "选择设备",
                        tint = palette.tertiaryText,
                        modifier = Modifier.size(13.dp)
                    )
                }
            }
        }

        // 右侧操作区：对话中显示融合型双控液态玻璃胶囊 [气泡+ | •••]，欢迎页保持悬浮圆形玻璃钮 •••
        if (!isWelcomeBlank) {
            LiquidGlassCapsule(
                backdrop = glassBackdrop,
                height = 40.dp,
                contentPaddingHorizontal = 5.dp
            ) {
                Box(
                    modifier = Modifier
                        .size(34.dp)
                        .clip(CircleShape)
                        .clickable {
                            Haptics.impact(navCtx)
                            controller.startDraftConversation()
                        },
                    contentAlignment = Alignment.Center
                ) {
                    WorkBuddyChatPlusGlyph(color = palette.primaryText, size = 18.dp)
                }
                Box(
                    modifier = Modifier
                        .size(34.dp)
                        .clip(CircleShape)
                        .clickable {
                            Haptics.impact(navCtx)
                            onOpenMoreMenu()
                        },
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        imageVector = Icons.Rounded.MoreHoriz,
                        contentDescription = "更多操作",
                        tint = palette.primaryText,
                        modifier = Modifier.size(19.dp)
                    )
                }
            }
        } else {
            LiquidGlassIconButton(
                size = 40.dp,
                backdrop = glassBackdrop,
                onClick = onOpenMoreMenu
            ) {
                Icon(
                    imageVector = Icons.Rounded.MoreHoriz,
                    contentDescription = "更多操作",
                    tint = palette.primaryText,
                    modifier = Modifier.size(19.dp)
                )
            }
        }
    }
}

/**
 * 与整体浅/深色风格统一的「更多操作」底部圆角分组弹窗（替代系统默认紫灰 DropdownMenu）
 */
@Composable
fun WorkspaceMoreSheet(
    appState: AppState,
    controller: RemoteWorkspaceController,
    onMeasureLatency: () -> Unit,
    onOpenModelPicker: () -> Unit,
    onRefreshSync: () -> Unit,
    onToggleWorkspaceMode: () -> Unit,
    onOpenSettings: () -> Unit,
    onDismiss: () -> Unit
) {
    val palette = LocalAgyPalette.current

    val ctxUsage = controller.contextWindowUsage?.let { u ->
        if (u.maxContextTokens > 0 && u.estimatedTokensUsed > 0) {
            val pct = ((u.estimatedTokensUsed.toFloat() / u.maxContextTokens.toFloat()) * 100f)
                .roundToInt()
                .coerceIn(1, 100)
            Triple(pct, u.estimatedTokensUsed / 1000, u.maxContextTokens / 1000)
        } else {
            null
        }
    }

    val latencyLabel = when {
        appState.tunnelStatus.kind == TunnelStateKind.Connected && appState.tunnelStatus.latencyMs >= 0 ->
            "${appState.tunnelStatus.latencyMs}ms"
        else -> appState.tunnelStatus.compactLabel
    }

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .navigationBarsPadding()
            .padding(start = 18.dp, end = 18.dp, top = 16.dp, bottom = 22.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp)
    ) {
        // 顶栏标题 + 关闭 ×
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                text = "更多操作",
                fontSize = 17.5.sp,
                fontWeight = FontWeight.SemiBold,
                color = palette.primaryText,
                modifier = Modifier.weight(1f)
            )
            LiquidGlassIconButton(
                size = 34.dp,
                onClick = onDismiss
            ) {
                Icon(
                    imageVector = Icons.Rounded.Close,
                    contentDescription = "关闭",
                    tint = palette.secondaryText,
                    modifier = Modifier.size(18.dp)
                )
            }
        }

        // 1. 通道延迟与上下文遥测卡片（点击立即测速）
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .clip(KyantRoundedRectangle(18.dp))
                .background(palette.surfaceGroup)
                .clickable {
                    onDismiss()
                    onMeasureLatency()
                }
                .padding(horizontal = 16.dp, vertical = 14.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Box(
                modifier = Modifier
                    .size(36.dp)
                    .clip(CircleShape)
                    .background(palette.pillBackground),
                contentAlignment = Alignment.Center
            ) {
                Icon(
                    imageVector = Icons.Rounded.Speed,
                    contentDescription = null,
                    tint = palette.brandAccent,
                    modifier = Modifier.size(19.dp)
                )
            }
            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(2.dp)
            ) {
                Text(
                    text = if (ctxUsage != null) {
                        "延迟 $latencyLabel · 上下文 ${ctxUsage.first}%"
                    } else {
                        "通道延迟 $latencyLabel"
                    },
                    fontSize = 14.5.sp,
                    fontWeight = FontWeight.Medium,
                    color = palette.primaryText,
                    style = TextStyle(fontFeatureSettings = "tnum")
                )
                Text(
                    text = if (ctxUsage != null) {
                        "已用 ${ctxUsage.second}k / ${ctxUsage.third}k · 点击测速"
                    } else {
                        "点击立即测量代理通道延迟"
                    },
                    fontSize = 11.5.sp,
                    color = palette.tertiaryText,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
            Icon(
                imageVector = Icons.Rounded.Refresh,
                contentDescription = "测速",
                tint = palette.tertiaryText,
                modifier = Modifier.size(18.dp)
            )
        }

        // 2. 分组操作列表卡片
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(KyantRoundedRectangle(18.dp))
                .background(palette.surfaceGroup)
        ) {
            MoreSheetActionRow(
                icon = Icons.Rounded.AutoAwesome,
                title = "切换模型",
                trailing = controller.selectedModelSelection?.compactBadge.orEmpty(),
                onClick = {
                    onDismiss()
                    onOpenModelPicker()
                }
            )
            HorizontalDivider(
                thickness = 0.5.dp,
                color = palette.divider,
                modifier = Modifier.padding(horizontal = 16.dp)
            )
            MoreSheetActionRow(
                icon = Icons.Rounded.Refresh,
                title = "刷新同步连接",
                onClick = {
                    onDismiss()
                    onRefreshSync()
                }
            )
            HorizontalDivider(
                thickness = 0.5.dp,
                color = palette.divider,
                modifier = Modifier.padding(horizontal = 16.dp)
            )
            MoreSheetActionRow(
                icon = Icons.Rounded.Language,
                title = "切换网页工作台",
                onClick = {
                    onDismiss()
                    onToggleWorkspaceMode()
                }
            )
            HorizontalDivider(
                thickness = 0.5.dp,
                color = palette.divider,
                modifier = Modifier.padding(horizontal = 16.dp)
            )
            MoreSheetActionRow(
                icon = Icons.Rounded.Tune,
                title = "代理节点与外观设置",
                onClick = {
                    onDismiss()
                    onOpenSettings()
                }
            )
        }
    }
}

@Composable
private fun MoreSheetActionRow(
    icon: ImageVector,
    title: String,
    trailing: String = "",
    onClick: () -> Unit
) {
    val palette = LocalAgyPalette.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable { onClick() }
            .padding(horizontal = 16.dp, vertical = 15.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Icon(
            imageVector = icon,
            contentDescription = null,
            tint = palette.secondaryText,
            modifier = Modifier.size(20.dp)
        )
        Text(
            text = title,
            fontSize = 15.sp,
            fontWeight = FontWeight.Medium,
            color = palette.primaryText,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f)
        )
        if (trailing.isNotEmpty()) {
            Text(
                text = trailing,
                fontSize = 12.sp,
                color = palette.tertiaryText,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.widthIn(max = 150.dp)
            )
        }
        Icon(
            imageVector = Icons.Rounded.ChevronRight,
            contentDescription = null,
            tint = palette.tertiaryText,
            modifier = Modifier.size(18.dp)
        )
    }
}

/**
 * WorkBuddy 左对齐错落双横线菜单图标（上长下短）
 */
@Composable
fun WorkBuddyMenuGlyph(
    color: Color,
    size: Dp = 16.dp
) {
    Canvas(modifier = Modifier.size(size)) {
        val stroke = 2.dp.toPx()
        val y1 = this.size.height * 0.34f
        val y2 = this.size.height * 0.68f
        val xStart = this.size.width * 0.08f
        drawLine(
            color = color,
            start = Offset(xStart, y1),
            end = Offset(this.size.width * 0.94f, y1),
            strokeWidth = stroke,
            cap = StrokeCap.Round
        )
        drawLine(
            color = color,
            start = Offset(xStart, y2),
            end = Offset(this.size.width * 0.62f, y2),
            strokeWidth = stroke,
            cap = StrokeCap.Round
        )
    }
}

/**
 * WorkBuddy 同款带右上角在线/离线状态圆点的显示器线框图标
 */
@Composable
fun WorkBuddyMonitorBadgeIcon(
    iconColor: Color,
    dotColor: Color,
    badgeRingColor: Color,
    size: Dp = 16.dp
) {
    Canvas(modifier = Modifier.size(size)) {
        val w = this.size.width
        val h = this.size.height
        val stroke = (size.toPx() * 0.105f).coerceAtLeast(1.3f)
        // 显示器圆角方框
        drawRoundRect(
            color = iconColor,
            topLeft = Offset(w * 0.08f, h * 0.16f),
            size = Size(w * 0.78f, h * 0.56f),
            cornerRadius = CornerRadius(w * 0.16f, w * 0.16f),
            style = Stroke(width = stroke)
        )
        // 底座短竖线与底座横线
        drawLine(
            color = iconColor,
            start = Offset(w * 0.47f, h * 0.72f),
            end = Offset(w * 0.47f, h * 0.87f),
            strokeWidth = stroke,
            cap = StrokeCap.Round
        )
        drawLine(
            color = iconColor,
            start = Offset(w * 0.28f, h * 0.87f),
            end = Offset(w * 0.66f, h * 0.87f),
            strokeWidth = stroke,
            cap = StrokeCap.Round
        )
        // 右上角外描边底环 + 状态圆点
        val dotCenter = Offset(w * 0.82f, h * 0.22f)
        val dotRadius = w * 0.17f
        drawCircle(
            color = badgeRingColor,
            radius = dotRadius + stroke * 0.75f,
            center = dotCenter
        )
        drawCircle(
            color = dotColor,
            radius = dotRadius,
            center = dotCenter
        )
    }
}

/**
 * WorkBuddy 聊天气泡带加号（「新建任务」）线框图标
 */
@Composable
fun WorkBuddyChatPlusGlyph(
    color: Color,
    size: Dp = 18.dp
) {
    Canvas(modifier = Modifier.size(size)) {
        val w = this.size.width
        val h = this.size.height
        val stroke = (size.toPx() * 0.095f).coerceAtLeast(1.4f)
        drawRoundRect(
            color = color,
            topLeft = Offset(w * 0.11f, h * 0.13f),
            size = Size(w * 0.78f, h * 0.68f),
            cornerRadius = CornerRadius(w * 0.26f, w * 0.26f),
            style = Stroke(width = stroke)
        )
        // 右下/左下微折角指示气泡底角
        drawLine(
            color = color,
            start = Offset(w * 0.28f, h * 0.80f),
            end = Offset(w * 0.22f, h * 0.90f),
            strokeWidth = stroke,
            cap = StrokeCap.Round
        )
        // 内部正交加号
        val cx = w * 0.50f
        val cy = h * 0.47f
        val arm = w * 0.15f
        drawLine(
            color = color,
            start = Offset(cx - arm, cy),
            end = Offset(cx + arm, cy),
            strokeWidth = stroke,
            cap = StrokeCap.Round
        )
        drawLine(
            color = color,
            start = Offset(cx, cy - arm),
            end = Offset(cx, cy + arm),
            strokeWidth = stroke,
            cap = StrokeCap.Round
        )
    }
}

@Composable
private fun WebTopHeaderRow(
    appState: AppState,
    coordinator: WebCoordinator,
    isShowingWebLogin: Boolean,
    onOpenSettings: () -> Unit,
    onToggleWorkspaceMode: () -> Unit,
    onRefresh: () -> Unit
) {
    val palette = LocalAgyPalette.current
    val context = androidx.compose.ui.platform.LocalContext.current
    var deviceMenuExpanded by remember { mutableStateOf(false) }

    LaunchedEffect(appState.hasPendingApproval) {
        if (appState.hasPendingApproval) {
            Haptics.warning(context)
        }
    }

    val statusDotColor = when (appState.tunnelStatus.kind) {
        TunnelStateKind.Connected -> palette.statusGreen
        TunnelStateKind.Idle -> palette.secondaryText
        TunnelStateKind.Connecting -> palette.statusOrange
        TunnelStateKind.Failed -> palette.statusRed
    }

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .height(50.dp)
            .padding(horizontal = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        Row(
            modifier = Modifier
                .clip(CircleShape)
                .background(palette.surfaceElevated)
                .clickable { onOpenSettings() }
                .padding(horizontal = 9.dp, vertical = 5.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(5.dp)
        ) {
            Box(
                modifier = Modifier
                    .size(6.dp)
                    .clip(CircleShape)
                    .background(statusDotColor)
            )
            Text(
                text = appState.tunnelStatus.compactLabel,
                fontSize = 11.5.sp,
                fontWeight = FontWeight.Medium,
                color = palette.primaryText,
                maxLines = 1,
                style = TextStyle(fontFeatureSettings = "tnum")
            )
        }

        Box(modifier = Modifier.weight(1f)) {
            val activeDevice = appState.currentActiveDevice()
            Row(
                modifier = Modifier
                    .clip(RoundedCornerShape(8.dp))
                    .clickable { deviceMenuExpanded = true }
                    .padding(horizontal = 6.dp, vertical = 5.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp)
            ) {
                Icon(
                    imageVector = Icons.Rounded.Computer,
                    contentDescription = null,
                    tint = palette.secondaryText,
                    modifier = Modifier.size(13.dp)
                )
                Text(
                    text = activeDevice?.displayName ?: "设备大厅",
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Medium,
                    color = palette.primaryText,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false)
                )
                Icon(
                    imageVector = Icons.Rounded.KeyboardArrowDown,
                    contentDescription = null,
                    tint = palette.tertiaryText,
                    modifier = Modifier.size(14.dp)
                )
            }

            DropdownMenu(
                expanded = deviceMenuExpanded,
                onDismissRequest = { deviceMenuExpanded = false }
            ) {
                val activeSlug = activeDevice?.deviceSlug
                appState.rememberedDevices.forEach { dev ->
                    val isCurrent = activeSlug == dev.deviceSlug
                    DropdownMenuItem(
                        text = {
                            Text(
                                text = dev.displayName,
                                fontSize = 13.sp,
                                fontWeight = if (isCurrent) FontWeight.SemiBold else FontWeight.Normal,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                        },
                        leadingIcon = {
                            Icon(
                                imageVector = if (isCurrent) Icons.Rounded.Check else Icons.Rounded.Computer,
                                contentDescription = null,
                                modifier = Modifier.size(16.dp)
                            )
                        },
                        onClick = {
                            deviceMenuExpanded = false
                            coordinator.loadURL(dev.lastURLString)
                        }
                    )
                }
                if (appState.rememberedDevices.isNotEmpty()) {
                    HorizontalDivider()
                }
                DropdownMenuItem(
                    text = { Text("所有远程设备大厅", fontSize = 13.sp) },
                    leadingIcon = {
                        Icon(Icons.Rounded.Dashboard, contentDescription = null, modifier = Modifier.size(16.dp))
                    },
                    onClick = {
                        deviceMenuExpanded = false
                        coordinator.loadURL(AppConstants.OFFICIAL_PORTAL_URL)
                    }
                )
            }
        }

        Text(
            text = if (isShowingWebLogin) "取消" else "原生",
            fontSize = 12.sp,
            fontWeight = FontWeight.Medium,
            color = palette.brandAccent,
            modifier = Modifier
                .clip(CircleShape)
                .background(palette.brandAccentSoft)
                .clickable { onToggleWorkspaceMode() }
                .padding(horizontal = 10.dp, vertical = 5.dp)
        )

        IconButton(onClick = onRefresh, modifier = Modifier.size(32.dp)) {
            Icon(
                imageVector = Icons.Rounded.Refresh,
                contentDescription = "刷新",
                tint = palette.secondaryText,
                modifier = Modifier.size(18.dp)
            )
        }

        if (!isShowingWebLogin) {
            IconButton(
                onClick = {
                    val next = !appState.useNativeInputBar
                    appState.updateUseNativeInputBar(next)
                    coordinator.syncNativeInputBarMode(next)
                    appState.showToast(if (next) "已启用原生输入岛" else "已恢复网页输入框")
                },
                modifier = Modifier.size(32.dp)
            ) {
                Icon(
                    imageVector = Icons.Rounded.GraphicEq,
                    contentDescription = "切换输入模式",
                    tint = if (appState.useNativeInputBar) palette.primaryText else palette.tertiaryText,
                    modifier = Modifier.size(18.dp)
                )
            }
        }

        IconButton(onClick = onOpenSettings, modifier = Modifier.size(32.dp)) {
            Icon(
                imageVector = Icons.Rounded.Tune,
                contentDescription = "打开设置",
                tint = palette.secondaryText,
                modifier = Modifier.size(18.dp)
            )
        }
    }
}
