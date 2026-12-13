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
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.ArrowForward
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.ContentPaste
import androidx.compose.material.icons.rounded.UnfoldMore
import androidx.compose.material3.CircularProgressIndicator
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
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch
import top.pengyg.antiproxy.core.XrayCore
import top.pengyg.antiproxy.model.ProxyConfig
import top.pengyg.antiproxy.model.ProxyProtocolType
import top.pengyg.antiproxy.parser.ProxyURLParser
import top.pengyg.antiproxy.state.AppState
import top.pengyg.antiproxy.ui.theme.LocalAgyPalette
import top.pengyg.antiproxy.web.WebCoordinator

/**
 * 首次启动使用指引面板（3 步引导 + 订阅/剪贴板导入代理 + 直连/进入入口）
 */
@Composable
fun OnboardingSheet(
    appState: AppState,
    coordinator: WebCoordinator,
    onDismiss: () -> Unit
) {
    val palette = LocalAgyPalette.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()

    var selectedConfig by remember { mutableStateOf(appState.proxyConfig) }
    var subscriptionURL by remember { mutableStateOf(appState.subscriptionURL) }
    var fetchedNodes by remember { mutableStateOf(appState.cachedNodes) }
    var isFetching by remember { mutableStateOf(false) }
    var feedbackText by remember { mutableStateOf<String?>(null) }
    var nodeMenuExpanded by remember { mutableStateOf(false) }

    fun finishOnboarding(useDirect: Boolean) {
        if (useDirect) {
            selectedConfig = ProxyConfig()
        }
        val finalConfig = selectedConfig
        appState.updateProxyConfig(finalConfig)
        if (fetchedNodes.isNotEmpty()) {
            appState.updateCachedNodes(fetchedNodes)
        }
        appState.completeOnboarding()
        onDismiss()
        scope.launch {
            coordinator.applyProxyAndLoad(finalConfig)
        }
    }

    fun importClipboard() {
        val raw = readClipboardText(context)?.trim().orEmpty()
        if (raw.isEmpty()) {
            feedbackText = "剪贴板为空，请先复制节点分享链接或订阅内容"
            return
        }
        try {
            val single = ProxyURLParser.parseSingleURI(raw)
            selectedConfig = single
            fetchedNodes = listOf(single)
            feedbackText = "已导入：${single.summaryText()}"
        } catch (_: Throwable) {
            val multi = ProxyURLParser.parseMultipleNodes(raw)
            if (multi.isNotEmpty()) {
                fetchedNodes = multi
                selectedConfig = multi[0]
                feedbackText = "已从剪贴板识别 ${multi.size} 个节点，当前选中「${multi[0].name}」"
            } else {
                feedbackText = "未识别到有效的代理节点链接"
            }
        }
    }

    suspend fun fetchSubscription() {
        val url = subscriptionURL.trim()
        if (url.isEmpty()) return
        appState.updateSubscriptionURL(url)
        isFetching = true
        feedbackText = null
        try {
            val rawText = XrayCore.fetchSubscriptionText(url, coordinator.getActiveLocalPort())
            val nodes = ProxyURLParser.parseMultipleNodes(rawText)
            if (nodes.isEmpty()) {
                feedbackText = "订阅拉取成功，但未解析出支持的节点"
                isFetching = false
                return
            }
            fetchedNodes = nodes
            appState.updateCachedNodes(nodes)
            selectedConfig = nodes[0]
            feedbackText = "已加载 ${nodes.size} 个节点，正在测速优选..."

            val map = coordinator.pingNodesPool(nodes)
            appState.updateNodeLatencies(map)
            appState.hasCompletedLatencyTest = true
            val ranked = XrayCore.rankNodesByLatency(nodes, map)
            fetchedNodes = ranked
            appState.updateCachedNodes(ranked)

            val best = ranked.firstOrNull()
            val bestMs = best?.let { map[it.nodeKey()] }
            if (best != null && bestMs != null) {
                selectedConfig = best
                feedbackText = "已为您选定最快节点：${best.name} (${bestMs}ms)"
            } else {
                feedbackText = "已加载 ${nodes.size} 个节点（部分测速超时，可手动挑选）"
            }
        } catch (t: Throwable) {
            feedbackText = "订阅拉取失败：${t.message ?: t.javaClass.simpleName}"
        } finally {
            isFetching = false
        }
    }

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .navigationBarsPadding()
    ) {
        Column(
            modifier = Modifier
                .weight(1f, fill = false)
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 18.dp, vertical = 14.dp),
            verticalArrangement = Arrangement.spacedBy(20.dp)
        ) {
            // 顶部标题
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(
                    text = "首次使用指引",
                    fontSize = 11.sp,
                    fontWeight = FontWeight.SemiBold,
                    letterSpacing = 1.2.sp,
                    color = palette.secondaryText
                )
                Text(
                    text = "欢迎使用 AGY 远程",
                    fontSize = 22.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = palette.primaryText
                )
                Text(
                    text = "无需开启手机全局 VPN，应用内独立连接并实时接管桌面端 Antigravity 会话。",
                    fontSize = 13.5.sp,
                    lineHeight = 19.sp,
                    color = palette.secondaryText
                )
            }

            // 步骤 01
            OnboardingStepBlock(
                number = "01",
                title = "配置应用内代理通道（可选）",
                subtitle = "若当前网络无法直连 Google，可粘贴机场订阅或剪贴板节点链接，仅作用于本应用。"
            ) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(top = 6.dp)
                        .clip(RoundedCornerShape(14.dp))
                        .background(palette.pillBackground)
                        .border(0.5.dp, palette.border, RoundedCornerShape(14.dp))
                        .padding(12.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Box(
                            modifier = Modifier
                                .weight(1f)
                                .clip(RoundedCornerShape(10.dp))
                                .background(palette.surfaceGroup)
                                .padding(horizontal = 11.dp, vertical = 9.dp)
                        ) {
                            if (subscriptionURL.isEmpty()) {
                                Text(
                                    text = "粘贴 Clash / 通用订阅链接",
                                    fontSize = 13.sp,
                                    color = palette.tertiaryText,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis
                                )
                            }
                            BasicTextField(
                                value = subscriptionURL,
                                onValueChange = { subscriptionURL = it },
                                textStyle = TextStyle(fontSize = 13.sp, color = palette.primaryText),
                                cursorBrush = SolidColor(palette.primaryText),
                                singleLine = true,
                                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri),
                                modifier = Modifier.fillMaxWidth()
                            )
                        }

                        val fetchEnabled = subscriptionURL.trim().isNotEmpty() && !isFetching
                        Box(
                            modifier = Modifier
                                .clip(CircleShape)
                                .background(if (fetchEnabled) palette.accentFill else palette.pillBackground)
                                .clickable(enabled = fetchEnabled) {
                                    scope.launch { fetchSubscription() }
                                }
                                .padding(horizontal = 14.dp, vertical = 9.dp),
                            contentAlignment = Alignment.Center
                        ) {
                            if (isFetching) {
                                CircularProgressIndicator(
                                    modifier = Modifier.size(16.dp),
                                    strokeWidth = 2.dp,
                                    color = palette.primaryText
                                )
                            } else {
                                Text(
                                    text = "拉取",
                                    fontSize = 12.5.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = if (fetchEnabled) palette.onAccentText else palette.tertiaryText
                                )
                            }
                        }
                    }

                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Row(
                            modifier = Modifier
                                .clip(CircleShape)
                                .background(palette.surfaceGroup)
                                .clickable { importClipboard() }
                                .padding(horizontal = 11.dp, vertical = 6.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(4.dp)
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.ContentPaste,
                                contentDescription = null,
                                tint = palette.primaryText,
                                modifier = Modifier.size(13.dp)
                            )
                            Text(
                                text = "粘贴单条节点",
                                fontSize = 12.sp,
                                fontWeight = FontWeight.Medium,
                                color = palette.primaryText
                            )
                        }

                        Spacer(modifier = Modifier.weight(1f))

                        Box {
                            Row(
                                modifier = Modifier
                                    .clickable { if (fetchedNodes.isNotEmpty()) nodeMenuExpanded = true }
                                    .padding(horizontal = 6.dp, vertical = 4.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(3.dp)
                            ) {
                                Text(
                                    text = if (selectedConfig.protocolType == ProxyProtocolType.Direct) {
                                        "当前：系统直连"
                                    } else {
                                        selectedConfig.name
                                    },
                                    fontSize = 12.sp,
                                    fontWeight = FontWeight.Medium,
                                    color = palette.secondaryText,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis
                                )
                                if (fetchedNodes.isNotEmpty()) {
                                    Icon(
                                        imageVector = Icons.Rounded.UnfoldMore,
                                        contentDescription = null,
                                        tint = palette.tertiaryText,
                                        modifier = Modifier.size(13.dp)
                                    )
                                }
                            }

                            DropdownMenu(
                                expanded = nodeMenuExpanded,
                                onDismissRequest = { nodeMenuExpanded = false }
                            ) {
                                fetchedNodes.forEach { node ->
                                    val ms = appState.getNodeLatency(node)
                                    val label = if (ms != null) "${node.name} (${ms}ms)" else node.name
                                    val selected = node.nodeKey() == selectedConfig.nodeKey()
                                    DropdownMenuItem(
                                        text = {
                                            Text(
                                                text = label,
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
                                            nodeMenuExpanded = false
                                            selectedConfig = node
                                        }
                                    )
                                }
                            }
                        }
                    }

                    feedbackText?.let { fb ->
                        Text(
                            text = fb,
                            fontSize = 12.sp,
                            lineHeight = 17.sp,
                            color = palette.secondaryText
                        )
                    }
                }
            }

            // 步骤 02
            OnboardingStepBlock(
                number = "02",
                title = "登录账号并自动记忆远程设备",
                subtitle = "首次使用 Google 密码或手机提示确认登录一次即可持久保持。点进任意在线电脑后将自动记忆该主机，顶栏可一键切换。"
            )

            // 步骤 03
            OnboardingStepBlock(
                number = "03",
                title = "按住说话 · 松手直发 · 上滑取消",
                subtitle = "底部悬浮输入岛支持对讲级实时语音识别，松手立即发送，上滑撤回；点顶栏波形按钮可随时切回网页原装输入框。"
            )
        }

        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(0.5.dp)
                .background(palette.divider)
        )

        // 底部固定操作栏
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 18.dp, vertical = 14.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            if (selectedConfig.protocolType != ProxyProtocolType.Direct) {
                Text(
                    text = "先用直连",
                    fontSize = 13.5.sp,
                    fontWeight = FontWeight.Medium,
                    color = palette.secondaryText,
                    modifier = Modifier
                        .clip(CircleShape)
                        .clickable { finishOnboarding(useDirect = true) }
                        .padding(horizontal = 12.dp, vertical = 10.dp)
                )
            }

            Spacer(modifier = Modifier.weight(1f))

            Row(
                modifier = Modifier
                    .clip(CircleShape)
                    .background(palette.accentFill)
                    .clickable { finishOnboarding(useDirect = false) }
                    .padding(horizontal = 18.dp, vertical = 11.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                Text(
                    text = "进入远程工作台",
                    fontSize = 14.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = palette.onAccentText
                )
                Icon(
                    imageVector = Icons.Rounded.ArrowForward,
                    contentDescription = null,
                    tint = palette.onAccentText,
                    modifier = Modifier.size(16.dp)
                )
            }
        }
    }
}

@Composable
private fun OnboardingStepBlock(
    number: String,
    title: String,
    subtitle: String,
    content: @Composable (() -> Unit)? = null
) {
    val palette = LocalAgyPalette.current
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.Top
    ) {
        Text(
            text = number,
            fontSize = 11.sp,
            fontWeight = FontWeight.Bold,
            fontFamily = FontFamily.Monospace,
            color = palette.secondaryText,
            modifier = Modifier
                .padding(top = 2.dp)
                .clip(CircleShape)
                .background(palette.pillBackground)
                .padding(horizontal = 7.dp, vertical = 3.dp)
        )

        Column(
            modifier = Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(4.dp)
        ) {
            Text(
                text = title,
                fontSize = 15.sp,
                fontWeight = FontWeight.SemiBold,
                color = palette.primaryText
            )
            Text(
                text = subtitle,
                fontSize = 12.5.sp,
                lineHeight = 18.sp,
                color = palette.secondaryText
            )
            content?.invoke()
        }
    }
}
