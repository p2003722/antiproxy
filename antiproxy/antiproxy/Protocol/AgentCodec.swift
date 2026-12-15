import Foundation

nonisolated enum AgentRPC {
    static let lsPrefix = "/exa.language_server_pb.LanguageServerService/"

    static let getStatus = "\(lsPrefix)GetStatus"
    static let readProjects = "\(lsPrefix)ReadProjects"
    static let listProjects = "\(lsPrefix)ListProjects"
    static let updateProject = "\(lsPrefix)UpdateProject"
    static let deleteProject = "\(lsPrefix)DeleteProject"
    static let getPermissionSettings = "\(lsPrefix)GetPermissionSettings"
    static let updatePermissionSettings = "\(lsPrefix)UpdatePermissionSettings"
    static let getUserStatus = "\(lsPrefix)GetUserStatus"
    static let getProfileData = "\(lsPrefix)GetProfileData"
    static let retrieveUserQuotaSummary = "\(lsPrefix)RetrieveUserQuotaSummary"
    static let subscribeSummaries = "\(lsPrefix)JetboxSubscribeToSummaries"
    static let subscribeState = "\(lsPrefix)JetboxSubscribeToState"
    static let jetboxWriteState = "\(lsPrefix)JetboxWriteState"
    static let streamAgentState = "\(lsPrefix)StreamAgentStateUpdates"
    static let requestAgentPage = "\(lsPrefix)RequestAgentStatePageUpdate"
    static let getCascadeTrajectory = "\(lsPrefix)GetCascadeTrajectory"
    static let startCascade = "\(lsPrefix)StartCascade"
    static let sendUserMessage = "\(lsPrefix)SendUserCascadeMessage"
    static let cancelCascade = "\(lsPrefix)CancelCascadeInvocation"
    static let handleInteraction = "\(lsPrefix)HandleCascadeUserInteraction"
    static let getTurnDiff = "\(lsPrefix)GetTurnDiff"
    static let saveMedia = "\(lsPrefix)SaveMediaAsArtifact"
    static let updateConversationAnnotations = "\(lsPrefix)UpdateConversationAnnotations"
    static let statUri = "\(lsPrefix)StatUri"
    static let readFile = "\(lsPrefix)ReadFile"
    static let getRevertPreview = "\(lsPrefix)GetRevertPreview"
    static let revertToStep = "\(lsPrefix)RevertToCascadeStep"
    static let deleteQueuedStep = "\(lsPrefix)DeleteQueuedUserInputStep"
}

/// Antigravity LanguageServerService 核心 RPC 二进制 Protobuf 编解码器
nonisolated enum AgentCodec {
    static let trajectoryVerbosityProdUI = 2

    struct ListProjectsDecoded: Sendable {
        var projectIds: [String] = []
        var inlineProjects: [RemoteProjectInfo] = []
    }

    // MARK: - Metadata & GetStatus

    /// 构造通用 Metadata 消息（exa.codeium_common_pb.Metadata）
    static func encodeMetadata(sessionId: String = "") -> Data {
        let w = ProtoWriter()
        w.writeString(1, "Antigravity")
        w.writeString(2, "2.40.0")
        w.writeString(4, "zh-CN")
        #if os(macOS)
        w.writeString(5, "macos")
        #else
        w.writeString(5, "ios")
        #endif
        w.writeString(7, "2.40.0")
        if !sessionId.isEmpty {
            w.writeString(10, sessionId)
        }
        w.writeString(12, "antigravity-remote")
        return w.toData()
    }

    static func encodeGetStatusRequest() -> Data {
        let w = ProtoWriter()
        w.writeMessage(1, encodeMetadata())
        return w.toData()
    }

    // MARK: - Projects & PermissionGrants

    static func encodeListProjectsRequest() -> Data {
        Data()
    }

    static func encodeReadProjectsRequest(ids: [String] = []) -> Data {
        let w = ProtoWriter()
        for id in ids {
            w.writeString(1, id)
        }
        return w.toData()
    }

    static func decodeListProjectsResponse(_ bytes: Data) -> ListProjectsDecoded {
        var ids: [String] = []
        var seenIds = Set<String>()
        var inline: [RemoteProjectInfo] = []
        let r = ProtoReader(bytes)
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 1 && tag.wireType == ProtoWireType.lengthDelimited {
                let raw = r.readBytes()
                if raw.isEmpty { continue }
                if looksLikeEncodedProjectMessage(raw) {
                    let p = decodeProjectBytes(raw)
                    if !p.id.isEmpty || !p.name.isEmpty {
                        inline.append(p)
                        continue
                    }
                }
                let text = utf8Decode(raw).trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty && looksLikeReadableText(text) && seenIds.insert(text).inserted {
                    ids.append(text)
                }
            } else {
                r.skipField(tag.wireType)
            }
        }
        return ListProjectsDecoded(projectIds: ids, inlineProjects: inline)
    }

    private static func looksLikeEncodedProjectMessage(_ raw: Data) -> Bool {
        guard raw.count >= 4 else { return false }
        let probe = ProtoReader(raw)
        var hasField1String = false
        var hasSubMessageField = false
        while probe.hasMore {
            guard let tag = probe.readTag() else { return false }
            switch tag.fieldNumber {
            case 1:
                if tag.wireType != ProtoWireType.lengthDelimited { return false }
                let s = probe.readString()
                if !s.isEmpty && looksLikeReadableText(s) {
                    hasField1String = true
                }
            case 2, 6, 9, 10, 11:
                if tag.wireType == ProtoWireType.lengthDelimited {
                    hasSubMessageField = true
                }
                probe.skipField(tag.wireType)
            default:
                probe.skipField(tag.wireType)
            }
        }
        return hasField1String && hasSubMessageField
    }

    static func decodeReadProjectsResponse(_ bytes: Data) -> [RemoteProjectInfo] {
        var out: [RemoteProjectInfo] = []
        let r = ProtoReader(bytes)
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 1 && tag.wireType == ProtoWireType.lengthDelimited {
                out.append(decodeProjectBytes(r.readBytes()))
            } else {
                r.skipField(tag.wireType)
            }
        }
        return out
    }

    static func decodeProjectBytes(_ rawBytes: Data) -> RemoteProjectInfo {
        var id = ""
        var name = ""
        var updatedAtSec: Int64 = 0
        var isWorkspaceOnly = false
        var archived = false
        var backendType = 0
        var folderUris: [String] = []
        var seenFolders = Set<String>()
        var grants = PermissionGrantsInfo()
        var settings = ProjectSettingsInfo()
        var rawGrantsWrapper = Data()
        var rawSettings = Data()

        let r = ProtoReader(rawBytes)
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1:
                id = r.readString()
            case 2:
                name = r.readString()
            case 6 where tag.wireType == ProtoWireType.lengthDelimited:
                for u in decodeProjectResources(r.readSubReader()) where seenFolders.insert(u).inserted {
                    folderUris.append(u)
                }
            case 9 where tag.wireType == ProtoWireType.lengthDelimited:
                rawGrantsWrapper = r.readBytes()
                grants = decodePermissionGrantsWrapper(rawGrantsWrapper)
            case 10 where tag.wireType == ProtoWireType.lengthDelimited:
                rawSettings = r.readBytes()
                settings = decodeProjectSettings(rawSettings)
            case 11 where tag.wireType == ProtoWireType.lengthDelimited:
                updatedAtSec = decodeTimestampSec(r.readSubReader())
            case 12:
                isWorkspaceOnly = r.readBool()
            case 13:
                archived = r.readBool()
            case 14:
                backendType = r.readInt32()
            default:
                r.skipField(tag.wireType)
            }
        }
        return RemoteProjectInfo(
            id: id,
            name: name,
            updatedAtSec: updatedAtSec,
            isWorkspaceOnly: isWorkspaceOnly,
            archived: archived,
            backendType: backendType,
            folderUris: folderUris,
            permissionGrants: grants,
            settings: settings,
            rawProjectBytes: rawBytes,
            rawPermissionGrantsWrapperBytes: rawGrantsWrapper,
            rawSettingsBytes: rawSettings
        )
    }

    private static func decodeProjectResources(_ r: ProtoReader) -> [String] {
        var uris: [String] = []
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 1 && tag.wireType == ProtoWireType.lengthDelimited {
                let resReader = r.readSubReader()
                while resReader.hasMore, let rt = resReader.readTag() {
                    if rt.fieldNumber == 1 && rt.wireType == ProtoWireType.lengthDelimited {
                        let folder = resReader.readString().trimmingCharacters(in: .whitespacesAndNewlines)
                        if !folder.isEmpty { uris.append(folder) }
                    } else if (rt.fieldNumber == 2 || rt.fieldNumber == 3 || rt.fieldNumber == 4) &&
                                rt.wireType == ProtoWireType.lengthDelimited {
                        let extracted = extractReadableTextFromProto(resReader.readBytes(), depth: 0)
                        if !extracted.isEmpty { uris.append(extracted) }
                    } else {
                        resReader.skipField(rt.wireType)
                    }
                }
            } else {
                r.skipField(tag.wireType)
            }
        }
        return uris
    }

    private static func decodePermissionGrantsWrapper(_ bytes: Data) -> PermissionGrantsInfo {
        guard !bytes.isEmpty else { return PermissionGrantsInfo() }
        let r = ProtoReader(bytes)
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 2 && tag.wireType == ProtoWireType.lengthDelimited {
                return decodePermissionGrantsConfig(r.readSubReader())
            } else {
                r.skipField(tag.wireType)
            }
        }
        return PermissionGrantsInfo()
    }

    private static func decodeProjectSettings(_ bytes: Data) -> ProjectSettingsInfo {
        guard !bytes.isEmpty else { return ProjectSettingsInfo() }
        var out = ProjectSettingsInfo()
        let r = ProtoReader(bytes)
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: out.fileAccessPolicy = r.readInt32()
            case 2: out.internetPolicy = r.readInt32()
            case 3: out.sandboxMode = r.readBool()
            case 4: out.autoExecutionPolicy = r.readInt32()
            case 5: out.artifactReviewMode = r.readInt32()
            case 7: out.shellSetupScript = r.readString()
            case 8: out.permissionPreset = r.readInt32()
            default: r.skipField(tag.wireType)
            }
        }
        return out
    }

    static func encodeUpdateProjectRequest(
        project: RemoteProjectInfo,
        topLevelPatches: [Int: Data?] = [:],
        settingsPatches: [Int: Data?] = [:],
        updatedGrants: PermissionGrantsInfo? = nil,
        rename: Bool = false
    ) -> Data {
        let patchedProjectBytes = buildPatchedProjectBytes(
            project: project,
            topLevelPatches: topLevelPatches,
            settingsPatches: settingsPatches,
            updatedGrants: updatedGrants
        )
        let w = ProtoWriter()
        w.writeMessage(1, patchedProjectBytes, writeIfEmpty: true)
        if rename {
            w.writeBool(3, true)
        }
        return w.toData()
    }

    static func buildPatchedProjectBytes(
        project: RemoteProjectInfo,
        topLevelPatches: [Int: Data?] = [:],
        settingsPatches: [Int: Data?] = [:],
        updatedGrants: PermissionGrantsInfo? = nil
    ) -> Data {
        let baseProjectBytes: Data
        if !project.rawProjectBytes.isEmpty {
            baseProjectBytes = project.rawProjectBytes
        } else {
            let w = ProtoWriter()
            w.writeString(1, project.id)
            w.writeString(2, project.name)
            baseProjectBytes = w.toData()
        }

        var mergedPatches = topLevelPatches
        if !settingsPatches.isEmpty {
            let nextSettings = patchProtoFields(project.rawSettingsBytes, fieldPatches: settingsPatches)
            let w = ProtoWriter()
            w.writeMessage(10, nextSettings, writeIfEmpty: true)
            mergedPatches[10] = w.toData()
        }
        if let updatedGrants {
            let grantsField = encodePermissionGrantsField(fieldNumber: 2, grants: updatedGrants)
            let nextWrapper = patchProtoFields(
                project.rawPermissionGrantsWrapperBytes,
                fieldPatches: [2: grantsField]
            )
            let w = ProtoWriter()
            w.writeMessage(9, nextWrapper, writeIfEmpty: true)
            mergedPatches[9] = w.toData()
        }
        return patchProtoFields(baseProjectBytes, fieldPatches: mergedPatches)
    }

    static func encodeDeleteProjectRequest(_ projectId: String) -> Data {
        let w = ProtoWriter()
        w.writeString(1, projectId, writeIfEmpty: true)
        return w.toData()
    }

    static func encodeUpdatePermissionSettingsGrantsRequest(_ grants: PermissionGrantsInfo) -> Data {
        let w = ProtoWriter()
        w.writeMessage(3, encodePermissionGrantsConfig(grants), writeIfEmpty: true)
        return w.toData()
    }

    static func decodePermissionGrantsConfig(_ r: ProtoReader) -> PermissionGrantsInfo {
        var allow: [String] = []
        var deny: [String] = []
        var ask: [String] = []
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: allow.append(r.readString())
            case 2: deny.append(r.readString())
            case 3: ask.append(r.readString())
            default: r.skipField(tag.wireType)
            }
        }
        return PermissionGrantsInfo(allow: allow, deny: deny, ask: ask)
    }

    static func encodePermissionGrantsConfig(_ grants: PermissionGrantsInfo) -> Data {
        let w = ProtoWriter()
        for item in grants.allow { w.writeString(1, item) }
        for item in grants.deny { w.writeString(2, item) }
        for item in grants.ask { w.writeString(3, item) }
        return w.toData()
    }

    static func encodePermissionGrantsField(fieldNumber: Int, grants: PermissionGrantsInfo) -> Data {
        let w = ProtoWriter()
        w.writeMessage(fieldNumber, encodePermissionGrantsConfig(grants), writeIfEmpty: true)
        return w.toData()
    }

    // MARK: - UserStatus & QuotaSummary & Profile

    static func encodeGetUserStatusRequest(instanceId: String = "") -> Data {
        let w = ProtoWriter()
        w.writeMessage(1, encodeMetadata())
        if !instanceId.isEmpty {
            w.writeString(2, instanceId)
        }
        return w.toData()
    }

    static func encodeRetrieveUserQuotaSummaryRequest() -> Data {
        let w = ProtoWriter()
        w.writeMessage(1, encodeMetadata())
        return w.toData()
    }

    static func decodeRetrieveUserQuotaSummaryResponse(_ bytes: Data) -> [QuotaSummaryGroupInfo] {
        let r = ProtoReader(bytes)
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 1 && tag.wireType == ProtoWireType.lengthDelimited {
                return decodeQuotaSummaryPayload(r.readSubReader())
            } else {
                r.skipField(tag.wireType)
            }
        }
        return []
    }

    private static func decodeQuotaSummaryPayload(_ r: ProtoReader) -> [QuotaSummaryGroupInfo] {
        var looseBuckets: [QuotaSummaryBucketInfo] = []
        var groups: [QuotaSummaryGroupInfo] = []
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 1 && tag.wireType == ProtoWireType.lengthDelimited {
                looseBuckets.append(decodeQuotaSummaryBucket(r.readSubReader()))
            } else if tag.fieldNumber == 2 && tag.wireType == ProtoWireType.lengthDelimited {
                groups.append(decodeQuotaSummaryGroup(r.readSubReader()))
            } else {
                r.skipField(tag.wireType)
            }
        }
        if groups.isEmpty && !looseBuckets.isEmpty {
            groups.append(
                QuotaSummaryGroupInfo(
                    displayName: "模型配额",
                    description: "",
                    buckets: looseBuckets
                )
            )
        }
        return groups
    }

    private static func decodeQuotaSummaryGroup(_ r: ProtoReader) -> QuotaSummaryGroupInfo {
        var buckets: [QuotaSummaryBucketInfo] = []
        var displayName = ""
        var description = ""
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 1 && tag.wireType == ProtoWireType.lengthDelimited {
                buckets.append(decodeQuotaSummaryBucket(r.readSubReader()))
            } else if tag.fieldNumber == 2 {
                displayName = r.readString()
            } else if tag.fieldNumber == 3 {
                description = r.readString()
            } else {
                r.skipField(tag.wireType)
            }
        }
        return QuotaSummaryGroupInfo(
            displayName: displayName,
            description: description,
            buckets: buckets
        )
    }

    private static func decodeQuotaSummaryBucket(_ r: ProtoReader) -> QuotaSummaryBucketInfo {
        var bucketId = ""
        var displayName = ""
        var window = ""
        var remainingFraction: Float? = nil
        var remainingAmount: Int64? = nil
        var resetTimeSec: Int64 = 0
        var description = ""
        var disabled = false
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: bucketId = r.readString()
            case 2: displayName = r.readString()
            case 3: window = r.readString()
            case 4: remainingFraction = r.readFloat()
            case 5: remainingAmount = r.readRawVarintLong()
            case 6:
                if tag.wireType == ProtoWireType.lengthDelimited {
                    resetTimeSec = decodeTimestampSec(r.readSubReader())
                } else {
                    r.skipField(tag.wireType)
                }
            case 7: description = r.readString()
            case 8: disabled = r.readBool()
            default: r.skipField(tag.wireType)
            }
        }
        return QuotaSummaryBucketInfo(
            bucketId: bucketId,
            displayName: displayName,
            window: window,
            remainingFraction: remainingFraction,
            remainingAmount: remainingAmount,
            resetTimeSec: resetTimeSec,
            description: description,
            disabled: disabled
        )
    }

    static func decodeGetUserStatusResponse(_ bytes: Data) -> UserStatusInfo {
        var info = UserStatusInfo()
        let r = ProtoReader(bytes)
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 1 && tag.wireType == ProtoWireType.lengthDelimited {
                decodeUserStatusInto(r.readSubReader(), into: &info)
            } else {
                r.skipField(tag.wireType)
            }
        }
        return info
    }

    static func decodeGetProfileDataResponse(_ bytes: Data) -> String {
        let r = ProtoReader(bytes)
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 1 {
                return r.readString().trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                r.skipField(tag.wireType)
            }
        }
        return ""
    }

    private static func decodeUserStatusInto(_ r: ProtoReader, into out: inout UserStatusInfo) {
        var defaultData: CascadeModelConfigDataParsed? = nil
        var overrideData: CascadeModelConfigDataParsed? = nil
        var g1Tier = ""
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: out.isPro = r.readBool()
            case 3: out.name = r.readString()
            case 7: out.email = r.readString()
            case 12:
                if tag.wireType == ProtoWireType.lengthDelimited {
                    let pr = r.readSubReader()
                    while pr.hasMore, let pt = pr.readTag() {
                        if pt.fieldNumber == 2 {
                            out.planName = pr.readString()
                        } else {
                            pr.skipField(pt.wireType)
                        }
                    }
                } else {
                    r.skipField(tag.wireType)
                }
            case 28: out.usedPromptCredits = r.readRawVarintLong()
            case 29: out.usedFlowCredits = r.readRawVarintLong()
            case 33: defaultData = decodeCascadeModelConfigData(r.readSubReader())
            case 35: g1Tier = r.readString()
            case 36:
                if tag.wireType == ProtoWireType.lengthDelimited {
                    decodeUserTierInto(r.readSubReader(), into: &out)
                } else {
                    r.skipField(tag.wireType)
                }
            case 38: out.profilePictureUrl = r.readString()
            case 40: overrideData = decodeCascadeModelConfigData(r.readSubReader())
            default: r.skipField(tag.wireType)
            }
        }
        if out.tierName.isEmpty && !g1Tier.isEmpty {
            out.tierName = g1Tier
        }
        let activeModels: [RemoteModelOption]
        if let ov = overrideData, !ov.models.isEmpty {
            activeModels = ov.models
        } else if let def = defaultData {
            activeModels = def.models
        } else {
            activeModels = []
        }
        let activeSorts: [ModelSortSection]
        if let ov = overrideData, !ov.sorts.isEmpty {
            activeSorts = ov.sorts
        } else if let def = defaultData {
            activeSorts = def.sorts
        } else {
            activeSorts = []
        }
        let activeGrouped: [ModelVariantGroup]
        if let ov = overrideData, !ov.groupedModels.isEmpty {
            activeGrouped = ov.groupedModels
        } else if let def = defaultData {
            activeGrouped = def.groupedModels
        } else {
            activeGrouped = []
        }
        out.models = activeModels
        out.modelSorts = activeSorts
        out.groupedModels = activeGrouped
    }

    private static func decodeUserTierInto(_ r: ProtoReader, into out: inout UserStatusInfo) {
        var tierName = ""
        var creditsSum: Int64 = 0
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 2 {
                tierName = r.readString()
            } else if tag.fieldNumber == 14 && tag.wireType == ProtoWireType.lengthDelimited {
                let cr = r.readSubReader()
                while cr.hasMore, let ct = cr.readTag() {
                    if ct.fieldNumber == 2 {
                        creditsSum += max(0, cr.readRawVarintLong())
                    } else {
                        cr.skipField(ct.wireType)
                    }
                }
            } else {
                r.skipField(tag.wireType)
            }
        }
        if !tierName.isEmpty { out.tierName = tierName }
        out.availableAiCredits = creditsSum
    }

    // MARK: - JetboxState & RemoteUserSettings

    static func encodeJetboxSubscribeToStateRequest() -> Data {
        Data()
    }

    static func decodeJetboxSubscribeToStateResponse(_ bytes: Data) -> JetboxStateSnapshot {
        var rawState = Data()
        var rawAppState = Data()
        var rawUserConfig = Data()
        let r = ProtoReader(bytes)
        while r.hasMore, let tag = r.readTag() {
            if tag.wireType == ProtoWireType.lengthDelimited {
                switch tag.fieldNumber {
                case 1: rawState = r.readBytes()
                case 2: rawAppState = r.readBytes()
                case 3: rawUserConfig = r.readBytes()
                default: r.skipField(tag.wireType)
                }
            } else {
                r.skipField(tag.wireType)
            }
        }
        var rawUserSettings = extractSubMessageBytes(rawUserConfig, targetField: 2)
        if rawUserSettings.isEmpty && !rawState.isEmpty {
            rawUserSettings = extractSubMessageBytes(rawState, targetField: 2)
        }
        return JetboxStateSnapshot(
            rawStateBytes: rawState,
            rawAppStateBytes: rawAppState,
            rawUserConfigBytes: rawUserConfig,
            rawUserSettingsBytes: rawUserSettings,
            userSettings: decodeRemoteUserSettings(rawUserSettings)
        )
    }

    private static func extractSubMessageBytes(_ bytes: Data, targetField: Int) -> Data {
        guard !bytes.isEmpty else { return Data() }
        let r = ProtoReader(bytes)
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == targetField && tag.wireType == ProtoWireType.lengthDelimited {
                return r.readBytes()
            } else {
                r.skipField(tag.wireType)
            }
        }
        return Data()
    }

    static func decodeRemoteUserSettings(_ bytes: Data) -> RemoteUserSettings {
        guard !bytes.isEmpty else { return RemoteUserSettings() }
        var s = RemoteUserSettings()
        let r = ProtoReader(bytes)
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: s.autoExecutionPolicy = r.readInt32()
            case 3: s.allowNonWorkspaceFiles = r.readBool()
            case 8, 19: s.allowGitignoreFiles = r.readBool()
            case 9: s.enableTerminalSandbox = r.readBool()
            case 11:
                if tag.wireType == ProtoWireType.lengthDelimited {
                    s.globalPermissionGrants = decodePermissionGrantsConfig(r.readSubReader())
                } else {
                    r.skipField(tag.wireType)
                }
            case 14: s.sandboxAllowNetwork = r.readBool()
            case 18: s.internetAccessPolicy = r.readInt32()
            case 20: s.themeMode = r.readInt32()
            case 23: s.browserJsExecutionPolicy = r.readInt32()
            case 28: s.remoteControlEnabled = r.readBool()
            case 29: s.useAiCredits = r.readBool()
            case 31:
                let v = r.readInt32()
                s.conversationWidth = v > 0 ? v : 1
            case 33: s.remoteControlHostname = r.readString()
            case 34: s.queuedMessageDeliveryStrategy = r.readInt32()
            case 37: s.enableNotifications = r.readBool()
            case 39: s.shellSetupScript = r.readString()
            case 40: s.enableSounds = r.readBool()
            case 42: s.cliRemoteControlHostname = r.readString()
            case 48:
                let v = r.readInt32()
                s.terminalPlacement = v > 0 ? v : 1
            case 49:
                s.agentSoundVolume = min(100, max(0, r.readInt32()))
            case 54: s.verboseConversationSteps = r.readBool()
            case 57: s.contextUsageIndicatorEnabled = r.readBool()
            case 58:
                let v = r.readInt32()
                s.artifactWidth = v > 0 ? v : 1
            case 59:
                let v = r.readInt32()
                s.contrastLevel = v > 0 ? v : 1
            case 67: s.guidedModelSelection = r.readBool()
            case 70: s.nativeMemoryEnabled = r.readBool()
            default: r.skipField(tag.wireType)
            }
        }
        return s
    }

    static func encodeJetboxWriteUserSettingsRequest(
        snapshot: JetboxStateSnapshot,
        settingsFieldPatches: [Int: Data?]
    ) -> Data {
        let patchedSettings = patchProtoFields(snapshot.rawUserSettingsBytes, fieldPatches: settingsFieldPatches)
        let userSettingsEntryW = ProtoWriter()
        userSettingsEntryW.writeMessage(2, patchedSettings, writeIfEmpty: true)
        let patchedUserConfig = patchProtoFields(
            snapshot.rawUserConfigBytes,
            fieldPatches: [2: userSettingsEntryW.toData()]
        )
        let w = ProtoWriter()
        if !snapshot.rawStateBytes.isEmpty {
            w.writeMessage(1, snapshot.rawStateBytes, writeIfEmpty: true)
        }
        if !snapshot.rawAppStateBytes.isEmpty {
            w.writeMessage(2, snapshot.rawAppStateBytes, writeIfEmpty: true)
        }
        w.writeMessage(3, patchedUserConfig, writeIfEmpty: true)
        return w.toData()
    }

    static func encodeProtoInt32Field(_ fieldNumber: Int, _ value: Int, writeIfZero: Bool = true) -> Data {
        let w = ProtoWriter()
        w.writeInt32(fieldNumber, value, writeIfZero: writeIfZero)
        return w.toData()
    }

    static func encodeProtoBoolField(_ fieldNumber: Int, _ value: Bool) -> Data {
        let w = ProtoWriter()
        w.writeBool(fieldNumber, value, writeIfFalse: true)
        return w.toData()
    }

    static func encodeProtoStringField(_ fieldNumber: Int, _ value: String) -> Data {
        let w = ProtoWriter()
        w.writeString(fieldNumber, value, writeIfEmpty: true)
        return w.toData()
    }

    // MARK: - 通用底层辅助

    static func decodeTimestampSec(_ r: ProtoReader) -> Int64 {
        var sec: Int64 = 0
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 1 {
                sec = r.readRawVarintLong()
            } else {
                r.skipField(tag.wireType)
            }
        }
        return sec
    }

    static func decodeDurationSec(_ r: ProtoReader) -> Int64 {
        decodeTimestampSec(r)
    }

    static func decodeSlice(_ r: ProtoReader) -> (start: Int, end: Int) {
        var start = 0
        var end = 0
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: start = r.readInt32()
            case 2: end = r.readInt32()
            default: r.skipField(tag.wireType)
            }
        }
        return (start, end)
    }

    static func decodeWorkspaceMetadata(_ r: ProtoReader) -> (uri: String, branch: String) {
        var uri = ""
        var branch = ""
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 1 {
                uri = r.readString()
            } else if tag.fieldNumber == 2 && uri.isEmpty {
                uri = r.readString()
            } else if tag.fieldNumber == 4 {
                branch = r.readString()
            } else {
                r.skipField(tag.wireType)
            }
        }
        return (uri, branch)
    }

    static func decodeModelOrAlias(_ r: ProtoReader) -> (modelEnum: Int, aliasEnum: Int) {
        var modelEnum = 0
        var aliasEnum = 0
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: modelEnum = r.readInt32()
            case 2: aliasEnum = r.readInt32()
            default: r.skipField(tag.wireType)
            }
        }
        return (modelEnum, aliasEnum)
    }

    static func extractReadableTextFromProto(_ bytes: Data, depth: Int) -> String {
        guard !bytes.isEmpty, depth <= 3 else { return "" }
        let r = ProtoReader(bytes)
        var candidates: [String] = []
        while r.hasMore, let tag = r.readTag() {
            if tag.wireType == ProtoWireType.lengthDelimited {
                let raw = r.readBytes()
                if raw.isEmpty { continue }
                let nested = depth < 3 ? extractReadableTextFromProto(raw, depth: depth + 1) : ""
                if !nested.isEmpty && looksLikeReadableText(nested) {
                    candidates.append(nested)
                    continue
                }
                let str = utf8Decode(raw)
                if looksLikeReadableText(str) {
                    candidates.append(str.trimmingCharacters(in: .whitespacesAndNewlines))
                }
            } else {
                r.skipField(tag.wireType)
            }
        }
        return candidates.first ?? ""
    }

    static func looksLikeReadableText(_ text: String) -> Bool {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.count >= 2, !s.contains("\u{FFFD}") else { return false }
        for scalar in s.unicodeScalars {
            let v = scalar.value
            if v < 0x20 && v != 0x09 && v != 0x0A && v != 0x0D {
                return false
            }
        }
        return true
    }

    static func extractBasename(_ uriOrPath: String) -> String {
        var clean = uriOrPath
        while clean.hasSuffix("/") {
            clean.removeLast()
        }
        let lastSlash = clean.lastIndex(of: "/")
        let lastBack = clean.lastIndex(of: "\\")
        let base: String
        switch (lastSlash, lastBack) {
        case (let s?, let b?):
            let cut = s > b ? s : b
            base = String(clean[clean.index(after: cut)...])
        case (let s?, nil):
            base = String(clean[clean.index(after: s)...])
        case (nil, let b?):
            base = String(clean[clean.index(after: b)...])
        case (nil, nil):
            base = clean
        }
        return base.removingPercentEncoding ?? base
    }
}
