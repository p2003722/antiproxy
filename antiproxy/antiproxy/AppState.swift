import Foundation
import SwiftUI
import Observation

/// 全局外观模式（同时控制原生应用、远端设置同步与内嵌网页的浅色 / 暗色 / 跟随系统）
nonisolated enum AppColorScheme: String, Codable, CaseIterable, Identifiable, Sendable {
    case system = "跟随系统"
    case light = "浅色"
    case dark = "暗色"

    var id: String { rawValue }

    var swiftUIScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var webSchemeValue: String {
        switch self {
        case .system: return "system"
        case .light: return "light"
        case .dark: return "dark"
        }
    }

    /// 对应远端 RemoteUserSettings.themeMode 字段值（1=暗色，2=浅色，3=跟随系统）
    var protoThemeMode: Int {
        switch self {
        case .dark: return 1
        case .light: return 2
        case .system: return 3
        }
    }

    static func fromProtoThemeMode(_ mode: Int) -> AppColorScheme {
        switch mode {
        case 1: return .dark
        case 2: return .light
        default: return .system
        }
    }
}

/// 隧道连接运行状态
nonisolated enum TunnelStatus: Equatable, Sendable {
    case idle
    case connecting
    case connected(latencyMs: Int?)
    case failed(String)

    var statusLabel: String {
        switch self {
        case .idle:
            return "系统直连"
        case .connecting:
            return "握手中..."
        case .connected(let ms):
            if let ms {
                return "隧道已通 · \(ms)ms"
            }
            return "隧道已通"
        case .failed(let reason):
            return "代理异常：\(reason)"
        }
    }

    var compactLabel: String {
        switch self {
        case .idle:
            return "直连"
        case .connecting:
            return "连接中"
        case .connected(let ms):
            return ms.map { "\($0)ms" } ?? "已连通"
        case .failed:
            return "连接异常"
        }
    }

    var isHealthy: Bool {
        switch self {
        case .idle, .connected:
            return true
        case .connecting, .failed:
            return false
        }
    }
}

/// 应用全局可观察状态（负责持久化代理配置、自动捕获的远程设备记忆库、原生工作台记忆上下文与引导状态）
@MainActor
@Observable
final class AppState {
    private static let excludedModelNames: Set<String> = ["High", "Medium", "Low", "Turbo", "Fast"]

    var proxyConfig: ProxyConfig {
        didSet { Self.saveCodable(proxyConfig, forKey: StorageKeys.proxyConfig) }
    }

    /// 已拉取缓存的订阅节点池（供随时一键测速优选与故障自动转移）
    var cachedNodes: [ProxyConfig] {
        didSet { Self.saveCodable(cachedNodes, forKey: StorageKeys.cachedNodes) }
    }

    /// 最近一次批量测速各节点的真实端到端延迟（毫秒）
    var nodeLatencies: [ProxyConfig: Int] = [:]
    var hasCompletedLatencyTest: Bool = false

    var activeURLString: String {
        didSet { UserDefaults.standard.set(activeURLString, forKey: StorageKeys.activeURL) }
    }

    /// 缓存的订阅链接
    var subscriptionURL: String {
        didSet { UserDefaults.standard.set(subscriptionURL, forKey: StorageKeys.subscriptionURL) }
    }

    /// 自动捕获并持久记忆的用户远程设备列表
    var rememberedDevices: [RememberedDevice] {
        didSet { Self.saveCodable(rememberedDevices, forKey: StorageKeys.rememberedDevices) }
    }

    /// 是否已完成首次启动新手引导
    var hasCompletedOnboarding: Bool {
        didSet { UserDefaults.standard.set(hasCompletedOnboarding, forKey: StorageKeys.hasCompletedOnboarding) }
    }

    /// 控制引导弹窗展示（首次启动自动打开，也可从设置页随时重看）
    var showOnboardingSheet: Bool = false

    /// 是否启用原生工作台（默认开启；关闭后切回 WebView 兜底）
    var useNativeWorkspace: Bool {
        didSet { UserDefaults.standard.set(useNativeWorkspace, forKey: StorageKeys.useNativeWorkspace) }
    }

    /// 是否在网页模式下启用底部 SwiftUI 原生悬浮输入岛
    var useNativeInputBar: Bool {
        didSet { UserDefaults.standard.set(useNativeInputBar, forKey: StorageKeys.useNativeInputBar) }
    }

    /// 松开语音按钮后是否立即自动发送
    var autoSendOnVoiceRelease: Bool {
        didSet { UserDefaults.standard.set(autoSendOnVoiceRelease, forKey: StorageKeys.autoSendOnVoiceRelease) }
    }

    /// 语音识别引擎偏好
    var voiceRecognitionEngine: VoiceRecognitionEngine {
        didSet { UserDefaults.standard.set(voiceRecognitionEngine.rawValue, forKey: StorageKeys.voiceRecognitionEngine) }
    }

    /// 是否已提示过长按语音使用说明
    var hasPromptedVoiceHint: Bool {
        didSet { UserDefaults.standard.set(hasPromptedVoiceHint, forKey: StorageKeys.hasPromptedVoiceHint) }
    }

    /// 全局外观模式（同步控制应用本身、远端设置与网页端主题）
    var appColorScheme: AppColorScheme {
        didSet { UserDefaults.standard.set(appColorScheme.rawValue, forKey: StorageKeys.appColorScheme) }
    }

    /// 原生工作台 Fast-Path 记忆的最近主机与会话上下文
    var lastInstanceUuid: String {
        didSet { UserDefaults.standard.set(lastInstanceUuid, forKey: StorageKeys.lastInstanceUuid) }
    }

    var lastInstanceName: String {
        didSet { UserDefaults.standard.set(lastInstanceName, forKey: StorageKeys.lastInstanceName) }
    }

    var lastCascadeId: String {
        didSet { UserDefaults.standard.set(lastCascadeId, forKey: StorageKeys.lastCascadeId) }
    }

    var lastCascadeTitle: String {
        didSet { UserDefaults.standard.set(lastCascadeTitle, forKey: StorageKeys.lastCascadeTitle) }
    }

    var lastCascadeStepCount: Int {
        didSet { UserDefaults.standard.set(lastCascadeStepCount, forKey: StorageKeys.lastCascadeStepCount) }
    }

    var lastWorkspaceUri: String {
        didSet { UserDefaults.standard.set(lastWorkspaceUri, forKey: StorageKeys.lastWorkspaceUri) }
    }

    var tunnelStatus: TunnelStatus = .idle
    var pageProgress: Double = 0.0
    var isPageLoading: Bool = false
    var pageLoadError: String?
    var isOnAuthPage: Bool = false
    /// 网页中是否实际存在可用的对话输入框
    var hasDetectedRemoteInput: Bool = false
    /// 当前网页输入框中已添加的待发送图片/文件附件
    var pendingAttachments: [RemoteAttachment] = []
    /// 当前选中的模型标签/徽标
    var activeModelName: String = ""
    /// 从网页模型选择菜单或远端同步读取出的可选模型列表
    var availableModels: [String] = []
    var hasPendingApproval: Bool = false
    var pendingApprovalHint: String = ""
    var toastMessage: String?

    private var toastDismissTask: Task<Void, Never>?

    /// 当前 URL 对应的已记忆设备（若正处于某台远程设备中）
    var currentActiveDevice: RememberedDevice? {
        guard let slug = Self.extractDeviceSlug(from: activeURLString) else { return nil }
        return rememberedDevices.first { $0.deviceSlug == slug }
    }

    init() {
        let defaults = UserDefaults.standard
        let loadedDevices = (Self.loadCodable([RememberedDevice].self, forKey: StorageKeys.rememberedDevices) ?? [])
            .filter { !Self.excludedModelNames.contains($0.displayName) }
        self.rememberedDevices = loadedDevices

        let loadedProxy = Self.loadCodable(ProxyConfig.self, forKey: StorageKeys.proxyConfig) ?? ProxyConfig()
        let cleanedProxy = Self.sanitizeLoadedNode(loadedProxy)
        self.proxyConfig = cleanedProxy
        if cleanedProxy.name != loadedProxy.name {
            Self.saveCodable(cleanedProxy, forKey: StorageKeys.proxyConfig)
        }

        let rawCachedNodes = Self.loadCodable([ProxyConfig].self, forKey: StorageKeys.cachedNodes) ?? []
        var cachedChanged = false
        let cleanedCachedNodes = rawCachedNodes.map { node -> ProxyConfig in
            let cleaned = Self.sanitizeLoadedNode(node)
            if cleaned.name != node.name { cachedChanged = true }
            return cleaned
        }
        self.cachedNodes = cleanedCachedNodes
        if cachedChanged {
            Self.saveCodable(cleanedCachedNodes, forKey: StorageKeys.cachedNodes)
        }

        if let savedURL = defaults.string(forKey: StorageKeys.activeURL), !savedURL.isEmpty {
            self.activeURLString = savedURL
        } else if let latestDevice = loadedDevices.first {
            self.activeURLString = latestDevice.lastURLString
        } else {
            self.activeURLString = AppConstants.officialPortalURL
        }

        self.subscriptionURL = defaults.string(forKey: StorageKeys.subscriptionURL) ?? ""

        let completed = defaults.bool(forKey: StorageKeys.hasCompletedOnboarding)
        self.hasCompletedOnboarding = completed
        self.showOnboardingSheet = !completed

        if defaults.object(forKey: StorageKeys.useNativeWorkspace) == nil {
            self.useNativeWorkspace = true
        } else {
            self.useNativeWorkspace = defaults.bool(forKey: StorageKeys.useNativeWorkspace)
        }

        if defaults.object(forKey: StorageKeys.useNativeInputBar) == nil {
            self.useNativeInputBar = true
        } else {
            self.useNativeInputBar = defaults.bool(forKey: StorageKeys.useNativeInputBar)
        }

        if defaults.object(forKey: StorageKeys.autoSendOnVoiceRelease) == nil {
            self.autoSendOnVoiceRelease = true
        } else {
            self.autoSendOnVoiceRelease = defaults.bool(forKey: StorageKeys.autoSendOnVoiceRelease)
        }

        self.voiceRecognitionEngine = VoiceRecognitionEngine.fromId(
            defaults.string(forKey: StorageKeys.voiceRecognitionEngine)
        )
        self.hasPromptedVoiceHint = defaults.bool(forKey: StorageKeys.hasPromptedVoiceHint)

        if let rawScheme = defaults.string(forKey: StorageKeys.appColorScheme),
           let parsedScheme = AppColorScheme(rawValue: rawScheme) {
            self.appColorScheme = parsedScheme
        } else {
            self.appColorScheme = .system
        }

        self.lastInstanceUuid = defaults.string(forKey: StorageKeys.lastInstanceUuid) ?? ""
        self.lastInstanceName = defaults.string(forKey: StorageKeys.lastInstanceName) ?? ""
        self.lastCascadeId = defaults.string(forKey: StorageKeys.lastCascadeId) ?? ""
        self.lastCascadeTitle = defaults.string(forKey: StorageKeys.lastCascadeTitle) ?? ""
        self.lastCascadeStepCount = defaults.integer(forKey: StorageKeys.lastCascadeStepCount)
        self.lastWorkspaceUri = defaults.string(forKey: StorageKeys.lastWorkspaceUri) ?? ""
    }

    func completeOnboarding() {
        hasCompletedOnboarding = true
        showOnboardingSheet = false
    }

    func updateLastInstance(uuid: String, name: String) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if uuid == lastInstanceUuid && (cleanName.isEmpty || cleanName == lastInstanceName) {
            return
        }
        lastInstanceUuid = uuid
        if !cleanName.isEmpty {
            lastInstanceName = cleanName
        }
    }

    func updateLastConversation(cascadeId: String, title: String, stepCount: Int, workspaceUri: String) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanWs = workspaceUri.trimmingCharacters(in: .whitespacesAndNewlines)
        let nextTitle = (!cleanTitle.isEmpty && cleanTitle != "加载会话中...") ? cleanTitle : lastCascadeTitle
        let nextCount = stepCount > 0 ? stepCount : (cascadeId != lastCascadeId ? 0 : lastCascadeStepCount)
        let nextWs = !cleanWs.isEmpty ? cleanWs : (cascadeId != lastCascadeId ? "" : lastWorkspaceUri)

        if cascadeId == lastCascadeId &&
            nextTitle == lastCascadeTitle &&
            nextCount == lastCascadeStepCount &&
            nextWs == lastWorkspaceUri {
            return
        }
        lastCascadeId = cascadeId
        lastCascadeTitle = nextTitle
        lastCascadeStepCount = nextCount
        lastWorkspaceUri = nextWs
    }

    func updatePendingApproval(pending: Bool, hint: String) {
        hasPendingApproval = pending
        pendingApprovalHint = hint
    }

    func recordNativeInstance(uuid: String, name: String) {
        guard !uuid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let portalURL = "\(AppConstants.officialPortalURL)/r/\(uuid)"
        recordDetectedDevice(urlString: portalURL, hostNameHint: name)
    }

    func isEffectiveDarkTheme(systemColorScheme: ColorScheme) -> Bool {
        switch appColorScheme {
        case .dark: return true
        case .light: return false
        case .system: return systemColorScheme == .dark
        }
    }

    /// 自动捕获远程主机路由与机器名称并写入记忆库
    func recordDetectedDevice(urlString: String, hostNameHint: String? = nil, projectHint: String? = nil) {
        guard let slug = Self.extractDeviceSlug(from: urlString) else { return }

        let cleanedHost = hostNameHint?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let cleanedProject = projectHint?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        if let idx = rememberedDevices.firstIndex(where: { $0.deviceSlug == slug }) {
            var existing = rememberedDevices[idx]
            existing.lastURLString = urlString
            existing.lastVisitedAt = .now
            if !cleanedHost.isEmpty &&
                !Self.excludedModelNames.contains(cleanedHost) &&
                (existing.displayName.hasPrefix("远程主机 ") || existing.displayName.hasPrefix("工作台-") || existing.displayName == slug) {
                existing.displayName = cleanedHost
            }
            if !cleanedProject.isEmpty {
                existing.lastProjectName = cleanedProject
            }
            rememberedDevices.remove(at: idx)
            rememberedDevices.insert(existing, at: 0)
        } else {
            let shortCode = String(slug.prefix(8))
            let initialName = (!cleanedHost.isEmpty && !Self.excludedModelNames.contains(cleanedHost))
                ? cleanedHost
                : "工作台-\(String(slug.prefix(6)))"
            let newDevice = RememberedDevice(
                deviceSlug: slug,
                displayName: initialName,
                lastProjectName: cleanedProject,
                lastURLString: urlString,
                lastVisitedAt: .now
            )
            rememberedDevices.insert(newDevice, at: 0)
            if initialName == "工作台-\(String(slug.prefix(6)))" {
                showToast("已自动记忆设备：远程主机 \(shortCode)")
            } else {
                showToast("已自动记忆设备：\(initialName)")
            }
        }
    }

    func renameDevice(slug: String, newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let idx = rememberedDevices.firstIndex(where: { $0.deviceSlug == slug }) else { return }
        rememberedDevices[idx].displayName = trimmed
    }

    func removeDevice(slug: String) {
        rememberedDevices.removeAll { $0.deviceSlug == slug }
    }

    /// 从 https://antigravity.google.com/r/<device-slug>... 中提取设备唯一路由标识
    static func extractDeviceSlug(from urlString: String) -> String? {
        guard let url = URL(string: urlString),
              let host = url.host()?.lowercased(),
              host.contains("antigravity.google") else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard parts.count >= 2, parts[0] == "r" else { return nil }
        let slug = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
        return slug.isEmpty ? nil : slug
    }

    func showToast(_ text: String) {
        toastMessage = text
        toastDismissTask?.cancel()
        toastDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.4))
            guard !Task.isCancelled, let self else { return }
            if self.toastMessage == text {
                self.toastMessage = nil
            }
        }
    }

    private static func sanitizeLoadedNode(_ config: ProxyConfig) -> ProxyConfig {
        let cleanedName = ProxyURLParser.decodeNodeNameEscapes(config.name)
        guard cleanedName != config.name else { return config }
        var updated = config
        updated.name = cleanedName
        return updated
    }

    private static func saveCodable<T: Encodable>(_ value: T, forKey key: String) {
        if let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private static func loadCodable<T: Decodable>(_ type: T.Type, forKey key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
