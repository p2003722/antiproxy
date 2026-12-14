package top.pengyg.antiproxy.ui.components

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.graphics.BitmapFactory
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.HelpOutline
import androidx.compose.material.icons.automirrored.rounded.Logout
import androidx.compose.material.icons.outlined.Router
import androidx.compose.material.icons.outlined.SwapHoriz
import androidx.compose.material.icons.rounded.ChevronRight
import androidx.compose.material.icons.rounded.Computer
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Speed
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch
import top.pengyg.antiproxy.BuildConfig
import top.pengyg.antiproxy.model.ALL_COLOR_SCHEMES
import top.pengyg.antiproxy.model.AppColorScheme
import top.pengyg.antiproxy.model.TunnelStateKind
import top.pengyg.antiproxy.protocol.AgentCodec
import top.pengyg.antiproxy.protocol.BoqHttpClient
import top.pengyg.antiproxy.protocol.RemoteWorkspaceController
import top.pengyg.antiproxy.state.AppState
import top.pengyg.antiproxy.ui.theme.LocalAgyPalette
import top.pengyg.antiproxy.web.WebCoordinator

/**
 * 「我的」Tab 页面：展示当前登录 Google 账号资料（真实头像、订阅等级、AI Credits、切换/退出）及代理网络设置
 */
@Composable
fun ProfileTabView(
    appState: AppState,
    coordinator: WebCoordinator,
    controller: RemoteWorkspaceController,
    onRequestLogin: () -> Unit,
    onOpenProxySettings: () -> Unit,
    onToggleWorkspaceMode: () -> Unit,
    onReopenOnboarding: () -> Unit,
    modifier: Modifier = Modifier
) {
    val palette = LocalAgyPalette.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var showLogoutDialog by remember { mutableStateOf(false) }

    val user = controller.userStatus
    val hasCookie = remember(controller.isAuthRequired, controller.userStatus) {
        !controller.isAuthRequired && BoqHttpClient.containsGoogleSessionCookie(BoqHttpClient.fetchAndroidWebCookie())
    }
    val avatarBitmap = remember(controller.userAvatarBytes) {
        val raw = controller.userAvatarBytes ?: return@remember null
        try {
            BitmapFactory.decodeByteArray(raw, 0, raw.size)?.asImageBitmap()
        } catch (_: Throwable) {
            null
        }
    }

    val tierBadge = user.tierName.ifEmpty {
        user.planName.ifEmpty { if (user.isPro) "Pro" else "" }
    }

    val tunnelDotColor = when (appState.tunnelStatus.kind) {
        TunnelStateKind.Connected -> palette.statusGreen
        TunnelStateKind.Idle -> palette.secondaryText
        TunnelStateKind.Connecting -> palette.statusOrange
        TunnelStateKind.Failed -> palette.statusRed
    }
    val latencyDisplay = when {
        appState.tunnelStatus.kind == TunnelStateKind.Connected && appState.tunnelStatus.latencyMs >= 0 ->
            "${appState.tunnelStatus.latencyMs}ms"
        else -> appState.tunnelStatus.compactLabel
    }

    Column(
        modifier = modifier
            .fillMaxSize()
            .background(palette.pageBackground)
    ) {
        // 顶部标题栏
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 18.dp, vertical = 14.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                text = "我的",
                fontSize = 22.sp,
                fontWeight = FontWeight.Bold,
                color = palette.primaryText,
                modifier = Modifier.weight(1f)
            )
            if (hasCookie) {
                Box(
                    modifier = Modifier
                        .size(34.dp)
                        .clip(CircleShape)
                        .background(palette.pillBackground)
                        .clickable {
                            controller.refreshRemoteSettings()
                            scope.launch { coordinator.refreshLatency() }
                            appState.showToast("正在刷新账号与链路状态")
                        },
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Refresh,
                        contentDescription = "刷新",
                        tint = palette.secondaryText,
                        modifier = Modifier.size(17.dp)
                    )
                }
            }
        }

        Column(
            modifier = Modifier
                .weight(1f)
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .navigationBarsPadding()
                .padding(start = 18.dp, end = 18.dp, top = 2.dp, bottom = 108.dp),
            verticalArrangement = Arrangement.spacedBy(18.dp)
        ) {
            // 1. Google 账号资料卡片
            SettingsGroupCard {
                if (!hasCookie) {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 18.dp, vertical = 22.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        Box(
                            modifier = Modifier
                                .size(54.dp)
                                .clip(CircleShape)
                                .background(palette.brandAccentSoft),
                            contentAlignment = Alignment.Center
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.Computer,
                                contentDescription = null,
                                tint = palette.brandAccent,
                                modifier = Modifier.size(26.dp)
                            )
                        }
                        Text(
                            text = "尚未登录 Google 账号",
                            fontSize = 16.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = palette.primaryText
                        )
                        Text(
                            text = "登录后即可同步电脑主机、远端设置与个人额度",
                            fontSize = 12.5.sp,
                            color = palette.secondaryText
                        )
                        Spacer(modifier = Modifier.padding(top = 2.dp))
                        Text(
                            text = "立即登录 Google",
                            fontSize = 14.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = Color.White,
                            modifier = Modifier
                                .clip(CircleShape)
                                .background(palette.brandAccent)
                                .clickable { onRequestLogin() }
                                .padding(horizontal = 24.dp, vertical = 10.dp)
                        )
                    }
                } else {
                    Column(modifier = Modifier.fillMaxWidth()) {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(horizontal = 16.dp, vertical = 16.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(14.dp)
                        ) {
                            // 圆形头像
                            if (avatarBitmap != null) {
                                Image(
                                    bitmap = avatarBitmap,
                                    contentDescription = "Google 头像",
                                    contentScale = ContentScale.Crop,
                                    modifier = Modifier
                                        .size(54.dp)
                                        .clip(CircleShape)
                                        .border(0.8.dp, palette.border, CircleShape)
                                )
                            } else {
                                val initial = (user.name.firstOrNull() ?: user.email.firstOrNull() ?: 'G')
                                    .uppercaseChar()
                                    .toString()
                                Box(
                                    modifier = Modifier
                                        .size(54.dp)
                                        .clip(CircleShape)
                                        .background(
                                            Brush.linearGradient(
                                                listOf(palette.brandAccent, Color(0xFF6366F1))
                                            )
                                        ),
                                    contentAlignment = Alignment.Center
                                ) {
                                    Text(
                                        text = initial,
                                        fontSize = 21.sp,
                                        fontWeight = FontWeight.Bold,
                                        color = Color.White
                                    )
                                }
                            }

                            Column(
                                modifier = Modifier.weight(1f),
                                verticalArrangement = Arrangement.spacedBy(4.dp)
                            ) {
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(7.dp)
                                ) {
                                    Text(
                                        text = user.name.ifEmpty { "已登录 Google 账号" },
                                        fontSize = 17.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        color = palette.primaryText,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                        modifier = Modifier.weight(1f, fill = false)
                                    )
                                    if (tierBadge.isNotEmpty()) {
                                        Text(
                                            text = tierBadge,
                                            fontSize = 10.5.sp,
                                            fontWeight = FontWeight.SemiBold,
                                            color = palette.brandAccent,
                                            modifier = Modifier
                                                .clip(CircleShape)
                                                .background(palette.brandAccentSoft)
                                                .padding(horizontal = 7.dp, vertical = 2.dp)
                                        )
                                    }
                                }
                                if (user.email.isNotEmpty()) {
                                    Text(
                                        text = user.email,
                                        fontSize = 13.sp,
                                        color = palette.secondaryText,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis
                                    )
                                }
                            }
                        }

                        if (user.availableAiCredits > 0 || controller.selectedInstanceName.isNotEmpty()) {
                            HorizontalDivider(
                                thickness = 0.5.dp,
                                color = palette.divider,
                                modifier = Modifier.padding(horizontal = 16.dp)
                            )
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(horizontal = 16.dp, vertical = 11.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(12.dp)
                            ) {
                                if (controller.selectedInstanceName.isNotEmpty()) {
                                    Row(
                                        modifier = Modifier.weight(1f),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                                    ) {
                                        Box(
                                            modifier = Modifier
                                                .size(7.dp)
                                                .clip(CircleShape)
                                                .background(
                                                    if (controller.selectedInstanceOnline) palette.statusGreen else palette.tertiaryText
                                                )
                                        )
                                        Text(
                                            text = controller.selectedInstanceName,
                                            fontSize = 12.5.sp,
                                            color = palette.secondaryText,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis
                                        )
                                    }
                                }
                                if (user.availableAiCredits > 0) {
                                    Text(
                                        text = "AI Credits: ${user.availableAiCredits}",
                                        fontSize = 12.sp,
                                        fontFamily = FontFamily.Monospace,
                                        color = palette.secondaryText
                                    )
                                }
                            }
                        }

                        HorizontalDivider(
                            thickness = 0.5.dp,
                            color = palette.divider,
                            modifier = Modifier.padding(horizontal = 16.dp)
                        )
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Row(
                                modifier = Modifier
                                    .weight(1f)
                                    .clickable { onRequestLogin() }
                                    .padding(vertical = 13.dp),
                                horizontalArrangement = Arrangement.Center,
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Icon(
                                    imageVector = Icons.Outlined.SwapHoriz,
                                    contentDescription = null,
                                    tint = palette.brandAccent,
                                    modifier = Modifier.size(16.dp)
                                )
                                Spacer(modifier = Modifier.size(5.dp))
                                Text(
                                    text = "切换账号",
                                    fontSize = 13.5.sp,
                                    fontWeight = FontWeight.Medium,
                                    color = palette.brandAccent
                                )
                            }
                            Box(
                                modifier = Modifier
                                    .size(width = 0.5.dp, height = 22.dp)
                                    .background(palette.divider)
                            )
                            Row(
                                modifier = Modifier
                                    .weight(1f)
                                    .clickable { showLogoutDialog = true }
                                    .padding(vertical = 13.dp),
                                horizontalArrangement = Arrangement.Center,
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Icon(
                                    imageVector = Icons.AutoMirrored.Rounded.Logout,
                                    contentDescription = null,
                                    tint = palette.statusRed,
                                    modifier = Modifier.size(16.dp)
                                )
                                Spacer(modifier = Modifier.size(5.dp))
                                Text(
                                    text = "退出登录",
                                    fontSize = 13.5.sp,
                                    fontWeight = FontWeight.Medium,
                                    color = palette.statusRed
                                )
                            }
                        }
                    }
                }
            }

            // 2. 代理与连接节点
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(
                    text = "代理与远程主机",
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Medium,
                    color = palette.secondaryText,
                    modifier = Modifier.padding(horizontal = 4.dp)
                )
                SettingsGroupCard {
                    // 当前通道状态 + 测速
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable {
                                scope.launch { coordinator.refreshLatency() }
                            }
                            .padding(horizontal = 16.dp, vertical = 14.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        Box(
                            modifier = Modifier
                                .size(34.dp)
                                .clip(CircleShape)
                                .background(palette.pillBackground),
                            contentAlignment = Alignment.Center
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.Speed,
                                contentDescription = null,
                                tint = palette.brandAccent,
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
                                Box(
                                    modifier = Modifier
                                        .size(6.5.dp)
                                        .clip(CircleShape)
                                        .background(tunnelDotColor)
                                )
                                Text(
                                    text = appState.proxyConfig.summaryText(),
                                    fontSize = 14.5.sp,
                                    fontWeight = FontWeight.Medium,
                                    color = palette.primaryText,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis
                                )
                            }
                            Text(
                                text = "通道延迟 $latencyDisplay · 点击测速",
                                fontSize = 11.5.sp,
                                color = palette.tertiaryText
                            )
                        }
                        Icon(
                            imageVector = Icons.Rounded.Refresh,
                            contentDescription = "测速",
                            tint = palette.tertiaryText,
                            modifier = Modifier.size(17.dp)
                        )
                    }

                    HorizontalDivider(
                        thickness = 0.5.dp,
                        color = palette.divider,
                        modifier = Modifier.padding(horizontal = 16.dp)
                    )

                    ProfileActionRow(
                        icon = Icons.Outlined.Router,
                        title = "代理节点与订阅配置",
                        trailing = "${appState.cachedNodes.size} 节点",
                        onClick = onOpenProxySettings
                    )

                    HorizontalDivider(
                        thickness = 0.5.dp,
                        color = palette.divider,
                        modifier = Modifier.padding(horizontal = 16.dp)
                    )

                    ProfileActionRow(
                        icon = Icons.Rounded.Computer,
                        title = "切换远程电脑主机",
                        trailing = controller.selectedInstanceName.ifEmpty { "未选" },
                        onClick = { controller.showDevicePicker = true }
                    )
                }
            }

            // 3. 客户端快捷偏好
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(
                    text = "应用偏好与引导",
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Medium,
                    color = palette.secondaryText,
                    modifier = Modifier.padding(horizontal = 4.dp)
                )
                SettingsGroupCard {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 16.dp, vertical = 12.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Text(
                            text = "外观主题",
                            fontSize = 14.sp,
                            color = palette.primaryText
                        )
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(10.dp))
                                .background(palette.pillBackground)
                                .padding(3.dp),
                            horizontalArrangement = Arrangement.spacedBy(3.dp)
                        ) {
                            ALL_COLOR_SCHEMES.forEach { scheme ->
                                val active = appState.appColorScheme == scheme
                                Box(
                                    modifier = Modifier
                                        .weight(1f)
                                        .clip(RoundedCornerShape(8.dp))
                                        .background(
                                            if (active) palette.surfaceGroup else palette.pillBackground.copy(alpha = 0f)
                                        )
                                        .clickable {
                                            appState.updateAppColorScheme(scheme)
                                            val protoTheme = when (scheme) {
                                                AppColorScheme.Dark -> 1
                                                AppColorScheme.Light -> 2
                                                AppColorScheme.System -> 3
                                            }
                                            if (controller.hasLoadedRemoteSettings) {
                                                scope.launch {
                                                    controller.updateRemoteUserSetting(
                                                        mapOf(20 to AgentCodec.encodeProtoInt32Field(20, protoTheme)),
                                                        { it.copy(themeMode = protoTheme) }
                                                    )
                                                }
                                            }
                                        }
                                        .padding(vertical = 7.dp),
                                    contentAlignment = Alignment.Center
                                ) {
                                    Text(
                                        text = scheme.label,
                                        fontSize = 12.5.sp,
                                        fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal,
                                        color = if (active) palette.primaryText else palette.secondaryText
                                    )
                                }
                            }
                        }
                    }

                    HorizontalDivider(
                        thickness = 0.5.dp,
                        color = palette.divider,
                        modifier = Modifier.padding(horizontal = 16.dp)
                    )

                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable { onToggleWorkspaceMode() }
                            .padding(horizontal = 16.dp, vertical = 12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        Text(
                            text = "使用原生工作台",
                            fontSize = 14.5.sp,
                            color = palette.primaryText,
                            modifier = Modifier.weight(1f)
                        )
                        Switch(
                            checked = appState.useNativeWorkspace,
                            onCheckedChange = { desired ->
                                if (desired != appState.useNativeWorkspace) {
                                    onToggleWorkspaceMode()
                                }
                            }
                        )
                    }

                    HorizontalDivider(
                        thickness = 0.5.dp,
                        color = palette.divider,
                        modifier = Modifier.padding(horizontal = 16.dp)
                    )

                    ProfileActionRow(
                        icon = Icons.AutoMirrored.Outlined.HelpOutline,
                        title = "重新查看首次使用指引",
                        onClick = onReopenOnboarding
                    )
                }
            }

            // 4. 客户端版本注脚（格式：vX.X.X (build <commitHash>)，点击可复制）
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(top = 6.dp, bottom = 4.dp),
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                Text(
                    text = BuildConfig.VERSION_DISPLAY,
                    fontSize = 12.sp,
                    fontFamily = FontFamily.Monospace,
                    color = palette.tertiaryText,
                    textAlign = TextAlign.Center,
                    modifier = Modifier
                        .clip(CircleShape)
                        .clickable {
                            val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                            cm?.setPrimaryClip(ClipData.newPlainText("版本号", BuildConfig.VERSION_DISPLAY))
                            appState.showToast("已复制版本号：${BuildConfig.VERSION_DISPLAY}")
                        }
                        .padding(horizontal = 12.dp, vertical = 4.dp)
                )
            }
        }
    }

    if (showLogoutDialog) {
        AlertDialog(
            onDismissRequest = { showLogoutDialog = false },
            containerColor = palette.surfaceGroup,
            title = {
                Text(
                    text = "退出当前 Google 账号",
                    fontSize = 17.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = palette.primaryText
                )
            },
            text = {
                Text(
                    text = "退出后将清除本机 Google 会话凭据并暂停远程工作台连接，代理节点配置会保留。",
                    fontSize = 13.5.sp,
                    color = palette.secondaryText
                )
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        showLogoutDialog = false
                        controller.logoutAccount()
                    }
                ) {
                    Text("确认退出", color = palette.statusRed, fontWeight = FontWeight.SemiBold)
                }
            },
            dismissButton = {
                TextButton(onClick = { showLogoutDialog = false }) {
                    Text("取消", color = palette.secondaryText)
                }
            }
        )
    }
}

@Composable
private fun ProfileActionRow(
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
            .padding(horizontal = 16.dp, vertical = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Icon(
            imageVector = icon,
            contentDescription = null,
            tint = palette.secondaryText,
            modifier = Modifier.size(19.dp)
        )
        Text(
            text = title,
            fontSize = 14.5.sp,
            fontWeight = FontWeight.Medium,
            color = palette.primaryText,
            modifier = Modifier.weight(1f)
        )
        if (trailing.isNotEmpty()) {
            Text(
                text = trailing,
                fontSize = 12.5.sp,
                color = palette.tertiaryText,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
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
