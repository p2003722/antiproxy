import Foundation

// MARK: - Jetbox 远端设置同步、主题双向同步与项目管理

extension RemoteWorkspaceController {
    func refreshRemoteSettings() {
        guard !selectedInstanceUuid.isEmpty else { return }
        stateConfigRetryAttempt = 0
        openJetboxStateStream(instanceUuid: selectedInstanceUuid)
        let uuid = selectedInstanceUuid
        projectsTask?.cancel()
        projectsTask = Task { [weak self] in
            await self?.loadProjects(instanceUuid: uuid, force: true)
        }
    }

    func loadProjects(instanceUuid: String? = nil, force: Bool = false) async {
        let targetUuid = instanceUuid ?? selectedInstanceUuid
        guard !isDisposed, !targetUuid.isEmpty else { return }
        if !force && lastLoadedProjectsInstance == targetUuid && !projects.isEmpty {
            return
        }
        isLoadingProjects = true
        defer { isLoadingProjects = false }

        do {
            let decodedList: AgentCodec.ListProjectsDecoded? = await {
                do {
                    let listBytes = try await client.unaryRpc(targetUuid, AgentRPC.listProjects, AgentCodec.encodeListProjectsRequest())
                    return AgentCodec.decodeListProjectsResponse(listBytes)
                } catch {
                    return nil
                }
            }()

            guard !isDisposed, targetUuid == selectedInstanceUuid else { return }

            let loaded: [RemoteProjectInfo]
            if let decodedList, !decodedList.inlineProjects.isEmpty {
                loaded = decodedList.inlineProjects
            } else {
                var mergedIds: [String] = []
                var seenIds = Set<String>()
                for pid in decodedList?.projectIds ?? [] where !pid.isEmpty && seenIds.insert(pid).inserted {
                    mergedIds.append(pid)
                }
                for sum in summaries where !sum.projectId.isEmpty && seenIds.insert(sum.projectId).inserted {
                    mergedIds.append(sum.projectId)
                }

                let readBytes = try await client.unaryRpc(
                    targetUuid,
                    AgentRPC.readProjects,
                    AgentCodec.encodeReadProjectsRequest(ids: mergedIds)
                )
                let parsed = AgentCodec.decodeReadProjectsResponse(readBytes)
                if parsed.isEmpty && !mergedIds.isEmpty {
                    let allBytes = try await client.unaryRpc(
                        targetUuid,
                        AgentRPC.readProjects,
                        AgentCodec.encodeReadProjectsRequest(ids: [])
                    )
                    loaded = AgentCodec.decodeReadProjectsResponse(allBytes)
                } else {
                    loaded = parsed
                }
            }

            guard !isDisposed, targetUuid == selectedInstanceUuid else { return }
            projects = sortProjects(loaded)
            lastLoadedProjectsInstance = targetUuid
        } catch {
            // 静默忽略非致命项目拉取异常
        }
    }

    private func sortProjects(_ list: [RemoteProjectInfo]) -> [RemoteProjectInfo] {
        list.sorted { lhs, rhs in
            if lhs.archived != rhs.archived { return !lhs.archived && rhs.archived }
            if lhs.updatedAtSec != rhs.updatedAtSec { return lhs.updatedAtSec > rhs.updatedAtSec }
            return lhs.name.lowercased() < rhs.name.lowercased()
        }
    }

    @discardableResult
    func updateProject(
        projectId: String,
        topLevelPatches: [Int: Data?] = [:],
        settingsPatches: [Int: Data?] = [:],
        updatedGrants: PermissionGrantsInfo? = nil,
        rename: Bool = false,
        optimistic: (RemoteProjectInfo) -> RemoteProjectInfo
    ) async -> Bool {
        let uuid = selectedInstanceUuid
        guard !isDisposed, !uuid.isEmpty,
              let current = projects.first(where: { $0.id == projectId }) else {
            return false
        }
        let prevProjects = projects
        projects = prevProjects.map { $0.id == projectId ? optimistic($0) : $0 }
        isSavingProject = true
        defer { isSavingProject = false }

        do {
            let patchedBytes = AgentCodec.buildPatchedProjectBytes(
                project: current,
                topLevelPatches: topLevelPatches,
                settingsPatches: settingsPatches,
                updatedGrants: updatedGrants
            )
            let req = AgentCodec.encodeUpdateProjectRequest(
                project: current,
                topLevelPatches: topLevelPatches,
                settingsPatches: settingsPatches,
                updatedGrants: updatedGrants,
                rename: rename
            )
            _ = try await client.unaryRpc(uuid, AgentRPC.updateProject, req)
            let refreshed = AgentCodec.decodeProjectBytes(patchedBytes)
            projects = sortProjects(projects.map { $0.id == projectId ? refreshed : $0 })
            return true
        } catch {
            projects = prevProjects
            handleRpcError(error, fallbackPrefix: "保存项目配置失败")
            return false
        }
    }

    @discardableResult
    func deleteProject(_ projectId: String) async -> Bool {
        let uuid = selectedInstanceUuid
        guard !isDisposed, !uuid.isEmpty, !projectId.isEmpty else { return false }
        isSavingProject = true
        defer { isSavingProject = false }

        do {
            _ = try await client.unaryRpc(uuid, AgentRPC.deleteProject, AgentCodec.encodeDeleteProjectRequest(projectId))
            projects.removeAll { $0.id == projectId }
            appState.showToast("已删除项目")
            return true
        } catch {
            handleRpcError(error, fallbackPrefix: "删除项目失败")
            return false
        }
    }

    func openJetboxStateStream(instanceUuid: String) {
        stateConfigStream?.cancel()
        stateConfigStream = nil
        stateConfigRetryTask?.cancel()
        stateConfigRetryTask = nil

        stateConfigSeq += 1
        let seq = stateConfigSeq
        let reqBytes = AgentCodec.encodeJetboxSubscribeToStateRequest()

        stateConfigStream = client.openStreamRpc(
            instanceUuid: instanceUuid,
            rpcPath: AgentRPC.subscribeState,
            requestBytes: reqBytes,
            callbacks: StreamCallbacks(
                onMessage: { [weak self] protoBytes in
                    guard let self, !self.isDisposed, seq == self.stateConfigSeq else { return }
                    self.stateConfigRetryAttempt = 0
                    let snapshot = AgentCodec.decodeJetboxSubscribeToStateResponse(protoBytes)
                    self.latestJetboxStateSnapshot = snapshot
                    self.remoteUserSettings = snapshot.userSettings
                    self.hasLoadedRemoteSettings = true

                    let remoteTheme = snapshot.userSettings.themeMode
                    if (1...3).contains(remoteTheme) && remoteTheme != self.lastSyncedRemoteThemeMode {
                        self.lastSyncedRemoteThemeMode = remoteTheme
                        let mappedScheme = AppColorScheme.fromProtoThemeMode(remoteTheme)
                        if self.appState.appColorScheme != mappedScheme {
                            self.appState.appColorScheme = mappedScheme
                        }
                    }
                },
                onError: { [weak self] err in
                    guard let self, !self.isDisposed, seq == self.stateConfigSeq else { return }
                    self.stateConfigStream = nil
                    if err.authRequired {
                        self.enterAuthRequired()
                        return
                    }
                    self.scheduleJetboxStateReconnect(instanceUuid: instanceUuid, seq: seq)
                },
                onClose: { [weak self] in
                    guard let self, !self.isDisposed, seq == self.stateConfigSeq else { return }
                    self.stateConfigStream = nil
                    self.scheduleJetboxStateReconnect(instanceUuid: instanceUuid, seq: seq)
                }
            )
        )
    }

    private func scheduleJetboxStateReconnect(instanceUuid: String, seq: Int) {
        guard !isDisposed, seq == stateConfigSeq, !isAuthRequired else { return }
        let delays: [Int] = [2, 5, 10, 20]
        let sec = delays[min(stateConfigRetryAttempt, delays.count - 1)]
        stateConfigRetryAttempt += 1
        stateConfigRetryTask?.cancel()
        stateConfigRetryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(sec))
            guard let self,
                  !self.isDisposed,
                  seq == self.stateConfigSeq,
                  !self.isAuthRequired,
                  instanceUuid == self.selectedInstanceUuid else { return }
            self.openJetboxStateStream(instanceUuid: instanceUuid)
        }
    }

    @discardableResult
    func updateRemoteUserSetting(
        fieldPatches: [Int: Data?],
        optimistic: (RemoteUserSettings) -> RemoteUserSettings
    ) async -> Bool {
        let uuid = selectedInstanceUuid
        guard !isDisposed, !uuid.isEmpty, let snapshot = latestJetboxStateSnapshot else {
            appState.showToast("正在同步远程配置，请稍后重试")
            return false
        }

        let prevSettings = remoteUserSettings
        let nextSettings = optimistic(prevSettings)
        remoteUserSettings = nextSettings
        isSavingRemoteSetting = true
        defer { isSavingRemoteSetting = false }

        do {
            let patchedSettingsBytes = patchProtoFields(snapshot.rawUserSettingsBytes, fieldPatches: fieldPatches)
            let wrapperW = ProtoWriter()
            wrapperW.writeMessage(2, patchedSettingsBytes, writeIfEmpty: true)
            let patchedUserConfigBytes = patchProtoFields(snapshot.rawUserConfigBytes, fieldPatches: [2: wrapperW.toData()])

            var updatedSnapshot = snapshot
            updatedSnapshot.rawUserConfigBytes = patchedUserConfigBytes
            updatedSnapshot.rawUserSettingsBytes = patchedSettingsBytes
            updatedSnapshot.userSettings = nextSettings

            let req = AgentCodec.encodeJetboxWriteUserSettingsRequest(snapshot: snapshot, settingsFieldPatches: fieldPatches)
            _ = try await client.unaryRpc(uuid, AgentRPC.jetboxWriteState, req)
            latestJetboxStateSnapshot = updatedSnapshot
            if (1...3).contains(nextSettings.themeMode) {
                lastSyncedRemoteThemeMode = nextSettings.themeMode
            }
            return true
        } catch {
            remoteUserSettings = prevSettings
            handleRpcError(error, fallbackPrefix: "保存远端设置失败")
            return false
        }
    }

    /// 本地外观主题切换时同步到远端用户设置（若已加载远端配置）
    func syncLocalColorSchemeToRemote(_ scheme: AppColorScheme) {
        guard hasLoadedRemoteSettings, latestJetboxStateSnapshot != nil else { return }
        let targetMode = scheme.protoThemeMode
        guard remoteUserSettings.themeMode != targetMode else { return }
        Task { [weak self] in
            _ = await self?.updateRemoteUserSetting(
                fieldPatches: [20: AgentCodec.encodeProtoInt32Field(20, targetMode)],
                optimistic: { s in
                    var copy = s
                    copy.themeMode = targetMode
                    return copy
                }
            )
        }
    }
}
