import Foundation

// MARK: - 模型目录、消息发送、交互审批、TurnDiff、文件预览与撤回编辑

extension RemoteWorkspaceController {
    func refreshModels() {
        guard !selectedInstanceUuid.isEmpty else { return }
        let uuid = selectedInstanceUuid
        userStatusTask?.cancel()
        userStatusTask = Task { [weak self] in
            await self?.loadUserModels(instanceUuid: uuid)
        }
    }

    func loadUserModels(instanceUuid: String) async {
        do {
            async let userReqTask: Data = {
                let reqBytes = AgentCodec.encodeGetUserStatusRequest(instanceId: "")
                return try await client.unaryRpc(instanceUuid, AgentRPC.getUserStatus, reqBytes)
            }()
            async let quotaReqTask: [QuotaSummaryGroupInfo] = {
                do {
                    let qReq = AgentCodec.encodeRetrieveUserQuotaSummaryRequest()
                    let qResp = try await client.unaryRpc(instanceUuid, AgentRPC.retrieveUserQuotaSummary, qReq)
                    return AgentCodec.decodeRetrieveUserQuotaSummaryResponse(qResp)
                } catch {
                    return []
                }
            }()

            let (respBytes, fetchedGroups) = try await (userReqTask, quotaReqTask)
            guard !isDisposed, instanceUuid == selectedInstanceUuid else { return }

            var decodedStatus = AgentCodec.decodeGetUserStatusResponse(respBytes)
            userStatus = decodedStatus

            // 异步补充加载头像 URL 与字节
            Task { [weak self] in
                guard let self, !self.isDisposed else { return }
                var avatarUrl = decodedStatus.profilePictureUrl.trimmingCharacters(in: .whitespacesAndNewlines)
                if avatarUrl.isEmpty {
                    if let pResp = try? await self.client.unaryRpc(instanceUuid, AgentRPC.getProfileData, Data()) {
                        avatarUrl = AgentCodec.decodeGetProfileDataResponse(pResp)
                    }
                    if !self.isDisposed && !avatarUrl.isEmpty {
                        decodedStatus.profilePictureUrl = avatarUrl
                        self.userStatus.profilePictureUrl = avatarUrl
                    }
                }
                if !self.isDisposed && !avatarUrl.isEmpty && avatarUrl != self.loadedAvatarUrl {
                    if let bytes = await self.client.fetchImageBytes(imageUrl: avatarUrl), !bytes.isEmpty {
                        guard !self.isDisposed else { return }
                        self.loadedAvatarUrl = avatarUrl
                        self.userAvatarBytes = bytes
                    }
                }
            }

            let enabledModels = decodedStatus.models.filter { !$0.disabled }
            let families = AgentCodec.buildModelFamilyCatalog(
                models: enabledModels,
                sorts: decodedStatus.modelSorts,
                groupedModels: decodedStatus.groupedModels
            )
            let roots = AgentCodec.buildModelMenuTree(
                models: enabledModels,
                sorts: decodedStatus.modelSorts,
                groupedModels: decodedStatus.groupedModels,
                quotaGroups: fetchedGroups
            )

            models = enabledModels
            modelFamilies = families
            modelMenuRoots = roots
            quotaGroups = fetchedGroups
            if !enabledModels.isEmpty {
                appState.availableModels = enabledModels.map(\.label)
            }
            syncSelectedModelWithAppState(enabledModels, roots: roots)
            syncModelFromActiveConversation()
        } catch {
            // 仅记录非致命异常，不中断工作台主流程
        }
    }

    private func syncSelectedModelWithAppState(_ modelList: [RemoteModelOption], roots: [ModelMenuNode]) {
        guard !modelList.isEmpty else { return }

        if let curSel = selectedModelSelection,
           let leaf = roots.lazy.compactMap({ $0.findActiveLeaf(curSel.selectionKey) }).first {
            selectedModelSelection = leaf.selection
            selectedModel = leaf.selection.effectivePlanModel
            appState.activeModelName = leaf.selection.compactBadge
            return
        }

        let preferredName = appState.activeModelName
        if !preferredName.isEmpty {
            if let leaf = findLeafByLabelOrBadge(roots, target: preferredName) {
                selectedModelSelection = leaf.selection
                selectedModel = leaf.selection.effectivePlanModel
                appState.activeModelName = leaf.selection.compactBadge
                return
            }
            if let opt = modelList.first(where: { $0.label == preferredName }) {
                let fallbackSel = ModelSelection(
                    primaryModel: opt,
                    displayPath: [opt.label],
                    compactBadge: opt.label
                )
                selectedModel = opt
                selectedModelSelection = fallbackSel
                return
            }
        }

        let recommendedOpt = modelList.first(where: { $0.isRecommended })
        if let rec = recommendedOpt,
           let recLeaf = findLeafByOptionLabel(roots, optLabel: rec.label) {
            selectedModelSelection = recLeaf.selection
            selectedModel = recLeaf.selection.effectivePlanModel
            appState.activeModelName = recLeaf.selection.compactBadge
            return
        }

        if let firstRootSel = roots.lazy.compactMap({ $0.firstLeafSelection() }).first {
            selectedModelSelection = firstRootSel
            selectedModel = firstRootSel.effectivePlanModel
            appState.activeModelName = firstRootSel.compactBadge
            return
        }

        let rec = recommendedOpt ?? modelList[0]
        selectedModel = rec
        selectedModelSelection = ModelSelection(
            primaryModel: rec,
            displayPath: [rec.label],
            compactBadge: rec.label
        )
        appState.activeModelName = rec.label
    }

    private func findLeafByLabelOrBadge(_ nodes: [ModelMenuNode], target: String) -> ModelMenuNode.LeafData? {
        for node in nodes {
            switch node {
            case .leaf(let leaf):
                let s = leaf.selection
                if s.compactBadge == target || s.primaryModel.label == target || s.effectivePlanModel.label == target {
                    return leaf
                }
            case .branch(let branch):
                if let hit = findLeafByLabelOrBadge(branch.children, target: target) {
                    return hit
                }
            }
        }
        return nil
    }

    private func findLeafByOptionLabel(_ nodes: [ModelMenuNode], optLabel: String) -> ModelMenuNode.LeafData? {
        for node in nodes {
            switch node {
            case .leaf(let leaf):
                if leaf.selection.primaryModel.label == optLabel || leaf.selection.effectivePlanModel.label == optLabel {
                    return leaf
                }
            case .branch(let branch):
                if let hit = findLeafByOptionLabel(branch.children, optLabel: optLabel) {
                    return hit
                }
            }
        }
        return nil
    }

    func selectModelByLabel(_ label: String) {
        if let leaf = findLeafByLabelOrBadge(modelMenuRoots, target: label) {
            selectModelSelection(leaf.selection)
            return
        }
        if let matched = models.first(where: { $0.label == label }) {
            selectModelOption(matched)
        }
    }

    func selectModelOption(_ option: RemoteModelOption) {
        selectedModel = option
        let fallback = ModelSelection(
            primaryModel: option,
            displayPath: [option.label],
            compactBadge: option.label
        )
        let leaf = findLeafByOptionLabel(modelMenuRoots, optLabel: option.label)
        selectedModelSelection = leaf?.selection ?? fallback
        appState.activeModelName = selectedModelSelection?.compactBadge ?? option.label
        AgyHaptics.selection()
    }

    func selectModelSelection(_ selection: ModelSelection) {
        selectedModelSelection = selection
        selectedModel = selection.effectivePlanModel
        appState.activeModelName = selection.compactBadge
        AgyHaptics.selection()
    }

    func syncModelFromActiveConversation() {
        guard !models.isEmpty else { return }
        let activeSum = summaries.first(where: { $0.cascadeId == activeCascadeId })
            ?? store.findRawSummary(activeCascadeId)
        let observed = store.latestObservedModelConfig
        let resolved = AgentCodec.resolveObservedModelSelection(
            observed: observed,
            summaryPlanExecute: activeSum?.planExecute ?? false,
            models: models,
            roots: modelMenuRoots,
            currentSelection: selectedModelSelection
        )
        if let resolved, resolved.selectionKey != selectedModelSelection?.selectionKey {
            selectedModelSelection = resolved
            selectedModel = resolved.effectivePlanModel
            appState.activeModelName = resolved.compactBadge
        }
    }

    // MARK: - 附件与发送消息

    func enrichUserStepAttachments(_ step: ConversationStep) -> ConversationStep {
        guard step.kind == .userInput else { return step }
        var out = step
        var changed = false

        if !out.attachments.isEmpty {
            let enriched = out.attachments.map { att -> StepAttachmentInfo in
                if att.thumbnailDataURL.isEmpty, !att.uri.isEmpty, let cached = localAttachmentCacheByUri[att.uri] {
                    var copy = att
                    copy.thumbnailDataURL = cached.thumbnailDataURL
                    if copy.durationSec == 0 { copy.durationSec = cached.durationSec }
                    return copy
                }
                return att
            }
            if enriched != out.attachments {
                out.attachments = enriched
                changed = true
            }
        } else if !out.clientMessageId.isEmpty,
                  let localCached = localAttachmentCacheByMsgId[out.clientMessageId],
                  !localCached.isEmpty {
            out.attachments = localCached
            out.attachmentCount = max(out.attachmentCount, localCached.count)
            changed = true
        }
        return changed ? out : step
    }

    private func cacheLocalAttachments(msgId: String, items: [StepAttachmentInfo]) {
        guard !msgId.isEmpty, !items.isEmpty else { return }
        localAttachmentCacheByMsgId[msgId] = items
        if localAttachmentCacheByMsgId.count > 40, let firstKey = localAttachmentCacheByMsgId.keys.first {
            localAttachmentCacheByMsgId.removeValue(forKey: firstKey)
        }
    }

    private func cacheLocalAttachmentUri(_ uri: String, info: StepAttachmentInfo) {
        guard !uri.isEmpty else { return }
        localAttachmentCacheByUri[uri] = info
        if localAttachmentCacheByUri.count > 64, let firstKey = localAttachmentCacheByUri.keys.first {
            localAttachmentCacheByUri.removeValue(forKey: firstKey)
        }
    }

    func addNativeAttachments(_ items: [NativePendingAttachment]) {
        guard !items.isEmpty else { return }
        let remain = max(0, AppConstants.maxAttachmentCount - pendingAttachments.count)
        if remain <= 0 {
            appState.showToast("最多支持同时添加 \(AppConstants.maxAttachmentCount) 个附件")
            return
        }
        let accepted = Array(items.prefix(remain))
        pendingAttachments.append(contentsOf: accepted)
        if items.count > accepted.count {
            appState.showToast("最多支持同时添加 \(AppConstants.maxAttachmentCount) 个附件")
        }
    }

    func removeNativeAttachment(at index: Int) {
        guard index >= 0 && index < pendingAttachments.count else { return }
        pendingAttachments.remove(at: index)
    }

    func handleRecordedVoiceAudio(wavBytes: Data, durationSec: Int, fileName: String) async {
        guard !wavBytes.isEmpty else { return }
        let voiceItem = NativePendingAttachment(
            id: UUID().uuidString,
            name: fileName,
            mime: "audio/wav",
            data: wavBytes,
            thumbnailDataURL: "",
            isImage: false,
            durationSec: durationSec
        )
        addNativeAttachments([voiceItem])
        _ = await sendMessage("")
    }

    @discardableResult
    func sendMessage(_ rawText: String) async -> Bool {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        let uuid = selectedInstanceUuid
        let attachmentsToSend = pendingAttachments
        guard !(text.isEmpty && attachmentsToSend.isEmpty), !uuid.isEmpty else {
            return false
        }
        guard !isSending else { return false }

        isSending = true
        defer { isSending = false }

        if !attachmentsToSend.isEmpty {
            pendingAttachments = []
        }

        let msgId = UUID().uuidString
        let localStepAtts = attachmentsToSend.map { att in
            StepAttachmentInfo(
                displayName: att.name,
                mimeType: att.mime,
                thumbnailDataURL: att.thumbnailDataURL,
                durationSec: att.durationSec
            )
        }
        cacheLocalAttachments(msgId: msgId, items: localStepAtts)

        var insertedOptimistic = false
        do {
            var targetCascadeId = activeCascadeId
            if targetCascadeId.isEmpty {
                targetCascadeId = await createNewConversation()
                if targetCascadeId.isEmpty {
                    if pendingAttachments.isEmpty && !attachmentsToSend.isEmpty {
                        pendingAttachments = attachmentsToSend
                    }
                    return false
                }
            }

            let nextVirtualIndex = max(totalStepCount, (steps.map(\.stepIndex).max() ?? -1) + 1)
            optimisticUserSteps.append(
                ConversationStep(
                    stepIndex: nextVirtualIndex,
                    status: CortexStepStatus.pending,
                    kind: .userInput,
                    createdAtSec: Int64(Date.now.timeIntervalSince1970),
                    userText: text,
                    attachmentCount: localStepAtts.count,
                    attachments: localStepAtts,
                    clientMessageId: msgId,
                    isOptimistic: true
                )
            )
            insertedOptimistic = true
            flushStoreToState()

            var uploadedRefs: [UploadedMediaRef] = []
            for (idx, att) in attachmentsToSend.enumerated() {
                let rawBytes = att.data
                let mediaReq = AgentCodec.encodeSaveMediaAsArtifactRequest(
                    mimeType: att.mime,
                    inlineData: rawBytes,
                    displayName: att.name
                )
                let mediaResp = try await client.unaryRpc(uuid, AgentRPC.saveMedia, mediaReq)
                let uri = AgentCodec.decodeSaveMediaAsArtifactResponse(mediaResp)
                if !uri.isEmpty {
                    uploadedRefs.append(UploadedMediaRef(uri: uri, mimeType: att.mime, displayName: att.name))
                    if !rawBytes.isEmpty && rawBytes.count <= 8 * 1024 * 1024 {
                        putAttachmentBytesCache(uri: uri, bytes: rawBytes)
                    }
                    if idx < localStepAtts.count {
                        var cachedInfo = localStepAtts[idx]
                        cachedInfo.uri = uri
                        cacheLocalAttachmentUri(uri, info: cachedInfo)
                    }
                }
            }

            let selectionToSend = selectedModelSelection ?? selectedModel.map {
                ModelSelection(primaryModel: $0, displayPath: [$0.label], compactBadge: $0.label)
            }
            let req = AgentCodec.encodeSendUserMessageRequest(
                cascadeId: targetCascadeId,
                text: text,
                selection: selectionToSend,
                mediaRefs: uploadedRefs,
                clientMessageId: msgId
            )
            _ = try await client.unaryRpc(uuid, AgentRPC.sendUserMessage, req)
            if let optIdx = optimisticUserSteps.firstIndex(where: { $0.clientMessageId == msgId }) {
                optimisticUserSteps[optIdx].status = CortexStepStatus.done
            }
            flushStoreToState()
            AgyHaptics.success()
            return true
        } catch {
            if insertedOptimistic {
                optimisticUserSteps.removeAll { $0.clientMessageId == msgId }
                flushStoreToState()
            }
            if pendingAttachments.isEmpty && !attachmentsToSend.isEmpty {
                pendingAttachments = attachmentsToSend
            }
            handleRpcError(error, fallbackPrefix: "发送消息失败")
            return false
        }
    }

    func cancelGeneration() async {
        let uuid = selectedInstanceUuid
        let cid = activeCascadeId
        guard !isDisposed, !uuid.isEmpty, !cid.isEmpty else { return }
        do {
            _ = try await client.unaryRpc(uuid, AgentRPC.cancelCascade, AgentCodec.encodeCancelCascadeRequest(cid))
            AgyHaptics.medium()
        } catch {
            handleRpcError(error, fallbackPrefix: "中断任务失败")
        }
    }

    func respondInteraction(
        _ interaction: PendingInteractionInfo,
        allow: Bool,
        editedCommand: String = ""
    ) async {
        let uuid = selectedInstanceUuid
        let cid = activeCascadeId
        guard !isDisposed, !uuid.isEmpty, !cid.isEmpty else { return }
        do {
            let req = AgentCodec.encodeHandleUserInteractionRequest(
                cascadeId: cid,
                trajectoryId: store.trajectoryId,
                stepIndex: interaction.stepIndex,
                interaction: interaction,
                allow: allow,
                editedCommand: editedCommand
            )
            _ = try await client.unaryRpc(uuid, AgentRPC.handleInteraction, req)
            if allow { AgyHaptics.success() } else { AgyHaptics.medium() }
        } catch {
            handleRpcError(error, fallbackPrefix: "提交审批决策失败")
        }
    }

    func respondAskQuestion(
        stepIndex: Int,
        questions: [AskQuestionEntryInfo],
        answers: [AskQuestionAnswer],
        cancelled: Bool
    ) async {
        let uuid = selectedInstanceUuid
        let cid = activeCascadeId
        guard !isDisposed, !uuid.isEmpty, !cid.isEmpty else { return }
        do {
            let req = AgentCodec.encodeHandleAskQuestionRequest(
                cascadeId: cid,
                trajectoryId: store.trajectoryId,
                stepIndex: stepIndex,
                questions: questions,
                answers: answers,
                cancelled: cancelled
            )
            _ = try await client.unaryRpc(uuid, AgentRPC.handleInteraction, req)
            if cancelled { AgyHaptics.medium() } else { AgyHaptics.success() }
        } catch {
            handleRpcError(error, fallbackPrefix: "提交问题回答失败")
        }
    }

    // MARK: - TurnDiff 查看

    func openTurnDiff(stepIndex: Int) async {
        let uuid = selectedInstanceUuid
        let cid = activeCascadeId
        guard !isDisposed, !uuid.isEmpty, !cid.isEmpty else { return }
        isLoadingDiff = true
        showDiffSheet = true
        do {
            let req = AgentCodec.encodeGetTurnDiffRequest(conversationId: cid, stepIndex: stepIndex)
            let resp = try await client.unaryRpc(uuid, AgentRPC.getTurnDiff, req)
            activeDiffData = AgentCodec.decodeGetTurnDiffResponse(resp, stepIndex: stepIndex)
        } catch {
            showDiffSheet = false
            handleRpcError(error, fallbackPrefix: "读取本轮改动失败")
        }
        isLoadingDiff = false
    }

    func closeTurnDiff() {
        showDiffSheet = false
    }

    // MARK: - 附件 LRU 缓存与远端文件拉取

    private func normalizeAttachmentCacheKey(_ uri: String) -> String {
        let clean = parseFileLink(uri, workspaceUri: activeWorkspaceUri).cleanUri
        return clean.isEmpty ? uri.trimmingCharacters(in: .whitespacesAndNewlines) : clean
    }

    func getCachedAttachmentBytes(_ uri: String) -> Data? {
        let trimmed = uri.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let key = normalizeAttachmentCacheKey(trimmed)
        return remoteAttachmentBytesCache[trimmed] ?? remoteAttachmentBytesCache[key]
    }

    private func putAttachmentBytesCache(uri: String, bytes: Data) {
        let trimmed = uri.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !bytes.isEmpty, bytes.count <= 12 * 1024 * 1024 else { return }
        let key = normalizeAttachmentCacheKey(trimmed)

        if let prev = remoteAttachmentBytesCache.removeValue(forKey: key) {
            remoteAttachmentCacheTotalBytes -= prev.count
        }
        remoteAttachmentLruOrder.removeAll { $0 == key }

        remoteAttachmentBytesCache[key] = bytes
        remoteAttachmentLruOrder.append(key)
        remoteAttachmentCacheTotalBytes += bytes.count
        remoteAttachmentFailureUptimeMs.removeValue(forKey: key)

        while remoteAttachmentLruOrder.count > 40 || remoteAttachmentCacheTotalBytes > 24 * 1024 * 1024 {
            guard !remoteAttachmentLruOrder.isEmpty else { break }
            let oldestKey = remoteAttachmentLruOrder.removeFirst()
            if let removed = remoteAttachmentBytesCache.removeValue(forKey: oldestKey) {
                remoteAttachmentCacheTotalBytes -= removed.count
            }
        }
        attachmentCacheVersion += 1
    }

    func loadRemoteAttachmentBytes(uri: String, userInitiated: Bool = false) async -> Data? {
        guard !isDisposed, !uri.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let uuid = selectedInstanceUuid
        guard !uuid.isEmpty else { return nil }

        let key = normalizeAttachmentCacheKey(uri)
        if let cached = getCachedAttachmentBytes(uri) {
            return cached
        }

        let nowMs = Int64(ProcessInfo.processInfo.systemUptime * 1000)
        if !userInitiated, let lastFail = remoteAttachmentFailureUptimeMs[key], (nowMs - lastFail) < 15_000 {
            return nil
        }

        if inFlightAttachmentWaiters[key] != nil {
            return await withCheckedContinuation { continuation in
                inFlightAttachmentWaiters[key]?.append(continuation)
            }
        }

        inFlightAttachmentWaiters[key] = []
        var loaded: Data? = nil
        do {
            let payload = try await fetchRemoteFilePayload(
                instanceUuid: uuid,
                cleanUri: key,
                conversationId: activeCascadeId,
                userInitiated: userInitiated,
                maxBytes: 12 * 1024 * 1024
            )
            if let bytes = payload.bytes, !bytes.isEmpty, payload.fileType != RemoteFileType.directory {
                loaded = bytes
                putAttachmentBytesCache(uri: key, bytes: bytes)
            } else if !isDisposed {
                remoteAttachmentFailureUptimeMs[key] = Int64(ProcessInfo.processInfo.systemUptime * 1000)
            }
        } catch let rpcErr as BoqRpcError {
            remoteAttachmentFailureUptimeMs[key] = Int64(ProcessInfo.processInfo.systemUptime * 1000)
            if rpcErr.authRequired {
                enterAuthRequired()
            }
        } catch {
            remoteAttachmentFailureUptimeMs[key] = Int64(ProcessInfo.processInfo.systemUptime * 1000)
        }

        let waiters = inFlightAttachmentWaiters.removeValue(forKey: key) ?? []
        for waiter in waiters {
            waiter.resume(returning: loaded)
        }
        return loaded
    }

    private struct RemoteFileFetchPayload {
        var fileType: Int = RemoteFileType.unspecified
        var sizeBytes: Int64 = 0
        var bytes: Data? = nil
        var truncated: Bool = false
    }

    private func fetchRemoteFilePayload(
        instanceUuid: String,
        cleanUri: String,
        conversationId: String,
        userInitiated: Bool,
        maxBytes: Int64
    ) async throws -> RemoteFileFetchPayload {
        let candidates = buildFallbackFileUriVariants(cleanUri)
        var lastError: Error? = nil

        for candidateUri in candidates {
            var statResult: StatUriResult? = nil
            var statError: Error? = nil
            do {
                let statReq = AgentCodec.encodeStatUriRequest(
                    uri: candidateUri,
                    conversationId: conversationId,
                    userInitiated: userInitiated,
                    maxContentBytes: maxBytes
                )
                let statResp = try await client.unaryRpc(instanceUuid, AgentRPC.statUri, statReq)
                statResult = AgentCodec.decodeStatUriResponse(statResp)
            } catch {
                if let rpcErr = error as? BoqRpcError, rpcErr.authRequired { throw rpcErr }
                statError = error
            }

            if let statResult {
                if statResult.fileType == RemoteFileType.directory {
                    return RemoteFileFetchPayload(fileType: RemoteFileType.directory, sizeBytes: statResult.sizeBytes)
                }
                if statResult.hasInlineContent, let inline = statResult.inlineContent {
                    return RemoteFileFetchPayload(
                        fileType: statResult.fileType != 0 ? statResult.fileType : RemoteFileType.file,
                        sizeBytes: max(statResult.sizeBytes, Int64(inline.count)),
                        bytes: inline
                    )
                }
                if statResult.sizeBytes > maxBytes {
                    throw BoqRpcError("文件体积超过预览上限 (\(formatReadableFileSize(statResult.sizeBytes)))")
                }

                let targetReadUri = statResult.normalizedUri.isEmpty ? candidateUri : statResult.normalizedUri
                let readReq = AgentCodec.encodeReadFileRequest(
                    uri: targetReadUri,
                    conversationId: conversationId,
                    userInitiated: userInitiated
                )
                let readResp = try await client.unaryRpc(instanceUuid, AgentRPC.readFile, readReq)
                let readResult = AgentCodec.decodeReadFileResponse(readResp)
                return RemoteFileFetchPayload(
                    fileType: statResult.fileType != 0 ? statResult.fileType : RemoteFileType.file,
                    sizeBytes: max(statResult.sizeBytes, Int64(readResult.content.count)),
                    bytes: readResult.content,
                    truncated: readResult.truncated
                )
            }

            do {
                let readReq = AgentCodec.encodeReadFileRequest(
                    uri: candidateUri,
                    conversationId: conversationId,
                    userInitiated: userInitiated
                )
                let readResp = try await client.unaryRpc(instanceUuid, AgentRPC.readFile, readReq)
                let readResult = AgentCodec.decodeReadFileResponse(readResp)
                return RemoteFileFetchPayload(
                    fileType: RemoteFileType.file,
                    sizeBytes: Int64(readResult.content.count),
                    bytes: readResult.content,
                    truncated: readResult.truncated
                )
            } catch {
                if let rpcErr = error as? BoqRpcError, rpcErr.authRequired { throw rpcErr }
                lastError = statError ?? error
            }
        }

        throw lastError ?? BoqRpcError("读取远程文件失败")
    }

    // MARK: - 远端文件预览弹窗与历史栈

    func openFilePreview(rawUrl: String, pushHistory: Bool = false) {
        let link = parseFileLink(rawUrl, workspaceUri: activeWorkspaceUri)
        guard !link.cleanUri.isEmpty else {
            appState.showToast("无法识别的文件路径")
            return
        }
        var nextStack: [ParsedFileLink]
        if pushHistory && filePreviewState.isVisible, let current = filePreviewState.link {
            nextStack = current.cleanUri != link.cleanUri
                ? filePreviewState.historyStack + [current]
                : filePreviewState.historyStack
        } else {
            nextStack = []
        }
        loadFilePreviewTarget(link: link, historyStack: nextStack)
    }

    func retryFilePreview() {
        guard let link = filePreviewState.link else { return }
        loadFilePreviewTarget(link: link, historyStack: filePreviewState.historyStack)
    }

    func navigateBackFilePreview() {
        var stack = filePreviewState.historyStack
        guard !stack.isEmpty else {
            closeFilePreview()
            return
        }
        let prev = stack.removeLast()
        loadFilePreviewTarget(link: prev, historyStack: stack)
    }

    func closeFilePreview() {
        filePreviewTask?.cancel()
        filePreviewTask = nil
        filePreviewState = RemoteFilePreviewState(isVisible: false)
    }

    private func loadFilePreviewTarget(link: ParsedFileLink, historyStack: [ParsedFileLink]) {
        filePreviewTask?.cancel()
        let uuid = selectedInstanceUuid
        guard !uuid.isEmpty else {
            filePreviewState = RemoteFilePreviewState(
                isVisible: true,
                link: link,
                isLoading: false,
                errorMessage: "当前未连接到远程 Antigravity 主机",
                historyStack: historyStack
            )
            return
        }

        filePreviewState = RemoteFilePreviewState(
            isVisible: true,
            link: link,
            isLoading: true,
            errorMessage: nil,
            historyStack: historyStack
        )

        filePreviewTask = Task { [weak self] in
            guard let self else { return }
            do {
                let maxPreviewBytes: Int64 = 10 * 1024 * 1024
                let payload = try await self.fetchRemoteFilePayload(
                    instanceUuid: uuid,
                    cleanUri: link.cleanUri,
                    conversationId: self.activeCascadeId,
                    userInitiated: true,
                    maxBytes: maxPreviewBytes
                )
                guard !Task.isCancelled else { return }

                if payload.fileType == RemoteFileType.directory {
                    self.filePreviewState.isLoading = false
                    self.filePreviewState.kind = .directory
                    self.filePreviewState.sizeBytes = payload.sizeBytes
                    return
                }

                let rawBytes = payload.bytes ?? Data()
                let mimeHint = guessMimeTypeByFileName(link.fileName)
                let (kind, mimeType) = classifyRemoteFileContent(
                    fileName: link.fileName,
                    mimeHint: mimeHint,
                    bytes: rawBytes
                )

                switch kind {
                case .image:
                    if !rawBytes.isEmpty {
                        self.putAttachmentBytesCache(uri: link.cleanUri, bytes: rawBytes)
                    }
                    self.filePreviewState.isLoading = false
                    self.filePreviewState.kind = .image
                    self.filePreviewState.rawBytes = rawBytes
                    self.filePreviewState.mimeType = mimeType
                    self.filePreviewState.sizeBytes = max(payload.sizeBytes, Int64(rawBytes.count))
                    self.filePreviewState.truncated = payload.truncated
                case .binary:
                    self.filePreviewState.isLoading = false
                    self.filePreviewState.kind = .binary
                    self.filePreviewState.rawBytes = nil
                    self.filePreviewState.mimeType = mimeType
                    self.filePreviewState.sizeBytes = max(payload.sizeBytes, Int64(rawBytes.count))
                    self.filePreviewState.truncated = payload.truncated
                case .markdown, .text:
                    let maxTextBytes = 1536 * 1024
                    let sliced: Data
                    let textTruncated: Bool
                    if rawBytes.count > maxTextBytes {
                        sliced = Data(rawBytes.prefix(maxTextBytes))
                        textTruncated = true
                    } else {
                        sliced = rawBytes
                        textTruncated = payload.truncated
                    }
                    let decodedText = utf8Decode(sliced)
                    self.filePreviewState.isLoading = false
                    self.filePreviewState.kind = kind
                    self.filePreviewState.textContent = decodedText
                    self.filePreviewState.mimeType = mimeType
                    self.filePreviewState.sizeBytes = max(payload.sizeBytes, Int64(rawBytes.count))
                    self.filePreviewState.truncated = textTruncated
                case .directory:
                    self.filePreviewState.isLoading = false
                    self.filePreviewState.kind = .directory
                    self.filePreviewState.sizeBytes = payload.sizeBytes
                }
            } catch {
                if Task.isCancelled { return }
                if let rpcErr = error as? BoqRpcError, rpcErr.authRequired {
                    self.closeFilePreview()
                    self.enterAuthRequired()
                    return
                }
                let rawMsg = error.localizedDescription
                let lower = rawMsg.lowercased()
                let friendlyErr: String
                if lower.contains("entrynotfound") || lower.contains("not found") || lower.contains("no such file") {
                    friendlyErr = "电脑端未找到该文件，可能已被移动、重命名或删除"
                } else if lower.contains("超出") || lower.contains("超过") {
                    friendlyErr = rawMsg
                } else if lower.contains("permission") || lower.contains("denied") {
                    friendlyErr = "当前没有权限读取该路径文件"
                } else {
                    friendlyErr = rawMsg.isEmpty ? "读取文件内容失败，请检查远程主机连接" : rawMsg
                }
                self.filePreviewState.isLoading = false
                self.filePreviewState.errorMessage = friendlyErr
            }
        }
    }

    // MARK: - 撤回、编辑重发与排队取消

    func requestRevertOrEditUserStep(_ step: ConversationStep, editMode: Bool) {
        guard !isDisposed, !selectedInstanceUuid.isEmpty, !activeCascadeId.isEmpty else { return }
        if step.isOptimistic {
            appState.showToast("消息正在发送中，请稍候")
            return
        }
        if step.status == CortexStepStatus.queued {
            Task { [weak self] in
                await self?.deleteQueuedUserStep(step, editMode: editMode)
            }
            return
        }

        revertPreviewTask?.cancel()
        revertConfirmState = RevertConfirmDialogState(
            isVisible: true,
            targetStep: step,
            isEditMode: editMode,
            isLoadingPreview: true,
            isSubmitting: false,
            affectedFiles: [],
            conversationOnly: false,
            errorMessage: nil
        )

        let uuid = selectedInstanceUuid
        let cid = activeCascadeId
        let keepUpTo = step.stepIndex - 1
        revertPreviewTask = Task { [weak self] in
            guard let self else { return }
            do {
                let req = AgentCodec.encodeGetRevertPreviewRequest(cascadeId: cid, keepUpToStepIndex: keepUpTo)
                let resp = try await self.client.unaryRpc(uuid, AgentRPC.getRevertPreview, req)
                let files = AgentCodec.decodeGetRevertPreviewResponse(resp)
                if self.revertConfirmState.isVisible && self.revertConfirmState.targetStep?.stepIndex == step.stepIndex {
                    self.revertConfirmState.isLoadingPreview = false
                    self.revertConfirmState.affectedFiles = files
                }
            } catch {
                if self.revertConfirmState.isVisible && self.revertConfirmState.targetStep?.stepIndex == step.stepIndex {
                    self.revertConfirmState.isLoadingPreview = false
                }
            }
        }
    }

    func toggleRevertConversationOnly(_ value: Bool) {
        guard revertConfirmState.isVisible else { return }
        revertConfirmState.conversationOnly = value
    }

    func dismissRevertConfirm() {
        revertPreviewTask?.cancel()
        revertPreviewTask = nil
        revertConfirmState = RevertConfirmDialogState(isVisible: false)
    }

    func consumeDraftPrefill(nonce: Int64) {
        if draftPrefillRequest?.nonce == nonce {
            draftPrefillRequest = nil
        }
    }

    private func extractEditableUserText(_ step: ConversationStep) -> String {
        let raw = step.userText.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.hasPrefix("[发送了 ") && raw.hasSuffix(" 个附件]") { return "" }
        return raw
    }

    func confirmRevertOrEdit() async {
        let cur = revertConfirmState
        guard let step = cur.targetStep else { return }
        let uuid = selectedInstanceUuid
        let cid = activeCascadeId
        guard !isDisposed, !uuid.isEmpty, !cid.isEmpty, !cur.isSubmitting else { return }

        revertConfirmState.isSubmitting = true
        revertConfirmState.errorMessage = nil

        do {
            if isRunning {
                _ = try? await client.unaryRpc(uuid, AgentRPC.cancelCascade, AgentCodec.encodeCancelCascadeRequest(cid))
            }
            let keepUpTo = step.stepIndex - 1
            let req = AgentCodec.encodeRevertToCascadeStepRequest(
                cascadeId: cid,
                keepUpToStepIndex: keepUpTo,
                conversationOnly: cur.conversationOnly
            )
            _ = try await client.unaryRpc(uuid, AgentRPC.revertToStep, req)

            let editableText = extractEditableUserText(step)
            store.truncateAfterStepIndex(keepUpTo)
            optimisticUserSteps.removeAll()
            flushStoreToState()
            dismissRevertConfirm()
            AgyHaptics.success()

            if cur.isEditMode {
                if !editableText.isEmpty {
                    let nonce = Int64(ProcessInfo.processInfo.systemUptime * 1_000_000)
                    draftPrefillRequest = (nonce: nonce, text: editableText)
                }
                appState.showToast("已撤回并填入输入框，修改后可重新发送")
            } else {
                appState.showToast("已撤回至该消息之前")
            }
        } catch {
            if let rpcErr = error as? BoqRpcError, rpcErr.authRequired {
                dismissRevertConfirm()
                enterAuthRequired()
                return
            }
            let msg = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
            revertConfirmState.isSubmitting = false
            revertConfirmState.errorMessage = msg.isEmpty ? "撤回失败，请稍后重试" : msg
        }
    }

    private func deleteQueuedUserStep(_ step: ConversationStep, editMode: Bool) async {
        let uuid = selectedInstanceUuid
        let cid = activeCascadeId
        guard !isDisposed, !uuid.isEmpty, !cid.isEmpty else { return }
        do {
            let req = AgentCodec.encodeDeleteQueuedUserInputStepRequest(cascadeId: cid, stepIndex: step.stepIndex)
            _ = try await client.unaryRpc(uuid, AgentRPC.deleteQueuedStep, req)
            let editableText = extractEditableUserText(step)
            AgyHaptics.success()
            if editMode && !editableText.isEmpty {
                let nonce = Int64(ProcessInfo.processInfo.systemUptime * 1_000_000)
                draftPrefillRequest = (nonce: nonce, text: editableText)
                appState.showToast("已取消排队并填入输入框")
            } else {
                appState.showToast("已取消该排队消息")
            }
        } catch {
            handleRpcError(error, fallbackPrefix: "取消排队消息失败")
        }
    }
}
