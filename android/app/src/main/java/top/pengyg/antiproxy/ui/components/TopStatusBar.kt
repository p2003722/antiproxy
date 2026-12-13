package top.pengyg.antiproxy.ui.components

import androidx.compose.foundation.background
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
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Computer
import androidx.compose.material.icons.rounded.Dashboard
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material.icons.rounded.Refresh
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
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch
import top.pengyg.antiproxy.common.AppConstants
import top.pengyg.antiproxy.model.TunnelStateKind
import top.pengyg.antiproxy.state.AppState
import top.pengyg.antiproxy.ui.theme.LocalAgyPalette
import top.pengyg.antiproxy.util.Haptics
import top.pengyg.antiproxy.web.WebCoordinator

/**
 * 顶部紧凑状态栏（链路延迟微胶囊、已记忆设备切换、待审批提醒与右侧功能键）
 */
@Composable
fun TopStatusBar(
    appState: AppState,
    coordinator: WebCoordinator,
    onOpenSettings: () -> Unit,
    modifier: Modifier = Modifier
) {
    val palette = LocalAgyPalette.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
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

    Column(
        modifier = modifier
            .fillMaxWidth()
            .background(palette.pageBackground)
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 12.dp, vertical = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp)
        ) {
            // 1. 左侧：链路状态与等宽延迟读数胶囊
            Row(
                modifier = Modifier
                    .clip(CircleShape)
                    .background(palette.pillBackground)
                    .clickable { onOpenSettings() }
                    .padding(horizontal = 10.dp, vertical = 6.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(5.dp)
            ) {
                Box(
                    modifier = Modifier
                        .size(7.dp)
                        .clip(CircleShape)
                        .background(statusDotColor)
                )
                Text(
                    text = appState.tunnelStatus.compactLabel,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Medium,
                    color = palette.primaryText,
                    maxLines = 1,
                    style = androidx.compose.ui.text.TextStyle(fontFeatureSettings = "tnum")
                )
            }

            // 2. 中部：远程设备记忆快速切换菜单
            Box {
                val activeDevice = appState.currentActiveDevice()
                Row(
                    modifier = Modifier
                        .widthIn(max = 152.dp)
                        .clip(CircleShape)
                        .background(palette.pillBackground.copy(alpha = palette.pillBackground.alpha * 0.72f))
                        .clickable { deviceMenuExpanded = true }
                        .padding(horizontal = 10.dp, vertical = 6.dp),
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
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Medium,
                        color = palette.secondaryText,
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
                            Icon(
                                imageVector = Icons.Rounded.Dashboard,
                                contentDescription = null,
                                modifier = Modifier.size(16.dp)
                            )
                        },
                        onClick = {
                            deviceMenuExpanded = false
                            coordinator.loadURL(AppConstants.OFFICIAL_PORTAL_URL)
                        }
                    )
                }
            }

            // 3. 待审批提醒胶囊
            if (appState.hasPendingApproval) {
                Row(
                    modifier = Modifier
                        .clip(CircleShape)
                        .background(palette.statusOrange.copy(alpha = 0.16f))
                        .clickable { coordinator.scrollToApprovalOrBottom() }
                        .padding(horizontal = 9.dp, vertical = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    Box(
                        modifier = Modifier
                            .size(6.dp)
                            .clip(CircleShape)
                            .background(palette.statusOrange)
                    )
                    Text(
                        text = "待审批",
                        fontSize = 11.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = palette.statusOrange,
                        maxLines = 1
                    )
                }
            }

            Spacer(modifier = Modifier.weight(1f))

            // 4. 右侧 3 枚功能图标按钮
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(2.dp)
            ) {
                IconButton(
                    onClick = {
                        coordinator.reloadPage()
                        scope.launch { coordinator.refreshLatency() }
                    },
                    modifier = Modifier.size(34.dp)
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Refresh,
                        contentDescription = "刷新远程页面",
                        tint = palette.secondaryText,
                        modifier = Modifier.size(18.dp)
                    )
                }

                IconButton(
                    onClick = {
                        val next = !appState.useNativeInputBar
                        appState.updateUseNativeInputBar(next)
                        coordinator.syncNativeInputBarMode(next)
                        appState.showToast(if (next) "已启用原生悬浮输入岛" else "已恢复网页原生输入框")
                    },
                    modifier = Modifier.size(34.dp)
                ) {
                    Icon(
                        imageVector = Icons.Rounded.GraphicEq,
                        contentDescription = if (appState.useNativeInputBar) "切回网页输入框" else "启用原生输入岛",
                        tint = if (appState.useNativeInputBar) palette.primaryText else palette.tertiaryText,
                        modifier = Modifier.size(18.dp)
                    )
                }

                IconButton(
                    onClick = onOpenSettings,
                    modifier = Modifier.size(34.dp)
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Tune,
                        contentDescription = "打开连接与设备设置",
                        tint = palette.secondaryText,
                        modifier = Modifier.size(18.dp)
                    )
                }
            }
        }

        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(0.5.dp)
                .background(palette.divider)
        )
    }
}
