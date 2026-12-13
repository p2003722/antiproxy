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
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.ChevronRight
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.ContentPaste
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material.icons.rounded.Speed
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.Switch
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
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch
import top.pengyg.antiproxy.common.AppConstants
import top.pengyg.antiproxy.core.XrayCore
import top.pengyg.antiproxy.model.ALL_COLOR_SCHEMES
import top.pengyg.antiproxy.model.ALL_PROXY_PROTOCOLS
import top.pengyg.antiproxy.model.ProxyConfig
import top.pengyg.antiproxy.model.ProxyProtocolType
import top.pengyg.antiproxy.model.SHADOWSOCKS_CIPHERS
import top.pengyg.antiproxy.model.TunnelStateKind
import top.pengyg.antiproxy.parser.ProxyURLParser
import top.pengyg.antiproxy.state.AppState
import top.pengyg.antiproxy.ui.theme.LocalAgyPalette
import top.pengyg.antiproxy.web.WebCoordinator

/**
 * 控制台设置面板（遥测头卡、机场订阅与剪贴板导入、测速优选、协议参数、记忆设备与外观偏好）
 */
@Composable
fun SettingsSheet(
    appState: AppState,
    coordinator: WebCoordinator,
    onDismiss: () -> Unit,
    onReopenOnboarding: () -> Unit
) {
    val palette = LocalAgyPalette.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()

    var editingConfig by remember { mutableStateOf(appState.proxyConfig) }
    var portInputText by remember { mutableStateOf(appState.proxyConfig.port.toString()) }
    var editingURL by remember { mutableStateOf(appState.activeURLString) }
    var subscriptionURL by remember { mutableStateOf(appState.subscriptionURL) }
    var fetchedNodes by remember { mutableStateOf(appState.cachedNodes) }
    var isFetchingSubscription by remember { mutableStateOf(false) }
    var isTestingSpeed by remember { mutableStateOf(false) }
    var statusBanner by remember { mutableStateOf<String?>(null) }
    var protocolMenuExpanded by remember { mutableStateOf(false) }
    var cipherMenuExpanded by remember { mutableStateOf(false) }

    fun selectEditingNode(node: ProxyConfig) {
        editingConfig = node
        portInputText = node.port.toString()
    }

    suspend fun runAutoSpeedTestAndSelectBest(nodes: List<ProxyConfig>) {
        if (nodes.isEmpty()) return
        isTestingSpeed = true
        statusBanner = "已解析 ${nodes.size} 个节点，正在并发测速优选最快线路..."

        val latencyMap = coordinator.pingNodesPool(nodes)
        appState.updateNodeLatencies(latencyMap)
        appState.hasCompletedLatencyTest = true

        val ranked = XrayCore.rankNodesByLatency(nodes, latencyMap)
        fetchedNodes = ranked
        appState.updateCachedNodes(ranked)
        isTestingSpeed = false

        val best = ranked.firstOrNull()
        val bestMs = best?.let { latencyMap[it.nodeKey()] }
        if (best != null && bestMs != null) {
            selectEditingNode(best)
            statusBanner =
                "测速完成（${latencyMap.size}/${nodes.size} 可用）· 已自动优选最低延迟：${best.name} (${bestMs}ms)"
        } else {
            statusBanner = "已获取 ${nodes.size} 个节点，但当前网络下测速均超时，可手动点选节点尝试连接"
        }
    }

    fun importFromClipboard() {
        val raw = readClipboardText(context)?.trim().orEmpty()
        if (raw.isEmpty()) {
            statusBanner = "剪贴板为空，请先复制机场节点分享链接"
            return
        }
        val parsedList = ProxyURLParser.parseMultipleNodes(raw)
        if (parsedList.size > 1) {
            fetchedNodes = parsedList
            appState.updateCachedNodes(parsedList)
            selectEditingNode(parsedList[0])
            scope.launch { runAutoSpeedTestAndSelectBest(parsedList) }
        } else if (parsedList.size == 1) {
            selectEditingNode(parsedList[0])
            statusBanner = "已导入：${parsedList[0].summaryText()}"
        } else {
            try {
                val single = ProxyURLParser.parseSingleURI(raw)
                selectEditingNode(single)
                statusBanner = "已导入：${single.summaryText()}"
            } catch (t: Throwable) {
                statusBanner = t.message ?: "节点格式无法解析"
            }
        }
    }

    suspend fun fetchSubscriptionNodes() {
        val trimmed = subscriptionURL.trim()
        if (!Regex("^https?://\\S+", RegexOption.IGNORE_CASE).matches(trimmed)) {
            statusBanner = "订阅链接格式无效"
            return
        }
        appState.updateSubscriptionURL(trimmed)
        isFetchingSubscription = true
        try {
            val text = XrayCore.fetchSubscriptionText(trimmed, coordinator.getActiveLocalPort())
            if (text.isEmpty()) {
                statusBanner = "订阅返回内容为空"
                isFetchingSubscription = false
                return
            }
            val nodes = ProxyURLParser.parseMultipleNodes(text)
            if (nodes.isEmpty()) {
                statusBanner = "未在订阅中找到支持的节点"
                isFetchingSubscription = false
            } else {
                fetchedNodes = nodes
                appState.updateCachedNodes(nodes)
                selectEditingNode(nodes[0])
                isFetchingSubscription = false
                runAutoSpeedTestAndSelectBest(nodes)
            }
        } catch (t: Throwable) {
            isFetchingSubscription = false
            statusBanner = "拉取订阅失败：${t.message ?: "网络异常"}"
        }
    }

    fun applyChangesAndClose() {
        val finalConfig = editingConfig
        val savedURL = editingURL.trim()
        appState.updateProxyConfig(finalConfig)
        if (savedURL.isNotEmpty()) {
            appState.updateActiveURLString(savedURL)
        }
        onDismiss()
        scope.launch {
            coordinator.applyProxyAndLoad(finalConfig, appState.activeURLString)
        }
    }

    val dotColor = when (appState.tunnelStatus.kind) {
        TunnelStateKind.Connected -> palette.statusGreen
        TunnelStateKind.Idle -> palette.secondaryText
        TunnelStateKind.Connecting -> palette.statusOrange
        TunnelStateKind.Failed -> palette.statusRed
    }

    val latencyNumber = when (appState.tunnelStatus.kind) {
        TunnelStateKind.Connected ->
            if (appState.tunnelStatus.latencyMs >= 0) appState.tunnelStatus.latencyMs.toString() else "OK"
        TunnelStateKind.Idle -> "—"
        TunnelStateKind.Connecting -> "..."
        TunnelStateKind.Failed -> "ERR"
    }
    val latencyUnit = if (appState.tunnelStatus.kind == TunnelStateKind.Connected && appState.tunnelStatus.latencyMs >= 0) {
        "ms"
    } else {
        ""
    }

    val needsSni = editingConfig.protocolType == ProxyProtocolType.Trojan ||
        editingConfig.protocolType == ProxyProtocolType.VLESS ||
        editingConfig.protocolType == ProxyProtocolType.VMess ||
        editingConfig.protocolType == ProxyProtocolType.HttpsConnect
    val isRealityVless = editingConfig.protocolType == ProxyProtocolType.VLESS &&
        (editingConfig.realityPublicKey.isNotEmpty() || editingConfig.security == "reality")

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .navigationBarsPadding()
    ) {
        // 顶部导航头
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 18.dp, vertical = 14.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(
                    text = "连接与设备",
                    fontSize = 17.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = palette.primaryText,
                    maxLines = 1
                )
                Text(
                    text = "应用级独立出口 · 自动记忆主机",
                    fontSize = 11.5.sp,
                    color = palette.secondaryText,
                    maxLines = 1
                )
            }

            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(
                    text = "取消",
                    fontSize = 13.5.sp,
                    fontWeight = FontWeight.Medium,
                    color = palette.secondaryText,
                    modifier = Modifier
                        .clip(CircleShape)
                        .background(palette.pillBackground)
                        .clickable { onDismiss() }
                        .padding(horizontal = 14.dp, vertical = 8.dp)
                )
                Text(
                    text = "保存",
                    fontSize = 13.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = palette.onAccentText,
                    modifier = Modifier
                        .clip(CircleShape)
                        .background(palette.accentFill)
                        .clickable { applyChangesAndClose() }
                        .padding(horizontal = 16.dp, vertical = 8.dp)
                )
            }
        }

        HairlineDivider()

        Column(
            modifier = Modifier
                .weight(1f, fill = false)
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 18.dp, vertical = 16.dp),
            verticalArrangement = Arrangement.spacedBy(20.dp)
        ) {
            // 1. 顶部实时链路遥测头卡
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(16.dp))
                    .background(palette.surfaceGroup)
                    .border(0.5.dp, palette.border, RoundedCornerShape(16.dp))
                    .padding(horizontal = 16.dp, vertical = 14.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        Box(
                            modifier = Modifier
                                .size(6.5.dp)
                                .clip(CircleShape)
                                .background(dotColor)
                        )
                        Text(
                            text = "当前链路状态",
                            fontSize = 11.5.sp,
                            fontWeight = FontWeight.Medium,
                            color = palette.secondaryText
                        )
                    }
                    Text(
                        text = editingConfig.summaryText(),
                        fontSize = 14.5.sp,
                        fontWeight = FontWeight.Medium,
                        color = palette.primaryText,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }

                Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(
                        text = latencyNumber,
                        fontSize = 26.sp,
                        fontWeight = FontWeight.Light,
                        color = palette.primaryText,
                        style = TextStyle(fontFeatureSettings = "tnum")
                    )
                    if (latencyUnit.isNotEmpty()) {
                        Text(
                            text = latencyUnit,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Medium,
                            color = palette.secondaryText,
                            modifier = Modifier.padding(bottom = 3.dp)
                        )
                    }
                }
            }

            // 状态反馈横幅
            statusBanner?.let { banner ->
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(12.dp))
                        .background(palette.pillBackground)
                        .padding(horizontal = 14.dp, vertical = 11.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.Top
                ) {
                    Box(
                        modifier = Modifier
                            .padding(top = 6.dp)
                            .size(5.dp)
                            .clip(CircleShape)
                            .background(palette.primaryText)
                    )
                    Text(
                        text = banner,
                        fontSize = 12.5.sp,
                        lineHeight = 18.sp,
                        color = palette.primaryText,
                        modifier = Modifier.weight(1f)
                    )
                }
            }

            // 2. 快速导入第三方机场
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 4.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        text = "快速导入第三方机场",
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Medium,
                        color = palette.secondaryText
                    )
                    Spacer(modifier = Modifier.weight(1f))
                    if (fetchedNodes.isNotEmpty()) {
                        val enabled = !isTestingSpeed && !isFetchingSubscription
                        Row(
                            modifier = Modifier
                                .clip(CircleShape)
                                .clickable(enabled = enabled) {
                                    scope.launch { runAutoSpeedTestAndSelectBest(fetchedNodes) }
                                }
                                .padding(horizontal = 6.dp, vertical = 2.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(4.dp)
                        ) {
                            if (isTestingSpeed) {
                                CircularProgressIndicator(
                                    modifier = Modifier.size(12.dp),
                                    strokeWidth = 1.5.dp,
                                    color = palette.secondaryText
                                )
                            } else {
                                Icon(
                                    imageVector = Icons.Rounded.Speed,
                                    contentDescription = null,
                                    tint = palette.secondaryText,
                                    modifier = Modifier.size(13.dp)
                                )
                            }
                            Text(
                                text = if (isTestingSpeed) "正在测速优选..." else "重新测速优选",
                                fontSize = 11.5.sp,
                                fontWeight = FontWeight.Medium,
                                color = palette.secondaryText
                            )
                        }
                    }
                }

                SettingsSurfaceGroup {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable { importFromClipboard() }
                            .padding(horizontal = 14.dp, vertical = 12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        Box(
                            modifier = Modifier
                                .size(30.dp)
                                .clip(RoundedCornerShape(8.dp))
                                .background(palette.pillBackground),
                            contentAlignment = Alignment.Center
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.ContentPaste,
                                contentDescription = null,
                                tint = palette.primaryText,
                                modifier = Modifier.size(16.dp)
                            )
                        }

                        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text(
                                text = "从剪贴板导入节点链接",
                                fontSize = 14.sp,
                                fontWeight = FontWeight.Medium,
                                color = palette.primaryText
                            )
                            Text(
                                text = "支持 VLESS Reality · VMess · Trojan · SS",
                                fontSize = 11.5.sp,
                                color = palette.tertiaryText,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                        }

                        Icon(
                            imageVector = Icons.Rounded.ChevronRight,
                            contentDescription = null,
                            tint = palette.tertiaryText,
                            modifier = Modifier.size(16.dp)
                        )
                    }

                    HairlineDivider()

                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 14.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        Box(modifier = Modifier.weight(1f)) {
                            if (subscriptionURL.isEmpty()) {
                                Text(
                                    text = "粘贴 Clash / 通用订阅地址",
                                    fontSize = 13.5.sp,
                                    color = palette.tertiaryText,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis
                                )
                            }
                            BasicTextField(
                                value = subscriptionURL,
                                onValueChange = { subscriptionURL = it },
                                textStyle = TextStyle(fontSize = 13.5.sp, color = palette.primaryText),
                                cursorBrush = SolidColor(palette.primaryText),
                                singleLine = true,
                                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri),
                                modifier = Modifier.fillMaxWidth()
                            )
                        }

                        val canFetch = subscriptionURL.trim().isNotEmpty() && !isFetchingSubscription
                        Box(
                            modifier = Modifier
                                .clip(CircleShape)
                                .background(if (canFetch) palette.accentFill else palette.pillBackground)
                                .clickable(enabled = canFetch) {
                                    scope.launch { fetchSubscriptionNodes() }
                                }
                                .padding(horizontal = 13.dp, vertical = 7.dp),
                            contentAlignment = Alignment.Center
                        ) {
                            if (isFetchingSubscription) {
                                CircularProgressIndicator(
                                    modifier = Modifier.size(14.dp),
                                    strokeWidth = 1.8.dp,
                                    color = palette.primaryText
                                )
                            } else {
                                Text(
                                    text = "拉取节点",
                                    fontSize = 12.5.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = if (canFetch) palette.onAccentText else palette.tertiaryText
                                )
                            }
                        }
                    }

                    if (fetchedNodes.isNotEmpty()) {
                        HairlineDivider()
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .heightIn(max = 188.dp)
                                .verticalScroll(rememberScrollState())
                        ) {
                            fetchedNodes.forEachIndexed { idx, node ->
                                val selected = editingConfig.nodeKey() == node.nodeKey()
                                val ms = appState.getNodeLatency(node)
                                val isHK = ProxyURLParser.isLikelyHongKongNode(node.name)
                                Row(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .clickable { selectEditingNode(node) }
                                        .padding(horizontal = 14.dp, vertical = 10.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                                ) {
                                    Box(
                                        modifier = Modifier
                                            .size(7.dp)
                                            .clip(CircleShape)
                                            .background(if (selected) palette.primaryText else palette.divider)
                                    )
                                    Text(
                                        text = node.name,
                                        fontSize = 13.sp,
                                        fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                                        color = palette.primaryText,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                        modifier = Modifier.weight(1f)
                                    )

                                    if (ms != null) {
                                        Text(
                                            text = "${ms}ms",
                                            fontSize = 11.sp,
                                            fontWeight = FontWeight.Medium,
                                            fontFamily = FontFamily.Monospace,
                                            color = if (ms < 260) palette.statusGreen else palette.statusOrange
                                        )
                                    } else if (appState.hasCompletedLatencyTest) {
                                        Text(
                                            text = "超时",
                                            fontSize = 10.5.sp,
                                            fontWeight = FontWeight.Medium,
                                            color = palette.statusRed
                                        )
                                    }

                                    if (isHK) {
                                        Text(
                                            text = "香港受限",
                                            fontSize = 10.5.sp,
                                            fontWeight = FontWeight.Medium,
                                            color = palette.statusOrange,
                                            modifier = Modifier
                                                .clip(CircleShape)
                                                .background(palette.statusOrange.copy(alpha = 0.14f))
                                                .padding(horizontal = 7.dp, vertical = 3.dp)
                                        )
                                    } else {
                                        Text(
                                            text = node.protocolBadgeText(),
                                            fontSize = 10.5.sp,
                                            fontWeight = FontWeight.Medium,
                                            fontFamily = FontFamily.Monospace,
                                            color = palette.secondaryText,
                                            modifier = Modifier
                                                .clip(CircleShape)
                                                .background(palette.pillBackground)
                                                .padding(horizontal = 7.dp, vertical = 3.dp)
                                        )
                                    }
                                }
                                if (idx != fetchedNodes.lastIndex) {
                                    HairlineDivider()
                                }
                            }
                        }
                    }
                }
            }

            // 3. 通道协议与参数明细
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(
                    text = "通道参数明细",
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Medium,
                    color = palette.secondaryText,
                    modifier = Modifier.padding(horizontal = 4.dp)
                )

                SettingsSurfaceGroup {
                    SettingValueRow(label = "出口模式") {
                        Box {
                            MenuPillLabel(
                                title = editingConfig.protocolType.displayName,
                                onClick = { protocolMenuExpanded = true }
                            )
                            DropdownMenu(
                                expanded = protocolMenuExpanded,
                                onDismissRequest = { protocolMenuExpanded = false }
                            ) {
                                ALL_PROXY_PROTOCOLS.forEach { pType ->
                                    val selected = editingConfig.protocolType == pType
                                    DropdownMenuItem(
                                        text = { Text(pType.displayName, fontSize = 13.sp) },
                                        trailingIcon = {
                                            if (selected) {
                                                Icon(Icons.Rounded.Check, null, modifier = Modifier.size(16.dp))
                                            }
                                        },
                                        onClick = {
                                            protocolMenuExpanded = false
                                            editingConfig = editingConfig.copy(protocolType = pType)
                                        }
                                    )
                                }
                            }
                        }
                    }

                    if (editingConfig.protocolType != ProxyProtocolType.Direct) {
                        if (ProxyURLParser.isLikelyHongKongNode(editingConfig.name)) {
                            HairlineDivider()
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(horizontal = 14.dp, vertical = 10.dp),
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                                verticalAlignment = Alignment.Top
                            ) {
                                Box(
                                    modifier = Modifier
                                        .padding(top = 5.dp)
                                        .size(6.dp)
                                        .clip(CircleShape)
                                        .background(palette.statusOrange)
                                )
                                Text(
                                    text = "香港节点通常无法访问 Gemini 服务，建议优先选择美国、日本或新加坡节点。",
                                    fontSize = 12.sp,
                                    lineHeight = 17.sp,
                                    color = palette.statusOrange,
                                    modifier = Modifier.weight(1f)
                                )
                            }
                        }

                        HairlineDivider()
                        SettingTextRow(
                            label = "节点备注",
                            placeholder = "节点显示名称",
                            value = editingConfig.name,
                            onValueChange = { editingConfig = editingConfig.copy(name = it) }
                        )

                        HairlineDivider()
                        SettingTextRow(
                            label = "主机地址",
                            placeholder = "域名或 IP",
                            value = editingConfig.host,
                            keyboardType = KeyboardType.Uri,
                            onValueChange = { editingConfig = editingConfig.copy(host = it) }
                        )

                        HairlineDivider()
                        SettingTextRow(
                            label = "端口",
                            placeholder = "443",
                            value = portInputText,
                            keyboardType = KeyboardType.Number,
                            onValueChange = { raw ->
                                val filtered = raw.filter { it.isDigit() }.take(5)
                                portInputText = filtered
                                val parsed = filtered.toIntOrNull()
                                if (parsed != null && parsed in 1..65535) {
                                    editingConfig = editingConfig.copy(port = parsed)
                                }
                            }
                        )

                        if (editingConfig.protocolType == ProxyProtocolType.Shadowsocks) {
                            HairlineDivider()
                            SettingValueRow(label = "加密算法") {
                                Box {
                                    MenuPillLabel(
                                        title = editingConfig.ssCipher,
                                        onClick = { cipherMenuExpanded = true }
                                    )
                                    DropdownMenu(
                                        expanded = cipherMenuExpanded,
                                        onDismissRequest = { cipherMenuExpanded = false }
                                    ) {
                                        SHADOWSOCKS_CIPHERS.forEach { cipher ->
                                            val selected = editingConfig.ssCipher == cipher
                                            DropdownMenuItem(
                                                text = { Text(cipher, fontSize = 13.sp) },
                                                trailingIcon = {
                                                    if (selected) {
                                                        Icon(Icons.Rounded.Check, null, modifier = Modifier.size(16.dp))
                                                    }
                                                },
                                                onClick = {
                                                    cipherMenuExpanded = false
                                                    editingConfig = editingConfig.copy(ssCipher = cipher)
                                                }
                                            )
                                        }
                                    }
                                }
                            }
                        }

                        if (editingConfig.protocolType == ProxyProtocolType.HttpsConnect ||
                            editingConfig.protocolType == ProxyProtocolType.Socks5
                        ) {
                            HairlineDivider()
                            SettingTextRow(
                                label = "用户名",
                                placeholder = "可选",
                                value = editingConfig.username,
                                onValueChange = { editingConfig = editingConfig.copy(username = it) }
                            )
                        }

                        HairlineDivider()
                        val credLabel = if (editingConfig.protocolType == ProxyProtocolType.VLESS ||
                            editingConfig.protocolType == ProxyProtocolType.VMess
                        ) "UUID" else "密钥"
                        SettingTextRow(
                            label = credLabel,
                            placeholder = "必填",
                            value = editingConfig.credential,
                            isPassword = true,
                            onValueChange = { editingConfig = editingConfig.copy(credential = it) }
                        )

                        if (needsSni) {
                            HairlineDivider()
                            SettingTextRow(
                                label = "SNI / 伪装域名",
                                placeholder = "默认同主机地址",
                                value = editingConfig.sni,
                                keyboardType = KeyboardType.Uri,
                                onValueChange = { editingConfig = editingConfig.copy(sni = it) }
                            )

                            if (isRealityVless) {
                                HairlineDivider()
                                SettingTextRow(
                                    label = "Reality 公钥",
                                    placeholder = "pbk",
                                    value = editingConfig.realityPublicKey,
                                    onValueChange = { editingConfig = editingConfig.copy(realityPublicKey = it) }
                                )

                                HairlineDivider()
                                SettingTextRow(
                                    label = "Short ID",
                                    placeholder = "sid",
                                    value = editingConfig.realityShortId,
                                    onValueChange = { editingConfig = editingConfig.copy(realityShortId = it) }
                                )
                            } else {
                                HairlineDivider()
                                SettingValueRow(label = "跳过证书校验") {
                                    Switch(
                                        checked = editingConfig.allowInsecureTLS,
                                        onCheckedChange = { editingConfig = editingConfig.copy(allowInsecureTLS = it) }
                                    )
                                }
                            }
                        }
                    }
                }
            }

            // 4. 已记忆的远程设备
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 4.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        text = "已记忆的远程设备",
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Medium,
                        color = palette.secondaryText
                    )
                    Spacer(modifier = Modifier.weight(1f))
                    Text(
                        text = "回设备大厅",
                        fontSize = 11.5.sp,
                        fontWeight = FontWeight.Medium,
                        color = palette.secondaryText,
                        modifier = Modifier
                            .clip(CircleShape)
                            .clickable {
                                editingURL = AppConstants.OFFICIAL_PORTAL_URL
                                statusBanner = "已选定设备总览大厅，点右上角「保存」即刻前往"
                            }
                            .padding(horizontal = 6.dp, vertical = 2.dp)
                    )
                }

                SettingsSurfaceGroup {
                    if (appState.rememberedDevices.isEmpty()) {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(horizontal = 14.dp, vertical = 14.dp),
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalAlignment = Alignment.Top
                        ) {
                            Text(
                                text = "—",
                                fontSize = 13.sp,
                                fontFamily = FontFamily.Monospace,
                                color = palette.tertiaryText
                            )
                            Text(
                                text = "尚未捕获远程设备 · 登录并点进任意在线电脑后将自动记录",
                                fontSize = 12.5.sp,
                                color = palette.secondaryText,
                                modifier = Modifier.weight(1f)
                            )
                        }
                    } else {
                        appState.rememberedDevices.forEachIndexed { idx, device ->
                            val isSelected = AppState.extractDeviceSlug(editingURL) == device.deviceSlug
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clickable { editingURL = device.lastURLString }
                                    .padding(horizontal = 14.dp, vertical = 11.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(10.dp)
                            ) {
                                Box(
                                    modifier = Modifier
                                        .size(7.dp)
                                        .clip(CircleShape)
                                        .background(if (isSelected) palette.primaryText else palette.divider)
                                )
                                Column(
                                    modifier = Modifier.weight(1f),
                                    verticalArrangement = Arrangement.spacedBy(2.dp)
                                ) {
                                    Text(
                                        text = device.displayName,
                                        fontSize = 13.5.sp,
                                        fontWeight = if (isSelected) FontWeight.SemiBold else FontWeight.Medium,
                                        color = palette.primaryText,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis
                                    )
                                    Text(
                                        text = device.subtitleText,
                                        fontSize = 11.5.sp,
                                        color = palette.tertiaryText,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis
                                    )
                                }
                                Box(
                                    modifier = Modifier
                                        .size(26.dp)
                                        .clip(CircleShape)
                                        .background(palette.pillBackground)
                                        .clickable {
                                            appState.removeDevice(device.deviceSlug)
                                            if (isSelected) {
                                                editingURL = AppConstants.OFFICIAL_PORTAL_URL
                                            }
                                        },
                                    contentAlignment = Alignment.Center
                                ) {
                                    Icon(
                                        imageVector = Icons.Rounded.Close,
                                        contentDescription = "移除该设备记忆",
                                        tint = palette.tertiaryText,
                                        modifier = Modifier.size(13.dp)
                                    )
                                }
                            }
                            if (idx != appState.rememberedDevices.lastIndex) {
                                HairlineDivider()
                            }
                        }
                    }
                }
            }

            // 5. 交互偏好与帮助
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(
                    text = "交互偏好与帮助",
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Medium,
                    color = palette.secondaryText,
                    modifier = Modifier.padding(horizontal = 4.dp)
                )

                SettingsSurfaceGroup {
                    SettingValueRow(label = "启用原生底部悬浮输入岛") {
                        Switch(
                            checked = appState.useNativeInputBar,
                            onCheckedChange = {
                                appState.updateUseNativeInputBar(it)
                                coordinator.syncNativeInputBarMode(it)
                            }
                        )
                    }

                    HairlineDivider()
                    SettingValueRow(label = "松开语音后直接发送") {
                        Switch(
                            checked = appState.autoSendOnVoiceRelease,
                            onCheckedChange = { appState.updateAutoSendOnVoiceRelease(it) }
                        )
                    }

                    HairlineDivider()
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 14.dp, vertical = 12.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Text(
                            text = "外观模式（应用与网页同步）",
                            fontSize = 13.5.sp,
                            color = palette.secondaryText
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
                                        .background(if (active) palette.surfaceGroup else palette.pillBackground.copy(alpha = 0f))
                                        .clickable { appState.updateAppColorScheme(scheme) }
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

                    HairlineDivider()
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable { onReopenOnboarding() }
                            .padding(horizontal = 14.dp, vertical = 13.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(
                            text = "重新查看首次使用指引",
                            fontSize = 14.sp,
                            color = palette.primaryText,
                            modifier = Modifier.weight(1f)
                        )
                        Icon(
                            imageVector = Icons.Rounded.ChevronRight,
                            contentDescription = null,
                            tint = palette.tertiaryText,
                            modifier = Modifier.size(16.dp)
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun SettingsSurfaceGroup(content: @Composable () -> Unit) {
    val palette = LocalAgyPalette.current
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(16.dp))
            .background(palette.surfaceGroup)
            .border(0.5.dp, palette.border, RoundedCornerShape(16.dp))
    ) {
        content()
    }
}

@Composable
private fun HairlineDivider() {
    val palette = LocalAgyPalette.current
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .height(0.5.dp)
            .background(palette.divider)
    )
}

@Composable
private fun MenuPillLabel(title: String, onClick: () -> Unit) {
    val palette = LocalAgyPalette.current
    Row(
        modifier = Modifier
            .clip(CircleShape)
            .background(palette.pillBackground)
            .clickable { onClick() }
            .padding(horizontal = 11.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp)
    ) {
        Text(
            text = title,
            fontSize = 13.sp,
            fontWeight = FontWeight.Medium,
            color = palette.primaryText,
            maxLines = 1
        )
        Icon(
            imageVector = Icons.Rounded.KeyboardArrowDown,
            contentDescription = null,
            tint = palette.tertiaryText,
            modifier = Modifier.size(14.dp)
        )
    }
}

@Composable
private fun SettingValueRow(
    label: String,
    trailing: @Composable () -> Unit
) {
    val palette = LocalAgyPalette.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 14.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Text(
            text = label,
            fontSize = 14.sp,
            color = palette.secondaryText,
            modifier = Modifier.weight(1f)
        )
        trailing()
    }
}

@Composable
private fun SettingTextRow(
    label: String,
    placeholder: String,
    value: String,
    keyboardType: KeyboardType = KeyboardType.Text,
    isPassword: Boolean = false,
    onValueChange: (String) -> Unit
) {
    val palette = LocalAgyPalette.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 14.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Text(
            text = label,
            fontSize = 14.sp,
            color = palette.secondaryText
        )
        Box(
            modifier = Modifier.weight(1f),
            contentAlignment = Alignment.CenterEnd
        ) {
            if (value.isEmpty()) {
                Text(
                    text = placeholder,
                    fontSize = 14.sp,
                    color = palette.tertiaryText,
                    textAlign = TextAlign.End
                )
            }
            BasicTextField(
                value = value,
                onValueChange = onValueChange,
                textStyle = TextStyle(
                    fontSize = 14.sp,
                    color = palette.primaryText,
                    textAlign = TextAlign.End
                ),
                cursorBrush = SolidColor(palette.primaryText),
                singleLine = true,
                visualTransformation = if (isPassword) {
                    PasswordVisualTransformation()
                } else {
                    androidx.compose.ui.text.input.VisualTransformation.None
                },
                keyboardOptions = KeyboardOptions(keyboardType = keyboardType),
                modifier = Modifier.fillMaxWidth()
            )
        }
    }
}
