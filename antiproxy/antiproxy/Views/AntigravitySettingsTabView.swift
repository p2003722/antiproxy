import Foundation
import SwiftUI

/// Antigravity 远端与客户端全局设置分组（对应官方 Settings 侧边分节 + GitHub 反馈）
enum AntigravitySettingSection: String, CaseIterable, Identifiable, Hashable {
    case general
    case application
    case appearance
    case shortcuts
    case notifications
    case models
    case browser
    case feedback

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "通用"
        case .application: return "应用"
        case .appearance: return "外观"
        case .shortcuts: return "快捷键"
        case .notifications: return "通知"
        case .models: return "模型"
        case .browser: return "浏览器"
        case .feedback: return "向我反馈"
        }
    }

    var iconName: String {
        switch self {
        case .general: return "slider.horizontal.3"
        case .application: return "desktopcomputer"
        case .appearance: return "paintpalette"
        case .shortcuts: return "keyboard"
        case .notifications: return "bell"
        case .models: return "sparkles"
        case .browser: return "globe"
        case .feedback: return "bubble.left.and.text.bubble.right"
        }
    }
}

/// Antigravity 设置 Tab 视图（覆盖通用、应用、外观、快捷键、通知、模型、浏览器规则、Projects 与 GitHub 反馈）
struct AntigravitySettingsTabView: View {
    @Bindable var appState: AppState
    let controller: RemoteWorkspaceController
    let onOpenModelPicker: () -> Void
    let onToggleWorkspaceMode: () -> Void

    @State private var navigationPath = NavigationPath()
    @State private var showAllProjects: Bool = false
    @State private var showArchivedProjects: Bool = false

    private var coreSections: [AntigravitySettingSection] {
        AntigravitySettingSection.allCases.filter { $0 != .feedback }
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            ScrollView {
                VStack(spacing: 18) {
                    coreSectionsCard
                    projectsSectionCard
                    feedbackEntryCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .background(AgyTheme.pageBackground)
            .navigationTitle("设置")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.large)
            #endif
            .toolbar {
                ToolbarItem(placement: .automatic) {
                    Button {
                        AgyHaptics.light()
                        controller.refreshRemoteSettings()
                    } label: {
                        if controller.isLoadingProjects || controller.isSavingRemoteSetting || controller.isSavingProject {
                            AgentLoadingIndicator(size: 16, color: AgyTheme.primaryText)
                                .frame(width: 22, height: 22)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.body.weight(.medium))
                                .foregroundStyle(AgyTheme.primaryText)
                        }
                    }
                    .help("刷新远端设置与项目配置")
                }
            }
            .navigationDestination(for: AntigravitySettingSection.self) { section in
                sectionDetailView(section)
            }
            .navigationDestination(for: String.self) { projectId in
                if let project = controller.projects.first(where: { $0.id == projectId }) {
                    ProjectSettingDetailView(
                        appState: appState,
                        project: project,
                        allProjects: controller.projects,
                        controller: controller,
                        onDeleted: {
                            if !navigationPath.isEmpty {
                                navigationPath.removeLast()
                            }
                        }
                    )
                } else {
                    ContentUnavailableView {
                        Label("未找到该项目", systemImage: "folder.badge.questionmark")
                    } description: {
                        Text("该项目配置可能已在电脑端被移除或归档")
                    }
                    .background(AgyTheme.pageBackground)
                }
            }
            .task(id: controller.selectedInstanceUuid) {
                if !controller.selectedInstanceUuid.isEmpty &&
                    controller.projects.isEmpty &&
                    !controller.isLoadingProjects {
                    await controller.loadProjects()
                }
            }
        }
    }

    // MARK: - 总览分节

    private var coreSectionsCard: some View {
        VStack(spacing: 0) {
            ForEach(Array(coreSections.enumerated()), id: \.element.id) { idx, sec in
                NavigationLink(value: sec) {
                    settingNavigationRow(
                        iconName: sec.iconName,
                        title: sec.title,
                        summary: summaryText(for: sec)
                    )
                }
                .buttonStyle(.plain)

                if idx < coreSections.count - 1 {
                    Divider().overlay(AgyTheme.divider).padding(.leading, 56).padding(.trailing, 16)
                }
            }
        }
        .background(AgyTheme.surfaceGroup, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(AgyTheme.border.opacity(0.45), lineWidth: 0.5)
        }
    }

    private var projectsSectionCard: some View {
        let activeProjects = controller.projects.filter { !$0.archived }
        let archivedProjects = controller.projects.filter { $0.archived }
        let displayedProjects = (showAllProjects || activeProjects.count <= 4)
            ? activeProjects
            : Array(activeProjects.prefix(4))

        return VStack(alignment: .leading, spacing: 8) {
            Text("项目设置（Projects）")
                .font(.caption.weight(.medium))
                .foregroundStyle(AgyTheme.secondaryText)
                .padding(.horizontal, 4)

            VStack(spacing: 0) {
                if controller.isLoadingProjects && controller.projects.isEmpty {
                    HStack(spacing: 10) {
                        AgentLoadingIndicator(size: 16, color: AgyTheme.primaryText)
                        Text("正在同步电脑端项目列表...")
                            .font(.subheadline)
                            .foregroundStyle(AgyTheme.secondaryText)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 16)
                } else if activeProjects.isEmpty && archivedProjects.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(controller.selectedInstanceName.isEmpty ? "请先连接远程主机" : "暂无已同步的项目")
                            .font(.subheadline)
                            .foregroundStyle(AgyTheme.secondaryText)
                        Text("可在右上角点击刷新以拉取电脑端最新工作区项目")
                            .font(.caption)
                            .foregroundStyle(AgyTheme.tertiaryText)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                } else {
                    ForEach(Array(displayedProjects.enumerated()), id: \.element.id) { idx, proj in
                        let folderLabel = extractProjectFolderLabel(proj)
                        NavigationLink(value: proj.id) {
                            settingNavigationRow(
                                iconName: "folder",
                                title: proj.name.isEmpty ? String(proj.id.prefix(12)) : proj.name,
                                summary: folderLabel
                            )
                        }
                        .buttonStyle(.plain)

                        if idx < displayedProjects.count - 1 || activeProjects.count > 4 || !archivedProjects.isEmpty {
                            Divider().overlay(AgyTheme.divider).padding(.leading, 56).padding(.trailing, 16)
                        }
                    }

                    if activeProjects.count > 4 {
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showAllProjects.toggle()
                            }
                        } label: {
                            Text(showAllProjects ? "收起项目列表" : "展开全部项目（共 \(activeProjects.count) 个）")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(AgyTheme.brandAccent)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if !archivedProjects.isEmpty {
                            Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)
                        }
                    }

                    if !archivedProjects.isEmpty {
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showArchivedProjects.toggle()
                            }
                        } label: {
                            HStack {
                                Text(showArchivedProjects ? "隐藏已归档项目（\(archivedProjects.count)）" : "查看已归档项目（\(archivedProjects.count)）")
                                    .font(.footnote)
                                    .foregroundStyle(AgyTheme.secondaryText)
                                Spacer()
                                Image(systemName: showArchivedProjects ? "chevron.down" : "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(AgyTheme.tertiaryText)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if showArchivedProjects {
                            ForEach(archivedProjects) { proj in
                                Divider().overlay(AgyTheme.divider).padding(.leading, 56).padding(.trailing, 16)
                                NavigationLink(value: proj.id) {
                                    settingNavigationRow(
                                        iconName: "archivebox",
                                        title: proj.name.isEmpty ? String(proj.id.prefix(12)) : proj.name,
                                        summary: "已归档"
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .background(AgyTheme.surfaceGroup, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(AgyTheme.border.opacity(0.45), lineWidth: 0.5)
            }
        }
    }

    private var feedbackEntryCard: some View {
        NavigationLink(value: AntigravitySettingSection.feedback) {
            settingNavigationRow(
                iconName: AntigravitySettingSection.feedback.iconName,
                title: AntigravitySettingSection.feedback.title,
                summary: "GitHub Issues"
            )
            .background(AgyTheme.surfaceGroup, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(AgyTheme.border.opacity(0.45), lineWidth: 0.5)
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func sectionDetailView(_ section: AntigravitySettingSection) -> some View {
        switch section {
        case .general:
            GeneralSettingDetailView(controller: controller)
        case .application:
            ApplicationSettingDetailView(
                appState: appState,
                controller: controller,
                onToggleWorkspaceMode: onToggleWorkspaceMode
            )
        case .appearance:
            AppearanceSettingDetailView(appState: appState, controller: controller)
        case .shortcuts:
            ShortcutsSettingDetailView(appState: appState)
        case .notifications:
            NotificationsSettingDetailView(controller: controller)
        case .models:
            ModelsSettingDetailView(
                appState: appState,
                controller: controller,
                onOpenModelPicker: onOpenModelPicker
            )
        case .browser:
            BrowserSettingDetailView(controller: controller)
        case .feedback:
            FeedbackSettingDetailView(appState: appState, controller: controller)
        }
    }

    private func summaryText(for sec: AntigravitySettingSection) -> String {
        let s = controller.remoteUserSettings
        switch sec {
        case .general:
            return s.queuedMessageDeliveryStrategy == 1 ? "立即发送" : "排队等待"
        case .application:
            return appState.useNativeWorkspace ? "原生工作台" : "网页工作台"
        case .appearance:
            return appState.appColorScheme.rawValue
        case .shortcuts:
            return appState.autoSendOnVoiceRelease ? "语音直发" : "语音暂存"
        case .notifications:
            return s.enableNotifications ? "通知已开" : "已静音"
        case .models:
            if let badge = controller.selectedModelSelection?.compactBadge, !badge.isEmpty {
                return badge
            }
            return appState.activeModelName.isEmpty ? "默认" : appState.activeModelName
        case .browser:
            switch s.browserJsExecutionPolicy {
            case 1: return "禁用"
            case 3: return "自动决策"
            case 4: return "始终允许"
            default: return "请求审批"
            }
        case .feedback:
            return ""
        }
    }

    private func extractProjectFolderLabel(_ proj: RemoteProjectInfo) -> String {
        guard let first = proj.folderUris.first?.trimmingCharacters(in: CharacterSet(charactersIn: "/\\ \t\n")),
              !first.isEmpty else {
            return ""
        }
        let parts = first.split(whereSeparator: { $0 == "/" || $0 == "\\" })
        return parts.last.map(String.init) ?? ""
    }

    private func settingNavigationRow(iconName: String, title: String, summary: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: iconName)
                .font(.footnote.weight(.medium))
                .foregroundStyle(AgyTheme.primaryText)
                .frame(width: 28, height: 28)
                .background(AgyTheme.glassInnerControl, in: RoundedRectangle(cornerRadius: 7.5, style: .continuous))

            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(AgyTheme.primaryText)
                .lineLimit(1)

            Spacer(minLength: 8)

            if !summary.isEmpty {
                Text(summary)
                    .font(.caption)
                    .foregroundStyle(AgyTheme.tertiaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(AgyTheme.tertiaryText)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .contentShape(Rectangle())
    }
}

// MARK: - 共享分节卡片样式助手

private func settingsSectionGroup<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 8) {
        Text(title)
            .font(.caption.weight(.medium))
            .foregroundStyle(AgyTheme.secondaryText)
            .padding(.horizontal, 4)

        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AgyTheme.surfaceGroup, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(AgyTheme.border.opacity(0.45), lineWidth: 0.5)
            }
    }
}

private func settingsIntSegmentedRow(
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
                set: { val in
                    if val != selectedKey {
                        AgyHaptics.light()
                        onSelect(val)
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

private func settingsBoolRow(
    title: String,
    subtitle: String? = nil,
    checked: Bool,
    onToggle: @escaping (Bool) -> Void
) -> some View {
    Toggle(
        isOn: Binding(
            get: { checked },
            set: { val in
                AgyHaptics.light()
                onToggle(val)
            }
        )
    ) {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(AgyTheme.primaryText)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(AgyTheme.tertiaryText)
            }
        }
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 12)
}

private func settingsInfoRow(title: String, value: String) -> some View {
    HStack(spacing: 12) {
        Text(title)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(AgyTheme.primaryText)
            .frame(maxWidth: .infinity, alignment: .leading)

        Text(value)
            .font(.footnote)
            .foregroundStyle(AgyTheme.secondaryText)
            .lineLimit(1)
            .truncationMode(.middle)
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 14)
}

private func patchRemoteSetting(
    controller: RemoteWorkspaceController,
    fields: [Int: Data?],
    optimistic: @escaping @Sendable (RemoteUserSettings) -> RemoteUserSettings
) {
    Task {
        await controller.updateRemoteUserSetting(fieldPatches: fields, optimistic: optimistic)
    }
}

// MARK: - 1. 通用设置详情页

private struct GeneralSettingDetailView: View {
    let controller: RemoteWorkspaceController
    @State private var setupScriptDraft: String

    init(controller: RemoteWorkspaceController) {
        self.controller = controller
        _setupScriptDraft = State(initialValue: controller.remoteUserSettings.shellSetupScript)
    }

    var body: some View {
        let s = controller.remoteUserSettings

        ScrollView {
            VStack(spacing: 18) {
                settingsSectionGroup(title: "对话输入行为") {
                    settingsIntSegmentedRow(
                        label: "运行期间新消息投递策略",
                        options: [(2, "排队等待"), (1, "立即发送")],
                        selectedKey: s.queuedMessageDeliveryStrategy == 1 ? 1 : 2
                    ) { v in
                        patchRemoteSetting(controller: controller, fields: [34: AgentCodec.encodeProtoInt32Field(34, v)]) {
                            var copy = $0; copy.queuedMessageDeliveryStrategy = v; return copy
                        }
                    }
                }

                settingsSectionGroup(title: "执行权限与安全") {
                    VStack(spacing: 0) {
                        settingsIntSegmentedRow(
                            label: "终端命令自动执行",
                            options: [(1, "关闭"), (2, "自动决策"), (3, "始终自动"), (4, "沙盒自动")],
                            selectedKey: [2, 3, 4].contains(s.autoExecutionPolicy) ? s.autoExecutionPolicy : 1
                        ) { v in
                            patchRemoteSetting(controller: controller, fields: [1: AgentCodec.encodeProtoInt32Field(1, v)]) {
                                var copy = $0; copy.autoExecutionPolicy = v; return copy
                            }
                        }

                        Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)

                        settingsBoolRow(
                            title: "启用终端沙盒隔离",
                            subtitle: "限制命令在沙盒内执行以提升主机安全性",
                            checked: s.enableTerminalSandbox
                        ) { checked in
                            patchRemoteSetting(controller: controller, fields: [9: AgentCodec.encodeProtoBoolField(9, checked)]) {
                                var copy = $0; copy.enableTerminalSandbox = checked; return copy
                            }
                        }

                        Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)

                        settingsBoolRow(
                            title: "允许访问工作区外文件",
                            checked: s.allowNonWorkspaceFiles
                        ) { checked in
                            patchRemoteSetting(controller: controller, fields: [3: AgentCodec.encodeProtoBoolField(3, checked)]) {
                                var copy = $0; copy.allowNonWorkspaceFiles = checked; return copy
                            }
                        }

                        Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)

                        settingsBoolRow(
                            title: "允许读取 .gitignore 忽略文件",
                            checked: s.allowGitignoreFiles
                        ) { checked in
                            patchRemoteSetting(
                                controller: controller,
                                fields: [
                                    8: AgentCodec.encodeProtoBoolField(8, checked),
                                    19: AgentCodec.encodeProtoBoolField(19, checked)
                                ]
                            ) {
                                var copy = $0; copy.allowGitignoreFiles = checked; return copy
                            }
                        }

                        Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)

                        settingsBoolRow(
                            title: "启用跨会话记忆（Native Memory）",
                            checked: s.nativeMemoryEnabled
                        ) { checked in
                            patchRemoteSetting(controller: controller, fields: [70: AgentCodec.encodeProtoBoolField(70, checked)]) {
                                var copy = $0; copy.nativeMemoryEnabled = checked; return copy
                            }
                        }
                    }
                }

                settingsSectionGroup(title: "终端环境") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("命令初始化脚本（Shell Setup Script）")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(AgyTheme.primaryText)

                        TextField("例如：export PATH=\"/opt/homebrew/bin:$PATH\"", text: $setupScriptDraft, axis: .vertical)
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

                        if setupScriptDraft != s.shellSetupScript {
                            HStack {
                                Spacer()
                                Button {
                                    let target = setupScriptDraft
                                    patchRemoteSetting(controller: controller, fields: [39: AgentCodec.encodeProtoStringField(39, target)]) {
                                        var copy = $0; copy.shellSetupScript = target; return copy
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
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .background(AgyTheme.pageBackground)
        .navigationTitle("通用")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onChange(of: s.shellSetupScript) { _, newValue in
            setupScriptDraft = newValue
        }
    }
}

// MARK: - 2. 应用设置详情页

private struct ApplicationSettingDetailView: View {
    let appState: AppState
    let controller: RemoteWorkspaceController
    let onToggleWorkspaceMode: () -> Void

    var body: some View {
        let s = controller.remoteUserSettings
        let hostName = !s.remoteControlHostname.isEmpty
            ? s.remoteControlHostname
            : (controller.selectedInstanceName.isEmpty ? "未连接" : controller.selectedInstanceName)

        ScrollView {
            VStack(spacing: 18) {
                settingsSectionGroup(title: "远程控制主机信息") {
                    VStack(spacing: 0) {
                        settingsInfoRow(
                            title: "远程控制服务",
                            value: (s.remoteControlEnabled || controller.selectedInstanceOnline) ? "已启用" : "未开启"
                        )
                        Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)
                        settingsInfoRow(title: "主设备名称", value: hostName)

                        if !s.cliRemoteControlHostname.isEmpty {
                            Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)
                            settingsInfoRow(title: "CLI 托管节点", value: s.cliRemoteControlHostname)
                        }

                        Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)
                        Text("注：远程控制开关与宿主设备名需在电脑端 Antigravity 中修改。")
                            .font(.caption)
                            .foregroundStyle(AgyTheme.tertiaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                    }
                }

                settingsSectionGroup(title: "客户端模式与版本") {
                    VStack(spacing: 0) {
                        settingsBoolRow(
                            title: "使用原生极速工作台",
                            subtitle: "关闭后可随时切回官方 Web 工作台视图",
                            checked: appState.useNativeWorkspace
                        ) { desired in
                            if desired != appState.useNativeWorkspace {
                                onToggleWorkspaceMode()
                            }
                        }

                        Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)
                        settingsInfoRow(title: "客户端版本", value: AppConstants.versionDisplay)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .background(AgyTheme.pageBackground)
        .navigationTitle("应用")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

// MARK: - 3. 外观设置详情页

private struct AppearanceSettingDetailView: View {
    @Bindable var appState: AppState
    let controller: RemoteWorkspaceController

    var body: some View {
        let s = controller.remoteUserSettings

        ScrollView {
            VStack(spacing: 18) {
                settingsSectionGroup(title: "主题外观") {
                    VStack(spacing: 0) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("外观模式（与电脑端双向实时同步）")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(AgyTheme.primaryText)

                            Picker(
                                "外观模式",
                                selection: Binding(
                                    get: { appState.appColorScheme },
                                    set: { scheme in
                                        AgyHaptics.light()
                                        appState.appColorScheme = scheme
                                        if controller.hasLoadedRemoteSettings {
                                            let protoTheme = scheme.protoThemeMode
                                            patchRemoteSetting(
                                                controller: controller,
                                                fields: [20: AgentCodec.encodeProtoInt32Field(20, protoTheme)]
                                            ) {
                                                var copy = $0; copy.themeMode = protoTheme; return copy
                                            }
                                        }
                                    }
                                )
                            ) {
                                ForEach(AppColorScheme.allCases) { scheme in
                                    Text(scheme.rawValue).tag(scheme)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)

                        settingsIntSegmentedRow(
                            label: "文字对比度",
                            options: [(1, "默认"), (2, "高对比度")],
                            selectedKey: s.contrastLevel == 2 ? 2 : 1
                        ) { v in
                            patchRemoteSetting(controller: controller, fields: [59: AgentCodec.encodeProtoInt32Field(59, v)]) {
                                var copy = $0; copy.contrastLevel = v; return copy
                            }
                        }
                    }
                }

                settingsSectionGroup(title: "对话与布局") {
                    VStack(spacing: 0) {
                        settingsBoolRow(
                            title: "详细展示工具与思考步骤",
                            subtitle: "对应官方 Verbose Conversation Steps 偏好",
                            checked: s.verboseConversationSteps
                        ) { checked in
                            patchRemoteSetting(controller: controller, fields: [54: AgentCodec.encodeProtoBoolField(54, checked)]) {
                                var copy = $0; copy.verboseConversationSteps = checked; return copy
                            }
                        }

                        Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)

                        settingsBoolRow(
                            title: "显示上下文与配额指示器",
                            checked: s.contextUsageIndicatorEnabled
                        ) { checked in
                            patchRemoteSetting(controller: controller, fields: [57: AgentCodec.encodeProtoBoolField(57, checked)]) {
                                var copy = $0; copy.contextUsageIndicatorEnabled = checked; return copy
                            }
                        }

                        Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)

                        settingsIntSegmentedRow(
                            label: "桌面端对话区域宽度",
                            options: [(2, "窄"), (1, "默认"), (3, "宽"), (4, "铺满")],
                            selectedKey: (1...4).contains(s.conversationWidth) ? s.conversationWidth : 1
                        ) { v in
                            patchRemoteSetting(controller: controller, fields: [31: AgentCodec.encodeProtoInt32Field(31, v)]) {
                                var copy = $0; copy.conversationWidth = v; return copy
                            }
                        }

                        Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)

                        settingsIntSegmentedRow(
                            label: "Markdown 产物展示宽度",
                            options: [(1, "默认"), (2, "宽"), (3, "铺满")],
                            selectedKey: (1...3).contains(s.artifactWidth) ? s.artifactWidth : 1
                        ) { v in
                            patchRemoteSetting(controller: controller, fields: [58: AgentCodec.encodeProtoInt32Field(58, v)]) {
                                var copy = $0; copy.artifactWidth = v; return copy
                            }
                        }

                        Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)

                        settingsIntSegmentedRow(
                            label: "桌面端终端面板位置",
                            options: [(1, "侧边栏"), (2, "底部面板")],
                            selectedKey: s.terminalPlacement == 2 ? 2 : 1
                        ) { v in
                            patchRemoteSetting(controller: controller, fields: [48: AgentCodec.encodeProtoInt32Field(48, v)]) {
                                var copy = $0; copy.terminalPlacement = v; return copy
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .background(AgyTheme.pageBackground)
        .navigationTitle("外观")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

// MARK: - 4. 快捷键设置详情页

private struct ShortcutsSettingDetailView: View {
    @Bindable var appState: AppState

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                settingsSectionGroup(title: "移动端快捷操作") {
                    VStack(spacing: 0) {
                        settingsBoolRow(
                            title: "松开语音后直接发送指令",
                            subtitle: "关闭则先暂存语音卡片，方便补充文字",
                            checked: appState.autoSendOnVoiceRelease
                        ) { checked in
                            appState.autoSendOnVoiceRelease = checked
                        }

                        Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)

                        settingsBoolRow(
                            title: "网页模式启用底部悬浮输入栏",
                            checked: appState.useNativeInputBar
                        ) { checked in
                            appState.useNativeInputBar = checked
                        }
                    }
                }

                settingsSectionGroup(title: "常用快捷键速查（桌面端）") {
                    VStack(spacing: 0) {
                        settingsInfoRow(title: "快速发送消息", value: "Enter / Cmd+Enter")
                        Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)
                        settingsInfoRow(title: "新建会话任务", value: "Cmd/Ctrl + N")
                        Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)
                        settingsInfoRow(title: "打开模型选择菜单", value: "Cmd/Ctrl + M")
                        Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)
                        settingsInfoRow(title: "停止当前生成", value: "Esc")
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .background(AgyTheme.pageBackground)
        .navigationTitle("快捷键")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

// MARK: - 5. 通知设置详情页

private struct NotificationsSettingDetailView: View {
    let controller: RemoteWorkspaceController
    @State private var sliderVolume: Double

    init(controller: RemoteWorkspaceController) {
        self.controller = controller
        _sliderVolume = State(initialValue: Double(controller.remoteUserSettings.agentSoundVolume))
    }

    var body: some View {
        let s = controller.remoteUserSettings

        ScrollView {
            VStack(spacing: 18) {
                settingsSectionGroup(title: "智能体提醒") {
                    VStack(spacing: 0) {
                        settingsBoolRow(
                            title: "任务完成与审批弹窗通知",
                            checked: s.enableNotifications
                        ) { checked in
                            patchRemoteSetting(controller: controller, fields: [37: AgentCodec.encodeProtoBoolField(37, checked)]) {
                                var copy = $0; copy.enableNotifications = checked; return copy
                            }
                        }

                        Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)

                        settingsBoolRow(
                            title: "播放提示音",
                            checked: s.enableSounds
                        ) { checked in
                            patchRemoteSetting(controller: controller, fields: [40: AgentCodec.encodeProtoBoolField(40, checked)]) {
                                var copy = $0; copy.enableSounds = checked; return copy
                            }
                        }

                        if s.enableSounds {
                            Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)

                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("提示音量")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(AgyTheme.primaryText)
                                    Spacer()
                                    Text("\(Int(sliderVolume.rounded()))%")
                                        .font(.system(.footnote, design: .monospaced).weight(.semibold))
                                        .foregroundStyle(AgyTheme.secondaryText)
                                }

                                Slider(value: $sliderVolume, in: 0...100, step: 1) {
                                    Text("提示音量")
                                } onEditingChanged: { editing in
                                    if !editing {
                                        let finalInt = min(100, max(0, Int(sliderVolume.rounded())))
                                        patchRemoteSetting(
                                            controller: controller,
                                            fields: [49: AgentCodec.encodeProtoInt32Field(49, finalInt)]
                                        ) {
                                            var copy = $0; copy.agentSoundVolume = finalInt; return copy
                                        }
                                    }
                                }
                                .tint(AgyTheme.brandAccent)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .background(AgyTheme.pageBackground)
        .navigationTitle("通知")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onChange(of: s.agentSoundVolume) { _, newValue in
            sliderVolume = Double(newValue)
        }
    }
}

// MARK: - 6. 模型设置详情页

private struct ModelsSettingDetailView: View {
    let appState: AppState
    let controller: RemoteWorkspaceController
    let onOpenModelPicker: () -> Void

    private var activeModelLabel: String {
        if let badge = controller.selectedModelSelection?.compactBadge, !badge.isEmpty {
            return badge
        }
        return appState.activeModelName.isEmpty ? "选择模型" : appState.activeModelName
    }

    var body: some View {
        let s = controller.remoteUserSettings

        ScrollView {
            VStack(spacing: 18) {
                settingsSectionGroup(title: "模型路由与额度选项") {
                    VStack(spacing: 0) {
                        Button {
                            onOpenModelPicker()
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("当前对话模型")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(AgyTheme.primaryText)
                                    Text(activeModelLabel)
                                        .font(.caption)
                                        .foregroundStyle(AgyTheme.brandAccent)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(AgyTheme.tertiaryText)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)

                        settingsBoolRow(
                            title: "启用 AI Credits 超额计费调用",
                            subtitle: "常规配额耗尽后使用账户 AI Credits 继续调用",
                            checked: s.useAiCredits
                        ) { checked in
                            patchRemoteSetting(controller: controller, fields: [29: AgentCodec.encodeProtoBoolField(29, checked)]) {
                                var copy = $0; copy.useAiCredits = checked; return copy
                            }
                        }

                        Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)

                        settingsBoolRow(
                            title: "引导式模型自动选择（Guided）",
                            checked: s.guidedModelSelection
                        ) { checked in
                            patchRemoteSetting(controller: controller, fields: [67: AgentCodec.encodeProtoBoolField(67, checked)]) {
                                var copy = $0; copy.guidedModelSelection = checked; return copy
                            }
                        }
                    }
                }

                if !controller.quotaGroups.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("当前账户模型额度详情")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(AgyTheme.secondaryText)
                            .padding(.horizontal, 4)

                        ForEach(controller.quotaGroups) { grp in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(grp.displayName.isEmpty ? "模型额度" : grp.displayName)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(AgyTheme.primaryText)

                                ForEach(grp.buckets.filter { !$0.disabled }) { b in
                                    let pctText: String = {
                                        if let frac = b.remainingFraction {
                                            return "\(Int((min(max(frac, 0), 1) * 100).rounded()))%"
                                        }
                                        return "\(b.remainingAmount ?? 0)"
                                    }()
                                    HStack {
                                        Text(b.displayName.isEmpty ? b.bucketId : b.displayName)
                                            .font(.footnote)
                                            .foregroundStyle(AgyTheme.secondaryText)
                                        Spacer()
                                        Text(pctText)
                                            .font(.system(.footnote, design: .monospaced).weight(.semibold))
                                            .foregroundStyle(AgyTheme.primaryText)
                                    }
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(AgyTheme.surfaceGroup, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .background(AgyTheme.pageBackground)
        .navigationTitle("模型")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

// MARK: - 7. 浏览器与规则详情页

private struct BrowserSettingDetailView: View {
    let controller: RemoteWorkspaceController

    var body: some View {
        let s = controller.remoteUserSettings

        ScrollView {
            VStack(spacing: 18) {
                settingsSectionGroup(title: "内置浏览器与子智能体策略") {
                    VStack(spacing: 0) {
                        settingsIntSegmentedRow(
                            label: "页面 JavaScript 执行策略",
                            options: [(1, "禁用"), (2, "请求审批"), (3, "自动决策"), (4, "始终允许")],
                            selectedKey: [1, 3, 4].contains(s.browserJsExecutionPolicy) ? s.browserJsExecutionPolicy : 2
                        ) { v in
                            patchRemoteSetting(controller: controller, fields: [23: AgentCodec.encodeProtoInt32Field(23, v)]) {
                                var copy = $0; copy.browserJsExecutionPolicy = v; return copy
                            }
                        }

                        Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)

                        settingsIntSegmentedRow(
                            label: "智能体联网访问策略",
                            options: [(3, "禁用"), (2, "请求确认"), (1, "允许")],
                            selectedKey: [1, 3].contains(s.internetAccessPolicy) ? s.internetAccessPolicy : 2
                        ) { v in
                            patchRemoteSetting(controller: controller, fields: [18: AgentCodec.encodeProtoInt32Field(18, v)]) {
                                var copy = $0; copy.internetAccessPolicy = v; return copy
                            }
                        }

                        Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)

                        settingsBoolRow(
                            title: "终端沙盒允许访问网络",
                            checked: s.sandboxAllowNetwork
                        ) { checked in
                            patchRemoteSetting(controller: controller, fields: [14: AgentCodec.encodeProtoBoolField(14, checked)]) {
                                var copy = $0; copy.sandboxAllowNetwork = checked; return copy
                            }
                        }
                    }
                }

                SiteRulesEditorView(
                    title: "站点访问与操作规则（Browser actuation rules）",
                    subtitle: "同步电脑端 read_url / execute_url 允许、询问或拒绝域名列表",
                    grants: s.globalPermissionGrants,
                    onUpdateGrants: { nextGrants in
                        patchRemoteSetting(
                            controller: controller,
                            fields: [11: AgentCodec.encodePermissionGrantsField(fieldNumber: 11, grants: nextGrants)]
                        ) {
                            var copy = $0; copy.globalPermissionGrants = nextGrants; return copy
                        }
                    }
                )
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .background(AgyTheme.pageBackground)
        .navigationTitle("浏览器")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

// MARK: - 8. 向我反馈详情页

private struct FeedbackSettingDetailView: View {
    let appState: AppState
    let controller: RemoteWorkspaceController

    @Environment(\.openURL) private var openURL
    @State private var category: String = "Bug 反馈"
    @State private var issueTitle: String = ""
    @State private var feedbackBody: String = ""

    private let repoURLString = "https://github.com/p2003722/antiproxy"
    private let newIssueURLString = "https://github.com/p2003722/antiproxy/issues/new"
    private let categories = ["Bug 反馈", "功能建议", "体验优化"]

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                settingsSectionGroup(title: "前往 GitHub 提交 Issue") {
                    VStack(spacing: 0) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("遇到任何交互缺陷、同步异常或改进想法，欢迎直接通过 GitHub Issues 向作者反馈。")
                                .font(.footnote)
                                .foregroundStyle(AgyTheme.secondaryText)
                                .lineSpacing(3)

                            Picker("反馈类别", selection: $category) {
                                ForEach(categories, id: \.self) { tag in
                                    Text(tag).tag(tag)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()

                            TextField("Issue 标题（选填，例如：设置同步异常）", text: $issueTitle)
                                .textFieldStyle(.plain)
                                .font(.subheadline)
                                .foregroundStyle(AgyTheme.primaryText)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(AgyTheme.pillBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                            TextField("请描述遇到的问题现象、复现步骤或优化建议...", text: $feedbackBody, axis: .vertical)
                                .textFieldStyle(.plain)
                                .font(.subheadline)
                                .foregroundStyle(AgyTheme.primaryText)
                                .lineLimit(4...8)
                                .padding(12)
                                .background(AgyTheme.pillBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                            Button {
                                submitGitHubIssue()
                            } label: {
                                Label("前往 GitHub 提 Issue", systemImage: "arrow.up.right.square")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(AgyTheme.brandAccent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(SubtleScaleButtonStyle())
                        }
                        .padding(14)

                        Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)

                        Button {
                            let content = "\(formattedIssueTitle)\n\n\(buildSanitizedBody())"
                            AgyClipboard.copy(content)
                            appState.showToast("已复制脱敏诊断信息到剪贴板")
                        } label: {
                            HStack {
                                Text("复制脱敏诊断信息")
                                    .font(.subheadline)
                                    .foregroundStyle(AgyTheme.primaryText)
                                Spacer()
                                Text("手动粘贴用")
                                    .font(.caption)
                                    .foregroundStyle(AgyTheme.tertiaryText)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)

                        Button {
                            if let url = URL(string: repoURLString) {
                                openExternalURL(url, fallbackCopyText: repoURLString)
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Text("打开开源仓库主页")
                                    .font(.subheadline)
                                    .foregroundStyle(AgyTheme.brandAccent)
                                Spacer()
                                Text("p2003722/antiproxy")
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(AgyTheme.tertiaryText)
                                Image(systemName: "arrow.up.right.square")
                                    .font(.caption)
                                    .foregroundStyle(AgyTheme.brandAccent)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .background(AgyTheme.pageBackground)
        .navigationTitle("向我反馈")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private var formattedIssueTitle: String {
        let trimmedTitle = issueTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        #if os(macOS)
        let defaultSubject = "macOS 客户端反馈"
        #else
        let defaultSubject = "iOS 客户端反馈"
        #endif
        return "[\(category)] \(trimmedTitle.isEmpty ? defaultSubject : trimmedTitle)"
    }

    private func buildSanitizedBody() -> String {
        let bodyContent = feedbackBody.trimmingCharacters(in: .whitespacesAndNewlines)
        let summaryBody = bodyContent.isEmpty ? "（请补充具体现象、复现步骤或期望效果）" : bodyContent
        #if os(macOS)
        let platformName = "macOS"
        #else
        let platformName = "iOS"
        #endif
        let osVersion = ProcessInfo.processInfo.operatingSystemVersionString
        let workspaceMode = appState.useNativeWorkspace ? "原生极速模式" : "网页工作台"
        let hostState = controller.selectedInstanceOnline ? "在线" : "离线"

        return """
        ## 问题描述 / 建议内容
        \(summaryBody)

        ## 客户端运行环境（已自动脱敏）
        - 客户端版本：\(AppConstants.versionDisplay)
        - 系统与平台：\(platformName) \(osVersion)
        - 工作台模式：\(workspaceMode)
        - 外观主题：\(appState.appColorScheme.rawValue)
        - 远程主机连接：\(hostState)
        """
    }

    private func submitGitHubIssue() {
        let titleText = formattedIssueTitle
        let bodyText = buildSanitizedBody()
        var components = URLComponents(string: newIssueURLString)
        components?.queryItems = [
            URLQueryItem(name: "title", value: titleText),
            URLQueryItem(name: "body", value: bodyText)
        ]
        guard let url = components?.url else {
            AgyClipboard.copy("\(titleText)\n\n\(bodyText)")
            appState.showToast("已复制反馈内容到剪贴板")
            return
        }
        openExternalURL(url, fallbackCopyText: "\(titleText)\n\n\(bodyText)")
    }

    private func openExternalURL(_ url: URL, fallbackCopyText: String) {
        openURL(url) { accepted in
            if !accepted {
                Task { @MainActor in
                    AgyClipboard.copy(fallbackCopyText)
                    appState.showToast("未检测到可用浏览器，已复制内容到剪贴板")
                }
            }
        }
    }
}
