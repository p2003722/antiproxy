import Foundation
import Network
import Observation

/// 远端 Antigravity 原生协议工作台核心状态机与控制器
@Observable
@MainActor
final class RemoteWorkspaceController {
    @ObservationIgnored let appState: AppState
    @ObservationIgnored let client: BoqHttpClient
    @ObservationIgnored private let onRequestWebAuth: () -> Void
    @ObservationIgnored private let onLogoutWebCleanup: () -> Void

    // MARK: - 连接与认证状态

    var isAuthRequired: Bool = false
    var isConnecting: Bool = false
    var errorMessage: String? = nil

    // MARK: - 主机实例状态

    var instances: [RemoteInstance] = []
    var selectedInstanceUuid: String = ""
    var selectedInstanceName: String = ""
    var selectedInstanceOnline: Bool = false

    // MARK: - 模型目录、配额与账号状态

    var models: [RemoteModelOption] = []
    var modelFamilies: [ModelFamilyItem] = []
    var modelMenuRoots: [ModelMenuNode] = []
    var quotaGroups: [QuotaSummaryGroupInfo] = []
    var selectedModel: RemoteModelOption? = nil
    var selectedModelSelection: ModelSelection? = nil

    var userStatus: UserStatusInfo = UserStatusInfo()
    var userAvatarBytes: Data? = nil
    var remoteUserSettings: RemoteUserSettings = RemoteUserSettings()
    var hasLoadedRemoteSettings: Bool = false
    var isSavingRemoteSetting: Bool = false
    var projects: [RemoteProjectInfo] = []
    var isLoadingProjects: Bool = false
    var isSavingProject: Bool = false

    // MARK: - 会话列表、当前会话与子智能体状态

    var summaries: [ConversationSummary] = []
    var hasReceivedSummariesSnapshot: Bool = false
    var subagentsByParent: [String: [ConversationSummary]] = [:]
    var locallyViewedSecByCascade: [String: Int64] = [:]

    var activeCascadeId: String = ""
    var activeTitle: String = ""
    var activeWorkspaceUri: String = ""
    var activeRunStatus: Int = CascadeRunStatus.unspecified

    var steps: [ConversationStep] = []
    var waitingInteractions: [PendingInteractionInfo] = []
    var totalStepCount: Int = 0
    var pageStartIndex: Int = 0
    var hasReceivedStateSnapshot: Bool = false
    var stateLoadTimedOut: Bool = false

    // MARK: - 子智能体独立检视弹窗状态

    var showSubagentSheet: Bool = false
    var inspectedSubagentId: String = ""
    var inspectedSubagentTitle: String = ""
    var inspectedSubagentModelLabel: String = ""
    var inspectedSubagentStatus: Int = CascadeRunStatus.unspecified
    var inspectedSubagentSteps: [ConversationStep] = []
    var inspectedSubagentTotalSteps: Int = 0
    var inspectedSubagentContextUsage: ContextWindowUsageInfo? = nil
    var inspectedSubagentWaiting: [PendingInteractionInfo] = []
    var isLoadingSubagent: Bool = false

    // MARK: - 轮次遥测、进度清单与交互弹窗

    var contextWindowUsage: ContextWindowUsageInfo? = nil
    var executionStatus: ExecutionStatusInfo? = nil
    var backgroundTasks: [BackgroundTaskInfo] = []
    var activeChecklist: [ChecklistStepItem] = []
    var activeFocusText: String = ""
    var latestTaskBoundary: TaskBoundaryInfo? = nil
    var turns: [TurnHeaderInfo] = []

    var pendingAttachments: [NativePendingAttachment] = []
    var isSending: Bool = false
    var isLoadingOlder: Bool = false
    var activeDiffData: TurnDiffData? = nil
    var isLoadingDiff: Bool = false
    var showDiffSheet: Bool = false
    var showConversationDrawer: Bool = false
    var showDevicePicker: Bool = false

    var attachmentCacheVersion: Int = 0
    var filePreviewState: RemoteFilePreviewState = RemoteFilePreviewState()
    var revertConfirmState: RevertConfirmDialogState = RevertConfirmDialogState()
    var draftPrefillRequest: (nonce: Int64, text: String)? = nil

    // MARK: - 内部状态容器与异步流句柄

    @ObservationIgnored let store = ConversationStore()
    @ObservationIgnored let subagentStore = ConversationStore()

    @ObservationIgnored var summariesStream: StreamHandle? = nil
    @ObservationIgnored var agentStateStream: StreamHandle? = nil
    @ObservationIgnored var stateConfigStream: StreamHandle? = nil
    @ObservationIgnored var subagentStateStream: StreamHandle? = nil

    @ObservationIgnored var summaryStreamSeq: Int = 0
    @ObservationIgnored var agentStreamSeq: Int = 0
    @ObservationIgnored var stateConfigSeq: Int = 0
    @ObservationIgnored var subagentStreamSeq: Int = 0

    @ObservationIgnored var summaryRetryAttempt: Int = 0
    @ObservationIgnored var stateRetryAttempt: Int = 0
    @ObservationIgnored var stateConfigRetryAttempt: Int = 0

    @ObservationIgnored var activeSubscriberId: String = ""
    @ObservationIgnored var optimisticUserSteps: [ConversationStep] = []
    @ObservationIgnored var localAttachmentCacheByMsgId: [String: [StepAttachmentInfo]] = [:]
    @ObservationIgnored var localAttachmentCacheByUri: [String: StepAttachmentInfo] = [:]

    @ObservationIgnored var latestJetboxStateSnapshot: JetboxStateSnapshot? = nil
    @ObservationIgnored var lastSyncedRemoteThemeMode: Int = 0
    @ObservationIgnored var loadedAvatarUrl: String = ""
    @ObservationIgnored var lastLoadedProjectsInstance: String = ""
    @ObservationIgnored var hasRequestedInitialInstances: Bool = false

    // 轻量并发任务句柄（MainActor 串行管理取消）
    @ObservationIgnored var instancePollTask: Task<Void, Never>? = nil
    @ObservationIgnored var summaryRetryTask: Task<Void, Never>? = nil
    @ObservationIgnored var summaryWatchdogTask: Task<Void, Never>? = nil
    @ObservationIgnored var stateRetryTask: Task<Void, Never>? = nil
    @ObservationIgnored var stateWatchdogTask: Task<Void, Never>? = nil
    @ObservationIgnored var stateConfigRetryTask: Task<Void, Never>? = nil
    @ObservationIgnored var tailPageTask: Task<Void, Never>? = nil
    @ObservationIgnored var throttledFlushTask: Task<Void, Never>? = nil
    @ObservationIgnored var flushDirty: Bool = false
    @ObservationIgnored var lastFlushUptimeMs: Int64 = 0

    @ObservationIgnored var subagentWatchdogTask: Task<Void, Never>? = nil
    @ObservationIgnored var filePreviewTask: Task<Void, Never>? = nil
    @ObservationIgnored var revertPreviewTask: Task<Void, Never>? = nil
    @ObservationIgnored var userStatusTask: Task<Void, Never>? = nil
    @ObservationIgnored var projectsTask: Task<Void, Never>? = nil

    // 远端附件 LRU 缓存（40 个 / 24MB）与同 URI 并发合并
    @ObservationIgnored var remoteAttachmentBytesCache: [String: Data] = [:]
    @ObservationIgnored var remoteAttachmentLruOrder: [String] = []
    @ObservationIgnored var remoteAttachmentCacheTotalBytes: Int = 0
    @ObservationIgnored var remoteAttachmentFailureUptimeMs: [String: Int64] = [:]
    @ObservationIgnored var inFlightAttachmentWaiters: [String: [CheckedContinuation<Data?, Never>]] = [:]

    @ObservationIgnored var isDisposed: Bool = false

    init(
        appState: AppState,
        proxyProvider: @escaping @Sendable () -> (config: ProxyConfiguration?, generation: Int),
        onRequestWebAuth: @escaping () -> Void,
        onLogoutWebCleanup: @escaping () -> Void
    ) {
        self.appState = appState
        self.client = BoqHttpClient(proxyProvider: proxyProvider)
        self.onRequestWebAuth = onRequestWebAuth
        self.onLogoutWebCleanup = onLogoutWebCleanup
    }

    // MARK: - 快捷派生属性

    var isRunning: Bool {
        activeRunStatus == CascadeRunStatus.running ||
        activeRunStatus == CascadeRunStatus.busy ||
        activeRunStatus == CascadeRunStatus.canceling
    }

    func toRemoteAttachments() -> [RemoteAttachment] {
        pendingAttachments.map { item in
            RemoteAttachment(
                id: item.id,
                name: item.name,
                isImage: item.isImage,
                thumbnailDataURL: item.thumbnailDataURL.isEmpty ? nil : item.thumbnailDataURL
            )
        }
    }

    func activeConversationSubagents() -> [ConversationSummary] {
        guard !activeCascadeId.isEmpty else { return [] }
        return subagentsByParent[activeCascadeId] ?? []
    }

    func runningSubagentCount(for cascadeId: String) -> Int {
        guard !cascadeId.isEmpty else { return 0 }
        return (subagentsByParent[cascadeId] ?? []).count(where: { $0.isWorking })
    }

    func isSummaryUnread(_ item: ConversationSummary) -> Bool {
        let localSec = locallyViewedSecByCascade[item.cascadeId] ?? 0
        return item.isUnreadCompleted(localViewSec: localSec)
    }

    // MARK: - 连接入口、Fast-Path 与实例选择

    func startOrRefresh() async {
        guard !isDisposed else { return }
        hasRequestedInitialInstances = true
        if !(await client.hasGoogleSessionCookie()) {
            enterAuthRequired()
            return
        }

        isAuthRequired = false
        errorMessage = nil

        let rememberedUuid = appState.lastInstanceUuid
        let rememberedInstName = appState.lastInstanceName
        let rememberedCascade = appState.lastCascadeId
        let rememberedTitle = appState.lastCascadeTitle
        let rememberedSteps = appState.lastCascadeStepCount
        let rememberedWs = appState.lastWorkspaceUri

        let canFastPath = !rememberedUuid.isEmpty && selectedInstanceUuid.isEmpty && summariesStream == nil
        if canFastPath {
            selectedInstanceUuid = rememberedUuid
            selectedInstanceName = rememberedInstName.isEmpty ? "远程主机" : rememberedInstName
            selectedInstanceOnline = true
            if !rememberedCascade.isEmpty {
                clearConversationUIState(nextCascadeId: rememberedCascade)
                if !rememberedTitle.isEmpty {
                    activeTitle = rememberedTitle
                }
                if !rememberedWs.isEmpty {
                    activeWorkspaceUri = rememberedWs
                }
                store.resetActiveSession(rememberedCascade)
                openAgentStateStream(instanceUuid: rememberedUuid, cascadeId: rememberedCascade, hintStepCount: rememberedSteps)
            }
            openSummariesStream(instanceUuid: rememberedUuid)
            openJetboxStateStream(instanceUuid: rememberedUuid)
            userStatusTask?.cancel()
            userStatusTask = Task { [weak self] in
                await self?.loadUserModels(instanceUuid: rememberedUuid)
            }
            projectsTask?.cancel()
            projectsTask = Task { [weak self] in
                await self?.loadProjects(instanceUuid: rememberedUuid)
            }
        }

        isConnecting = instances.isEmpty && !canFastPath

        do {
            let list = try await client.listInstances()
            guard !isDisposed else { return }
            instances = list
            isConnecting = false
            startInstancePolling()

            if list.isEmpty {
                selectedInstanceUuid = ""
                selectedInstanceName = ""
                selectedInstanceOnline = false
                stopAllStreams()
                return
            }

            if let currentMatched = list.first(where: { $0.uuid == selectedInstanceUuid && isInstanceAvailable($0.status) }) {
                selectedInstanceName = currentMatched.name
                selectedInstanceOnline = true
                appState.updateLastInstance(uuid: currentMatched.uuid, name: currentMatched.name)
                appState.recordNativeInstance(uuid: currentMatched.uuid, name: currentMatched.name)
                if summariesStream == nil {
                    openSummariesStream(instanceUuid: currentMatched.uuid)
                }
                if stateConfigStream == nil {
                    openJetboxStateStream(instanceUuid: currentMatched.uuid)
                }
                if !activeCascadeId.isEmpty && agentStateStream == nil {
                    openAgentStateStream(instanceUuid: currentMatched.uuid, cascadeId: activeCascadeId, hintStepCount: rememberedSteps)
                }
                return
            }

            if let target = pickPreferredInstance(list) {
                if target.uuid != selectedInstanceUuid {
                    selectInstance(target.uuid)
                } else {
                    selectedInstanceName = target.name
                    selectedInstanceOnline = isInstanceAvailable(target.status)
                    appState.updateLastInstance(uuid: target.uuid, name: target.name)
                    if summariesStream == nil {
                        openSummariesStream(instanceUuid: target.uuid)
                    }
                    if stateConfigStream == nil {
                        openJetboxStateStream(instanceUuid: target.uuid)
                    }
                    if !activeCascadeId.isEmpty && agentStateStream == nil {
                        openAgentStateStream(instanceUuid: target.uuid, cascadeId: activeCascadeId, hintStepCount: rememberedSteps)
                    }
                }
            }
        } catch {
            isConnecting = false
            if !canFastPath {
                handleRpcError(error, fallbackPrefix: "加载远程主机列表失败")
            }
        }
    }

    func pickPreferredInstance(_ list: [RemoteInstance]) -> RemoteInstance? {
        let online = list.filter { isInstanceAvailable($0.status) }
        if !selectedInstanceUuid.isEmpty,
           let matched = online.first(where: { $0.uuid == selectedInstanceUuid }) {
            return matched
        }
        if !appState.lastInstanceUuid.isEmpty,
           let remembered = online.first(where: { $0.uuid == appState.lastInstanceUuid }) {
            return remembered
        }
        return online.first ?? list.first
    }

    func isInstanceAvailable(_ status: Int) -> Bool {
        status == InstanceStatus.connected || status == InstanceStatus.idle
    }

    private func startInstancePolling() {
        instancePollTask?.cancel()
        instancePollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                guard let self, !self.isDisposed, !self.isAuthRequired else { break }
                if let list = try? await self.client.listInstances() {
                    guard !self.isDisposed else { break }
                    self.instances = list
                    if let cur = list.first(where: { $0.uuid == self.selectedInstanceUuid }) {
                        self.selectedInstanceName = cur.name
                        self.selectedInstanceOnline = self.isInstanceAvailable(cur.status)
                    }
                }
            }
        }
    }

    func selectInstance(_ uuid: String) {
        guard !isDisposed, !uuid.isEmpty else { return }
        let matched = instances.first { $0.uuid == uuid }
        let sameHost = selectedInstanceUuid == uuid
        selectedInstanceUuid = uuid
        selectedInstanceName = matched?.name ?? (appState.lastInstanceUuid == uuid ? appState.lastInstanceName : "远程主机")
        selectedInstanceOnline = matched.map { isInstanceAvailable($0.status) } ?? true
        appState.updateLastInstance(uuid: uuid, name: selectedInstanceName)
        appState.recordNativeInstance(uuid: uuid, name: selectedInstanceName)

        if !sameHost {
            stopAllStreams()
            store.clearAll()
            summaries = []
            hasReceivedSummariesSnapshot = false
            subagentsByParent = [:]
            remoteUserSettings = RemoteUserSettings()
            hasLoadedRemoteSettings = false
            latestJetboxStateSnapshot = nil
            projects = []
            clearConversationUIState(nextCascadeId: "")
        }

        openSummariesStream(instanceUuid: uuid)
        openJetboxStateStream(instanceUuid: uuid)
        userStatusTask?.cancel()
        userStatusTask = Task { [weak self] in
            await self?.loadUserModels(instanceUuid: uuid)
        }
        projectsTask?.cancel()
        projectsTask = Task { [weak self] in
            await self?.loadProjects(instanceUuid: uuid)
        }
    }

    func clearConversationUIState(nextCascadeId: String) {
        activeCascadeId = nextCascadeId
        activeTitle = nextCascadeId.isEmpty ? "新对话" : "加载会话中..."
        activeWorkspaceUri = ""
        activeRunStatus = CascadeRunStatus.unspecified
        steps = []
        waitingInteractions = []
        totalStepCount = 0
        pageStartIndex = 0
        hasReceivedStateSnapshot = false
        stateLoadTimedOut = false
        contextWindowUsage = nil
        executionStatus = nil
        backgroundTasks = []
        activeChecklist = []
        activeFocusText = ""
        latestTaskBoundary = nil
        turns = []
        optimisticUserSteps.removeAll()
        appState.updatePendingApproval(pending: false, hint: "")
    }

    func requestWebLogin() {
        onRequestWebAuth()
    }

    func logoutAccount() {
        Task {
            await BoqHttpClient.clearGoogleCookies()
        }
        onLogoutWebCleanup()
        userStatus = UserStatusInfo()
        userAvatarBytes = nil
        loadedAvatarUrl = ""
        instances = []
        selectedInstanceUuid = ""
        selectedInstanceName = ""
        selectedInstanceOnline = false
        summaries = []
        hasReceivedSummariesSnapshot = false
        subagentsByParent = [:]
        projects = []
        latestJetboxStateSnapshot = nil
        remoteUserSettings = RemoteUserSettings()
        hasLoadedRemoteSettings = false
        store.clearAll()
        clearConversationUIState(nextCascadeId: "")
        stopAllStreams()
        isAuthRequired = true
        onRequestWebAuth()
    }

    func enterAuthRequired() {
        isAuthRequired = true
        isConnecting = false
        stopAllStreams()
    }

    func handleRpcError(_ error: Error, fallbackPrefix: String) {
        if let rpcErr = error as? BoqRpcError, rpcErr.authRequired {
            enterAuthRequired()
            return
        }
        let msg = error.localizedDescription.isEmpty ? fallbackPrefix : error.localizedDescription
        errorMessage = "\(fallbackPrefix)：\(msg)"
        appState.showToast("\(fallbackPrefix)：\(msg)")
    }

    func stopAllStreams() {
        summariesStream?.cancel()
        summariesStream = nil
        agentStateStream?.cancel()
        agentStateStream = nil
        stateConfigStream?.cancel()
        stateConfigStream = nil
        subagentStateStream?.cancel()
        subagentStateStream = nil

        summaryRetryTask?.cancel()
        summaryRetryTask = nil
        summaryWatchdogTask?.cancel()
        summaryWatchdogTask = nil
        stateRetryTask?.cancel()
        stateRetryTask = nil
        stateWatchdogTask?.cancel()
        stateWatchdogTask = nil
        stateConfigRetryTask?.cancel()
        stateConfigRetryTask = nil
        tailPageTask?.cancel()
        tailPageTask = nil
        throttledFlushTask?.cancel()
        throttledFlushTask = nil
        subagentWatchdogTask?.cancel()
        subagentWatchdogTask = nil
        instancePollTask?.cancel()
        instancePollTask = nil
        filePreviewTask?.cancel()
        filePreviewTask = nil
        revertPreviewTask?.cancel()
        revertPreviewTask = nil
        userStatusTask?.cancel()
        userStatusTask = nil
        projectsTask?.cancel()
        projectsTask = nil
    }

    func dispose() {
        guard !isDisposed else { return }
        isDisposed = true
        stopAllStreams()
        client.close()
    }
}
