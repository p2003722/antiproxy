package top.pengyg.antiproxy.protocol

import android.content.Context
import android.util.Log
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import top.pengyg.antiproxy.common.AppConstants
import top.pengyg.antiproxy.model.AppColorScheme
import top.pengyg.antiproxy.model.RemoteAttachment
import top.pengyg.antiproxy.state.AppState
import top.pengyg.antiproxy.util.Haptics
import java.util.UUID

private const val TAG = "AgyRemoteCtrl"

/**
 * 安卓原生远程工作台全局响应式控制器（Compose State 驱动，统筹主机发现、流式对话、模型二级选择、进度组件与审批交互）
 */
class RemoteWorkspaceController(
    context: Context,
    private val appState: AppState,
    getLocalProxyPort: () -> Int?
) {
    private val appContext = context.applicationContext
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val client = BoqHttpClient(getLocalProxyPort)
    private val store = ConversationStore()
    private val optimisticUserSteps = mutableListOf<ConversationStep>()
    private val localAttachmentsByClientId = LinkedHashMap<String, List<StepAttachmentInfo>>()
    private val localAttachmentByUri = LinkedHashMap<String, StepAttachmentInfo>()
    private val attachmentCacheLock = Any()
    private val remoteAttachmentBytesCache = LinkedHashMap<String, ByteArray>(32, 0.75f, true)
    private var remoteAttachmentCacheTotalBytes: Long = 0L
    private val remoteAttachmentFailures = LinkedHashMap<String, Long>()
    private val inFlightAttachmentLoads = mutableMapOf<String, Deferred<ByteArray?>>()

    var isAuthRequired by mutableStateOf(false)
        private set
    var isConnecting by mutableStateOf(false)
        private set
    var errorMessage by mutableStateOf<String?>(null)
        private set

    var instances by mutableStateOf<List<RemoteInstance>>(emptyList())
        private set
    var selectedInstanceUuid by mutableStateOf("")
        private set
    var selectedInstanceName by mutableStateOf("")
        private set
    var selectedInstanceOnline by mutableStateOf(false)
        private set

    var models by mutableStateOf<List<RemoteModelOption>>(emptyList())
        private set
    var modelFamilies by mutableStateOf<List<ModelFamilyItem>>(emptyList())
        private set
    var modelMenuRoots by mutableStateOf<List<ModelMenuNode>>(emptyList())
        private set
    var quotaGroups by mutableStateOf<List<QuotaSummaryGroupInfo>>(emptyList())
        private set
    var selectedModel by mutableStateOf<RemoteModelOption?>(null)
        private set
    var selectedModelSelection by mutableStateOf<ModelSelection?>(null)
        private set

    var userStatus by mutableStateOf(UserStatusInfo())
        private set
    var userAvatarBytes by mutableStateOf<ByteArray?>(null)
        private set
    var remoteUserSettings by mutableStateOf(RemoteUserSettings())
        private set
    var hasLoadedRemoteSettings by mutableStateOf(false)
        private set
    var isSavingRemoteSetting by mutableStateOf(false)
        private set
    var projects by mutableStateOf<List<RemoteProjectInfo>>(emptyList())
        private set
    var isLoadingProjects by mutableStateOf(false)
        private set
    var isSavingProject by mutableStateOf(false)
        private set

    var summaries by mutableStateOf<List<ConversationSummary>>(emptyList())
        private set
    var hasReceivedSummariesSnapshot by mutableStateOf(false)
        private set
    var subagentsByParent by mutableStateOf<Map<String, List<ConversationSummary>>>(emptyMap())
        private set
    var locallyViewedSecByCascade by mutableStateOf<Map<String, Long>>(emptyMap())
        private set
    var activeCascadeId by mutableStateOf("")
        private set
    var activeTitle by mutableStateOf("")
        private set
    var activeWorkspaceUri by mutableStateOf("")
        private set
    var activeRunStatus by mutableIntStateOf(CascadeRunStatus.UNSPECIFIED)
        private set

    var steps by mutableStateOf<List<ConversationStep>>(emptyList())
        private set
    var waitingInteractions by mutableStateOf<List<PendingInteractionInfo>>(emptyList())
        private set
    var totalStepCount by mutableIntStateOf(0)
        private set
    var pageStartIndex by mutableIntStateOf(0)
        private set
    var hasReceivedStateSnapshot by mutableStateOf(false)
        private set
    var stateLoadTimedOut by mutableStateOf(false)
        private set

    var showSubagentSheet by mutableStateOf(false)
        private set
    var inspectedSubagentId by mutableStateOf("")
        private set
    var inspectedSubagentTitle by mutableStateOf("")
        private set
    var inspectedSubagentModelLabel by mutableStateOf("")
        private set
    var inspectedSubagentStatus by mutableIntStateOf(CascadeRunStatus.UNSPECIFIED)
        private set
    var inspectedSubagentSteps by mutableStateOf<List<ConversationStep>>(emptyList())
        private set
    var inspectedSubagentTotalSteps by mutableIntStateOf(0)
        private set
    var inspectedSubagentContextUsage by mutableStateOf<ContextWindowUsageInfo?>(null)
        private set
    var inspectedSubagentWaiting by mutableStateOf<List<PendingInteractionInfo>>(emptyList())
        private set
    var isLoadingSubagent by mutableStateOf(false)
        private set

    var contextWindowUsage by mutableStateOf<ContextWindowUsageInfo?>(null)
        private set
    var executionStatus by mutableStateOf<ExecutionStatusInfo?>(null)
        private set
    var backgroundTasks by mutableStateOf<List<BackgroundTaskInfo>>(emptyList())
        private set
    var activeChecklist by mutableStateOf<List<ChecklistStepItem>>(emptyList())
        private set
    var activeFocusText by mutableStateOf("")
        private set
    var latestTaskBoundary by mutableStateOf<TaskBoundaryInfo?>(null)
        private set
    var turns by mutableStateOf<List<TurnHeaderInfo>>(emptyList())
        private set

    var pendingAttachments by mutableStateOf<List<NativePendingAttachment>>(emptyList())
        private set
    var isSending by mutableStateOf(false)
        private set
    var isLoadingOlder by mutableStateOf(false)
        private set
    var activeDiffData by mutableStateOf<TurnDiffData?>(null)
        private set
    var isLoadingDiff by mutableStateOf(false)
        private set
    var showDiffSheet by mutableStateOf(false)
    var showConversationDrawer by mutableStateOf(false)
    var showDevicePicker by mutableStateOf(false)

    var attachmentCacheVersion by mutableIntStateOf(0)
        private set
    var filePreviewState by mutableStateOf(RemoteFilePreviewState())
        private set
    private var filePreviewJob: Job? = null

    var revertConfirmState by mutableStateOf(RevertConfirmDialogState())
        private set
    var draftPrefillRequest by mutableStateOf<Pair<Long, String>?>(null)
        private set
    private var revertPreviewJob: Job? = null

    private var summariesStream: StreamHandle? = null
    private var agentStateStream: StreamHandle? = null
    private var activeSubscriberId: String = ""

    private val subagentStore = ConversationStore()
    private var subagentStateStream: StreamHandle? = null
    private var subagentStreamSeq = 0
    private var subagentWatchdogJob: Job? = null
    private val manualModelOverrideByCascade = HashMap<String, Pair<ModelSelection, Int>>()

    private var stateConfigStream: StreamHandle? = null
    private var stateConfigSeq = 0
    private var stateConfigRetryJob: Job? = null
    private var stateConfigRetryAttempt = 0
    private var latestJetboxStateSnapshot: JetboxStateSnapshot? = null
    private var loadedAvatarUrl: String = ""
    private var lastSyncedRemoteThemeMode: Int = 0
    private var lastLoadedProjectsInstance: String = ""

    private var summaryStreamSeq = 0
    private var agentStreamSeq = 0
    private var pollJob: Job? = null
    private var summaryRetryJob: Job? = null
    private var summaryWatchdogJob: Job? = null
    private var stateRetryJob: Job? = null
    private var stateWatchdogJob: Job? = null
    private var tailPageJob: Job? = null
    private var flushJob: Job? = null
    private var lastFlushAtMs: Long = 0L
    private var summaryRetryAttempt = 0
    private var stateRetryAttempt = 0
    private var disposed = false

    fun toRemoteAttachments(): List<RemoteAttachment> = pendingAttachments.map { item ->
        RemoteAttachment(
            id = item.id,
            name = item.name,
            isImage = item.isImage,
            thumbnailDataURL = item.thumbnailDataURL
        )
    }

    fun isRunning(): Boolean =
        activeRunStatus == CascadeRunStatus.RUNNING ||
            activeRunStatus == CascadeRunStatus.BUSY ||
            activeRunStatus == CascadeRunStatus.CANCELING

    fun activeConversationSubagents(): List<ConversationSummary> =
        if (activeCascadeId.isEmpty()) emptyList() else subagentsByParent[activeCascadeId].orEmpty()

    fun runningSubagentCount(cascadeId: String): Int =
        subagentsByParent[cascadeId]?.count { it.isWorking } ?: 0

    fun isSummaryUnread(item: ConversationSummary): Boolean {
        if (item.cascadeId == activeCascadeId && !showConversationDrawer) {
            return false
        }
        val localViewSec = locallyViewedSecByCascade[item.cascadeId] ?: 0L
        return item.isUnreadCompleted(localViewSec)
    }

    /**
     * 启动或手动刷新原生工作台连接（有记忆主机/会话时 4 路并发直连，消减串行 RTT 等待）
     */
    suspend fun startOrRefresh() {
        if (disposed) return
        if (!client.hasGoogleSessionCookie()) {
            enterAuthRequired()
            return
        }

        isAuthRequired = false
        errorMessage = null

        val rememberedUuid = appState.lastInstanceUuid
        val rememberedInstName = appState.lastInstanceName
        val rememberedCascade = appState.lastCascadeId
        val rememberedTitle = appState.lastCascadeTitle
        val rememberedSteps = appState.lastCascadeStepCount
        val rememberedWs = appState.lastWorkspaceUri

        val canFastPath = rememberedUuid.isNotEmpty() && selectedInstanceUuid.isEmpty() && summariesStream == null
        if (canFastPath) {
            // 乐观应用记忆上下文并同步并发发起 4 路请求（AgentState + Summaries + Models + ListInstances 校对）
            selectedInstanceUuid = rememberedUuid
            selectedInstanceName = rememberedInstName.ifEmpty { "远程主机" }
            selectedInstanceOnline = true
            if (rememberedCascade.isNotEmpty()) {
                clearConversationUIState(rememberedCascade)
                if (rememberedTitle.isNotEmpty()) {
                    activeTitle = rememberedTitle
                }
                if (rememberedWs.isNotEmpty()) {
                    activeWorkspaceUri = rememberedWs
                }
                store.resetActiveSession(rememberedCascade)
                openAgentStateStream(rememberedUuid, rememberedCascade, hintStepCount = rememberedSteps)
            }
            openSummariesStream(rememberedUuid)
            openJetboxStateStream(rememberedUuid)
            scope.launch { loadUserModels(rememberedUuid) }
            scope.launch { loadProjects(rememberedUuid) }
            Log.i(TAG, "Fast-Path 并发直连已启动: host=$rememberedUuid, cascade=${rememberedCascade.ifEmpty { "none" }}")
        }

        isConnecting = instances.isEmpty() && !canFastPath

        try {
            val list = client.listInstances()
            if (disposed) return
            instances = list
            isConnecting = false
            startInstancePolling()

            if (list.isEmpty()) {
                selectedInstanceUuid = ""
                selectedInstanceName = ""
                selectedInstanceOnline = false
                stopAllStreams()
                return
            }

            val currentMatched = list.firstOrNull { it.uuid == selectedInstanceUuid && isInstanceAvailable(it.status) }
            if (currentMatched != null) {
                selectedInstanceName = currentMatched.name
                selectedInstanceOnline = true
                appState.updateLastInstance(currentMatched.uuid, currentMatched.name)
                appState.recordNativeInstance(currentMatched.uuid, currentMatched.name)
                if (summariesStream == null) {
                    openSummariesStream(currentMatched.uuid)
                }
                if (stateConfigStream == null) {
                    openJetboxStateStream(currentMatched.uuid)
                }
                if (activeCascadeId.isNotEmpty() && agentStateStream == null) {
                    openAgentStateStream(currentMatched.uuid, activeCascadeId, hintStepCount = rememberedSteps)
                }
                return
            }

            val target = pickPreferredInstance(list)
            if (target != null) {
                if (target.uuid != selectedInstanceUuid) {
                    selectInstance(target.uuid)
                } else {
                    selectedInstanceName = target.name
                    selectedInstanceOnline = isInstanceAvailable(target.status)
                    appState.updateLastInstance(target.uuid, target.name)
                    if (summariesStream == null) {
                        openSummariesStream(target.uuid)
                    }
                    if (stateConfigStream == null) {
                        openJetboxStateStream(target.uuid)
                    }
                    if (activeCascadeId.isNotEmpty() && agentStateStream == null) {
                        openAgentStateStream(target.uuid, activeCascadeId, hintStepCount = rememberedSteps)
                    }
                }
            }
        } catch (t: Throwable) {
            isConnecting = false
            if (!canFastPath) {
                handleRpcError(t, "加载远程主机列表失败")
            } else {
                Log.w(TAG, "ListInstances 校对异常: ${t.message ?: t.javaClass.simpleName}")
            }
        }
    }

    private fun pickPreferredInstance(list: List<RemoteInstance>): RemoteInstance? {
        if (list.isEmpty()) return null
        val rememberedUuid = appState.lastInstanceUuid
        if (rememberedUuid.isNotEmpty()) {
            list.firstOrNull { it.uuid == rememberedUuid && isInstanceAvailable(it.status) }?.let { return it }
        }
        return list.firstOrNull { isInstanceAvailable(it.status) } ?: list.first()
    }

    private fun isInstanceAvailable(status: Int): Boolean =
        status == InstanceStatus.CONNECTED || status == InstanceStatus.IDLE

    private fun startInstancePolling() {
        if (pollJob?.isActive == true) return
        pollJob = scope.launch {
            while (!disposed) {
                delay(30_000L)
                if (disposed || isAuthRequired || !appState.useNativeWorkspace) continue
                try {
                    val list = client.listInstances()
                    if (disposed) break
                    instances = list
                    list.firstOrNull { it.uuid == selectedInstanceUuid }?.let { matched ->
                        selectedInstanceName = matched.name
                        selectedInstanceOnline = isInstanceAvailable(matched.status)
                        appState.updateLastInstance(matched.uuid, matched.name)
                    }
                } catch (err: BoqRpcError) {
                    if (err.authRequired) {
                        enterAuthRequired()
                    }
                } catch (_: Throwable) {
                }
            }
        }
    }

    /**
     * 切换目标远程电脑主机
     */
    fun selectInstance(uuid: String) {
        if (disposed || uuid.isEmpty()) return
        val matched = instances.firstOrNull { it.uuid == uuid } ?: return

        selectedInstanceUuid = matched.uuid
        selectedInstanceName = matched.name
        selectedInstanceOnline = isInstanceAvailable(matched.status)
        appState.updateLastInstance(matched.uuid, matched.name)
        appState.recordNativeInstance(matched.uuid, matched.name)

        errorMessage = null
        summaries = emptyList()
        hasReceivedSummariesSnapshot = false
        subagentsByParent = emptyMap()
        projects = emptyList()
        lastLoadedProjectsInstance = ""
        lastSyncedRemoteThemeMode = 0
        closeSubagentInspector()
        clearConversationUIState("")
        store.clearAll()

        openSummariesStream(matched.uuid)
        openJetboxStateStream(matched.uuid)
        scope.launch {
            loadUserModels(matched.uuid)
        }
        scope.launch {
            loadProjects(matched.uuid)
        }
    }

    private fun clearConversationUIState(nextCascadeId: String) {
        activeCascadeId = nextCascadeId
        activeTitle = if (nextCascadeId.isEmpty()) "" else "加载会话中..."
        activeRunStatus = CascadeRunStatus.UNSPECIFIED
        optimisticUserSteps.clear()
        steps = emptyList()
        waitingInteractions = emptyList()
        totalStepCount = 0
        pageStartIndex = 0
        hasReceivedStateSnapshot = false
        stateLoadTimedOut = false
        contextWindowUsage = null
        executionStatus = null
        backgroundTasks = emptyList()
        activeChecklist = emptyList()
        activeFocusText = ""
        latestTaskBoundary = null
        turns = emptyList()
        appState.updatePendingApproval(false, "")
    }

    private suspend fun loadUserModels(instanceUuid: String) {
        try {
            val (respBytes, fetchedGroups) = coroutineScope {
                val userDef = async {
                    val reqBytes = AgentCodec.encodeGetUserStatusRequest("")
                    client.unaryRpc(instanceUuid, RPC_GET_USER_STATUS, reqBytes)
                }
                val quotaDef = async {
                    runCatching {
                        val qReq = AgentCodec.encodeRetrieveUserQuotaSummaryRequest()
                        val qResp = client.unaryRpc(instanceUuid, RPC_RETRIEVE_USER_QUOTA_SUMMARY, qReq)
                        AgentCodec.decodeRetrieveUserQuotaSummaryResponse(qResp)
                    }.onFailure { err ->
                        Log.w(TAG, "拉取聚合配额摘要失败（已回退单模型配额字段）: ${err.message ?: err.javaClass.simpleName}")
                    }.getOrDefault(emptyList())
                }
                userDef.await() to quotaDef.await()
            }
            if (disposed || instanceUuid != selectedInstanceUuid) return
            val userStatus = AgentCodec.decodeGetUserStatusResponse(respBytes)
            this.userStatus = userStatus
            Log.i(
                TAG,
                "账号状态摘要: hasName=${userStatus.name.isNotEmpty()}, hasEmail=${userStatus.email.isNotEmpty()}, tier=${userStatus.tierName}, plan=${userStatus.planName}, credits=${userStatus.availableAiCredits}, hasAvatarUrl=${userStatus.profilePictureUrl.isNotEmpty()}, avatarScheme=${userStatus.profilePictureUrl.substringBefore(':').take(10)}, avatarLen=${userStatus.profilePictureUrl.length}"
            )
            scope.launch {
                var avatarUrl = userStatus.profilePictureUrl.trim()
                if (avatarUrl.isEmpty()) {
                    avatarUrl = runCatching {
                        val pResp = client.unaryRpc(instanceUuid, RPC_GET_PROFILE_DATA, ByteArray(0))
                        AgentCodec.decodeGetProfileDataResponse(pResp)
                    }.onFailure { err ->
                        Log.w(TAG, "GetProfileData 回退获取头像失败: ${err.message ?: err.javaClass.simpleName}")
                    }.getOrDefault("")
                    if (!disposed && avatarUrl.isNotEmpty()) {
                        this@RemoteWorkspaceController.userStatus =
                            this@RemoteWorkspaceController.userStatus.copy(profilePictureUrl = avatarUrl)
                    }
                    Log.i(
                        TAG,
                        "GetProfileData 回退结果: hasAvatarUrl=${avatarUrl.isNotEmpty()}, scheme=${avatarUrl.substringBefore(':').take(10)}, len=${avatarUrl.length}"
                    )
                }
                if (!disposed && avatarUrl.isNotEmpty() && avatarUrl != loadedAvatarUrl) {
                    val bytes = client.fetchImageBytes(avatarUrl)
                    if (!disposed && bytes != null && bytes.isNotEmpty()) {
                        loadedAvatarUrl = avatarUrl
                        userAvatarBytes = bytes
                        Log.i(TAG, "账号头像加载成功: bytes=${bytes.size}")
                    }
                }
            }
            val enabledModels = userStatus.models.filter { !it.disabled }
            val families = AgentCodec.buildModelFamilyCatalog(
                models = enabledModels,
                sorts = userStatus.modelSorts,
                groupedModels = userStatus.groupedModels
            )
            val roots = AgentCodec.buildModelMenuTree(
                models = enabledModels,
                sorts = userStatus.modelSorts,
                groupedModels = userStatus.groupedModels,
                quotaGroups = fetchedGroups
            )
            models = enabledModels
            modelFamilies = families
            modelMenuRoots = roots
            quotaGroups = fetchedGroups
            if (enabledModels.isNotEmpty()) {
                appState.availableModels = enabledModels.map { it.label }
            }
            val rawSummary = enabledModels.joinToString("; ") { opt ->
                val (effFrac, effReset) = AgentCodec.resolveEffectiveQuota(opt, fetchedGroups)
                val qText = when {
                    effFrac != null -> "${(effFrac * 100f).toInt()}%(has=${opt.hasQuotaInfo},rst=${effReset > 0L})"
                    else -> "none(has=${opt.hasQuotaInfo})"
                }
                "${opt.label}[${opt.modelId.ifEmpty { "m${opt.modelEnum}" }},enum=${opt.modelEnum},rec=${opt.isRecommended},q=$qText]"
            }
            val qGroupSummary = fetchedGroups.joinToString("; ") { grp ->
                val bs = grp.buckets.joinToString(",") { b ->
                    val pct = b.remainingFraction?.let { "${(it * 100f).toInt()}%" } ?: "amt=${b.remainingAmount}"
                    "${b.displayName.ifEmpty { b.bucketId }}=$pct"
                }
                "${grp.displayName}[$bs]"
            }
            val treeSummary = roots.joinToString(", ") { root ->
                when (root) {
                    is ModelMenuNode.Branch -> "${root.title}(sub=${root.children.size})"
                    is ModelMenuNode.Leaf -> root.title
                }
            }
            Log.i(
                TAG,
                "模型目录加载完成: count=${enabledModels.size}, grouped=${userStatus.groupedModels.size}, quotaGroups=[$qGroupSummary], roots=[$treeSummary], items=[$rawSummary]"
            )
            syncSelectedModelWithAppState(enabledModels, roots)
            syncModelFromActiveConversation()
        } catch (t: Throwable) {
            Log.w(TAG, "拉取远程模型配置失败: ${t.message ?: t.javaClass.simpleName}")
        }
    }

    private fun syncSelectedModelWithAppState(
        modelList: List<RemoteModelOption>,
        roots: List<ModelMenuNode>
    ) {
        if (modelList.isEmpty()) return

        // 1. 优先保留当前已选中的多级模型选择
        val curSel = selectedModelSelection
        if (curSel != null) {
            roots.firstNotNullOfOrNull { it.findActiveLeaf(curSel.selectionKey) }?.let { leaf ->
                selectedModelSelection = leaf.selection
                selectedModel = leaf.selection.effectivePlanModel
                appState.activeModelName = leaf.selection.compactBadge
                return
            }
        }

        // 2. 尝试匹配持久化记忆的模型徽标或原始 label
        val preferredName = appState.activeModelName
        if (preferredName.isNotEmpty()) {
            findLeafByLabelOrBadge(roots, preferredName)?.let { leaf ->
                selectedModelSelection = leaf.selection
                selectedModel = leaf.selection.effectivePlanModel
                appState.activeModelName = leaf.selection.compactBadge
                return
            }
            modelList.firstOrNull { it.label == preferredName }?.let { opt ->
                val fallbackSel = ModelSelection(
                    primaryModel = opt,
                    displayPath = listOf(opt.label),
                    compactBadge = opt.label
                )
                selectedModel = opt
                selectedModelSelection = fallbackSel
                return
            }
        }

        // 3. 回退到推荐树节点或首个可用模型
        val recommendedOpt = modelList.firstOrNull { it.isRecommended }
        val recommendedLeaf = recommendedOpt?.let { rec ->
            findLeafByOptionLabel(roots, rec.label)
        }
        if (recommendedLeaf != null) {
            selectedModelSelection = recommendedLeaf.selection
            selectedModel = recommendedLeaf.selection.effectivePlanModel
            appState.activeModelName = recommendedLeaf.selection.compactBadge
            return
        }

        val firstRootSel = roots.firstNotNullOfOrNull { it.firstLeafSelection() }
        if (firstRootSel != null) {
            selectedModelSelection = firstRootSel
            selectedModel = firstRootSel.effectivePlanModel
            appState.activeModelName = firstRootSel.compactBadge
            return
        }

        val rec = recommendedOpt ?: modelList.first()
        selectedModel = rec
        selectedModelSelection = ModelSelection(
            primaryModel = rec,
            displayPath = listOf(rec.label),
            compactBadge = rec.label
        )
        appState.activeModelName = rec.label
    }

    private fun findLeafByLabelOrBadge(nodes: List<ModelMenuNode>, target: String): ModelMenuNode.Leaf? {
        for (node in nodes) {
            when (node) {
                is ModelMenuNode.Leaf -> {
                    val s = node.selection
                    if (s.compactBadge == target || s.primaryModel.label == target || s.effectivePlanModel.label == target) {
                        return node
                    }
                }
                is ModelMenuNode.Branch -> {
                    findLeafByLabelOrBadge(node.children, target)?.let { return it }
                }
            }
        }
        return null
    }

    private fun findLeafByOptionLabel(nodes: List<ModelMenuNode>, optLabel: String): ModelMenuNode.Leaf? {
        for (node in nodes) {
            when (node) {
                is ModelMenuNode.Leaf -> {
                    if (node.selection.effectivePlanModel.label == optLabel || node.selection.primaryModel.label == optLabel) {
                        return node
                    }
                }
                is ModelMenuNode.Branch -> {
                    findLeafByOptionLabel(node.children, optLabel)?.let { return it }
                }
            }
        }
        return null
    }

    fun selectModelByLabel(label: String) {
        val foundLeaf = findLeafByLabelOrBadge(modelMenuRoots, label)
        if (foundLeaf != null) {
            selectModelSelection(foundLeaf.selection)
            return
        }
        val found = models.firstOrNull { it.label == label }
        val opt = found ?: RemoteModelOption(
            label = label,
            modelId = "",
            modelEnum = 0,
            aliasEnum = 0,
            disabled = false,
            isRecommended = false,
            supportsImages = true,
            remainingFraction = 1f,
            description = ""
        )
        selectModelSelection(
            ModelSelection(
                primaryModel = opt,
                displayPath = listOf(opt.label),
                compactBadge = opt.label
            )
        )
    }

    fun selectModelOption(option: RemoteModelOption) {
        val foundLeaf = findLeafByOptionLabel(modelMenuRoots, option.label)
        if (foundLeaf != null) {
            selectModelSelection(foundLeaf.selection)
        } else {
            selectModelSelection(
                ModelSelection(
                    primaryModel = option,
                    displayPath = listOf(option.label),
                    compactBadge = option.label
                )
            )
        }
    }

    fun selectModelSelection(selection: ModelSelection) {
        selectedModelSelection = selection
        selectedModel = selection.effectivePlanModel
        appState.activeModelName = selection.compactBadge
        if (activeCascadeId.isNotEmpty()) {
            manualModelOverrideByCascade[activeCascadeId] = selection to totalStepCount
        }
    }

    private fun syncModelFromActiveConversation() {
        val cid = activeCascadeId
        if (disposed || cid.isEmpty() || models.isEmpty() || modelMenuRoots.isEmpty()) return

        val manual = manualModelOverrideByCascade[cid]
        if (manual != null) {
            if (totalStepCount <= manual.second) {
                return
            }
            manualModelOverrideByCascade.remove(cid)
        }

        val observed = store.latestObservedModelConfig
        val summaryPlanExec = store.findRawSummary(cid)?.planExecute == true
        val resolved = AgentCodec.resolveObservedModelSelection(
            observed = observed,
            summaryPlanExecute = summaryPlanExec,
            models = models,
            roots = modelMenuRoots,
            currentSelection = selectedModelSelection
        ) ?: return

        if (selectedModelSelection?.selectionKey != resolved.selectionKey) {
            selectedModelSelection = resolved
            selectedModel = resolved.effectivePlanModel
            appState.activeModelName = resolved.compactBadge
            Log.i(
                TAG,
                "会话模型已同步: cascade=$cid, orch=${resolved.isOrchestrator}, badge=${resolved.compactBadge}, " +
                    "obs=[plan=${observed?.planModelEnum ?: 0},req=${observed?.requestedModelEnum ?: 0}," +
                    "alias=${observed?.requestedAliasEnum ?: 0},exec=${observed?.executionModelEnum ?: 0}," +
                    "gen=${observed?.generatorModelEnum ?: 0},name=${observed?.modelName.orEmpty()}], sumPlanExec=$summaryPlanExec"
            )
        }
    }

    fun refreshModels() {
        val uuid = selectedInstanceUuid
        if (uuid.isEmpty()) return
        scope.launch {
            loadUserModels(uuid)
            appState.showToast("已同步远端模型列表")
        }
    }

    fun refreshRemoteSettings() {
        val uuid = selectedInstanceUuid
        if (disposed || uuid.isEmpty()) return
        openJetboxStateStream(uuid)
        scope.launch {
            loadUserModels(uuid)
        }
        scope.launch {
            loadProjects(uuid, force = true)
        }
    }

    suspend fun loadProjects(instanceUuid: String = selectedInstanceUuid, force: Boolean = false) {
        if (disposed || instanceUuid.isEmpty()) return
        if (!force && lastLoadedProjectsInstance == instanceUuid && projects.isNotEmpty()) return
        isLoadingProjects = true
        try {
            val listDecoded = runCatching {
                val listBytes = client.unaryRpc(instanceUuid, RPC_LIST_PROJECTS, AgentCodec.encodeListProjectsRequest())
                AgentCodec.decodeListProjectsResponse(listBytes)
            }.onFailure { err ->
                Log.w(TAG, "ListProjects 失败（将回退 ReadProjects）: ${err.message ?: err.javaClass.simpleName}")
            }.getOrNull()

            if (disposed || instanceUuid != selectedInstanceUuid) return

            val loaded: List<RemoteProjectInfo> = when {
                listDecoded != null && listDecoded.inlineProjects.isNotEmpty() -> listDecoded.inlineProjects
                else -> {
                    val mergedIds = LinkedHashSet<String>()
                    listDecoded?.projectIds?.forEach { if (it.isNotEmpty()) mergedIds.add(it) }
                    summaries.forEach { sum ->
                        if (sum.projectId.isNotEmpty()) mergedIds.add(sum.projectId)
                    }
                    val reqIds = mergedIds.toList()
                    val readBytes = client.unaryRpc(
                        instanceUuid,
                        RPC_READ_PROJECTS,
                        AgentCodec.encodeReadProjectsRequest(reqIds)
                    )
                    val parsed = AgentCodec.decodeReadProjectsResponse(readBytes)
                    if (parsed.isEmpty() && reqIds.isNotEmpty()) {
                        val allBytes = client.unaryRpc(
                            instanceUuid,
                            RPC_READ_PROJECTS,
                            AgentCodec.encodeReadProjectsRequest(emptyList())
                        )
                        AgentCodec.decodeReadProjectsResponse(allBytes)
                    } else {
                        parsed
                    }
                }
            }
            if (disposed || instanceUuid != selectedInstanceUuid) return
            projects = loaded.sortedWith(
                compareBy<RemoteProjectInfo> { it.archived }
                    .thenByDescending { it.updatedAtSec }
                    .thenBy { it.name.lowercase() }
            )
            lastLoadedProjectsInstance = instanceUuid
            Log.i(TAG, "项目列表加载完成: count=${projects.size}")
        } catch (t: Throwable) {
            Log.w(TAG, "加载项目列表失败: ${t.message ?: t.javaClass.simpleName}")
        } finally {
            isLoadingProjects = false
        }
    }

    suspend fun updateProject(
        projectId: String,
        topLevelPatches: Map<Int, ByteArray?> = emptyMap(),
        settingsPatches: Map<Int, ByteArray?> = emptyMap(),
        updatedGrants: PermissionGrantsInfo? = null,
        rename: Boolean = false,
        optimistic: (RemoteProjectInfo) -> RemoteProjectInfo
    ): Boolean {
        val uuid = selectedInstanceUuid
        val current = projects.firstOrNull { it.id == projectId } ?: return false
        if (disposed || uuid.isEmpty()) return false
        val prevProjects = projects
        projects = prevProjects.map { if (it.id == projectId) optimistic(it) else it }
        isSavingProject = true
        return try {
            val patchedProjectBytes = AgentCodec.buildPatchedProjectBytes(
                project = current,
                topLevelPatches = topLevelPatches,
                settingsPatches = settingsPatches,
                updatedGrants = updatedGrants
            )
            val req = AgentCodec.encodeUpdateProjectRequest(
                project = current,
                topLevelPatches = topLevelPatches,
                settingsPatches = settingsPatches,
                updatedGrants = updatedGrants,
                rename = rename
            )
            client.unaryRpc(uuid, RPC_UPDATE_PROJECT, req)
            val refreshed = AgentCodec.decodeProjectBytes(patchedProjectBytes)
            projects = projects.map { if (it.id == projectId) refreshed else it }
                .sortedWith(
                    compareBy<RemoteProjectInfo> { it.archived }
                        .thenByDescending { it.updatedAtSec }
                        .thenBy { it.name.lowercase() }
                )
            true
        } catch (t: Throwable) {
            projects = prevProjects
            handleRpcError(t, "保存项目配置失败")
            false
        } finally {
            isSavingProject = false
        }
    }

    suspend fun deleteProject(projectId: String): Boolean {
        val uuid = selectedInstanceUuid
        if (disposed || uuid.isEmpty() || projectId.isEmpty()) return false
        isSavingProject = true
        return try {
            client.unaryRpc(uuid, RPC_DELETE_PROJECT, AgentCodec.encodeDeleteProjectRequest(projectId))
            projects = projects.filterNot { it.id == projectId }
            appState.showToast("已删除项目")
            true
        } catch (t: Throwable) {
            handleRpcError(t, "删除项目失败")
            false
        } finally {
            isSavingProject = false
        }
    }

    private fun openJetboxStateStream(instanceUuid: String) {
        stateConfigStream?.cancel()
        stateConfigStream = null
        stateConfigRetryJob?.cancel()
        stateConfigRetryJob = null

        stateConfigSeq++
        val seq = stateConfigSeq
        val reqBytes = AgentCodec.encodeJetboxSubscribeToStateRequest()

        stateConfigStream = client.openStreamRpc(instanceUuid, RPC_SUBSCRIBE_STATE, reqBytes, object : StreamCallbacks {
            override fun onMessage(protoBytes: ByteArray) {
                if (disposed || seq != stateConfigSeq) return
                stateConfigRetryAttempt = 0
                try {
                    val snapshot = AgentCodec.decodeJetboxSubscribeToStateResponse(protoBytes)
                    latestJetboxStateSnapshot = snapshot
                    remoteUserSettings = snapshot.userSettings
                    hasLoadedRemoteSettings = true
                    val remoteTheme = snapshot.userSettings.themeMode
                    if (remoteTheme in 1..3 && remoteTheme != lastSyncedRemoteThemeMode) {
                        lastSyncedRemoteThemeMode = remoteTheme
                        val mappedScheme = when (remoteTheme) {
                            1 -> AppColorScheme.Dark
                            2 -> AppColorScheme.Light
                            else -> AppColorScheme.System
                        }
                        if (appState.appColorScheme != mappedScheme) {
                            appState.updateAppColorScheme(mappedScheme)
                        }
                    }
                    Log.i(
                        TAG,
                        "远端设置同步完成: rawCfgBytes=${snapshot.rawUserConfigBytes.size}, rawSettingsBytes=${snapshot.rawUserSettingsBytes.size}, hasAvatar=${userStatus.profilePictureUrl.isNotEmpty()}"
                    )
                } catch (t: Throwable) {
                    Log.w(TAG, "远端设置解码异常: ${t.message ?: t.javaClass.simpleName}")
                }
            }

            override fun onError(err: BoqRpcError) {
                if (disposed || seq != stateConfigSeq) return
                stateConfigStream = null
                if (err.authRequired) {
                    enterAuthRequired()
                    return
                }
                scheduleJetboxStateReconnect(instanceUuid, seq)
            }

            override fun onClose() {
                if (disposed || seq != stateConfigSeq) return
                stateConfigStream = null
                scheduleJetboxStateReconnect(instanceUuid, seq)
            }
        })
    }

    private fun scheduleJetboxStateReconnect(instanceUuid: String, seq: Int) {
        if (disposed || seq != stateConfigSeq || isAuthRequired) return
        val delays = longArrayOf(2000L, 5000L, 10000L, 20000L)
        val delayMs = delays[minOf(stateConfigRetryAttempt, delays.size - 1)]
        stateConfigRetryAttempt++
        stateConfigRetryJob?.cancel()
        stateConfigRetryJob = scope.launch {
            delay(delayMs)
            if (!disposed && seq == stateConfigSeq && !isAuthRequired && instanceUuid == selectedInstanceUuid) {
                openJetboxStateStream(instanceUuid)
            }
        }
    }

    suspend fun updateRemoteUserSetting(
        fieldPatches: Map<Int, ByteArray?>,
        optimistic: (RemoteUserSettings) -> RemoteUserSettings
    ): Boolean {
        val uuid = selectedInstanceUuid
        val snapshot = latestJetboxStateSnapshot
        if (disposed || uuid.isEmpty() || snapshot == null) {
            appState.showToast("正在同步远程配置，请稍后重试")
            return false
        }
        val prevSettings = remoteUserSettings
        val nextSettings = optimistic(prevSettings)
        remoteUserSettings = nextSettings
        isSavingRemoteSetting = true
        return try {
            val patchedSettingsBytes = patchProtoFields(snapshot.rawUserSettingsBytes, fieldPatches)
            val userSettingsFieldEntry = ProtoWriter().apply {
                writeMessage(2, patchedSettingsBytes, writeIfEmpty = true)
            }.toBytes()
            val patchedUserConfigBytes = patchProtoFields(
                snapshot.rawUserConfigBytes,
                mapOf(2 to userSettingsFieldEntry)
            )
            val updatedSnapshot = snapshot.copy(
                rawUserConfigBytes = patchedUserConfigBytes,
                rawUserSettingsBytes = patchedSettingsBytes,
                userSettings = nextSettings
            )
            val req = AgentCodec.encodeJetboxWriteUserSettingsRequest(snapshot, fieldPatches)
            client.unaryRpc(uuid, RPC_JETBOX_WRITE_STATE, req)
            latestJetboxStateSnapshot = updatedSnapshot
            if (nextSettings.themeMode in 1..3) {
                lastSyncedRemoteThemeMode = nextSettings.themeMode
            }
            true
        } catch (t: Throwable) {
            remoteUserSettings = prevSettings
            handleRpcError(t, "保存远端设置失败")
            false
        } finally {
            isSavingRemoteSetting = false
        }
    }

    fun logoutAccount() {
        stopAllStreams()
        clearConversationUIState("")
        store.clearAll()
        summaries = emptyList()
        subagentsByParent = emptyMap()
        hasReceivedSummariesSnapshot = false
        userStatus = UserStatusInfo()
        userAvatarBytes = null
        loadedAvatarUrl = ""
        latestJetboxStateSnapshot = null
        hasLoadedRemoteSettings = false
        remoteUserSettings = RemoteUserSettings()
        projects = emptyList()
        lastLoadedProjectsInstance = ""
        lastSyncedRemoteThemeMode = 0
        BoqHttpClient.clearGoogleCookies()
        isAuthRequired = true
        appState.showToast("已退出当前 Google 账号")
    }

    fun refreshSummaries() {
        val uuid = selectedInstanceUuid
        if (disposed || uuid.isEmpty()) return
        openSummariesStream(uuid)
        scope.launch {
            loadUserModels(uuid)
        }
    }

    private fun openSummariesStream(instanceUuid: String) {
        summariesStream?.cancel()
        summariesStream = null
        summaryRetryJob?.cancel()
        summaryRetryJob = null
        summaryWatchdogJob?.cancel()
        summaryWatchdogJob = null

        summaryStreamSeq++
        val seq = summaryStreamSeq
        val reqBytes = AgentCodec.encodeSubscribeSummariesRequest(0)
        var receivedAnyFrame = false

        summaryWatchdogJob = scope.launch {
            delay(8_000L)
            if (!disposed && seq == summaryStreamSeq && !receivedAnyFrame && !isAuthRequired) {
                Log.w(TAG, "Summaries 首帧超时（8s），准备重连")
                summariesStream?.cancel()
                summariesStream = null
                scheduleSummaryReconnect(instanceUuid, seq)
            }
        }

        summariesStream = client.openStreamRpc(instanceUuid, RPC_SUBSCRIBE_SUMMARIES, reqBytes, object : StreamCallbacks {
            override fun onMessage(protoBytes: ByteArray) {
                if (disposed || seq != summaryStreamSeq) return
                summaryRetryAttempt = 0
                receivedAnyFrame = true
                hasReceivedSummariesSnapshot = true
                summaryWatchdogJob?.cancel()
                summaryWatchdogJob = null

                val batch = AgentCodec.decodeSubscribeSummariesResponse(protoBytes)
                val sorted = store.applySummariesUpdate(batch.updates, batch.deletes)
                summaries = sorted
                subagentsByParent = store.getAllSubagentsByParent()
                Log.i(
                    TAG,
                    "Summaries 同步: raw=${store.getRawSummaryCount()}, visible=${sorted.size}, subagentParents=${subagentsByParent.size}, updates=${batch.updates.size}, deletes=${batch.deletes.size}"
                )

                if (activeCascadeId.isEmpty() && sorted.isNotEmpty()) {
                    selectConversation(sorted.first().cascadeId)
                } else if (activeCascadeId.isNotEmpty()) {
                    val existsInList = sorted.any { it.cascadeId == activeCascadeId }
                    if (existsInList) {
                        refreshActiveMetadataFromSummaries(sorted)
                        syncModelFromActiveConversation()
                    } else if (sorted.isNotEmpty() && !hasReceivedStateSnapshot) {
                        // Fast-Path 记忆的会话已不存在或被删除时，自动切换至列表首项
                        selectConversation(sorted.first().cascadeId)
                    }
                }
            }

            override fun onError(err: BoqRpcError) {
                if (disposed || seq != summaryStreamSeq) return
                summaryWatchdogJob?.cancel()
                summaryWatchdogJob = null
                summariesStream = null
                if (err.authRequired) {
                    enterAuthRequired()
                    return
                }
                scheduleSummaryReconnect(instanceUuid, seq)
            }

            override fun onClose() {
                if (disposed || seq != summaryStreamSeq) return
                summaryWatchdogJob?.cancel()
                summaryWatchdogJob = null
                summariesStream = null
                scheduleSummaryReconnect(instanceUuid, seq)
            }
        })
    }

    private fun scheduleSummaryReconnect(instanceUuid: String, seq: Int) {
        if (disposed || seq != summaryStreamSeq || isAuthRequired) return
        val delays = longArrayOf(1000L, 2000L, 5000L, 10000L)
        val delayMs = delays[minOf(summaryRetryAttempt, delays.size - 1)]
        summaryRetryAttempt++
        summaryRetryJob?.cancel()
        summaryRetryJob = scope.launch {
            delay(delayMs)
            if (!disposed && seq == summaryStreamSeq && !isAuthRequired) {
                openSummariesStream(instanceUuid)
            }
        }
    }

    private fun refreshActiveMetadataFromSummaries(list: List<ConversationSummary>) {
        val matched = list.firstOrNull { it.cascadeId == activeCascadeId }
            ?: store.findRawSummary(activeCascadeId)
            ?: return
        activeTitle = matched.effectiveTitle.ifEmpty { "当前对话" }
        if (matched.workspaceUri.isNotEmpty()) {
            activeWorkspaceUri = matched.workspaceUri
        }
        appState.updateLastConversation(
            cascadeId = activeCascadeId,
            title = activeTitle,
            stepCount = maxOf(matched.stepCount, totalStepCount),
            workspaceUri = activeWorkspaceUri
        )
    }

    private fun markConversationViewed(cascadeId: String) {
        val uuid = selectedInstanceUuid
        if (disposed || cascadeId.isEmpty() || uuid.isEmpty()) return
        val summaryModSec = store.findRawSummary(cascadeId)?.lastModifiedSec ?: 0L
        val nowSec = System.currentTimeMillis() / 1000L
        val viewSec = maxOf(nowSec, summaryModSec)
        val prev = locallyViewedSecByCascade[cascadeId] ?: 0L
        if (viewSec > prev) {
            locallyViewedSecByCascade = locallyViewedSecByCascade + (cascadeId to viewSec)
        }
        scope.launch {
            runCatching {
                val req = AgentCodec.encodeUpdateConversationAnnotationsRequest(
                    cascadeId = cascadeId,
                    lastUserViewSec = viewSec,
                    clearUnread = true
                )
                client.unaryRpc(uuid, RPC_UPDATE_CONVERSATION_ANNOTATIONS, req)
            }.onFailure { err ->
                Log.w(TAG, "标记会话已读同步失败 ($cascadeId): ${err.message ?: err.javaClass.simpleName}")
            }
        }
    }

    /**
     * 选中并实时订阅某个远程会话的消息流
     */
    fun selectConversation(cascadeId: String) {
        if (disposed || cascadeId.isEmpty() || selectedInstanceUuid.isEmpty()) return
        if (activeCascadeId == cascadeId && agentStateStream != null) {
            markConversationViewed(cascadeId)
            return
        }

        manualModelOverrideByCascade.remove(cascadeId)
        closeFilePreview()
        dismissRevertConfirm()
        closeSubagentInspector()
        clearConversationUIState(cascadeId)
        refreshActiveMetadataFromSummaries(summaries)
        store.resetActiveSession(cascadeId)
        errorMessage = null
        appState.updateLastConversation(
            cascadeId = cascadeId,
            title = activeTitle,
            stepCount = findSummaryStepCount(cascadeId),
            workspaceUri = activeWorkspaceUri
        )

        markConversationViewed(cascadeId)
        openAgentStateStream(selectedInstanceUuid, cascadeId)
    }

    fun reloadActiveConversation() {
        val uuid = selectedInstanceUuid
        val cid = activeCascadeId
        if (disposed || uuid.isEmpty() || cid.isEmpty()) return
        stateLoadTimedOut = false
        errorMessage = null
        openAgentStateStream(uuid, cid, hintStepCount = findSummaryStepCount(cid))
    }

    private fun findSummaryStepCount(cascadeId: String): Int =
        summaries.firstOrNull { it.cascadeId == cascadeId }?.stepCount ?: 0

    private fun openAgentStateStream(instanceUuid: String, cascadeId: String, hintStepCount: Int = 0) {
        agentStateStream?.cancel()
        agentStateStream = null
        stateRetryJob?.cancel()
        stateRetryJob = null
        stateWatchdogJob?.cancel()
        stateWatchdogJob = null
        tailPageJob?.cancel()
        tailPageJob = null

        agentStreamSeq++
        val seq = agentStreamSeq
        val subscriberId = UUID.randomUUID().toString()
        activeSubscriberId = subscriberId

        val knownStepCount = maxOf(findSummaryStepCount(cascadeId), hintStepCount)
        val startIndex = if (knownStepCount > 0) maxOf(0, knownStepCount - 45) else 0
        val endIndex = if (knownStepCount > 0) knownStepCount + 400 else 0
        val reqBytes = AgentCodec.encodeStreamAgentStateRequest(cascadeId, subscriberId, startIndex, endIndex)

        var fallbackTriggered = false
        var userTurnBackfillAttempted = false
        var receivedFrames = 0

        stateWatchdogJob = scope.launch {
            delay(6_000L)
            if (!disposed && seq == agentStreamSeq && !hasReceivedStateSnapshot && !isAuthRequired) {
                stateLoadTimedOut = true
                if (!fallbackTriggered) {
                    fallbackTriggered = true
                    Log.w(TAG, "AgentState 6s 未首帧，触发 GetCascadeTrajectory 兜底: $cascadeId")
                    launch { fallbackFetchTrajectory(instanceUuid, cascadeId, seq) }
                }
            }
            delay(6_000L)
            if (!disposed && seq == agentStreamSeq && receivedFrames == 0 && !isAuthRequired) {
                Log.w(TAG, "AgentState 12s 仍无流帧，重建订阅流: $cascadeId")
                agentStateStream?.cancel()
                agentStateStream = null
                scheduleStateReconnect(instanceUuid, cascadeId, seq)
            }
        }

        agentStateStream = client.openStreamRpc(instanceUuid, RPC_STREAM_AGENT_STATE, reqBytes, object : StreamCallbacks {
            override fun onMessage(protoBytes: ByteArray) {
                if (disposed || seq != agentStreamSeq) return
                stateRetryAttempt = 0
                receivedFrames++
                stateLoadTimedOut = false
                try {
                    val wasRunning = isRunning()
                    val update = AgentCodec.decodeStreamAgentStateResponse(protoBytes)
                    hasReceivedStateSnapshot = true
                    if (update != null) {
                        val hadWaiting = waitingInteractions.isNotEmpty()
                        store.applyAgentStateUpdate(update)
                        val immediate = receivedFrames == 1 ||
                            update.waitingSteps.isNotEmpty() ||
                            (hadWaiting && store.getWaitingInteractions().isEmpty()) ||
                            update.fullyIdle
                        scheduleThrottledFlush(immediate = immediate)
                        if ((wasRunning || update.status == CascadeRunStatus.IDLE || update.fullyIdle) &&
                            update.status != CascadeRunStatus.RUNNING &&
                            update.status != CascadeRunStatus.BUSY &&
                            update.status != CascadeRunStatus.CANCELING &&
                            !showConversationDrawer
                        ) {
                            val viewedSec = System.currentTimeMillis() / 1000L
                            val prev = locallyViewedSecByCascade[cascadeId] ?: 0L
                            if (viewedSec > prev) {
                                locallyViewedSecByCascade = locallyViewedSecByCascade + (cascadeId to viewedSec)
                            }
                        }
                        val su = update.stepsUpdate
                        val orderedCount = store.getOrderedSteps().size
                        if (receivedFrames <= 2) {
                            val o = store.latestObservedModelConfig
                            val sampleUser = store.getOrderedSteps().lastOrNull { it.kind == StepVisualKind.USER_INPUT }
                            val sampleStep = store.getOrderedSteps().lastOrNull {
                                it.stepRequestedModelEnum > 0 || it.stepGeneratorModelEnum > 0
                            }
                            Log.i(
                                TAG,
                                "AgentState 更新: frame=$receivedFrames, status=${update.status}, suSteps=${su?.steps?.size ?: -1}, total=${su?.totalLength ?: -1}, page=${su?.pageStart ?: -1}..${su?.pageEnd ?: -1}, storeSteps=$orderedCount, " +
                                    "obs=[p=${o?.planModelEnum ?: 0},r=${o?.requestedModelEnum ?: 0},a=${o?.requestedAliasEnum ?: 0},e=${o?.executionModelEnum ?: 0},g=${o?.generatorModelEnum ?: 0},n=${o?.modelName.orEmpty()}], " +
                                    "lastUserObs=[p=${sampleUser?.userModelConfig?.planModelEnum ?: 0},e=${sampleUser?.userModelConfig?.executionModelEnum ?: 0}], " +
                                    "lastStepEnum=[r=${sampleStep?.stepRequestedModelEnum ?: 0},g=${sampleStep?.stepGeneratorModelEnum ?: 0}]"
                            )
                        } else if (su != null) {
                            Log.i(
                                TAG,
                                "AgentState 更新: frame=$receivedFrames, status=${update.status}, suSteps=${su.steps.size}, total=${su.totalLength}, page=${su.pageStart}..${su.pageEnd}, waiting=${update.waitingSteps.size}, storeSteps=$orderedCount"
                            )
                        }
                        if (orderedCount == 0 && !fallbackTriggered &&
                            (knownStepCount > 0 || (su != null && su.totalLength > 0))
                        ) {
                            fallbackTriggered = true
                            val safeEnd = maxOf(knownStepCount, su?.totalLength ?: 0) + 400
                            scope.launch {
                                requestAgentPageRange(instanceUuid, cascadeId, subscriberId, 0, safeEnd)
                            }
                            scope.launch {
                                fallbackFetchTrajectory(instanceUuid, cascadeId, seq)
                            }
                        } else if (!userTurnBackfillAttempted &&
                            store.getOrderedSteps().none { it.kind == StepVisualKind.USER_INPUT } &&
                            store.turns.isNotEmpty()
                        ) {
                            val lastTurn = store.turns.last()
                            if (lastTurn.startStepIndex in 0 until store.pageStart &&
                                (store.pageEnd - lastTurn.startStepIndex) <= 160
                            ) {
                                userTurnBackfillAttempted = true
                                val targetStart = maxOf(0, lastTurn.startStepIndex - 2)
                                val targetEnd = maxOf(store.pageEnd, store.totalLength + 200)
                                scope.launch {
                                    requestAgentPageRange(instanceUuid, cascadeId, subscriberId, targetStart, targetEnd)
                                }
                            }
                        } else if (su != null && su.totalLength > store.pageEnd && store.pageEnd > 0) {
                            scheduleTailPageExtension(instanceUuid, cascadeId, subscriberId, seq)
                        }
                    }
                } catch (t: Throwable) {
                    Log.e(TAG, "AgentState 解码异常: bytes=${protoBytes.size}, err=${t.message ?: t.javaClass.simpleName}")
                }
            }

            override fun onError(err: BoqRpcError) {
                if (disposed || seq != agentStreamSeq) return
                stateWatchdogJob?.cancel()
                stateWatchdogJob = null
                agentStateStream = null
                if (err.authRequired) {
                    enterAuthRequired()
                    return
                }
                if (steps.isEmpty() && !fallbackTriggered) {
                    fallbackTriggered = true
                    scope.launch {
                        fallbackFetchTrajectory(instanceUuid, cascadeId, seq)
                    }
                }
                scheduleStateReconnect(instanceUuid, cascadeId, seq)
            }

            override fun onClose() {
                if (disposed || seq != agentStreamSeq) return
                stateWatchdogJob?.cancel()
                stateWatchdogJob = null
                agentStateStream = null
                scheduleStateReconnect(instanceUuid, cascadeId, seq)
            }
        })
    }

    private suspend fun requestAgentPageRange(
        instanceUuid: String,
        cascadeId: String,
        subscriberId: String,
        start: Int,
        end: Int
    ) {
        try {
            val req = AgentCodec.encodeRequestAgentStatePageUpdate(cascadeId, subscriberId, start, end)
            client.unaryRpc(instanceUuid, RPC_REQUEST_AGENT_PAGE, req)
        } catch (_: Throwable) {
        }
    }

    private fun scheduleTailPageExtension(
        instanceUuid: String,
        cascadeId: String,
        subscriberId: String,
        seq: Int
    ) {
        if (tailPageJob?.isActive == true) return
        tailPageJob = scope.launch {
            delay(250L)
            if (disposed || seq != agentStreamSeq || selectedInstanceUuid != instanceUuid || activeCascadeId != cascadeId) {
                return@launch
            }
            val total = store.totalLength
            if (total > store.pageEnd && store.pageEnd > 0) {
                val start = maxOf(0, store.pageStart)
                val end = total + 500
                requestAgentPageRange(instanceUuid, cascadeId, subscriberId, start, end)
            }
        }
    }

    private fun scheduleStateReconnect(instanceUuid: String, cascadeId: String, seq: Int) {
        if (disposed || seq != agentStreamSeq || isAuthRequired) return
        val delays = longArrayOf(1000L, 2000L, 5000L, 10000L)
        val delayMs = delays[minOf(stateRetryAttempt, delays.size - 1)]
        stateRetryAttempt++
        stateRetryJob?.cancel()
        stateRetryJob = scope.launch {
            delay(delayMs)
            if (!disposed && seq == agentStreamSeq && !isAuthRequired &&
                activeCascadeId == cascadeId && selectedInstanceUuid == instanceUuid
            ) {
                openAgentStateStream(instanceUuid, cascadeId)
            }
        }
    }

    private suspend fun fallbackFetchTrajectory(instanceUuid: String, cascadeId: String, seq: Int) {
        try {
            val req = AgentCodec.encodeGetCascadeTrajectoryRequest(cascadeId)
            val resp = client.unaryRpc(instanceUuid, RPC_GET_CASCADE_TRAJECTORY, req)
            if (disposed || seq != agentStreamSeq) return
            val snapshot = AgentCodec.decodeGetCascadeTrajectoryResponse(resp)
            snapshot.conversationId = cascadeId
            hasReceivedStateSnapshot = true
            store.applyAgentStateUpdate(snapshot)
            flushStoreToState()
            Log.i(TAG, "GetCascadeTrajectory 兜底成功: steps=${steps.size}, total=$totalStepCount")
        } catch (t: Throwable) {
            Log.w(TAG, "GetCascadeTrajectory 兜底失败: ${t.message ?: t.javaClass.simpleName}")
        }
    }

    private fun scheduleThrottledFlush(immediate: Boolean = false) {
        if (disposed) return
        val now = System.currentTimeMillis()
        if (immediate || now - lastFlushAtMs >= 80L) {
            flushJob?.cancel()
            flushJob = null
            lastFlushAtMs = now
            flushStoreToState()
            return
        }
        if (flushJob?.isActive == true) return
        val waitMs = maxOf(16L, 80L - (now - lastFlushAtMs))
        flushJob = scope.launch {
            delay(waitMs)
            flushJob = null
            if (!disposed) {
                lastFlushAtMs = System.currentTimeMillis()
                flushStoreToState()
            }
        }
    }

    private fun flushStoreToState() {
        val hadPending = waitingInteractions.isNotEmpty()
        activeRunStatus = store.runStatus
        totalStepCount = store.totalLength
        pageStartIndex = store.pageStart
        contextWindowUsage = store.contextWindowUsage
        executionStatus = store.executionStatus
        backgroundTasks = store.backgroundTasks
        turns = store.turns

        val serverSteps = store.getOrderedSteps().map { enrichUserStepAttachments(it) }
        if (optimisticUserSteps.isNotEmpty()) {
            val serverClientIds = serverSteps
                .asSequence()
                .filter { it.kind == StepVisualKind.USER_INPUT && it.clientMessageId.isNotEmpty() }
                .map { it.clientMessageId }
                .toHashSet()
            val lastServerUserText = serverSteps.lastOrNull { it.kind == StepVisualKind.USER_INPUT }?.userText.orEmpty()
            val maxServerStepIdx = serverSteps.lastOrNull()?.stepIndex ?: -1

            optimisticUserSteps.removeAll { opt ->
                (opt.clientMessageId.isNotEmpty() && serverClientIds.contains(opt.clientMessageId)) ||
                    (opt.stepIndex <= maxServerStepIdx && opt.userText.isNotEmpty() && opt.userText == lastServerUserText)
            }

            if (optimisticUserSteps.isEmpty()) {
                steps = serverSteps
            } else {
                val merged = serverSteps.toMutableList()
                optimisticUserSteps.forEachIndexed { i, opt ->
                    val safeIdx = maxOf(opt.stepIndex, maxServerStepIdx + 1 + i)
                    merged.add(opt.copy(stepIndex = safeIdx))
                }
                steps = merged
            }
        } else {
            steps = serverSteps
        }

        // 刚发出新一轮乐观消息时立即清零上一轮已完成进度，服务端落盘后严格仅展示当前轮次进度
        if (optimisticUserSteps.isNotEmpty()) {
            activeChecklist = emptyList()
            activeFocusText = ""
            latestTaskBoundary = null
        } else {
            activeChecklist = store.getLatestChecklist()
            activeFocusText = store.getLatestFocusText()
            latestTaskBoundary = store.getLatestTaskBoundary()
        }

        val waits = store.getWaitingInteractions()
        waitingInteractions = waits

        if (waits.isNotEmpty()) {
            if (!hadPending) {
                Haptics.warning(appContext)
            }
            appState.updatePendingApproval(true, waits.first().title)
        } else {
            appState.updatePendingApproval(false, "")
        }
        if (activeTitle == "加载会话中..." || activeTitle.isEmpty()) {
            refreshActiveMetadataFromSummaries(summaries)
        } else if (activeCascadeId.isNotEmpty() && totalStepCount > 0) {
            appState.updateLastConversation(activeCascadeId, activeTitle, totalStepCount, activeWorkspaceUri)
        }
        syncModelFromActiveConversation()
    }

    private fun enrichUserStepAttachments(step: ConversationStep): ConversationStep {
        if (step.kind != StepVisualKind.USER_INPUT) return step
        val byClient = step.clientMessageId.takeIf { it.isNotEmpty() }?.let { localAttachmentsByClientId[it] }
        if (byClient != null && byClient.isNotEmpty()) {
            return step.copy(
                attachments = byClient,
                attachmentCount = maxOf(step.attachmentCount, byClient.size)
            )
        }
        if (step.attachments.isEmpty()) return step
        var changed = false
        val enriched = step.attachments.map { att ->
            val cached = att.uri.takeIf { it.isNotEmpty() }?.let { localAttachmentByUri[it] }
            if (cached != null) {
                changed = true
                att.copy(
                    displayName = cached.displayName.ifEmpty { att.displayName },
                    mimeType = cached.mimeType.ifEmpty { att.mimeType },
                    thumbnailDataURL = cached.thumbnailDataURL.ifEmpty { att.thumbnailDataURL },
                    durationSec = if (cached.durationSec > 0) cached.durationSec else att.durationSec
                )
            } else {
                att
            }
        }
        return if (changed) step.copy(attachments = enriched) else step
    }

    private fun cacheLocalAttachments(clientMsgId: String, items: List<StepAttachmentInfo>) {
        if (clientMsgId.isEmpty() || items.isEmpty()) return
        localAttachmentsByClientId[clientMsgId] = items
        while (localAttachmentsByClientId.size > 60) {
            val oldestKey = localAttachmentsByClientId.keys.firstOrNull() ?: break
            localAttachmentsByClientId.remove(oldestKey)
        }
    }

    private fun cacheLocalAttachmentUri(uri: String, info: StepAttachmentInfo) {
        if (uri.isEmpty()) return
        localAttachmentByUri[uri] = info
        while (localAttachmentByUri.size > 120) {
            val oldestKey = localAttachmentByUri.keys.firstOrNull() ?: break
            localAttachmentByUri.remove(oldestKey)
        }
    }

    /**
     * 向前翻页加载更早的历史对话步骤
     */
    suspend fun loadOlderSteps() {
        if (disposed || isLoadingOlder || selectedInstanceUuid.isEmpty() ||
            activeCascadeId.isEmpty() || activeSubscriberId.isEmpty()
        ) {
            return
        }
        val curStart = pageStartIndex
        if (curStart <= 0) return
        val nextStart = maxOf(0, curStart - 80)
        val endIdx = if (store.pageEnd > 0) store.pageEnd else totalStepCount
        isLoadingOlder = true
        try {
            val req = AgentCodec.encodeRequestAgentStatePageUpdate(
                activeCascadeId,
                activeSubscriberId,
                nextStart,
                endIdx
            )
            client.unaryRpc(selectedInstanceUuid, RPC_REQUEST_AGENT_PAGE, req)
        } catch (t: Throwable) {
            handleRpcError(t, "加载历史步骤失败")
        } finally {
            isLoadingOlder = false
        }
    }

    /**
     * 切换到本地新建草稿欢迎页（可指定目标工作区路径，待首条消息发出时再向服务端 StartCascade）
     */
    fun startDraftConversation(workspaceUri: String = "") {
        if (disposed) return
        agentStateStream?.cancel()
        agentStateStream = null
        stateRetryJob?.cancel()
        stateRetryJob = null
        stateWatchdogJob?.cancel()
        stateWatchdogJob = null
        tailPageJob?.cancel()
        tailPageJob = null
        agentStreamSeq++

        closeSubagentInspector()
        clearConversationUIState("")
        // 仅重置当前活跃轨迹切片，严禁 clearAll 清空全局 summaryMap 与子智能体映射
        store.resetActiveSession("")
        errorMessage = null
        if (workspaceUri.isNotEmpty()) {
            activeWorkspaceUri = workspaceUri
        }
    }

    /**
     * 在当前工作区新建一个对话会话
     */
    suspend fun createNewConversation(workspaceUri: String = ""): String {
        val uuid = selectedInstanceUuid
        if (uuid.isEmpty()) {
            appState.showToast("未连接远程主机")
            return ""
        }
        val targetWs = workspaceUri.ifEmpty { activeWorkspaceUri }
        val uris = if (targetWs.isNotEmpty()) listOf(targetWs) else emptyList()
        val modelEnum = selectedModelSelection?.effectivePlanModel?.modelEnum ?: selectedModel?.modelEnum ?: 0

        return try {
            val req = AgentCodec.encodeStartCascadeRequest(uris, modelEnum)
            val resp = client.unaryRpc(uuid, RPC_START_CASCADE, req)
            val newCascadeId = AgentCodec.decodeStartCascadeResponse(resp)
            if (newCascadeId.isNotEmpty()) {
                activeWorkspaceUri = targetWs
                selectConversation(newCascadeId)
                activeTitle = "新对话"
                newCascadeId
            } else {
                ""
            }
        } catch (t: Throwable) {
            handleRpcError(t, "新建对话失败")
            ""
        }
    }

    fun addNativeAttachments(items: List<NativePendingAttachment>) {
        if (items.isEmpty()) return
        val next = pendingAttachments.toMutableList()
        for (item in items) {
            if (next.size >= AppConstants.MAX_ATTACHMENT_COUNT) {
                appState.showToast("最多添加 ${AppConstants.MAX_ATTACHMENT_COUNT} 个附件")
                break
            }
            next.add(item)
        }
        pendingAttachments = next
    }

    fun removeNativeAttachment(index: Int) {
        if (index < 0 || index >= pendingAttachments.size) return
        val next = pendingAttachments.toMutableList()
        next.removeAt(index)
        pendingAttachments = next
    }

    /**
     * 发送或暂存原生录制的 WAV 语音消息（国行无系统 SpeechRecognizer 时的原生语音通道）
     */
    suspend fun handleRecordedVoiceAudio(
        wavBytes: ByteArray,
        durationSec: Int,
        fileName: String,
        autoSend: Boolean
    ): Boolean {
        if (wavBytes.isEmpty()) return false
        val b64 = android.util.Base64.encodeToString(wavBytes, android.util.Base64.NO_WRAP)
        val voiceAtt = NativePendingAttachment(
            id = "voice_${System.currentTimeMillis()}",
            name = fileName,
            mime = "audio/wav",
            b64 = b64,
            thumbnailDataURL = "",
            isImage = false,
            durationSec = durationSec.coerceAtLeast(1)
        )
        addNativeAttachments(listOf(voiceAtt))
        if (!autoSend) {
            appState.showToast("已录制 ${durationSec.coerceAtLeast(1)} 秒语音，可补充文字后发送")
            return true
        }
        return sendMessage("请听取这条语音消息并按要求回复或执行。")
    }

    /**
     * 发送消息与待发附件至远程计算机会话（点击发送瞬间立即清空输入框附件并带缩略图上屏，失败时自动恢复）
     */
    suspend fun sendMessage(rawText: String): Boolean {
        val text = rawText.trim()
        val uuid = selectedInstanceUuid
        val attachmentsToSend = pendingAttachments.toList()
        if ((text.isEmpty() && attachmentsToSend.isEmpty()) || uuid.isEmpty()) {
            return false
        }
        if (isSending) return false

        isSending = true
        // 点击发送瞬间立即清空待发附件栏，避免上传期间仍滞留在输入框上方
        if (attachmentsToSend.isNotEmpty()) {
            pendingAttachments = emptyList()
        }
        val msgId = UUID.randomUUID().toString()
        val localStepAtts = attachmentsToSend.map { att ->
            StepAttachmentInfo(
                displayName = att.name,
                mimeType = att.mime,
                thumbnailDataURL = att.thumbnailDataURL,
                durationSec = att.durationSec
            )
        }
        cacheLocalAttachments(msgId, localStepAtts)

        var insertedOptimistic = false
        return try {
            var targetCascadeId = activeCascadeId
            if (targetCascadeId.isEmpty()) {
                targetCascadeId = createNewConversation()
                if (targetCascadeId.isEmpty()) {
                    if (pendingAttachments.isEmpty() && attachmentsToSend.isNotEmpty()) {
                        pendingAttachments = attachmentsToSend
                    }
                    return false
                }
            }

            val optimisticText = text.ifEmpty { "" }
            val nextVirtualIndex = maxOf(totalStepCount, (steps.maxOfOrNull { it.stepIndex } ?: -1) + 1)
            optimisticUserSteps.add(
                ConversationStep(
                    stepIndex = nextVirtualIndex,
                    status = CortexStepStatus.PENDING,
                    kind = StepVisualKind.USER_INPUT,
                    createdAtSec = System.currentTimeMillis() / 1000L,
                    userText = optimisticText,
                    attachmentCount = localStepAtts.size,
                    attachments = localStepAtts,
                    clientMessageId = msgId,
                    isOptimistic = true
                )
            )
            insertedOptimistic = true
            flushStoreToState()

            val uploadedRefs = mutableListOf<UploadedMediaRef>()
            attachmentsToSend.forEachIndexed { idx, att ->
                val rawBytes = base64Decode(att.b64)
                val mediaReq = AgentCodec.encodeSaveMediaAsArtifactRequest(att.mime, rawBytes, att.name)
                val mediaResp = client.unaryRpc(uuid, RPC_SAVE_MEDIA, mediaReq)
                val uri = AgentCodec.decodeSaveMediaAsArtifactResponse(mediaResp)
                if (uri.isNotEmpty()) {
                    uploadedRefs.add(UploadedMediaRef(uri = uri, mimeType = att.mime, displayName = att.name))
                    if (rawBytes.isNotEmpty() && rawBytes.size <= 8 * 1024 * 1024) {
                        putAttachmentBytesCache(uri, rawBytes)
                    }
                    localStepAtts.getOrNull(idx)?.let { info ->
                        cacheLocalAttachmentUri(uri, info.copy(uri = uri))
                    }
                }
            }

            val selectionToSend = selectedModelSelection ?: selectedModel?.let {
                ModelSelection(
                    primaryModel = it,
                    displayPath = listOf(it.label),
                    compactBadge = it.label
                )
            }
            val req = AgentCodec.encodeSendUserMessageRequest(
                targetCascadeId,
                text,
                selectionToSend,
                uploadedRefs,
                msgId
            )
            client.unaryRpc(uuid, RPC_SEND_USER_MESSAGE, req)
            optimisticUserSteps.firstOrNull { it.clientMessageId == msgId }?.status = CortexStepStatus.DONE
            flushStoreToState()
            Haptics.success(appContext)
            true
        } catch (t: Throwable) {
            if (insertedOptimistic) {
                optimisticUserSteps.removeAll { it.clientMessageId == msgId }
                flushStoreToState()
            }
            if (pendingAttachments.isEmpty() && attachmentsToSend.isNotEmpty()) {
                pendingAttachments = attachmentsToSend
            }
            handleRpcError(t, "发送消息失败")
            false
        } finally {
            isSending = false
        }
    }

    /**
     * 中断当前 AI 任务生成
     */
    suspend fun cancelGeneration() {
        if (selectedInstanceUuid.isEmpty() || activeCascadeId.isEmpty()) return
        try {
            val req = AgentCodec.encodeCancelCascadeRequest(activeCascadeId)
            client.unaryRpc(selectedInstanceUuid, RPC_CANCEL_CASCADE, req)
            appState.showToast("已发送停止请求")
        } catch (t: Throwable) {
            handleRpcError(t, "停止生成失败")
        }
    }

    /**
     * 提交工具 / 命令 / 文件权限审批结果
     */
    suspend fun respondInteraction(
        interaction: PendingInteractionInfo,
        allow: Boolean,
        editedCommand: String = ""
    ) {
        if (selectedInstanceUuid.isEmpty() || activeCascadeId.isEmpty()) return
        try {
            val req = AgentCodec.encodeHandleUserInteractionRequest(
                activeCascadeId,
                store.trajectoryId,
                interaction.stepIndex,
                interaction,
                allow,
                editedCommand
            )
            client.unaryRpc(selectedInstanceUuid, RPC_HANDLE_INTERACTION, req)
            Haptics.impact(appContext)
            appState.showToast(if (allow) "已批准继续执行" else "已拒绝该操作")
        } catch (t: Throwable) {
            handleRpcError(t, "提交审批结果失败")
        }
    }

    /**
     * 提交 AskQuestion 问答交互回答或跳过
     */
    suspend fun respondAskQuestion(
        stepIndex: Int,
        questions: List<AskQuestionEntryInfo>,
        answers: List<AskQuestionAnswer>,
        cancelled: Boolean
    ) {
        if (selectedInstanceUuid.isEmpty() || activeCascadeId.isEmpty()) return
        try {
            val req = AgentCodec.encodeHandleAskQuestionRequest(
                cascadeId = activeCascadeId,
                trajectoryId = store.trajectoryId,
                stepIndex = stepIndex,
                questions = questions,
                answers = answers,
                cancelled = cancelled
            )
            client.unaryRpc(selectedInstanceUuid, RPC_HANDLE_INTERACTION, req)
            Haptics.impact(appContext)
            appState.showToast(if (cancelled) "已跳过问题" else "已提交回答")
        } catch (t: Throwable) {
            handleRpcError(t, "提交回答失败")
        }
    }

    /**
     * 拉取指定代码编辑步骤对应的全量文件 Diff 并在原生抽屉展示
     */
    suspend fun openTurnDiff(stepIndex: Int) {
        if (selectedInstanceUuid.isEmpty() || activeCascadeId.isEmpty()) return
        isLoadingDiff = true
        activeDiffData = null
        showDiffSheet = true
        try {
            val req = AgentCodec.encodeGetTurnDiffRequest(activeCascadeId, stepIndex)
            val resp = client.unaryRpc(selectedInstanceUuid, RPC_GET_TURN_DIFF, req)
            activeDiffData = AgentCodec.decodeGetTurnDiffResponse(resp, stepIndex)
        } catch (t: Throwable) {
            handleRpcError(t, "加载代码变更详情失败")
        } finally {
            isLoadingDiff = false
        }
    }

    fun closeTurnDiff() {
        showDiffSheet = false
    }

    private fun normalizeAttachmentCacheKey(uri: String): String {
        val clean = parseFileLink(uri, activeWorkspaceUri).cleanUri
        return clean.ifEmpty { uri.trim() }
    }

    /**
     * 同步读取内存缓存中的附件原始字节（零闪烁取图）
     */
    fun getCachedAttachmentBytes(uri: String): ByteArray? {
        if (uri.isBlank()) return null
        val key = normalizeAttachmentCacheKey(uri)
        return synchronized(attachmentCacheLock) {
            remoteAttachmentBytesCache[uri] ?: remoteAttachmentBytesCache[key]
        }
    }

    private fun putAttachmentBytesCache(uri: String, bytes: ByteArray) {
        if (uri.isBlank() || bytes.isEmpty()) return
        if (bytes.size > 12 * 1024 * 1024) return
        val key = normalizeAttachmentCacheKey(uri)
        synchronized(attachmentCacheLock) {
            val prev = remoteAttachmentBytesCache.remove(key)
            if (prev != null) {
                remoteAttachmentCacheTotalBytes -= prev.size.toLong()
            }
            remoteAttachmentBytesCache[key] = bytes
            remoteAttachmentCacheTotalBytes += bytes.size.toLong()
            remoteAttachmentFailures.remove(key)
            while (remoteAttachmentBytesCache.size > 40 || remoteAttachmentCacheTotalBytes > 24L * 1024L * 1024L) {
                val oldest = remoteAttachmentBytesCache.entries.firstOrNull() ?: break
                remoteAttachmentBytesCache.remove(oldest.key)
                remoteAttachmentCacheTotalBytes -= oldest.value.size.toLong()
            }
        }
        attachmentCacheVersion++
    }

    /**
     * 通过 LanguageServerService StatUri + ReadFile 拉取远端附件二进制字节（支持 LRU 缓存与并发合并）
     */
    suspend fun loadRemoteAttachmentBytes(uri: String, userInitiated: Boolean = false): ByteArray? {
        if (disposed || uri.isBlank()) return null
        val uuid = selectedInstanceUuid
        if (uuid.isEmpty()) return null

        val key = normalizeAttachmentCacheKey(uri)
        getCachedAttachmentBytes(uri)?.let { return it }

        val existingDeferred: Deferred<ByteArray?>?
        val createdDeferred: CompletableDeferred<ByteArray?>?
        synchronized(attachmentCacheLock) {
            val now = System.currentTimeMillis()
            val lastFail = remoteAttachmentFailures[key] ?: 0L
            if (!userInitiated && now - lastFail < 15_000L) {
                return null
            }
            val inFlight = inFlightAttachmentLoads[key]
            if (inFlight != null && inFlight.isActive) {
                existingDeferred = inFlight
                createdDeferred = null
            } else {
                val def = CompletableDeferred<ByteArray?>()
                inFlightAttachmentLoads[key] = def
                existingDeferred = null
                createdDeferred = def
            }
        }

        if (existingDeferred != null) {
            return existingDeferred.await()
        }

        val deferred = createdDeferred!!
        var loaded: ByteArray? = null
        try {
            val fetched = fetchRemoteFilePayload(
                instanceUuid = uuid,
                cleanUri = key,
                conversationId = activeCascadeId,
                userInitiated = userInitiated,
                maxBytes = 12L * 1024L * 1024L
            )
            if (fetched.bytes != null && fetched.bytes.isNotEmpty() && fetched.fileType != RemoteFileType.DIRECTORY) {
                loaded = fetched.bytes
                putAttachmentBytesCache(key, fetched.bytes)
                val shortName = parseFileLink(uri, activeWorkspaceUri).fileName
                Log.i(TAG, "远端附件拉取成功: file=$shortName, bytes=${fetched.bytes.size}")
            } else if (!disposed) {
                synchronized(attachmentCacheLock) {
                    remoteAttachmentFailures[key] = System.currentTimeMillis()
                }
            }
        } catch (err: Throwable) {
            synchronized(attachmentCacheLock) {
                remoteAttachmentFailures[key] = System.currentTimeMillis()
            }
            if (err is BoqRpcError && err.authRequired) {
                enterAuthRequired()
            }
        } finally {
            synchronized(attachmentCacheLock) {
                inFlightAttachmentLoads.remove(key)
            }
            deferred.complete(loaded)
        }
        return loaded
    }

    private data class RemoteFileFetchPayload(
        val fileType: Int = RemoteFileType.UNSPECIFIED,
        val sizeBytes: Long = 0L,
        val bytes: ByteArray? = null,
        val truncated: Boolean = false
    )

    private suspend fun fetchRemoteFilePayload(
        instanceUuid: String,
        cleanUri: String,
        conversationId: String,
        userInitiated: Boolean,
        maxBytes: Long
    ): RemoteFileFetchPayload {
        val candidates = buildFallbackFileUriVariants(cleanUri)
        var lastError: Throwable? = null

        for (candidateUri in candidates) {
            var statResult: StatUriResult? = null
            var statError: Throwable? = null
            try {
                val statReq = AgentCodec.encodeStatUriRequest(
                    uri = candidateUri,
                    conversationId = conversationId,
                    userInitiated = userInitiated,
                    maxContentBytes = maxBytes
                )
                val statResp = client.unaryRpc(instanceUuid, RPC_STAT_URI, statReq)
                statResult = AgentCodec.decodeStatUriResponse(statResp)
            } catch (t: Throwable) {
                if (t is BoqRpcError && t.authRequired) throw t
                statError = t
            }

            if (statResult != null) {
                if (statResult.fileType == RemoteFileType.DIRECTORY) {
                    return RemoteFileFetchPayload(
                        fileType = RemoteFileType.DIRECTORY,
                        sizeBytes = statResult.sizeBytes
                    )
                }
                if (statResult.hasInlineContent && statResult.inlineContent != null) {
                    return RemoteFileFetchPayload(
                        fileType = statResult.fileType.takeIf { it != 0 } ?: RemoteFileType.FILE,
                        sizeBytes = maxOf(statResult.sizeBytes, statResult.inlineContent.size.toLong()),
                        bytes = statResult.inlineContent
                    )
                }
                if (statResult.sizeBytes > maxBytes) {
                    throw IllegalStateException("文件体积超过预览上限 (${formatReadableFileSize(statResult.sizeBytes)})")
                }

                val targetReadUri = statResult.normalizedUri.ifEmpty { candidateUri }
                val readReq = AgentCodec.encodeReadFileRequest(
                    uri = targetReadUri,
                    conversationId = conversationId,
                    userInitiated = userInitiated
                )
                val readResp = client.unaryRpc(instanceUuid, RPC_READ_FILE, readReq)
                val readResult = AgentCodec.decodeReadFileResponse(readResp)
                return RemoteFileFetchPayload(
                    fileType = statResult.fileType.takeIf { it != 0 } ?: RemoteFileType.FILE,
                    sizeBytes = maxOf(statResult.sizeBytes, readResult.content.size.toLong()),
                    bytes = readResult.content,
                    truncated = readResult.truncated
                )
            }

            // 若 StatUri 因兼容性报错，兜底直接尝试 ReadFile
            try {
                val readReq = AgentCodec.encodeReadFileRequest(
                    uri = candidateUri,
                    conversationId = conversationId,
                    userInitiated = userInitiated
                )
                val readResp = client.unaryRpc(instanceUuid, RPC_READ_FILE, readReq)
                val readResult = AgentCodec.decodeReadFileResponse(readResp)
                return RemoteFileFetchPayload(
                    fileType = RemoteFileType.FILE,
                    sizeBytes = readResult.content.size.toLong(),
                    bytes = readResult.content,
                    truncated = readResult.truncated
                )
            } catch (t: Throwable) {
                if (t is BoqRpcError && t.authRequired) throw t
                lastError = statError ?: t
            }
        }
        throw lastError ?: IllegalStateException("无法读取远程文件")
    }

    /**
     * 打开内置文件预览弹窗（自动拉取电脑端文件并定位到 #L 行号区间）
     */
    fun openFilePreview(rawUrl: String, pushHistory: Boolean = false) {
        if (disposed || rawUrl.isBlank()) return
        val parsed = parseFileLink(rawUrl, activeWorkspaceUri)
        val currentLink = filePreviewState.link
        val nextHistory = if (pushHistory &&
            filePreviewState.isVisible &&
            currentLink != null &&
            currentLink.cleanUri != parsed.cleanUri
        ) {
            (filePreviewState.historyStack + currentLink).takeLast(12)
        } else if (pushHistory) {
            filePreviewState.historyStack
        } else {
            emptyList()
        }

        loadFilePreviewTarget(parsed, nextHistory)
    }

    fun retryFilePreview() {
        val curLink = filePreviewState.link ?: return
        loadFilePreviewTarget(curLink, filePreviewState.historyStack)
    }

    fun navigateBackFilePreview() {
        val stack = filePreviewState.historyStack
        if (stack.isEmpty()) {
            closeFilePreview()
            return
        }
        val prev = stack.last()
        val remaining = stack.dropLast(1)
        loadFilePreviewTarget(prev, remaining)
    }

    fun closeFilePreview() {
        filePreviewJob?.cancel()
        filePreviewJob = null
        filePreviewState = RemoteFilePreviewState(isVisible = false)
    }

    /**
     * 请求撤回或编辑某条已发出的用户消息（先弹出确认框并拉取代码回滚预览）
     */
    fun requestRevertOrEditUserStep(step: ConversationStep, editMode: Boolean) {
        if (disposed || selectedInstanceUuid.isEmpty() || activeCascadeId.isEmpty()) return
        if (step.isOptimistic) {
            appState.showToast("消息正在发送中，请稍候")
            return
        }
        if (step.status == CortexStepStatus.QUEUED) {
            scope.launch { deleteQueuedUserStep(step, editMode) }
            return
        }

        revertPreviewJob?.cancel()
        revertConfirmState = RevertConfirmDialogState(
            isVisible = true,
            targetStep = step,
            isEditMode = editMode,
            isLoadingPreview = true,
            isSubmitting = false,
            affectedFiles = emptyList(),
            conversationOnly = false,
            errorMessage = null
        )

        val uuid = selectedInstanceUuid
        val cid = activeCascadeId
        val keepUpTo = step.stepIndex - 1
        revertPreviewJob = scope.launch {
            try {
                val req = AgentCodec.encodeGetRevertPreviewRequest(cid, keepUpTo)
                val resp = client.unaryRpc(uuid, RPC_GET_REVERT_PREVIEW, req)
                val files = AgentCodec.decodeGetRevertPreviewResponse(resp)
                if (revertConfirmState.isVisible && revertConfirmState.targetStep?.stepIndex == step.stepIndex) {
                    revertConfirmState = revertConfirmState.copy(
                        isLoadingPreview = false,
                        affectedFiles = files
                    )
                }
            } catch (_: Throwable) {
                if (revertConfirmState.isVisible && revertConfirmState.targetStep?.stepIndex == step.stepIndex) {
                    revertConfirmState = revertConfirmState.copy(isLoadingPreview = false)
                }
            }
        }
    }

    fun toggleRevertConversationOnly(value: Boolean) {
        if (!revertConfirmState.isVisible) return
        revertConfirmState = revertConfirmState.copy(conversationOnly = value)
    }

    fun dismissRevertConfirm() {
        revertPreviewJob?.cancel()
        revertPreviewJob = null
        revertConfirmState = RevertConfirmDialogState(isVisible = false)
    }

    fun consumeDraftPrefill(nonce: Long) {
        if (draftPrefillRequest?.first == nonce) {
            draftPrefillRequest = null
        }
    }

    private fun extractEditableUserText(step: ConversationStep): String {
        val raw = step.userText.trim()
        if (raw.startsWith("[发送了 ") && raw.endsWith(" 个附件]")) return ""
        return raw
    }

    /**
     * 确认执行撤回或编辑重发（调用 RevertToCascadeStep(step_index = target - 1) 并按需回填输入框）
     */
    suspend fun confirmRevertOrEdit() {
        val cur = revertConfirmState
        val step = cur.targetStep ?: return
        val uuid = selectedInstanceUuid
        val cid = activeCascadeId
        if (disposed || uuid.isEmpty() || cid.isEmpty() || cur.isSubmitting) return

        revertConfirmState = cur.copy(isSubmitting = true, errorMessage = null)
        try {
            if (isRunning()) {
                runCatching {
                    client.unaryRpc(uuid, RPC_CANCEL_CASCADE, AgentCodec.encodeCancelCascadeRequest(cid))
                }
            }
            val keepUpTo = step.stepIndex - 1
            val req = AgentCodec.encodeRevertToCascadeStepRequest(
                cascadeId = cid,
                keepUpToStepIndex = keepUpTo,
                conversationOnly = cur.conversationOnly
            )
            client.unaryRpc(uuid, RPC_REVERT_TO_STEP, req)

            val editableText = extractEditableUserText(step)
            store.truncateAfterStepIndex(keepUpTo)
            optimisticUserSteps.clear()
            flushStoreToState()
            dismissRevertConfirm()
            Haptics.success(appContext)

            if (cur.isEditMode) {
                if (editableText.isNotEmpty()) {
                    draftPrefillRequest = System.nanoTime() to editableText
                }
                appState.showToast("已撤回并填入输入框，修改后可重新发送")
            } else {
                appState.showToast("已撤回至该消息之前")
            }
        } catch (t: Throwable) {
            if (t is BoqRpcError && t.authRequired) {
                dismissRevertConfirm()
                enterAuthRequired()
                return
            }
            val msg = t.message?.takeIf { it.isNotBlank() } ?: "撤回失败，请稍后重试"
            revertConfirmState = revertConfirmState.copy(isSubmitting = false, errorMessage = msg)
        }
    }

    private suspend fun deleteQueuedUserStep(step: ConversationStep, editMode: Boolean) {
        val uuid = selectedInstanceUuid
        val cid = activeCascadeId
        if (disposed || uuid.isEmpty() || cid.isEmpty()) return
        try {
            val req = AgentCodec.encodeDeleteQueuedUserInputStepRequest(cid, step.stepIndex)
            client.unaryRpc(uuid, RPC_DELETE_QUEUED_STEP, req)
            val editableText = extractEditableUserText(step)
            Haptics.success(appContext)
            if (editMode && editableText.isNotEmpty()) {
                draftPrefillRequest = System.nanoTime() to editableText
                appState.showToast("已取消排队并填入输入框")
            } else {
                appState.showToast("已取消该排队消息")
            }
        } catch (t: Throwable) {
            handleRpcError(t, "取消排队消息失败")
        }
    }

    private fun loadFilePreviewTarget(link: ParsedFileLink, historyStack: List<ParsedFileLink>) {
        filePreviewJob?.cancel()
        val uuid = selectedInstanceUuid
        if (uuid.isEmpty()) {
            filePreviewState = RemoteFilePreviewState(
                isVisible = true,
                link = link,
                isLoading = false,
                errorMessage = "当前未连接到远程 Antigravity 主机",
                historyStack = historyStack
            )
            return
        }

        filePreviewState = RemoteFilePreviewState(
            isVisible = true,
            link = link,
            isLoading = true,
            errorMessage = null,
            historyStack = historyStack
        )

        filePreviewJob = scope.launch {
            try {
                val maxPreviewBytes = 10L * 1024L * 1024L
                val payload = fetchRemoteFilePayload(
                    instanceUuid = uuid,
                    cleanUri = link.cleanUri,
                    conversationId = activeCascadeId,
                    userInitiated = true,
                    maxBytes = maxPreviewBytes
                )

                if (payload.fileType == RemoteFileType.DIRECTORY) {
                    filePreviewState = filePreviewState.copy(
                        isLoading = false,
                        kind = RemoteFileContentKind.DIRECTORY,
                        sizeBytes = payload.sizeBytes
                    )
                    return@launch
                }

                val rawBytes = payload.bytes ?: ByteArray(0)
                val mimeHint = guessMimeTypeByFileName(link.fileName)
                val (kind, mimeType) = classifyRemoteFileContent(link.fileName, mimeHint, rawBytes)

                when (kind) {
                    RemoteFileContentKind.IMAGE -> {
                        if (rawBytes.isNotEmpty()) {
                            putAttachmentBytesCache(link.cleanUri, rawBytes)
                        }
                        filePreviewState = filePreviewState.copy(
                            isLoading = false,
                            kind = RemoteFileContentKind.IMAGE,
                            rawBytes = rawBytes,
                            mimeType = mimeType,
                            sizeBytes = maxOf(payload.sizeBytes, rawBytes.size.toLong()),
                            truncated = payload.truncated
                        )
                    }

                    RemoteFileContentKind.BINARY -> {
                        filePreviewState = filePreviewState.copy(
                            isLoading = false,
                            kind = RemoteFileContentKind.BINARY,
                            rawBytes = null,
                            mimeType = mimeType,
                            sizeBytes = maxOf(payload.sizeBytes, rawBytes.size.toLong()),
                            truncated = payload.truncated
                        )
                    }

                    RemoteFileContentKind.MARKDOWN, RemoteFileContentKind.TEXT -> {
                        val maxTextBytes = 1536 * 1024
                        val sliced: ByteArray
                        val textTruncated: Boolean
                        if (rawBytes.size > maxTextBytes) {
                            sliced = rawBytes.copyOf(maxTextBytes)
                            textTruncated = true
                        } else {
                            sliced = rawBytes
                            textTruncated = payload.truncated
                        }
                        val decodedText = utf8Decode(sliced)
                        filePreviewState = filePreviewState.copy(
                            isLoading = false,
                            kind = kind,
                            textContent = decodedText,
                            mimeType = mimeType,
                            sizeBytes = maxOf(payload.sizeBytes, rawBytes.size.toLong()),
                            truncated = textTruncated
                        )
                    }

                    RemoteFileContentKind.DIRECTORY -> {
                        filePreviewState = filePreviewState.copy(
                            isLoading = false,
                            kind = RemoteFileContentKind.DIRECTORY,
                            sizeBytes = payload.sizeBytes
                        )
                    }
                }
            } catch (t: Throwable) {
                if (t is kotlinx.coroutines.CancellationException) return@launch
                if (t is BoqRpcError && t.authRequired) {
                    closeFilePreview()
                    enterAuthRequired()
                    return@launch
                }
                val rawMsg = t.message.orEmpty()
                val lower = rawMsg.lowercase()
                val friendlyErr = when {
                    lower.contains("entrynotfound") || lower.contains("not found") || lower.contains("no such file") ->
                        "电脑端未找到该文件，可能已被移动、重命名或删除"
                    lower.contains("超出") || lower.contains("超过") -> rawMsg
                    lower.contains("permission") || lower.contains("denied") ->
                        "当前没有权限读取该路径文件"
                    else -> rawMsg.ifEmpty { "读取文件内容失败，请检查远程主机连接" }
                }
                Log.w(TAG, "文件预览读取失败: file=${link.fileName}, err=${t.javaClass.simpleName}")
                filePreviewState = filePreviewState.copy(
                    isLoading = false,
                    errorMessage = friendlyErr
                )
            }
        }
    }

    /**
     * 打开指定子智能体的实时轨迹检视面板（独立订阅 childCascadeId，不干扰主对话流）
     */
    fun openSubagentInspector(
        childCascadeId: String,
        fallbackTitle: String = "",
        fallbackModelHint: String = ""
    ) {
        val uuid = selectedInstanceUuid
        if (disposed || childCascadeId.isEmpty() || uuid.isEmpty()) return

        subagentStateStream?.cancel()
        subagentStateStream = null
        subagentWatchdogJob?.cancel()
        subagentWatchdogJob = null
        subagentStreamSeq++
        val seq = subagentStreamSeq

        val rawSum = store.findRawSummary(childCascadeId)
        inspectedSubagentId = childCascadeId
        inspectedSubagentTitle = rawSum?.subagentDisplayName?.ifEmpty { null }
            ?: fallbackTitle.ifEmpty { "子智能体执行详情" }
        inspectedSubagentStatus = rawSum?.status ?: CascadeRunStatus.UNSPECIFIED
        inspectedSubagentTotalSteps = rawSum?.stepCount ?: 0
        inspectedSubagentContextUsage = null
        inspectedSubagentWaiting = emptyList()
        inspectedSubagentSteps = emptyList()
        inspectedSubagentModelLabel = resolveSubagentModelBadge(rawSum, null, fallbackModelHint)
        isLoadingSubagent = true
        showSubagentSheet = true

        subagentStore.resetActiveSession(childCascadeId)
        val subscriberId = UUID.randomUUID().toString()
        val hintSteps = rawSum?.stepCount ?: 0
        val startIdx = if (hintSteps > 60) hintSteps - 60 else 0
        val endIdx = if (hintSteps > 0) hintSteps + 300 else 0
        val reqBytes = AgentCodec.encodeStreamAgentStateRequest(childCascadeId, subscriberId, startIdx, endIdx)

        var subagentFallbackTriggered = false
        var receivedFrames = 0

        subagentWatchdogJob = scope.launch {
            delay(6_000L)
            if (!disposed && seq == subagentStreamSeq && receivedFrames == 0 && !subagentFallbackTriggered) {
                subagentFallbackTriggered = true
                fallbackFetchSubagentTrajectory(uuid, childCascadeId, seq)
            }
        }

        subagentStateStream = client.openStreamRpc(uuid, RPC_STREAM_AGENT_STATE, reqBytes, object : StreamCallbacks {
            override fun onMessage(protoBytes: ByteArray) {
                if (disposed || seq != subagentStreamSeq) return
                receivedFrames++
                subagentWatchdogJob?.cancel()
                subagentWatchdogJob = null
                isLoadingSubagent = false
                try {
                    val update = AgentCodec.decodeStreamAgentStateResponse(protoBytes) ?: return
                    subagentStore.applyAgentStateUpdate(update)
                    flushSubagentStore(rawSum, fallbackModelHint)
                } catch (t: Throwable) {
                    Log.w(TAG, "子智能体流解码异常: ${t.message ?: t.javaClass.simpleName}")
                }
            }

            override fun onError(err: BoqRpcError) {
                if (disposed || seq != subagentStreamSeq) return
                subagentWatchdogJob?.cancel()
                subagentWatchdogJob = null
                subagentStateStream = null
                isLoadingSubagent = false
                if (!subagentFallbackTriggered) {
                    subagentFallbackTriggered = true
                    scope.launch { fallbackFetchSubagentTrajectory(uuid, childCascadeId, seq) }
                }
            }

            override fun onClose() {
                if (disposed || seq != subagentStreamSeq) return
                subagentWatchdogJob?.cancel()
                subagentWatchdogJob = null
                subagentStateStream = null
                isLoadingSubagent = false
            }
        })
    }

    private suspend fun fallbackFetchSubagentTrajectory(instanceUuid: String, childCascadeId: String, seq: Int) {
        try {
            val req = AgentCodec.encodeGetCascadeTrajectoryRequest(childCascadeId)
            val resp = client.unaryRpc(instanceUuid, RPC_GET_CASCADE_TRAJECTORY, req)
            if (disposed || seq != subagentStreamSeq) return
            val snapshot = AgentCodec.decodeGetCascadeTrajectoryResponse(resp)
            snapshot.conversationId = childCascadeId
            subagentStore.applyAgentStateUpdate(snapshot)
            flushSubagentStore(store.findRawSummary(childCascadeId), "")
        } catch (t: Throwable) {
            Log.w(TAG, "拉取子智能体历史轨迹失败: ${t.message ?: t.javaClass.simpleName}")
        } finally {
            if (!disposed && seq == subagentStreamSeq) {
                isLoadingSubagent = false
            }
        }
    }

    private fun flushSubagentStore(rawSum: ConversationSummary?, fallbackModelHint: String) {
        inspectedSubagentStatus = subagentStore.runStatus
        inspectedSubagentTotalSteps = maxOf(subagentStore.totalLength, rawSum?.stepCount ?: 0)
        inspectedSubagentContextUsage = subagentStore.contextWindowUsage
        inspectedSubagentSteps = subagentStore.getOrderedSteps()
        inspectedSubagentWaiting = subagentStore.getWaitingInteractions()
        val resolvedModel = resolveSubagentModelBadge(rawSum, subagentStore.latestObservedModelConfig, fallbackModelHint)
        if (resolvedModel.isNotEmpty()) {
            inspectedSubagentModelLabel = resolvedModel
        }
    }

    fun resolveSubagentModelBadge(
        rawSum: ConversationSummary?,
        observed: ObservedModelConfig? = null,
        fallbackHint: String = ""
    ): String {
        val obs = observed
        if (obs != null && obs.hasAnySignal) {
            val sel = AgentCodec.resolveObservedModelSelection(obs, false, models, modelMenuRoots)
            if (sel != null) {
                val rawLbl = sel.effectivePlanModel.label.ifEmpty { sel.compactBadge }
                if (rawLbl.isNotEmpty()) {
                    return rawLbl
                        .removePrefix("Gemini 4 ")
                        .removePrefix("Claude ")
                        .trim()
                }
            }
        }
        val spec = rawSum?.subagentSpec
        if (spec != null) {
            if (spec.modelOption.isNotEmpty()) return spec.modelOption
            if (spec.modelEnum > 0) {
                models.firstOrNull { it.modelEnum == spec.modelEnum }?.let { opt ->
                    return opt.label.removePrefix("Gemini 4 ").trim()
                }
            }
            when (spec.modelTier) {
                1 -> return "继承主模型"
                2 -> return "Flash Lite"
                3 -> return "Flash"
                4 -> return "Pro"
            }
        }
        return fallbackHint
    }

    fun closeSubagentInspector() {
        subagentStreamSeq++
        subagentStateStream?.cancel()
        subagentStateStream = null
        subagentWatchdogJob?.cancel()
        subagentWatchdogJob = null
        showSubagentSheet = false
        isLoadingSubagent = false
    }

    suspend fun respondSubagentInteraction(interaction: PendingInteractionInfo, allow: Boolean) {
        val uuid = selectedInstanceUuid
        val childId = inspectedSubagentId
        if (disposed || uuid.isEmpty() || childId.isEmpty()) return
        try {
            val req = AgentCodec.encodeHandleUserInteractionRequest(
                childId,
                subagentStore.trajectoryId,
                interaction.stepIndex,
                interaction,
                allow,
                ""
            )
            client.unaryRpc(uuid, RPC_HANDLE_INTERACTION, req)
            Haptics.impact(appContext)
            appState.showToast(if (allow) "已批准子智能体操作" else "已拒绝子智能体操作")
        } catch (t: Throwable) {
            handleRpcError(t, "提交子智能体审批失败")
        }
    }

    private fun enterAuthRequired() {
        isAuthRequired = true
        isConnecting = false
        stopAllStreams()
    }

    private fun handleRpcError(err: Throwable, fallbackPrefix: String) {
        if (err is BoqRpcError) {
            if (err.authRequired) {
                enterAuthRequired()
                return
            }
            val msg = err.message ?: fallbackPrefix
            errorMessage = msg
            appState.showToast(msg)
            return
        }
        val msg = err.message ?: err.javaClass.simpleName
        val full = "$fallbackPrefix：$msg"
        errorMessage = full
        appState.showToast(full)
    }

    private fun stopAllStreams() {
        summaryStreamSeq++
        agentStreamSeq++
        subagentStreamSeq++
        stateConfigSeq++
        summariesStream?.cancel()
        summariesStream = null
        agentStateStream?.cancel()
        agentStateStream = null
        subagentStateStream?.cancel()
        subagentStateStream = null
        stateConfigStream?.cancel()
        stateConfigStream = null
        summaryRetryJob?.cancel()
        summaryRetryJob = null
        summaryWatchdogJob?.cancel()
        summaryWatchdogJob = null
        stateRetryJob?.cancel()
        stateRetryJob = null
        stateWatchdogJob?.cancel()
        stateWatchdogJob = null
        subagentWatchdogJob?.cancel()
        subagentWatchdogJob = null
        stateConfigRetryJob?.cancel()
        stateConfigRetryJob = null
        tailPageJob?.cancel()
        tailPageJob = null
        flushJob?.cancel()
        flushJob = null
        filePreviewJob?.cancel()
        filePreviewJob = null
        revertPreviewJob?.cancel()
        revertPreviewJob = null
    }

    fun dispose() {
        disposed = true
        stopAllStreams()
        pollJob?.cancel()
        pollJob = null
        client.close()
        scope.cancel()
    }
}
