package top.pengyg.antiproxy.protocol

/**
 * Boq HTTP 中继及 Antigravity LanguageServer 强类型领域模型（纯 Kotlin）
 */
object InstanceStatus {
    const val UNSPECIFIED = 0
    const val CONNECTED = 1
    const val DISCONNECTED = 2
    const val IDLE = 3
}

object CascadeRunStatus {
    const val UNSPECIFIED = 0
    const val IDLE = 1
    const val RUNNING = 2
    const val CANCELING = 3
    const val BUSY = 4
}

object CortexStepStatus {
    const val UNSPECIFIED = 0
    const val PENDING = 1
    const val RUNNING = 2
    const val DONE = 3
    const val INVALID = 4
    const val CLEARED = 5
    const val CANCELED = 6
    const val ERROR = 7
    const val GENERATING = 8
    const val WAITING = 9
    const val QUEUED = 11
    const val INTERRUPTED = 12
}

object PermissionScope {
    const val UNSPECIFIED = 0
    const val ONCE = 1
    const val CONVERSATION = 2
    const val WORKSPACE = 3
    const val GLOBAL = 4
    const val PROJECT = 5
}

object TaskBoundaryMode {
    const val UNSPECIFIED = 0
    const val PLANNING = 1
    const val EXECUTION = 2
    const val VERIFICATION = 3
}

object CortexTrajectoryType {
    const val UNSPECIFIED = 0
    const val CASCADE = 4
    const val INTERACTIVE_CASCADE = 17
    const val BROWSER = 20
    const val SIDE_QUESTION = 22
    const val COMMIT_MESSAGE_GENERATION = 23
}

object CortexTrajectorySource {
    const val UNSPECIFIED = 0
    const val SUBAGENT = 16
    const val JETBOX = 18
    const val AGENT_API = 19
    const val CIDER = 20
}

data class RemoteInstance(
    val uuid: String,
    val name: String,
    val version: String,
    val supportsChunking: Boolean,
    val webrtcMeshReady: Boolean,
    val status: Int,
    val lastUpdatedSec: Long
)

data class PermissionGrantsInfo(
    val allow: List<String> = emptyList(),
    val deny: List<String> = emptyList(),
    val ask: List<String> = emptyList()
)

enum class SiteRuleMode(val label: String) {
    ALLOW("允许"),
    ASK("询问"),
    DENY("拒绝")
}

data class BrowserSiteRule(
    val host: String,
    val mode: SiteRuleMode
)

private val BROWSER_SITE_RULE_REGEX = Regex("^(read_url|execute_url)\\((.+)\\)$")

fun normalizeBrowserSiteTarget(raw: String): String {
    var s = raw.trim()
    if (s.startsWith("https://", ignoreCase = true)) {
        s = s.substring(8)
    } else if (s.startsWith("http://", ignoreCase = true)) {
        s = s.substring(7)
    }
    return s.trimEnd('/').trim()
}

fun extractBrowserSiteRules(grants: PermissionGrantsInfo): List<BrowserSiteRule> {
    val merged = LinkedHashMap<String, Pair<String, SiteRuleMode>>()
    fun rank(mode: SiteRuleMode): Int = when (mode) {
        SiteRuleMode.ALLOW -> 0
        SiteRuleMode.ASK -> 1
        SiteRuleMode.DENY -> 2
    }
    fun ingest(entries: List<String>, mode: SiteRuleMode) {
        for (raw in entries) {
            val m = BROWSER_SITE_RULE_REGEX.matchEntire(raw.trim()) ?: continue
            val host = m.groupValues[2].trim()
            if (host.isEmpty()) continue
            val key = host.lowercase()
            val prev = merged[key]
            if (prev == null || rank(mode) > rank(prev.second)) {
                merged[key] = (prev?.first ?: host) to mode
            }
        }
    }
    ingest(grants.allow, SiteRuleMode.ALLOW)
    ingest(grants.ask, SiteRuleMode.ASK)
    ingest(grants.deny, SiteRuleMode.DENY)
    return merged.values
        .map { (host, mode) -> BrowserSiteRule(host = host, mode = mode) }
        .sortedWith(compareBy<BrowserSiteRule> { it.mode.ordinal }.thenBy { it.host.lowercase() })
}

fun applyBrowserSiteRule(
    grants: PermissionGrantsInfo,
    rawHost: String,
    newMode: SiteRuleMode?
): PermissionGrantsInfo {
    val host = normalizeBrowserSiteTarget(rawHost)
    if (host.isEmpty()) return grants
    fun stripHost(entries: List<String>): List<String> =
        entries.filterNot { entry ->
            val m = BROWSER_SITE_RULE_REGEX.matchEntire(entry.trim())
            m != null && m.groupValues[2].trim().equals(host, ignoreCase = true)
        }
    val allowList = stripHost(grants.allow).toMutableList()
    val askList = stripHost(grants.ask).toMutableList()
    val denyList = stripHost(grants.deny).toMutableList()
    if (newMode != null) {
        val added = listOf("read_url($host)", "execute_url($host)")
        when (newMode) {
            SiteRuleMode.ALLOW -> allowList.addAll(added)
            SiteRuleMode.ASK -> askList.addAll(added)
            SiteRuleMode.DENY -> denyList.addAll(added)
        }
    }
    return PermissionGrantsInfo(
        allow = allowList.distinct(),
        deny = denyList.distinct(),
        ask = askList.distinct()
    )
}

data class ProjectSettingsInfo(
    val fileAccessPolicy: Int = 0,
    val internetPolicy: Int = 0,
    val sandboxMode: Boolean? = null,
    val autoExecutionPolicy: Int = 0,
    val artifactReviewMode: Int = 0,
    val shellSetupScript: String = "",
    val permissionPreset: Int = 0
)

data class RemoteProjectInfo(
    val id: String,
    val name: String,
    val updatedAtSec: Long,
    val isWorkspaceOnly: Boolean,
    val archived: Boolean,
    val backendType: Int,
    val folderUris: List<String> = emptyList(),
    val permissionGrants: PermissionGrantsInfo = PermissionGrantsInfo(),
    val settings: ProjectSettingsInfo = ProjectSettingsInfo(),
    val rawProjectBytes: ByteArray = ByteArray(0),
    val rawPermissionGrantsWrapperBytes: ByteArray = ByteArray(0),
    val rawSettingsBytes: ByteArray = ByteArray(0)
)

data class ContextWindowSpec(
    val name: String,
    val description: String,
    val expensive: Boolean
)

data class RemoteModelOption(
    val label: String,
    val modelId: String,
    val modelEnum: Int,
    val aliasEnum: Int,
    val disabled: Boolean,
    val isRecommended: Boolean,
    val supportsImages: Boolean,
    val remainingFraction: Float,
    val description: String,
    val tagTitle: String = "",
    val tagDescription: String = "",
    val contextWindowOptions: List<ContextWindowSpec> = emptyList(),
    val isPremium: Boolean = false,
    val provider: Int = 0,
    val hasQuotaInfo: Boolean = false,
    val quotaResetTimeSec: Long = 0L
)

data class QuotaSummaryBucketInfo(
    val bucketId: String,
    val displayName: String,
    val window: String,
    val remainingFraction: Float?,
    val remainingAmount: Long?,
    val resetTimeSec: Long,
    val description: String,
    val disabled: Boolean
)

data class QuotaSummaryGroupInfo(
    val displayName: String,
    val description: String,
    val buckets: List<QuotaSummaryBucketInfo>
)

data class ThinkingLevelOption(
    val suffix: String,
    val displayName: String
)

data class ModelVariantGroup(
    val groupKey: String,
    val displayName: String,
    val defaultThinkingSuffix: String,
    val thinkingLevels: List<ThinkingLevelOption>
)

data class ModelSortGroup(
    val groupName: String,
    val modelLabels: List<String>
)

data class ModelSortSection(
    val name: String,
    val groups: List<ModelSortGroup>
)

data class ModelVariantChoice(
    val effortKey: String,
    val effortLabel: String,
    val option: RemoteModelOption
)

data class ModelFamilyItem(
    val familyKey: String,
    val displayName: String,
    val groupName: String,
    val defaultOption: RemoteModelOption,
    val variants: List<ModelVariantChoice>
)

enum class ModelChildLayout {
    LIST,
    CHIPS
}

/**
 * 完整模型选择状态（覆盖普通模型、思考深度、Orchestrator 规划/执行组合及上下文窗口）
 */
data class ModelSelection(
    val primaryModel: RemoteModelOption,
    val displayPath: List<String>,
    val compactBadge: String,
    val isOrchestrator: Boolean = false,
    val orchestratorPlanner: RemoteModelOption? = null,
    val orchestratorExecutor: RemoteModelOption? = null,
    val contextWindowName: String = ""
) {
    val effectivePlanModel: RemoteModelOption
        get() = orchestratorPlanner ?: primaryModel

    val selectionKey: String
        get() {
            val primaryKey = primaryModel.modelId.ifEmpty { primaryModel.label }
            val plannerKey = orchestratorPlanner?.let { it.modelId.ifEmpty { it.label } }.orEmpty()
            return "${if (isOrchestrator) "orch" else "std"}|$primaryKey|$plannerKey|$contextWindowName"
        }
}

/**
 * 通用多级模型菜单树节点（支持 1/2/3/4/N 级任意嵌套，无层数硬编码上限）
 */
sealed class ModelMenuNode {
    abstract val nodeKey: String
    abstract val title: String
    abstract val subtitle: String
    abstract val badgeText: String
    abstract val badgeDescription: String
    abstract val quotaFraction: Float?
    abstract val quotaResetTimeSec: Long
    abstract val groupName: String

    data class Branch(
        override val nodeKey: String,
        override val title: String,
        override val subtitle: String = "",
        override val badgeText: String = "",
        override val badgeDescription: String = "",
        override val quotaFraction: Float? = null,
        override val quotaResetTimeSec: Long = 0L,
        override val groupName: String = "",
        val childSectionTitle: String = "",
        val childLayout: ModelChildLayout = ModelChildLayout.LIST,
        val children: List<ModelMenuNode>,
        val defaultSelection: ModelSelection? = null
    ) : ModelMenuNode()

    data class Leaf(
        override val nodeKey: String,
        override val title: String,
        override val subtitle: String = "",
        override val badgeText: String = "",
        override val badgeDescription: String = "",
        override val quotaFraction: Float? = null,
        override val quotaResetTimeSec: Long = 0L,
        override val groupName: String = "",
        val selection: ModelSelection
    ) : ModelMenuNode()
}

fun ModelMenuNode.containsSelection(key: String): Boolean {
    if (key.isEmpty()) return false
    return when (this) {
        is ModelMenuNode.Leaf -> selection.selectionKey == key
        is ModelMenuNode.Branch -> children.any { it.containsSelection(key) }
    }
}

fun ModelMenuNode.findActiveLeaf(key: String): ModelMenuNode.Leaf? {
    if (key.isEmpty()) return null
    return when (this) {
        is ModelMenuNode.Leaf -> if (selection.selectionKey == key) this else null
        is ModelMenuNode.Branch -> {
            for (c in children) {
                val found = c.findActiveLeaf(key)
                if (found != null) return found
            }
            null
        }
    }
}

fun ModelMenuNode.firstLeafSelection(): ModelSelection? = when (this) {
    is ModelMenuNode.Leaf -> selection
    is ModelMenuNode.Branch -> defaultSelection ?: children.firstNotNullOfOrNull { it.firstLeafSelection() }
}

data class UserStatusInfo(
    var isPro: Boolean = false,
    var name: String = "",
    var email: String = "",
    var profilePictureUrl: String = "",
    var tierName: String = "",
    var planName: String = "",
    var availableAiCredits: Long = 0L,
    var usedPromptCredits: Long = 0L,
    var usedFlowCredits: Long = 0L,
    var models: List<RemoteModelOption> = emptyList(),
    var modelSorts: List<ModelSortSection> = emptyList(),
    var groupedModels: List<ModelVariantGroup> = emptyList()
)

data class RemoteUserSettings(
    val autoExecutionPolicy: Int = 0,
    val allowNonWorkspaceFiles: Boolean = false,
    val allowGitignoreFiles: Boolean = false,
    val enableTerminalSandbox: Boolean = false,
    val sandboxAllowNetwork: Boolean = false,
    val internetAccessPolicy: Int = 0,
    val themeMode: Int = 0,
    val browserJsExecutionPolicy: Int = 0,
    val remoteControlEnabled: Boolean = false,
    val useAiCredits: Boolean = false,
    val conversationWidth: Int = 1,
    val remoteControlHostname: String = "",
    val queuedMessageDeliveryStrategy: Int = 0,
    val enableNotifications: Boolean = true,
    val shellSetupScript: String = "",
    val enableSounds: Boolean = true,
    val cliRemoteControlHostname: String = "",
    val terminalPlacement: Int = 1,
    val agentSoundVolume: Int = 50,
    val verboseConversationSteps: Boolean = false,
    val contextUsageIndicatorEnabled: Boolean = true,
    val artifactWidth: Int = 1,
    val contrastLevel: Int = 1,
    val guidedModelSelection: Boolean = false,
    val nativeMemoryEnabled: Boolean = true,
    val globalPermissionGrants: PermissionGrantsInfo = PermissionGrantsInfo()
)

data class JetboxStateSnapshot(
    val rawStateBytes: ByteArray = ByteArray(0),
    val rawAppStateBytes: ByteArray = ByteArray(0),
    val rawUserConfigBytes: ByteArray = ByteArray(0),
    val rawUserSettingsBytes: ByteArray = ByteArray(0),
    val userSettings: RemoteUserSettings = RemoteUserSettings()
)

enum class InteractionKind {
    RUN_COMMAND,
    SEND_COMMAND_INPUT,
    FILE_PERMISSION,
    PERMISSION,
    ASK_QUESTION,
    APPROVAL,
    OTHER
}

data class AskQuestionOptionItem(
    val id: String,
    val text: String
)

data class AskQuestionEntryInfo(
    val question: String,
    val options: List<AskQuestionOptionItem>,
    val isMultiSelect: Boolean,
    val selectedOptionIds: List<String> = emptyList(),
    val writeInResponse: String = "",
    val skipped: Boolean = false
)

data class AskQuestionAnswer(
    val selectedOptionIds: List<String> = emptyList(),
    val writeInResponse: String = "",
    val skipped: Boolean = false
)

data class PendingInteractionInfo(
    val kind: InteractionKind,
    var stepIndex: Int,
    val title: String,
    var detail: String,
    var proposedCommand: String,
    val targetPath: String,
    val reason: String,
    val actionDescription: String,
    val askQuestions: List<AskQuestionEntryInfo> = emptyList()
)

enum class ChecklistStatus {
    PENDING,
    IN_PROGRESS,
    DONE,
    SKIPPED,
    FAILED
}

data class ChecklistStepItem(
    val title: String,
    val status: ChecklistStatus
)

data class TaskBoundaryInfo(
    val taskName: String,
    val taskStatus: String,
    val taskSummary: String,
    val mode: Int,
    val deltaSummary: String
)

data class ContextWindowUsageInfo(
    val estimatedTokensUsed: Int,
    val maxContextTokens: Int,
    val estimatedAfterCompaction: Boolean
)

data class ExecutionStatusInfo(
    val initialization: String = "",
    val modelAttempt: Int = 0,
    val modelMaxAttempts: Int = 0
)

data class BackgroundTaskInfo(
    val taskId: String,
    val toolName: String,
    val toolSummary: String,
    val description: String,
    val stepIndex: Int,
    val isDaemon: Boolean
)

data class TurnHeaderInfo(
    val index: Int,
    val startStepIndex: Int,
    val startTimeSec: Long
)

data class SubagentSpecInfo(
    val typeName: String = "",
    val role: String = "",
    val initialPrompt: String = "",
    val modelEnum: Int = 0,
    val modelTier: Int = 0,
    val modelOption: String = ""
)

data class SubagentInvocationItem(
    val conversationId: String = "",
    val typeName: String = "",
    val role: String = "",
    val prompt: String = "",
    val taskName: String = "",
    val modelEnum: Int = 0,
    val modelTier: Int = 0,
    val modelOption: String = "",
    val isBrowser: Boolean = false
)

data class ObservedModelConfig(
    val planModelEnum: Int = 0,
    val requestedModelEnum: Int = 0,
    val requestedAliasEnum: Int = 0,
    val modelName: String = "",
    val executionModelEnum: Int = 0,
    val contextWindow: String = "",
    val generatorModelEnum: Int = 0
) {
    val hasAnySignal: Boolean
        get() = planModelEnum > 0 ||
            requestedModelEnum > 0 ||
            requestedAliasEnum > 0 ||
            modelName.isNotEmpty() ||
            executionModelEnum > 0 ||
            generatorModelEnum > 0
}

data class ConversationSummary(
    var cascadeId: String,
    var summary: String = "",
    var stepCount: Int = 0,
    var status: Int = CascadeRunStatus.UNSPECIFIED,
    var lastModifiedSec: Long = 0L,
    var createdSec: Long = 0L,
    var trajectoryId: String = "",
    var workspaceName: String = "",
    var workspaceUri: String = "",
    var branchName: String = "",
    var projectId: String = "",
    var waitingCount: Int = 0,
    var hasRunningSubagents: Boolean = false,
    var annotationTitle: String = "",
    var archived: Boolean = false,
    var pinned: Boolean = false,
    var lastUserViewSec: Long = 0L,
    var markedAsUnread: Boolean = false,
    var planExecute: Boolean = false,
    var parentConversationId: String = "",
    var rootConversationId: String = "",
    var subagentSpec: SubagentSpecInfo? = null,
    var hideFromConversationList: Boolean = false,
    var sourceToolParentConversationId: String = "",
    var sourceToolTitle: String = "",
    var isBattleModeFork: Boolean = false,
    var nestingDepth: Int = 0,
    var hasActiveChildren: Boolean = false,
    var source: Int = CortexTrajectorySource.UNSPECIFIED,
    var notFullyIdle: Boolean = false,
    var trajectoryType: Int = CortexTrajectoryType.UNSPECIFIED,
    var killed: Boolean = false,
    var backgroundTaskCount: Int = 0,
    var offlineRemoteControlCache: Boolean = false
) {
    val effectiveTitle: String
        get() = annotationTitle.ifBlank { summary }.trim()

    val effectiveParentId: String
        get() = parentConversationId.ifBlank {
            if (hideFromConversationList) sourceToolParentConversationId else ""
        }.trim()

    val isSubagentOrInternal: Boolean
        get() = effectiveParentId.isNotEmpty() ||
            subagentSpec != null ||
            source == CortexTrajectorySource.SUBAGENT ||
            nestingDepth > 0 ||
            isBattleModeFork ||
            trajectoryType == CortexTrajectoryType.SIDE_QUESTION ||
            trajectoryType == CortexTrajectoryType.COMMIT_MESSAGE_GENERATION ||
            trajectoryType == CortexTrajectoryType.BROWSER ||
            hideFromConversationList

    val isVisibleTopLevel: Boolean
        get() = !isSubagentOrInternal &&
            !archived &&
            !(stepCount == 0 && effectiveTitle.isEmpty() && status == CascadeRunStatus.UNSPECIFIED && waitingCount == 0)

    val isWorking: Boolean
        get() = !killed && (
            status == CascadeRunStatus.RUNNING ||
                status == CascadeRunStatus.BUSY ||
                status == CascadeRunStatus.CANCELING ||
                hasRunningSubagents ||
                hasActiveChildren ||
                notFullyIdle
            )

    fun isUnreadCompleted(localViewSec: Long = 0L): Boolean {
        if (isWorking || waitingCount > 0 || offlineRemoteControlCache) return false
        if (markedAsUnread) return true
        val baselineViewSec = maxOf(lastUserViewSec, localViewSec)
        return lastModifiedSec > 0L && lastModifiedSec > baselineViewSec
    }

    val subagentDisplayName: String
        get() = subagentSpec?.role?.ifBlank { null }
            ?: sourceToolTitle.ifBlank { null }
            ?: effectiveTitle.ifBlank { null }
            ?: when (subagentSpec?.typeName?.lowercase()) {
                "browser" -> "浏览器子智能体"
                "research" -> "代码研究子智能体"
                "image-generator" -> "图像生成子智能体"
                else -> subagentSpec?.typeName?.ifBlank { null } ?: "子智能体"
            }
}

enum class StepVisualKind {
    USER_INPUT,
    PLANNER_RESPONSE,
    RUN_COMMAND,
    CODE_ACTION,
    TASK_BOUNDARY,
    ASK_QUESTION,
    CHECKLIST_UPDATE,
    FOCUS_UPDATE,
    SUBAGENT_CALL,
    TOOL_GENERIC
}

data class StepAttachmentInfo(
    val displayName: String,
    val mimeType: String,
    val uri: String = "",
    val thumbnailDataURL: String = "",
    val durationSec: Int = 0
) {
    val isImage: Boolean
        get() = mimeType.startsWith("image/", ignoreCase = true)
    val isAudio: Boolean
        get() = mimeType.startsWith("audio/", ignoreCase = true)
}

data class ConversationStep(
    var stepIndex: Int,
    var stepType: Int = 0,
    var status: Int = CortexStepStatus.UNSPECIFIED,
    var kind: StepVisualKind = StepVisualKind.TOOL_GENERIC,
    var createdAtSec: Long = 0L,
    var toolSummary: String = "",
    var toolAction: String = "",
    var errorMessage: String = "",
    var userText: String = "",
    var attachmentCount: Int = 0,
    var attachments: List<StepAttachmentInfo> = emptyList(),
    var clientMessageId: String = "",
    var isOptimistic: Boolean = false,
    var thinkingText: String = "",
    var thinkingDurationSec: Int = 0,
    var responseText: String = "",
    var toolCallNames: MutableList<String> = mutableListOf(),
    var commandLine: String = "",
    var proposedCommandLine: String = "",
    var cwd: String = "",
    var exitCode: Int? = null,
    var commandOutput: String = "",
    var userRejected: Boolean = false,
    var editInstruction: String = "",
    var editTargetUri: String = "",
    var editAdditions: Int = 0,
    var editDeletions: Int = 0,
    var pendingInteraction: PendingInteractionInfo? = null,
    var taskBoundary: TaskBoundaryInfo? = null,
    var askQuestions: List<AskQuestionEntryInfo> = emptyList(),
    var reviewFiles: List<String> = emptyList(),
    var reviewFileUris: List<String> = emptyList(),
    var genericToolName: String = "",
    var genericTitle: String = "",
    var genericMarkdown: String = "",
    var genericHidden: Boolean = false,
    var checklistItems: List<ChecklistStepItem> = emptyList(),
    var focusText: String = "",
    var detailSubtitle: String = "",
    var subagentCalls: List<SubagentInvocationItem> = emptyList(),
    var userModelConfig: ObservedModelConfig? = null,
    var stepGeneratorModelEnum: Int = 0,
    var stepRequestedModelEnum: Int = 0,
    var stepRequestedAliasEnum: Int = 0
)

data class WaitingStepEntry(
    val stepIndex: Int,
    val step: ConversationStep
)

data class StepsUpdateData(
    val indices: MutableList<Int> = mutableListOf(),
    val steps: MutableList<ConversationStep> = mutableListOf(),
    var totalLength: Int = 0,
    var hasPageBounds: Boolean = false,
    var pageStart: Int = 0,
    var pageEnd: Int = 0
)

data class AgentStateUpdateData(
    var conversationId: String = "",
    var trajectoryId: String = "",
    var status: Int = CascadeRunStatus.UNSPECIFIED,
    var fullyIdle: Boolean = false,
    var stepsUpdate: StepsUpdateData? = null,
    val waitingSteps: MutableList<WaitingStepEntry> = mutableListOf(),
    var contextWindowUsage: ContextWindowUsageInfo? = null,
    var executionStatus: ExecutionStatusInfo? = null,
    var backgroundTasks: List<BackgroundTaskInfo>? = null,
    var turns: List<TurnHeaderInfo>? = null,
    var turnsTotalLength: Int = 0,
    var observedModelConfig: ObservedModelConfig? = null
)

data class SummaryUpdatesBatch(
    val updates: MutableList<ConversationSummary> = mutableListOf(),
    val deletes: MutableList<String> = mutableListOf()
)

data class TurnFileDiff(
    var fileUri: String = "",
    var displayPath: String = "",
    var additions: Int = 0,
    var deletions: Int = 0,
    var originalContents: String = "",
    var modifiedContents: String = "",
    var isArtifactFile: Boolean = false
)

data class TurnDiffData(
    val stepIndex: Int,
    var totalAdditions: Int = 0,
    var totalDeletions: Int = 0,
    val files: MutableList<TurnFileDiff> = mutableListOf()
)

data class UploadedMediaRef(
    val uri: String,
    val mimeType: String,
    val displayName: String
)

data class NativePendingAttachment(
    val id: String,
    val name: String,
    val mime: String,
    val b64: String,
    val thumbnailDataURL: String,
    val isImage: Boolean,
    val durationSec: Int = 0
)

/**
 * 远端文件节点类型（对齐 exa.language_server_pb.FileType）
 */
object RemoteFileType {
    const val UNSPECIFIED = 0
    const val FILE = 1
    const val DIRECTORY = 2
    const val SYMLINK = 3
}

/**
 * LanguageServerService/StatUri 响应模型
 */
data class StatUriResult(
    val fileType: Int = RemoteFileType.UNSPECIFIED,
    val modTimeSec: Long = 0L,
    val normalizedUri: String = "",
    val sizeBytes: Long = 0L,
    val inlineContent: ByteArray? = null,
    val hasInlineContent: Boolean = false
)

/**
 * LanguageServerService/ReadFile 响应模型
 */
data class ReadFileResult(
    val content: ByteArray = ByteArray(0),
    val languageEnum: Int = 0,
    val truncated: Boolean = false
)

/**
 * 解析后的文件链接与行号定位信息
 */
data class ParsedFileLink(
    val rawUrl: String,
    val cleanUri: String,
    val displayPath: String,
    val fileName: String,
    val startLine: Int? = null,
    val endLine: Int? = null
)

/**
 * 远端文件内容渲染分类
 */
enum class RemoteFileContentKind {
    TEXT,
    MARKDOWN,
    IMAGE,
    BINARY,
    DIRECTORY
}

/**
 * 远端文件内置预览弹窗状态
 */
data class RemoteFilePreviewState(
    val isVisible: Boolean = false,
    val link: ParsedFileLink? = null,
    val isLoading: Boolean = false,
    val errorMessage: String? = null,
    val kind: RemoteFileContentKind = RemoteFileContentKind.TEXT,
    val textContent: String = "",
    val rawBytes: ByteArray? = null,
    val mimeType: String = "",
    val sizeBytes: Long = 0L,
    val truncated: Boolean = false,
    val historyStack: List<ParsedFileLink> = emptyList()
)

/**
 * 撤回代码变更预览条目（对齐 exa.language_server_pb.CodeEditRevertPreview）
 */
data class RevertFilePreviewItem(
    val fileUri: String,
    val displayPath: String,
    val actionType: Int = 0
)

/**
 * 撤回/编辑消息确认弹窗状态
 */
data class RevertConfirmDialogState(
    val isVisible: Boolean = false,
    val targetStep: ConversationStep? = null,
    val isEditMode: Boolean = false,
    val isLoadingPreview: Boolean = false,
    val isSubmitting: Boolean = false,
    val affectedFiles: List<RevertFilePreviewItem> = emptyList(),
    val conversationOnly: Boolean = false,
    val errorMessage: String? = null
)
