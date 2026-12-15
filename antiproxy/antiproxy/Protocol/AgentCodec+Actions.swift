import Foundation

nonisolated extension AgentCodec {
    // MARK: - 全量轨迹 / StartCascade / 发送 / 取消

    static func encodeGetCascadeTrajectoryRequest(_ cascadeId: String) -> Data {
        let w = ProtoWriter()
        w.writeString(1, cascadeId)
        w.writeInt32(3, trajectoryVerbosityProdUI, writeIfZero: true)
        return w.toData()
    }

    static func decodeGetCascadeTrajectoryResponse(_ bytes: Data) -> AgentStateUpdateData {
        var stepsUpdate = StepsUpdateData()
        var out = AgentStateUpdateData()
        let r = ProtoReader(bytes)
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 1 && tag.wireType == ProtoWireType.lengthDelimited {
                let tr = r.readSubReader()
                while tr.hasMore, let tt = tr.readTag() {
                    if tt.fieldNumber == 1 {
                        out.trajectoryId = tr.readString()
                    } else if tt.fieldNumber == 2 && tt.wireType == ProtoWireType.lengthDelimited {
                        let idx = stepsUpdate.steps.count
                        stepsUpdate.indices.append(idx)
                        stepsUpdate.steps.append(decodeStep(tr.readSubReader(), fallbackIndex: idx))
                    } else {
                        tr.skipField(tt.wireType)
                    }
                }
            } else if tag.fieldNumber == 2 {
                out.status = r.readInt32()
            } else if tag.fieldNumber == 3 {
                stepsUpdate.totalLength = r.readRawVarintInt()
            } else {
                r.skipField(tag.wireType)
            }
        }
        out.stepsUpdate = stepsUpdate
        return out
    }

    static func encodeStartCascadeRequest(workspaceUris: [String], requestedModelEnum: Int = 0) -> Data {
        let w = ProtoWriter()
        w.writeMessage(1, encodeMetadata())
        for uri in workspaceUris {
            w.writeString(8, uri)
        }
        if requestedModelEnum > 0 {
            w.writeInt32(14, requestedModelEnum)
        }
        return w.toData()
    }

    static func decodeStartCascadeResponse(_ bytes: Data) -> String {
        let r = ProtoReader(bytes)
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 1 {
                return r.readString()
            } else {
                r.skipField(tag.wireType)
            }
        }
        return ""
    }

    static func encodeSendUserMessageRequest(
        cascadeId: String,
        text: String,
        selectedModel: RemoteModelOption?,
        mediaRefs: [UploadedMediaRef],
        clientMessageId: String
    ) -> Data {
        let selection = selectedModel.map {
            ModelSelection(
                primaryModel: $0,
                displayPath: [$0.label],
                compactBadge: $0.label
            )
        }
        return encodeSendUserMessageRequest(
            cascadeId: cascadeId,
            text: text,
            selection: selection,
            mediaRefs: mediaRefs,
            clientMessageId: clientMessageId
        )
    }

    static func encodeSendUserMessageRequest(
        cascadeId: String,
        text: String,
        selection: ModelSelection?,
        mediaRefs: [UploadedMediaRef],
        clientMessageId: String
    ) -> Data {
        let w = ProtoWriter()
        w.writeString(1, cascadeId)

        if !text.isEmpty {
            let itemW = ProtoWriter()
            itemW.writeString(1, text)
            w.writeMessage(2, itemW.toData())
        }

        w.writeMessage(3, encodeMetadata())

        if let selection {
            let planTarget = selection.effectivePlanModel
            let plannerW = ProtoWriter()
            if planTarget.modelEnum > 0 {
                plannerW.writeInt32(1, planTarget.modelEnum)
                let moaW = ProtoWriter()
                moaW.writeInt32(1, planTarget.modelEnum)
                plannerW.writeMessage(15, moaW.toData())
            } else if planTarget.aliasEnum > 0 {
                let moaW = ProtoWriter()
                moaW.writeInt32(2, planTarget.aliasEnum)
                plannerW.writeMessage(15, moaW.toData())
            }
            let idOrLabel = planTarget.modelId.isEmpty ? planTarget.label : planTarget.modelId
            if !idOrLabel.isEmpty {
                plannerW.writeString(28, idOrLabel)
            }

            if selection.isOrchestrator,
               selection.orchestratorPlanner != nil,
               let execTarget = selection.orchestratorExecutor,
               execTarget.modelEnum > 0,
               execTarget.modelEnum != planTarget.modelEnum {
                let planExecW = ProtoWriter()
                planExecW.writeInt32(1, execTarget.modelEnum)
                plannerW.writeMessage(60, planExecW.toData())
            }

            let cfgW = ProtoWriter()
            cfgW.writeMessage(1, plannerW.toData())

            let cwName = selection.contextWindowName
            if !cwName.isEmpty && cwName.lowercased() != "default" {
                let ckptW = ProtoWriter()
                ckptW.writeString(36, cwName)
                cfgW.writeMessage(2, ckptW.toData())
            }

            w.writeMessage(5, cfgW.toData())
        }

        for ref in mediaRefs {
            let mediaW = ProtoWriter()
            mediaW.writeString(1, ref.mimeType)
            mediaW.writeString(5, ref.uri)
            mediaW.writeString(9, ref.displayName)
            w.writeMessage(14, mediaW.toData())
        }

        if !clientMessageId.isEmpty {
            w.writeString(29, clientMessageId)
        }
        return w.toData()
    }

    static func encodeCancelCascadeRequest(_ cascadeId: String) -> Data {
        let w = ProtoWriter()
        w.writeString(1, cascadeId)
        return w.toData()
    }

    // MARK: - 审批与问答交互提交

    static func encodeHandleUserInteractionRequest(
        cascadeId: String,
        trajectoryId: String,
        stepIndex: Int,
        interaction: PendingInteractionInfo,
        allow: Bool,
        editedCommand: String = ""
    ) -> Data {
        let outer = ProtoWriter()
        outer.writeString(1, cascadeId)

        let inner = ProtoWriter()
        if !trajectoryId.isEmpty {
            inner.writeString(1, trajectoryId)
        }
        inner.writeUInt32(2, Int64(stepIndex), writeIfZero: true)

        switch interaction.kind {
        case .runCommand:
            let sub = ProtoWriter()
            sub.writeBool(1, allow, writeIfFalse: true)
            if !interaction.proposedCommand.isEmpty {
                sub.writeString(2, interaction.proposedCommand)
            }
            let finalCmd = editedCommand.isEmpty ? interaction.proposedCommand : editedCommand
            if !finalCmd.isEmpty {
                sub.writeString(3, finalCmd)
            }
            inner.writeMessage(5, sub.toData(), writeIfEmpty: true)
        case .sendCommandInput:
            let sub = ProtoWriter()
            sub.writeBool(1, allow, writeIfFalse: true)
            inner.writeMessage(16, sub.toData(), writeIfEmpty: true)
        case .filePermission:
            let sub = ProtoWriter()
            sub.writeBool(1, allow, writeIfFalse: true)
            sub.writeInt32(2, PermissionScope.once, writeIfZero: true)
            if !interaction.targetPath.isEmpty {
                sub.writeString(3, interaction.targetPath)
            }
            inner.writeMessage(19, sub.toData(), writeIfEmpty: true)
        case .permission:
            let sub = ProtoWriter()
            sub.writeBool(1, allow, writeIfFalse: true)
            sub.writeInt32(2, PermissionScope.once, writeIfZero: true)
            inner.writeMessage(21, sub.toData(), writeIfEmpty: true)
        default:
            let sub = ProtoWriter()
            sub.writeBool(1, allow, writeIfFalse: true)
            inner.writeMessage(23, sub.toData(), writeIfEmpty: true)
        }

        outer.writeMessage(2, inner.toData(), writeIfEmpty: true)
        return outer.toData()
    }

    /// 编码 AskQuestion 问答提交请求（CascadeUserInteraction.ask_question field 22）
    static func encodeHandleAskQuestionRequest(
        cascadeId: String,
        trajectoryId: String,
        stepIndex: Int,
        questions: [AskQuestionEntryInfo],
        answers: [AskQuestionAnswer],
        cancelled: Bool
    ) -> Data {
        let outer = ProtoWriter()
        outer.writeString(1, cascadeId)

        let inner = ProtoWriter()
        if !trajectoryId.isEmpty {
            inner.writeString(1, trajectoryId)
        }
        inner.writeUInt32(2, Int64(stepIndex), writeIfZero: true)

        let askW = ProtoWriter()
        for (idx, q) in questions.enumerated() {
            let ans = idx < answers.count ? answers[idx] : AskQuestionAnswer(skipped: cancelled)
            let entryW = ProtoWriter()
            entryW.writeString(1, q.question)
            for opt in q.options {
                let optW = ProtoWriter()
                optW.writeString(1, opt.id)
                optW.writeString(2, opt.text)
                entryW.writeMessage(2, optW.toData())
            }
            entryW.writeBool(3, q.isMultiSelect, writeIfFalse: true)
            for sid in ans.selectedOptionIds {
                entryW.writeString(4, sid)
            }
            if !ans.writeInResponse.isEmpty {
                entryW.writeString(5, ans.writeInResponse)
            }
            entryW.writeBool(6, ans.skipped || cancelled, writeIfFalse: false)
            askW.writeMessage(1, entryW.toData())
        }
        askW.writeBool(2, cancelled, writeIfFalse: true)
        inner.writeMessage(22, askW.toData(), writeIfEmpty: true)

        outer.writeMessage(2, inner.toData(), writeIfEmpty: true)
        return outer.toData()
    }

    // MARK: - TurnDiff & 媒体上传

    static func encodeGetTurnDiffRequest(conversationId: String, stepIndex: Int) -> Data {
        let w = ProtoWriter()
        w.writeString(1, conversationId)
        w.writeUInt32(2, Int64(stepIndex), writeIfZero: true)
        return w.toData()
    }

    static func decodeGetTurnDiffResponse(_ bytes: Data, stepIndex: Int) -> TurnDiffData {
        var diff = TurnDiffData(stepIndex: stepIndex)
        let r = ProtoReader(bytes)
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1:
                if let entry = decodeFileDiffEntry(r.readSubReader()) {
                    diff.files.append(entry)
                }
            case 2: diff.totalAdditions = r.readInt32()
            case 3: diff.totalDeletions = r.readInt32()
            default: r.skipField(tag.wireType)
            }
        }
        return diff
    }

    private static func decodeFileDiffEntry(_ r: ProtoReader) -> TurnFileDiff? {
        var keyUri = ""
        var fileVal: TurnFileDiff? = nil
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 1 {
                keyUri = r.readString()
            } else if tag.fieldNumber == 2 && tag.wireType == ProtoWireType.lengthDelimited {
                fileVal = decodeFileDiffData(r.readSubReader())
            } else {
                r.skipField(tag.wireType)
            }
        }
        guard !keyUri.isEmpty else { return nil }
        var out = fileVal ?? TurnFileDiff()
        out.fileUri = keyUri
        out.displayPath = extractBasename(keyUri)
        return out
    }

    private static func decodeFileDiffData(_ r: ProtoReader) -> TurnFileDiff {
        var out = TurnFileDiff()
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: out.additions = r.readInt32()
            case 2: out.deletions = r.readInt32()
            case 3: out.originalContents = r.readString()
            case 4: out.modifiedContents = r.readString()
            case 5: out.isArtifactFile = r.readBool()
            default: r.skipField(tag.wireType)
            }
        }
        return out
    }

    static func encodeSaveMediaAsArtifactRequest(
        mimeType: String,
        inlineData: Data,
        displayName: String
    ) -> Data {
        let mediaW = ProtoWriter()
        mediaW.writeString(1, mimeType)
        mediaW.writeBytes(2, inlineData)
        mediaW.writeString(9, displayName)

        let w = ProtoWriter()
        w.writeMessage(1, mediaW.toData())
        return w.toData()
    }

    static func decodeSaveMediaAsArtifactResponse(_ bytes: Data) -> String {
        let r = ProtoReader(bytes)
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 1 {
                return r.readString()
            } else {
                r.skipField(tag.wireType)
            }
        }
        return ""
    }

    // MARK: - 远端文件 StatUri & ReadFile

    static func encodeStatUriRequest(
        uri: String,
        conversationId: String = "",
        userInitiated: Bool = true,
        maxContentBytes: Int64 = 10 * 1024 * 1024
    ) -> Data {
        let w = ProtoWriter()
        w.writeString(1, uri)
        if !conversationId.isEmpty {
            w.writeString(2, conversationId)
        }
        w.writeBool(3, userInitiated, writeIfFalse: false)
        if maxContentBytes > 0 {
            w.writeVarint(4, maxContentBytes, writeIfZero: false)
        }
        return w.toData()
    }

    static func decodeStatUriResponse(_ bytes: Data) -> StatUriResult {
        var result = StatUriResult()
        let r = ProtoReader(bytes)
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: result.fileType = r.readInt32()
            case 2:
                if tag.wireType == ProtoWireType.lengthDelimited {
                    result.modTimeSec = decodeTimestampSec(r.readSubReader())
                } else {
                    r.skipField(tag.wireType)
                }
            case 3: result.normalizedUri = r.readString()
            case 4: result.sizeBytes = r.readRawVarintLong()
            case 5:
                if tag.wireType == ProtoWireType.lengthDelimited {
                    let raw = r.readBytes()
                    result.hasInlineContent = true
                    if raw.count <= 25 * 1024 * 1024 {
                        result.inlineContent = raw
                    }
                } else {
                    r.skipField(tag.wireType)
                }
            default: r.skipField(tag.wireType)
            }
        }
        return result
    }

    static func encodeReadFileRequest(
        uri: String,
        conversationId: String = "",
        userInitiated: Bool = true,
        offset: Int64? = nil
    ) -> Data {
        let w = ProtoWriter()
        w.writeString(1, uri)
        if !conversationId.isEmpty {
            w.writeString(2, conversationId)
        }
        w.writeBool(3, userInitiated, writeIfFalse: false)
        if let offset, offset >= 0 {
            w.writeVarint(4, offset, writeIfZero: true)
        }
        return w.toData()
    }

    static func decodeReadFileResponse(_ bytes: Data) -> ReadFileResult {
        var result = ReadFileResult()
        let r = ProtoReader(bytes)
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1:
                if tag.wireType == ProtoWireType.lengthDelimited {
                    result.content = r.readBytes()
                } else {
                    r.skipField(tag.wireType)
                }
            case 2: result.languageEnum = r.readInt32()
            case 3: result.truncated = r.readBool()
            default: r.skipField(tag.wireType)
            }
        }
        return result
    }

    // MARK: - 撤回与排队步骤管理

    static func encodeGetRevertPreviewRequest(cascadeId: String, keepUpToStepIndex: Int) -> Data {
        let w = ProtoWriter()
        w.writeString(1, cascadeId)
        w.writeInt32(2, keepUpToStepIndex, writeIfZero: true)
        w.writeMessage(3, encodeMetadata())
        return w.toData()
    }

    static func decodeGetRevertPreviewResponse(_ bytes: Data) -> [RevertFilePreviewItem] {
        var out: [RevertFilePreviewItem] = []
        let r = ProtoReader(bytes)
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 1 && tag.wireType == ProtoWireType.lengthDelimited {
                let sub = r.readSubReader()
                var uri = ""
                var actionType = 0
                while sub.hasMore, let st = sub.readTag() {
                    switch st.fieldNumber {
                    case 1: uri = sub.readString()
                    case 3: actionType = sub.readInt32()
                    default: sub.skipField(st.wireType)
                    }
                }
                if !uri.isEmpty {
                    out.append(
                        RevertFilePreviewItem(
                            fileUri: uri,
                            displayPath: extractBasename(uri),
                            actionType: actionType
                        )
                    )
                }
            } else {
                r.skipField(tag.wireType)
            }
        }
        return out
    }

    static func encodeRevertToCascadeStepRequest(
        cascadeId: String,
        keepUpToStepIndex: Int,
        conversationOnly: Bool = false
    ) -> Data {
        let w = ProtoWriter()
        w.writeString(1, cascadeId)
        w.writeInt32(2, keepUpToStepIndex, writeIfZero: true)
        w.writeMessage(3, encodeMetadata())
        w.writeBool(6, conversationOnly, writeIfFalse: false)
        return w.toData()
    }

    static func encodeDeleteQueuedUserInputStepRequest(cascadeId: String, stepIndex: Int) -> Data {
        let w = ProtoWriter()
        w.writeString(1, cascadeId)
        w.writeInt32(2, stepIndex, writeIfZero: true)
        return w.toData()
    }
}
