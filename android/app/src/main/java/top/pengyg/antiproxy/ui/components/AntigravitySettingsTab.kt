package top.pengyg.antiproxy.ui.components

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.OpenInNew
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.outlined.Archive
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.ChatBubbleOutline
import androidx.compose.material.icons.outlined.Computer
import androidx.compose.material.icons.outlined.DeleteOutline
import androidx.compose.material.icons.outlined.Folder
import androidx.compose.material.icons.outlined.Keyboard
import androidx.compose.material.icons.outlined.Language
import androidx.compose.material.icons.outlined.Notifications
import androidx.compose.material.icons.outlined.Palette
import androidx.compose.material.icons.outlined.Tune
import androidx.compose.material.icons.outlined.Unarchive
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.ChevronRight
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch
import top.pengyg.antiproxy.BuildConfig
import top.pengyg.antiproxy.model.ALL_COLOR_SCHEMES
import top.pengyg.antiproxy.model.AppColorScheme
import top.pengyg.antiproxy.protocol.AgentCodec
import top.pengyg.antiproxy.protocol.PermissionGrantsInfo
import top.pengyg.antiproxy.protocol.RemoteProjectInfo
import top.pengyg.antiproxy.protocol.RemoteUserSettings
import top.pengyg.antiproxy.protocol.RemoteWorkspaceController
import top.pengyg.antiproxy.protocol.SiteRuleMode
import top.pengyg.antiproxy.protocol.applyBrowserSiteRule
import top.pengyg.antiproxy.protocol.extractBrowserSiteRules
import top.pengyg.antiproxy.state.AppState
import top.pengyg.antiproxy.ui.theme.LocalAgyPalette
import java.net.URLEncoder
import kotlin.math.roundToInt

private const val REPO_GITHUB_URL = "https://github.com/p2003722/antiproxy"
private const val REPO_GITHUB_NEW_ISSUE_URL = "https://github.com/p2003722/antiproxy/issues/new"

enum class AntigravitySettingSection(
    val title: String,
    val icon: ImageVector
) {
    GENERAL("通用", Icons.Outlined.Tune),
    APPLICATION("应用", Icons.Outlined.Computer),
    APPEARANCE("外观", Icons.Outlined.Palette),
    SHORTCUTS("快捷键", Icons.Outlined.Keyboard),
    NOTIFICATIONS("通知", Icons.Outlined.Notifications),
    MODELS("模型", Icons.Outlined.AutoAwesome),
    BROWSER("浏览器", Icons.Outlined.Language),
    FEEDBACK("向我反馈", Icons.Outlined.ChatBubbleOutline)
}

/**
 * Antigravity 设置页（对标官方 Settings 全局分节、Projects 项目配置与 GitHub 反馈，支持 JetboxWriteState / UpdateProject 实时无损同步）
 */
@Composable
fun AntigravitySettingsTab(
    appState: AppState,
    controller: RemoteWorkspaceController,
    activeSection: AntigravitySettingSection?,
    onSelectSection: (AntigravitySettingSection?) -> Unit,
    activeProjectId: String? = null,
    onSelectProject: (String?) -> Unit = {},
    onOpenModelPicker: () -> Unit,
    onToggleWorkspaceMode: () -> Unit,
    modifier: Modifier = Modifier
) {
    val palette = LocalAgyPalette.current
    val scope = rememberCoroutineScope()
    val settings = controller.remoteUserSettings

    val selectedProject = remember(activeProjectId, controller.projects) {
        activeProjectId?.let { id -> controller.projects.firstOrNull { it.id == id } }
    }

    LaunchedEffect(controller.selectedInstanceUuid) {
        if (controller.selectedInstanceUuid.isNotEmpty() &&
            controller.projects.isEmpty() &&
            !controller.isLoadingProjects
        ) {
            controller.loadProjects()
        }
    }

    val isSubPage = selectedProject != null || activeSection != null
    val headerTitle = when {
        selectedProject != null -> selectedProject.name.ifEmpty { "项目设置" }
        activeSection != null -> activeSection.title
        else -> "设置"
    }

    Column(
        modifier = modifier
            .fillMaxSize()
            .background(palette.pageBackground)
    ) {
        // 顶栏（总览显示「设置」与同步状态；二级子页显示返回箭头 + 分节/项目名）
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 18.dp, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            if (isSubPage) {
                Box(
                    modifier = Modifier
                        .size(34.dp)
                        .clip(CircleShape)
                        .background(palette.pillBackground)
                        .clickable {
                            if (selectedProject != null) {
                                onSelectProject(null)
                            } else {
                                onSelectSection(null)
                            }
                        },
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        imageVector = Icons.AutoMirrored.Rounded.ArrowBack,
                        contentDescription = "返回设置列表",
                        tint = palette.primaryText,
                        modifier = Modifier.size(18.dp)
                    )
                }
            }

            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(2.dp)
            ) {
                Text(
                    text = headerTitle,
                    fontSize = if (!isSubPage) 22.sp else 18.sp,
                    fontWeight = FontWeight.Bold,
                    color = palette.primaryText,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                val hostHint = when {
                    controller.selectedInstanceName.isNotEmpty() && controller.hasLoadedRemoteSettings ->
                        "已同步至 ${controller.selectedInstanceName}"
                    controller.selectedInstanceName.isNotEmpty() ->
                        "正在连接 ${controller.selectedInstanceName}..."
                    else -> "未连接远程电脑主机（部分为本机设置）"
                }
                Text(
                    text = hostHint,
                    fontSize = 11.5.sp,
                    color = palette.tertiaryText,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }

            if (controller.isSavingRemoteSetting || controller.isSavingProject) {
                AgentLoadingIndicator(
                    size = 16.dp,
                    color = palette.primaryText
                )
            } else {
                Box(
                    modifier = Modifier
                        .size(34.dp)
                        .clip(CircleShape)
                        .background(palette.pillBackground)
                        .clickable {
                            controller.refreshRemoteSettings()
                            appState.showToast("正在同步远端设置与项目")
                        },
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Refresh,
                        contentDescription = "刷新远端设置",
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
                .padding(start = 18.dp, end = 18.dp, top = 4.dp, bottom = 108.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp)
        ) {
            when {
                selectedProject != null -> {
                    ProjectSettingDetail(
                        appState = appState,
                        project = selectedProject,
                        allProjects = controller.projects,
                        controller = controller,
                        onDeleted = { onSelectProject(null) }
                    )
                }

                activeSection != null -> {
                    when (activeSection) {
                        AntigravitySettingSection.GENERAL -> GeneralSettingDetail(
                            controller = controller,
                            onPatch = { patches, optimistic ->
                                scope.launch { controller.updateRemoteUserSetting(patches, optimistic) }
                            }
                        )

                        AntigravitySettingSection.APPLICATION -> ApplicationSettingDetail(
                            appState = appState,
                            controller = controller,
                            onToggleWorkspaceMode = onToggleWorkspaceMode
                        )

                        AntigravitySettingSection.APPEARANCE -> AppearanceSettingDetail(
                            appState = appState,
                            controller = controller,
                            onPatch = { patches, optimistic ->
                                scope.launch { controller.updateRemoteUserSetting(patches, optimistic) }
                            }
                        )

                        AntigravitySettingSection.SHORTCUTS -> ShortcutsSettingDetail(
                            appState = appState
                        )

                        AntigravitySettingSection.NOTIFICATIONS -> NotificationsSettingDetail(
                            controller = controller,
                            onPatch = { patches, optimistic ->
                                scope.launch { controller.updateRemoteUserSetting(patches, optimistic) }
                            }
                        )

                        AntigravitySettingSection.MODELS -> ModelsSettingDetail(
                            appState = appState,
                            controller = controller,
                            onOpenModelPicker = onOpenModelPicker,
                            onPatch = { patches, optimistic ->
                                scope.launch { controller.updateRemoteUserSetting(patches, optimistic) }
                            }
                        )

                        AntigravitySettingSection.BROWSER -> BrowserSettingDetail(
                            controller = controller,
                            onPatch = { patches, optimistic ->
                                scope.launch { controller.updateRemoteUserSetting(patches, optimistic) }
                            }
                        )

                        AntigravitySettingSection.FEEDBACK -> FeedbackSettingDetail(
                            appState = appState,
                            controller = controller
                        )
                    }
                }

                else -> {
                    SettingsOverviewContent(
                        appState = appState,
                        controller = controller,
                        settings = settings,
                        onSelectSection = onSelectSection,
                        onSelectProject = onSelectProject
                    )
                }
            }
        }
    }
}

@Composable
private fun SettingsOverviewContent(
    appState: AppState,
    controller: RemoteWorkspaceController,
    settings: RemoteUserSettings,
    onSelectSection: (AntigravitySettingSection?) -> Unit,
    onSelectProject: (String?) -> Unit
) {
    val palette = LocalAgyPalette.current
    val coreSections = remember {
        AntigravitySettingSection.entries.filter { it != AntigravitySettingSection.FEEDBACK }
    }
    var showAllProjects by remember { mutableStateOf(false) }
    var showArchivedProjects by remember { mutableStateOf(false) }

    // 1. 核心全局设置分节卡片
    SettingsGroupCard {
        coreSections.forEachIndexed { idx, sec ->
            val summaryValue = when (sec) {
                AntigravitySettingSection.GENERAL ->
                    if (settings.queuedMessageDeliveryStrategy == 1) "立即发送" else "排队等待"
                AntigravitySettingSection.APPLICATION ->
                    if (appState.useNativeWorkspace) "原生工作台" else "网页工作台"
                AntigravitySettingSection.APPEARANCE -> appState.appColorScheme.label
                AntigravitySettingSection.SHORTCUTS ->
                    if (appState.autoSendOnVoiceRelease) "语音直发" else "语音暂存"
                AntigravitySettingSection.NOTIFICATIONS ->
                    if (settings.enableNotifications) "通知已开" else "已静音"
                AntigravitySettingSection.MODELS ->
                    controller.selectedModelSelection?.compactBadge
                        ?.ifEmpty { appState.activeModelName }
                        ?: appState.activeModelName.ifEmpty { "默认" }
                AntigravitySettingSection.BROWSER -> when (settings.browserJsExecutionPolicy) {
                    1 -> "禁用"
                    3 -> "自动决策"
                    4 -> "始终允许"
                    else -> "请求审批"
                }
                AntigravitySettingSection.FEEDBACK -> ""
            }

            SettingNavigationRow(
                icon = sec.icon,
                title = sec.title,
                summary = summaryValue,
                onClick = { onSelectSection(sec) }
            )
            if (idx < coreSections.lastIndex) {
                GroupDivider()
            }
        }
    }

    // 2. 项目级设置（Projects，对标官方 Settings 左侧 Projects 列表）
    val activeProjects = remember(controller.projects) {
        controller.projects.filter { !it.archived }
    }
    val archivedProjects = remember(controller.projects) {
        controller.projects.filter { it.archived }
    }
    val displayedProjects = remember(activeProjects, showAllProjects) {
        if (showAllProjects || activeProjects.size <= 4) activeProjects else activeProjects.take(4)
    }

    SettingSectionBlock(title = "项目设置（Projects）") {
        when {
            controller.isLoadingProjects && controller.projects.isEmpty() -> {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 16.dp, vertical = 16.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    AgentLoadingIndicator(
                        size = 16.dp,
                        color = palette.primaryText
                    )
                    Text(
                        text = "正在同步电脑端项目列表...",
                        fontSize = 13.5.sp,
                        color = palette.secondaryText
                    )
                }
            }

            activeProjects.isEmpty() && archivedProjects.isEmpty() -> {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 16.dp, vertical = 14.dp),
                    verticalArrangement = Arrangement.spacedBy(3.dp)
                ) {
                    Text(
                        text = if (controller.selectedInstanceName.isEmpty()) "请先连接远程主机" else "暂无已同步的项目",
                        fontSize = 14.sp,
                        color = palette.secondaryText
                    )
                    Text(
                        text = "可在右上角点击刷新以拉取电脑端最新工作区项目",
                        fontSize = 11.5.sp,
                        color = palette.tertiaryText
                    )
                }
            }

            else -> {
                displayedProjects.forEachIndexed { idx, proj ->
                    val folderLabel = proj.folderUris.firstOrNull()
                        ?.trimEnd('/', '\\')
                        ?.substringAfterLast('/')
                        ?.substringAfterLast('\\')
                        .orEmpty()
                    SettingNavigationRow(
                        icon = Icons.Outlined.Folder,
                        title = proj.name.ifEmpty { proj.id.take(12) },
                        summary = folderLabel,
                        onClick = { onSelectProject(proj.id) }
                    )
                    if (idx < displayedProjects.lastIndex || activeProjects.size > 4 || archivedProjects.isNotEmpty()) {
                        GroupDivider()
                    }
                }

                if (activeProjects.size > 4) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable { showAllProjects = !showAllProjects }
                            .padding(horizontal = 16.dp, vertical = 13.dp),
                        horizontalArrangement = Arrangement.Center,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(
                            text = if (showAllProjects) "收起项目列表" else "展开全部项目（共 ${activeProjects.size} 个）",
                            fontSize = 13.sp,
                            fontWeight = FontWeight.Medium,
                            color = palette.brandAccent
                        )
                    }
                    if (archivedProjects.isNotEmpty()) {
                        GroupDivider()
                    }
                }

                if (archivedProjects.isNotEmpty()) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable { showArchivedProjects = !showArchivedProjects }
                            .padding(horizontal = 16.dp, vertical = 13.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(
                            text = if (showArchivedProjects) "隐藏已归档项目（${archivedProjects.size}）" else "查看已归档项目（${archivedProjects.size}）",
                            fontSize = 13.sp,
                            color = palette.secondaryText,
                            modifier = Modifier.weight(1f)
                        )
                        Icon(
                            imageVector = Icons.Rounded.ChevronRight,
                            contentDescription = null,
                            tint = palette.tertiaryText,
                            modifier = Modifier.size(18.dp)
                        )
                    }
                    if (showArchivedProjects) {
                        archivedProjects.forEach { proj ->
                            GroupDivider()
                            SettingNavigationRow(
                                icon = Icons.Outlined.Archive,
                                title = proj.name.ifEmpty { proj.id.take(12) },
                                summary = "已归档",
                                onClick = { onSelectProject(proj.id) }
                            )
                        }
                    }
                }
            }
        }
    }

    // 3. 独立「向我反馈」入口卡片（引导至 GitHub Issue）
    SettingsGroupCard {
        SettingNavigationRow(
            icon = AntigravitySettingSection.FEEDBACK.icon,
            title = AntigravitySettingSection.FEEDBACK.title,
            summary = "GitHub Issues",
            onClick = { onSelectSection(AntigravitySettingSection.FEEDBACK) }
        )
    }
}

@Composable
private fun SettingNavigationRow(
    icon: ImageVector,
    title: String,
    summary: String,
    onClick: () -> Unit
) {
    val palette = LocalAgyPalette.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 14.dp),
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
        if (summary.isNotEmpty()) {
            Text(
                text = summary,
                fontSize = 12.5.sp,
                color = palette.tertiaryText,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.widthIn(max = 136.dp)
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

@Composable
private fun GeneralSettingDetail(
    controller: RemoteWorkspaceController,
    onPatch: (Map<Int, ByteArray?>, (RemoteUserSettings) -> RemoteUserSettings) -> Unit
) {
    val palette = LocalAgyPalette.current
    val s = controller.remoteUserSettings
    var setupScriptDraft by remember(s.shellSetupScript) { mutableStateOf(s.shellSetupScript) }

    SettingSectionBlock(title = "对话输入行为") {
        SettingsSegmentedRow(
            label = "运行期间新消息投递策略",
            options = listOf(2 to "排队等待", 1 to "立即发送"),
            selectedKey = if (s.queuedMessageDeliveryStrategy == 1) 1 else 2,
            onSelect = { v ->
                onPatch(
                    mapOf(34 to AgentCodec.encodeProtoInt32Field(34, v)),
                    { it.copy(queuedMessageDeliveryStrategy = v) }
                )
            }
        )
    }

    SettingSectionBlock(title = "执行权限与安全") {
        SettingsSegmentedRow(
            label = "终端命令自动执行",
            options = listOf(1 to "关闭", 2 to "自动决策", 3 to "始终自动", 4 to "沙盒自动"),
            selectedKey = when (s.autoExecutionPolicy) {
                2, 3, 4 -> s.autoExecutionPolicy
                else -> 1
            },
            onSelect = { v ->
                onPatch(
                    mapOf(1 to AgentCodec.encodeProtoInt32Field(1, v)),
                    { it.copy(autoExecutionPolicy = v) }
                )
            }
        )
        GroupDivider()
        SettingsSwitchRow(
            title = "启用终端沙盒隔离",
            subtitle = "限制命令在沙盒内执行以提升主机安全性",
            checked = s.enableTerminalSandbox,
            onCheckedChange = { checked ->
                onPatch(
                    mapOf(9 to AgentCodec.encodeProtoBoolField(9, checked)),
                    { it.copy(enableTerminalSandbox = checked) }
                )
            }
        )
        GroupDivider()
        SettingsSwitchRow(
            title = "允许访问工作区外文件",
            checked = s.allowNonWorkspaceFiles,
            onCheckedChange = { checked ->
                onPatch(
                    mapOf(3 to AgentCodec.encodeProtoBoolField(3, checked)),
                    { it.copy(allowNonWorkspaceFiles = checked) }
                )
            }
        )
        GroupDivider()
        SettingsSwitchRow(
            title = "允许读取 .gitignore 忽略文件",
            checked = s.allowGitignoreFiles,
            onCheckedChange = { checked ->
                onPatch(
                    mapOf(
                        8 to AgentCodec.encodeProtoBoolField(8, checked),
                        19 to AgentCodec.encodeProtoBoolField(19, checked)
                    ),
                    { it.copy(allowGitignoreFiles = checked) }
                )
            }
        )
        GroupDivider()
        SettingsSwitchRow(
            title = "启用跨会话记忆（Native Memory）",
            checked = s.nativeMemoryEnabled,
            onCheckedChange = { checked ->
                onPatch(
                    mapOf(70 to AgentCodec.encodeProtoBoolField(70, checked)),
                    { it.copy(nativeMemoryEnabled = checked) }
                )
            }
        )
    }

    SettingSectionBlock(title = "终端环境") {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(14.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Text(
                text = "命令初始化脚本（Shell Setup Script）",
                fontSize = 13.5.sp,
                fontWeight = FontWeight.Medium,
                color = palette.primaryText
            )
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(10.dp))
                    .background(palette.pillBackground)
                    .padding(horizontal = 12.dp, vertical = 10.dp)
            ) {
                if (setupScriptDraft.isEmpty()) {
                    Text(
                        text = "可选，例如：source ~/.zshrc",
                        fontSize = 13.sp,
                        color = palette.tertiaryText
                    )
                }
                BasicTextField(
                    value = setupScriptDraft,
                    onValueChange = { setupScriptDraft = it },
                    textStyle = TextStyle(
                        fontSize = 13.sp,
                        fontFamily = FontFamily.Monospace,
                        color = palette.primaryText
                    ),
                    cursorBrush = SolidColor(palette.brandAccent),
                    modifier = Modifier.fillMaxWidth()
                )
            }
            if (setupScriptDraft != s.shellSetupScript) {
                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                    Text(
                        text = "保存脚本",
                        fontSize = 12.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = Color.White,
                        modifier = Modifier
                            .clip(CircleShape)
                            .background(palette.brandAccent)
                            .clickable {
                                onPatch(
                                    mapOf(39 to AgentCodec.encodeProtoStringField(39, setupScriptDraft)),
                                    { it.copy(shellSetupScript = setupScriptDraft) }
                                )
                            }
                            .padding(horizontal = 14.dp, vertical = 6.dp)
                    )
                }
            }
        }
    }
}

@Composable
private fun ApplicationSettingDetail(
    appState: AppState,
    controller: RemoteWorkspaceController,
    onToggleWorkspaceMode: () -> Unit
) {
    val palette = LocalAgyPalette.current
    val s = controller.remoteUserSettings

    SettingSectionBlock(title = "远程控制主机信息") {
        SettingsInfoRow(
            title = "远程控制服务",
            value = if (s.remoteControlEnabled || controller.selectedInstanceOnline) "已启用" else "未开启"
        )
        GroupDivider()
        SettingsInfoRow(
            title = "主设备名称",
            value = s.remoteControlHostname.ifEmpty { controller.selectedInstanceName.ifEmpty { "未连接" } }
        )
        if (s.cliRemoteControlHostname.isNotEmpty()) {
            GroupDivider()
            SettingsInfoRow(title = "CLI 托管节点", value = s.cliRemoteControlHostname)
        }
        Column(modifier = Modifier.padding(horizontal = 16.dp, vertical = 10.dp)) {
            Text(
                text = "注：远程控制开关与宿主设备名需在电脑端 Antigravity 中修改。",
                fontSize = 11.5.sp,
                color = palette.tertiaryText
            )
        }
    }

    SettingSectionBlock(title = "手机客户端模式与版本") {
        SettingsSwitchRow(
            title = "使用原生极速工作台",
            subtitle = "关闭后可随时切回官方 Web 工作台视图",
            checked = appState.useNativeWorkspace,
            onCheckedChange = { desired ->
                if (desired != appState.useNativeWorkspace) {
                    onToggleWorkspaceMode()
                }
            }
        )
        GroupDivider()
        SettingsInfoRow(title = "客户端版本", value = BuildConfig.VERSION_DISPLAY)
    }
}

@Composable
private fun AppearanceSettingDetail(
    appState: AppState,
    controller: RemoteWorkspaceController,
    onPatch: (Map<Int, ByteArray?>, (RemoteUserSettings) -> RemoteUserSettings) -> Unit
) {
    val s = controller.remoteUserSettings

    SettingSectionBlock(title = "主题外观") {
        SettingsSegmentedRow(
            label = "外观模式（与电脑端双向实时同步）",
            options = ALL_COLOR_SCHEMES.map { it to it.label },
            selectedKey = appState.appColorScheme,
            onSelect = { scheme ->
                appState.updateAppColorScheme(scheme)
                val protoTheme = when (scheme) {
                    AppColorScheme.Dark -> 1
                    AppColorScheme.Light -> 2
                    AppColorScheme.System -> 3
                }
                if (controller.hasLoadedRemoteSettings) {
                    onPatch(
                        mapOf(20 to AgentCodec.encodeProtoInt32Field(20, protoTheme)),
                        { it.copy(themeMode = protoTheme) }
                    )
                }
            }
        )
        GroupDivider()
        SettingsSegmentedRow(
            label = "文字对比度",
            options = listOf(1 to "默认", 2 to "高对比度"),
            selectedKey = if (s.contrastLevel == 2) 2 else 1,
            onSelect = { v ->
                onPatch(
                    mapOf(59 to AgentCodec.encodeProtoInt32Field(59, v)),
                    { it.copy(contrastLevel = v) }
                )
            }
        )
    }

    SettingSectionBlock(title = "对话与布局") {
        SettingsSwitchRow(
            title = "详细展示工具与思考步骤",
            subtitle = "对应官方 Verbose Conversation Steps 偏好",
            checked = s.verboseConversationSteps,
            onCheckedChange = { checked ->
                onPatch(
                    mapOf(54 to AgentCodec.encodeProtoBoolField(54, checked)),
                    { it.copy(verboseConversationSteps = checked) }
                )
            }
        )
        GroupDivider()
        SettingsSwitchRow(
            title = "显示上下文与配额指示器",
            checked = s.contextUsageIndicatorEnabled,
            onCheckedChange = { checked ->
                onPatch(
                    mapOf(57 to AgentCodec.encodeProtoBoolField(57, checked)),
                    { it.copy(contextUsageIndicatorEnabled = checked) }
                )
            }
        )
        GroupDivider()
        SettingsSegmentedRow(
            label = "桌面端对话区域宽度",
            options = listOf(2 to "窄", 1 to "默认", 3 to "宽", 4 to "铺满"),
            selectedKey = s.conversationWidth,
            onSelect = { v ->
                onPatch(
                    mapOf(31 to AgentCodec.encodeProtoInt32Field(31, v)),
                    { it.copy(conversationWidth = v) }
                )
            }
        )
        GroupDivider()
        SettingsSegmentedRow(
            label = "Markdown 产物展示宽度",
            options = listOf(1 to "默认", 2 to "宽", 3 to "铺满"),
            selectedKey = if (s.artifactWidth in 1..3) s.artifactWidth else 1,
            onSelect = { v ->
                onPatch(
                    mapOf(58 to AgentCodec.encodeProtoInt32Field(58, v)),
                    { it.copy(artifactWidth = v) }
                )
            }
        )
        GroupDivider()
        SettingsSegmentedRow(
            label = "桌面端终端面板位置",
            options = listOf(1 to "侧边栏", 2 to "底部面板"),
            selectedKey = if (s.terminalPlacement == 2) 2 else 1,
            onSelect = { v ->
                onPatch(
                    mapOf(48 to AgentCodec.encodeProtoInt32Field(48, v)),
                    { it.copy(terminalPlacement = v) }
                )
            }
        )
    }
}

@Composable
private fun ShortcutsSettingDetail(appState: AppState) {
    SettingSectionBlock(title = "移动端快捷操作") {
        SettingsSwitchRow(
            title = "松开语音后直接发送指令",
            subtitle = "关闭则先暂存语音卡片，方便补充文字",
            checked = appState.autoSendOnVoiceRelease,
            onCheckedChange = { appState.updateAutoSendOnVoiceRelease(it) }
        )
        GroupDivider()
        SettingsSwitchRow(
            title = "网页模式启用底部悬浮输入栏",
            checked = appState.useNativeInputBar,
            onCheckedChange = { appState.updateUseNativeInputBar(it) }
        )
    }

    SettingSectionBlock(title = "常用快捷键速查（桌面端）") {
        SettingsInfoRow(title = "快速发送消息", value = "Enter / Cmd+Enter")
        GroupDivider()
        SettingsInfoRow(title = "新建会话任务", value = "Cmd/Ctrl + N")
        GroupDivider()
        SettingsInfoRow(title = "打开模型选择菜单", value = "Cmd/Ctrl + M")
        GroupDivider()
        SettingsInfoRow(title = "停止当前生成", value = "Esc")
    }
}

@Composable
private fun NotificationsSettingDetail(
    controller: RemoteWorkspaceController,
    onPatch: (Map<Int, ByteArray?>, (RemoteUserSettings) -> RemoteUserSettings) -> Unit
) {
    val palette = LocalAgyPalette.current
    val s = controller.remoteUserSettings
    var sliderVol by remember(s.agentSoundVolume) { mutableFloatStateOf(s.agentSoundVolume.toFloat()) }

    SettingSectionBlock(title = "智能体提醒") {
        SettingsSwitchRow(
            title = "任务完成与审批弹窗通知",
            checked = s.enableNotifications,
            onCheckedChange = { checked ->
                onPatch(
                    mapOf(37 to AgentCodec.encodeProtoBoolField(37, checked)),
                    { it.copy(enableNotifications = checked) }
                )
            }
        )
        GroupDivider()
        SettingsSwitchRow(
            title = "智能体事件提示音效",
            checked = s.enableSounds,
            onCheckedChange = { checked ->
                onPatch(
                    mapOf(40 to AgentCodec.encodeProtoBoolField(40, checked)),
                    { it.copy(enableSounds = checked) }
                )
            }
        )
        GroupDivider()
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(4.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    text = "提示音量",
                    fontSize = 14.5.sp,
                    color = palette.primaryText,
                    modifier = Modifier.weight(1f)
                )
                Text(
                    text = "${sliderVol.roundToInt()}%",
                    fontSize = 12.5.sp,
                    fontFamily = FontFamily.Monospace,
                    color = palette.secondaryText
                )
            }
            Slider(
                value = sliderVol,
                onValueChange = { sliderVol = it },
                onValueChangeFinished = {
                    val finalInt = sliderVol.roundToInt().coerceIn(0, 100)
                    onPatch(
                        mapOf(49 to AgentCodec.encodeProtoInt32Field(49, finalInt)),
                        { it.copy(agentSoundVolume = finalInt) }
                    )
                },
                valueRange = 0f..100f,
                colors = SliderDefaults.colors(
                    thumbColor = palette.brandAccent,
                    activeTrackColor = palette.brandAccent
                )
            )
        }
    }
}

@Composable
private fun ModelsSettingDetail(
    appState: AppState,
    controller: RemoteWorkspaceController,
    onOpenModelPicker: () -> Unit,
    onPatch: (Map<Int, ByteArray?>, (RemoteUserSettings) -> RemoteUserSettings) -> Unit
) {
    val palette = LocalAgyPalette.current
    val s = controller.remoteUserSettings
    val activeLabel = controller.selectedModelSelection?.compactBadge
        ?.ifEmpty { appState.activeModelName }
        ?: appState.activeModelName.ifEmpty { "选择模型" }

    SettingSectionBlock(title = "模型路由与额度选项") {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .clickable { onOpenModelPicker() }
                .padding(horizontal = 16.dp, vertical = 14.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(
                    text = "当前对话模型",
                    fontSize = 14.5.sp,
                    fontWeight = FontWeight.Medium,
                    color = palette.primaryText
                )
                Text(
                    text = activeLabel,
                    fontSize = 12.5.sp,
                    color = palette.brandAccent,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
            Icon(
                imageVector = Icons.Rounded.ChevronRight,
                contentDescription = "切换模型",
                tint = palette.tertiaryText,
                modifier = Modifier.size(18.dp)
            )
        }
        GroupDivider()
        SettingsSwitchRow(
            title = "启用 AI Credits 超额计费调用",
            subtitle = "常规配额耗尽后使用账户 AI Credits 继续调用",
            checked = s.useAiCredits,
            onCheckedChange = { checked ->
                onPatch(
                    mapOf(29 to AgentCodec.encodeProtoBoolField(29, checked)),
                    { it.copy(useAiCredits = checked) }
                )
            }
        )
        GroupDivider()
        SettingsSwitchRow(
            title = "引导式模型自动选择（Guided）",
            checked = s.guidedModelSelection,
            onCheckedChange = { checked ->
                onPatch(
                    mapOf(67 to AgentCodec.encodeProtoBoolField(67, checked)),
                    { it.copy(guidedModelSelection = checked) }
                )
            }
        )
    }

    if (controller.quotaGroups.isNotEmpty()) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(
                text = "当前账户模型额度详情",
                fontSize = 12.sp,
                fontWeight = FontWeight.Medium,
                color = palette.secondaryText,
                modifier = Modifier.padding(horizontal = 4.dp)
            )
            controller.quotaGroups.forEach { grp ->
                SettingsGroupCard {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 16.dp, vertical = 13.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Text(
                            text = grp.displayName.ifEmpty { "模型额度" },
                            fontSize = 14.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = palette.primaryText
                        )
                        grp.buckets.filter { !it.disabled }.forEach { b ->
                            val pctText = b.remainingFraction?.let {
                                "${(it.coerceIn(0f, 1f) * 100f).roundToInt()}%"
                            } ?: "${b.remainingAmount ?: 0}"
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Text(
                                    text = b.displayName.ifEmpty { b.bucketId },
                                    fontSize = 13.sp,
                                    color = palette.secondaryText,
                                    modifier = Modifier.weight(1f)
                                )
                                Text(
                                    text = pctText,
                                    fontSize = 13.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    fontFamily = FontFamily.Monospace,
                                    color = palette.primaryText
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun BrowserSettingDetail(
    controller: RemoteWorkspaceController,
    onPatch: (Map<Int, ByteArray?>, (RemoteUserSettings) -> RemoteUserSettings) -> Unit
) {
    val s = controller.remoteUserSettings

    SettingSectionBlock(title = "内置浏览器与子智能体策略") {
        SettingsSegmentedRow(
            label = "页面 JavaScript 执行策略",
            options = listOf(1 to "禁用", 2 to "请求审批", 3 to "自动决策", 4 to "始终允许"),
            selectedKey = when (s.browserJsExecutionPolicy) {
                1, 3, 4 -> s.browserJsExecutionPolicy
                else -> 2
            },
            onSelect = { v ->
                onPatch(
                    mapOf(23 to AgentCodec.encodeProtoInt32Field(23, v)),
                    { it.copy(browserJsExecutionPolicy = v) }
                )
            }
        )
        GroupDivider()
        SettingsSegmentedRow(
            label = "智能体联网访问策略",
            options = listOf(3 to "禁用", 2 to "请求确认", 1 to "允许"),
            selectedKey = when (s.internetAccessPolicy) {
                1, 3 -> s.internetAccessPolicy
                else -> 2
            },
            onSelect = { v ->
                onPatch(
                    mapOf(18 to AgentCodec.encodeProtoInt32Field(18, v)),
                    { it.copy(internetAccessPolicy = v) }
                )
            }
        )
        GroupDivider()
        SettingsSwitchRow(
            title = "终端沙盒允许访问网络",
            checked = s.sandboxAllowNetwork,
            onCheckedChange = { checked ->
                onPatch(
                    mapOf(14 to AgentCodec.encodeProtoBoolField(14, checked)),
                    { it.copy(sandboxAllowNetwork = checked) }
                )
            }
        )
    }

    SiteRulesEditorBlock(
        title = "站点访问与操作规则（Browser actuation rules）",
        subtitle = "同步电脑端 read_url / execute_url 允许、询问或拒绝域名列表",
        grants = s.globalPermissionGrants,
        onUpdateGrants = { nextGrants ->
            onPatch(
                mapOf(11 to AgentCodec.encodePermissionGrantsField(11, nextGrants)),
                { it.copy(globalPermissionGrants = nextGrants) }
            )
        }
    )
}

@Composable
private fun SiteRulesEditorBlock(
    title: String,
    subtitle: String,
    grants: PermissionGrantsInfo,
    onUpdateGrants: (PermissionGrantsInfo) -> Unit
) {
    val palette = LocalAgyPalette.current
    val rules = remember(grants) { extractBrowserSiteRules(grants) }
    var hostInput by remember { mutableStateOf("") }
    var newMode by remember { mutableStateOf(SiteRuleMode.ALLOW) }

    SettingSectionBlock(title = title) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(4.dp)
        ) {
            Text(
                text = subtitle,
                fontSize = 11.5.sp,
                color = palette.tertiaryText,
                lineHeight = 16.sp
            )
        }
        GroupDivider()

        if (rules.isEmpty()) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 16.dp, vertical = 14.dp)
            ) {
                Text(
                    text = "暂无站点规则，当前按上方全局策略执行",
                    fontSize = 13.sp,
                    color = palette.tertiaryText
                )
            }
        } else {
            rules.forEachIndexed { idx, rule ->
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 16.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Text(
                        text = rule.host,
                        fontSize = 13.sp,
                        fontFamily = FontFamily.Monospace,
                        fontWeight = FontWeight.Medium,
                        color = palette.primaryText,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f)
                    )
                    Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                        SiteRuleMode.entries.forEach { mode ->
                            val selected = rule.mode == mode
                            val activeBg = when (mode) {
                                SiteRuleMode.ALLOW -> palette.brandAccentSoft
                                SiteRuleMode.ASK -> palette.statusOrange.copy(alpha = 0.16f)
                                SiteRuleMode.DENY -> palette.statusRed.copy(alpha = 0.16f)
                            }
                            val activeFg = when (mode) {
                                SiteRuleMode.ALLOW -> palette.brandAccent
                                SiteRuleMode.ASK -> palette.statusOrange
                                SiteRuleMode.DENY -> palette.statusRed
                            }
                            Text(
                                text = mode.label,
                                fontSize = 11.sp,
                                fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                                color = if (selected) activeFg else palette.tertiaryText,
                                modifier = Modifier
                                    .clip(RoundedCornerShape(7.dp))
                                    .background(if (selected) activeBg else palette.pillBackground)
                                    .clickable {
                                        if (!selected) {
                                            onUpdateGrants(applyBrowserSiteRule(grants, rule.host, mode))
                                        }
                                    }
                                    .padding(horizontal = 7.dp, vertical = 4.dp)
                            )
                        }
                    }
                    Box(
                        modifier = Modifier
                            .size(26.dp)
                            .clip(CircleShape)
                            .clickable {
                                onUpdateGrants(applyBrowserSiteRule(grants, rule.host, null))
                            },
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.Close,
                            contentDescription = "删除规则",
                            tint = palette.tertiaryText,
                            modifier = Modifier.size(15.dp)
                        )
                    }
                }
                if (idx < rules.lastIndex) {
                    GroupDivider()
                }
            }
        }

        GroupDivider()
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)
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
                        .background(palette.pillBackground)
                        .padding(horizontal = 12.dp, vertical = 9.dp)
                ) {
                    if (hostInput.isEmpty()) {
                        Text(
                            text = "输入域名，例如 github.com",
                            fontSize = 12.5.sp,
                            color = palette.tertiaryText,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                    BasicTextField(
                        value = hostInput,
                        onValueChange = { hostInput = it },
                        singleLine = true,
                        textStyle = TextStyle(
                            fontSize = 12.5.sp,
                            fontFamily = FontFamily.Monospace,
                            color = palette.primaryText
                        ),
                        cursorBrush = SolidColor(palette.brandAccent),
                        modifier = Modifier.fillMaxWidth()
                    )
                }
                Row(
                    modifier = Modifier
                        .clip(RoundedCornerShape(10.dp))
                        .background(palette.brandAccent)
                        .clickable(enabled = hostInput.trim().isNotEmpty()) {
                            val updated = applyBrowserSiteRule(grants, hostInput, newMode)
                            if (updated != grants) {
                                onUpdateGrants(updated)
                                hostInput = ""
                            }
                        }
                        .padding(horizontal = 12.dp, vertical = 9.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Add,
                        contentDescription = null,
                        tint = Color.White,
                        modifier = Modifier.size(15.dp)
                    )
                    Text(
                        text = "添加",
                        fontSize = 12.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = Color.White
                    )
                }
            }

            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                Text(
                    text = "新增策略：",
                    fontSize = 11.5.sp,
                    color = palette.tertiaryText
                )
                SiteRuleMode.entries.forEach { mode ->
                    val active = newMode == mode
                    Text(
                        text = mode.label,
                        fontSize = 11.5.sp,
                        fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal,
                        color = if (active) palette.brandAccent else palette.secondaryText,
                        modifier = Modifier
                            .clip(CircleShape)
                            .background(if (active) palette.brandAccentSoft else palette.pillBackground)
                            .clickable { newMode = mode }
                            .padding(horizontal = 10.dp, vertical = 4.dp)
                    )
                }
            }
        }
    }
}

@Composable
private fun ProjectSettingDetail(
    appState: AppState,
    project: RemoteProjectInfo,
    allProjects: List<RemoteProjectInfo>,
    controller: RemoteWorkspaceController,
    onDeleted: () -> Unit
) {
    val palette = LocalAgyPalette.current
    val scope = rememberCoroutineScope()
    var nameDraft by remember(project.id, project.name) { mutableStateOf(project.name) }
    var scriptDraft by remember(project.id, project.settings.shellSetupScript) {
        mutableStateOf(project.settings.shellSetupScript)
    }
    var showDeleteConfirm by remember(project.id) { mutableStateOf(false) }

    // 1. 项目名称
    SettingSectionBlock(title = "项目名称") {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(14.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(10.dp))
                    .background(palette.pillBackground)
                    .padding(horizontal = 12.dp, vertical = 10.dp)
            ) {
                BasicTextField(
                    value = nameDraft,
                    onValueChange = { nameDraft = it },
                    singleLine = true,
                    textStyle = TextStyle(
                        fontSize = 14.sp,
                        fontWeight = FontWeight.Medium,
                        color = palette.primaryText
                    ),
                    cursorBrush = SolidColor(palette.brandAccent),
                    modifier = Modifier.fillMaxWidth()
                )
            }
            val trimmed = nameDraft.trim()
            if (trimmed.isNotEmpty() && trimmed != project.name) {
                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                    Text(
                        text = "保存名称",
                        fontSize = 12.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = Color.White,
                        modifier = Modifier
                            .clip(CircleShape)
                            .background(palette.brandAccent)
                            .clickable {
                                val duplicate = allProjects.any {
                                    it.id != project.id && it.name.equals(trimmed, ignoreCase = true)
                                }
                                if (duplicate) {
                                    appState.showToast("当前主机已存在同名项目")
                                } else {
                                    scope.launch {
                                        controller.updateProject(
                                            projectId = project.id,
                                            topLevelPatches = mapOf(2 to AgentCodec.encodeProtoStringField(2, trimmed)),
                                            rename = true,
                                            optimistic = { it.copy(name = trimmed) }
                                        )
                                    }
                                }
                            }
                            .padding(horizontal = 14.dp, vertical = 6.dp)
                    )
                }
            }
        }
    }

    // 2. 项目级权限策略覆盖（Permissions）
    val ps = project.settings
    SettingSectionBlock(title = "项目权限覆盖（Permissions）") {
        SettingsSegmentedRow(
            label = "安全预设",
            options = listOf(0 to "默认/全局", 2 to "请求审批", 6 to "自动", 3 to "Turbo"),
            selectedKey = when (ps.permissionPreset) {
                2, 3, 6 -> ps.permissionPreset
                else -> 0
            },
            onSelect = { v ->
                scope.launch {
                    controller.updateProject(
                        projectId = project.id,
                        settingsPatches = mapOf(8 to AgentCodec.encodeProtoInt32Field(8, v)),
                        optimistic = { it.copy(settings = it.settings.copy(permissionPreset = v)) }
                    )
                }
            }
        )
        GroupDivider()
        SettingsSegmentedRow(
            label = "终端命令自动执行",
            options = listOf(0 to "跟随全局", 1 to "关闭", 2 to "自动决策", 3 to "始终自动"),
            selectedKey = when (ps.autoExecutionPolicy) {
                1, 2, 3 -> ps.autoExecutionPolicy
                else -> 0
            },
            onSelect = { v ->
                scope.launch {
                    controller.updateProject(
                        projectId = project.id,
                        settingsPatches = mapOf(4 to AgentCodec.encodeProtoInt32Field(4, v)),
                        optimistic = { it.copy(settings = it.settings.copy(autoExecutionPolicy = v)) }
                    )
                }
            }
        )
        GroupDivider()
        SettingsSegmentedRow(
            label = "工作区外文件访问",
            options = listOf(0 to "跟随全局", 1 to "允许", 2 to "询问", 3 to "禁用"),
            selectedKey = when (ps.fileAccessPolicy) {
                1, 2, 3 -> ps.fileAccessPolicy
                else -> 0
            },
            onSelect = { v ->
                scope.launch {
                    controller.updateProject(
                        projectId = project.id,
                        settingsPatches = mapOf(1 to AgentCodec.encodeProtoInt32Field(1, v)),
                        optimistic = { it.copy(settings = it.settings.copy(fileAccessPolicy = v)) }
                    )
                }
            }
        )
        GroupDivider()
        SettingsSegmentedRow(
            label = "联网访问策略",
            options = listOf(0 to "跟随全局", 1 to "允许", 2 to "询问", 3 to "禁用"),
            selectedKey = when (ps.internetPolicy) {
                1, 2, 3 -> ps.internetPolicy
                else -> 0
            },
            onSelect = { v ->
                scope.launch {
                    controller.updateProject(
                        projectId = project.id,
                        settingsPatches = mapOf(2 to AgentCodec.encodeProtoInt32Field(2, v)),
                        optimistic = { it.copy(settings = it.settings.copy(internetPolicy = v)) }
                    )
                }
            }
        )
        GroupDivider()
        SettingsSwitchRow(
            title = "启用项目终端沙盒隔离",
            subtitle = "覆写当前项目命令执行的沙盒限制",
            checked = ps.sandboxMode == true,
            onCheckedChange = { checked ->
                scope.launch {
                    controller.updateProject(
                        projectId = project.id,
                        settingsPatches = mapOf(3 to AgentCodec.encodeProtoBoolField(3, checked)),
                        optimistic = { it.copy(settings = it.settings.copy(sandboxMode = checked)) }
                    )
                }
            }
        )
    }

    // 3. 项目独立站点访问规则
    SiteRulesEditorBlock(
        title = "项目站点规则（Project URL rules）",
        subtitle = "仅对当前项目生效的网页读取与脚本执行域名权限",
        grants = project.permissionGrants,
        onUpdateGrants = { nextGrants ->
            scope.launch {
                controller.updateProject(
                    projectId = project.id,
                    updatedGrants = nextGrants,
                    optimistic = { it.copy(permissionGrants = nextGrants) }
                )
            }
        }
    )

    // 4. 项目终端初始化脚本
    SettingSectionBlock(title = "项目初始化脚本") {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(14.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(10.dp))
                    .background(palette.pillBackground)
                    .padding(horizontal = 12.dp, vertical = 10.dp)
            ) {
                if (scriptDraft.isEmpty()) {
                    Text(
                        text = "留空则继承全局脚本",
                        fontSize = 13.sp,
                        color = palette.tertiaryText
                    )
                }
                BasicTextField(
                    value = scriptDraft,
                    onValueChange = { scriptDraft = it },
                    textStyle = TextStyle(
                        fontSize = 13.sp,
                        fontFamily = FontFamily.Monospace,
                        color = palette.primaryText
                    ),
                    cursorBrush = SolidColor(palette.brandAccent),
                    modifier = Modifier.fillMaxWidth()
                )
            }
            if (scriptDraft != ps.shellSetupScript) {
                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                    Text(
                        text = "保存脚本",
                        fontSize = 12.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = Color.White,
                        modifier = Modifier
                            .clip(CircleShape)
                            .background(palette.brandAccent)
                            .clickable {
                                scope.launch {
                                    controller.updateProject(
                                        projectId = project.id,
                                        settingsPatches = mapOf(7 to AgentCodec.encodeProtoStringField(7, scriptDraft)),
                                        optimistic = { it.copy(settings = it.settings.copy(shellSetupScript = scriptDraft)) }
                                    )
                                }
                            }
                            .padding(horizontal = 14.dp, vertical = 6.dp)
                    )
                }
            }
        }
    }

    // 5. 工作区路径只读展示
    SettingSectionBlock(title = "关联工作区目录（Folders）") {
        if (project.folderUris.isEmpty()) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 16.dp, vertical = 14.dp)
            ) {
                Text(
                    text = "暂无关联工作区路径",
                    fontSize = 13.sp,
                    color = palette.tertiaryText
                )
            }
        } else {
            project.folderUris.forEachIndexed { idx, uri ->
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 16.dp, vertical = 12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    Icon(
                        imageVector = Icons.Outlined.Folder,
                        contentDescription = null,
                        tint = palette.secondaryText,
                        modifier = Modifier.size(18.dp)
                    )
                    Text(
                        text = uri,
                        fontSize = 12.sp,
                        fontFamily = FontFamily.Monospace,
                        color = palette.primaryText,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis
                    )
                }
                if (idx < project.folderUris.lastIndex) {
                    GroupDivider()
                }
            }
        }
    }

    // 6. 归档与危险操作
    SettingSectionBlock(title = "项目状态管理") {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .clickable {
                    val targetArchived = !project.archived
                    scope.launch {
                        controller.updateProject(
                            projectId = project.id,
                            topLevelPatches = mapOf(13 to AgentCodec.encodeProtoBoolField(13, targetArchived)),
                            optimistic = { it.copy(archived = targetArchived) }
                        )
                    }
                }
                .padding(horizontal = 16.dp, vertical = 14.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Icon(
                imageVector = if (project.archived) Icons.Outlined.Unarchive else Icons.Outlined.Archive,
                contentDescription = null,
                tint = palette.primaryText,
                modifier = Modifier.size(19.dp)
            )
            Text(
                text = if (project.archived) "取消归档项目" else "归档此项目",
                fontSize = 14.5.sp,
                fontWeight = FontWeight.Medium,
                color = palette.primaryText
            )
        }
        GroupDivider()
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .clickable { showDeleteConfirm = true }
                .padding(horizontal = 16.dp, vertical = 14.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Icon(
                imageVector = Icons.Outlined.DeleteOutline,
                contentDescription = null,
                tint = palette.statusRed,
                modifier = Modifier.size(19.dp)
            )
            Text(
                text = "删除项目配置",
                fontSize = 14.5.sp,
                fontWeight = FontWeight.Medium,
                color = palette.statusRed
            )
        }
    }

    if (showDeleteConfirm) {
        AlertDialog(
            onDismissRequest = { showDeleteConfirm = false },
            containerColor = palette.sheetBackground,
            title = {
                Text(
                    text = "删除项目「${project.name.ifEmpty { project.id }}」？",
                    fontSize = 17.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = palette.primaryText
                )
            },
            text = {
                Text(
                    text = "仅从电脑端移除该项目配置索引，不会删除磁盘上的本地源码文件。",
                    fontSize = 13.5.sp,
                    color = palette.secondaryText
                )
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        showDeleteConfirm = false
                        scope.launch {
                            if (controller.deleteProject(project.id)) {
                                onDeleted()
                            }
                        }
                    }
                ) {
                    Text(text = "确认删除", color = palette.statusRed, fontWeight = FontWeight.SemiBold)
                }
            },
            dismissButton = {
                TextButton(onClick = { showDeleteConfirm = false }) {
                    Text(text = "取消", color = palette.secondaryText)
                }
            }
        )
    }
}

@Composable
private fun FeedbackSettingDetail(
    appState: AppState,
    controller: RemoteWorkspaceController
) {
    val palette = LocalAgyPalette.current
    val context = LocalContext.current
    var category by remember { mutableStateOf("Bug 反馈") }
    var issueTitle by remember { mutableStateOf("") }
    var feedbackBody by remember { mutableStateOf("") }

    fun buildSanitizedBody(): String = buildString {
        appendLine("## 问题描述 / 建议内容")
        appendLine(feedbackBody.trim().ifEmpty { "（请补充具体现象、复现步骤或期望效果）" })
        appendLine()
        appendLine("## 客户端运行环境（已自动脱敏）")
        appendLine("- 客户端版本：${BuildConfig.VERSION_DISPLAY}")
        appendLine("- 系统与机型：Android ${Build.VERSION.RELEASE} / ${Build.MANUFACTURER} ${Build.MODEL}")
        appendLine("- 工作台模式：${if (appState.useNativeWorkspace) "原生极速模式" else "网页工作台"}")
        appendLine("- 外观主题：${appState.appColorScheme.label}")
        appendLine("- 远程主机连接：${if (controller.selectedInstanceOnline) "在线" else "离线"}")
    }

    fun openExternalUrl(url: String, fallbackCopyText: String? = null) {
        val launched = runCatching {
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
        }.isSuccess
        if (!launched) {
            val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
            cm?.setPrimaryClip(ClipData.newPlainText("GitHub反馈", fallbackCopyText ?: url))
            appState.showToast("未检测到可用浏览器，已复制内容到剪贴板")
        }
    }

    SettingSectionBlock(title = "前往 GitHub 提交 Issue") {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(14.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Text(
                text = "遇到任何交互缺陷、同步异常或改进想法，欢迎直接通过 GitHub Issues 向作者反馈。",
                fontSize = 12.5.sp,
                color = palette.secondaryText,
                lineHeight = 18.sp
            )

            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                listOf("Bug 反馈", "功能建议", "体验优化").forEach { tag ->
                    val active = category == tag
                    Text(
                        text = tag,
                        fontSize = 12.5.sp,
                        fontWeight = FontWeight.Medium,
                        color = if (active) Color.White else palette.secondaryText,
                        modifier = Modifier
                            .clip(CircleShape)
                            .background(if (active) palette.brandAccent else palette.pillBackground)
                            .clickable { category = tag }
                            .padding(horizontal = 12.dp, vertical = 6.dp)
                    )
                }
            }

            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(10.dp))
                    .background(palette.pillBackground)
                    .padding(horizontal = 12.dp, vertical = 10.dp)
            ) {
                if (issueTitle.isEmpty()) {
                    Text(
                        text = "Issue 标题（选填，例如：设置同步异常）",
                        fontSize = 13.sp,
                        color = palette.tertiaryText,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
                BasicTextField(
                    value = issueTitle,
                    onValueChange = { issueTitle = it },
                    singleLine = true,
                    textStyle = TextStyle(
                        fontSize = 13.5.sp,
                        color = palette.primaryText
                    ),
                    cursorBrush = SolidColor(palette.brandAccent),
                    modifier = Modifier.fillMaxWidth()
                )
            }

            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(108.dp)
                    .clip(RoundedCornerShape(12.dp))
                    .background(palette.pillBackground)
                    .padding(12.dp)
            ) {
                if (feedbackBody.isEmpty()) {
                    Text(
                        text = "请描述遇到的问题现象、复现步骤或优化建议...",
                        fontSize = 13.5.sp,
                        color = palette.tertiaryText
                    )
                }
                BasicTextField(
                    value = feedbackBody,
                    onValueChange = { feedbackBody = it },
                    textStyle = TextStyle(
                        fontSize = 13.5.sp,
                        color = palette.primaryText,
                        lineHeight = 20.sp
                    ),
                    cursorBrush = SolidColor(palette.brandAccent),
                    modifier = Modifier.fillMaxSize()
                )
            }

            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(12.dp))
                    .background(palette.brandAccent)
                    .clickable {
                        val finalTitle = "[$category] ${issueTitle.trim().ifEmpty { "安卓客户端反馈" }}"
                        val bodyText = buildSanitizedBody()
                        val encodedTitle = URLEncoder.encode(finalTitle, "UTF-8")
                        val encodedBody = URLEncoder.encode(bodyText, "UTF-8")
                        val issueUrl = "$REPO_GITHUB_NEW_ISSUE_URL?title=$encodedTitle&body=$encodedBody"
                        openExternalUrl(issueUrl, "$finalTitle\n\n$bodyText")
                    }
                    .padding(vertical = 12.dp),
                horizontalArrangement = Arrangement.Center,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    text = "前往 GitHub 提 Issue",
                    fontSize = 14.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = Color.White
                )
                Spacer(modifier = Modifier.width(6.dp))
                Icon(
                    imageVector = Icons.AutoMirrored.Outlined.OpenInNew,
                    contentDescription = null,
                    tint = Color.White,
                    modifier = Modifier.size(16.dp)
                )
            }
        }

        GroupDivider()
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .clickable {
                    val content = "[${category}] ${issueTitle.trim().ifEmpty { "安卓客户端反馈" }}\n\n${buildSanitizedBody()}"
                    val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                    cm?.setPrimaryClip(ClipData.newPlainText("GitHub反馈", content))
                    appState.showToast("已复制脱敏诊断信息到剪贴板")
                }
                .padding(horizontal = 16.dp, vertical = 13.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                text = "复制脱敏诊断信息",
                fontSize = 13.5.sp,
                color = palette.primaryText,
                modifier = Modifier.weight(1f)
            )
            Text(
                text = "手动粘贴用",
                fontSize = 12.sp,
                color = palette.tertiaryText
            )
        }

        GroupDivider()
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .clickable { openExternalUrl(REPO_GITHUB_URL) }
                .padding(horizontal = 16.dp, vertical = 13.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Text(
                text = "打开开源仓库主页",
                fontSize = 13.5.sp,
                color = palette.brandAccent,
                modifier = Modifier.weight(1f)
            )
            Text(
                text = "p2003722/antiproxy",
                fontSize = 12.sp,
                fontFamily = FontFamily.Monospace,
                color = palette.tertiaryText
            )
            Icon(
                imageVector = Icons.AutoMirrored.Outlined.OpenInNew,
                contentDescription = null,
                tint = palette.brandAccent,
                modifier = Modifier.size(16.dp)
            )
        }
    }
}

@Composable
private fun SettingSectionBlock(
    title: String,
    content: @Composable ColumnScope.() -> Unit
) {
    val palette = LocalAgyPalette.current
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(
            text = title,
            fontSize = 12.sp,
            fontWeight = FontWeight.Medium,
            color = palette.secondaryText,
            modifier = Modifier.padding(horizontal = 4.dp)
        )
        SettingsGroupCard(content = content)
    }
}

@Composable
internal fun SettingsGroupCard(content: @Composable ColumnScope.() -> Unit) {
    val palette = LocalAgyPalette.current
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(16.dp))
            .background(palette.surfaceGroup)
            .border(0.5.dp, palette.border, RoundedCornerShape(16.dp)),
        content = content
    )
}

@Composable
private fun GroupDivider() {
    val palette = LocalAgyPalette.current
    HorizontalDivider(
        thickness = 0.5.dp,
        color = palette.divider,
        modifier = Modifier.padding(horizontal = 16.dp)
    )
}

@Composable
private fun SettingsSwitchRow(
    title: String,
    subtitle: String = "",
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit
) {
    val palette = LocalAgyPalette.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable { onCheckedChange(!checked) }
            .padding(horizontal = 16.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
                text = title,
                fontSize = 14.5.sp,
                color = palette.primaryText
            )
            if (subtitle.isNotEmpty()) {
                Text(
                    text = subtitle,
                    fontSize = 11.5.sp,
                    color = palette.tertiaryText,
                    lineHeight = 16.sp
                )
            }
        }
        Switch(
            checked = checked,
            onCheckedChange = onCheckedChange
        )
    }
}

@Composable
private fun SettingsInfoRow(title: String, value: String) {
    val palette = LocalAgyPalette.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Text(
            text = title,
            fontSize = 14.5.sp,
            color = palette.primaryText,
            modifier = Modifier.weight(1f)
        )
        Text(
            text = value,
            fontSize = 13.sp,
            color = palette.secondaryText,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.widthIn(max = 180.dp)
        )
    }
}

@Composable
private fun <T> SettingsSegmentedRow(
    label: String,
    options: List<Pair<T, String>>,
    selectedKey: T,
    onSelect: (T) -> Unit
) {
    val palette = LocalAgyPalette.current
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Text(
            text = label,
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
            options.forEach { (key, title) ->
                val active = key == selectedKey
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .clip(RoundedCornerShape(8.dp))
                        .background(
                            if (active) palette.surfaceGroup else palette.pillBackground.copy(alpha = 0f)
                        )
                        .clickable { onSelect(key) }
                        .padding(vertical = 7.dp),
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        text = title,
                        fontSize = 12.sp,
                        fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal,
                        color = if (active) palette.primaryText else palette.secondaryText,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
            }
        }
    }
}
