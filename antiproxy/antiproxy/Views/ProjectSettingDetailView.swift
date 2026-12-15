import SwiftUI

/// 单个远端项目配置详情页（支持重命名判重、权限策略覆盖、项目站点规则、初始化脚本、归档与删除）
struct ProjectSettingDetailView: View {
    let appState: AppState
    let project: RemoteProjectInfo
    let allProjects: [RemoteProjectInfo]
    let controller: RemoteWorkspaceController
    let onDeleted: () -> Void

    @State private var nameDraft: String
    @State private var scriptDraft: String
    @State private var showDeleteConfirm: Bool = false

    init(
        appState: AppState,
        project: RemoteProjectInfo,
        allProjects: [RemoteProjectInfo],
        controller: RemoteWorkspaceController,
        onDeleted: @escaping () -> Void
    ) {
        self.appState = appState
        self.project = project
        self.allProjects = allProjects
        self.controller = controller
        self.onDeleted = onDeleted
        _nameDraft = State(initialValue: project.name)
        _scriptDraft = State(initialValue: project.settings.shellSetupScript)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                projectNameSection
                permissionsSection
                SiteRulesEditorView(
                    title: "项目站点规则（Project URL rules）",
                    subtitle: "仅对当前项目生效的网页读取与脚本执行域名权限",
                    grants: project.permissionGrants,
                    onUpdateGrants: { nextGrants in
                        Task {
                            await controller.updateProject(
                                projectId: project.id,
                                updatedGrants: nextGrants,
                                optimistic: {
                                    var copy = $0
                                    copy.permissionGrants = nextGrants
                                    return copy
                                }
                            )
                        }
                    }
                )
                setupScriptSection
                folderUrisSection
                lifecycleSection
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .background(AgyTheme.pageBackground)
        .navigationTitle(project.name.isEmpty ? "项目设置" : project.name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onChange(of: project.id) { _, _ in
            nameDraft = project.name
            scriptDraft = project.settings.shellSetupScript
        }
        .onChange(of: project.name) { _, newName in
            nameDraft = newName
        }
        .onChange(of: project.settings.shellSetupScript) { _, newScript in
            scriptDraft = newScript
        }
        .alert("删除项目「\(project.name.isEmpty ? project.id : project.name)」？", isPresented: $showDeleteConfirm) {
            Button("确认删除", role: .destructive) {
                Task {
                    if await controller.deleteProject(project.id) {
                        onDeleted()
                    }
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("仅从电脑端移除该项目配置索引，不会删除磁盘上的本地源码文件。")
        }
    }

    // MARK: - 1. 项目名称

    private var projectNameSection: some View {
        let trimmed = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)

        return sectionCard(title: "项目名称") {
            VStack(alignment: .leading, spacing: 10) {
                TextField("项目名称", text: $nameDraft)
                    .textFieldStyle(.plain)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(AgyTheme.primaryText)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(AgyTheme.pillBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                if !trimmed.isEmpty && trimmed != project.name {
                    HStack {
                        Spacer()
                        Button {
                            saveProjectName(trimmed)
                        } label: {
                            Text("保存名称")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(AgyTheme.brandAccent, in: Capsule())
                        }
                        .buttonStyle(SubtleScaleButtonStyle())
                    }
                }
            }
            .padding(14)
        }
    }

    // MARK: - 2. 项目权限覆盖

    private var permissionsSection: some View {
        let ps = project.settings

        return sectionCard(title: "项目权限覆盖（Permissions）") {
            VStack(spacing: 0) {
                intSegmentedRow(
                    label: "安全预设",
                    options: [(0, "默认/全局"), (2, "请求审批"), (6, "自动"), (3, "Turbo")],
                    selectedKey: [2, 3, 6].contains(ps.permissionPreset) ? ps.permissionPreset : 0
                ) { v in
                    patchProjectSettings(field: 8, value: AgentCodec.encodeProtoInt32Field(8, v)) {
                        $0.permissionPreset = v
                    }
                }

                Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)

                intSegmentedRow(
                    label: "终端命令自动执行",
                    options: [(0, "跟随全局"), (1, "关闭"), (2, "自动决策"), (3, "始终自动")],
                    selectedKey: [1, 2, 3].contains(ps.autoExecutionPolicy) ? ps.autoExecutionPolicy : 0
                ) { v in
                    patchProjectSettings(field: 4, value: AgentCodec.encodeProtoInt32Field(4, v)) {
                        $0.autoExecutionPolicy = v
                    }
                }

                Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)

                intSegmentedRow(
                    label: "工作区外文件访问",
                    options: [(0, "跟随全局"), (1, "允许"), (2, "询问"), (3, "禁用")],
                    selectedKey: [1, 2, 3].contains(ps.fileAccessPolicy) ? ps.fileAccessPolicy : 0
                ) { v in
                    patchProjectSettings(field: 1, value: AgentCodec.encodeProtoInt32Field(1, v)) {
                        $0.fileAccessPolicy = v
                    }
                }

                Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)

                intSegmentedRow(
                    label: "联网访问策略",
                    options: [(0, "跟随全局"), (1, "允许"), (2, "询问"), (3, "禁用")],
                    selectedKey: [1, 2, 3].contains(ps.internetPolicy) ? ps.internetPolicy : 0
                ) { v in
                    patchProjectSettings(field: 2, value: AgentCodec.encodeProtoInt32Field(2, v)) {
                        $0.internetPolicy = v
                    }
                }

                Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)

                Toggle(
                    isOn: Binding(
                        get: { ps.sandboxMode == true },
                        set: { checked in
                            patchProjectSettings(field: 3, value: AgentCodec.encodeProtoBoolField(3, checked)) {
                                $0.sandboxMode = checked
                            }
                        }
                    )
                ) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("启用项目终端沙盒隔离")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(AgyTheme.primaryText)
                        Text("覆写当前项目命令执行的沙盒限制")
                            .font(.caption)
                            .foregroundStyle(AgyTheme.tertiaryText)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
    }

    // MARK: - 3. 项目初始化脚本

    private var setupScriptSection: some View {
        sectionCard(title: "项目初始化脚本") {
            VStack(alignment: .leading, spacing: 10) {
                TextField("留空则继承全局脚本", text: $scriptDraft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(AgyTheme.primaryText)
                    .lineLimit(3...8)
                    .autocorrectionDisabled()
                    #if !os(macOS)
                    .textInputAutocapitalization(.never)
                    #endif
                    .padding(12)
                    .background(AgyTheme.pillBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                if scriptDraft != project.settings.shellSetupScript {
                    HStack {
                        Spacer()
                        Button {
                            let targetScript = scriptDraft
                            patchProjectSettings(field: 7, value: AgentCodec.encodeProtoStringField(7, targetScript)) {
                                $0.shellSetupScript = targetScript
                            }
                        } label: {
                            Text("保存脚本")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(AgyTheme.brandAccent, in: Capsule())
                        }
                        .buttonStyle(SubtleScaleButtonStyle())
                    }
                }
            }
            .padding(14)
        }
    }

    // MARK: - 4. 关联工作区目录

    private var folderUrisSection: some View {
        sectionCard(title: "关联工作区目录（Folders）") {
            if project.folderUris.isEmpty {
                Text("暂无关联工作区路径")
                    .font(.footnote)
                    .foregroundStyle(AgyTheme.tertiaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(project.folderUris.enumerated()), id: \.offset) { idx, uri in
                        HStack(spacing: 10) {
                            Image(systemName: "folder")
                                .font(.subheadline)
                                .foregroundStyle(AgyTheme.secondaryText)
                            Text(uri)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(AgyTheme.primaryText)
                                .lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        if idx < project.folderUris.count - 1 {
                            Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 5. 归档与删除

    private var lifecycleSection: some View {
        sectionCard(title: "项目状态管理") {
            VStack(spacing: 0) {
                Button {
                    let targetArchived = !project.archived
                    Task {
                        await controller.updateProject(
                            projectId: project.id,
                            topLevelPatches: [13: AgentCodec.encodeProtoBoolField(13, targetArchived)],
                            optimistic: {
                                var copy = $0
                                copy.archived = targetArchived
                                return copy
                            }
                        )
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: project.archived ? "tray.and.arrow.up" : "archivebox")
                            .font(.subheadline)
                            .foregroundStyle(AgyTheme.primaryText)
                        Text(project.archived ? "取消归档项目" : "归档此项目")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(AgyTheme.primaryText)
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)

                Button {
                    showDeleteConfirm = true
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "trash")
                            .font(.subheadline)
                            .foregroundStyle(AgyTheme.statusRed)
                        Text("删除项目配置")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(AgyTheme.statusRed)
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Helpers

    private func saveProjectName(_ trimmed: String) {
        let duplicate = allProjects.contains {
            $0.id != project.id && $0.name.caseInsensitiveCompare(trimmed) == .orderedSame
        }
        if duplicate {
            appState.showToast("当前主机已存在同名项目")
            return
        }
        Task {
            await controller.updateProject(
                projectId: project.id,
                topLevelPatches: [2: AgentCodec.encodeProtoStringField(2, trimmed)],
                rename: true,
                optimistic: {
                    var copy = $0
                    copy.name = trimmed
                    return copy
                }
            )
        }
    }

    private func patchProjectSettings(
        field: Int,
        value: Data,
        mutate: @escaping (inout ProjectSettingsInfo) -> Void
    ) {
        Task {
            await controller.updateProject(
                projectId: project.id,
                settingsPatches: [field: value],
                optimistic: {
                    var copy = $0
                    mutate(&copy.settings)
                    return copy
                }
            )
        }
    }

    private func sectionCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(AgyTheme.secondaryText)
                .padding(.horizontal, 4)

            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AgyTheme.surfaceGroup, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private func intSegmentedRow(
        label: String,
        options: [(Int, String)],
        selectedKey: Int,
        onSelect: @escaping (Int) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(AgyTheme.primaryText)

            Picker(
                label,
                selection: Binding(
                    get: { selectedKey },
                    set: { newVal in
                        if newVal != selectedKey {
                            AgyHaptics.light()
                            onSelect(newVal)
                        }
                    }
                )
            ) {
                ForEach(options, id: \.0) { opt in
                    Text(opt.1).tag(opt.0)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}
