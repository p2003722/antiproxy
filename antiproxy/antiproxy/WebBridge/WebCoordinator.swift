import Foundation
import SwiftUI
import WebKit
import Network
import Security
import Observation

/// 线程安全代理配置快照盒（供后台网络传输层在非 MainActor 上安全读取最新代理）
private nonisolated final class ProxySnapshotBox: @unchecked Sendable {
    private let lock = NSLock()
    private var snapshot: (config: ProxyConfiguration?, generation: Int) = (nil, 0)

    func get() -> (config: ProxyConfiguration?, generation: Int) {
        lock.lock()
        defer { lock.unlock() }
        return snapshot
    }

    func set(_ config: ProxyConfiguration?, generation: Int) {
        lock.lock()
        snapshot = (config, generation)
        lock.unlock()
    }
}

/// 负责管理 WKWebView 实例、应用内免 VPN 代理绑定以及与原生 SwiftUI 的双向指令通信
@MainActor
@Observable
final class WebCoordinator: NSObject {
    weak var appState: AppState?
    private(set) weak var webView: WKWebView?
    private let localProxyServer = LocalProxyServer()
    private var progressObservation: NSKeyValueObservation?
    private var loadingObservation: NSKeyValueObservation?
    private var urlObservation: NSKeyValueObservation?
    private(set) var currentProxyConfiguration: ProxyConfiguration?
    private(set) var proxyGeneration: Int = 0
    private nonisolated let proxySnapshotBox = ProxySnapshotBox()

    /// 跨线程安全读取当前本地代理配置与代际版本号（用于 Boq HTTP 客户端检测变更）
    nonisolated func currentProxySnapshot() -> (config: ProxyConfiguration?, generation: Int) {
        proxySnapshotBox.get()
    }

    private func setProxySnapshot(_ config: ProxyConfiguration?) {
        currentProxyConfiguration = config
        proxyGeneration += 1
        proxySnapshotBox.set(config, generation: proxyGeneration)
    }
    /// 当 WebView 尚未完成 makeView 挂载时暂存待加载 URL，挂载完成瞬间立即补发请求
    private var pendingURLString: String?
    /// 记录最近一次跨 Frame 消息注入是否已被任意子 Frame 确认命中
    private var lastInjectHitConfirmed: Bool = false
    /// 记录各个 Frame 当前是否探测到可用输入框（只要有任意 Frame 存在即展示底部输入岛）
    private var framesWithComposer: Set<String> = []
    private var currentPageURL: String = ""
    private var waitingForAuthCompletion: Bool = false
    private var hasEnteredAuthPageSinceLogin: Bool = false
    private var latencyProbeTask: Task<Void, Never>?

    var onProxyReady: (() -> Void)?
    var onAuthPageCompleted: (() -> Void)?
    var onRequestNativeAttachments: (() -> Void)?

    /// 标准 Safari 标识（按平台区分移动端与桌面端，确保 Google 登录与远程工作台最佳显示比例）
    static var standardSafariUA: String {
        AppConstants.platformSafariUA
    }

    func attach(webView: WKWebView, appState: AppState, initialURLOverride: String? = nil) {
        self.webView = webView
        self.appState = appState

        progressObservation = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] _, change in
            guard let progress = change.newValue else { return }
            Task { @MainActor [weak self] in
                self?.appState?.pageProgress = progress
            }
        }

        loadingObservation = webView.observe(\.isLoading, options: [.new]) { [weak self] _, change in
            guard let loading = change.newValue else { return }
            Task { @MainActor [weak self] in
                self?.appState?.isPageLoading = loading
            }
        }

        urlObservation = webView.observe(\.url, options: [.initial, .new]) { [weak self] _, change in
            let currentURL = change.newValue ?? nil
            let fullURLString = currentURL?.absoluteString ?? ""
            Task { @MainActor [weak self] in
                guard let self else { return }
                if !fullURLString.isEmpty && fullURLString != "about:blank" {
                    self.currentPageURL = fullURLString
                    self.updateURLRelatedState(fullURLString)
                }
            }
        }

        // 登录覆层或显式覆盖 URL 时优先加载覆盖目标，否则保持既有状态
        if let override = initialURLOverride, !override.isEmpty {
            if currentProxyConfiguration != nil || appState.proxyConfig.protocolType == .direct {
                loadURL(override)
            } else {
                let cfg = appState.proxyConfig
                Task { @MainActor [weak self] in
                    await self?.applyProxyAndLoad(config: cfg, urlString: override)
                }
            }
            return
        }

        // 若 .task 在视图创建前已请求了代理和 URL，在此补发加载；否则直接启动初始代理与页面加载
        if let pending = pendingURLString {
            pendingURLString = nil
            loadURL(pending)
        } else if webView.url == nil {
            if currentProxyConfiguration != nil || appState.proxyConfig.protocolType == .direct {
                loadURL(appState.activeURLString)
            } else {
                let cfg = appState.proxyConfig
                let target = appState.activeURLString
                Task { @MainActor [weak self] in
                    await self?.applyProxyAndLoad(config: cfg, urlString: target)
                }
            }
        }
    }

    func detachWebView(_ wv: WKWebView? = nil) {
        if let wv, self.webView !== wv { return }
        progressObservation?.invalidate()
        loadingObservation?.invalidate()
        urlObservation?.invalidate()
        progressObservation = nil
        loadingObservation = nil
        urlObservation = nil
        self.webView?.stopLoading()
        self.webView = nil
    }

    func ensureTunnelReady() async {
        guard let appState else { return }
        await applyProxyAndLoad(config: appState.proxyConfig, urlString: appState.activeURLString)
    }

    func beginAuthLoginFlow() {
        waitingForAuthCompletion = true
        hasEnteredAuthPageSinceLogin = false
        loadURL(AppConstants.officialPortalURL)
    }

    func cancelAuthLoginFlow() {
        waitingForAuthCompletion = false
        hasEnteredAuthPageSinceLogin = false
    }

    /// 应用代理配置到 WKWebsiteDataStore（仅作用于当前 App WebView，不触发系统全局 VPN）
    func applyProxyAndLoad(config: ProxyConfig, urlString: String? = nil) async {
        guard let appState else { return }
        let targetURLString = urlString ?? appState.activeURLString
        let shouldLoadWeb = !appState.useNativeWorkspace || waitingForAuthCompletion || webView != nil
        appState.pageLoadError = nil
        appState.isPageLoading = shouldLoadWeb
        latencyProbeTask?.cancel()
        let dataStore = WKWebsiteDataStore.default()

        if config.protocolType == .direct {
            localProxyServer.stop()
            setProxySnapshot(nil)
            dataStore.proxyConfigurations = []
            appState.tunnelStatus = .idle
            if shouldLoadWeb {
                loadURL(targetURLString)
            }
            onProxyReady?()
            return
        }

        guard config.isConfigured else {
            appState.tunnelStatus = .failed("未填写节点地址")
            appState.isPageLoading = false
            return
        }

        appState.tunnelStatus = .connecting

        do {
            let proxyConfiguration: ProxyConfiguration
            if config.protocolType.requiresLocalTunnel {
                let localPort = try await localProxyServer.start(with: config)
                guard let nwPort = NWEndpoint.Port(rawValue: localPort) else {
                    throw URLError(.badServerResponse)
                }
                let localEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: nwPort)
                proxyConfiguration = ProxyConfiguration(socksv5Proxy: localEndpoint)
            } else {
                localProxyServer.stop()
                guard let nwPort = NWEndpoint.Port(rawValue: config.port) else {
                    throw URLError(.badURL)
                }
                let remoteEndpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(config.host), port: nwPort)
                switch config.protocolType {
                case .httpsConnect:
                    let tls = NWProtocolTLS.Options()
                    let sni = config.sni.isEmpty ? config.host : config.sni
                    sec_protocol_options_set_tls_server_name(tls.securityProtocolOptions, sni)
                    let cfg = ProxyConfiguration(httpCONNECTProxy: remoteEndpoint, tlsOptions: tls)
                    if !config.username.isEmpty || !config.credential.isEmpty {
                        cfg.applyCredential(username: config.username, password: config.credential)
                    }
                    proxyConfiguration = cfg
                case .socks5:
                    let cfg = ProxyConfiguration(socksv5Proxy: remoteEndpoint)
                    if !config.username.isEmpty || !config.credential.isEmpty {
                        cfg.applyCredential(username: config.username, password: config.credential)
                    }
                    proxyConfiguration = cfg
                default:
                    proxyConfiguration = ProxyConfiguration(socksv5Proxy: remoteEndpoint)
                }
            }

            setProxySnapshot(proxyConfiguration)
            dataStore.proxyConfigurations = [proxyConfiguration]

            // 若在网页/登录模式立即发起加载；纯原生冷启动不阻塞拉起 WebView
            if shouldLoadWeb {
                loadURL(targetURLString)
            }
            onProxyReady?()

            latencyProbeTask = Task { @MainActor [weak self] in
                guard let self else { return }
                if !shouldLoadWeb {
                    try? await Task.sleep(for: .milliseconds(900))
                }
                guard !Task.isCancelled, let appState = self.appState else { return }

                let pingMs = await LocalProxyServer.probeActiveProxy(proxyConfiguration)
                guard !Task.isCancelled else { return }

                if let pingMs {
                    appState.nodeLatencies[config] = pingMs
                    appState.tunnelStatus = .connected(latencyMs: pingMs)
                } else if appState.cachedNodes.count > 1 {
                    let pool = appState.cachedNodes
                    let map = await self.localProxyServer.pingNodesBatch(pool, timeoutSeconds: 5)
                    guard !Task.isCancelled else { return }

                    appState.nodeLatencies = map
                    appState.hasCompletedLatencyTest = true
                    let ranked = LocalProxyServer.rankNodesByLatency(pool, latencies: map)
                    appState.cachedNodes = ranked
                    if let best = ranked.first, let bestMs = map[best], best != config {
                        appState.proxyConfig = best
                        do {
                            let newPort = try await self.localProxyServer.start(with: best)
                            if let nwPort = NWEndpoint.Port(rawValue: newPort) {
                                let ep = NWEndpoint.hostPort(host: .ipv4(.loopback), port: nwPort)
                                let newProxyCfg = ProxyConfiguration(socksv5Proxy: ep)
                                self.setProxySnapshot(newProxyCfg)
                                dataStore.proxyConfigurations = [newProxyCfg]
                            }
                            appState.tunnelStatus = .connected(latencyMs: bestMs)
                            appState.showToast("已自动切换至更快节点：\(best.name) (\(bestMs)ms)")
                            if !appState.useNativeWorkspace || self.waitingForAuthCompletion || self.webView != nil {
                                self.reloadPage()
                            }
                            self.onProxyReady?()
                        } catch {
                            appState.tunnelStatus = .failed(error.localizedDescription)
                        }
                    } else {
                        appState.tunnelStatus = .failed("节点超时不可达")
                    }
                } else {
                    appState.tunnelStatus = .failed("节点超时不可达")
                }
            }
        } catch {
            appState.isPageLoading = false
            appState.tunnelStatus = .failed(error.localizedDescription)
            appState.pageLoadError = "代理隧道启动失败：\(error.localizedDescription)"
        }
    }

    func loadURL(_ rawString: String) {
        let trimmed = rawString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed) else {
            appState?.isPageLoading = false
            appState?.pageLoadError = "远程链接格式无效：\(trimmed)"
            return
        }
        appState?.activeURLString = trimmed
        appState?.pageLoadError = nil
        guard let webView else {
            // WebView 尚未挂载，暂存 URL 等 attach 时立即执行
            pendingURLString = trimmed
            return
        }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.cachePolicy = .useProtocolCachePolicy
        webView.load(req)
    }

    func reloadPage() {
        appState?.pageLoadError = nil
        if let webView, webView.url != nil {
            webView.reload()
        } else if let target = appState?.activeURLString {
            loadURL(target)
        }
    }

    /// 批量并发测量节点池真实延迟（通过协调器串行调度，避免与正在运行的 Xray 实例锁冲突）
    func pingNodesPool(_ nodes: [ProxyConfig]) async -> [ProxyConfig: Int] {
        await localProxyServer.pingNodesBatch(nodes, timeoutSeconds: 5)
    }

    /// 刷新当前节点真实端到端代理延迟读数
    func refreshLatency() async {
        guard let appState,
              appState.proxyConfig.protocolType != .direct,
              let proxyCfg = currentProxyConfiguration else { return }
        let cfg = appState.proxyConfig
        if let ms = await LocalProxyServer.probeActiveProxy(proxyCfg) {
            appState.nodeLatencies[cfg] = ms
            appState.tunnelStatus = .connected(latencyMs: ms)
        } else {
            appState.tunnelStatus = .failed("测速超时")
        }
    }

    /// 将原生输入框或语音转写结果发送到网页会话中（支持主文档与嵌套子 iframe 确认）
    func sendMessageToRemote(_ text: String, autoSubmit: Bool) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let webView else { return }

        guard let jsonData = try? JSONEncoder().encode(trimmed),
              let escapedLiteral = String(data: jsonData, encoding: .utf8) else { return }
        let submitFlag = autoSubmit ? "true" : "false"
        lastInjectHitConfirmed = false
        let js = "window.__agyInjectMessage && window.__agyInjectMessage(\(escapedLiteral), \(submitFlag));"
        webView.evaluateJavaScript(js, completionHandler: nil)

        // 若 400ms 内主文档与所有子 iframe 均未回传 injectHit，再提示未找到输入框
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard let self, !self.lastInjectHitConfirmed else { return }
            self.appState?.showToast("未定位到远程会话输入框（请确认已进入对话页）")
        }
    }

    /// 切换是否启用原生底部输入舱留白样式
    func syncNativeInputBarMode(_ enabled: Bool) {
        let flag = enabled ? "true" : "false"
        webView?.evaluateJavaScript("window.__agySetNativeInputMode && window.__agySetNativeInputMode(\(flag));", completionHandler: nil)
    }

    /// 同步网页暗色/浅色/跟随系统色彩空间与智能暗色滤镜
    func syncWebColorScheme(_ scheme: AppColorScheme, systemColorScheme: ColorScheme? = nil) {
        let mode = scheme.webSchemeValue
        let sysDark: Bool
        if let systemColorScheme {
            sysDark = (systemColorScheme == .dark)
        } else {
            #if canImport(UIKit)
            sysDark = UITraitCollection.current.userInterfaceStyle == .dark
            #elseif canImport(AppKit)
            sysDark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            #else
            sysDark = false
            #endif
        }
        webView?.evaluateJavaScript("window.__agySetColorScheme && window.__agySetColorScheme('\(mode)', \(sysDark ? "true" : "false"));", completionHandler: nil)
    }

    /// 触发原生或网页附件 / 图片选择
    func triggerAttachmentPicker() {
        if let onRequestNativeAttachments {
            onRequestNativeAttachments()
        } else {
            webView?.evaluateJavaScript("window.__agyTriggerAttachment && window.__agyTriggerAttachment();", completionHandler: nil)
        }
    }

    /// 直接向网页输入框注入原生挑选好的多文件附件
    func attachNativeFiles(_ items: [NativePendingAttachment]) {
        guard !items.isEmpty else { return }
        let payloadArray: [[String: String]] = items.map { item in
            [
                "name": item.name,
                "mime": item.mime,
                "base64": item.data.base64EncodedString()
            ]
        }
        guard let data = try? JSONSerialization.data(withJSONObject: payloadArray),
              let jsonStr = String(data: data, encoding: .utf8) else { return }
        webView?.evaluateJavaScript("window.__agyAttachFiles && window.__agyAttachFiles(\(jsonStr));", completionHandler: nil)
    }

    /// 网页历史回退（若可返回）
    @discardableResult
    func goBackIfPossible() -> Bool {
        guard let webView, webView.canGoBack else { return false }
        webView.goBack()
        return true
    }

    /// 删除网页输入区中指定索引的待发送附件
    func removeAttachment(at index: Int) {
        webView?.evaluateJavaScript("window.__agyRemoveAttachment && window.__agyRemoveAttachment(\(index));", completionHandler: nil)
    }

    /// 探测网页当前可用的模型选项列表
    func refreshModelOptions() {
        webView?.evaluateJavaScript("window.__agyOpenModelMenu && window.__agyOpenModelMenu();", completionHandler: nil)
    }

    /// 切换远端对话使用的模型
    func selectModel(_ modelName: String) {
        guard let jsonData = try? JSONEncoder().encode(modelName),
              let escapedLiteral = String(data: jsonData, encoding: .utf8) else { return }
        webView?.evaluateJavaScript("window.__agySelectModel && window.__agySelectModel(\(escapedLiteral));", completionHandler: nil)
    }

    /// 滚动至待审批按钮或对话最底部
    func scrollToApprovalOrBottom() {
        webView?.evaluateJavaScript("window.__agyScrollToApprovalOrBottom && window.__agyScrollToApprovalOrBottom();", completionHandler: nil)
    }
}

// MARK: - WKNavigationDelegate & WKScriptMessageHandler

extension WebCoordinator: WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        appState?.pageLoadError = nil
        appState?.isPageLoading = true
        framesWithComposer.removeAll()
        appState?.hasDetectedRemoteInput = false
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        appState?.isPageLoading = false
        appState?.pageLoadError = nil
        if let urlStr = webView.url?.absoluteString, !urlStr.isEmpty && urlStr != "about:blank" {
            currentPageURL = urlStr
            updateURLRelatedState(urlStr)
            evaluateAuthCompletionIfNeeded(urlString: urlStr)
        }
        if let enabled = appState?.useNativeInputBar {
            syncNativeInputBarMode(enabled)
        }
        if let scheme = appState?.appColorScheme {
            syncWebColorScheme(scheme)
        }
        // 若页面实际已通过代理成功加载，但此前探测包偶发超时，自动重测校准绿灯状态
        if let appState, appState.proxyConfig.protocolType != .direct, case .failed = appState.tunnelStatus {
            appState.tunnelStatus = .connected(latencyMs: nil)
            Task { await refreshLatency() }
        }
    }

    private func updateURLRelatedState(_ rawUrl: String) {
        let parsed = URL(string: rawUrl)
        let host = parsed?.host()?.lowercased() ?? ""
        let path = parsed?.path().lowercased() ?? ""
        let isAuth = host.contains("accounts.google.") ||
            host.contains("accounts.youtube.") ||
            (host.contains("antigravity.google") && path.contains("/signin"))
        appState?.isOnAuthPage = isAuth
        if isAuth {
            hasEnteredAuthPageSinceLogin = true
            appState?.hasDetectedRemoteInput = false
        } else if !rawUrl.isEmpty, AppState.extractDeviceSlug(from: rawUrl) != nil {
            appState?.activeURLString = rawUrl
            appState?.recordDetectedDevice(urlString: rawUrl)
        }
    }

    private func evaluateAuthCompletionIfNeeded(urlString: String) {
        guard waitingForAuthCompletion,
              hasEnteredAuthPageSinceLogin,
              !(appState?.isOnAuthPage ?? true) else { return }
        let host = URL(string: urlString)?.host()?.lowercased() ?? ""
        guard host.contains("antigravity.google") else { return }
        Task { @MainActor [weak self] in
            let hasCookie = await BoqHttpClient.hasGoogleSessionCookie()
            guard let self,
                  hasCookie,
                  self.waitingForAuthCompletion,
                  self.hasEnteredAuthPageSinceLogin else { return }
            self.waitingForAuthCompletion = false
            self.hasEnteredAuthPageSinceLogin = false
            self.onAuthPageCompleted?()
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handleNavigationFailure(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleNavigationFailure(error)
    }

    private func handleNavigationFailure(_ error: Error) {
        let nsErr = error as NSError
        // 忽略主动取消导航（NSURLErrorCancelled = -999，例如快速重定向或手动重刷）
        if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled {
            return
        }
        appState?.isPageLoading = false
        appState?.pageLoadError = error.localizedDescription
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
            webView.load(URLRequest(url: url))
        }
        return nil
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == BridgeScripts.messageHandlerName,
              let body = message.body as? [String: Any],
              let type = body["type"] as? String else { return }

        switch type {
        case "injectHit":
            lastInjectHitConfirmed = true
        case "injectResult":
            if let ok = body["ok"] as? Bool, ok {
                lastInjectHitConfirmed = true
            } else if let reason = body["reason"] as? String {
                appState?.showToast(reason)
            }
        case "composerPresence":
            let frameId = body["frameId"] as? String ?? "main"
            let present = body["present"] as? Bool ?? false
            if present {
                framesWithComposer.insert(frameId)
            } else {
                framesWithComposer.remove(frameId)
            }
            appState?.hasDetectedRemoteInput = !(appState?.isOnAuthPage ?? false) && !framesWithComposer.isEmpty
            if present && (appState?.availableModels.isEmpty ?? true) {
                refreshModelOptions()
            }
        case "attachmentsUpdate":
            if let rawItems = body["items"] as? [[String: Any]] {
                let parsed = rawItems.compactMap { item -> RemoteAttachment? in
                    guard let id = item["id"] as? String else { return nil }
                    let name = item["name"] as? String ?? "附件"
                    let isImage = item["isImage"] as? Bool ?? true
                    let thumb = item["thumbnail"] as? String
                    return RemoteAttachment(
                        id: id,
                        name: name,
                        isImage: isImage,
                        thumbnailDataURL: (thumb?.isEmpty == false) ? thumb : nil
                    )
                }
                appState?.pendingAttachments = parsed
            }
        case "modelState":
            if let modelName = body["modelName"] as? String, !modelName.isEmpty {
                appState?.activeModelName = modelName
            }
        case "modelOptions":
            if let options = body["options"] as? [String], !options.isEmpty {
                appState?.availableModels = options
            }
        case "approvalState":
            let pending = body["pending"] as? Bool ?? false
            let hint = body["hint"] as? String ?? "待确认操作"
            appState?.hasPendingApproval = pending
            appState?.pendingApprovalHint = hint
        case "deviceMetadata":
            let hostName = body["hostName"] as? String
            let projectName = body["projectName"] as? String
            let urlNow = !currentPageURL.isEmpty ? currentPageURL : (webView?.url?.absoluteString ?? appState?.activeURLString ?? "")
            if !urlNow.isEmpty, AppState.extractDeviceSlug(from: urlNow) != nil {
                appState?.recordDetectedDevice(
                    urlString: urlNow,
                    hostNameHint: hostName,
                    projectHint: projectName
                )
            }
        case "urlChange":
            if let newUrl = body["url"] as? String, !newUrl.isEmpty {
                currentPageURL = newUrl
                updateURLRelatedState(newUrl)
                evaluateAuthCompletionIfNeeded(urlString: newUrl)
            }
        default:
            break
        }
    }
}
