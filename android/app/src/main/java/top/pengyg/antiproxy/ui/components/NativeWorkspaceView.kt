package top.pengyg.antiproxy.ui.components

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.BugReport
import androidx.compose.material.icons.outlined.Checklist
import androidx.compose.material.icons.outlined.Code
import androidx.compose.material.icons.outlined.Image
import androidx.compose.material.icons.outlined.Language
import androidx.compose.material.icons.outlined.Terminal
import androidx.compose.material.icons.rounded.Bolt
import androidx.compose.material.icons.rounded.Cancel
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.ChevronRight
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Computer
import androidx.compose.material.icons.rounded.Description
import androidx.compose.material.icons.rounded.Folder
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material.icons.rounded.RadioButtonUnchecked
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.RemoveCircleOutline
import androidx.compose.material.icons.rounded.SmartToy
import androidx.compose.material.icons.rounded.Terminal
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.kyant.backdrop.Backdrop
import com.kyant.backdrop.backdrops.layerBackdrop
import com.kyant.backdrop.backdrops.rememberLayerBackdrop
import com.kyant.shapes.RoundedRectangle as KyantRoundedRectangle
import kotlinx.coroutines.launch
import top.pengyg.antiproxy.protocol.AskQuestionAnswer
import top.pengyg.antiproxy.protocol.AskQuestionEntryInfo
import top.pengyg.antiproxy.protocol.BackgroundTaskInfo
import top.pengyg.antiproxy.protocol.CascadeRunStatus
import top.pengyg.antiproxy.protocol.ChecklistStatus
import top.pengyg.antiproxy.protocol.ChecklistStepItem
import top.pengyg.antiproxy.protocol.ConversationStep
import top.pengyg.antiproxy.protocol.ConversationSummary
import top.pengyg.antiproxy.protocol.CortexStepStatus
import top.pengyg.antiproxy.protocol.InteractionKind
import top.pengyg.antiproxy.protocol.PendingInteractionInfo
import top.pengyg.antiproxy.protocol.RemoteWorkspaceController
import top.pengyg.antiproxy.protocol.StepAttachmentInfo
import top.pengyg.antiproxy.protocol.StepVisualKind
import top.pengyg.antiproxy.protocol.SubagentInvocationItem
import top.pengyg.antiproxy.protocol.TaskBoundaryInfo
import top.pengyg.antiproxy.protocol.TaskBoundaryMode
import top.pengyg.antiproxy.protocol.TimelineDisplayItem
import top.pengyg.antiproxy.protocol.TimelineGrouper
import top.pengyg.antiproxy.state.AppState
import top.pengyg.antiproxy.ui.theme.LocalAgyPalette

/**
 * 手机版 CodeBuddy 极简高级原生远程工作台（轻盈任务进度带 + 高呼吸感 Markdown 正文 + 柔和用户气泡 + 低噪声过程折叠组）
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun NativeWorkspaceView(
    appState: AppState,
    controller: RemoteWorkspaceController,
    scrollSignal: Int,
    onRequestLogin: () -> Unit,
    onSwitchToWeb: () -> Unit,
    onOpenSettings: () -> Unit,
    topContentPadding: Dp = 0.dp,
    bottomContentPadding: Dp = 24.dp,
    modifier: Modifier = Modifier
) {
    val palette = LocalAgyPalette.current
    val scope = rememberCoroutineScope()
    val listState = rememberLazyListState()
    var lastTimelineSize by remember { mutableIntStateOf(0) }
    var lastUserMsgCount by remember { mutableIntStateOf(0) }

    val timelineItems = remember(controller.steps) {
        TimelineGrouper.groupSteps(controller.steps)
    }

    val isAtBottom by remember {
        derivedStateOf { !listState.canScrollForward }
    }

    LaunchedEffect(scrollSignal) {
        if (scrollSignal > 0) {
            val total = listState.layoutInfo.totalItemsCount
            if (total > 0) {
                listState.animateScrollToItem(total - 1)
            }
        }
    }

    LaunchedEffect(timelineItems.size, controller.waitingInteractions.size) {
        val cur = timelineItems.size
        val userMsgCount = timelineItems.count { it is TimelineDisplayItem.UserMessage }
        if (cur > 0 && (cur != lastTimelineSize || controller.waitingInteractions.isNotEmpty())) {
            val total = listState.layoutInfo.totalItemsCount
            val hasNewUserMsg = lastTimelineSize > 0 && userMsgCount > lastUserMsgCount
            if (total > 0 && (lastTimelineSize == 0 || isAtBottom || hasNewUserMsg)) {
                listState.animateScrollToItem(total - 1)
            }
        }
        lastTimelineSize = cur
        lastUserMsgCount = userMsgCount
    }

    Column(
        modifier = modifier
            .fillMaxSize()
            .background(palette.pageBackground)
    ) {
        when {
            controller.isAuthRequired -> {
                Column(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxWidth()
                        .padding(start = 28.dp, end = 28.dp, top = topContentPadding + 24.dp, bottom = 24.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(14.dp, Alignment.CenterVertically)
                ) {
                    Box(
                        modifier = Modifier
                            .size(56.dp)
                            .clip(RoundedCornerShape(16.dp))
                            .background(palette.brandAccentSoft),
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.Computer,
                            contentDescription = null,
                            tint = palette.brandAccent,
                            modifier = Modifier.size(28.dp)
                        )
                    }
                    Text(
                        text = "需要登录 Google 账号",
                        fontSize = 18.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = palette.primaryText
                    )
                    Text(
                        text = "原生工作台将复用应用内 Xray 代理与 Web 登录态，授权完成后自动返回。",
                        fontSize = 13.5.sp,
                        lineHeight = 20.sp,
                        textAlign = TextAlign.Center,
                        color = palette.secondaryText
                    )
                    Spacer(modifier = Modifier.height(2.dp))
                    LiquidGlassButton(
                        onClick = onRequestLogin,
                        prominent = true,
                        tintColor = palette.brandAccent,
                        height = 42.dp,
                        horizontalPadding = 24.dp
                    ) {
                        Text(
                            text = "去登录 Google 账号",
                            fontSize = 14.5.sp,
                            fontWeight = FontWeight.SemiBold
                        )
                    }
                    Text(
                        text = "配置代理节点",
                        fontSize = 13.sp,
                        color = palette.secondaryText,
                        modifier = Modifier
                            .clip(CircleShape)
                            .clickable { onOpenSettings() }
                            .padding(horizontal = 12.dp, vertical = 6.dp)
                    )
                }
            }

            controller.isConnecting && controller.instances.isEmpty() && timelineItems.isEmpty() -> {
                Column(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxWidth()
                        .padding(top = topContentPadding),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(12.dp, Alignment.CenterVertically)
                ) {
                    AgentLoadingIndicator(
                        size = 24.dp,
                        color = palette.primaryText
                    )
                    Text(
                        text = "正在连接远程电脑...",
                        fontSize = 14.sp,
                        color = palette.secondaryText
                    )
                }
            }

            controller.instances.isEmpty() && controller.selectedInstanceUuid.isEmpty() -> {
                Column(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxWidth()
                        .padding(start = 28.dp, end = 28.dp, top = topContentPadding + 28.dp, bottom = 28.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(14.dp, Alignment.CenterVertically)
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Computer,
                        contentDescription = null,
                        tint = palette.tertiaryText,
                        modifier = Modifier.size(36.dp)
                    )
                    Text(
                        text = "未检测到在线 Antigravity 主机",
                        fontSize = 16.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = palette.primaryText
                    )
                    Text(
                        text = controller.errorMessage ?: "请确认电脑端 Antigravity 已登录同一账号且开启远程控制。",
                        fontSize = 13.sp,
                        lineHeight = 19.sp,
                        textAlign = TextAlign.Center,
                        color = palette.secondaryText
                    )
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        LiquidGlassButton(
                            onClick = { scope.launch { controller.startOrRefresh() } },
                            prominent = true,
                            tintColor = palette.brandAccent,
                            height = 40.dp,
                            horizontalPadding = 20.dp
                        ) {
                            Text(
                                text = "重试连接",
                                fontSize = 14.sp,
                                fontWeight = FontWeight.SemiBold
                            )
                        }
                        LiquidGlassButton(
                            onClick = onSwitchToWeb,
                            prominent = false,
                            height = 40.dp,
                            horizontalPadding = 18.dp
                        ) {
                            Text(
                                text = "切换网页版",
                                fontSize = 14.sp,
                                fontWeight = FontWeight.Medium
                            )
                        }
                    }
                }
            }

            timelineItems.isEmpty() -> {
                if (controller.activeCascadeId.isNotEmpty() && !controller.hasReceivedStateSnapshot) {
                    Column(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxWidth()
                            .padding(start = 28.dp, end = 28.dp, top = topContentPadding + 24.dp, bottom = 24.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(12.dp, Alignment.CenterVertically)
                    ) {
                        AgentLoadingIndicator(
                            size = 24.dp,
                            color = palette.primaryText
                        )
                        Text(
                            text = if (controller.stateLoadTimedOut) {
                                "同步耗时较长，正在尝试拉取历史轨迹..."
                            } else {
                                "正在同步对话记录..."
                            },
                            fontSize = 14.sp,
                            textAlign = TextAlign.Center,
                            color = palette.secondaryText
                        )
                        if (controller.stateLoadTimedOut || controller.errorMessage != null) {
                            Row(
                                modifier = Modifier
                                    .clip(CircleShape)
                                    .background(palette.brandAccentSoft)
                                    .clickable { controller.reloadActiveConversation() }
                                    .padding(horizontal = 16.dp, vertical = 8.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(6.dp)
                            ) {
                                Icon(
                                    imageVector = Icons.Rounded.Refresh,
                                    contentDescription = null,
                                    tint = palette.brandAccent,
                                    modifier = Modifier.size(15.dp)
                                )
                                Text(
                                    text = "重新加载",
                                    fontSize = 13.sp,
                                    fontWeight = FontWeight.Medium,
                                    color = palette.brandAccent
                                )
                            }
                        }
                    }
                } else {
                    val activeSpaceLabel = controller.activeWorkspaceUri
                        .trimEnd('/', '\\')
                        .substringAfterLast('/')
                        .substringAfterLast('\\')
                    val quickPrompts = listOf(
                        Triple(Icons.Outlined.Code, "分析当前项目结构与核心模块", "请帮我梳理当前工作区的项目结构与核心模块职责。"),
                        Triple(Icons.Outlined.BugReport, "排查最近一次构建或运行报错", "请检查最近的构建或运行日志，定位报错原因并给出修复方案。"),
                        Triple(Icons.Outlined.Checklist, "审查当前未提交的代码改动", "请检查当前仓库中尚未提交的代码改动，评估风险并指出潜在问题。"),
                        Triple(Icons.Outlined.Terminal, "检查服务状态与网络连通性", "请帮我检查当前环境的服务运行状态及网络端口连通情况。")
                    )

                    Column(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxWidth()
                            .padding(start = 24.dp, end = 24.dp, top = topContentPadding),
                        verticalArrangement = Arrangement.Center,
                        horizontalAlignment = Alignment.Start
                    ) {
                        if (activeSpaceLabel.isNotEmpty()) {
                            Row(
                                modifier = Modifier
                                    .padding(bottom = 12.dp)
                                    .clip(CircleShape)
                                    .background(palette.pillBackground)
                                    .padding(horizontal = 10.dp, vertical = 5.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(5.dp)
                            ) {
                                Icon(
                                    imageVector = Icons.Rounded.Folder,
                                    contentDescription = null,
                                    tint = palette.secondaryText,
                                    modifier = Modifier.size(13.dp)
                                )
                                Text(
                                    text = activeSpaceLabel,
                                    fontSize = 12.sp,
                                    color = palette.secondaryText
                                )
                            }
                        }

                        Text(
                            text = "今天想做点什么？",
                            fontSize = 26.sp,
                            fontWeight = FontWeight.Bold,
                            color = palette.primaryText,
                            modifier = Modifier.padding(bottom = 22.dp)
                        )

                        Column(
                            verticalArrangement = Arrangement.spacedBy(12.dp),
                            horizontalAlignment = Alignment.Start
                        ) {
                            quickPrompts.forEach { (icon, title, promptBody) ->
                                Row(
                                    modifier = Modifier
                                        .clip(RoundedCornerShape(22.dp))
                                        .background(palette.pillBackground)
                                        .clickable {
                                            scope.launch { controller.sendMessage(promptBody) }
                                        }
                                        .padding(horizontal = 15.dp, vertical = 11.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(9.dp)
                                ) {
                                    Icon(
                                        imageVector = icon,
                                        contentDescription = null,
                                        tint = palette.secondaryText,
                                        modifier = Modifier.size(17.dp)
                                    )
                                    Text(
                                        text = title,
                                        fontSize = 14.sp,
                                        color = palette.primaryText.copy(alpha = 0.92f),
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis
                                    )
                                }
                            }
                        }
                        Spacer(modifier = Modifier.height(bottomContentPadding))
                    }
                }
            }

            else -> {
                val activeSubagents = controller.activeConversationSubagents()
                val executionRetryText = controller.executionStatus?.let { es ->
                    when {
                        es.modelAttempt > 0 -> "模型重试 ${es.modelAttempt}/${maxOf(es.modelAttempt, es.modelMaxAttempts)}"
                        es.initialization.isNotEmpty() -> es.initialization
                        else -> ""
                    }
                }.orEmpty()
                val bannerVisible = shouldShowTaskProgressBanner(
                    checklist = controller.activeChecklist,
                    focusText = controller.activeFocusText,
                    taskBoundary = controller.latestTaskBoundary,
                    backgroundTasks = controller.backgroundTasks,
                    subagents = activeSubagents,
                    isRunning = controller.isRunning(),
                    executionRetryText = executionRetryText
                )
                val listTopInset = topContentPadding + if (bannerVisible) 52.dp else 8.dp
                val listBackdrop = rememberLayerBackdrop {
                    drawRect(palette.pageBackground)
                    drawContent()
                }

                // 主对话流内容区（底层列表铺满全屏提供真实采样，顶栏/进度带/悬浮回到底部按钮均为同级前景）
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxWidth()
                ) {
                    LazyColumn(
                        state = listState,
                        modifier = Modifier
                            .fillMaxSize()
                            .layerBackdrop(listBackdrop),
                        contentPadding = PaddingValues(
                            start = 16.dp,
                            end = 16.dp,
                            top = listTopInset,
                            bottom = bottomContentPadding + 14.dp
                        ),
                        verticalArrangement = Arrangement.spacedBy(16.dp)
                    ) {
                        if (controller.pageStartIndex > 0) {
                            item(key = "__load_older__") {
                                Box(
                                    modifier = Modifier.fillMaxWidth(),
                                    contentAlignment = Alignment.Center
                                ) {
                                    LiquidGlassButton(
                                        onClick = { scope.launch { controller.loadOlderSteps() } },
                                        prominent = false,
                                        height = 34.dp,
                                        enabled = !controller.isLoadingOlder,
                                        horizontalPadding = 14.dp
                                    ) {
                                        if (controller.isLoadingOlder) {
                                            AgentLoadingIndicator(
                                                size = 14.dp,
                                                color = palette.primaryText
                                            )
                                        }
                                        Text(
                                            text = if (controller.isLoadingOlder) {
                                                "正在加载历史步骤..."
                                            } else {
                                                "加载更早消息 · 还有 ${controller.pageStartIndex} 步"
                                            },
                                            fontSize = 12.sp,
                                            color = palette.secondaryText
                                        )
                                    }
                                }
                            }
                        }

                        items(
                            items = timelineItems,
                            key = { it.itemKey }
                        ) { item ->
                            TimelineDisplayRow(
                                item = item,
                                controller = controller,
                                subagentSummaries = activeSubagents,
                                isSubagentInspector = false,
                                onFeedback = { appState.showToast(it) },
                                onOpenFile = { rawUrl -> controller.openFilePreview(rawUrl, pushHistory = false) },
                                onOpenDiff = { idx -> scope.launch { controller.openTurnDiff(idx) } }
                            )
                        }

                        val timelineSubIds = timelineItems
                            .filterIsInstance<TimelineDisplayItem.SubagentCard>()
                            .flatMap { it.calls }
                            .map { it.conversationId }
                            .filter { it.isNotEmpty() }
                            .toSet()
                        val unlinkedRunningSubagents = activeSubagents.filter {
                            it.isWorking && !timelineSubIds.contains(it.cascadeId)
                        }
                        if (unlinkedRunningSubagents.isNotEmpty()) {
                            item(key = "__active_subagents_live__") {
                                ActiveSubagentsLiveCard(
                                    subagents = unlinkedRunningSubagents,
                                    resolveModelBadge = { sum -> controller.resolveSubagentModelBadge(sum) },
                                    onOpenSubagent = { sum ->
                                        controller.openSubagentInspector(
                                            childCascadeId = sum.cascadeId,
                                            fallbackTitle = sum.subagentDisplayName
                                        )
                                    }
                                )
                            }
                        }
                    }

                    // 悬浮于列表之上、紧贴悬浮顶栏正下方的轻盈任务进度带
                    Column(
                        modifier = Modifier
                            .align(Alignment.TopCenter)
                            .fillMaxWidth()
                            .padding(top = topContentPadding)
                    ) {
                        TaskProgressBanner(
                            checklist = controller.activeChecklist,
                            focusText = controller.activeFocusText,
                            taskBoundary = controller.latestTaskBoundary,
                            backgroundTasks = controller.backgroundTasks,
                            subagents = activeSubagents,
                            isRunning = controller.isRunning(),
                            executionRetryText = executionRetryText,
                            glassBackdrop = listBackdrop,
                            onOpenSubagent = { subSum ->
                                controller.openSubagentInspector(
                                    childCascadeId = subSum.cascadeId,
                                    fallbackTitle = subSum.subagentDisplayName
                                )
                            }
                        )
                    }

                    // 底部居中悬浮「回到底部」真实液态玻璃圆形按钮（实时折射背后正文与代码块）
                    if (!isAtBottom) {
                        LiquidGlassIconButton(
                            size = 38.dp,
                            backdrop = listBackdrop,
                            onClick = {
                                scope.launch {
                                    val total = listState.layoutInfo.totalItemsCount
                                    if (total > 0) {
                                        listState.animateScrollToItem(total - 1)
                                    }
                                }
                            },
                            modifier = Modifier
                                .align(Alignment.BottomCenter)
                                .padding(bottom = bottomContentPadding + 8.dp)
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.KeyboardArrowDown,
                                contentDescription = "跳到底部",
                                tint = palette.primaryText.copy(alpha = 0.88f),
                                modifier = Modifier.size(20.dp)
                            )
                        }
                    }
                }
            }
        }
    }

    // 代码 Diff 抽屉
    if (controller.showDiffSheet) {
        val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
        ModalBottomSheet(
            onDismissRequest = { controller.closeTurnDiff() },
            sheetState = sheetState,
            containerColor = palette.sheetBackground,
            dragHandle = null
        ) {
            TurnDiffSheet(
                controller = controller,
                onDismiss = { controller.closeTurnDiff() }
            )
        }
    }

    // 子智能体实时轨迹检视抽屉
    if (controller.showSubagentSheet) {
        val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
        ModalBottomSheet(
            onDismissRequest = { controller.closeSubagentInspector() },
            sheetState = sheetState,
            containerColor = palette.sheetBackground,
            dragHandle = null
        ) {
            SubagentInspectorSheet(
                controller = controller,
                onFeedback = { appState.showToast(it) },
                onOpenFile = { rawUrl -> controller.openFilePreview(rawUrl, pushHistory = false) },
                onOpenDiff = { idx -> scope.launch { controller.openTurnDiff(idx) } },
                onDismiss = { controller.closeSubagentInspector() }
            )
        }
    }

    // 内置远端文件预览弹窗（点击正文链接、附件或编辑路径打开）
    if (controller.filePreviewState.isVisible) {
        RemoteFilePreviewDialog(
            state = controller.filePreviewState,
            onFeedback = { appState.showToast(it) },
            onOpenNestedFile = { rawUrl -> controller.openFilePreview(rawUrl, pushHistory = true) },
            onBack = { controller.navigateBackFilePreview() },
            onRetry = { controller.retryFilePreview() },
            onDismiss = { controller.closeFilePreview() }
        )
    }

    // 撤回 / 编辑已发消息确认弹窗
    if (controller.revertConfirmState.isVisible) {
        val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
        ModalBottomSheet(
            onDismissRequest = { controller.dismissRevertConfirm() },
            sheetState = sheetState,
            containerColor = palette.sheetBackground,
            shape = RoundedCornerShape(topStart = 24.dp, topEnd = 24.dp),
            dragHandle = null
        ) {
            RevertConfirmSheet(
                state = controller.revertConfirmState,
                onToggleConversationOnly = { controller.toggleRevertConversationOnly(it) },
                onConfirm = { scope.launch { controller.confirmRevertOrEdit() } },
                onDismiss = { controller.dismissRevertConfirm() }
            )
        }
    }
}

@Composable
private fun TimelineDisplayRow(
    item: TimelineDisplayItem,
    controller: RemoteWorkspaceController,
    subagentSummaries: List<ConversationSummary>,
    isSubagentInspector: Boolean,
    onFeedback: (String) -> Unit,
    onOpenFile: (String) -> Unit,
    onOpenDiff: (Int) -> Unit
) {
    val scope = rememberCoroutineScope()
    when (item) {
        is TimelineDisplayItem.UserMessage -> UserMessageBubble(
            step = item.step,
            controller = controller,
            allowMessageActions = !isSubagentInspector,
            onOpenFile = onOpenFile,
            onFeedback = onFeedback
        )
        is TimelineDisplayItem.ProcessGroup -> ProcessGroupCard(
            group = item,
            onFeedback = onFeedback,
            onOpenFile = onOpenFile,
            onOpenDiff = onOpenDiff
        )
        is TimelineDisplayItem.TaskBoundaryCard -> TaskBoundaryStepCard(
            info = item.info,
            onOpenFile = onOpenFile,
            onFeedback = onFeedback
        )
        is TimelineDisplayItem.SubagentCard -> SubagentCallCard(
            calls = item.calls,
            subagentSummaries = subagentSummaries,
            resolveModelBadge = { sum, call ->
                controller.resolveSubagentModelBadge(sum, null, call.modelOption)
            },
            onOpenSubagent = { cid, role, modelHint ->
                controller.openSubagentInspector(cid, role, modelHint)
            }
        )
        is TimelineDisplayItem.AssistantReply -> AssistantReplyCard(
            step = item.step,
            onOpenFile = onOpenFile,
            onFeedback = onFeedback
        )
        is TimelineDisplayItem.AskQuestionCard -> AskQuestionInteractiveCard(
            step = item.step,
            questions = item.questions,
            onSubmit = { answers, cancelled ->
                if (!isSubagentInspector) {
                    scope.launch {
                        controller.respondAskQuestion(
                            stepIndex = item.step.stepIndex,
                            questions = item.questions,
                            answers = answers,
                            cancelled = cancelled
                        )
                    }
                }
            }
        )
        is TimelineDisplayItem.ApprovalCard -> PendingApprovalCard(
            interaction = item.interaction,
            onRespond = { allow ->
                scope.launch {
                    if (isSubagentInspector) {
                        controller.respondSubagentInteraction(item.interaction, allow)
                    } else {
                        controller.respondInteraction(item.interaction, allow)
                    }
                }
            }
        )
    }
}

private fun shouldShowTaskProgressBanner(
    checklist: List<ChecklistStepItem>,
    focusText: String,
    taskBoundary: TaskBoundaryInfo?,
    backgroundTasks: List<BackgroundTaskInfo>,
    subagents: List<ConversationSummary>,
    isRunning: Boolean,
    executionRetryText: String
): Boolean {
    val hasChecklist = checklist.isNotEmpty()
    val doneCount = checklist.count { it.status == ChecklistStatus.DONE }
    val hasPendingChecklist = hasChecklist && doneCount < checklist.size
    val hasBg = backgroundTasks.isNotEmpty()
    val hasRunningSubagents = subagents.any { it.isWorking }
    if (!isRunning && !hasPendingChecklist && !hasBg && !hasRunningSubagents && executionRetryText.isEmpty()) {
        return false
    }
    val hasBoundary = taskBoundary != null && (taskBoundary.taskName.isNotEmpty() || taskBoundary.taskStatus.isNotEmpty())
    val hasFocus = focusText.isNotEmpty() && isRunning
    return hasChecklist || hasBoundary || hasFocus || hasBg || subagents.isNotEmpty() || executionRetryText.isNotEmpty()
}

@Composable
private fun TaskProgressBanner(
    checklist: List<ChecklistStepItem>,
    focusText: String,
    taskBoundary: TaskBoundaryInfo?,
    backgroundTasks: List<BackgroundTaskInfo>,
    subagents: List<ConversationSummary>,
    isRunning: Boolean,
    executionRetryText: String,
    glassBackdrop: Backdrop? = null,
    onOpenSubagent: (ConversationSummary) -> Unit
) {
    val palette = LocalAgyPalette.current
    val hasChecklist = checklist.isNotEmpty()
    val doneCount = checklist.count { it.status == ChecklistStatus.DONE }
    val totalCount = checklist.size
    val hasPendingChecklist = hasChecklist && doneCount < totalCount
    val hasBg = backgroundTasks.isNotEmpty()
    val hasRunningSubagents = subagents.any { it.isWorking }
    val hasSubagents = subagents.isNotEmpty()

    // 任务已完结且无后台任务、子智能体运行或重试状态时自动隐去，不留常驻横条占用正文空间
    if (!isRunning && !hasPendingChecklist && !hasBg && !hasRunningSubagents && executionRetryText.isEmpty()) {
        return
    }

    val hasBoundary = taskBoundary != null && (taskBoundary.taskName.isNotEmpty() || taskBoundary.taskStatus.isNotEmpty())
    val hasFocus = focusText.isNotEmpty() && isRunning
    if (!hasChecklist && !hasBoundary && !hasFocus && !hasBg && !hasSubagents && executionRetryText.isEmpty()) {
        return
    }

    var expanded by remember { mutableStateOf(false) }

    val activeItem = checklist.firstOrNull { it.status == ChecklistStatus.IN_PROGRESS }
    val progress = if (totalCount > 0) doneCount.toFloat() / totalCount.toFloat() else 0f
    val showThinProgress = isRunning || hasRunningSubagents || (totalCount > 0 && doneCount < totalCount)

    val modeBadge = when (taskBoundary?.mode) {
        TaskBoundaryMode.PLANNING -> "规划"
        TaskBoundaryMode.EXECUTION -> "执行"
        TaskBoundaryMode.VERIFICATION -> "验证"
        else -> ""
    }

    val headline = when {
        executionRetryText.isNotEmpty() -> executionRetryText
        activeItem != null -> activeItem.title
        focusText.isNotEmpty() -> focusText
        taskBoundary != null && taskBoundary.taskName.isNotEmpty() -> taskBoundary.taskName
        hasChecklist -> "已完成全部检查项"
        hasRunningSubagents -> "子智能体正在协作：${subagents.first { it.isWorking }.subagentDisplayName}"
        else -> backgroundTasks.firstOrNull()?.toolSummary.orEmpty().ifEmpty { "后台任务运行中" }
    }

    val canExpand = hasChecklist || hasBoundary || hasBg || hasSubagents
    val bannerShape = KyantRoundedRectangle(18.dp)
    val bannerGlassTint = if (palette.isDark) {
        Color(0xFF1A1C22).copy(alpha = 0.88f)
    } else {
        Color(0xFFF8F9FC).copy(alpha = 0.90f)
    }

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 14.dp, vertical = 4.dp)
            .applyLiquidGlassSurface(
                shape = { bannerShape },
                backdrop = glassBackdrop,
                tintColor = bannerGlassTint,
                blurRadius = 16.dp,
                refractionHeight = 6.dp,
                refractionAmount = 10.dp,
                shadowRadius = 10.dp
            )
            .clip(bannerShape)
            .clickable(enabled = canExpand) { expanded = !expanded }
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 8.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(7.dp)
            ) {
                if (isRunning || hasRunningSubagents || activeItem != null) {
                    AgentLoadingIndicator(
                        size = 15.dp,
                        color = palette.primaryText
                    )
                } else if (hasChecklist && doneCount == totalCount) {
                    Icon(
                        imageVector = Icons.Rounded.CheckCircle,
                        contentDescription = null,
                        tint = palette.statusGreen,
                        modifier = Modifier.size(14.dp)
                    )
                }

                if (modeBadge.isNotEmpty()) {
                    Text(
                        text = modeBadge,
                        fontSize = 10.5.sp,
                        fontWeight = FontWeight.Medium,
                        color = palette.brandAccent,
                        modifier = Modifier
                            .clip(CircleShape)
                            .background(palette.brandAccentSoft)
                            .padding(horizontal = 6.dp, vertical = 1.5.dp)
                    )
                }

                Text(
                    text = headline,
                    fontSize = 12.5.sp,
                    fontWeight = FontWeight.Medium,
                    color = palette.secondaryText,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f)
                )

                if (totalCount > 0) {
                    Text(
                        text = "$doneCount/$totalCount",
                        fontSize = 11.sp,
                        fontWeight = FontWeight.Medium,
                        fontFamily = FontFamily.Monospace,
                        color = palette.tertiaryText,
                        style = TextStyle(fontFeatureSettings = "tnum")
                    )
                }

                if (hasSubagents) {
                    Text(
                        text = "${subagents.size} 子智能体",
                        fontSize = 10.5.sp,
                        fontWeight = FontWeight.Medium,
                        color = if (hasRunningSubagents) palette.brandAccent else palette.secondaryText,
                        modifier = Modifier
                            .clip(CircleShape)
                            .background(if (hasRunningSubagents) palette.brandAccentSoft else palette.pillBackground)
                            .padding(horizontal = 6.dp, vertical = 1.5.dp)
                    )
                }

                if (hasBg) {
                    Text(
                        text = "${backgroundTasks.size}后台",
                        fontSize = 10.5.sp,
                        color = palette.statusOrange,
                        modifier = Modifier
                            .clip(CircleShape)
                            .background(palette.statusOrange.copy(alpha = 0.14f))
                            .padding(horizontal = 6.dp, vertical = 1.5.dp)
                    )
                }

                if (canExpand) {
                    Icon(
                        imageVector = Icons.Rounded.KeyboardArrowDown,
                        contentDescription = null,
                        tint = palette.tertiaryText,
                        modifier = Modifier
                            .size(15.dp)
                            .rotate(if (expanded) 180f else 0f)
                    )
                }
            }

            AnimatedVisibility(visible = expanded) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(top = 4.dp, bottom = 4.dp),
                    verticalArrangement = Arrangement.spacedBy(7.dp)
                ) {
                    if (checklist.isNotEmpty()) {
                        checklist.forEach { item ->
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                when (item.status) {
                                    ChecklistStatus.DONE -> Icon(
                                        imageVector = Icons.Rounded.CheckCircle,
                                        contentDescription = null,
                                        tint = palette.statusGreen,
                                        modifier = Modifier.size(14.dp)
                                    )
                                    ChecklistStatus.IN_PROGRESS -> AgentLoadingIndicator(
                                        size = 14.dp,
                                        color = palette.primaryText
                                    )
                                    ChecklistStatus.FAILED -> Icon(
                                        imageVector = Icons.Rounded.Cancel,
                                        contentDescription = null,
                                        tint = palette.statusRed,
                                        modifier = Modifier.size(14.dp)
                                    )
                                    ChecklistStatus.SKIPPED -> Icon(
                                        imageVector = Icons.Rounded.RemoveCircleOutline,
                                        contentDescription = null,
                                        tint = palette.tertiaryText,
                                        modifier = Modifier.size(14.dp)
                                    )
                                    ChecklistStatus.PENDING -> Icon(
                                        imageVector = Icons.Rounded.RadioButtonUnchecked,
                                        contentDescription = null,
                                        tint = palette.tertiaryText,
                                        modifier = Modifier.size(14.dp)
                                    )
                                }
                                Text(
                                    text = item.title,
                                    fontSize = 12.5.sp,
                                    fontWeight = if (item.status == ChecklistStatus.IN_PROGRESS) FontWeight.Medium else FontWeight.Normal,
                                    color = if (item.status == ChecklistStatus.DONE || item.status == ChecklistStatus.SKIPPED) {
                                        palette.secondaryText
                                    } else {
                                        palette.primaryText
                                    },
                                    modifier = Modifier.weight(1f)
                                )
                            }
                        }
                    }

                    if (taskBoundary != null && taskBoundary.taskStatus.isNotEmpty()) {
                        Text(
                            text = "阶段状态：${taskBoundary.taskStatus}",
                            fontSize = 11.5.sp,
                            color = palette.secondaryText
                        )
                    }

                    if (hasSubagents) {
                        HorizontalDivider(thickness = 0.5.dp, color = palette.divider)
                        subagents.forEach { sub ->
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clip(RoundedCornerShape(8.dp))
                                    .clickable { onOpenSubagent(sub) }
                                    .padding(vertical = 4.dp, horizontal = 2.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(7.dp)
                            ) {
                                if (sub.isWorking) {
                                    AgentLoadingIndicator(
                                        size = 14.dp,
                                        color = palette.primaryText
                                    )
                                } else {
                                    Icon(
                                        imageVector = Icons.Rounded.SmartToy,
                                        contentDescription = null,
                                        tint = palette.secondaryText,
                                        modifier = Modifier.size(14.dp)
                                    )
                                }
                                Text(
                                    text = sub.subagentDisplayName,
                                    fontSize = 12.sp,
                                    fontWeight = FontWeight.Medium,
                                    color = palette.primaryText,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier.weight(1f)
                                )
                                if (sub.stepCount > 0) {
                                    Text(
                                        text = "${sub.stepCount} 步",
                                        fontSize = 11.sp,
                                        color = palette.tertiaryText
                                    )
                                }
                                Icon(
                                    imageVector = Icons.Rounded.ChevronRight,
                                    contentDescription = "查看子智能体详情",
                                    tint = palette.tertiaryText,
                                    modifier = Modifier.size(15.dp)
                                )
                            }
                        }
                    }

                    if (backgroundTasks.isNotEmpty()) {
                        HorizontalDivider(thickness = 0.5.dp, color = palette.divider)
                        backgroundTasks.forEach { bg ->
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(6.dp)
                            ) {
                                Icon(
                                    imageVector = Icons.Rounded.Terminal,
                                    contentDescription = null,
                                    tint = palette.statusOrange,
                                    modifier = Modifier.size(13.dp)
                                )
                                Text(
                                    text = bg.toolSummary.ifEmpty { bg.description }.ifEmpty { bg.toolName },
                                    fontSize = 11.5.sp,
                                    color = palette.secondaryText,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier.weight(1f)
                                )
                            }
                        }
                    }
                }
            }
        }

        if (showThinProgress) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(2.dp)
                    .background(palette.divider)
            ) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth(progress.coerceIn(0.06f, 1f))
                        .height(2.dp)
                        .background(palette.brandAccent)
                )
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class, ExperimentalFoundationApi::class, ExperimentalMaterial3Api::class)
@Composable
private fun UserMessageBubble(
    step: ConversationStep,
    controller: RemoteWorkspaceController,
    allowMessageActions: Boolean = true,
    onOpenFile: (String) -> Unit,
    onFeedback: (String) -> Unit
) {
    val palette = LocalAgyPalette.current
    val shape = RoundedCornerShape(18.dp)
    var viewerImageIndex by remember { mutableStateOf<Int?>(null) }
    var showActionsSheet by remember { mutableStateOf(false) }

    val hasStructuredAtts = step.attachments.isNotEmpty()
    val isPurePlaceholderText = hasStructuredAtts &&
        step.userText.startsWith("[发送了 ") &&
        step.userText.endsWith(" 个附件]")
    val displayUserText = if (isPurePlaceholderText) "" else step.userText
    val imageAtts = remember(step.attachments) { step.attachments.filter { it.isImage } }
    val nonImageAtts = remember(step.attachments) { step.attachments.filterNot { it.isImage } }
    val cacheVer = controller.attachmentCacheVersion
    val canInvokeActions = allowMessageActions && !step.isOptimistic

    Column(
        modifier = Modifier.fillMaxWidth(),
        horizontalAlignment = Alignment.End,
        verticalArrangement = Arrangement.spacedBy(4.dp)
    ) {
        Column(
            modifier = Modifier
                .widthIn(max = 306.dp)
                .clip(shape)
                .background(palette.userBubbleBg)
                .then(
                    if (canInvokeActions) {
                        Modifier.combinedClickable(
                            onClick = { showActionsSheet = true },
                            onLongClick = { showActionsSheet = true }
                        )
                    } else {
                        Modifier
                    }
                )
                .padding(horizontal = 14.dp, vertical = 11.dp),
            horizontalAlignment = Alignment.Start,
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            if (hasStructuredAtts) {
                if (imageAtts.isNotEmpty()) {
                    val isSingleImg = imageAtts.size == 1
                    FlowRow(
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        imageAtts.forEachIndexed { idx, att ->
                            val cachedRaw = remember(att.uri, cacheVer) {
                                if (att.uri.isNotEmpty()) controller.getCachedAttachmentBytes(att.uri) else null
                            }
                            var isAutoLoading by remember(att.uri) { mutableStateOf(false) }

                            LaunchedEffect(att.uri) {
                                if (att.thumbnailDataURL.isEmpty() &&
                                    att.uri.isNotEmpty() &&
                                    controller.getCachedAttachmentBytes(att.uri) == null
                                ) {
                                    isAutoLoading = true
                                    controller.loadRemoteAttachmentBytes(att.uri, userInitiated = false)
                                    isAutoLoading = false
                                }
                            }

                            val bmp = remember(cachedRaw, att.thumbnailDataURL) {
                                decodeSampledImageBitmap(cachedRaw, 420)
                                    ?: decodeSampledImageFromDataUrl(att.thumbnailDataURL, 420)
                            }
                            if (bmp != null) {
                                Image(
                                    bitmap = bmp,
                                    contentDescription = att.displayName,
                                    contentScale = ContentScale.Crop,
                                    modifier = Modifier
                                        .then(
                                            if (isSingleImg) {
                                                Modifier
                                                    .widthIn(min = 128.dp, max = 232.dp)
                                                    .heightIn(min = 100.dp, max = 184.dp)
                                            } else {
                                                Modifier.size(88.dp)
                                            }
                                        )
                                        .clip(RoundedCornerShape(12.dp))
                                        .border(0.5.dp, palette.border, RoundedCornerShape(12.dp))
                                        .clickable { viewerImageIndex = idx }
                                )
                            } else {
                                Row(
                                    modifier = Modifier
                                        .clip(RoundedCornerShape(10.dp))
                                        .background(palette.pageBackground.copy(alpha = 0.68f))
                                        .border(0.5.dp, palette.border, RoundedCornerShape(10.dp))
                                        .clickable { viewerImageIndex = idx }
                                        .padding(horizontal = 10.dp, vertical = 7.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                                ) {
                                    if (isAutoLoading) {
                                        AgentLoadingIndicator(
                                            size = 14.dp,
                                            color = palette.primaryText
                                        )
                                    } else {
                                        Icon(
                                            imageVector = Icons.Outlined.Image,
                                            contentDescription = null,
                                            tint = palette.brandAccent,
                                            modifier = Modifier.size(16.dp)
                                        )
                                    }
                                    Text(
                                        text = att.displayName.ifEmpty { "查看图片" },
                                        fontSize = 12.5.sp,
                                        color = palette.primaryText,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                        modifier = Modifier.widthIn(max = 196.dp)
                                    )
                                }
                            }
                        }
                    }
                }

                if (nonImageAtts.isNotEmpty()) {
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        nonImageAtts.forEach { att ->
                            if (att.isAudio) {
                                Row(
                                    modifier = Modifier
                                        .clip(RoundedCornerShape(10.dp))
                                        .background(palette.pageBackground.copy(alpha = 0.65f))
                                        .padding(horizontal = 10.dp, vertical = 7.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(7.dp)
                                ) {
                                    Icon(
                                        imageVector = Icons.Rounded.GraphicEq,
                                        contentDescription = null,
                                        tint = palette.brandAccent,
                                        modifier = Modifier.size(16.dp)
                                    )
                                    Text(
                                        text = if (att.durationSec > 0) "语音消息 ${att.durationSec}\"" else att.displayName.ifEmpty { "语音消息" },
                                        fontSize = 13.sp,
                                        fontWeight = FontWeight.Medium,
                                        color = palette.primaryText,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis
                                    )
                                }
                            } else {
                                val canOpen = att.uri.isNotEmpty()
                                Row(
                                    modifier = Modifier
                                        .clip(RoundedCornerShape(10.dp))
                                        .background(palette.pageBackground.copy(alpha = 0.68f))
                                        .border(0.5.dp, palette.border, RoundedCornerShape(10.dp))
                                        .clickable(enabled = canOpen) { onOpenFile(att.uri) }
                                        .padding(horizontal = 10.dp, vertical = 7.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(7.dp)
                                ) {
                                    Icon(
                                        imageVector = Icons.Rounded.Description,
                                        contentDescription = null,
                                        tint = palette.brandAccent,
                                        modifier = Modifier.size(16.dp)
                                    )
                                    Text(
                                        text = att.displayName.ifEmpty { "文件附件" },
                                        fontSize = 12.5.sp,
                                        color = palette.primaryText,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                        modifier = Modifier.widthIn(max = 200.dp)
                                    )
                                    if (canOpen) {
                                        Icon(
                                            imageVector = Icons.Rounded.ChevronRight,
                                            contentDescription = "查看附件内容",
                                            tint = palette.tertiaryText,
                                            modifier = Modifier.size(14.dp)
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            } else if (step.attachmentCount > 0) {
                Text(
                    text = "已附加 ${step.attachmentCount} 个文件",
                    fontSize = 11.5.sp,
                    color = palette.secondaryText
                )
            }

            if (displayUserText.isNotEmpty()) {
                Text(
                    text = displayUserText,
                    fontSize = 15.5.sp,
                    lineHeight = 23.sp,
                    color = palette.userBubbleText
                )
            }
        }

        if (step.isOptimistic && step.status == CortexStepStatus.PENDING) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp)
            ) {
                AgentLoadingIndicator(
                    size = 12.dp,
                    color = palette.secondaryText
                )
                Text(
                    text = "发送中...",
                    fontSize = 10.5.sp,
                    color = palette.tertiaryText
                )
            }
        }
    }

    viewerImageIndex?.let { startIdx ->
        ImageAttachmentsViewerDialog(
            attachments = imageAtts,
            initialIndex = startIdx,
            controller = controller,
            onFeedback = onFeedback,
            onDismiss = { viewerImageIndex = null }
        )
    }

    if (showActionsSheet) {
        val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
        ModalBottomSheet(
            onDismissRequest = { showActionsSheet = false },
            sheetState = sheetState,
            containerColor = palette.sheetBackground,
            shape = RoundedCornerShape(topStart = 24.dp, topEnd = 24.dp),
            dragHandle = null
        ) {
            UserMessageActionsSheet(
                step = step,
                onEditAndResend = {
                    controller.requestRevertOrEditUserStep(step, editMode = true)
                },
                onRevertHere = {
                    controller.requestRevertOrEditUserStep(step, editMode = false)
                },
                onFeedback = onFeedback,
                onDismiss = { showActionsSheet = false }
            )
        }
    }
}

@Composable
private fun ProcessGroupCard(
    group: TimelineDisplayItem.ProcessGroup,
    onFeedback: (String) -> Unit,
    onOpenFile: (String) -> Unit,
    onOpenDiff: (Int) -> Unit
) {
    val palette = LocalAgyPalette.current
    var expanded by remember(group.groupId) { mutableStateOf(group.hasError) }

    val compactLabel = when {
        group.isRunning -> group.summaryTitle
        group.hasError -> "执行遇到异常 · ${group.statsText}"
        group.steps.size > 1 -> "已完成 · ${group.steps.size} 步"
        else -> "已完成"
    }

    Column(modifier = Modifier.fillMaxWidth()) {
        // 默认去框化一行轻链接（「已完成 >」），点击才展开过程明细时间轴
        Row(
            modifier = Modifier
                .clip(RoundedCornerShape(8.dp))
                .clickable { expanded = !expanded }
                .padding(vertical = 3.dp, horizontal = 2.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(5.dp)
        ) {
            if (group.isRunning) {
                AgentLoadingIndicator(
                    size = 14.dp,
                    color = palette.primaryText
                )
            } else if (group.hasError) {
                Box(
                    modifier = Modifier
                        .size(6.dp)
                        .clip(CircleShape)
                        .background(palette.statusRed)
                )
            }
            Text(
                text = compactLabel,
                fontSize = 13.5.sp,
                color = if (group.hasError) palette.statusRed else palette.secondaryText,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f, fill = false)
            )
            Icon(
                imageVector = Icons.Rounded.ChevronRight,
                contentDescription = if (expanded) "收起过程" else "展开过程",
                tint = palette.tertiaryText,
                modifier = Modifier
                    .size(16.dp)
                    .rotate(if (expanded) 90f else 0f)
            )
        }

        AnimatedVisibility(visible = expanded) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(top = 6.dp, start = 4.dp, bottom = 4.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                group.steps.forEachIndexed { idx, step ->
                    ProcessTimelineStepRow(
                        step = step,
                        showLine = idx < group.steps.lastIndex,
                        onFeedback = onFeedback,
                        onOpenFile = onOpenFile,
                        onOpenDiff = onOpenDiff
                    )
                }
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ProcessTimelineStepRow(
    step: ConversationStep,
    showLine: Boolean,
    onFeedback: (String) -> Unit,
    onOpenFile: (String) -> Unit,
    onOpenDiff: (Int) -> Unit
) {
    val palette = LocalAgyPalette.current
    var detailExpanded by remember(step.stepIndex) {
        mutableStateOf(
            (step.exitCode != null && step.exitCode != 0) || step.status == CortexStepStatus.RUNNING
        )
    }

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .height(IntrinsicSize.Min),
        horizontalArrangement = Arrangement.spacedBy(9.dp)
    ) {
        Column(
            modifier = Modifier
                .width(12.dp)
                .fillMaxHeight(),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Spacer(modifier = Modifier.height(5.dp))
            Box(
                modifier = Modifier
                    .size(5.5.dp)
                    .clip(CircleShape)
                    .background(
                        when (step.status) {
                            CortexStepStatus.ERROR -> palette.statusRed
                            CortexStepStatus.RUNNING, CortexStepStatus.GENERATING -> palette.brandAccent
                            else -> palette.tertiaryText
                        }
                    )
            )
            if (showLine) {
                Box(
                    modifier = Modifier
                        .width(1.dp)
                        .weight(1f)
                        .padding(top = 3.dp)
                        .background(palette.divider)
                )
            }
        }

        Column(
            modifier = Modifier
                .weight(1f)
                .padding(bottom = 4.dp),
            verticalArrangement = Arrangement.spacedBy(5.dp)
        ) {
            when (step.kind) {
                StepVisualKind.RUN_COMMAND -> {
                    val cmd = step.commandLine.ifEmpty {
                        step.proposedCommandLine.ifEmpty { step.toolSummary }
                    }
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable(enabled = step.commandOutput.isNotEmpty()) {
                                detailExpanded = !detailExpanded
                            },
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        Text(
                            text = "$ $cmd",
                            fontSize = 12.sp,
                            fontFamily = FontFamily.Monospace,
                            color = palette.primaryText,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f)
                        )
                        val code = step.exitCode
                        if (code != null && step.status == CortexStepStatus.DONE) {
                            val ok = code == 0
                            Text(
                                text = if (ok) "0" else "$code",
                                fontSize = 10.sp,
                                fontFamily = FontFamily.Monospace,
                                color = if (ok) palette.statusGreen else palette.statusRed,
                                modifier = Modifier
                                    .clip(CircleShape)
                                    .background((if (ok) palette.statusGreen else palette.statusRed).copy(alpha = 0.14f))
                                    .padding(horizontal = 6.dp, vertical = 1.dp)
                            )
                        }
                    }

                    if (detailExpanded && step.commandOutput.isNotEmpty()) {
                        Box(
                            modifier = Modifier
                                .fillMaxWidth()
                                .heightIn(max = 180.dp)
                                .clip(RoundedCornerShape(8.dp))
                                .background(palette.surfaceGroup)
                                .border(0.5.dp, palette.border, RoundedCornerShape(8.dp))
                                .horizontalScroll(rememberScrollState())
                        ) {
                            SelectionContainer {
                                Text(
                                    text = step.commandOutput,
                                    fontSize = 11.sp,
                                    lineHeight = 16.sp,
                                    fontFamily = FontFamily.Monospace,
                                    color = palette.secondaryText,
                                    modifier = Modifier.padding(8.dp)
                                )
                            }
                        }
                    }
                }

                StepVisualKind.CODE_ACTION -> {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.Description,
                            contentDescription = null,
                            tint = palette.secondaryText,
                            modifier = Modifier.size(14.dp)
                        )
                        Column(
                            modifier = Modifier
                                .weight(1f)
                                .clickable(enabled = step.editTargetUri.isNotEmpty()) {
                                    onOpenFile(step.editTargetUri)
                                }
                        ) {
                            Text(
                                text = step.toolSummary.ifEmpty { step.editInstruction.ifEmpty { "代码编辑" } },
                                fontSize = 12.5.sp,
                                color = palette.primaryText,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                if (step.editAdditions > 0 || step.editDeletions > 0) {
                                    Text("+${step.editAdditions}", fontSize = 10.5.sp, color = palette.statusGreen)
                                    Text("-${step.editDeletions}", fontSize = 10.5.sp, color = palette.statusRed)
                                }
                                if (step.editTargetUri.isNotEmpty()) {
                                    Text(
                                        text = step.editTargetUri,
                                        fontSize = 10.5.sp,
                                        color = palette.tertiaryText,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis
                                    )
                                }
                            }
                        }
                        Text(
                            text = "Diff",
                            fontSize = 11.sp,
                            fontWeight = FontWeight.Medium,
                            color = palette.brandAccent,
                            modifier = Modifier
                                .clip(CircleShape)
                                .background(palette.brandAccentSoft)
                                .clickable { onOpenDiff(step.stepIndex) }
                                .padding(horizontal = 8.dp, vertical = 3.dp)
                        )
                    }
                }

                StepVisualKind.PLANNER_RESPONSE -> {
                    val hasThinking = step.thinkingText.isNotBlank()
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable(enabled = hasThinking) { detailExpanded = !detailExpanded },
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        Text(
                            text = if (step.thinkingDurationSec > 0) {
                                "模型思考 · ${step.thinkingDurationSec}s"
                            } else {
                                "模型推理调度"
                            },
                            fontSize = 12.sp,
                            color = palette.secondaryText,
                            modifier = Modifier.weight(1f)
                        )
                        if (hasThinking) {
                            Text(
                                text = if (detailExpanded) "收起" else "展开",
                                fontSize = 10.5.sp,
                                color = palette.brandAccent
                            )
                        }
                    }
                    if (step.toolCallNames.isNotEmpty()) {
                        FlowRow(
                            horizontalArrangement = Arrangement.spacedBy(5.dp),
                            verticalArrangement = Arrangement.spacedBy(4.dp)
                        ) {
                            step.toolCallNames.forEach { tName ->
                                Text(
                                    text = tName,
                                    fontSize = 10.5.sp,
                                    fontFamily = FontFamily.Monospace,
                                    color = palette.secondaryText,
                                    modifier = Modifier
                                        .clip(CircleShape)
                                        .background(palette.surfaceGroup)
                                        .padding(horizontal = 6.dp, vertical = 2.dp)
                                )
                            }
                        }
                    }
                    if (detailExpanded && hasThinking) {
                        SelectionContainer {
                            Text(
                                text = step.thinkingText,
                                fontSize = 12.sp,
                                lineHeight = 17.sp,
                                color = palette.secondaryText,
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clip(RoundedCornerShape(8.dp))
                                    .background(palette.surfaceGroup)
                                    .padding(8.dp)
                            )
                        }
                    }
                }

                else -> {
                    val hasMd = step.genericMarkdown.isNotBlank()
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable(enabled = hasMd) { detailExpanded = !detailExpanded },
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        Column(
                            modifier = Modifier
                                .weight(1f)
                                .clickable(enabled = step.editTargetUri.isNotEmpty()) {
                                    onOpenFile(step.editTargetUri)
                                }
                        ) {
                            Text(
                                text = TimelineGrouper.describeCompactStep(step),
                                fontSize = 12.sp,
                                color = palette.primaryText,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis
                            )
                            if (step.detailSubtitle.isNotEmpty()) {
                                Text(
                                    text = step.detailSubtitle,
                                    fontSize = 10.5.sp,
                                    color = palette.tertiaryText,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis
                                )
                            }
                        }
                        if (hasMd) {
                            Text(
                                text = if (detailExpanded) "收起" else "详情",
                                fontSize = 10.5.sp,
                                color = palette.brandAccent
                            )
                        }
                    }
                    if (detailExpanded && hasMd) {
                        Box(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(8.dp))
                                .background(palette.surfaceGroup)
                                .padding(8.dp)
                        ) {
                            MarkdownContent(
                                markdown = step.genericMarkdown,
                                baseFontSize = 12.5.sp,
                                baseLineHeight = 18.sp,
                                onOpenFile = onOpenFile,
                                onFeedback = onFeedback
                            )
                        }
                    }
                }
            }

            if (step.errorMessage.isNotEmpty()) {
                Text(
                    text = "异常：${step.errorMessage}",
                    fontSize = 11.5.sp,
                    color = palette.statusRed,
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(8.dp))
                        .background(palette.statusRed.copy(alpha = 0.12f))
                        .padding(8.dp)
                )
            }
        }
    }
}

@Composable
private fun TaskBoundaryStepCard(
    info: TaskBoundaryInfo,
    onOpenFile: (String) -> Unit,
    onFeedback: (String) -> Unit
) {
    val palette = LocalAgyPalette.current
    val (modeLabel, modeColor) = when (info.mode) {
        TaskBoundaryMode.PLANNING -> "规划阶段" to palette.brandAccent
        TaskBoundaryMode.EXECUTION -> "执行阶段" to palette.statusGreen
        TaskBoundaryMode.VERIFICATION -> "验证阶段" to Color(0xFF8B5CF6)
        else -> "任务阶段" to palette.secondaryText
    }
    var summaryExpanded by remember(info.taskName, info.taskStatus) { mutableStateOf(false) }
    val bodyMd = info.deltaSummary.ifEmpty { info.taskSummary }

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .height(IntrinsicSize.Min)
            .clickable(enabled = bodyMd.isNotEmpty()) { summaryExpanded = !summaryExpanded }
            .padding(vertical = 2.dp)
    ) {
        Box(
            modifier = Modifier
                .width(2.5.dp)
                .fillMaxHeight()
                .clip(CircleShape)
                .background(modeColor.copy(alpha = 0.8f))
        )
        Column(
            modifier = Modifier
                .weight(1f)
                .padding(start = 10.dp),
            verticalArrangement = Arrangement.spacedBy(4.dp)
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                Text(
                    text = modeLabel,
                    fontSize = 11.5.sp,
                    fontWeight = FontWeight.Medium,
                    color = modeColor
                )
                if (info.taskName.isNotEmpty()) {
                    Text(
                        text = info.taskName,
                        fontSize = 13.5.sp,
                        fontWeight = FontWeight.Medium,
                        color = palette.primaryText,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f, fill = false)
                    )
                }
                if (bodyMd.isNotEmpty()) {
                    Icon(
                        imageVector = Icons.Rounded.ChevronRight,
                        contentDescription = null,
                        tint = palette.tertiaryText,
                        modifier = Modifier
                            .size(15.dp)
                            .rotate(if (summaryExpanded) 90f else 0f)
                    )
                }
            }
            if (info.taskStatus.isNotEmpty()) {
                Text(
                    text = info.taskStatus,
                    fontSize = 12.5.sp,
                    color = palette.secondaryText
                )
            }
            if (bodyMd.isNotEmpty()) {
                AnimatedVisibility(visible = summaryExpanded) {
                    MarkdownContent(
                        markdown = bodyMd,
                        baseFontSize = 13.5.sp,
                        baseLineHeight = 20.sp,
                        onOpenFile = onOpenFile,
                        onFeedback = onFeedback
                    )
                }
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun AssistantReplyCard(
    step: ConversationStep,
    onOpenFile: (String) -> Unit,
    onFeedback: (String) -> Unit
) {
    val palette = LocalAgyPalette.current
    var thinkingExpanded by remember(step.stepIndex) { mutableStateOf(false) }

    Column(
        modifier = Modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        if (step.thinkingText.isNotBlank()) {
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Row(
                    modifier = Modifier
                        .clip(RoundedCornerShape(6.dp))
                        .clickable { thinkingExpanded = !thinkingExpanded }
                        .padding(vertical = 2.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Bolt,
                        contentDescription = null,
                        tint = palette.tertiaryText,
                        modifier = Modifier.size(13.dp)
                    )
                    Text(
                        text = if (step.thinkingDurationSec > 0) "已思考 ${step.thinkingDurationSec}s" else "思考过程",
                        fontSize = 13.sp,
                        color = palette.tertiaryText
                    )
                    Icon(
                        imageVector = Icons.Rounded.ChevronRight,
                        contentDescription = null,
                        tint = palette.tertiaryText,
                        modifier = Modifier
                            .size(15.dp)
                            .rotate(if (thinkingExpanded) 90f else 0f)
                    )
                }

                AnimatedVisibility(visible = thinkingExpanded) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(IntrinsicSize.Min)
                            .padding(start = 4.dp)
                    ) {
                        Box(
                            modifier = Modifier
                                .width(2.dp)
                                .fillMaxHeight()
                                .background(palette.divider)
                        )
                        SelectionContainer {
                            Text(
                                text = step.thinkingText,
                                fontSize = 12.5.sp,
                                lineHeight = 19.sp,
                                color = palette.secondaryText,
                                modifier = Modifier
                                    .weight(1f)
                                    .padding(start = 10.dp)
                            )
                        }
                    }
                }
            }
        }

        if (step.responseText.isNotBlank()) {
            MarkdownContent(
                markdown = step.responseText,
                baseFontSize = 15.5.sp,
                baseLineHeight = 25.sp,
                onOpenFile = onOpenFile,
                onFeedback = onFeedback
            )
        } else if (step.status == CortexStepStatus.GENERATING || step.status == CortexStepStatus.RUNNING) {
            Row(
                modifier = Modifier.padding(vertical = 4.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                AgentLoadingIndicator(
                    size = 16.dp,
                    color = palette.primaryText
                )
                Text(
                    text = "正在生成回复...",
                    fontSize = 13.sp,
                    color = palette.secondaryText
                )
            }
        }

        if (step.reviewFiles.isNotEmpty()) {
            FlowRow(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                step.reviewFiles.forEachIndexed { idx, file ->
                    val targetUri = step.reviewFileUris.getOrNull(idx).orEmpty().ifEmpty { file }
                    Row(
                        modifier = Modifier
                            .clip(CircleShape)
                            .background(palette.brandAccentSoft)
                            .clickable { onOpenFile(targetUri) }
                            .padding(horizontal = 9.dp, vertical = 4.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(4.dp)
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.Description,
                            contentDescription = null,
                            tint = palette.brandAccent,
                            modifier = Modifier.size(12.dp)
                        )
                        Text(
                            text = file,
                            fontSize = 11.sp,
                            fontFamily = FontFamily.Monospace,
                            color = palette.brandAccent
                        )
                    }
                }
            }
        }

        if (step.errorMessage.isNotEmpty()) {
            SelectionContainer {
                Text(
                    text = "异常：${step.errorMessage}",
                    fontSize = 12.5.sp,
                    color = palette.statusRed,
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(10.dp))
                        .background(palette.statusRed.copy(alpha = 0.1f))
                        .padding(horizontal = 12.dp, vertical = 8.dp)
                )
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun AskQuestionInteractiveCard(
    step: ConversationStep,
    questions: List<AskQuestionEntryInfo>,
    onSubmit: (List<AskQuestionAnswer>, Boolean) -> Unit
) {
    val palette = LocalAgyPalette.current
    val isWaiting = step.status == CortexStepStatus.WAITING
    val selectedMap = remember(step.stepIndex) {
        mutableStateMapOf<Int, Set<String>>().apply {
            questions.forEachIndexed { i, q -> put(i, q.selectedOptionIds.toSet()) }
        }
    }
    val writeInMap = remember(step.stepIndex) {
        mutableStateMapOf<Int, String>().apply {
            questions.forEachIndexed { i, q -> put(i, q.writeInResponse) }
        }
    }

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(14.dp))
            .background(palette.surfaceElevated)
            .border(0.8.dp, palette.brandAccent.copy(alpha = 0.35f), RoundedCornerShape(14.dp))
            .padding(14.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Box(
                modifier = Modifier
                    .size(7.dp)
                    .clip(CircleShape)
                    .background(palette.brandAccent)
            )
            Text(
                text = if (isWaiting) "等待您的选择确认" else "已提交的选择确认",
                fontSize = 13.5.sp,
                fontWeight = FontWeight.SemiBold,
                color = palette.brandAccent
            )
        }

        questions.forEachIndexed { qIdx, q ->
            val currentSel = selectedMap[qIdx] ?: emptySet()
            val currentText = writeInMap[qIdx].orEmpty()

            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(
                    text = q.question,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.Medium,
                    color = palette.primaryText
                )

                if (q.options.isNotEmpty()) {
                    FlowRow(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        q.options.forEach { opt ->
                            val picked = currentSel.contains(opt.id)
                            Row(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(10.dp))
                                    .background(if (picked) palette.brandAccent else palette.pageBackground)
                                    .border(
                                        0.6.dp,
                                        if (picked) palette.brandAccent else palette.border,
                                        RoundedCornerShape(10.dp)
                                    )
                                    .clickable(enabled = isWaiting) {
                                        val nextSet = if (q.isMultiSelect) {
                                            if (picked) currentSel - opt.id else currentSel + opt.id
                                        } else {
                                            setOf(opt.id)
                                        }
                                        selectedMap[qIdx] = nextSet
                                    }
                                    .padding(horizontal = 11.dp, vertical = 7.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(5.dp)
                            ) {
                                if (picked) {
                                    Icon(
                                        imageVector = Icons.Rounded.Check,
                                        contentDescription = null,
                                        tint = Color.White,
                                        modifier = Modifier.size(13.dp)
                                    )
                                }
                                Text(
                                    text = opt.text,
                                    fontSize = 12.5.sp,
                                    fontWeight = if (picked) FontWeight.SemiBold else FontWeight.Normal,
                                    color = if (picked) Color.White else palette.primaryText
                                )
                            }
                        }
                    }
                }

                if (isWaiting || currentText.isNotEmpty()) {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(10.dp))
                            .background(palette.pageBackground)
                            .border(0.6.dp, palette.border, RoundedCornerShape(10.dp))
                            .padding(horizontal = 10.dp, vertical = 8.dp)
                    ) {
                        if (currentText.isEmpty()) {
                            Text(
                                text = "补充说明（可选）...",
                                fontSize = 12.5.sp,
                                color = palette.tertiaryText
                            )
                        }
                        BasicTextField(
                            value = currentText,
                            onValueChange = { if (isWaiting) writeInMap[qIdx] = it },
                            enabled = isWaiting,
                            textStyle = TextStyle(fontSize = 12.5.sp, color = palette.primaryText),
                            cursorBrush = SolidColor(palette.brandAccent),
                            modifier = Modifier.fillMaxWidth()
                        )
                    }
                }
            }
        }

        if (isWaiting) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                LiquidGlassButton(
                    onClick = {
                        val skipped = questions.map { AskQuestionAnswer(skipped = true) }
                        onSubmit(skipped, true)
                    },
                    prominent = false,
                    height = 38.dp,
                    modifier = Modifier.weight(1f)
                ) {
                    Text(
                        text = "跳过",
                        fontSize = 13.5.sp,
                        fontWeight = FontWeight.Medium
                    )
                }
                LiquidGlassButton(
                    onClick = {
                        val answers = questions.indices.map { i ->
                            val sels = selectedMap[i]?.toList().orEmpty()
                            val txt = writeInMap[i].orEmpty().trim()
                            AskQuestionAnswer(selectedOptionIds = sels, writeInResponse = txt, skipped = false)
                        }
                        onSubmit(answers, false)
                    },
                    prominent = true,
                    tintColor = palette.brandAccent,
                    height = 38.dp,
                    modifier = Modifier.weight(1f)
                ) {
                    Text(
                        text = "提交回答",
                        fontSize = 13.5.sp,
                        fontWeight = FontWeight.SemiBold
                    )
                }
            }
        }
    }
}

@Composable
private fun PendingApprovalCard(
    interaction: PendingInteractionInfo,
    onRespond: (Boolean) -> Unit
) {
    val palette = LocalAgyPalette.current
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(14.dp))
            .background(palette.surfaceElevated)
            .border(0.8.dp, palette.statusOrange.copy(alpha = 0.48f), RoundedCornerShape(14.dp))
            .padding(14.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Box(
                modifier = Modifier
                    .size(7.dp)
                    .clip(CircleShape)
                    .background(palette.statusOrange)
            )
            Text(
                text = interaction.title,
                fontSize = 14.sp,
                fontWeight = FontWeight.SemiBold,
                color = palette.statusOrange,
                modifier = Modifier.weight(1f)
            )
        }

        if (interaction.detail.isNotEmpty()) {
            val isMono = interaction.proposedCommand.isNotEmpty() || interaction.targetPath.isNotEmpty()
            SelectionContainer {
                Text(
                    text = interaction.detail,
                    fontSize = 12.5.sp,
                    fontFamily = if (isMono) FontFamily.Monospace else FontFamily.Default,
                    color = palette.primaryText,
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(10.dp))
                        .background(palette.pageBackground)
                        .border(0.5.dp, palette.border, RoundedCornerShape(10.dp))
                        .padding(10.dp)
                )
            }
        }

        if (interaction.kind == InteractionKind.OTHER) {
            Text(
                text = "提示：若需要选择特殊参数，可点右上角更多菜单切换网页工作台确认",
                fontSize = 11.5.sp,
                color = palette.secondaryText
            )
        }

        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            LiquidGlassButton(
                onClick = { onRespond(false) },
                prominent = false,
                height = 38.dp,
                modifier = Modifier.weight(1f)
            ) {
                Text(
                    text = "拒绝",
                    fontSize = 14.sp,
                    fontWeight = FontWeight.Medium
                )
            }
            LiquidGlassButton(
                onClick = { onRespond(true) },
                prominent = true,
                tintColor = palette.brandAccent,
                height = 38.dp,
                modifier = Modifier.weight(1f)
            ) {
                Text(
                    text = "允许执行",
                    fontSize = 14.sp,
                    fontWeight = FontWeight.SemiBold
                )
            }
        }
    }
}

@Composable
private fun SubagentCallCard(
    calls: List<SubagentInvocationItem>,
    subagentSummaries: List<ConversationSummary>,
    resolveModelBadge: (ConversationSummary?, SubagentInvocationItem) -> String,
    onOpenSubagent: (String, String, String) -> Unit
) {
    val palette = LocalAgyPalette.current
    val summaryById = remember(subagentSummaries) {
        subagentSummaries.associateBy { it.cascadeId }
    }

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(14.dp))
            .background(palette.surfaceGroup)
            .border(0.6.dp, palette.border, RoundedCornerShape(14.dp))
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 14.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp)
        ) {
            Icon(
                imageVector = Icons.Rounded.SmartToy,
                contentDescription = null,
                tint = palette.brandAccent,
                modifier = Modifier.size(15.dp)
            )
            Text(
                text = if (calls.size > 1) "子智能体协作 (${calls.size})" else "子智能体",
                fontSize = 12.sp,
                fontWeight = FontWeight.SemiBold,
                color = palette.secondaryText
            )
        }

        HorizontalDivider(thickness = 0.5.dp, color = palette.divider)

        calls.forEachIndexed { idx, call ->
            val matchedSum = call.conversationId.takeIf { it.isNotEmpty() }?.let { summaryById[it] }
            val title = call.role.ifEmpty { call.taskName }
                .ifEmpty { matchedSum?.subagentDisplayName.orEmpty() }
                .ifEmpty { if (call.isBrowser) "浏览器子智能体" else call.typeName }
                .ifEmpty { "子智能体" }
            val modelLabel = resolveModelBadge(matchedSum, call)
            val working = matchedSum?.isWorking == true
            val stepCnt = matchedSum?.stepCount ?: 0
            val clickable = call.conversationId.isNotEmpty()

            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable(enabled = clickable) {
                        onOpenSubagent(call.conversationId, title, modelLabel)
                    }
                    .padding(horizontal = 14.dp, vertical = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                Box(
                    modifier = Modifier
                        .size(28.dp)
                        .clip(CircleShape)
                        .background(if (working) palette.brandAccentSoft else palette.pillBackground),
                    contentAlignment = Alignment.Center
                ) {
                    if (working) {
                        AgentLoadingIndicator(
                            size = 15.dp,
                            color = palette.primaryText
                        )
                    } else {
                        Icon(
                            imageVector = if (call.isBrowser) Icons.Outlined.Language else Icons.Rounded.SmartToy,
                            contentDescription = null,
                            tint = palette.secondaryText,
                            modifier = Modifier.size(15.dp)
                        )
                    }
                }

                Column(
                    modifier = Modifier.weight(1f),
                    verticalArrangement = Arrangement.spacedBy(3.dp)
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        Text(
                            text = title,
                            fontSize = 14.sp,
                            fontWeight = FontWeight.Medium,
                            color = palette.primaryText,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f, fill = false)
                        )
                        if (modelLabel.isNotEmpty()) {
                            Text(
                                text = modelLabel,
                                fontSize = 10.5.sp,
                                color = palette.secondaryText,
                                modifier = Modifier
                                    .clip(CircleShape)
                                    .background(palette.pillBackground)
                                    .padding(horizontal = 6.dp, vertical = 1.dp)
                            )
                        }
                    }

                    val subLine = buildString {
                        if (stepCnt > 0) {
                            append(if (call.isBrowser) "$stepCnt 个浏览步骤" else "$stepCnt 步")
                        }
                        if (call.prompt.isNotEmpty()) {
                            if (isNotEmpty()) append(" · ")
                            append(call.prompt.replace('\n', ' ').trim())
                        }
                    }
                    if (subLine.isNotEmpty()) {
                        Text(
                            text = subLine,
                            fontSize = 11.5.sp,
                            color = palette.tertiaryText,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }

                if (clickable) {
                    Icon(
                        imageVector = Icons.Rounded.ChevronRight,
                        contentDescription = "查看子智能体详情",
                        tint = palette.tertiaryText,
                        modifier = Modifier.size(18.dp)
                    )
                }
            }

            if (idx < calls.lastIndex) {
                HorizontalDivider(
                    thickness = 0.5.dp,
                    color = palette.divider,
                    modifier = Modifier.padding(horizontal = 14.dp)
                )
            }
        }
    }
}

@Composable
private fun ActiveSubagentsLiveCard(
    subagents: List<ConversationSummary>,
    resolveModelBadge: (ConversationSummary) -> String,
    onOpenSubagent: (ConversationSummary) -> Unit
) {
    val palette = LocalAgyPalette.current
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(14.dp))
            .background(palette.surfaceGroup)
            .border(0.6.dp, palette.brandAccent.copy(alpha = 0.35f), RoundedCornerShape(14.dp))
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 14.dp, vertical = 9.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(7.dp)
        ) {
            AgentLoadingIndicator(
                size = 14.dp,
                color = palette.primaryText
            )
            Text(
                text = "子智能体正在执行 (${subagents.size})",
                fontSize = 12.sp,
                fontWeight = FontWeight.SemiBold,
                color = palette.brandAccent
            )
        }
        HorizontalDivider(thickness = 0.5.dp, color = palette.divider)
        subagents.forEachIndexed { idx, sub ->
            val modelBadge = resolveModelBadge(sub)
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable { onOpenSubagent(sub) }
                    .padding(horizontal = 14.dp, vertical = 11.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                Text(
                    text = sub.subagentDisplayName,
                    fontSize = 13.5.sp,
                    fontWeight = FontWeight.Medium,
                    color = palette.primaryText,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f)
                )
                if (modelBadge.isNotEmpty()) {
                    Text(
                        text = modelBadge,
                        fontSize = 10.5.sp,
                        color = palette.secondaryText,
                        modifier = Modifier
                            .clip(CircleShape)
                            .background(palette.pillBackground)
                            .padding(horizontal = 6.dp, vertical = 1.5.dp)
                    )
                }
                if (sub.stepCount > 0) {
                    Text(
                        text = "${sub.stepCount} 步",
                        fontSize = 11.5.sp,
                        color = palette.tertiaryText
                    )
                }
                Icon(
                    imageVector = Icons.Rounded.ChevronRight,
                    contentDescription = "查看子智能体详情",
                    tint = palette.tertiaryText,
                    modifier = Modifier.size(16.dp)
                )
            }
            if (idx < subagents.lastIndex) {
                HorizontalDivider(
                    thickness = 0.5.dp,
                    color = palette.divider,
                    modifier = Modifier.padding(horizontal = 14.dp)
                )
            }
        }
    }
}

@Composable
private fun SubagentInspectorSheet(
    controller: RemoteWorkspaceController,
    onFeedback: (String) -> Unit,
    onOpenFile: (String) -> Unit,
    onOpenDiff: (Int) -> Unit,
    onDismiss: () -> Unit
) {
    val palette = LocalAgyPalette.current
    val subTimeline = remember(controller.inspectedSubagentSteps) {
        TimelineGrouper.groupSteps(controller.inspectedSubagentSteps)
    }
    val subRunning = controller.inspectedSubagentStatus == CascadeRunStatus.RUNNING ||
        controller.inspectedSubagentStatus == CascadeRunStatus.BUSY ||
        controller.inspectedSubagentStatus == CascadeRunStatus.CANCELING
    val ctxPctText = controller.inspectedSubagentContextUsage?.let { u ->
        if (u.maxContextTokens > 0 && u.estimatedTokensUsed > 0) {
            val pct = (u.estimatedTokensUsed.toFloat() / u.maxContextTokens.toFloat()) * 100f
            String.format(java.util.Locale.US, "%.1f%%", pct)
        } else {
            ""
        }
    }.orEmpty()

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 380.dp, max = 680.dp)
            .navigationBarsPadding()
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(start = 18.dp, end = 14.dp, top = 16.dp, bottom = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Box(
                modifier = Modifier
                    .size(32.dp)
                    .clip(CircleShape)
                    .background(if (subRunning) palette.brandAccentSoft else palette.pillBackground),
                contentAlignment = Alignment.Center
            ) {
                if (subRunning) {
                    AgentLoadingIndicator(
                        size = 16.dp,
                        color = palette.primaryText
                    )
                } else {
                    Icon(
                        imageVector = Icons.Rounded.SmartToy,
                        contentDescription = null,
                        tint = palette.secondaryText,
                        modifier = Modifier.size(17.dp)
                    )
                }
            }

            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(2.dp)
            ) {
                Text(
                    text = controller.inspectedSubagentTitle.ifEmpty { "子智能体" },
                    fontSize = 16.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = palette.primaryText,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                val metaParts = buildList {
                    add(if (subRunning) "运行中" else "已完成")
                    if (controller.inspectedSubagentModelLabel.isNotEmpty()) {
                        add(controller.inspectedSubagentModelLabel)
                    }
                    if (ctxPctText.isNotEmpty()) {
                        add("上下文 $ctxPctText")
                    }
                    if (controller.inspectedSubagentTotalSteps > 0) {
                        add("${controller.inspectedSubagentTotalSteps} 步")
                    }
                }
                Text(
                    text = metaParts.joinToString(" · "),
                    fontSize = 11.5.sp,
                    color = palette.secondaryText,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }

            LiquidGlassIconButton(
                size = 32.dp,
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

        HorizontalDivider(thickness = 0.5.dp, color = palette.divider)

        when {
            controller.isLoadingSubagent && subTimeline.isEmpty() -> {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(260.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(10.dp, Alignment.CenterVertically)
                ) {
                    AgentLoadingIndicator(
                        size = 22.dp,
                        color = palette.primaryText
                    )
                    Text(
                        text = "正在同步子智能体执行步骤...",
                        fontSize = 13.sp,
                        color = palette.secondaryText
                    )
                }
            }

            subTimeline.isEmpty() -> {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(220.dp),
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        text = "暂无子智能体步骤记录",
                        fontSize = 13.5.sp,
                        color = palette.secondaryText
                    )
                }
            }

            else -> {
                LazyColumn(
                    modifier = Modifier
                        .fillMaxWidth()
                        .weight(1f),
                    contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 12.dp, bottom = 24.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    items(
                        items = subTimeline,
                        key = { "sub_${it.itemKey}" }
                    ) { item ->
                        TimelineDisplayRow(
                            item = item,
                            controller = controller,
                            subagentSummaries = emptyList(),
                            isSubagentInspector = true,
                            onFeedback = onFeedback,
                            onOpenFile = onOpenFile,
                            onOpenDiff = onOpenDiff
                        )
                    }
                }
            }
        }
    }
}
