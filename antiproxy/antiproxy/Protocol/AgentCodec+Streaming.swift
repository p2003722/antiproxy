import Foundation

nonisolated extension AgentCodec {
    private static let checklistLineRegex = try! NSRegularExpression(
        pattern: "^\\s*[-*]\\s+\\[([ >xX\\-!])\\]\\s+(.+?)\\s*$"
    )
    private static let uuidRegex = try! NSRegularExpression(
        pattern: "[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}"
    )

    private nonisolated struct FilePermissionParsed {
        var path: String = ""
        var isDir: Bool = false
        var reason: String = ""
    }

    private nonisolated struct PermissionSpecParsed {
        var action: String = ""
        var target: String = ""
        var reason: String = ""
        var actionDescription: String = ""
    }

    // MARK: - 会话摘要流与注释

    static func encodeSubscribeSummariesRequest(backend: Int = 0) -> Data {
        let w = ProtoWriter()
        if backend > 0 {
            w.writeInt32(2, backend)
        }
        return w.toData()
    }

    static func decodeSubscribeSummariesResponse(_ bytes: Data) -> SummaryUpdatesBatch {
        var batch = SummaryUpdatesBatch()
        let r = ProtoReader(bytes)
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 1 && tag.wireType == ProtoWireType.lengthDelimited {
                if let item = decodeSummaryMapEntry(r.readSubReader()) {
                    batch.updates.append(item)
                }
            } else if tag.fieldNumber == 2 && tag.wireType == ProtoWireType.lengthDelimited {
                batch.deletes.append(r.readString())
            } else {
                r.skipField(tag.wireType)
            }
        }
        return batch
    }

    private static func decodeSummaryMapEntry(_ r: ProtoReader) -> ConversationSummary? {
        var key = ""
        var valueReader: ProtoReader? = nil
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 1 {
                key = r.readString()
            } else if tag.fieldNumber == 2 && tag.wireType == ProtoWireType.lengthDelimited {
                valueReader = r.readSubReader()
            } else {
                r.skipField(tag.wireType)
            }
        }
        guard !key.isEmpty, let valueReader else { return nil }
        return decodeTrajectorySummary(cascadeId: key, r: valueReader)
    }

    static func encodeUpdateConversationAnnotationsRequest(
        cascadeId: String,
        lastUserViewSec: Int64,
        clearUnread: Bool = true
    ) -> Data {
        let annW = ProtoWriter()
        if lastUserViewSec > 0 {
            let tsW = ProtoWriter()
            tsW.writeVarint(1, lastUserViewSec, writeIfZero: true)
            annW.writeMessage(7, tsW.toData())
        }
        if clearUnread {
            annW.writeBool(8, false, writeIfFalse: true)
        }
        let reqW = ProtoWriter()
        reqW.writeString(1, cascadeId)
        reqW.writeMessage(2, annW.toData(), writeIfEmpty: true)
        reqW.writeBool(3, true)
        return reqW.toData()
    }

    private static func decodeTrajectorySummary(cascadeId: String, r: ProtoReader) -> ConversationSummary {
        var sum = ConversationSummary(cascadeId: cascadeId)
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: sum.summary = r.readString()
            case 2: sum.stepCount = r.readRawVarintInt()
            case 3: sum.lastModifiedSec = decodeTimestampSec(r.readSubReader())
            case 4: sum.trajectoryId = r.readString()
            case 5: sum.status = r.readInt32()
            case 7: sum.createdSec = decodeTimestampSec(r.readSubReader())
            case 8:
                sum.waitingCount += 1
                r.skipField(tag.wireType)
            case 9:
                if sum.workspaceUri.isEmpty {
                    let ws = decodeWorkspaceMetadata(r.readSubReader())
                    if !ws.uri.isEmpty {
                        sum.workspaceUri = ws.uri
                        sum.workspaceName = extractBasename(ws.uri)
                        sum.branchName = ws.branch
                    }
                } else {
                    r.skipField(tag.wireType)
                }
            case 15:
                if tag.wireType == ProtoWireType.lengthDelimited {
                    decodeConversationAnnotationsIntoSummary(r.readSubReader(), into: &sum)
                } else {
                    r.skipField(tag.wireType)
                }
            case 17:
                if tag.wireType == ProtoWireType.lengthDelimited {
                    decodeTrajectoryMetadataIntoSummary(r.readSubReader(), into: &sum)
                } else {
                    r.skipField(tag.wireType)
                }
            case 18: sum.hasActiveChildren = r.readBool()
            case 20: sum.source = r.readInt32()
            case 21: sum.notFullyIdle = r.readBool()
            case 22: sum.trajectoryType = r.readInt32()
            case 23: sum.killed = r.readBool()
            case 29: sum.backgroundTaskCount = r.readRawVarintInt()
            case 30: sum.hasRunningSubagents = r.readBool()
            case 33: sum.offlineRemoteControlCache = r.readBool()
            default: r.skipField(tag.wireType)
            }
        }
        return sum
    }

    private static func decodeConversationAnnotationsIntoSummary(_ r: ProtoReader, into sum: inout ConversationSummary) {
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: sum.annotationTitle = r.readString()
            case 4: sum.archived = r.readBool()
            case 7:
                if tag.wireType == ProtoWireType.lengthDelimited {
                    sum.lastUserViewSec = decodeTimestampSec(r.readSubReader())
                } else {
                    r.skipField(tag.wireType)
                }
            case 8: sum.markedAsUnread = r.readBool()
            case 12: sum.pinned = r.readBool()
            case 21: sum.planExecute = r.readBool()
            default: r.skipField(tag.wireType)
            }
        }
    }

    private static func decodeTrajectoryMetadataIntoSummary(_ r: ProtoReader, into sum: inout ConversationSummary) {
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 1 && tag.wireType == ProtoWireType.lengthDelimited {
                if sum.workspaceUri.isEmpty {
                    let ws = decodeWorkspaceMetadata(r.readSubReader())
                    if !ws.uri.isEmpty {
                        sum.workspaceUri = ws.uri
                        sum.workspaceName = extractBasename(ws.uri)
                        if sum.branchName.isEmpty { sum.branchName = ws.branch }
                    }
                } else {
                    r.skipField(tag.wireType)
                }
            } else if tag.fieldNumber == 5 {
                sum.parentConversationId = r.readString()
            } else if tag.fieldNumber == 6 {
                sum.rootConversationId = r.readString()
            } else if tag.fieldNumber == 7 && tag.wireType == ProtoWireType.lengthDelimited {
                let uri = r.readString()
                if sum.workspaceUri.isEmpty && !uri.isEmpty {
                    sum.workspaceUri = uri
                    sum.workspaceName = extractBasename(uri)
                }
            } else if tag.fieldNumber == 8 && tag.wireType == ProtoWireType.lengthDelimited {
                sum.subagentSpec = decodeSubagentSpec(r.readSubReader())
            } else if tag.fieldNumber == 12 && tag.wireType == ProtoWireType.lengthDelimited {
                decodeSourceMetadataIntoSummary(r.readSubReader(), into: &sum)
            } else if tag.fieldNumber == 16 {
                sum.isBattleModeFork = r.readBool()
            } else if tag.fieldNumber == 17 {
                sum.nestingDepth = r.readInt32()
            } else if tag.fieldNumber == 18 {
                sum.projectId = r.readString()
            } else {
                r.skipField(tag.wireType)
            }
        }
    }

    private static func decodeSubagentSpec(_ r: ProtoReader) -> SubagentSpecInfo {
        var spec = SubagentSpecInfo()
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: spec.typeName = r.readString()
            case 2: spec.role = r.readString()
            case 3: spec.initialPrompt = r.readString()
            case 7: spec.modelEnum = r.readInt32()
            case 8: spec.modelTier = r.readInt32()
            case 12: spec.modelOption = r.readString()
            default: r.skipField(tag.wireType)
            }
        }
        return spec
    }

    private static func decodeSourceMetadataIntoSummary(_ r: ProtoReader, into sum: inout ConversationSummary) {
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 1 && tag.wireType == ProtoWireType.lengthDelimited {
                let tr = r.readSubReader()
                while tr.hasMore, let tt = tr.readTag() {
                    switch tt.fieldNumber {
                    case 1: sum.sourceToolParentConversationId = tr.readString()
                    case 4: sum.sourceToolTitle = tr.readString()
                    default: tr.skipField(tt.wireType)
                    }
                }
            } else if tag.fieldNumber == 3 {
                sum.hideFromConversationList = r.readBool()
            } else if tag.fieldNumber == 4 {
                let cid = r.readString()
                if sum.parentConversationId.isEmpty && !cid.isEmpty {
                    sum.parentConversationId = cid
                }
            } else if tag.fieldNumber == 6 {
                let rcid = r.readString()
                if sum.rootConversationId.isEmpty && !rcid.isEmpty {
                    sum.rootConversationId = rcid
                }
            } else {
                r.skipField(tag.wireType)
            }
        }
    }

    // MARK: - AgentState 实时流与轨迹

    private static func encodeSlice(startIndex: Int, endIndexExclusive: Int) -> Data {
        let w = ProtoWriter()
        w.writeInt32(1, startIndex, writeIfZero: true)
        w.writeInt32(2, endIndexExclusive, writeIfZero: true)
        return w.toData()
    }

    static func encodeStreamAgentStateRequest(
        conversationId: String,
        subscriberId: String,
        startIndex: Int = 0,
        endIndexExclusive: Int = 0
    ) -> Data {
        let w = ProtoWriter()
        w.writeString(1, conversationId)
        w.writeString(2, subscriberId)
        if startIndex >= 0 && endIndexExclusive > startIndex {
            w.writeMessage(3, encodeSlice(startIndex: startIndex, endIndexExclusive: endIndexExclusive), writeIfEmpty: true)
        }
        w.writeInt32(4, trajectoryVerbosityProdUI, writeIfZero: true)
        let emptySlice = encodeSlice(startIndex: 0, endIndexExclusive: 0)
        w.writeMessage(5, emptySlice, writeIfEmpty: true)
        w.writeMessage(6, emptySlice, writeIfEmpty: true)
        return w.toData()
    }

    static func encodeRequestAgentStatePageUpdate(
        conversationId: String,
        subscriberId: String,
        startIndex: Int,
        endIndexExclusive: Int
    ) -> Data {
        let w = ProtoWriter()
        w.writeString(1, conversationId)
        w.writeString(2, subscriberId)
        w.writeMessage(3, encodeSlice(startIndex: startIndex, endIndexExclusive: endIndexExclusive), writeIfEmpty: true)
        return w.toData()
    }

    static func decodeStreamAgentStateResponse(_ bytes: Data) -> AgentStateUpdateData? {
        let r = ProtoReader(bytes)
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 1 && tag.wireType == ProtoWireType.lengthDelimited {
                return decodeAgentStateUpdate(r.readSubReader())
            } else {
                r.skipField(tag.wireType)
            }
        }
        return nil
    }

    private static func decodeAgentStateUpdate(_ r: ProtoReader) -> AgentStateUpdateData {
        var data = AgentStateUpdateData()
        var execCascadeObs: ObservedModelConfig? = nil
        var execOverrideObs: ObservedModelConfig? = nil
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: data.conversationId = r.readString()
            case 2: data.trajectoryId = r.readString()
            case 3: data.status = r.readInt32()
            case 6:
                if tag.wireType == ProtoWireType.lengthDelimited {
                    let er = r.readSubReader()
                    while er.hasMore, let et = er.readTag() {
                        if et.fieldNumber == 10 && et.wireType == ProtoWireType.lengthDelimited {
                            execCascadeObs = decodeCascadeConfigObservedModel(er.readSubReader())
                        } else if et.fieldNumber == 17 && et.wireType == ProtoWireType.lengthDelimited {
                            execOverrideObs = decodeCascadeConfigObservedModel(er.readSubReader())
                        } else {
                            er.skipField(et.wireType)
                        }
                    }
                } else {
                    r.skipField(tag.wireType)
                }
            case 7: decodeTrajectoryUpdate(r.readSubReader(), into: &data)
            case 17:
                if tag.wireType == ProtoWireType.lengthDelimited {
                    data.backgroundTasks = decodeBackgroundTasksUpdate(r.readSubReader())
                } else {
                    r.skipField(tag.wireType)
                }
            case 18: data.fullyIdle = r.readBool()
            case 25:
                if tag.wireType == ProtoWireType.lengthDelimited {
                    data.executionStatus = decodeExecutionStatus(r.readSubReader())
                } else {
                    r.skipField(tag.wireType)
                }
            case 27:
                if tag.wireType == ProtoWireType.lengthDelimited {
                    let turnsRes = decodeTurnsUpdate(r.readSubReader())
                    data.turns = turnsRes.turns
                    data.turnsTotalLength = turnsRes.totalLength
                } else {
                    r.skipField(tag.wireType)
                }
            case 28:
                if tag.wireType == ProtoWireType.lengthDelimited {
                    data.contextWindowUsage = decodeContextWindowUsage(r.readSubReader())
                } else {
                    r.skipField(tag.wireType)
                }
            default: r.skipField(tag.wireType)
            }
        }

        // 防止运行期 override 临时被执行模型覆盖时丢失会话级别独立 Planner 选项
        let overrideIsPureExecutor: Bool
        if let ov = execOverrideObs,
           ov.planModelEnum > 0,
           ov.executionModelEnum > 0,
           ov.planModelEnum == ov.executionModelEnum {
            overrideIsPureExecutor = true
        } else {
            overrideIsPureExecutor = false
        }
        let cascadeHasDistinctPlanner: Bool
        if let cas = execCascadeObs,
           cas.planModelEnum > 0,
           cas.planModelEnum != execOverrideObs?.executionModelEnum {
            cascadeHasDistinctPlanner = true
        } else {
            cascadeHasDistinctPlanner = false
        }

        let preferredExec: ObservedModelConfig?
        if overrideIsPureExecutor && cascadeHasDistinctPlanner {
            preferredExec = execCascadeObs
        } else if let ov = execOverrideObs, ov.hasAnySignal {
            preferredExec = ov
        } else if let cas = execCascadeObs, cas.hasAnySignal {
            preferredExec = cas
        } else {
            preferredExec = nil
        }

        if var pref = preferredExec {
            let prevGen = data.observedModelConfig?.generatorModelEnum ?? 0
            if pref.generatorModelEnum == 0 && prevGen > 0 {
                pref.generatorModelEnum = prevGen
            }
            data.observedModelConfig = pref
        }
        return data
    }

    private static func decodeCascadeConfigObservedModel(_ r: ProtoReader) -> ObservedModelConfig {
        var plannerCfg = ObservedModelConfig()
        var contextWindow = ""
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 1 && tag.wireType == ProtoWireType.lengthDelimited {
                plannerCfg = decodePlannerConfigObservedModel(r.readSubReader())
            } else if tag.fieldNumber == 2 && tag.wireType == ProtoWireType.lengthDelimited {
                let ckptR = r.readSubReader()
                while ckptR.hasMore, let ct = ckptR.readTag() {
                    if ct.fieldNumber == 36 {
                        contextWindow = ckptR.readString()
                    } else {
                        ckptR.skipField(ct.wireType)
                    }
                }
            } else {
                r.skipField(tag.wireType)
            }
        }
        plannerCfg.contextWindow = contextWindow
        return plannerCfg
    }

    private static func decodePlannerConfigObservedModel(_ r: ProtoReader) -> ObservedModelConfig {
        var cfg = ObservedModelConfig()
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: cfg.planModelEnum = r.readInt32()
            case 15:
                if tag.wireType == ProtoWireType.lengthDelimited {
                    let pair = decodeModelOrAlias(r.readSubReader())
                    cfg.requestedModelEnum = pair.modelEnum
                    cfg.requestedAliasEnum = pair.aliasEnum
                } else {
                    r.skipField(tag.wireType)
                }
            case 28: cfg.modelName = r.readString()
            case 60:
                if tag.wireType == ProtoWireType.lengthDelimited {
                    let pr = r.readSubReader()
                    while pr.hasMore, let pt = pr.readTag() {
                        if pt.fieldNumber == 1 {
                            cfg.executionModelEnum = pr.readInt32()
                        } else {
                            pr.skipField(pt.wireType)
                        }
                    }
                } else {
                    r.skipField(tag.wireType)
                }
            default: r.skipField(tag.wireType)
            }
        }
        return cfg
    }

    private static func decodeBackgroundTasksUpdate(_ r: ProtoReader) -> [BackgroundTaskInfo] {
        var list: [BackgroundTaskInfo] = []
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 2 && tag.wireType == ProtoWireType.lengthDelimited {
                if let task = decodeBackgroundTask(r.readSubReader()) {
                    list.append(task)
                }
            } else {
                r.skipField(tag.wireType)
            }
        }
        return list
    }

    private static func decodeBackgroundTask(_ r: ProtoReader) -> BackgroundTaskInfo? {
        var snapshot: BackgroundTaskInfo? = nil
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 1 && tag.wireType == ProtoWireType.lengthDelimited {
                snapshot = decodeTaskSnapshot(r.readSubReader())
            } else {
                r.skipField(tag.wireType)
            }
        }
        return snapshot
    }

    private static func decodeTaskSnapshot(_ r: ProtoReader) -> BackgroundTaskInfo {
        var taskId = ""
        var toolName = ""
        var toolSummary = ""
        var description = ""
        var stepIndex = 0
        var isDaemon = false
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: taskId = r.readString()
            case 2: toolName = r.readString()
            case 3: toolSummary = r.readString()
            case 4: description = r.readString()
            case 6: stepIndex = r.readRawVarintInt()
            case 8: isDaemon = r.readBool()
            default: r.skipField(tag.wireType)
            }
        }
        return BackgroundTaskInfo(
            taskId: taskId,
            toolName: toolName,
            toolSummary: toolSummary,
            description: description,
            stepIndex: stepIndex,
            isDaemon: isDaemon
        )
    }

    private static func decodeExecutionStatus(_ r: ProtoReader) -> ExecutionStatusInfo {
        var info = ExecutionStatusInfo()
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: info.initialization = r.readString()
            case 2:
                if tag.wireType == ProtoWireType.lengthDelimited {
                    let mr = r.readSubReader()
                    while mr.hasMore, let mt = mr.readTag() {
                        switch mt.fieldNumber {
                        case 1: info.modelAttempt = mr.readInt32()
                        case 2: info.modelMaxAttempts = mr.readInt32()
                        default: mr.skipField(mt.wireType)
                        }
                    }
                } else {
                    r.skipField(tag.wireType)
                }
            default: r.skipField(tag.wireType)
            }
        }
        return info
    }

    private static func decodeTurnsUpdate(_ r: ProtoReader) -> (turns: [TurnHeaderInfo], totalLength: Int) {
        var totalLength = 0
        var turns: [TurnHeaderInfo] = []
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 2 {
                totalLength = r.readRawVarintInt()
            } else if tag.fieldNumber == 4 && tag.wireType == ProtoWireType.lengthDelimited {
                turns.append(decodeTurnHeader(r.readSubReader()))
            } else {
                r.skipField(tag.wireType)
            }
        }
        return (turns, totalLength)
    }

    private static func decodeTurnHeader(_ r: ProtoReader) -> TurnHeaderInfo {
        var index = 0
        var startStepIndex = 0
        var startTimeSec: Int64 = 0
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: index = r.readRawVarintInt()
            case 2: startStepIndex = r.readRawVarintInt()
            case 3: startTimeSec = decodeTimestampSec(r.readSubReader())
            default: r.skipField(tag.wireType)
            }
        }
        return TurnHeaderInfo(index: index, startStepIndex: startStepIndex, startTimeSec: startTimeSec)
    }

    private static func decodeContextWindowUsage(_ r: ProtoReader) -> ContextWindowUsageInfo {
        var used = 0
        var maxCtx = 0
        var afterCompaction = false
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 3: used = r.readInt32()
            case 4: maxCtx = r.readInt32()
            case 6: afterCompaction = r.readBool()
            default: r.skipField(tag.wireType)
            }
        }
        return ContextWindowUsageInfo(
            estimatedTokensUsed: used,
            maxContextTokens: maxCtx,
            estimatedAfterCompaction: afterCompaction
        )
    }

    private static func decodeTrajectoryUpdate(_ r: ProtoReader, into out: inout AgentStateUpdateData) {
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1:
                out.stepsUpdate = decodeStepsUpdate(r.readSubReader())
            case 2:
                if tag.wireType == ProtoWireType.lengthDelimited {
                    if let genObs = decodeGeneratorMetadatasObservedModel(r.readSubReader()), genObs.hasAnySignal {
                        out.observedModelConfig = genObs
                    }
                } else {
                    r.skipField(tag.wireType)
                }
            case 6:
                if out.status == CascadeRunStatus.unspecified {
                    out.status = r.readInt32()
                } else {
                    r.skipField(tag.wireType)
                }
            case 9:
                if let entry = decodeWaitingStepWithIndex(r.readSubReader()) {
                    out.waitingSteps.append(entry)
                }
            case 10:
                out.fullyIdle = r.readBool()
            default:
                r.skipField(tag.wireType)
            }
        }
    }

    private static func decodeGeneratorMetadatasObservedModel(_ r: ProtoReader) -> ObservedModelConfig? {
        var latestValid: ObservedModelConfig? = nil
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 2 && tag.wireType == ProtoWireType.lengthDelimited {
                let itemObs = decodeSingleGeneratorMetadata(r.readSubReader())
                if itemObs.hasAnySignal {
                    latestValid = itemObs
                }
            } else {
                r.skipField(tag.wireType)
            }
        }
        return latestValid
    }

    private static func decodeSingleGeneratorMetadata(_ r: ProtoReader) -> ObservedModelConfig {
        var chatModelEnum = 0
        var plannerCfg = ObservedModelConfig()
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 1 && tag.wireType == ProtoWireType.lengthDelimited {
                let cr = r.readSubReader()
                while cr.hasMore, let ct = cr.readTag() {
                    if ct.fieldNumber == 3 {
                        chatModelEnum = cr.readInt32()
                    } else {
                        cr.skipField(ct.wireType)
                    }
                }
            } else if tag.fieldNumber == 3 && tag.wireType == ProtoWireType.lengthDelimited {
                plannerCfg = decodePlannerConfigObservedModel(r.readSubReader())
            } else {
                r.skipField(tag.wireType)
            }
        }
        plannerCfg.generatorModelEnum = chatModelEnum
        return plannerCfg
    }

    private static func decodeStepsUpdate(_ r: ProtoReader) -> StepsUpdateData {
        var data = StepsUpdateData()
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1:
                r.readPackedVarints(wireType: tag.wireType, into: &data.indices)
            case 2:
                data.steps.append(decodeStep(r.readSubReader(), fallbackIndex: data.steps.count))
            case 3:
                data.totalLength = r.readRawVarintInt()
            case 4:
                let bounds = decodeSlice(r.readSubReader())
                data.hasPageBounds = true
                data.pageStart = bounds.start
                data.pageEnd = bounds.end
            default:
                r.skipField(tag.wireType)
            }
        }
        for i in 0..<data.steps.count where i < data.indices.count {
            syncStepIndex(&data.steps[i], stepIndex: data.indices[i])
        }
        return data
    }

    private static func syncStepIndex(_ step: inout ConversationStep, stepIndex: Int) {
        step.stepIndex = stepIndex
        step.pendingInteraction?.stepIndex = stepIndex
    }

    private static func decodeWaitingStepWithIndex(_ r: ProtoReader) -> WaitingStepEntry? {
        var step: ConversationStep? = nil
        var stepIndex = -1
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 1 && tag.wireType == ProtoWireType.lengthDelimited {
                step = decodeStep(r.readSubReader(), fallbackIndex: 0)
            } else if tag.fieldNumber == 2 {
                stepIndex = r.readRawVarintInt()
            } else {
                r.skipField(tag.wireType)
            }
        }
        guard var unwrappedStep = step, stepIndex >= 0 else { return nil }
        syncStepIndex(&unwrappedStep, stepIndex: stepIndex)
        return WaitingStepEntry(stepIndex: stepIndex, step: unwrappedStep)
    }

    // MARK: - 全类型 Step 与交互解码器

    static func decodeStep(_ r: ProtoReader, fallbackIndex: Int) -> ConversationStep {
        var step = ConversationStep(stepIndex: fallbackIndex)
        var toolArgsJson = ""
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: step.stepType = r.readRawVarintInt()
            case 4: step.status = r.readInt32()
            case 5:
                let args = decodeStepMetadata(r.readSubReader(), into: &step)
                if !args.isEmpty { toolArgsJson = args }
            case 10:
                step.kind = .codeAction
                decodeCodeActionStep(r.readSubReader(), into: &step)
            case 13: decodeGrepSearchStep(r.readSubReader(), into: &step)
            case 14: decodeViewFileStep(r.readSubReader(), into: &step)
            case 15: decodeListDirectoryStep(r.readSubReader(), into: &step)
            case 19:
                step.kind = .userInput
                decodeUserInputStep(r.readSubReader(), into: &step)
            case 20:
                step.kind = .plannerResponse
                decodePlannerResponseStep(r.readSubReader(), into: &step)
            case 23:
                step.kind = .codeAction
                decodeWriteToFileStep(r.readSubReader(), into: &step)
            case 24:
                let errMsgText = extractReadableTextFromProto(r.readBytes(), depth: 1)
                if !errMsgText.isEmpty && step.errorMessage.isEmpty {
                    step.errorMessage = errMsgText
                }
            case 28:
                step.kind = .runCommand
                decodeRunCommandStep(r.readSubReader(), into: &step)
            case 31:
                step.errorMessage = extractReadableTextFromProto(r.readBytes(), depth: 1)
            case 34: decodeFindStep(r.readSubReader(), into: &step)
            case 42: decodeSearchWebStep(r.readSubReader(), into: &step)
            case 56: step.pendingInteraction = decodeRequestedInteraction(r.readSubReader(), stepIndex: step.stepIndex)
            case 93:
                step.kind = .taskBoundary
                decodeTaskBoundaryStep(r.readSubReader(), into: &step)
            case 94: decodeNotifyUserStep(r.readSubReader(), into: &step)
            case 97: decodeBrowserSubagentStep(r.readSubReader(), into: &step)
            case 67, 73, 74, 75, 76, 78, 79, 80, 86, 87, 88, 89, 90, 91, 92,
                 101, 109, 110, 125, 134, 135, 137, 138, 139:
                if tag.wireType == ProtoWireType.lengthDelimited {
                    let hint = extractReadableTextFromProto(r.readBytes(), depth: 1)
                    applyBrowserStepSummary(tag.fieldNumber, hint: hint, into: &step)
                } else {
                    r.skipField(tag.wireType)
                }
            case 140: decodeGenericStep(r.readSubReader(), into: &step, toolArgsJson: toolArgsJson)
            case 143: decodeInvokeSubagentStep(r.readSubReader(), into: &step)
            case 154: decodeAskQuestionStep(r.readSubReader(), into: &step)
            default: r.skipField(tag.wireType)
            }
        }

        if var pending = step.pendingInteraction {
            pending.stepIndex = step.stepIndex
            if pending.kind == .runCommand && pending.proposedCommand.isEmpty {
                let cmd = step.proposedCommandLine.isEmpty ? step.commandLine : step.proposedCommandLine
                pending.proposedCommand = cmd
                pending.detail = cmd
            }
            if pending.kind == .askQuestion && !pending.askQuestions.isEmpty {
                step.askQuestions = pending.askQuestions
                if step.kind == .toolGeneric {
                    step.kind = .askQuestion
                }
            }
            step.pendingInteraction = pending
        }
        return step
    }

    private static func decodeStepMetadata(_ r: ProtoReader, into step: inout ConversationStep) -> String {
        var lastToolArgsJson = ""
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: step.createdAtSec = decodeTimestampSec(r.readSubReader())
            case 4:
                let tc = decodeChatToolCall(r.readSubReader())
                if !tc.name.isEmpty { step.toolCallNames.append(tc.name) }
                if !tc.argsJson.isEmpty { lastToolArgsJson = tc.argsJson }
            case 11: step.stepGeneratorModelEnum = r.readInt32()
            case 13:
                if tag.wireType == ProtoWireType.lengthDelimited {
                    let moa = decodeModelOrAlias(r.readSubReader())
                    step.stepRequestedModelEnum = moa.modelEnum
                    step.stepRequestedAliasEnum = moa.aliasEnum
                } else {
                    r.skipField(tag.wireType)
                }
            case 30: step.toolSummary = r.readString()
            case 31: step.toolAction = r.readString()
            default: r.skipField(tag.wireType)
            }
        }
        return lastToolArgsJson
    }

    private static func decodeChatToolCall(_ r: ProtoReader) -> (name: String, argsJson: String) {
        var name = ""
        var argsJson = ""
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 2: name = r.readString()
            case 3: argsJson = r.readString()
            default: r.skipField(tag.wireType)
            }
        }
        return (name, argsJson)
    }

    private static func decodeUserInputStep(_ r: ProtoReader, into step: inout ConversationStep) {
        var query = ""
        var userResp = ""
        var itemTexts: [String] = []
        var decodedMedia: [StepAttachmentInfo] = []
        var cfg12: ObservedModelConfig? = nil
        var cfg13: ObservedModelConfig? = nil

        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: query = r.readString()
            case 2: userResp = r.readString()
            case 3:
                let t = decodeTextOrScopeItemText(r.readSubReader())
                if !t.isEmpty { itemTexts.append(t) }
            case 5:
                if tag.wireType == ProtoWireType.lengthDelimited {
                    decodedMedia.append(decodeImageDataAttachment(r.readSubReader(), fallbackIndex: decodedMedia.count + 1))
                } else {
                    r.skipField(tag.wireType)
                }
                step.attachmentCount += 1
            case 9:
                if tag.wireType == ProtoWireType.lengthDelimited {
                    decodedMedia.append(decodeMediaAttachment(r.readSubReader(), fallbackIndex: decodedMedia.count + 1))
                } else {
                    r.skipField(tag.wireType)
                }
                step.attachmentCount += 1
            case 12:
                if tag.wireType == ProtoWireType.lengthDelimited {
                    cfg12 = decodeCascadeConfigObservedModel(r.readSubReader())
                } else {
                    r.skipField(tag.wireType)
                }
            case 13:
                if tag.wireType == ProtoWireType.lengthDelimited {
                    cfg13 = decodeCascadeConfigObservedModel(r.readSubReader())
                } else {
                    r.skipField(tag.wireType)
                }
            case 19: step.clientMessageId = r.readString()
            default: r.skipField(tag.wireType)
            }
        }

        if let c12 = cfg12, c12.hasAnySignal {
            step.userModelConfig = c12
        } else if let c13 = cfg13, c13.hasAnySignal {
            step.userModelConfig = c13
        } else {
            step.userModelConfig = nil
        }

        if !decodedMedia.isEmpty {
            step.attachments = decodedMedia
            step.attachmentCount = max(step.attachmentCount, decodedMedia.count)
        }

        if !userResp.isEmpty {
            step.userText = userResp
        } else if !query.isEmpty {
            step.userText = query
        } else if !itemTexts.isEmpty {
            step.userText = itemTexts.joined(separator: "\n")
        } else if step.attachmentCount > 0 {
            step.userText = "[发送了 \(step.attachmentCount) 个附件]"
        } else {
            step.userText = ""
        }
    }

    private static func decodeImageDataAttachment(_ r: ProtoReader, fallbackIndex: Int) -> StepAttachmentInfo {
        var base64Data = ""
        var mimeType = ""
        var caption = ""
        var uri = ""
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: base64Data = r.readString()
            case 2: mimeType = r.readString()
            case 3: caption = r.readString()
            case 4: uri = r.readString()
            default: r.skipField(tag.wireType)
            }
        }
        let finalName = !caption.isEmpty ? caption : (!uri.isEmpty ? extractBasename(uri) : "图片 \(fallbackIndex)")
        let guessed = guessMimeTypeByFileName(finalName)
        let resolvedMime = !mimeType.isEmpty ? mimeType : (guessed != "application/octet-stream" ? guessed : "image/png")
        let thumbUrl: String
        if !base64Data.isEmpty {
            thumbUrl = base64Data.hasPrefix("data:") ? base64Data : "data:\(resolvedMime);base64,\(base64Data)"
        } else {
            thumbUrl = ""
        }
        return StepAttachmentInfo(
            displayName: finalName,
            mimeType: resolvedMime,
            uri: uri,
            thumbnailDataURL: thumbUrl
        )
    }

    private static func decodeMediaAttachment(_ r: ProtoReader, fallbackIndex: Int) -> StepAttachmentInfo {
        var mimeType = ""
        var inlineData: Data? = nil
        var thumbnailBytes: Data? = nil
        var description = ""
        var uri = ""
        var sourceUri = ""
        var displayName = ""
        var durationSec = 0

        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: mimeType = r.readString()
            case 2:
                if tag.wireType == ProtoWireType.lengthDelimited {
                    let raw = r.readBytes()
                    if !raw.isEmpty && raw.count <= 8 * 1024 * 1024 {
                        inlineData = raw
                    }
                } else {
                    r.skipField(tag.wireType)
                }
            case 4: description = r.readString()
            case 5: uri = r.readString()
            case 6:
                if tag.wireType == ProtoWireType.lengthDelimited {
                    let raw = r.readBytes()
                    if !raw.isEmpty && raw.count <= 4 * 1024 * 1024 {
                        thumbnailBytes = raw
                    }
                } else {
                    r.skipField(tag.wireType)
                }
            case 7:
                durationSec = max(0, Int(r.readFloat().rounded()))
            case 9: displayName = r.readString()
            case 25: sourceUri = r.readString()
            default: r.skipField(tag.wireType)
            }
        }

        let effectiveUri = uri.isEmpty ? sourceUri : uri
        let finalName: String
        if !displayName.isEmpty {
            finalName = displayName
        } else if !description.isEmpty {
            finalName = extractBasename(description)
        } else if !effectiveUri.isEmpty {
            finalName = extractBasename(effectiveUri)
        } else {
            finalName = "附件 \(fallbackIndex)"
        }

        let resolvedMime: String
        if !mimeType.isEmpty {
            resolvedMime = mimeType
        } else if let inlineData, let sniffed = sniffImageMime(inlineData) {
            resolvedMime = sniffed
        } else {
            resolvedMime = guessMimeTypeByFileName(finalName)
        }

        let thumbUrl: String
        if let inlineData, resolvedMime.lowercased().hasPrefix("image/") {
            thumbUrl = "data:\(resolvedMime);base64,\(base64Encode(inlineData))"
        } else if let thumbnailBytes {
            let thumbMime = sniffImageMime(thumbnailBytes) ?? "image/png"
            thumbUrl = "data:\(thumbMime);base64,\(base64Encode(thumbnailBytes))"
        } else {
            thumbUrl = ""
        }

        return StepAttachmentInfo(
            displayName: finalName,
            mimeType: resolvedMime,
            uri: effectiveUri,
            thumbnailDataURL: thumbUrl,
            durationSec: durationSec
        )
    }

    private static func decodeTextOrScopeItemText(_ r: ProtoReader) -> String {
        var text = ""
        var scopeLabel = ""
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 1 {
                text = r.readString()
            } else if tag.fieldNumber == 2 && tag.wireType == ProtoWireType.lengthDelimited {
                let raw = extractReadableTextFromProto(r.readBytes(), depth: 1)
                if !raw.isEmpty {
                    scopeLabel = (raw.contains("://") || raw.contains("/")) ? "@\(extractBasename(raw))" : "@\(raw)"
                }
            } else {
                r.skipField(tag.wireType)
            }
        }
        return text.isEmpty ? scopeLabel : text
    }

    private static func decodePlannerResponseStep(_ r: ProtoReader, into step: inout ConversationStep) {
        var rawResp = ""
        var modifiedResp = ""
        var thinking = ""
        var rawThinking = ""
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: rawResp = r.readString()
            case 3: thinking = r.readString()
            case 7:
                let tc = decodeChatToolCall(r.readSubReader())
                if !tc.name.isEmpty { step.toolCallNames.append(tc.name) }
            case 8: modifiedResp = r.readString()
            case 11: step.thinkingDurationSec = Int(decodeDurationSec(r.readSubReader()))
            case 16: rawThinking = r.readString()
            default: r.skipField(tag.wireType)
            }
        }
        step.responseText = modifiedResp.isEmpty ? rawResp : modifiedResp
        step.thinkingText = thinking.isEmpty ? rawThinking : thinking
    }

    private static func decodeNotifyUserStep(_ r: ProtoReader, into step: inout ConversationStep) {
        var content = ""
        var reviewFiles: [String] = []
        var reviewFileUris: [String] = []
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1:
                let uri = r.readString()
                if !uri.isEmpty {
                    reviewFiles.append(extractBasename(uri))
                    reviewFileUris.append(uri)
                }
            case 2: content = r.readString()
            default: r.skipField(tag.wireType)
            }
        }
        step.reviewFiles = reviewFiles
        step.reviewFileUris = reviewFileUris
        if !content.isEmpty {
            step.kind = .plannerResponse
            step.responseText = content
        } else if !reviewFiles.isEmpty && step.toolSummary.isEmpty {
            step.toolSummary = "通知审阅：\(reviewFiles.joined(separator: ", "))"
        }
    }

    private static func decodeTaskBoundaryStep(_ r: ProtoReader, into step: inout ConversationStep) {
        var taskName = ""
        var taskStatus = ""
        var taskSummary = ""
        var mode = TaskBoundaryMode.unspecified
        var deltaSummary = ""
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: taskName = r.readString()
            case 2: taskStatus = r.readString()
            case 3: taskSummary = r.readString()
            case 5: mode = r.readInt32()
            case 6: deltaSummary = r.readString()
            default: r.skipField(tag.wireType)
            }
        }
        step.taskBoundary = TaskBoundaryInfo(
            taskName: taskName,
            taskStatus: taskStatus,
            taskSummary: taskSummary,
            mode: mode,
            deltaSummary: deltaSummary
        )
        if step.toolSummary.isEmpty {
            step.toolSummary = taskName.isEmpty ? taskStatus : taskName
        }
    }

    private static func decodeGenericStep(_ r: ProtoReader, into step: inout ConversationStep, toolArgsJson: String) {
        var argsMap: [String: String] = [:]
        var resultStr = ""
        var renderTitle = ""
        var renderMarkdown = ""
        var renderHidden = false
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 1 && tag.wireType == ProtoWireType.lengthDelimited {
                let kv = decodeStringMapEntry(r.readSubReader())
                if !kv.key.isEmpty { argsMap[kv.key] = kv.value }
            } else if tag.fieldNumber == 2 && tag.wireType == ProtoWireType.lengthDelimited {
                let res = r.readSubReader()
                while res.hasMore, let rt = res.readTag() {
                    if rt.fieldNumber == 1 {
                        resultStr = res.readString()
                    } else if rt.fieldNumber == 3 && rt.wireType == ProtoWireType.lengthDelimited {
                        let ri = res.readSubReader()
                        while ri.hasMore, let rit = ri.readTag() {
                            switch rit.fieldNumber {
                            case 1: renderTitle = ri.readString()
                            case 2: renderMarkdown = ri.readString()
                            case 4: renderHidden = ri.readBool()
                            default: ri.skipField(rit.wireType)
                            }
                        }
                    } else {
                        res.skipField(rt.wireType)
                    }
                }
            } else {
                r.skipField(tag.wireType)
            }
        }

        let toolName = step.toolCallNames.last ?? ""
        step.genericToolName = toolName
        step.genericTitle = renderTitle
        step.genericMarkdown = renderMarkdown.isEmpty ? resultStr : renderMarkdown
        step.genericHidden = renderHidden

        switch toolName {
        case "update_steps":
            step.kind = .checklistUpdate
            let items = parseChecklistItems(markdown: renderMarkdown, argStepsJson: argsMap["steps"], toolArgsJson: toolArgsJson)
            step.checklistItems = items
            if step.toolSummary.isEmpty {
                let doneCnt = items.count { $0.status == .done }
                step.toolSummary = renderTitle.isEmpty ? "任务进度清单 (\(doneCnt)/\(items.count))" : renderTitle
            }
        case "update_focus":
            step.kind = .focusUpdate
            let rawFocus = renderTitle.isEmpty ? (argsMap["focus"] ?? "") : renderTitle
            let focus = rawFocus.trimmingCharacters(in: .whitespacesAndNewlines)
            step.focusText = focus
            if step.toolSummary.isEmpty && !focus.isEmpty {
                step.toolSummary = focus
            }
        case "invoke_subagent", "browser_subagent":
            let parsedCalls = parseGenericSubagentCalls(
                toolName: toolName,
                argsMap: argsMap,
                toolArgsJson: toolArgsJson,
                resultStr: resultStr,
                renderTitle: renderTitle
            )
            if !parsedCalls.isEmpty {
                step.subagentCalls = parsedCalls
                step.kind = .subagentCall
                if step.toolSummary.isEmpty {
                    let first = parsedCalls[0]
                    let display = !first.role.isEmpty ? first.role : (!first.taskName.isEmpty ? first.taskName : (!first.typeName.isEmpty ? first.typeName : "子智能体"))
                    step.toolSummary = first.isBrowser ? "浏览器子智能体：\(display)" : "调用子智能体：\(display)"
                }
            } else if step.toolSummary.isEmpty && !renderTitle.isEmpty {
                step.toolSummary = renderTitle
            }
        default:
            if step.toolSummary.isEmpty && !renderTitle.isEmpty {
                step.toolSummary = renderTitle
            }
        }
    }

    private static func parseGenericSubagentCalls(
        toolName: String,
        argsMap: [String: String],
        toolArgsJson: String,
        resultStr: String,
        renderTitle: String
    ) -> [SubagentInvocationItem] {
        let argsObj: [String: Any]? = {
            let trimmed = toolArgsJson.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else { return nil }
            return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        }()
        let resObj: [String: Any]? = {
            let trimmed = resultStr.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.hasPrefix("{"), let data = trimmed.data(using: .utf8) else { return nil }
            return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        }()

        func firstNonEmpty(_ values: String?...) -> String {
            for v in values {
                if let v, !v.isEmpty { return v }
            }
            return ""
        }

        let isBrowser = toolName == "browser_subagent"
        let role = firstNonEmpty(
            argsMap["Role"],
            argsObj?["Role"] as? String,
            argsMap["TaskName"],
            argsObj?["TaskName"] as? String,
            renderTitle
        )
        let typeName = firstNonEmpty(
            argsMap["TypeName"],
            argsObj?["TypeName"] as? String,
            isBrowser ? "browser" : ""
        )
        let prompt = firstNonEmpty(
            argsMap["Prompt"],
            argsObj?["Prompt"] as? String,
            argsMap["Task"],
            argsObj?["Task"] as? String
        )

        let matchedUuid: String = {
            let r = NSRange(resultStr.startIndex..<resultStr.endIndex, in: resultStr)
            guard let m = uuidRegex.firstMatch(in: resultStr, options: [], range: r),
                  let range = Range(m.range, in: resultStr) else { return "" }
            return String(resultStr[range])
        }()

        let convId = firstNonEmpty(
            resObj?["conversationId"] as? String,
            resObj?["conversation_id"] as? String,
            resObj?["subagentId"] as? String,
            argsMap["ConversationId"],
            matchedUuid
        )

        if convId.isEmpty && role.isEmpty && typeName.isEmpty && prompt.isEmpty {
            return []
        }

        return [
            SubagentInvocationItem(
                conversationId: convId,
                typeName: typeName,
                role: role.isEmpty ? (isBrowser ? "浏览器子智能体" : typeName) : role,
                prompt: prompt,
                taskName: firstNonEmpty(argsMap["TaskName"], argsObj?["TaskName"] as? String),
                isBrowser: isBrowser
            )
        ]
    }

    private static func decodeStringMapEntry(_ r: ProtoReader) -> (key: String, value: String) {
        var k = ""
        var v = ""
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: k = r.readString()
            case 2: v = r.readString()
            default: r.skipField(tag.wireType)
            }
        }
        return (k, v)
    }

    private static func parseChecklistItems(
        markdown: String,
        argStepsJson: String?,
        toolArgsJson: String
    ) -> [ChecklistStepItem] {
        if !markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            var parsedFromMd: [ChecklistStepItem] = []
            let lines = markdown.replacing("\r\n", with: "\n").components(separatedBy: "\n")
            for line in lines {
                let nsRange = NSRange(line.startIndex..<line.endIndex, in: line)
                guard let m = checklistLineRegex.firstMatch(in: line, options: [], range: nsRange),
                      let r1 = Range(m.range(at: 1), in: line),
                      let r2 = Range(m.range(at: 2), in: line) else {
                    continue
                }
                let marker = String(line[r1])
                let title = String(line[r2]).trimmingCharacters(in: .whitespacesAndNewlines)
                let st: ChecklistStatus
                switch marker {
                case ">": st = .inProgress
                case "x", "X": st = .done
                case "-": st = .skipped
                case "!": st = .failed
                default: st = .pending
                }
                if !title.isEmpty {
                    parsedFromMd.append(ChecklistStepItem(title: title, status: st))
                }
            }
            if !parsedFromMd.isEmpty { return parsedFromMd }
        }

        let rawArr: [[String: Any]]? = {
            if let argStepsJson, !argStepsJson.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               let data = argStepsJson.data(using: .utf8),
               let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                return arr
            }
            if !toolArgsJson.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               let data = toolArgsJson.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let arr = obj["steps"] as? [[String: Any]] {
                return arr
            }
            return nil
        }()
        guard let rawArr else { return [] }

        var out: [ChecklistStepItem] = []
        for obj in rawArr {
            let title = (obj["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { continue }
            let rawStatus = (obj["status"] as? String ?? "pending").lowercased()
            let st: ChecklistStatus
            switch rawStatus {
            case "in_progress": st = .inProgress
            case "done": st = .done
            case "skipped": st = .skipped
            case "failed": st = .failed
            default: st = .pending
            }
            out.append(ChecklistStepItem(title: title, status: st))
        }
        return out
    }

    private static func decodeGrepSearchStep(_ r: ProtoReader, into step: inout ConversationStep) {
        var query = ""
        var total = 0
        var searchPath = ""
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: query = r.readString()
            case 7: total = r.readRawVarintInt()
            case 11: searchPath = r.readString()
            default: r.skipField(tag.wireType)
            }
        }
        if step.toolSummary.isEmpty && !query.isEmpty {
            step.toolSummary = total > 0 ? "代码检索 \"\(query)\" (\(total) 条)" : "代码检索 \"\(query)\""
        }
        if !searchPath.isEmpty {
            step.detailSubtitle = extractBasename(searchPath)
        }
    }

    private static func decodeViewFileStep(_ r: ProtoReader, into step: inout ConversationStep) {
        var uri = ""
        var startLine = 0
        var endLine = 0
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: uri = r.readString()
            case 2: startLine = r.readRawVarintInt()
            case 3: endLine = r.readRawVarintInt()
            default: r.skipField(tag.wireType)
            }
        }
        if !uri.isEmpty {
            let base = extractBasename(uri)
            let range = (startLine > 0 && endLine >= startLine) ? ":\(startLine)-\(endLine)" : ""
            if step.toolSummary.isEmpty {
                step.toolSummary = "阅读文件 \(base)\(range)"
            }
            step.detailSubtitle = uri
        }
    }

    private static func decodeListDirectoryStep(_ r: ProtoReader, into step: inout ConversationStep) {
        var uri = ""
        var count = 0
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: uri = r.readString()
            case 2, 3:
                count += 1
                r.skipField(tag.wireType)
            default: r.skipField(tag.wireType)
            }
        }
        if !uri.isEmpty && step.toolSummary.isEmpty {
            let base = extractBasename(uri)
            step.toolSummary = count > 0 ? "浏览目录 \(base) (\(count) 项)" : "浏览目录 \(base)"
        }
    }

    private static func decodeWriteToFileStep(_ r: ProtoReader, into step: inout ConversationStep) {
        var targetUri = ""
        var created = false
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: targetUri = r.readString()
            case 4: created = r.readBool()
            default: r.skipField(tag.wireType)
            }
        }
        if !targetUri.isEmpty {
            step.editTargetUri = targetUri
            if step.toolSummary.isEmpty {
                let base = extractBasename(targetUri)
                step.toolSummary = created ? "新建文件 \(base)" : "写入文件 \(base)"
            }
        }
    }

    private static func decodeFindStep(_ r: ProtoReader, into step: inout ConversationStep) {
        var pattern = ""
        var total = 0
        var dir = ""
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: pattern = r.readString()
            case 7: total = r.readRawVarintInt()
            case 10: dir = r.readString()
            default: r.skipField(tag.wireType)
            }
        }
        if step.toolSummary.isEmpty && !pattern.isEmpty {
            step.toolSummary = total > 0 ? "查找文件 \(pattern) (\(total) 项)" : "查找文件 \(pattern)"
        }
        if !dir.isEmpty {
            step.detailSubtitle = extractBasename(dir)
        }
    }

    private static func decodeSearchWebStep(_ r: ProtoReader, into step: inout ConversationStep) {
        var query = ""
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 1 {
                query = r.readString()
            } else {
                r.skipField(tag.wireType)
            }
        }
        if step.toolSummary.isEmpty && !query.isEmpty {
            step.toolSummary = "网络检索：\(query)"
        }
    }

    private static func decodeInvokeSubagentStep(_ r: ProtoReader, into step: inout ConversationStep) {
        var name = ""
        var prompt = ""
        var singleConvId = ""
        var specs: [SubagentSpecInfo] = []
        var resultConvIds: [String] = []
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 1 {
                name = r.readString()
            } else if tag.fieldNumber == 2 {
                prompt = r.readString()
            } else if tag.fieldNumber == 5 {
                singleConvId = r.readString()
            } else if tag.fieldNumber == 9 && tag.wireType == ProtoWireType.lengthDelimited {
                specs.append(decodeSubagentSpec(r.readSubReader()))
            } else if tag.fieldNumber == 10 && tag.wireType == ProtoWireType.lengthDelimited {
                let rr = r.readSubReader()
                var cid = ""
                while rr.hasMore, let rt = rr.readTag() {
                    if rt.fieldNumber == 1 {
                        cid = rr.readString()
                    } else {
                        rr.skipField(rt.wireType)
                    }
                }
                resultConvIds.append(cid)
            } else {
                r.skipField(tag.wireType)
            }
        }

        var calls: [SubagentInvocationItem] = []
        if !specs.isEmpty || !resultConvIds.isEmpty {
            let count = max(specs.count, resultConvIds.count)
            for i in 0..<count {
                let spec = i < specs.count ? specs[i] : nil
                let rawCid = i < resultConvIds.count ? resultConvIds[i] : ""
                let cid = rawCid.isEmpty ? (i == 0 ? singleConvId : "") : rawCid
                let typeName = (spec?.typeName.isEmpty == false) ? spec!.typeName : name
                let role = (spec?.role.isEmpty == false) ? spec!.role : name
                calls.append(
                    SubagentInvocationItem(
                        conversationId: cid,
                        typeName: typeName,
                        role: role,
                        prompt: (spec?.initialPrompt.isEmpty == false) ? spec!.initialPrompt : prompt,
                        modelEnum: spec?.modelEnum ?? 0,
                        modelTier: spec?.modelTier ?? 0,
                        modelOption: spec?.modelOption ?? "",
                        isBrowser: typeName.lowercased() == "browser"
                    )
                )
            }
        } else if !name.isEmpty || !prompt.isEmpty || !singleConvId.isEmpty {
            calls.append(
                SubagentInvocationItem(
                    conversationId: singleConvId,
                    typeName: name,
                    role: name,
                    prompt: prompt,
                    isBrowser: name.lowercased() == "browser"
                )
            )
        }

        if !calls.isEmpty {
            step.subagentCalls = calls
            step.kind = .subagentCall
            let first = calls[0]
            let label = !first.role.isEmpty ? first.role : (!first.typeName.isEmpty ? first.typeName : "子智能体")
            if step.toolSummary.isEmpty {
                step.toolSummary = calls.count > 1 ? "调用 \(calls.count) 个子智能体：\(label) 等" : "调用子智能体：\(label)"
            }
            if !first.prompt.isEmpty && step.detailSubtitle.isEmpty {
                step.detailSubtitle = String(first.prompt.prefix(90))
            }
        } else {
            if step.toolSummary.isEmpty {
                step.toolSummary = name.isEmpty ? "调用子智能体" : "调用子智能体：\(name)"
            }
            if !prompt.isEmpty && step.detailSubtitle.isEmpty {
                step.detailSubtitle = String(prompt.prefix(80))
            }
        }
    }

    private static func decodeBrowserSubagentStep(_ r: ProtoReader, into step: inout ConversationStep) {
        var task = ""
        var result = ""
        var taskName = ""
        var subagentId = ""
        var reusedId = ""
        var taskSummary = ""
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: task = r.readString()
            case 2: result = r.readString()
            case 3: taskName = r.readString()
            case 8: subagentId = r.readString()
            case 9: reusedId = r.readString()
            case 13: taskSummary = r.readString()
            default: r.skipField(tag.wireType)
            }
        }
        let cid = subagentId.isEmpty ? reusedId : subagentId
        let displayRole = taskName.isEmpty ? "浏览器子智能体" : taskName
        step.subagentCalls = [
            SubagentInvocationItem(
                conversationId: cid,
                typeName: "browser",
                role: displayRole,
                prompt: task.isEmpty ? taskSummary : task,
                taskName: taskName,
                isBrowser: true
            )
        ]
        step.kind = .subagentCall
        if step.toolSummary.isEmpty {
            step.toolSummary = !taskName.isEmpty ? taskName : (!taskSummary.isEmpty ? taskSummary : "浏览器子智能体")
        }
        if step.detailSubtitle.isEmpty {
            let src = result.isEmpty ? task : result
            step.detailSubtitle = String(src.prefix(90))
        }
    }

    private static func applyBrowserStepSummary(_ fieldNumber: Int, hint: String, into step: inout ConversationStep) {
        let actionLabel: String
        switch fieldNumber {
        case 67: actionLabel = "打开网页"
        case 73: actionLabel = "执行页面脚本"
        case 74: actionLabel = "列出浏览器标签页"
        case 75: actionLabel = "截取页面画面"
        case 76, 91: actionLabel = "点击页面元素"
        case 78: actionLabel = "捕获控制台日志"
        case 79, 80: actionLabel = "读取网页内容"
        case 86: actionLabel = "页面输入文本"
        case 87: actionLabel = "移动页面鼠标"
        case 88: actionLabel = "选择下拉选项"
        case 89: actionLabel = "向上滚动页面"
        case 90: actionLabel = "向下滚动页面"
        case 92: actionLabel = "模拟按键操作"
        case 101, 125: actionLabel = "滚动页面"
        case 109: actionLabel = "调整浏览器窗口"
        case 110: actionLabel = "拖拽页面元素"
        case 134: actionLabel = "释放鼠标按键"
        case 135: actionLabel = "按下鼠标按键"
        case 137, 138: actionLabel = "检查网络请求"
        case 139: actionLabel = "刷新网页"
        default: actionLabel = "浏览器操作"
        }
        if step.toolSummary.isEmpty {
            step.toolSummary = hint.isEmpty ? actionLabel : "\(actionLabel)：\(String(hint.prefix(36)))"
        }
        if !hint.isEmpty && step.detailSubtitle.isEmpty {
            step.detailSubtitle = String(hint.prefix(90))
        }
    }

    private static func decodeAskQuestionStep(_ r: ProtoReader, into step: inout ConversationStep) {
        let qs = decodeAskQuestionEntries(r)
        if !qs.isEmpty {
            step.askQuestions = qs
            step.kind = .askQuestion
            if step.toolSummary.isEmpty {
                step.toolSummary = qs[0].question
            }
        }
    }

    private static func decodeAskQuestionEntries(_ r: ProtoReader) -> [AskQuestionEntryInfo] {
        var out: [AskQuestionEntryInfo] = []
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 1 && tag.wireType == ProtoWireType.lengthDelimited {
                let entry = decodeSingleAskQuestionEntry(r.readSubReader())
                if !entry.question.isEmpty { out.append(entry) }
            } else {
                r.skipField(tag.wireType)
            }
        }
        return out
    }

    private static func decodeSingleAskQuestionEntry(_ r: ProtoReader) -> AskQuestionEntryInfo {
        var question = ""
        var options: [AskQuestionOptionItem] = []
        var multi = false
        var selectedIds: [String] = []
        var writeIn = ""
        var skipped = false
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: question = r.readString()
            case 2:
                if tag.wireType == ProtoWireType.lengthDelimited {
                    options.append(decodeAskQuestionOption(r.readSubReader()))
                } else {
                    r.skipField(tag.wireType)
                }
            case 3: multi = r.readBool()
            case 4:
                let sid = r.readString()
                if !sid.isEmpty { selectedIds.append(sid) }
            case 5: writeIn = r.readString()
            case 6: skipped = r.readBool()
            default: r.skipField(tag.wireType)
            }
        }
        return AskQuestionEntryInfo(
            question: question,
            options: options,
            isMultiSelect: multi,
            selectedOptionIds: selectedIds,
            writeInResponse: writeIn,
            skipped: skipped
        )
    }

    private static func decodeAskQuestionOption(_ r: ProtoReader) -> AskQuestionOptionItem {
        var id = ""
        var text = ""
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: id = r.readString()
            case 2: text = r.readString()
            default: r.skipField(tag.wireType)
            }
        }
        return AskQuestionOptionItem(id: id, text: text.isEmpty ? id : text)
    }

    private static func decodeRunCommandStep(_ r: ProtoReader, into step: inout ConversationStep) {
        var fullOut = ""
        var snapshotOut = ""
        var stdoutText = ""
        var stderrText = ""
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 2: step.cwd = r.readString()
            case 4: stdoutText = r.readString()
            case 5: stderrText = r.readString()
            case 6: step.exitCode = r.readInt32()
            case 14: step.userRejected = r.readBool()
            case 21: fullOut = decodeRunCommandOutput(r.readSubReader())
            case 23: step.commandLine = r.readString()
            case 25: step.proposedCommandLine = r.readString()
            case 26: snapshotOut = decodeRunCommandOutput(r.readSubReader())
            default: r.skipField(tag.wireType)
            }
        }
        if !fullOut.isEmpty {
            step.commandOutput = fullOut
        } else if !snapshotOut.isEmpty {
            step.commandOutput = snapshotOut
        } else {
            step.commandOutput = [stdoutText, stderrText].filter { !$0.isEmpty }.joined(separator: "\n")
        }
    }

    private static func decodeRunCommandOutput(_ r: ProtoReader) -> String {
        var full = ""
        var truncated = ""
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: full = r.readString()
            case 2: truncated = r.readString()
            default: r.skipField(tag.wireType)
            }
        }
        return full.isEmpty ? truncated : full
    }

    private static func decodeCodeActionStep(_ r: ProtoReader, into step: inout ConversationStep) {
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 8: step.editInstruction = r.readString()
            case 25:
                let perm = decodeFilePermissionSpec(r.readSubReader())
                if !perm.path.isEmpty { step.editTargetUri = perm.path }
            case 28: decodeDiffStats(r.readSubReader(), into: &step)
            default: r.skipField(tag.wireType)
            }
        }
    }

    private static func decodeDiffStats(_ r: ProtoReader, into step: inout ConversationStep) {
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: step.editAdditions = r.readInt32()
            case 2: step.editDeletions = r.readInt32()
            default: r.skipField(tag.wireType)
            }
        }
    }

    private static func decodeRequestedInteraction(_ r: ProtoReader, stepIndex: Int) -> PendingInteractionInfo? {
        var info: PendingInteractionInfo? = nil
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 3:
                let cmd = extractReadableTextFromProto(r.readBytes(), depth: 1)
                info = PendingInteractionInfo(
                    kind: .runCommand,
                    stepIndex: stepIndex,
                    title: "请求执行终端命令",
                    detail: cmd,
                    proposedCommand: cmd,
                    targetPath: "",
                    reason: "",
                    actionDescription: ""
                )
            case 16:
                r.skipField(tag.wireType)
                info = PendingInteractionInfo(
                    kind: .sendCommandInput,
                    stepIndex: stepIndex,
                    title: "请求向终端发送输入",
                    detail: "后台进程正等待输入确认",
                    proposedCommand: "",
                    targetPath: "",
                    reason: "",
                    actionDescription: ""
                )
            case 19:
                let fp = decodeFilePermissionSpec(r.readSubReader())
                info = PendingInteractionInfo(
                    kind: .filePermission,
                    stepIndex: stepIndex,
                    title: fp.isDir ? "请求目录访问权限" : "请求文件操作权限",
                    detail: fp.reason.isEmpty ? fp.path : fp.reason,
                    proposedCommand: "",
                    targetPath: fp.path,
                    reason: fp.reason,
                    actionDescription: ""
                )
            case 21:
                let perm = decodePermissionSpec(r.readSubReader())
                let mainDetail = !perm.actionDescription.isEmpty
                    ? perm.actionDescription
                    : (!perm.reason.isEmpty ? perm.reason : perm.target)
                info = PendingInteractionInfo(
                    kind: .permission,
                    stepIndex: stepIndex,
                    title: perm.action.isEmpty ? "敏感操作审批" : "请求权限：\(perm.action)",
                    detail: mainDetail,
                    proposedCommand: "",
                    targetPath: perm.target,
                    reason: perm.reason,
                    actionDescription: perm.actionDescription
                )
            case 22:
                let qs = decodeAskQuestionEntries(r.readSubReader())
                info = PendingInteractionInfo(
                    kind: .askQuestion,
                    stepIndex: stepIndex,
                    title: "需要回答确认",
                    detail: qs.first?.question ?? "",
                    proposedCommand: "",
                    targetPath: "",
                    reason: "",
                    actionDescription: "",
                    askQuestions: qs
                )
            case 23:
                r.skipField(tag.wireType)
                info = PendingInteractionInfo(
                    kind: .approval,
                    stepIndex: stepIndex,
                    title: "等待操作审批",
                    detail: "需要确认是否继续执行当前步骤",
                    proposedCommand: "",
                    targetPath: "",
                    reason: "",
                    actionDescription: ""
                )
            default:
                if tag.wireType == ProtoWireType.lengthDelimited {
                    let desc = extractReadableTextFromProto(r.readBytes(), depth: 1)
                    if info == nil {
                        info = PendingInteractionInfo(
                            kind: .other,
                            stepIndex: stepIndex,
                            title: "待处理交互确认",
                            detail: desc.isEmpty ? "该交互类型建议切回网页版或允许继续" : desc,
                            proposedCommand: "",
                            targetPath: "",
                            reason: "",
                            actionDescription: ""
                        )
                    }
                } else {
                    r.skipField(tag.wireType)
                }
            }
        }
        return info
    }

    private static func decodeFilePermissionSpec(_ r: ProtoReader) -> FilePermissionParsed {
        var out = FilePermissionParsed()
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: out.path = r.readString()
            case 2: out.isDir = r.readBool()
            case 3: out.reason = r.readString()
            default: r.skipField(tag.wireType)
            }
        }
        return out
    }

    private static func decodePermissionSpec(_ r: ProtoReader) -> PermissionSpecParsed {
        var out = PermissionSpecParsed()
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1:
                let res = decodePermissionResource(r.readSubReader())
                out.action = res.action
                out.target = res.target
            case 4: out.reason = r.readString()
            case 5: out.actionDescription = r.readString()
            default: r.skipField(tag.wireType)
            }
        }
        return out
    }

    private static func decodePermissionResource(_ r: ProtoReader) -> (action: String, target: String) {
        var action = ""
        var target = ""
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: action = r.readString()
            case 2: target = r.readString()
            default: r.skipField(tag.wireType)
            }
        }
        return (action, target)
    }
}
