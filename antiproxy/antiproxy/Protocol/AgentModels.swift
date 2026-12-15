import Foundation

/// 远程主机实例状态常量
nonisolated enum InstanceStatus {
    static let unspecified = 0
    static let connected = 1
    static let disconnected = 2
    static let idle = 3
}

/// 会话运行状态常量
nonisolated enum CascadeRunStatus {
    static let unspecified = 0
    static let idle = 1
    static let running = 2
    static let canceling = 3
    static let busy = 4
}

/// 轨迹步骤状态常量
nonisolated enum CortexStepStatus {
    static let unspecified = 0
    static let pending = 1
    static let running = 2
    static let done = 3
    static let invalid = 4
    static let cleared = 5
    static let canceled = 6
    static let error = 7
    static let generating = 8
    static let waiting = 9
    static let queued = 11
    static let interrupted = 12
}

/// 权限作用域常量
nonisolated enum PermissionScope {
    static let unspecified = 0
    static let once = 1
    static let conversation = 2
    static let workspace = 3
    static let global = 4
    static let project = 5
}

/// 任务边界阶段常量
nonisolated enum TaskBoundaryMode {
    static let unspecified = 0
    static let planning = 1
    static let execution = 2
    static let verification = 3
}

/// 轨迹类型常量
nonisolated enum CortexTrajectoryType {
    static let unspecified = 0
    static let cascade = 4
    static let interactiveCascade = 17
    static let browser = 20
    static let sideQuestion = 22
    static let commitMessageGeneration = 23
}

/// 轨迹来源常量
nonisolated enum CortexTrajectorySource {
    static let unspecified = 0
    static let subagent = 16
    static let jetbox = 18
    static let agentApi = 19
    static let cider = 20
}

nonisolated struct RemoteInstance: Identifiable, Hashable, Sendable {
    var id: String { uuid }
    let uuid: String
    let name: String
    let version: String
    let supportsChunking: Bool
    let webrtcMeshReady: Bool
    let status: Int
    let lastUpdatedSec: Int64
}

nonisolated struct PermissionGrantsInfo: Equatable, Hashable, Sendable {
    var allow: [String] = []
    var deny: [String] = []
    var ask: [String] = []
}

nonisolated enum SiteRuleMode: String, CaseIterable, Identifiable, Sendable {
    case allow = "允许"
    case ask = "询问"
    case deny = "拒绝"

    var id: String { rawValue }
    var label: String { rawValue }
}

nonisolated struct BrowserSiteRule: Identifiable, Equatable, Hashable, Sendable {
    var id: String { "\(host.lowercased())_\(mode.rawValue)" }
    let host: String
    let mode: SiteRuleMode
}

nonisolated func normalizeBrowserSiteTarget(_ raw: String) -> String {
    var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    let lower = s.lowercased()
    if lower.hasPrefix("https://") {
        s = String(s.dropFirst(8))
    } else if lower.hasPrefix("http://") {
        s = String(s.dropFirst(7))
    }
    while s.hasSuffix("/") {
        s.removeLast()
    }
    return s.trimmingCharacters(in: .whitespacesAndNewlines)
}

private nonisolated func parseBrowserSiteRuleEntry(_ entry: String) -> String? {
    let trimmed = entry.trimmingCharacters(in: .whitespacesAndNewlines)
    let prefix: String
    if trimmed.hasPrefix("read_url(") && trimmed.hasSuffix(")") {
        prefix = "read_url("
    } else if trimmed.hasPrefix("execute_url(") && trimmed.hasSuffix(")") {
        prefix = "execute_url("
    } else {
        return nil
    }
    let inner = String(trimmed.dropFirst(prefix.count).dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
    return inner.isEmpty ? nil : inner
}

nonisolated func extractBrowserSiteRules(_ grants: PermissionGrantsInfo) -> [BrowserSiteRule] {
    var merged: [String: (host: String, mode: SiteRuleMode)] = [:]
    func rank(_ mode: SiteRuleMode) -> Int {
        switch mode {
        case .allow: return 0
        case .ask: return 1
        case .deny: return 2
        }
    }
    func ingest(_ entries: [String], mode: SiteRuleMode) {
        for raw in entries {
            guard let host = parseBrowserSiteRuleEntry(raw) else { continue }
            let key = host.lowercased()
            if let prev = merged[key] {
                if rank(mode) > rank(prev.mode) {
                    merged[key] = (prev.host, mode)
                }
            } else {
                merged[key] = (host, mode)
            }
        }
    }
    ingest(grants.allow, mode: .allow)
    ingest(grants.ask, mode: .ask)
    ingest(grants.deny, mode: .deny)

    func orderIndex(_ mode: SiteRuleMode) -> Int {
        switch mode {
        case .allow: return 0
        case .ask: return 1
        case .deny: return 2
        }
    }
    return merged.values
        .map { BrowserSiteRule(host: $0.host, mode: $0.mode) }
        .sorted { lhs, rhs in
            let lOrd = orderIndex(lhs.mode)
            let rOrd = orderIndex(rhs.mode)
            if lOrd != rOrd { return lOrd < rOrd }
            return lhs.host.lowercased() < rhs.host.lowercased()
        }
}

nonisolated func applyBrowserSiteRule(
    grants: PermissionGrantsInfo,
    rawHost: String,
    newMode: SiteRuleMode?
) -> PermissionGrantsInfo {
    let host = normalizeBrowserSiteTarget(rawHost)
    guard !host.isEmpty else { return grants }

    func stripHost(_ entries: [String]) -> [String] {
        entries.filter { entry in
            guard let parsed = parseBrowserSiteRuleEntry(entry) else { return true }
            return parsed.lowercased() != host.lowercased()
        }
    }

    var allowList = stripHost(grants.allow)
    var askList = stripHost(grants.ask)
    var denyList = stripHost(grants.deny)

    if let newMode {
        let added = ["read_url(\(host))", "execute_url(\(host))"]
        switch newMode {
        case .allow: allowList.append(contentsOf: added)
        case .ask: askList.append(contentsOf: added)
        case .deny: denyList.append(contentsOf: added)
        }
    }

    func dedup(_ arr: [String]) -> [String] {
        var seen = Set<String>()
        return arr.filter { seen.insert($0).inserted }
    }

    return PermissionGrantsInfo(
        allow: dedup(allowList),
        deny: dedup(denyList),
        ask: dedup(askList)
    )
}

nonisolated struct ProjectSettingsInfo: Equatable, Hashable, Sendable {
    var fileAccessPolicy: Int = 0
    var internetPolicy: Int = 0
    var sandboxMode: Bool? = nil
    var autoExecutionPolicy: Int = 0
    var artifactReviewMode: Int = 0
    var shellSetupScript: String = ""
    var permissionPreset: Int = 0
}

nonisolated struct RemoteProjectInfo: Identifiable, Equatable, Hashable, Sendable {
    var id: String = ""
    var name: String = ""
    var updatedAtSec: Int64 = 0
    var isWorkspaceOnly: Bool = false
    var archived: Bool = false
    var backendType: Int = 0
    var folderUris: [String] = []
    var permissionGrants: PermissionGrantsInfo = PermissionGrantsInfo()
    var settings: ProjectSettingsInfo = ProjectSettingsInfo()
    var rawProjectBytes: Data = Data()
    var rawPermissionGrantsWrapperBytes: Data = Data()
    var rawSettingsBytes: Data = Data()
}

nonisolated struct ContextWindowSpec: Equatable, Hashable, Sendable {
    let name: String
    let description: String
    let expensive: Bool
}

nonisolated struct RemoteModelOption: Identifiable, Equatable, Hashable, Sendable {
    var id: String { modelId.isEmpty ? label : "\(modelId)_\(modelEnum)_\(label)" }
    let label: String
    let modelId: String
    let modelEnum: Int
    let aliasEnum: Int
    let disabled: Bool
    let isRecommended: Bool
    let supportsImages: Bool
    let remainingFraction: Float
    let description: String
    var tagTitle: String = ""
    var tagDescription: String = ""
    var contextWindowOptions: [ContextWindowSpec] = []
    var isPremium: Bool = false
    var provider: Int = 0
    var hasQuotaInfo: Bool = false
    var quotaResetTimeSec: Int64 = 0
}

nonisolated struct QuotaSummaryBucketInfo: Identifiable, Equatable, Hashable, Sendable {
    var id: String { bucketId.isEmpty ? displayName : bucketId }
    let bucketId: String
    let displayName: String
    let window: String
    let remainingFraction: Float?
    let remainingAmount: Int64?
    let resetTimeSec: Int64
    let description: String
    let disabled: Bool
}

nonisolated struct QuotaSummaryGroupInfo: Identifiable, Equatable, Hashable, Sendable {
    var id: String { displayName }
    let displayName: String
    let description: String
    let buckets: [QuotaSummaryBucketInfo]
}

nonisolated struct ThinkingLevelOption: Equatable, Hashable, Sendable {
    let suffix: String
    let displayName: String
}

nonisolated struct ModelVariantGroup: Equatable, Hashable, Sendable {
    let groupKey: String
    let displayName: String
    let defaultThinkingSuffix: String
    let thinkingLevels: [ThinkingLevelOption]
}

nonisolated struct ModelSortGroup: Equatable, Hashable, Sendable {
    let groupName: String
    let modelLabels: [String]
}

nonisolated struct ModelSortSection: Equatable, Hashable, Sendable {
    let name: String
    let groups: [ModelSortGroup]
}

nonisolated struct ModelVariantChoice: Equatable, Hashable, Sendable {
    let effortKey: String
    let effortLabel: String
    let option: RemoteModelOption
}

nonisolated struct ModelFamilyItem: Identifiable, Equatable, Hashable, Sendable {
    var id: String { familyKey }
    let familyKey: String
    let displayName: String
    let groupName: String
    let defaultOption: RemoteModelOption
    let variants: [ModelVariantChoice]
}

nonisolated enum ModelChildLayout: Sendable {
    case list
    case chips
}

/// 完整模型选择状态（覆盖普通模型、思考深度、Orchestrator 规划/执行组合及上下文窗口）
nonisolated struct ModelSelection: Equatable, Hashable, Sendable {
    let primaryModel: RemoteModelOption
    let displayPath: [String]
    let compactBadge: String
    var isOrchestrator: Bool = false
    var orchestratorPlanner: RemoteModelOption? = nil
    var orchestratorExecutor: RemoteModelOption? = nil
    var contextWindowName: String = ""

    var effectivePlanModel: RemoteModelOption {
        orchestratorPlanner ?? primaryModel
    }

    var selectionKey: String {
        let primaryKey = primaryModel.modelId.isEmpty ? primaryModel.label : primaryModel.modelId
        let plannerKey = orchestratorPlanner.map { $0.modelId.isEmpty ? $0.label : $0.modelId } ?? ""
        return "\(isOrchestrator ? "orch" : "std")|\(primaryKey)|\(plannerKey)|\(contextWindowName)"
    }
}

/// 通用多级模型菜单树节点（支持 1/2/3/4/N 级任意嵌套，无层数硬编码上限）
nonisolated indirect enum ModelMenuNode: Identifiable, Equatable, Hashable, Sendable {
    case branch(BranchData)
    case leaf(LeafData)

    nonisolated struct BranchData: Equatable, Hashable, Sendable {
        let nodeKey: String
        let title: String
        var subtitle: String = ""
        var badgeText: String = ""
        var badgeDescription: String = ""
        var quotaFraction: Float? = nil
        var quotaResetTimeSec: Int64 = 0
        var groupName: String = ""
        var childSectionTitle: String = ""
        var childLayout: ModelChildLayout = .list
        let children: [ModelMenuNode]
        var defaultSelection: ModelSelection? = nil
    }

    nonisolated struct LeafData: Equatable, Hashable, Sendable {
        let nodeKey: String
        let title: String
        var subtitle: String = ""
        var badgeText: String = ""
        var badgeDescription: String = ""
        var quotaFraction: Float? = nil
        var quotaResetTimeSec: Int64 = 0
        var groupName: String = ""
        let selection: ModelSelection
    }

    var id: String { nodeKey }

    var nodeKey: String {
        switch self {
        case .branch(let b): return b.nodeKey
        case .leaf(let l): return l.nodeKey
        }
    }

    var title: String {
        switch self {
        case .branch(let b): return b.title
        case .leaf(let l): return l.title
        }
    }

    var subtitle: String {
        switch self {
        case .branch(let b): return b.subtitle
        case .leaf(let l): return l.subtitle
        }
    }

    var badgeText: String {
        switch self {
        case .branch(let b): return b.badgeText
        case .leaf(let l): return l.badgeText
        }
    }

    var badgeDescription: String {
        switch self {
        case .branch(let b): return b.badgeDescription
        case .leaf(let l): return l.badgeDescription
        }
    }

    var quotaFraction: Float? {
        switch self {
        case .branch(let b): return b.quotaFraction
        case .leaf(let l): return l.quotaFraction
        }
    }

    var quotaResetTimeSec: Int64 {
        switch self {
        case .branch(let b): return b.quotaResetTimeSec
        case .leaf(let l): return l.quotaResetTimeSec
        }
    }

    var groupName: String {
        switch self {
        case .branch(let b): return b.groupName
        case .leaf(let l): return l.groupName
        }
    }

    func containsSelection(_ key: String) -> Bool {
        guard !key.isEmpty else { return false }
        switch self {
        case .leaf(let l): return l.selection.selectionKey == key
        case .branch(let b): return b.children.contains { $0.containsSelection(key) }
        }
    }

    func findActiveLeaf(_ key: String) -> LeafData? {
        guard !key.isEmpty else { return nil }
        switch self {
        case .leaf(let l):
            return l.selection.selectionKey == key ? l : nil
        case .branch(let b):
            for child in b.children {
                if let found = child.findActiveLeaf(key) {
                    return found
                }
            }
            return nil
        }
    }

    func firstLeafSelection() -> ModelSelection? {
        switch self {
        case .leaf(let l): return l.selection
        case .branch(let b):
            if let def = b.defaultSelection { return def }
            for child in b.children {
                if let found = child.firstLeafSelection() {
                    return found
                }
            }
            return nil
        }
    }
}

nonisolated struct UserStatusInfo: Equatable, Sendable {
    var isPro: Bool = false
    var name: String = ""
    var email: String = ""
    var profilePictureUrl: String = ""
    var tierName: String = ""
    var planName: String = ""
    var availableAiCredits: Int64 = 0
    var usedPromptCredits: Int64 = 0
    var usedFlowCredits: Int64 = 0
    var models: [RemoteModelOption] = []
    var modelSorts: [ModelSortSection] = []
    var groupedModels: [ModelVariantGroup] = []
}

nonisolated struct RemoteUserSettings: Equatable, Sendable {
    var autoExecutionPolicy: Int = 0
    var allowNonWorkspaceFiles: Bool = false
    var allowGitignoreFiles: Bool = false
    var enableTerminalSandbox: Bool = false
    var sandboxAllowNetwork: Bool = false
    var internetAccessPolicy: Int = 0
    var themeMode: Int = 0
    var browserJsExecutionPolicy: Int = 0
    var remoteControlEnabled: Bool = false
    var useAiCredits: Bool = false
    var conversationWidth: Int = 1
    var remoteControlHostname: String = ""
    var queuedMessageDeliveryStrategy: Int = 0
    var enableNotifications: Bool = true
    var shellSetupScript: String = ""
    var enableSounds: Bool = true
    var cliRemoteControlHostname: String = ""
    var terminalPlacement: Int = 1
    var agentSoundVolume: Int = 50
    var verboseConversationSteps: Bool = false
    var contextUsageIndicatorEnabled: Bool = true
    var artifactWidth: Int = 1
    var contrastLevel: Int = 1
    var guidedModelSelection: Bool = false
    var nativeMemoryEnabled: Bool = true
    var globalPermissionGrants: PermissionGrantsInfo = PermissionGrantsInfo()
}

nonisolated struct JetboxStateSnapshot: Sendable {
    var rawStateBytes: Data = Data()
    var rawAppStateBytes: Data = Data()
    var rawUserConfigBytes: Data = Data()
    var rawUserSettingsBytes: Data = Data()
    var userSettings: RemoteUserSettings = RemoteUserSettings()
}

nonisolated enum InteractionKind: Sendable {
    case runCommand
    case sendCommandInput
    case filePermission
    case permission
    case askQuestion
    case approval
    case other
}

nonisolated struct AskQuestionOptionItem: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let text: String
}

nonisolated struct AskQuestionEntryInfo: Identifiable, Equatable, Hashable, Sendable {
    var id: String { question }
    let question: String
    let options: [AskQuestionOptionItem]
    let isMultiSelect: Bool
    var selectedOptionIds: [String] = []
    var writeInResponse: String = ""
    var skipped: Bool = false
}

nonisolated struct AskQuestionAnswer: Equatable, Sendable {
    var selectedOptionIds: [String] = []
    var writeInResponse: String = ""
    var skipped: Bool = false
}

nonisolated struct PendingInteractionInfo: Identifiable, Equatable, Sendable {
    var id: String { "\(stepIndex)_\(title)" }
    let kind: InteractionKind
    var stepIndex: Int
    let title: String
    var detail: String
    var proposedCommand: String
    let targetPath: String
    let reason: String
    let actionDescription: String
    var askQuestions: [AskQuestionEntryInfo] = []
}

nonisolated enum ChecklistStatus: Sendable {
    case pending
    case inProgress
    case done
    case skipped
    case failed
}

nonisolated struct ChecklistStepItem: Identifiable, Equatable, Sendable {
    var id: String { "\(title)_\(status)" }
    let title: String
    let status: ChecklistStatus
}

nonisolated struct TaskBoundaryInfo: Equatable, Sendable {
    let taskName: String
    let taskStatus: String
    let taskSummary: String
    let mode: Int
    let deltaSummary: String
}

nonisolated struct ContextWindowUsageInfo: Equatable, Sendable {
    let estimatedTokensUsed: Int
    let maxContextTokens: Int
    let estimatedAfterCompaction: Bool
}

nonisolated struct ExecutionStatusInfo: Equatable, Sendable {
    var initialization: String = ""
    var modelAttempt: Int = 0
    var modelMaxAttempts: Int = 0
}

nonisolated struct BackgroundTaskInfo: Identifiable, Equatable, Sendable {
    var id: String { taskId }
    let taskId: String
    let toolName: String
    let toolSummary: String
    let description: String
    let stepIndex: Int
    let isDaemon: Bool
}

nonisolated struct TurnHeaderInfo: Identifiable, Equatable, Sendable {
    var id: Int { index }
    let index: Int
    let startStepIndex: Int
    let startTimeSec: Int64
}

nonisolated struct SubagentSpecInfo: Equatable, Sendable {
    var typeName: String = ""
    var role: String = ""
    var initialPrompt: String = ""
    var modelEnum: Int = 0
    var modelTier: Int = 0
    var modelOption: String = ""
}

nonisolated struct SubagentInvocationItem: Identifiable, Equatable, Sendable {
    var id: String { "\(conversationId)_\(role)_\(taskName)" }
    var conversationId: String = ""
    var typeName: String = ""
    var role: String = ""
    var prompt: String = ""
    var taskName: String = ""
    var modelEnum: Int = 0
    var modelTier: Int = 0
    var modelOption: String = ""
    var isBrowser: Bool = false
}

nonisolated struct ObservedModelConfig: Equatable, Sendable {
    var planModelEnum: Int = 0
    var requestedModelEnum: Int = 0
    var requestedAliasEnum: Int = 0
    var modelName: String = ""
    var executionModelEnum: Int = 0
    var contextWindow: String = ""
    var generatorModelEnum: Int = 0

    var hasAnySignal: Bool {
        planModelEnum > 0 ||
        requestedModelEnum > 0 ||
        requestedAliasEnum > 0 ||
        !modelName.isEmpty ||
        executionModelEnum > 0 ||
        generatorModelEnum > 0
    }
}

nonisolated struct ConversationSummary: Identifiable, Equatable, Sendable {
    var id: String { cascadeId }
    var cascadeId: String
    var summary: String = ""
    var stepCount: Int = 0
    var status: Int = CascadeRunStatus.unspecified
    var lastModifiedSec: Int64 = 0
    var createdSec: Int64 = 0
    var trajectoryId: String = ""
    var workspaceName: String = ""
    var workspaceUri: String = ""
    var branchName: String = ""
    var projectId: String = ""
    var waitingCount: Int = 0
    var hasRunningSubagents: Bool = false
    var annotationTitle: String = ""
    var archived: Bool = false
    var pinned: Bool = false
    var lastUserViewSec: Int64 = 0
    var markedAsUnread: Bool = false
    var planExecute: Bool = false
    var parentConversationId: String = ""
    var rootConversationId: String = ""
    var subagentSpec: SubagentSpecInfo? = nil
    var hideFromConversationList: Bool = false
    var sourceToolParentConversationId: String = ""
    var sourceToolTitle: String = ""
    var isBattleModeFork: Bool = false
    var nestingDepth: Int = 0
    var hasActiveChildren: Bool = false
    var source: Int = CortexTrajectorySource.unspecified
    var notFullyIdle: Bool = false
    var trajectoryType: Int = CortexTrajectoryType.unspecified
    var killed: Bool = false
    var backgroundTaskCount: Int = 0
    var offlineRemoteControlCache: Bool = false

    var effectiveTitle: String {
        let base = annotationTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? summary : annotationTitle
        return base.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var effectiveParentId: String {
        let primary = parentConversationId.trimmingCharacters(in: .whitespacesAndNewlines)
        if !primary.isEmpty { return primary }
        if hideFromConversationList {
            return sourceToolParentConversationId.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return ""
    }

    var isSubagentOrInternal: Bool {
        !effectiveParentId.isEmpty ||
        subagentSpec != nil ||
        source == CortexTrajectorySource.subagent ||
        nestingDepth > 0 ||
        isBattleModeFork ||
        trajectoryType == CortexTrajectoryType.sideQuestion ||
        trajectoryType == CortexTrajectoryType.commitMessageGeneration ||
        trajectoryType == CortexTrajectoryType.browser ||
        hideFromConversationList
    }

    var isVisibleTopLevel: Bool {
        !isSubagentOrInternal &&
        !archived &&
        !(stepCount == 0 && effectiveTitle.isEmpty && status == CascadeRunStatus.unspecified && waitingCount == 0)
    }

    var isWorking: Bool {
        !killed && (
            status == CascadeRunStatus.running ||
            status == CascadeRunStatus.busy ||
            status == CascadeRunStatus.canceling ||
            hasRunningSubagents ||
            hasActiveChildren ||
            notFullyIdle
        )
    }

    func isUnreadCompleted(localViewSec: Int64 = 0) -> Bool {
        if isWorking || waitingCount > 0 || offlineRemoteControlCache { return false }
        if markedAsUnread { return true }
        let baselineViewSec = max(lastUserViewSec, localViewSec)
        return lastModifiedSec > 0 && lastModifiedSec > baselineViewSec
    }

    var subagentDisplayName: String {
        if let role = subagentSpec?.role.trimmingCharacters(in: .whitespacesAndNewlines), !role.isEmpty {
            return role
        }
        let srcTitle = sourceToolTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !srcTitle.isEmpty { return srcTitle }
        if !effectiveTitle.isEmpty { return effectiveTitle }
        switch subagentSpec?.typeName.lowercased() {
        case "browser": return "浏览器子智能体"
        case "research": return "代码研究子智能体"
        case "image-generator": return "图像生成子智能体"
        default:
            let tn = subagentSpec?.typeName.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return tn.isEmpty ? "子智能体" : tn
        }
    }
}

nonisolated enum StepVisualKind: Sendable {
    case userInput
    case plannerResponse
    case runCommand
    case codeAction
    case taskBoundary
    case askQuestion
    case checklistUpdate
    case focusUpdate
    case subagentCall
    case toolGeneric
}

nonisolated struct StepAttachmentInfo: Identifiable, Equatable, Hashable, Sendable {
    var id: String { "\(uri)_\(displayName)_\(mimeType)" }
    let displayName: String
    let mimeType: String
    var uri: String = ""
    var thumbnailDataURL: String = ""
    var durationSec: Int = 0

    var isImage: Bool {
        mimeType.lowercased().hasPrefix("image/")
    }

    var isAudio: Bool {
        mimeType.lowercased().hasPrefix("audio/")
    }
}

nonisolated struct ConversationStep: Identifiable, Equatable, Sendable {
    var id: String {
        if isOptimistic && !clientMessageId.isEmpty {
            return "opt_\(clientMessageId)"
        }
        return "step_\(stepIndex)"
    }
    var stepIndex: Int
    var stepType: Int = 0
    var status: Int = CortexStepStatus.unspecified
    var kind: StepVisualKind = .toolGeneric
    var createdAtSec: Int64 = 0
    var toolSummary: String = ""
    var toolAction: String = ""
    var errorMessage: String = ""
    var userText: String = ""
    var attachmentCount: Int = 0
    var attachments: [StepAttachmentInfo] = []
    var clientMessageId: String = ""
    var isOptimistic: Bool = false
    var thinkingText: String = ""
    var thinkingDurationSec: Int = 0
    var responseText: String = ""
    var toolCallNames: [String] = []
    var commandLine: String = ""
    var proposedCommandLine: String = ""
    var cwd: String = ""
    var exitCode: Int? = nil
    var commandOutput: String = ""
    var userRejected: Bool = false
    var editInstruction: String = ""
    var editTargetUri: String = ""
    var editAdditions: Int = 0
    var editDeletions: Int = 0
    var pendingInteraction: PendingInteractionInfo? = nil
    var taskBoundary: TaskBoundaryInfo? = nil
    var askQuestions: [AskQuestionEntryInfo] = []
    var reviewFiles: [String] = []
    var reviewFileUris: [String] = []
    var genericToolName: String = ""
    var genericTitle: String = ""
    var genericMarkdown: String = ""
    var genericHidden: Bool = false
    var checklistItems: [ChecklistStepItem] = []
    var focusText: String = ""
    var detailSubtitle: String = ""
    var subagentCalls: [SubagentInvocationItem] = []
    var userModelConfig: ObservedModelConfig? = nil
    var stepGeneratorModelEnum: Int = 0
    var stepRequestedModelEnum: Int = 0
    var stepRequestedAliasEnum: Int = 0
}

nonisolated struct WaitingStepEntry: Sendable {
    let stepIndex: Int
    let step: ConversationStep
}

nonisolated struct StepsUpdateData: Sendable {
    var indices: [Int] = []
    var steps: [ConversationStep] = []
    var totalLength: Int = 0
    var hasPageBounds: Bool = false
    var pageStart: Int = 0
    var pageEnd: Int = 0
}

nonisolated struct AgentStateUpdateData: Sendable {
    var conversationId: String = ""
    var trajectoryId: String = ""
    var status: Int = CascadeRunStatus.unspecified
    var fullyIdle: Bool = false
    var stepsUpdate: StepsUpdateData? = nil
    var waitingSteps: [WaitingStepEntry] = []
    var contextWindowUsage: ContextWindowUsageInfo? = nil
    var executionStatus: ExecutionStatusInfo? = nil
    var backgroundTasks: [BackgroundTaskInfo]? = nil
    var turns: [TurnHeaderInfo]? = nil
    var turnsTotalLength: Int = 0
    var observedModelConfig: ObservedModelConfig? = nil
}

nonisolated struct SummaryUpdatesBatch: Sendable {
    var updates: [ConversationSummary] = []
    var deletes: [String] = []
}

nonisolated struct TurnFileDiff: Identifiable, Equatable, Sendable {
    var id: String { "\(fileUri)_\(additions)_\(deletions)" }
    var fileUri: String = ""
    var displayPath: String = ""
    var additions: Int = 0
    var deletions: Int = 0
    var originalContents: String = ""
    var modifiedContents: String = ""
    var isArtifactFile: Bool = false
}

nonisolated struct TurnDiffData: Sendable {
    let stepIndex: Int
    var totalAdditions: Int = 0
    var totalDeletions: Int = 0
    var files: [TurnFileDiff] = []
}

nonisolated struct UploadedMediaRef: Sendable {
    let uri: String
    let mimeType: String
    let displayName: String
}

nonisolated struct NativePendingAttachment: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let name: String
    let mime: String
    let data: Data
    let thumbnailDataURL: String
    let isImage: Bool
    var durationSec: Int = 0
}

/// 远端文件节点类型（对齐 exa.language_server_pb.FileType）
nonisolated enum RemoteFileType {
    static let unspecified = 0
    static let file = 1
    static let directory = 2
    static let symlink = 3
}

/// LanguageServerService/StatUri 响应模型
nonisolated struct StatUriResult: Sendable {
    var fileType: Int = RemoteFileType.unspecified
    var modTimeSec: Int64 = 0
    var normalizedUri: String = ""
    var sizeBytes: Int64 = 0
    var inlineContent: Data? = nil
    var hasInlineContent: Bool = false
}

/// LanguageServerService/ReadFile 响应模型
nonisolated struct ReadFileResult: Sendable {
    var content: Data = Data()
    var languageEnum: Int = 0
    var truncated: Bool = false
}

/// 解析后的文件链接与行号定位信息
nonisolated struct ParsedFileLink: Equatable, Hashable, Sendable {
    let rawUrl: String
    let cleanUri: String
    let displayPath: String
    let fileName: String
    var startLine: Int? = nil
    var endLine: Int? = nil
}

/// 远端文件内容渲染分类
nonisolated enum RemoteFileContentKind: Sendable {
    case text
    case markdown
    case image
    case binary
    case directory
}

/// 远端文件内置预览弹窗状态
nonisolated struct RemoteFilePreviewState: Equatable, Sendable {
    var isVisible: Bool = false
    var link: ParsedFileLink? = nil
    var isLoading: Bool = false
    var errorMessage: String? = nil
    var kind: RemoteFileContentKind = .text
    var textContent: String = ""
    var rawBytes: Data? = nil
    var mimeType: String = ""
    var sizeBytes: Int64 = 0
    var truncated: Bool = false
    var historyStack: [ParsedFileLink] = []
}

/// 撤回代码变更预览条目（对齐 exa.language_server_pb.CodeEditRevertPreview）
nonisolated struct RevertFilePreviewItem: Identifiable, Equatable, Sendable {
    var id: String { "\(fileUri)_\(actionType)" }
    let fileUri: String
    let displayPath: String
    var actionType: Int = 0
}

/// 撤回/编辑消息确认弹窗状态
nonisolated struct RevertConfirmDialogState: Equatable, Sendable {
    var isVisible: Bool = false
    var targetStep: ConversationStep? = nil
    var isEditMode: Bool = false
    var isLoadingPreview: Bool = false
    var isSubmitting: Bool = false
    var affectedFiles: [RevertFilePreviewItem] = []
    var conversationOnly: Bool = false
    var errorMessage: String? = nil
}
