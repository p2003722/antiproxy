package top.pengyg.antiproxy.ui.components

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Cloud
import androidx.compose.material.icons.outlined.ErrorOutline
import androidx.compose.material.icons.outlined.Folder
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material.icons.rounded.KeyboardArrowRight
import androidx.compose.material.icons.rounded.Language
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import top.pengyg.antiproxy.protocol.CascadeRunStatus
import top.pengyg.antiproxy.protocol.ConversationSummary
import top.pengyg.antiproxy.protocol.InstanceStatus
import top.pengyg.antiproxy.protocol.RemoteWorkspaceController
import top.pengyg.antiproxy.ui.theme.LocalAgyPalette

private data class WorkspaceTaskGroup(
    val key: String,
    val name: String,
    val uri: String,
    val items: List<ConversationSummary>
)

/**
 * WorkBuddy 同款左侧真实侧滑抽屉内容（顶部设备切换 + 通栏「新建任务」+「任务/最近」纯列表 +「空间 (N)」目录分组）
 */
@Composable
fun WorkBuddyDrawerContent(
    controller: RemoteWorkspaceController,
    onDismissDrawer: () -> Unit,
    onOpenSettings: () -> Unit,
    onSwitchToWeb: () -> Unit
) {
    val palette = LocalAgyPalette.current
    var tasksExpanded by remember { mutableStateOf(true) }
    var showAllRecentTasks by remember { mutableStateOf(false) }
    var spacesSectionExpanded by remember { mutableStateOf(true) }
    val spaceItemExpanded = remember { mutableStateMapOf<String, Boolean>() }

    val workspaceGroups = remember(controller.summaries) {
        val grouped = LinkedHashMap<String, MutableList<ConversationSummary>>()
        val uriByKey = HashMap<String, String>()
        val nameByKey = HashMap<String, String>()
        for (s in controller.summaries) {
            val rawUri = s.workspaceUri.trim()
            val rawName = s.workspaceName.trim()
            val key = when {
                rawUri.isNotEmpty() -> rawUri
                rawName.isNotEmpty() -> rawName
                else -> ""
            }
            if (key.isEmpty()) continue
            val displayName = rawName.ifEmpty { rawUri.substringAfterLast('/').ifEmpty { rawUri } }
            uriByKey[key] = rawUri.ifEmpty { key }
            nameByKey[key] = displayName
            grouped.getOrPut(key) { mutableListOf() }.add(s)
        }
        grouped.entries.map { (k, list) ->
            WorkspaceTaskGroup(
                key = k,
                name = nameByKey[k] ?: k,
                uri = uriByKey[k] ?: k,
                items = list
            )
        }
    }

    val recentTitle = if (workspaceGroups.isNotEmpty()) "任务" else "最近"
    val recentLimit = if (showAllRecentTasks) controller.summaries.size else 5
    val visibleRecentTasks = controller.summaries.take(recentLimit)
    val hasMoreRecentTasks = controller.summaries.size > 5

    val deviceDisplayName = controller.selectedInstanceName.ifEmpty { "选择远程主机" }
    val statusDotColor = if (controller.selectedInstanceOnline) palette.statusGreen else palette.tertiaryText
    val drawerBg = if (palette.isDark) palette.sheetBackground else palette.pageBackground
    val newTaskBtnBg = if (palette.isDark) palette.pageBackground.copy(alpha = 0.55f) else palette.surfaceElevated

    Column(
        modifier = Modifier
            .width(308.dp)
            .fillMaxHeight()
            .background(drawerBg)
            .statusBarsPadding()
            .navigationBarsPadding()
    ) {
        // 1. 顶部设备切换头（带在线绿点电脑图标 + 设备名 + 向下箭头）与右侧快捷刷新
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(start = 18.dp, end = 16.dp, top = 14.dp, bottom = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Row(
                modifier = Modifier
                    .weight(1f)
                    .clip(RoundedCornerShape(10.dp))
                    .clickable {
                        onDismissDrawer()
                        controller.showDevicePicker = true
                    }
                    .padding(vertical = 6.dp, horizontal = 4.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                WorkBuddyMonitorBadgeIcon(
                    iconColor = palette.primaryText,
                    dotColor = statusDotColor,
                    badgeRingColor = drawerBg,
                    size = 21.dp
                )
                Text(
                    text = deviceDisplayName,
                    fontSize = 16.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = palette.primaryText,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false)
                )
                Icon(
                    imageVector = Icons.Rounded.KeyboardArrowDown,
                    contentDescription = "切换设备",
                    tint = palette.secondaryText,
                    modifier = Modifier.size(18.dp)
                )
            }

            Box(
                modifier = Modifier
                    .size(32.dp)
                    .clip(CircleShape)
                    .background(palette.pillBackground)
                    .clickable { controller.refreshSummaries() },
                contentAlignment = Alignment.Center
            ) {
                Icon(
                    imageVector = Icons.Rounded.Refresh,
                    contentDescription = "刷新会话列表",
                    tint = palette.secondaryText,
                    modifier = Modifier.size(17.dp)
                )
            }
        }

        // 2. 通栏胶囊「新建任务」按钮
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 4.dp)
                .height(44.dp)
                .clip(RoundedCornerShape(22.dp))
                .background(newTaskBtnBg)
                .border(0.8.dp, palette.border, RoundedCornerShape(22.dp))
                .clickable {
                    controller.startDraftConversation()
                    onDismissDrawer()
                },
            contentAlignment = Alignment.Center
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                WorkBuddyChatPlusGlyph(color = palette.primaryText, size = 17.dp)
                Text(
                    text = "新建任务",
                    fontSize = 14.5.sp,
                    fontWeight = FontWeight.Medium,
                    color = palette.primaryText
                )
            }
        }

        Spacer(modifier = Modifier.height(6.dp))

        // 3. 可滚动主体：任务 / 最近列表 + 空间 (N) 按目录分组列表
        LazyColumn(
            modifier = Modifier
                .weight(1f)
                .fillMaxWidth(),
            contentPadding = PaddingValues(start = 14.dp, end = 14.dp, top = 6.dp, bottom = 14.dp),
            verticalArrangement = Arrangement.spacedBy(2.dp)
        ) {
            if (controller.summaries.isEmpty()) {
                item(key = "__empty_tasks__") {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 12.dp, vertical = 32.dp),
                        verticalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        if (!controller.hasReceivedSummariesSnapshot && controller.selectedInstanceUuid.isNotEmpty()) {
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                AgentLoadingIndicator(
                                    size = 16.dp,
                                    color = palette.primaryText
                                )
                                Text(
                                    text = "正在同步历史会话...",
                                    fontSize = 14.sp,
                                    color = palette.secondaryText
                                )
                            }
                            Text(
                                text = "重新拉取",
                                fontSize = 12.5.sp,
                                fontWeight = FontWeight.Medium,
                                color = palette.brandAccent,
                                modifier = Modifier
                                    .clip(CircleShape)
                                    .background(palette.brandAccentSoft)
                                    .clickable { controller.refreshSummaries() }
                                    .padding(horizontal = 12.dp, vertical = 5.dp)
                            )
                        } else {
                            Text(
                                text = "暂无历史任务",
                                fontSize = 14.sp,
                                color = palette.secondaryText
                            )
                            Text(
                                text = "点击上方「新建任务」或在主界面输入指令开始协作",
                                fontSize = 12.sp,
                                color = palette.tertiaryText,
                                lineHeight = 17.sp
                            )
                        }
                    }
                }
            } else {
                // 3.1 「任务 / 最近」分节头
                item(key = "__recent_header__") {
                    DrawerSectionHeaderRow(
                        title = recentTitle,
                        expanded = tasksExpanded,
                        onToggle = { tasksExpanded = !tasksExpanded }
                    )
                }

                if (tasksExpanded) {
                    items(
                        items = visibleRecentTasks,
                        key = { "recent_${it.cascadeId}" }
                    ) { item ->
                        DrawerTaskLineItem(
                            item = item,
                            isCurrent = item.cascadeId == controller.activeCascadeId,
                            indented = false,
                            runningSubagentCount = controller.runningSubagentCount(item.cascadeId),
                            isUnread = controller.isSummaryUnread(item),
                            onClick = {
                                controller.selectConversation(item.cascadeId)
                                onDismissDrawer()
                            }
                        )
                    }

                    if (hasMoreRecentTasks) {
                        item(key = "__recent_expand_more__") {
                            Text(
                                text = if (showAllRecentTasks) "收起部分任务" else "展开更多",
                                fontSize = 13.5.sp,
                                color = palette.secondaryText,
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clip(RoundedCornerShape(10.dp))
                                    .clickable { showAllRecentTasks = !showAllRecentTasks }
                                    .padding(horizontal = 10.dp, vertical = 10.dp)
                            )
                        }
                    }
                }

                // 3.2 「空间 (N)」工作区分组
                if (workspaceGroups.isNotEmpty()) {
                    item(key = "__spaces_header__") {
                        Spacer(modifier = Modifier.height(10.dp))
                        DrawerSectionHeaderRow(
                            title = "空间 (${workspaceGroups.size})",
                            expanded = spacesSectionExpanded,
                            onToggle = { spacesSectionExpanded = !spacesSectionExpanded }
                        )
                    }

                    if (spacesSectionExpanded) {
                        workspaceGroups.forEachIndexed { grpIdx, group ->
                            val isSpaceOpen = spaceItemExpanded[group.key] ?: (grpIdx < 4)
                            item(key = "space_hdr_${group.key}") {
                                Row(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .clip(RoundedCornerShape(10.dp))
                                        .clickable {
                                            spaceItemExpanded[group.key] = !isSpaceOpen
                                        }
                                        .padding(start = 8.dp, end = 4.dp, top = 9.dp, bottom = 9.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(9.dp)
                                ) {
                                    Icon(
                                        imageVector = Icons.Outlined.Folder,
                                        contentDescription = null,
                                        tint = palette.secondaryText,
                                        modifier = Modifier.size(18.dp)
                                    )
                                    Text(
                                        text = group.name,
                                        fontSize = 15.sp,
                                        fontWeight = FontWeight.Medium,
                                        color = palette.primaryText,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                        modifier = Modifier.weight(1f)
                                    )
                                    Icon(
                                        imageVector = Icons.Rounded.KeyboardArrowDown,
                                        contentDescription = null,
                                        tint = palette.tertiaryText,
                                        modifier = Modifier
                                            .size(17.dp)
                                            .rotate(if (isSpaceOpen) 0f else -90f)
                                    )
                                    Box(
                                        modifier = Modifier
                                            .size(28.dp)
                                            .clip(CircleShape)
                                            .clickable {
                                                controller.startDraftConversation(group.uri)
                                                onDismissDrawer()
                                            },
                                        contentAlignment = Alignment.Center
                                    ) {
                                        Icon(
                                            imageVector = Icons.Rounded.Add,
                                            contentDescription = "在 ${group.name} 中新建任务",
                                            tint = palette.secondaryText,
                                            modifier = Modifier.size(18.dp)
                                        )
                                    }
                                }
                            }

                            if (isSpaceOpen) {
                                items(
                                    items = group.items.take(3),
                                    key = { "sp_${group.key}_${it.cascadeId}" }
                                ) { taskItem ->
                                    DrawerTaskLineItem(
                                        item = taskItem,
                                        isCurrent = taskItem.cascadeId == controller.activeCascadeId,
                                        indented = true,
                                        runningSubagentCount = controller.runningSubagentCount(taskItem.cascadeId),
                                        isUnread = controller.isSummaryUnread(taskItem),
                                        onClick = {
                                            controller.selectConversation(taskItem.cascadeId)
                                            onDismissDrawer()
                                        }
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }

        // 4. 抽屉底部极简操作行
        HorizontalDivider(thickness = 0.5.dp, color = palette.divider)
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 14.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween
        ) {
            Row(
                modifier = Modifier
                    .clip(RoundedCornerShape(10.dp))
                    .clickable {
                        onDismissDrawer()
                        onOpenSettings()
                    }
                    .padding(horizontal = 10.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                Icon(
                    imageVector = Icons.Rounded.Tune,
                    contentDescription = null,
                    tint = palette.secondaryText,
                    modifier = Modifier.size(16.dp)
                )
                Text(
                    text = "节点与设置",
                    fontSize = 13.sp,
                    color = palette.secondaryText
                )
            }

            Row(
                modifier = Modifier
                    .clip(RoundedCornerShape(10.dp))
                    .clickable {
                        onDismissDrawer()
                        onSwitchToWeb()
                    }
                    .padding(horizontal = 10.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                Icon(
                    imageVector = Icons.Rounded.Language,
                    contentDescription = null,
                    tint = palette.secondaryText,
                    modifier = Modifier.size(16.dp)
                )
                Text(
                    text = "网页工作台",
                    fontSize = 13.sp,
                    color = palette.secondaryText
                )
            }
        }
    }
}

@Composable
private fun DrawerSectionHeaderRow(
    title: String,
    expanded: Boolean,
    onToggle: () -> Unit
) {
    val palette = LocalAgyPalette.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(8.dp))
            .clickable { onToggle() }
            .padding(horizontal = 10.dp, vertical = 7.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(5.dp)
    ) {
        Text(
            text = title,
            fontSize = 12.5.sp,
            fontWeight = FontWeight.Medium,
            color = palette.secondaryText
        )
        Icon(
            imageVector = Icons.Rounded.KeyboardArrowDown,
            contentDescription = null,
            tint = palette.tertiaryText,
            modifier = Modifier
                .size(15.dp)
                .rotate(if (expanded) 0f else -90f)
        )
    }
}

@Composable
private fun DrawerTaskLineItem(
    item: ConversationSummary,
    isCurrent: Boolean,
    indented: Boolean,
    runningSubagentCount: Int,
    isUnread: Boolean,
    onClick: () -> Unit
) {
    val palette = LocalAgyPalette.current
    val working = item.isWorking
    val hasWaiting = item.waitingCount > 0

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(10.dp))
            .background(if (isCurrent) palette.pillBackground else Color.Transparent)
            .clickable { onClick() }
            .padding(
                start = if (indented) 35.dp else 10.dp,
                end = 10.dp,
                top = 10.dp,
                bottom = 10.dp
            ),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Text(
            text = item.effectiveTitle.ifEmpty { "新任务" },
            fontSize = 14.5.sp,
            fontWeight = if (isCurrent) FontWeight.Medium else FontWeight.Normal,
            color = when {
                isCurrent -> palette.primaryText
                hasWaiting -> palette.secondaryText
                else -> palette.primaryText.copy(alpha = 0.92f)
            },
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f)
        )

        if (runningSubagentCount > 0) {
            Text(
                text = "$runningSubagentCount 子智能体",
                fontSize = 10.sp,
                fontWeight = FontWeight.Medium,
                color = palette.brandAccent,
                modifier = Modifier
                    .clip(CircleShape)
                    .background(palette.brandAccentSoft)
                    .padding(horizontal = 6.dp, vertical = 2.dp)
            )
        }

        when {
            working -> {
                AgentLoadingIndicator(
                    size = 15.dp,
                    color = palette.primaryText
                )
            }
            hasWaiting -> {
                Icon(
                    imageVector = Icons.Outlined.ErrorOutline,
                    contentDescription = "等待确认",
                    tint = palette.statusOrange,
                    modifier = Modifier.size(17.dp)
                )
            }
            isUnread -> {
                Box(
                    modifier = Modifier
                        .size(7.dp)
                        .clip(CircleShape)
                        .background(palette.statusGreen)
                )
            }
        }
    }
}

/**
 * WorkBuddy 图 5 同款底部「选择设备」分组弹窗
 */
@Composable
fun DevicePickerSheet(
    controller: RemoteWorkspaceController,
    onDismiss: () -> Unit
) {
    val palette = LocalAgyPalette.current

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .navigationBarsPadding()
            .padding(start = 18.dp, end = 18.dp, top = 18.dp, bottom = 22.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp)
    ) {
        // 顶部标题与右侧关闭 ×
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                text = "选择设备",
                fontSize = 17.5.sp,
                fontWeight = FontWeight.SemiBold,
                color = palette.primaryText,
                modifier = Modifier.weight(1f)
            )
            Box(
                modifier = Modifier
                    .size(32.dp)
                    .clip(CircleShape)
                    .clickable { onDismiss() },
                contentAlignment = Alignment.Center
            ) {
                Icon(
                    imageVector = Icons.Rounded.Close,
                    contentDescription = "关闭",
                    tint = palette.secondaryText,
                    modifier = Modifier.size(20.dp)
                )
            }
        }

        // 一体化圆角分组卡片列表
        if (controller.instances.isEmpty()) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(16.dp))
                    .background(palette.surfaceGroup)
                    .padding(horizontal = 16.dp, vertical = 22.dp),
                contentAlignment = Alignment.Center
            ) {
                Text(
                    text = "暂未检测到可用的 Antigravity 电脑主机",
                    fontSize = 14.sp,
                    color = palette.secondaryText
                )
            }
        } else {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(16.dp))
                    .background(palette.surfaceGroup)
            ) {
                controller.instances.forEachIndexed { idx, inst ->
                    val isSelected = inst.uuid == controller.selectedInstanceUuid
                    val online = inst.status == InstanceStatus.CONNECTED || inst.status == InstanceStatus.IDLE
                    val isCloud = inst.name.contains("云", ignoreCase = true) ||
                        inst.name.contains("cloud", ignoreCase = true)

                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable {
                                controller.selectInstance(inst.uuid)
                                onDismiss()
                            }
                            .padding(horizontal = 16.dp, vertical = 15.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        if (isCloud) {
                            Icon(
                                imageVector = Icons.Outlined.Cloud,
                                contentDescription = null,
                                tint = palette.primaryText,
                                modifier = Modifier.size(20.dp)
                            )
                        } else {
                            DeviceOutlineGlyph(color = palette.primaryText, size = 20.dp)
                        }

                        Row(
                            modifier = Modifier.weight(1f),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            Text(
                                text = inst.name,
                                fontSize = 15.5.sp,
                                fontWeight = FontWeight.Medium,
                                color = palette.primaryText,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier.weight(1f, fill = false)
                            )

                            Text(
                                text = if (online) "在线" else "离线",
                                fontSize = 11.5.sp,
                                fontWeight = FontWeight.Medium,
                                color = if (online) palette.statusGreen else palette.tertiaryText,
                                modifier = Modifier
                                    .clip(RoundedCornerShape(5.dp))
                                    .background(
                                        if (online) palette.statusGreen.copy(alpha = 0.14f) else palette.divider
                                    )
                                    .padding(horizontal = 6.dp, vertical = 2.dp)
                            )
                        }

                        if (isSelected) {
                            Icon(
                                imageVector = Icons.Rounded.Check,
                                contentDescription = "当前已选中",
                                tint = palette.statusGreen,
                                modifier = Modifier.size(19.dp)
                            )
                        }
                    }

                    if (idx < controller.instances.lastIndex) {
                        HorizontalDivider(
                            thickness = 0.5.dp,
                            color = palette.divider,
                            modifier = Modifier.padding(horizontal = 16.dp)
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun DeviceOutlineGlyph(
    color: Color,
    size: androidx.compose.ui.unit.Dp
) {
    Canvas(modifier = Modifier.size(size)) {
        val w = this.size.width
        val h = this.size.height
        val stroke = (size.toPx() * 0.085f).coerceAtLeast(1.4f)
        drawRoundRect(
            color = color,
            topLeft = Offset(w * 0.10f, h * 0.17f),
            size = Size(w * 0.80f, h * 0.54f),
            cornerRadius = CornerRadius(w * 0.14f, w * 0.14f),
            style = Stroke(width = stroke)
        )
        drawLine(
            color = color,
            start = Offset(w * 0.50f, h * 0.71f),
            end = Offset(w * 0.50f, h * 0.86f),
            strokeWidth = stroke,
            cap = StrokeCap.Round
        )
        drawLine(
            color = color,
            start = Offset(w * 0.30f, h * 0.86f),
            end = Offset(w * 0.70f, h * 0.86f),
            strokeWidth = stroke,
            cap = StrokeCap.Round
        )
    }
}
