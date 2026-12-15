import SwiftUI
import WebKit

/// 承载官方 Antigravity Remote 实时会话的沉浸式 WKWebView 容器（兼容 iOS / iPadOS / visionOS / macOS）
#if canImport(UIKit)
struct RemoteWebView: UIViewRepresentable {
    let appState: AppState
    let coordinator: WebCoordinator
    var customInitialURL: String? = nil
    @Environment(\.colorScheme) private var systemColorScheme

    final class DismantleCoordinator {
        weak var webCoordinator: WebCoordinator?
        init(webCoordinator: WebCoordinator) { self.webCoordinator = webCoordinator }
    }

    func makeCoordinator() -> DismantleCoordinator {
        DismantleCoordinator(webCoordinator: coordinator)
    }

    func makeUIView(context: Context) -> WKWebView {
        let webView = makeConfiguredWebView(appState: appState, coordinator: coordinator, initialURLOverride: customInitialURL)
        applyColorScheme(to: webView)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        applyColorScheme(to: uiView)
        coordinator.syncNativeInputBarMode(appState.useNativeInputBar)
        coordinator.syncWebColorScheme(appState.appColorScheme, systemColorScheme: systemColorScheme)
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: DismantleCoordinator) {
        coordinator.webCoordinator?.detachWebView(uiView)
    }

    private func applyColorScheme(to webView: WKWebView) {
        switch appState.appColorScheme {
        case .system:
            webView.overrideUserInterfaceStyle = .unspecified
        case .light:
            webView.overrideUserInterfaceStyle = .light
        case .dark:
            webView.overrideUserInterfaceStyle = .dark
        }
    }
}
#elseif canImport(AppKit)
struct RemoteWebView: NSViewRepresentable {
    let appState: AppState
    let coordinator: WebCoordinator
    var customInitialURL: String? = nil
    @Environment(\.colorScheme) private var systemColorScheme

    final class DismantleCoordinator {
        weak var webCoordinator: WebCoordinator?
        init(webCoordinator: WebCoordinator) { self.webCoordinator = webCoordinator }
    }

    func makeCoordinator() -> DismantleCoordinator {
        DismantleCoordinator(webCoordinator: coordinator)
    }

    func makeNSView(context: Context) -> WKWebView {
        let webView = makeConfiguredWebView(appState: appState, coordinator: coordinator, initialURLOverride: customInitialURL)
        applyColorScheme(to: webView)
        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
        applyColorScheme(to: nsView)
        coordinator.syncNativeInputBarMode(appState.useNativeInputBar)
        coordinator.syncWebColorScheme(appState.appColorScheme, systemColorScheme: systemColorScheme)
    }

    static func dismantleNSView(_ nsView: WKWebView, coordinator: DismantleCoordinator) {
        coordinator.webCoordinator?.detachWebView(nsView)
    }

    private func applyColorScheme(to webView: WKWebView) {
        switch appState.appColorScheme {
        case .system:
            webView.appearance = nil
        case .light:
            webView.appearance = NSAppearance(named: .aqua)
        case .dark:
            webView.appearance = NSAppearance(named: .darkAqua)
        }
    }
}
#endif

@MainActor
private func makeConfiguredWebView(
    appState: AppState,
    coordinator: WebCoordinator,
    initialURLOverride: String? = nil
) -> WKWebView {
    let contentController = WKUserContentController()
    let cleanScrollbarScript = WKUserScript(
        source: BridgeScripts.hideScrollbarsJS,
        injectionTime: .atDocumentEnd,
        forMainFrameOnly: false
    )
    let userScript = WKUserScript(
        source: BridgeScripts.bootstrapJS,
        injectionTime: .atDocumentEnd,
        forMainFrameOnly: false
    )
    contentController.addUserScript(cleanScrollbarScript)
    contentController.addUserScript(userScript)
    contentController.add(WeakScriptMessageProxy(target: coordinator), name: BridgeScripts.messageHandlerName)

    let config = WKWebViewConfiguration()
    config.websiteDataStore = .default()
    config.userContentController = contentController
    #if !os(macOS)
    config.allowsInlineMediaPlayback = true
    #endif
    config.defaultWebpagePreferences.allowsContentJavaScript = true

    let webView = WKWebView(frame: .zero, configuration: config)
    webView.customUserAgent = WebCoordinator.standardSafariUA
    webView.navigationDelegate = coordinator
    webView.uiDelegate = coordinator
    webView.allowsBackForwardNavigationGestures = true
    #if canImport(UIKit)
    webView.scrollView.contentInsetAdjustmentBehavior = .never
    webView.scrollView.showsVerticalScrollIndicator = false
    webView.scrollView.showsHorizontalScrollIndicator = false
    webView.isOpaque = false
    webView.backgroundColor = .systemBackground
    #endif

    coordinator.attach(webView: webView, appState: appState, initialURLOverride: initialURLOverride)
    return webView
}

/// 弱引用包装器，避免 WKUserContentController 强引用 Coordinator 造成内存泄漏
private final class WeakScriptMessageProxy: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?

    init(target: WKScriptMessageHandler) {
        self.target = target
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}
