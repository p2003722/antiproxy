import Foundation

// MARK: - 摘要订阅流、对话轨迹流与子智能体独立检视

extension RemoteWorkspaceController {
    func refreshSummaries() {
        guard !selectedInstanceUuid.isEmpty else {
            Task { await startOrRefresh() }
            return
        }
        summaryRetryAttempt = 0
        openSummariesStream(instanceUuid: selectedInstanceUuid)
    }

    func openSummariesStream(instanceUuid: String) {
        summariesStream?.cancel()
        summariesStream = nil
        summaryRetryTask?.cancel()
        summaryRetryTask = nil
        summaryWatchdogTask?.cancel()
        summaryWatchdogTask = nil

        summaryStreamSeq += 1
        let seq = summaryStreamSeq
        let reqBytes = AgentCodec.encodeSubscribeSummariesRequest(backend: 0)
        var receivedAnyFrame = false

        summaryWatchdogTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard let self,
                  !self.isDisposed,
                  seq == self.summaryStreamSeq,
                  !receivedAnyFrame,
                  !self.isAuthRequired else { return }
            self.summariesStream?.cancel()
            self.summariesStream = nil
            self.scheduleSummaryReconnect(instanceUuid: instanceUuid, seq: seq)
        }

        summariesStream = client.openStreamRpc(
            instanceUuid: instanceUuid,
            rpcPath: AgentRPC.subscribeSummaries,
            requestBytes: reqBytes,
            callbacks: StreamCallbacks(
                onMessage: { [weak self] protoBytes in
                    guard let self, !self.isDisposed, seq == self.summaryStreamSeq else { return }
                    self.summaryRetryAttempt = 0
                    receivedAnyFrame = true
                    self.hasReceivedSummariesSnapshot = true
                    self.summaryWatchdogTask?.cancel()
                    self.summaryWatchdogTask = nil

                    let batch = AgentCodec.decodeSubscribeSummariesResponse(protoBytes)
                    let sorted = self.store.applySummariesUpdate(updates: batch.updates, deletes: batch.deletes)
                    self.summaries = sorted
                    self.subagentsByParent = self.store.getAllSubagentsByParent()

                    if self.activeCascadeId.isEmpty, let first = sorted.first {
                        self.selectConversation(first.cascadeId)
                    } else if !self.activeCascadeId.isEmpty {
                        if sorted.contains(where: { $0.cascadeId == self.activeCascadeId }) {
                            self.refreshActiveMetadataFromSummaries(sorted)
                            self.syncModelFromActiveConversation()
                        } else if let first = sorted.first, !self.hasReceivedStateSnapshot {
                            // Fast-Path 记忆的会话不存在或被删时切到列表首项
                            self.selectConversation(first.cascadeId)
                        }
                    }
                },
                onError: { [weak self] err in
                    guard let self, !self.isDisposed, seq == self.summaryStreamSeq else { return }
                    self.summaryWatchdogTask?.cancel()
                    self.summaryWatchdogTask = nil
                    self.summariesStream = nil
                    if err.authRequired {
                        self.enterAuthRequired()
                        return
                    }
                    self.scheduleSummaryReconnect(instanceUuid: instanceUuid, seq: seq)
                },
                onClose: { [weak self] in
                    guard let self, !self.isDisposed, seq == self.summaryStreamSeq else { return }
                    self.summaryWatchdogTask?.cancel()
                    self.summaryWatchdogTask = nil
                    self.summariesStream = nil
                    self.scheduleSummaryReconnect(instanceUuid: instanceUuid, seq: seq)
                }
            )
        )
    }

    private func scheduleSummaryReconnect(instanceUuid: String, seq: Int) {
        guard !isDisposed, seq == summaryStreamSeq, !isAuthRequired else { return }
        let delays: [Int] = [1, 2, 5, 10]
        let sec = delays[min(summaryRetryAttempt, delays.count - 1)]
        summaryRetryAttempt += 1
        summaryRetryTask?.cancel()
        summaryRetryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(sec))
            guard let self, !self.isDisposed, seq == self.summaryStreamSeq, !self.isAuthRequired else { return }
            self.openSummariesStream(instanceUuid: instanceUuid)
        }
    }

    func refreshActiveMetadataFromSummaries(_ list: [ConversationSummary]) {
        guard let matched = list.first(where: { $0.cascadeId == activeCascadeId })
            ?? store.findRawSummary(activeCascadeId) else {
            return
        }
        activeTitle = matched.effectiveTitle.isEmpty ? "当前对话" : matched.effectiveTitle
        if !matched.workspaceUri.isEmpty {
            activeWorkspaceUri = matched.workspaceUri
        }
        appState.updateLastConversation(
            cascadeId: activeCascadeId,
            title: activeTitle,
            stepCount: max(matched.stepCount, totalStepCount),
            workspaceUri: activeWorkspaceUri
        )
    }

    func markConversationViewed(_ cascadeId: String) {
        guard !cascadeId.isEmpty else { return }
        let nowSec = Int64(Date.now.timeIntervalSince1970)
        locallyViewedSecByCascade[cascadeId] = nowSec
        guard let sum = summaries.first(where: { $0.cascadeId == cascadeId }) else { return }
        let needServerAck = sum.markedAsUnread || sum.lastModifiedSec > sum.lastUserViewSec
        guard needServerAck, !selectedInstanceUuid.isEmpty else { return }
        let uuid = selectedInstanceUuid
        Task { [weak self] in
            guard let self else { return }
            let req = AgentCodec.encodeUpdateConversationAnnotationsRequest(
                cascadeId: cascadeId,
                lastUserViewSec: max(nowSec, sum.lastModifiedSec),
                clearUnread: true
            )
            _ = try? await self.client.unaryRpc(uuid, AgentRPC.updateConversationAnnotations, req)
        }
    }

    func selectConversation(_ cascadeId: String) {
        guard !isDisposed, !cascadeId.isEmpty else { return }
        if cascadeId == activeCascadeId && agentStateStream != nil {
            markConversationViewed(cascadeId)
            return
        }
        clearConversationUIState(nextCascadeId: cascadeId)
        store.resetActiveSession(cascadeId)
        refreshActiveMetadataFromSummaries(summaries)
        markConversationViewed(cascadeId)
        syncModelFromActiveConversation()

        let hintSteps = findSummaryStepCount(cascadeId)
        appState.updateLastConversation(
            cascadeId: cascadeId,
            title: activeTitle,
            stepCount: hintSteps,
            workspaceUri: activeWorkspaceUri
        )

        if !selectedInstanceUuid.isEmpty {
            openAgentStateStream(instanceUuid: selectedInstanceUuid, cascadeId: cascadeId, hintStepCount: hintSteps)
        }
    }

    func reloadActiveConversation() {
        guard !activeCascadeId.isEmpty, !selectedInstanceUuid.isEmpty else { return }
        let cid = activeCascadeId
        let hintSteps = max(findSummaryStepCount(cid), totalStepCount)
        stateRetryAttempt = 0
        openAgentStateStream(instanceUuid: selectedInstanceUuid, cascadeId: cid, hintStepCount: hintSteps)
    }

    private func findSummaryStepCount(_ cascadeId: String) -> Int {
        summaries.first(where: { $0.cascadeId == cascadeId })?.stepCount ?? 0
    }

    func openAgentStateStream(instanceUuid: String, cascadeId: String, hintStepCount: Int = 0) {
        agentStateStream?.cancel()
        agentStateStream = nil
        stateRetryTask?.cancel()
        stateRetryTask = nil
        stateWatchdogTask?.cancel()
        stateWatchdogTask = nil
        tailPageTask?.cancel()
        tailPageTask = nil

        agentStreamSeq += 1
        let seq = agentStreamSeq
        let subscriberId = UUID().uuidString
        activeSubscriberId = subscriberId

        let knownStepCount = max(findSummaryStepCount(cascadeId), hintStepCount)
        let startIndex = knownStepCount > 0 ? max(0, knownStepCount - 45) : 0
        let endIndex = knownStepCount > 0 ? knownStepCount + 400 : 0
        let reqBytes = AgentCodec.encodeStreamAgentStateRequest(
            conversationId: cascadeId,
            subscriberId: subscriberId,
            startIndex: startIndex,
            endIndexExclusive: endIndex
        )

        var fallbackTriggered = false
        var userTurnBackfillAttempted = false
        var receivedFrames = 0

        stateWatchdogTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard let self else { return }
            if !self.isDisposed && seq == self.agentStreamSeq && !self.hasReceivedStateSnapshot && !self.isAuthRequired {
                self.stateLoadTimedOut = true
                if !fallbackTriggered {
                    fallbackTriggered = true
                    Task { [weak self] in
                        await self?.fallbackFetchTrajectory(instanceUuid: instanceUuid, cascadeId: cascadeId, seq: seq)
                    }
                }
            }
            try? await Task.sleep(for: .seconds(6))
            if !self.isDisposed && seq == self.agentStreamSeq && receivedFrames == 0 && !self.isAuthRequired {
                self.agentStateStream?.cancel()
                self.agentStateStream = nil
                self.scheduleStateReconnect(instanceUuid: instanceUuid, cascadeId: cascadeId, seq: seq)
            }
        }

        agentStateStream = client.openStreamRpc(
            instanceUuid: instanceUuid,
            rpcPath: AgentRPC.streamAgentState,
            requestBytes: reqBytes,
            callbacks: StreamCallbacks(
                onMessage: { [weak self] protoBytes in
                    guard let self, !self.isDisposed, seq == self.agentStreamSeq else { return }
                    self.stateRetryAttempt = 0
                    receivedFrames += 1
                    self.stateLoadTimedOut = false

                    let wasRunning = self.isRunning
                    guard let update = AgentCodec.decodeStreamAgentStateResponse(protoBytes) else {
                        self.hasReceivedStateSnapshot = true
                        return
                    }
                    self.hasReceivedStateSnapshot = true
                    let hadWaiting = !self.waitingInteractions.isEmpty
                    self.store.applyAgentStateUpdate(update)
                    let immediate = receivedFrames == 1 ||
                        !update.waitingSteps.isEmpty ||
                        (hadWaiting && self.store.getWaitingInteractions().isEmpty) ||
                        update.fullyIdle
                    self.scheduleThrottledFlush(immediate: immediate)

                    if (wasRunning || update.status == CascadeRunStatus.idle || update.fullyIdle) &&
                        update.status != CascadeRunStatus.running &&
                        update.status != CascadeRunStatus.busy &&
                        update.status != CascadeRunStatus.canceling &&
                        !self.showConversationDrawer {
                        let viewedSec = Int64(Date.now.timeIntervalSince1970)
                        let prev = self.locallyViewedSecByCascade[cascadeId] ?? 0
                        if viewedSec > prev {
                            self.locallyViewedSecByCascade[cascadeId] = viewedSec
                        }
                    }

                    let su = update.stepsUpdate
                    let orderedCount = self.store.getOrderedSteps().count
                    if orderedCount == 0 && !fallbackTriggered && (knownStepCount > 0 || (su?.totalLength ?? 0) > 0) {
                        fallbackTriggered = true
                        let safeEnd = max(knownStepCount, su?.totalLength ?? 0) + 400
                        Task { [weak self] in
                            await self?.requestAgentPageRange(
                                instanceUuid: instanceUuid,
                                cascadeId: cascadeId,
                                subscriberId: subscriberId,
                                start: 0,
                                end: safeEnd
                            )
                        }
                        Task { [weak self] in
                            await self?.fallbackFetchTrajectory(instanceUuid: instanceUuid, cascadeId: cascadeId, seq: seq)
                        }
                    } else if !userTurnBackfillAttempted &&
                                self.store.getOrderedSteps().allSatisfy({ $0.kind != .userInput }) &&
                                !self.store.turns.isEmpty,
                              let lastTurn = self.store.turns.last {
                        if lastTurn.startStepIndex >= 0 && lastTurn.startStepIndex < self.store.pageStart &&
                            (self.store.pageEnd - lastTurn.startStepIndex) <= 160 {
                            userTurnBackfillAttempted = true
                            let targetStart = max(0, lastTurn.startStepIndex - 2)
                            let targetEnd = max(self.store.pageEnd, self.store.totalLength + 200)
                            Task { [weak self] in
                                await self?.requestAgentPageRange(
                                    instanceUuid: instanceUuid,
                                    cascadeId: cascadeId,
                                    subscriberId: subscriberId,
                                    start: targetStart,
                                    end: targetEnd
                                )
                            }
                        }
                    } else if let su, su.totalLength > self.store.pageEnd && self.store.pageEnd > 0 {
                        self.scheduleTailPageExtension(
                            instanceUuid: instanceUuid,
                            cascadeId: cascadeId,
                            subscriberId: subscriberId,
                            seq: seq
                        )
                    }
                },
                onError: { [weak self] err in
                    guard let self, !self.isDisposed, seq == self.agentStreamSeq else { return }
                    self.stateWatchdogTask?.cancel()
                    self.stateWatchdogTask = nil
                    self.agentStateStream = nil
                    if err.authRequired {
                        self.enterAuthRequired()
                        return
                    }
                    if self.steps.isEmpty && !fallbackTriggered {
                        fallbackTriggered = true
                        Task { [weak self] in
                            await self?.fallbackFetchTrajectory(instanceUuid: instanceUuid, cascadeId: cascadeId, seq: seq)
                        }
                    }
                    self.scheduleStateReconnect(instanceUuid: instanceUuid, cascadeId: cascadeId, seq: seq)
                },
                onClose: { [weak self] in
                    guard let self, !self.isDisposed, seq == self.agentStreamSeq else { return }
                    self.stateWatchdogTask?.cancel()
                    self.stateWatchdogTask = nil
                    self.agentStateStream = nil
                    self.scheduleStateReconnect(instanceUuid: instanceUuid, cascadeId: cascadeId, seq: seq)
                }
            )
        )
    }

    private func requestAgentPageRange(
        instanceUuid: String,
        cascadeId: String,
        subscriberId: String,
        start: Int,
        end: Int
    ) async {
        let req = AgentCodec.encodeRequestAgentStatePageUpdate(
            conversationId: cascadeId,
            subscriberId: subscriberId,
            startIndex: start,
            endIndexExclusive: end
        )
        _ = try? await client.unaryRpc(instanceUuid, AgentRPC.requestAgentPage, req)
    }

    private func scheduleTailPageExtension(
        instanceUuid: String,
        cascadeId: String,
        subscriberId: String,
        seq: Int
    ) {
        if let task = tailPageTask, !task.isCancelled { return }
        tailPageTask = Task { [weak self] in
            defer { self?.tailPageTask = nil }
            try? await Task.sleep(for: .milliseconds(250))
            guard let self,
                  !self.isDisposed,
                  seq == self.agentStreamSeq,
                  self.selectedInstanceUuid == instanceUuid,
                  self.activeCascadeId == cascadeId else {
                return
            }
            let total = self.store.totalLength
            if total > self.store.pageEnd && self.store.pageEnd > 0 {
                let start = max(0, self.store.pageStart)
                let end = total + 500
                await self.requestAgentPageRange(
                    instanceUuid: instanceUuid,
                    cascadeId: cascadeId,
                    subscriberId: subscriberId,
                    start: start,
                    end: end
                )
            }
        }
    }

    private func scheduleStateReconnect(instanceUuid: String, cascadeId: String, seq: Int) {
        guard !isDisposed, seq == agentStreamSeq, !isAuthRequired else { return }
        let delays: [Int] = [1, 2, 5, 10]
        let sec = delays[min(stateRetryAttempt, delays.count - 1)]
        stateRetryAttempt += 1
        stateRetryTask?.cancel()
        stateRetryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(sec))
            guard let self,
                  !self.isDisposed,
                  seq == self.agentStreamSeq,
                  !self.isAuthRequired,
                  self.activeCascadeId == cascadeId else { return }
            self.openAgentStateStream(
                instanceUuid: instanceUuid,
                cascadeId: cascadeId,
                hintStepCount: max(self.totalStepCount, self.findSummaryStepCount(cascadeId))
            )
        }
    }

    private func fallbackFetchTrajectory(instanceUuid: String, cascadeId: String, seq: Int) async {
        do {
            let req = AgentCodec.encodeGetCascadeTrajectoryRequest(cascadeId)
            let resp = try await client.unaryRpc(instanceUuid, AgentRPC.getCascadeTrajectory, req)
            guard !isDisposed, seq == agentStreamSeq else { return }
            var snapshot = AgentCodec.decodeGetCascadeTrajectoryResponse(resp)
            snapshot.conversationId = cascadeId
            hasReceivedStateSnapshot = true
            stateLoadTimedOut = false
            store.applyAgentStateUpdate(snapshot)
            flushStoreToState()
        } catch {
            // 兜底拉取静默忽略，由流式重连继续接管
        }
    }

    func scheduleThrottledFlush(immediate: Bool = false) {
        let nowMs = Int64(ProcessInfo.processInfo.systemUptime * 1000)
        if immediate || (nowMs - lastFlushUptimeMs) >= 80 {
            flushDirty = false
            throttledFlushTask?.cancel()
            throttledFlushTask = nil
            lastFlushUptimeMs = nowMs
            flushStoreToState()
            return
        }
        flushDirty = true
        if let task = throttledFlushTask, !task.isCancelled { return }
        let delayMs = max(20, 80 - Int(nowMs - lastFlushUptimeMs))
        throttledFlushTask = Task { [weak self] in
            defer { self?.throttledFlushTask = nil }
            try? await Task.sleep(for: .milliseconds(delayMs))
            guard let self, !self.isDisposed, self.flushDirty else { return }
            self.flushDirty = false
            self.lastFlushUptimeMs = Int64(ProcessInfo.processInfo.systemUptime * 1000)
            self.flushStoreToState()
        }
    }

    func flushStoreToState() {
        let hadPending = !waitingInteractions.isEmpty
        activeRunStatus = store.runStatus
        totalStepCount = store.totalLength
        pageStartIndex = store.pageStart
        contextWindowUsage = store.contextWindowUsage
        executionStatus = store.executionStatus
        backgroundTasks = store.backgroundTasks
        turns = store.turns

        let serverSteps = store.getOrderedSteps().map { enrichUserStepAttachments($0) }
        if !optimisticUserSteps.isEmpty {
            let serverClientIds = Set(
                serverSteps
                    .filter { $0.kind == .userInput && !$0.clientMessageId.isEmpty }
                    .map(\.clientMessageId)
            )
            let lastServerUserText = serverSteps.last(where: { $0.kind == .userInput })?.userText ?? ""
            let maxServerStepIdx = serverSteps.last?.stepIndex ?? -1

            optimisticUserSteps.removeAll { opt in
                (!opt.clientMessageId.isEmpty && serverClientIds.contains(opt.clientMessageId)) ||
                (opt.stepIndex <= maxServerStepIdx && !opt.userText.isEmpty && opt.userText == lastServerUserText)
            }

            if optimisticUserSteps.isEmpty {
                steps = serverSteps
            } else {
                var merged = serverSteps
                for (i, var opt) in optimisticUserSteps.enumerated() {
                    opt.stepIndex = max(opt.stepIndex, maxServerStepIdx + 1 + i)
                    merged.append(opt)
                }
                steps = merged
            }
        } else {
            steps = serverSteps
        }

        // 刚发出乐观消息时清零上一轮进度，落盘后仅展示当前轮次隔离进度
        if !optimisticUserSteps.isEmpty {
            activeChecklist = []
            activeFocusText = ""
            latestTaskBoundary = nil
        } else {
            activeChecklist = store.getLatestChecklist()
            activeFocusText = store.getLatestFocusText()
            latestTaskBoundary = store.getLatestTaskBoundary()
        }

        let waits = store.getWaitingInteractions()
        waitingInteractions = waits
        if let firstWait = waits.first {
            if !hadPending {
                AgyHaptics.warning()
            }
            appState.updatePendingApproval(pending: true, hint: firstWait.title)
        } else {
            appState.updatePendingApproval(pending: false, hint: "")
        }

        if activeTitle == "加载会话中..." || activeTitle.isEmpty {
            refreshActiveMetadataFromSummaries(summaries)
        } else if !activeCascadeId.isEmpty && totalStepCount > 0 {
            appState.updateLastConversation(
                cascadeId: activeCascadeId,
                title: activeTitle,
                stepCount: totalStepCount,
                workspaceUri: activeWorkspaceUri
            )
        }
        syncModelFromActiveConversation()
    }

    func loadOlderSteps() async {
        guard !isDisposed, !isLoadingOlder else { return }
        let curStart = store.pageStart
        let uuid = selectedInstanceUuid
        let cid = activeCascadeId
        let subId = activeSubscriberId
        guard curStart > 0, !uuid.isEmpty, !cid.isEmpty, !subId.isEmpty else { return }

        isLoadingOlder = true
        let newStart = max(0, curStart - 60)
        let newEnd = max(store.pageEnd, store.totalLength + 200)
        await requestAgentPageRange(
            instanceUuid: uuid,
            cascadeId: cid,
            subscriberId: subId,
            start: newStart,
            end: newEnd
        )
        isLoadingOlder = false
    }

    /// 切换至新对话草稿态（仅重置活跃会话，保留已缓存的会话摘要目录，待用户首条消息时才创建新 cascade）
    func startDraftConversation(workspaceUri: String = "") {
        guard !isDisposed else { return }
        agentStateStream?.cancel()
        agentStateStream = nil
        stateRetryTask?.cancel()
        stateRetryTask = nil
        stateWatchdogTask?.cancel()
        stateWatchdogTask = nil
        tailPageTask?.cancel()
        tailPageTask = nil
        agentStreamSeq += 1

        clearConversationUIState(nextCascadeId: "")
        activeTitle = "新对话"
        activeWorkspaceUri = workspaceUri
        hasReceivedStateSnapshot = true
        store.resetActiveSession("")
    }

    func createNewConversation(workspaceUri: String = "") async -> String {
        guard !isDisposed, !selectedInstanceUuid.isEmpty else { return "" }
        let ws = workspaceUri.isEmpty ? activeWorkspaceUri : workspaceUri
        let wsList = ws.isEmpty ? [] : [ws]
        let preferredEnum = selectedModelSelection?.effectivePlanModel.modelEnum ?? selectedModel?.modelEnum ?? 0
        do {
            let req = AgentCodec.encodeStartCascadeRequest(workspaceUris: wsList, requestedModelEnum: preferredEnum)
            let resp = try await client.unaryRpc(selectedInstanceUuid, AgentRPC.startCascade, req)
            let newId = AgentCodec.decodeStartCascadeResponse(resp)
            if !newId.isEmpty {
                clearConversationUIState(nextCascadeId: newId)
                activeTitle = "新对话"
                activeWorkspaceUri = ws
                store.resetActiveSession(newId)
                appState.updateLastConversation(cascadeId: newId, title: "新对话", stepCount: 0, workspaceUri: ws)
                openAgentStateStream(instanceUuid: selectedInstanceUuid, cascadeId: newId, hintStepCount: 0)
            }
            return newId
        } catch {
            handleRpcError(error, fallbackPrefix: "新建对话失败")
            return ""
        }
    }

    // MARK: - 子智能体独立检视

    func openSubagentInspector(
        childCascadeId: String,
        fallbackTitle: String = "",
        fallbackModelHint: String = ""
    ) {
        let uuid = selectedInstanceUuid
        guard !isDisposed, !childCascadeId.isEmpty, !uuid.isEmpty else { return }

        subagentStateStream?.cancel()
        subagentStateStream = nil
        subagentWatchdogTask?.cancel()
        subagentWatchdogTask = nil
        subagentStreamSeq += 1
        let seq = subagentStreamSeq

        let rawSum = store.findRawSummary(childCascadeId)
        inspectedSubagentId = childCascadeId
        let sumTitle = rawSum?.subagentDisplayName ?? ""
        inspectedSubagentTitle = !sumTitle.isEmpty ? sumTitle : (!fallbackTitle.isEmpty ? fallbackTitle : "子智能体执行详情")
        inspectedSubagentStatus = rawSum?.status ?? CascadeRunStatus.unspecified
        inspectedSubagentTotalSteps = rawSum?.stepCount ?? 0
        inspectedSubagentContextUsage = nil
        inspectedSubagentWaiting = []
        inspectedSubagentSteps = []
        inspectedSubagentModelLabel = resolveSubagentModelBadge(rawSum, observed: nil, fallbackHint: fallbackModelHint)
        isLoadingSubagent = true
        showSubagentSheet = true

        subagentStore.resetActiveSession(childCascadeId)
        let subscriberId = UUID().uuidString
        let hintSteps = rawSum?.stepCount ?? 0
        let startIdx = hintSteps > 60 ? hintSteps - 60 : 0
        let endIdx = hintSteps > 0 ? hintSteps + 300 : 0
        let reqBytes = AgentCodec.encodeStreamAgentStateRequest(
            conversationId: childCascadeId,
            subscriberId: subscriberId,
            startIndex: startIdx,
            endIndexExclusive: endIdx
        )

        var subagentFallbackTriggered = false
        var receivedFrames = 0

        subagentWatchdogTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard let self,
                  !self.isDisposed,
                  seq == self.subagentStreamSeq,
                  receivedFrames == 0,
                  !subagentFallbackTriggered else { return }
            subagentFallbackTriggered = true
            await self.fallbackFetchSubagentTrajectory(instanceUuid: uuid, childCascadeId: childCascadeId, seq: seq)
        }

        subagentStateStream = client.openStreamRpc(
            instanceUuid: uuid,
            rpcPath: AgentRPC.streamAgentState,
            requestBytes: reqBytes,
            callbacks: StreamCallbacks(
                onMessage: { [weak self] protoBytes in
                    guard let self, !self.isDisposed, seq == self.subagentStreamSeq else { return }
                    receivedFrames += 1
                    self.subagentWatchdogTask?.cancel()
                    self.subagentWatchdogTask = nil
                    self.isLoadingSubagent = false
                    if let update = AgentCodec.decodeStreamAgentStateResponse(protoBytes) {
                        self.subagentStore.applyAgentStateUpdate(update)
                        self.flushSubagentStore(rawSum: rawSum, fallbackModelHint: fallbackModelHint)
                    }
                },
                onError: { [weak self] _ in
                    guard let self, !self.isDisposed, seq == self.subagentStreamSeq else { return }
                    self.subagentWatchdogTask?.cancel()
                    self.subagentWatchdogTask = nil
                    self.subagentStateStream = nil
                    self.isLoadingSubagent = false
                    if !subagentFallbackTriggered {
                        subagentFallbackTriggered = true
                        Task { [weak self] in
                            await self?.fallbackFetchSubagentTrajectory(instanceUuid: uuid, childCascadeId: childCascadeId, seq: seq)
                        }
                    }
                },
                onClose: { [weak self] in
                    guard let self, !self.isDisposed, seq == self.subagentStreamSeq else { return }
                    self.subagentWatchdogTask?.cancel()
                    self.subagentWatchdogTask = nil
                    self.subagentStateStream = nil
                    self.isLoadingSubagent = false
                }
            )
        )
    }

    private func fallbackFetchSubagentTrajectory(instanceUuid: String, childCascadeId: String, seq: Int) async {
        defer {
            if !isDisposed && seq == subagentStreamSeq {
                isLoadingSubagent = false
            }
        }
        do {
            let req = AgentCodec.encodeGetCascadeTrajectoryRequest(childCascadeId)
            let resp = try await client.unaryRpc(instanceUuid, AgentRPC.getCascadeTrajectory, req)
            guard !isDisposed, seq == subagentStreamSeq else { return }
            var snapshot = AgentCodec.decodeGetCascadeTrajectoryResponse(resp)
            snapshot.conversationId = childCascadeId
            subagentStore.applyAgentStateUpdate(snapshot)
            flushSubagentStore(rawSum: store.findRawSummary(childCascadeId), fallbackModelHint: "")
        } catch {
            // 静默忽略子智能体轨迹兜底异常
        }
    }

    private func flushSubagentStore(rawSum: ConversationSummary?, fallbackModelHint: String) {
        let liveSum = store.findRawSummary(inspectedSubagentId) ?? rawSum
        let orderedSteps = subagentStore.getOrderedSteps().map { enrichUserStepAttachments($0) }
        inspectedSubagentStatus = subagentStore.runStatus != CascadeRunStatus.unspecified
            ? subagentStore.runStatus
            : (liveSum?.status ?? CascadeRunStatus.unspecified)
        inspectedSubagentTotalSteps = max(subagentStore.totalLength, orderedSteps.count)
        inspectedSubagentContextUsage = subagentStore.contextWindowUsage
        inspectedSubagentWaiting = subagentStore.getWaitingInteractions()
        inspectedSubagentSteps = orderedSteps
        inspectedSubagentModelLabel = resolveSubagentModelBadge(
            liveSum,
            observed: subagentStore.latestObservedModelConfig,
            fallbackHint: fallbackModelHint
        )
    }

    func resolveSubagentModelBadge(
        _ summary: ConversationSummary?,
        observed: ObservedModelConfig?,
        fallbackHint: String = ""
    ) -> String {
        let modelIds: [Int] = [
            observed?.requestedModelEnum ?? 0,
            observed?.planModelEnum ?? 0,
            observed?.executionModelEnum ?? 0,
            observed?.generatorModelEnum ?? 0,
            summary?.subagentSpec?.modelEnum ?? 0
        ]
        for enumId in modelIds where enumId > 0 {
            if let matched = models.first(where: { $0.modelEnum == enumId }) {
                return matched.label
            }
        }
        if let name = observed?.modelName, !name.isEmpty {
            return name
        }
        if !fallbackHint.isEmpty {
            return fallbackHint
        }
        if let opt = summary?.subagentSpec?.modelOption, !opt.isEmpty {
            return opt
        }
        return ""
    }

    func closeSubagentInspector() {
        subagentStateStream?.cancel()
        subagentStateStream = nil
        subagentWatchdogTask?.cancel()
        subagentWatchdogTask = nil
        subagentStreamSeq += 1
        showSubagentSheet = false
    }

    func respondSubagentInteraction(_ interaction: PendingInteractionInfo, allow: Bool) async {
        let uuid = selectedInstanceUuid
        let cid = inspectedSubagentId
        guard !isDisposed, !uuid.isEmpty, !cid.isEmpty else { return }
        do {
            let req = AgentCodec.encodeHandleUserInteractionRequest(
                cascadeId: cid,
                trajectoryId: subagentStore.trajectoryId,
                stepIndex: interaction.stepIndex,
                interaction: interaction,
                allow: allow
            )
            _ = try await client.unaryRpc(uuid, AgentRPC.handleInteraction, req)
            if allow { AgyHaptics.success() } else { AgyHaptics.medium() }
        } catch {
            handleRpcError(error, fallbackPrefix: "子智能体交互提交失败")
        }
    }
}
