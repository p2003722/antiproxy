package top.pengyg.antiproxy.ui.components

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.BarChart
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.ChevronRight
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import top.pengyg.antiproxy.protocol.ModelChildLayout
import top.pengyg.antiproxy.protocol.ModelFamilyItem
import top.pengyg.antiproxy.protocol.ModelMenuNode
import top.pengyg.antiproxy.protocol.ModelSelection
import top.pengyg.antiproxy.protocol.QuotaSummaryGroupInfo
import top.pengyg.antiproxy.protocol.RemoteModelOption
import top.pengyg.antiproxy.protocol.containsSelection
import top.pengyg.antiproxy.protocol.findActiveLeaf
import top.pengyg.antiproxy.ui.theme.AgyPalette
import top.pengyg.antiproxy.ui.theme.LocalAgyPalette
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin

/**
 * 格式化输入舱模型胶囊的紧凑标签（支持 Orchestrator 3 级 / 思考深度 2 级 / 上下文窗口 3 级完整紧凑展示）
 */
fun formatCompactModelBadge(
    selectedSelection: ModelSelection?,
    selectedModel: RemoteModelOption?,
    families: List<ModelFamilyItem>,
    fallbackName: String
): String {
    if (selectedSelection != null && selectedSelection.compactBadge.isNotEmpty()) {
        return selectedSelection.compactBadge
    }
    val activeLabel = selectedModel?.label?.ifEmpty { fallbackName } ?: fallbackName
    if (activeLabel.isEmpty()) return "模型"
    for (fam in families) {
        if (fam.variants.size >= 2) {
            val matched = fam.variants.firstOrNull { it.option.label == activeLabel }
            if (matched != null && matched.effortLabel.isNotEmpty()) {
                return "${fam.displayName} · ${matched.effortLabel}"
            }
        }
    }
    return activeLabel
}

private enum class ModelBrandFamily {
    ORCHESTRATOR,
    GEMINI,
    CLAUDE,
    OTHER
}

private fun detectModelBrandFamily(title: String, modelId: String = ""): ModelBrandFamily {
    val t = title.lowercase()
    when {
        t.contains("orchestrator") || t.contains("coordinator") -> return ModelBrandFamily.ORCHESTRATOR
        t.contains("claude") -> return ModelBrandFamily.CLAUDE
        t.contains("gemini") -> return ModelBrandFamily.GEMINI
    }
    val id = modelId.lowercase()
    return when {
        id.contains("claude") -> ModelBrandFamily.CLAUDE
        id.contains("orchestrator") || id.contains("coordinator") -> ModelBrandFamily.ORCHESTRATOR
        id.contains("gemini") -> ModelBrandFamily.GEMINI
        else -> ModelBrandFamily.OTHER
    }
}

/**
 * 现代精致风格多级模型选择器（单组收拢大卡 + 分段思考深度控制 + 顶部轻量聚合额度环 + 层级丝滑转场）
 */
@Composable
fun ModelPickerSheet(
    roots: List<ModelMenuNode>,
    fallbackModels: List<RemoteModelOption>,
    activeSelection: ModelSelection?,
    activeModelLabel: String,
    quotaGroups: List<QuotaSummaryGroupInfo> = emptyList(),
    onSelectSelection: (ModelSelection) -> Unit,
    onRefreshModels: () -> Unit,
    onDismiss: () -> Unit
) {
    val palette = LocalAgyPalette.current

    val effectiveRoots = remember(roots, fallbackModels) {
        if (roots.isNotEmpty()) {
            roots
        } else {
            fallbackModels.map { opt ->
                val hasValidQuota = opt.hasQuotaInfo && (opt.remainingFraction > 0f || opt.quotaResetTimeSec > 0L)
                ModelMenuNode.Leaf(
                    nodeKey = "fb_${opt.modelId.ifEmpty { opt.label }}",
                    title = opt.label,
                    subtitle = opt.description,
                    badgeText = opt.tagTitle,
                    badgeDescription = opt.tagDescription,
                    quotaFraction = if (hasValidQuota) opt.remainingFraction.coerceIn(0f, 1f) else null,
                    quotaResetTimeSec = if (hasValidQuota) opt.quotaResetTimeSec else 0L,
                    groupName = "可用模型",
                    selection = ModelSelection(
                        primaryModel = opt,
                        displayPath = listOf(opt.label),
                        compactBadge = opt.label
                    )
                )
            }
        }
    }

    val navStack = remember { mutableStateListOf<ModelMenuNode.Branch>() }
    val expandedChipBranches = remember { mutableStateMapOf<String, Boolean>() }
    var showUsageSummary by remember { mutableStateOf(false) }
    val activeKey = activeSelection?.selectionKey.orEmpty()

    val currentBranch = navStack.lastOrNull()
    val displayedNodes = remember(effectiveRoots, currentBranch) {
        currentBranch?.children ?: effectiveRoots
    }

    val groupedSections = remember(displayedNodes, currentBranch) {
        val map = LinkedHashMap<String, MutableList<ModelMenuNode>>()
        val fallbackGroupTitle = currentBranch?.childSectionTitle?.ifEmpty { currentBranch.title } ?: "推荐模型"
        for (node in displayedNodes) {
            val grp = if (currentBranch != null) {
                fallbackGroupTitle
            } else {
                node.groupName.ifEmpty { "推荐模型" }
            }
            map.getOrPut(grp) { mutableListOf() }.add(node)
        }
        map.entries.map { it.key to it.value.toList() }
    }

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 380.dp, max = 660.dp)
            .navigationBarsPadding()
    ) {
        // 顶部拖拽指示条
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .padding(top = 10.dp, bottom = 2.dp),
            contentAlignment = Alignment.Center
        ) {
            Box(
                modifier = Modifier
                    .size(width = 36.dp, height = 4.dp)
                    .clip(CircleShape)
                    .background(palette.border)
            )
        }

        // 精炼顶栏
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(start = 18.dp, end = 16.dp, top = 10.dp, bottom = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            if (currentBranch != null) {
                Box(
                    modifier = Modifier
                        .size(32.dp)
                        .clip(CircleShape)
                        .background(palette.surfaceElevated)
                        .border(0.5.dp, palette.border, CircleShape)
                        .clickable {
                            if (navStack.isNotEmpty()) {
                                navStack.removeAt(navStack.lastIndex)
                            }
                        },
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        imageVector = Icons.AutoMirrored.Rounded.ArrowBack,
                        contentDescription = "返回上一级",
                        tint = palette.primaryText,
                        modifier = Modifier.size(17.dp)
                    )
                }
            }

            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(2.dp)
            ) {
                Text(
                    text = currentBranch?.title ?: "选择模型",
                    fontSize = 18.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = palette.primaryText,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                val activePath = activeSelection?.displayPath?.takeIf { it.isNotEmpty() }?.joinToString(" › ")
                    ?: activeModelLabel
                val subLine = if (currentBranch != null) {
                    currentBranch.subtitle.ifEmpty { "选择下方规划引擎与思考档位" }
                } else {
                    if (activePath.isNotEmpty()) "当前：$activePath" else "${effectiveRoots.size} 个可用模型"
                }
                Text(
                    text = subLine,
                    fontSize = 11.5.sp,
                    color = palette.tertiaryText,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }

            if (navStack.isEmpty() && quotaGroups.isNotEmpty()) {
                Box(
                    modifier = Modifier
                        .size(34.dp)
                        .clip(CircleShape)
                        .background(if (showUsageSummary) palette.brandAccentSoft else palette.surfaceElevated)
                        .border(
                            0.5.dp,
                            if (showUsageSummary) palette.brandAccent.copy(alpha = 0.45f) else palette.border,
                            CircleShape
                        )
                        .clickable { showUsageSummary = !showUsageSummary },
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        imageVector = Icons.Rounded.BarChart,
                        contentDescription = "查看用量明细",
                        tint = if (showUsageSummary) palette.brandAccent else palette.secondaryText,
                        modifier = Modifier.size(17.dp)
                    )
                }
            }

            Box(
                modifier = Modifier
                    .size(34.dp)
                    .clip(CircleShape)
                    .background(palette.surfaceElevated)
                    .border(0.5.dp, palette.border, CircleShape)
                    .clickable { onRefreshModels() },
                contentAlignment = Alignment.Center
            ) {
                Icon(
                    imageVector = Icons.Rounded.Refresh,
                    contentDescription = "同步模型列表",
                    tint = palette.secondaryText,
                    modifier = Modifier.size(17.dp)
                )
            }
        }

        // 轻量级文字面包屑导航（仅 2 级及以上展示）
        if (navStack.isNotEmpty()) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .horizontalScroll(rememberScrollState())
                    .padding(start = 18.dp, end = 18.dp, bottom = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp)
            ) {
                Text(
                    text = "全部模型",
                    fontSize = 11.5.sp,
                    fontWeight = FontWeight.Medium,
                    color = palette.brandAccent,
                    modifier = Modifier
                        .clip(RoundedCornerShape(6.dp))
                        .clickable { navStack.clear() }
                        .padding(horizontal = 4.dp, vertical = 2.dp)
                )
                navStack.forEachIndexed { idx, branch ->
                    Icon(
                        imageVector = Icons.Rounded.ChevronRight,
                        contentDescription = null,
                        tint = palette.tertiaryText,
                        modifier = Modifier.size(14.dp)
                    )
                    val isTail = idx == navStack.lastIndex
                    Text(
                        text = branch.title,
                        fontSize = 11.5.sp,
                        fontWeight = if (isTail) FontWeight.SemiBold else FontWeight.Medium,
                        color = if (isTail) palette.primaryText else palette.brandAccent,
                        modifier = Modifier
                            .clip(RoundedCornerShape(6.dp))
                            .clickable(enabled = !isTail) {
                                while (navStack.size > idx + 1) {
                                    navStack.removeAt(navStack.lastIndex)
                                }
                            }
                            .padding(horizontal = 4.dp, vertical = 2.dp)
                    )
                }
            }
        }

        HorizontalDivider(thickness = 0.5.dp, color = palette.divider)

        // 层级丝滑转场主体
        AnimatedContent(
            targetState = navStack.size,
            transitionSpec = {
                if (targetState >= initialState) {
                    (slideInHorizontally { it / 6 } + fadeIn()) togetherWith
                        (slideOutHorizontally { -it / 6 } + fadeOut())
                } else {
                    (slideInHorizontally { -it / 6 } + fadeIn()) togetherWith
                        (slideOutHorizontally { it / 6 } + fadeOut())
                }
            },
            label = "ModelPickerLevelTransition",
            modifier = Modifier
                .weight(1f)
                .fillMaxWidth()
        ) { levelDepth ->
            if (displayedNodes.isEmpty()) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(280.dp)
                        .padding(24.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterVertically)
                ) {
                    Icon(
                        imageVector = Icons.Rounded.AutoAwesome,
                        contentDescription = null,
                        tint = palette.tertiaryText,
                        modifier = Modifier.size(28.dp)
                    )
                    Text(
                        text = "暂未同步到远端模型列表",
                        fontSize = 14.sp,
                        color = palette.secondaryText
                    )
                    Text(
                        text = "点击右上角刷新图标重新拉取模型配置",
                        fontSize = 12.sp,
                        color = palette.tertiaryText
                    )
                }
            } else {
                LazyColumn(
                    modifier = Modifier.fillMaxWidth(),
                    contentPadding = PaddingValues(horizontal = 16.dp, vertical = 14.dp),
                    verticalArrangement = Arrangement.spacedBy(14.dp)
                ) {
                    // 顶部轻量聚合额度微条（含展开明细）
                    if (levelDepth == 0 && quotaGroups.isNotEmpty()) {
                        item(key = "__quota_banner__") {
                            CompactQuotaOverviewBanner(
                                quotaGroups = quotaGroups,
                                expanded = showUsageSummary,
                                onToggle = { showUsageSummary = !showUsageSummary }
                            )
                        }
                    }

                    // 分组卡片渲染：同一分组内收拢进单个圆角大白/深灰卡
                    groupedSections.forEach { (groupTitle, sectionNodes) ->
                        item(key = "sec_${levelDepth}_$groupTitle") {
                            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                Text(
                                    text = formatSectionHeaderTitle(groupTitle),
                                    fontSize = 11.5.sp,
                                    fontWeight = FontWeight.Medium,
                                    color = palette.tertiaryText,
                                    modifier = Modifier.padding(start = 6.dp)
                                )

                                Column(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .clip(RoundedCornerShape(16.dp))
                                        .background(palette.surfaceGroup)
                                        .border(0.5.dp, palette.border, RoundedCornerShape(16.dp))
                                ) {
                                    sectionNodes.forEachIndexed { idx, node ->
                                        when (node) {
                                            is ModelMenuNode.Leaf -> {
                                                val isSelected = if (activeKey.isNotEmpty()) {
                                                    node.selection.selectionKey == activeKey
                                                } else {
                                                    node.selection.compactBadge == activeModelLabel ||
                                                        node.selection.primaryModel.label == activeModelLabel
                                                }
                                                LeafModelRow(
                                                    node = node,
                                                    isSelected = isSelected,
                                                    onClick = {
                                                        onSelectSelection(node.selection)
                                                        onDismiss()
                                                    }
                                                )
                                            }

                                            is ModelMenuNode.Branch -> {
                                                val containsActive = if (activeKey.isNotEmpty()) {
                                                    node.containsSelection(activeKey)
                                                } else {
                                                    false
                                                }
                                                val canInlineChips = node.childLayout == ModelChildLayout.CHIPS &&
                                                    node.children.isNotEmpty() &&
                                                    node.children.all { it is ModelMenuNode.Leaf }

                                                if (canInlineChips) {
                                                    val expanded = expandedChipBranches[node.nodeKey] ?: containsActive
                                                    InlineEffortBranchRow(
                                                        branch = node,
                                                        containsActive = containsActive,
                                                        activeKey = activeKey,
                                                        expanded = expanded,
                                                        onToggleExpand = {
                                                            expandedChipBranches[node.nodeKey] = !expanded
                                                        },
                                                        onSelectLeaf = { leaf ->
                                                            onSelectSelection(leaf.selection)
                                                            onDismiss()
                                                        }
                                                    )
                                                } else {
                                                    val activeChildLeaf = if (activeKey.isNotEmpty()) {
                                                        node.findActiveLeaf(activeKey)
                                                    } else {
                                                        null
                                                    }
                                                    val subpath = activeChildLeaf?.selection?.displayPath
                                                        ?.drop(levelDepth + 1)
                                                        ?.joinToString(" · ")
                                                        ?: node.defaultSelection?.displayPath
                                                            ?.drop(levelDepth + 1)
                                                            ?.joinToString(" · ")
                                                            .orEmpty()
                                                    DrilldownBranchRow(
                                                        branch = node,
                                                        containsActive = containsActive,
                                                        activeSubpath = subpath,
                                                        onDrillDown = { navStack.add(node) }
                                                    )
                                                }
                                            }
                                        }

                                        if (idx < sectionNodes.lastIndex) {
                                            HorizontalDivider(
                                                thickness = 0.5.dp,
                                                color = palette.divider,
                                                modifier = Modifier.padding(start = 56.dp)
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }

                    item(key = "__bottom_space__") {
                        Spacer(modifier = Modifier.height(6.dp))
                    }
                }
            }
        }
    }
}

private fun formatSectionHeaderTitle(raw: String): String = when {
    raw.equals("Recommended", ignoreCase = true) -> "推荐模型"
    raw.equals("Other", ignoreCase = true) || raw.equals("Others", ignoreCase = true) -> "更多模型"
    else -> raw
}

@Composable
private fun CompactQuotaOverviewBanner(
    quotaGroups: List<QuotaSummaryGroupInfo>,
    expanded: Boolean,
    onToggle: () -> Unit
) {
    val palette = LocalAgyPalette.current
    val summaryItems = remember(quotaGroups) {
        quotaGroups.mapNotNull { grp ->
            val fracs = grp.buckets.filter { !it.disabled }.mapNotNull { it.remainingFraction }
            if (fracs.isEmpty()) return@mapNotNull null
            val minFrac = fracs.minOrNull() ?: return@mapNotNull null
            val shortLabel = when {
                grp.displayName.contains("Gemini", ignoreCase = true) -> "Gemini"
                grp.displayName.contains("Claude", ignoreCase = true) -> "Claude / GPT"
                else -> formatQuotaGroupTitle(grp.displayName)
            }
            Triple(shortLabel, minFrac.coerceIn(0f, 1f), (minFrac.coerceIn(0f, 1f) * 100f).roundToInt())
        }
    }
    if (summaryItems.isEmpty()) return

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(14.dp))
            .background(palette.surfaceGroup)
            .border(0.5.dp, palette.border, RoundedCornerShape(14.dp))
            .clickable { onToggle() }
            .padding(horizontal = 14.dp, vertical = 10.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Row(
                modifier = Modifier
                    .weight(1f)
                    .horizontalScroll(rememberScrollState()),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(14.dp)
            ) {
                summaryItems.forEach { (label, frac, pct) ->
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        QuotaMiniRing(fraction = frac, pct = pct, size = 13.dp)
                        Text(
                            text = label,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Medium,
                            color = palette.secondaryText
                        )
                        Text(
                            text = "$pct%",
                            fontSize = 11.5.sp,
                            fontWeight = FontWeight.SemiBold,
                            fontFamily = FontFamily.Monospace,
                            color = quotaRingColor(pct, palette, mutedWhenHealthy = false)
                        )
                    }
                }
            }

            Icon(
                imageVector = Icons.Rounded.KeyboardArrowDown,
                contentDescription = if (expanded) "收起用量明细" else "展开用量明细",
                tint = palette.tertiaryText,
                modifier = Modifier
                    .size(16.dp)
                    .rotate(if (expanded) 180f else 0f)
            )
        }

        AnimatedVisibility(
            visible = expanded,
            enter = expandVertically() + fadeIn(),
            exit = shrinkVertically() + fadeOut()
        ) {
            Column(
                modifier = Modifier.fillMaxWidth(),
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                HorizontalDivider(thickness = 0.5.dp, color = palette.divider)
                quotaGroups.forEach { grp ->
                    val activeBuckets = grp.buckets.filter { !it.disabled }
                    if (activeBuckets.isNotEmpty()) {
                        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            if (grp.displayName.isNotEmpty()) {
                                Text(
                                    text = formatQuotaGroupTitle(grp.displayName),
                                    fontSize = 11.5.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = palette.secondaryText
                                )
                            }
                            activeBuckets.forEach { b ->
                                val frac = b.remainingFraction
                                val pct = frac?.let { (it.coerceIn(0f, 1f) * 100f).roundToInt() }
                                val rawTitle = b.displayName.ifEmpty { b.window }.ifEmpty { b.bucketId }
                                val title = formatQuotaBucketTitle(rawTitle)
                                val resetHint = if (b.resetTimeSec > 0L) formatQuotaResetHint(b.resetTimeSec) else ""

                                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                    Row(
                                        modifier = Modifier.fillMaxWidth(),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                                    ) {
                                        Text(
                                            text = title,
                                            fontSize = 12.sp,
                                            color = palette.primaryText,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis,
                                            modifier = Modifier.weight(1f)
                                        )
                                        if (resetHint.isNotEmpty()) {
                                            Text(
                                                text = resetHint,
                                                fontSize = 10.5.sp,
                                                color = palette.tertiaryText
                                            )
                                        }
                                        if (pct != null) {
                                            Text(
                                                text = "$pct%",
                                                fontSize = 11.sp,
                                                fontFamily = FontFamily.Monospace,
                                                color = quotaRingColor(pct, palette, mutedWhenHealthy = false)
                                            )
                                        } else if (b.remainingAmount != null) {
                                            Text(
                                                text = "${b.remainingAmount} 次",
                                                fontSize = 11.sp,
                                                fontFamily = FontFamily.Monospace,
                                                color = palette.secondaryText
                                            )
                                        }
                                    }
                                    if (frac != null && pct != null) {
                                        QuotaHairlineBar(fraction = frac, quotaPct = pct)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun LeafModelRow(
    node: ModelMenuNode.Leaf,
    isSelected: Boolean,
    onClick: () -> Unit
) {
    val palette = LocalAgyPalette.current
    val quotaPct = node.quotaFraction?.let { (it.coerceIn(0f, 1f) * 100f).roundToInt() }
    val rowBg = if (isSelected) {
        palette.brandAccent.copy(alpha = if (palette.isDark) 0.12f else 0.055f)
    } else {
        Color.Transparent
    }
    val family = remember(node.title, node.selection.primaryModel.modelId) {
        detectModelBrandFamily(node.title, node.selection.primaryModel.modelId)
    }

    val subHint = when {
        quotaPct != null && quotaPct == 0 && node.quotaResetTimeSec > 0L ->
            formatQuotaResetHint(node.quotaResetTimeSec)
        node.badgeDescription.isNotEmpty() -> node.badgeDescription
        else -> ""
    }

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .background(rowBg)
            .clickable { onClick() }
    ) {
        if (isSelected) {
            Box(
                modifier = Modifier
                    .align(Alignment.CenterStart)
                    .width(3.dp)
                    .height(24.dp)
                    .clip(RoundedCornerShape(topEnd = 3.dp, bottomEnd = 3.dp))
                    .background(palette.brandAccent)
            )
        }

        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 14.dp, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(11.dp)
        ) {
            ModelFamilyGlyph(family = family, highlighted = isSelected)

            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(2.dp)
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    Text(
                        text = node.title,
                        fontSize = 14.5.sp,
                        fontWeight = if (isSelected) FontWeight.SemiBold else FontWeight.Medium,
                        color = if (isSelected) palette.primaryText else palette.primaryText.copy(alpha = 0.94f),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    if (node.badgeText.isNotEmpty()) {
                        ModelBadgePill(text = node.badgeText)
                    }
                }
                if (subHint.isNotEmpty()) {
                    Text(
                        text = subHint,
                        fontSize = 11.5.sp,
                        color = if (quotaPct == 0) palette.statusRed else palette.tertiaryText,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
            }

            val quotaFrac = node.quotaFraction
            if (quotaFrac != null && quotaPct != null) {
                QuotaMiniBadge(fraction = quotaFrac, pct = quotaPct)
            }

            if (isSelected) {
                Icon(
                    imageVector = Icons.Rounded.Check,
                    contentDescription = "已选中",
                    tint = palette.brandAccent,
                    modifier = Modifier.size(17.dp)
                )
            }
        }
    }
}

@Composable
private fun InlineEffortBranchRow(
    branch: ModelMenuNode.Branch,
    containsActive: Boolean,
    activeKey: String,
    expanded: Boolean,
    onToggleExpand: () -> Unit,
    onSelectLeaf: (ModelMenuNode.Leaf) -> Unit
) {
    val palette = LocalAgyPalette.current
    val activeLeaf = if (activeKey.isNotEmpty()) branch.findActiveLeaf(activeKey) else null
    val quotaFrac = activeLeaf?.quotaFraction ?: branch.quotaFraction
    val quotaResetSec = activeLeaf?.quotaResetTimeSec ?: branch.quotaResetTimeSec
    val quotaPct = quotaFrac?.let { (it.coerceIn(0f, 1f) * 100f).roundToInt() }

    val activeEffortTitle = activeLeaf?.title
        ?: branch.defaultSelection?.displayPath?.lastOrNull()
        ?: "${branch.children.size} 档可选"
    val rowBg = if (containsActive) {
        palette.brandAccent.copy(alpha = if (palette.isDark) 0.12f else 0.055f)
    } else {
        Color.Transparent
    }
    val family = remember(branch.title, branch.defaultSelection?.primaryModel?.modelId) {
        detectModelBrandFamily(branch.title, branch.defaultSelection?.primaryModel?.modelId.orEmpty())
    }
    val resetWarning = if (quotaPct == 0 && quotaResetSec > 0L) formatQuotaResetHint(quotaResetSec) else ""

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .background(rowBg)
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .clickable { onToggleExpand() }
        ) {
            if (containsActive) {
                Box(
                    modifier = Modifier
                        .align(Alignment.CenterStart)
                        .width(3.dp)
                        .height(24.dp)
                        .clip(RoundedCornerShape(topEnd = 3.dp, bottomEnd = 3.dp))
                        .background(palette.brandAccent)
                )
            }

            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 14.dp, vertical = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(11.dp)
            ) {
                ModelFamilyGlyph(family = family, highlighted = containsActive)

                Column(
                    modifier = Modifier.weight(1f),
                    verticalArrangement = Arrangement.spacedBy(2.dp)
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        Text(
                            text = branch.title,
                            fontSize = 14.5.sp,
                            fontWeight = if (containsActive) FontWeight.SemiBold else FontWeight.Medium,
                            color = palette.primaryText,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                        if (branch.badgeText.isNotEmpty()) {
                            ModelBadgePill(text = branch.badgeText)
                        }
                    }

                    val secondaryLine = when {
                        resetWarning.isNotEmpty() -> resetWarning
                        branch.childSectionTitle.isNotEmpty() && containsActive ->
                            "${branch.childSectionTitle}：$activeEffortTitle"
                        else -> "思考深度 · 默认 $activeEffortTitle"
                    }
                    Text(
                        text = secondaryLine,
                        fontSize = 11.5.sp,
                        fontWeight = if (containsActive) FontWeight.Medium else FontWeight.Normal,
                        color = when {
                            resetWarning.isNotEmpty() -> palette.statusRed
                            containsActive -> palette.brandAccent
                            else -> palette.tertiaryText
                        },
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }

                if (quotaFrac != null && quotaPct != null) {
                    QuotaMiniBadge(fraction = quotaFrac, pct = quotaPct)
                }

                Icon(
                    imageVector = Icons.Rounded.KeyboardArrowDown,
                    contentDescription = if (expanded) "收起档位" else "展开档位",
                    tint = palette.tertiaryText,
                    modifier = Modifier
                        .size(17.dp)
                        .rotate(if (expanded) 180f else 0f)
                )
            }
        }

        AnimatedVisibility(
            visible = expanded,
            enter = expandVertically() + fadeIn(),
            exit = shrinkVertically() + fadeOut()
        ) {
            val leaves = remember(branch.children) {
                branch.children.filterIsInstance<ModelMenuNode.Leaf>()
            }
            val useSingleLineSegmented = leaves.size in 2..4 &&
                leaves.all { it.title.length <= 12 && (it.badgeText.isEmpty() || it.badgeText.equals("New", true)) }

            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(start = 14.dp, end = 14.dp, bottom = 12.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                if (useSingleLineSegmented) {
                    // iOS 风格等宽单行凹槽分段控制器（低/中/高/超高 稳稳排成一行）
                    val troughBg = if (palette.isDark) Color(0xFF141417) else Color(0xFFEFF1F5)
                    val selectedThumbBg = if (palette.isDark) Color(0xFF2D2D34) else Color.White
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(11.dp))
                            .background(troughBg)
                            .padding(3.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(3.dp)
                    ) {
                        leaves.forEach { leaf ->
                            val isChosen = activeKey.isNotEmpty() && leaf.selection.selectionKey == activeKey
                            Box(
                                modifier = Modifier
                                    .weight(1f)
                                    .height(33.dp)
                                    .then(
                                        if (isChosen && !palette.isDark) {
                                            Modifier.shadow(
                                                elevation = 2.dp,
                                                shape = RoundedCornerShape(8.5.dp),
                                                ambientColor = Color.Black.copy(alpha = 0.08f)
                                            )
                                        } else {
                                            Modifier
                                        }
                                    )
                                    .clip(RoundedCornerShape(8.5.dp))
                                    .background(if (isChosen) selectedThumbBg else Color.Transparent)
                                    .clickable { onSelectLeaf(leaf) }
                                    .padding(horizontal = 3.dp),
                                contentAlignment = Alignment.Center
                            ) {
                                Text(
                                    text = leaf.title,
                                    fontSize = 11.5.sp,
                                    fontWeight = if (isChosen) FontWeight.SemiBold else FontWeight.Medium,
                                    color = when {
                                        isChosen && palette.isDark -> Color.White
                                        isChosen -> palette.brandAccent
                                        else -> palette.secondaryText
                                    },
                                    textAlign = TextAlign.Center,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis
                                )
                            }
                        }
                    }
                } else {
                    // 超过 4 项或上下文窗口等宽字符场景采用规整 2 列网格
                    val rows = remember(leaves) { leaves.chunked(2) }
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        rows.forEach { pair ->
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                pair.forEach { leaf ->
                                    val isChosen = activeKey.isNotEmpty() && leaf.selection.selectionKey == activeKey
                                    val itemBg = when {
                                        isChosen && palette.isDark -> palette.brandAccent
                                        isChosen -> palette.brandAccentSoft
                                        palette.isDark -> Color(0xFF17171B)
                                        else -> Color(0xFFF3F4F8)
                                    }
                                    Row(
                                        modifier = Modifier
                                            .weight(1f)
                                            .clip(RoundedCornerShape(10.dp))
                                            .background(itemBg)
                                            .border(
                                                width = 0.5.dp,
                                                color = if (isChosen) palette.brandAccent.copy(alpha = 0.5f) else palette.border,
                                                shape = RoundedCornerShape(10.dp)
                                            )
                                            .clickable { onSelectLeaf(leaf) }
                                            .padding(horizontal = 10.dp, vertical = 8.dp),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.SpaceBetween
                                    ) {
                                        Text(
                                            text = leaf.title,
                                            fontSize = 12.sp,
                                            fontWeight = if (isChosen) FontWeight.SemiBold else FontWeight.Medium,
                                            color = when {
                                                isChosen && palette.isDark -> Color.White
                                                isChosen -> palette.brandAccent
                                                else -> palette.primaryText
                                            },
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis,
                                            modifier = Modifier.weight(1f, fill = false)
                                        )
                                        if (leaf.badgeText.isNotEmpty() && !leaf.badgeText.equals("New", true)) {
                                            Text(
                                                text = leaf.badgeText,
                                                fontSize = 9.5.sp,
                                                color = if (isChosen && palette.isDark) Color.White.copy(alpha = 0.9f) else palette.statusOrange,
                                                modifier = Modifier.padding(start = 4.dp)
                                            )
                                        }
                                    }
                                }
                                if (pair.size == 1) {
                                    Spacer(modifier = Modifier.weight(1f))
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun DrilldownBranchRow(
    branch: ModelMenuNode.Branch,
    containsActive: Boolean,
    activeSubpath: String,
    onDrillDown: () -> Unit
) {
    val palette = LocalAgyPalette.current
    val quotaPct = branch.quotaFraction?.let { (it.coerceIn(0f, 1f) * 100f).roundToInt() }
    val rowBg = if (containsActive) {
        palette.brandAccent.copy(alpha = if (palette.isDark) 0.12f else 0.055f)
    } else {
        Color.Transparent
    }
    val family = remember(branch.title, branch.defaultSelection?.primaryModel?.modelId) {
        detectModelBrandFamily(branch.title, branch.defaultSelection?.primaryModel?.modelId.orEmpty())
    }

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .background(rowBg)
            .clickable { onDrillDown() }
    ) {
        if (containsActive) {
            Box(
                modifier = Modifier
                    .align(Alignment.CenterStart)
                    .width(3.dp)
                    .height(24.dp)
                    .clip(RoundedCornerShape(topEnd = 3.dp, bottomEnd = 3.dp))
                    .background(palette.brandAccent)
            )
        }

        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 14.dp, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(11.dp)
        ) {
            ModelFamilyGlyph(family = family, highlighted = containsActive)

            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(2.dp)
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    Text(
                        text = branch.title,
                        fontSize = 14.5.sp,
                        fontWeight = if (containsActive) FontWeight.SemiBold else FontWeight.Medium,
                        color = palette.primaryText,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    if (branch.badgeText.isNotEmpty()) {
                        ModelBadgePill(text = branch.badgeText)
                    }
                }

                val hint = activeSubpath.ifEmpty { "点击进入多级模型配置" }
                Text(
                    text = hint,
                    fontSize = 11.5.sp,
                    fontWeight = if (containsActive) FontWeight.Medium else FontWeight.Normal,
                    color = if (containsActive) palette.brandAccent else palette.tertiaryText,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }

            val quotaFrac = branch.quotaFraction
            if (quotaFrac != null && quotaPct != null) {
                QuotaMiniBadge(fraction = quotaFrac, pct = quotaPct)
            }

            Icon(
                imageVector = Icons.Rounded.ChevronRight,
                contentDescription = "进入下一级选项",
                tint = if (containsActive) palette.brandAccent else palette.tertiaryText,
                modifier = Modifier.size(18.dp)
            )
        }
    }
}

/**
 * 左侧 32dp 模型家族自定义矢量徽章（Gemini 四芒星 / Orchestrator 双协同星 / Claude 陶土芒 / 通用星）
 */
@Composable
private fun ModelFamilyGlyph(
    family: ModelBrandFamily,
    highlighted: Boolean
) {
    val palette = LocalAgyPalette.current
    val (bgColor, fgColor) = when (family) {
        ModelBrandFamily.ORCHESTRATOR -> {
            val fg = if (palette.isDark) Color(0xFF818CF8) else Color(0xFF4F46E5)
            fg.copy(alpha = if (highlighted) 0.18f else 0.11f) to fg
        }
        ModelBrandFamily.GEMINI -> {
            val fg = palette.brandAccent
            fg.copy(alpha = if (highlighted) 0.18f else 0.11f) to fg
        }
        ModelBrandFamily.CLAUDE -> {
            val fg = if (palette.isDark) Color(0xFFF59E6C) else Color(0xFFC25E28)
            fg.copy(alpha = if (highlighted) 0.20f else 0.12f) to fg
        }
        ModelBrandFamily.OTHER -> {
            val fg = palette.secondaryText
            palette.surfaceElevated to fg
        }
    }

    Box(
        modifier = Modifier
            .size(32.dp)
            .clip(RoundedCornerShape(9.dp))
            .background(bgColor),
        contentAlignment = Alignment.Center
    ) {
        Canvas(modifier = Modifier.size(17.dp)) {
            val w = size.width
            val h = size.height
            val cx = w / 2f
            val cy = h / 2f

            when (family) {
                ModelBrandFamily.GEMINI -> {
                    val rOuter = w * 0.44f
                    val rInner = w * 0.14f
                    val p = Path().apply {
                        moveTo(cx, cy - rOuter)
                        quadraticTo(cx, cy, cx + rOuter, cy)
                        quadraticTo(cx, cy, cx, cy + rOuter)
                        quadraticTo(cx, cy, cx - rOuter, cy)
                        quadraticTo(cx, cy, cx, cy - rOuter)
                        close()
                    }
                    drawPath(p, color = fgColor)
                    drawCircle(color = fgColor, radius = rInner * 0.35f, center = Offset(cx, cy))
                }

                ModelBrandFamily.ORCHESTRATOR -> {
                    val rMain = w * 0.36f
                    val mainCx = w * 0.42f
                    val mainCy = h * 0.56f
                    val pMain = Path().apply {
                        moveTo(mainCx, mainCy - rMain)
                        quadraticTo(mainCx, mainCy, mainCx + rMain, mainCy)
                        quadraticTo(mainCx, mainCy, mainCx, mainCy + rMain)
                        quadraticTo(mainCx, mainCy, mainCx - rMain, mainCy)
                        quadraticTo(mainCx, mainCy, mainCx, mainCy - rMain)
                        close()
                    }
                    drawPath(pMain, color = fgColor)
                    val rSub = w * 0.18f
                    val subCx = w * 0.78f
                    val subCy = h * 0.24f
                    val pSub = Path().apply {
                        moveTo(subCx, subCy - rSub)
                        quadraticTo(subCx, subCy, subCx + rSub, subCy)
                        quadraticTo(subCx, subCy, subCx, subCy + rSub)
                        quadraticTo(subCx, subCy, subCx - rSub, subCy)
                        quadraticTo(subCx, subCy, subCx, subCy - rSub)
                        close()
                    }
                    drawPath(pSub, color = fgColor.copy(alpha = 0.8f))
                }

                ModelBrandFamily.CLAUDE -> {
                    val outerR = w * 0.43f
                    val innerR = w * 0.10f
                    val rays = 8
                    for (i in 0 until rays) {
                        val angle = (i * (360.0 / rays)) * (Math.PI / 180.0)
                        val sx = cx + (innerR * cos(angle)).toFloat()
                        val sy = cy + (innerR * sin(angle)).toFloat()
                        val ex = cx + (outerR * cos(angle)).toFloat()
                        val ey = cy + (outerR * sin(angle)).toFloat()
                        drawLine(
                            color = fgColor,
                            start = Offset(sx, sy),
                            end = Offset(ex, ey),
                            strokeWidth = w * 0.115f,
                            cap = StrokeCap.Round
                        )
                    }
                }

                ModelBrandFamily.OTHER -> {
                    drawCircle(
                        color = fgColor,
                        radius = w * 0.34f,
                        style = Stroke(width = w * 0.12f)
                    )
                    drawCircle(
                        color = fgColor,
                        radius = w * 0.13f,
                        center = Offset(cx, cy)
                    )
                }
            }
        }
    }
}

@Composable
private fun QuotaMiniBadge(fraction: Float, pct: Int) {
    val palette = LocalAgyPalette.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(5.dp)
    ) {
        QuotaMiniRing(fraction = fraction, pct = pct, size = 13.dp)
        Text(
            text = "$pct%",
            fontSize = 11.sp,
            fontWeight = FontWeight.Medium,
            fontFamily = FontFamily.Monospace,
            color = quotaRingColor(pct, palette, mutedWhenHealthy = true)
        )
    }
}

@Composable
private fun QuotaMiniRing(fraction: Float, pct: Int, size: Dp) {
    val palette = LocalAgyPalette.current
    val fg = quotaRingColor(pct, palette, mutedWhenHealthy = false)
    val track = palette.divider
    Canvas(modifier = Modifier.size(size)) {
        val stroke = 1.9.dp.toPx()
        drawArc(
            color = track,
            startAngle = -90f,
            sweepAngle = 360f,
            useCenter = false,
            style = Stroke(width = stroke, cap = StrokeCap.Round)
        )
        val sweep = (fraction.coerceIn(0f, 1f) * 360f)
        if (sweep > 0.5f) {
            drawArc(
                color = fg,
                startAngle = -90f,
                sweepAngle = sweep,
                useCenter = false,
                style = Stroke(width = stroke, cap = StrokeCap.Round)
            )
        }
    }
}

private fun quotaRingColor(pct: Int, palette: AgyPalette, mutedWhenHealthy: Boolean): Color = when {
    pct <= 10 -> palette.statusRed
    pct <= 25 -> palette.statusOrange
    mutedWhenHealthy -> palette.tertiaryText
    else -> palette.statusGreen
}

@Composable
private fun ModelBadgePill(text: String) {
    val palette = LocalAgyPalette.current
    val zhLabel = if (text.equals("New", ignoreCase = true)) "新" else text
    Text(
        text = zhLabel,
        fontSize = 9.5.sp,
        fontWeight = FontWeight.Medium,
        color = palette.statusGreen,
        modifier = Modifier
            .clip(CircleShape)
            .background(palette.statusGreen.copy(alpha = 0.13f))
            .padding(horizontal = 5.5.dp, vertical = 1.5.dp)
    )
}

@Composable
private fun QuotaHairlineBar(fraction: Float, quotaPct: Int) {
    val palette = LocalAgyPalette.current
    val barColor = when {
        quotaPct <= 10 -> palette.statusRed
        quotaPct <= 25 -> palette.statusOrange
        else -> palette.statusGreen
    }
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .height(2.5.dp)
            .clip(CircleShape)
            .background(palette.divider)
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth(fraction.coerceIn(0f, 1f))
                .height(2.5.dp)
                .clip(CircleShape)
                .background(barColor)
        )
    }
}

private fun formatQuotaGroupTitle(raw: String): String = when {
    raw.equals("Gemini Models", ignoreCase = true) -> "Gemini 系列模型"
    raw.equals("Claude and GPT models", ignoreCase = true) -> "Claude 与 GPT 模型"
    else -> raw
}

private fun formatQuotaBucketTitle(raw: String): String = when {
    raw.contains("Weekly Limit", ignoreCase = true) -> "本周剩余额度"
    raw.contains("Five Hour Limit", ignoreCase = true) || raw.equals("5h", ignoreCase = true) -> "5 小时剩余额度"
    raw.contains("Daily Limit", ignoreCase = true) -> "每日剩余额度"
    else -> raw
}

private fun formatQuotaResetHint(resetTimeSec: Long): String {
    if (resetTimeSec <= 0L) return ""
    val diffSec = resetTimeSec - (System.currentTimeMillis() / 1000L)
    if (diffSec <= 0L) return "即将重置"
    val mins = (diffSec / 60L).coerceAtLeast(1L)
    return when {
        mins < 60L -> "约 ${mins} 分钟后重置"
        mins < 1440L -> {
            val h = mins / 60L
            val m = mins % 60L
            if (m > 0L) "约 ${h} 小时 ${m} 分钟后重置" else "约 ${h} 小时后重置"
        }
        else -> "约 ${mins / 1440L} 天后重置"
    }
}
