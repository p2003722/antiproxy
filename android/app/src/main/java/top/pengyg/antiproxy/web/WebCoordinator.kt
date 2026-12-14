package top.pengyg.antiproxy.web

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Bitmap
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import org.json.JSONArray
import org.json.JSONObject
import top.pengyg.antiproxy.common.AppConstants
import top.pengyg.antiproxy.core.WebProxy
import top.pengyg.antiproxy.core.XrayCore
import top.pengyg.antiproxy.core.XrayDaemonClient
import top.pengyg.antiproxy.model.AppColorScheme
import top.pengyg.antiproxy.model.ProxyConfig
import top.pengyg.antiproxy.model.ProxyProtocolType
import top.pengyg.antiproxy.model.RemoteAttachment
import top.pengyg.antiproxy.model.TunnelStatus
import top.pengyg.antiproxy.protocol.BoqHttpClient
import top.pengyg.antiproxy.state.AppState
import top.pengyg.antiproxy.util.Haptics

/**
 * Android WebView 控制器、免系统 VPN 独立代理协调器与双向 DOM 桥接中心
 */
class WebCoordinator(
    private val context: Context,
    private val appState: AppState,
    private val onRequestNativeAttachments: () -> Unit,
    private val onRequestWebFileChooser: (ValueCallback<Array<Uri>>, Boolean) -> Unit
) {
    private val appContext = context.applicationContext
    private val mainHandler = Handler(Looper.getMainLooper())
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    val daemonClient = XrayDaemonClient(appContext)
    val xrayCore = XrayCore(daemonClient)

    private var webView: WebView? = null
    private var currentLocalPort: Int? = null
    @Volatile
    private var webProxyBoundPort: Int? = null
    private var pendingURLString: String? = null
    private var lastInjectHitConfirmed = false
    private val framesWithComposer = mutableSetOf<String>()
    private var currentPageURL: String = ""
    private var waitingForAuthCompletion = false
    private var hasEnteredAuthPageSinceLogin = false
    private var latencyProbeJob: kotlinx.coroutines.Job? = null

    var onProxyReadyCallback: (() -> Unit)? = null
    var onAuthPageCompletedCallback: (() -> Unit)? = null

    private inner class AgyNativeJsInterface {
        @JavascriptInterface
        fun postMessage(rawJson: String) {
            mainHandler.post {
                handleBridgeMessage(rawJson)
            }
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    fun attachWebView(wv: WebView) {
        if (webView === wv) return
        webView = wv

        val settings = wv.settings
        settings.javaScriptEnabled = true
        settings.domStorageEnabled = true
        settings.databaseEnabled = true
        settings.setSupportZoom(false)
        settings.builtInZoomControls = false
        settings.displayZoomControls = false
        settings.useWideViewPort = true
        settings.loadWithOverviewMode = true
        settings.allowFileAccess = false
        settings.allowContentAccess = true
        settings.mixedContentMode = WebSettings.MIXED_CONTENT_COMPATIBILITY_MODE
        // 同页支持 Google OAuth 弹窗/重定向，避免丢失代理与 Cookie
        settings.setSupportMultipleWindows(false)

        // 去除 Android WebView 默认 UA 中的 "; wv" 标记，确保 Google 登录风控与桌面布局正常
        val rawUa = settings.userAgentString ?: ""
        val cleanUa = if (rawUa.contains("Chrome/")) {
            Regex(";\\s*wv\\b").replace(rawUa, "")
        } else {
            AppConstants.DEFAULT_ANDROID_CHROME_UA
        }
        settings.userAgentString = cleanUa

        val cookieManager = CookieManager.getInstance()
        cookieManager.setAcceptCookie(true)
        cookieManager.setAcceptThirdPartyCookies(wv, true)

        wv.addJavascriptInterface(AgyNativeJsInterface(), "agyNative")
        installDocumentStartBridge(wv)

        wv.webViewClient = object : WebViewClient() {
            override fun onPageStarted(view: WebView?, url: String?, favicon: Bitmap?) {
                val u = url.orEmpty()
                if (u.isNotEmpty() && u != "about:blank") {
                    currentPageURL = u
                    updateURLRelatedState(u)
                    appState.isPageLoading = true
                    appState.pageLoadError = null
                }
            }

            override fun onPageFinished(view: WebView?, url: String?) {
                val u = url.orEmpty()
                if (u.isNotEmpty() && u != "about:blank") {
                    currentPageURL = u
                    updateURLRelatedState(u)
                }
                appState.isPageLoading = false
                appState.pageProgress = 1f
                injectBridgeScriptsNow()
                CookieManager.getInstance().flush()
                val host = Uri.parse(u).host?.lowercase().orEmpty()
                if (waitingForAuthCompletion &&
                    hasEnteredAuthPageSinceLogin &&
                    !appState.isOnAuthPage &&
                    host.contains("antigravity.google") &&
                    BoqHttpClient.containsGoogleSessionCookie(BoqHttpClient.fetchAndroidWebCookie())
                ) {
                    waitingForAuthCompletion = false
                    hasEnteredAuthPageSinceLogin = false
                    onAuthPageCompletedCallback?.invoke()
                }
            }

            override fun onReceivedError(
                view: WebView?,
                request: WebResourceRequest?,
                error: WebResourceError?
            ) {
                if (request?.isForMainFrame == true) {
                    val code = error?.errorCode ?: -1
                    val desc = error?.description?.toString()?.ifEmpty { "页面加载失败" } ?: "页面加载失败"
                    appState.isPageLoading = false
                    appState.pageLoadError = "页面加载受阻 ($code)：$desc"
                }
            }

            override fun shouldOverrideUrlLoading(view: WebView?, request: WebResourceRequest?): Boolean {
                val targetUrl = request?.url?.toString().orEmpty()
                if (targetUrl.startsWith("http://") || targetUrl.startsWith("https://") || targetUrl == "about:blank") {
                    return false
                }
                // 拦截非 HTTP/HTTPS 外部自定义协议避免错误页中断工作台
                return true
            }
        }

        wv.webChromeClient = object : WebChromeClient() {
            override fun onProgressChanged(view: WebView?, newProgress: Int) {
                appState.pageProgress = (newProgress.coerceIn(0, 100)) / 100f
                appState.isPageLoading = newProgress < 100
            }

            override fun onShowFileChooser(
                webView: WebView?,
                filePathCallback: ValueCallback<Array<Uri>>?,
                fileChooserParams: FileChooserParams?
            ): Boolean {
                if (filePathCallback == null) return false
                val allowMultiple = fileChooserParams?.mode == FileChooserParams.MODE_OPEN_MULTIPLE
                onRequestWebFileChooser(filePathCallback, allowMultiple)
                return true
            }
        }

        val pending = pendingURLString
        if (pending != null) {
            pendingURLString = null
            loadURL(pending)
        } else if (currentLocalPort != null || appState.proxyConfig.protocolType == ProxyProtocolType.Direct) {
            loadURL(appState.activeURLString)
        } else {
            val cfg = appState.proxyConfig
            val target = appState.activeURLString
            scope.launch {
                applyProxyAndLoad(cfg, target)
            }
        }
    }

    fun detachWebView(wv: WebView) {
        if (webView === wv) {
            webView = null
        }
        try {
            wv.stopLoading()
            wv.destroy()
        } catch (_: Throwable) {
        }
    }

    suspend fun ensureTunnelReady() {
        applyProxyAndLoad(appState.proxyConfig, appState.activeURLString)
    }

    fun beginAuthLoginFlow() {
        waitingForAuthCompletion = true
        hasEnteredAuthPageSinceLogin = false
        loadURL(AppConstants.OFFICIAL_PORTAL_URL)
    }

    fun cancelAuthLoginFlow() {
        waitingForAuthCompletion = false
        hasEnteredAuthPageSinceLogin = false
    }

    private fun installDocumentStartBridge(wv: WebView) {
        if (!WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT)) return
        try {
            val hideCss = BridgeScriptLoader.loadHideScrollbarsScript(appContext)
            val bridge = BridgeScriptLoader.loadAgyBridgeScript(appContext)
            val combined = buildSafeDocumentStartWrapper(hideCss, bridge)
            WebViewCompat.addDocumentStartJavaScript(wv, combined, setOf("*"))
        } catch (_: Throwable) {
            // 降级为 onPageFinished 注入
        }
    }

    private fun buildSafeDocumentStartWrapper(hideCss: String, bridge: String): String {
        return buildString(hideCss.length + bridge.length + 384) {
            append("(function(){\n")
            append("function __agyRunHide(){\n")
            append(hideCss)
            append("\n}\n")
            append("function __agyRunBridge(){\n")
            append(bridge)
            append("\n}\n")
            append("function __agyBoot(){\n")
            append("  if (!document.head && !document.documentElement) return false;\n")
            append("  try { __agyRunHide(); } catch (_) {}\n")
            append("  try { __agyRunBridge(); } catch (_) {}\n")
            append("  return true;\n")
            append("}\n")
            append("if (!__agyBoot()) {\n")
            append("  document.addEventListener('DOMContentLoaded', __agyBoot, { once: true });\n")
            append("}\n")
            append("})();")
        }
    }

    private suspend fun ensureWebProxyBoundLocked(port: Int?) {
        if (port == null) {
            if (webProxyBoundPort != null) {
                WebProxy.clearProxy()
                webProxyBoundPort = null
            }
            return
        }
        if (webProxyBoundPort != port) {
            WebProxy.applyLocalProxy(port)
            webProxyBoundPort = port
        }
    }

    /**
     * 将选定节点配置应用到本地守护隧道，并按需绑定 WebView ProxyController（纯原生冷启动不阻塞拉起 Chromium WebView）
     */
    suspend fun applyProxyAndLoad(config: ProxyConfig, urlString: String? = null) {
        val targetURLString = urlString ?: appState.activeURLString
        val shouldLoadWeb = !appState.useNativeWorkspace || waitingForAuthCompletion || webView != null
        appState.pageLoadError = null
        appState.isPageLoading = shouldLoadWeb
        latencyProbeJob?.cancel()

        if (config.protocolType == ProxyProtocolType.Direct) {
            xrayCore.stop()
            currentLocalPort = null
            if (shouldLoadWeb) {
                ensureWebProxyBoundLocked(null)
            } else {
                webProxyBoundPort = null
            }
            appState.tunnelStatus = TunnelStatus.idle()
            if (shouldLoadWeb) {
                loadURL(targetURLString)
            }
            onProxyReadyCallback?.invoke()
            return
        }

        if (!config.isConfigured) {
            appState.tunnelStatus = TunnelStatus.failed("未填写节点地址")
            appState.isPageLoading = false
            return
        }

        appState.tunnelStatus = TunnelStatus.connecting()

        try {
            val tStart = System.currentTimeMillis()
            val localPort = xrayCore.start(config)
            currentLocalPort = localPort
            Log.i(TAG, "Xray 隧道就绪: port=$localPort, cost=${System.currentTimeMillis() - tStart}ms")

            if (shouldLoadWeb) {
                ensureWebProxyBoundLocked(localPort)
                loadURL(targetURLString)
            }
            // 原生模式立刻放行并发建连，绝不被 Chromium ProxyController 初始化或测速阻塞
            onProxyReadyCallback?.invoke()

            latencyProbeJob = scope.launch {
                if (!shouldLoadWeb) {
                    delay(900L)
                }
                val pingMs = XrayCore.probeActiveProxy(localPort)
                if (pingMs != null) {
                    appState.updateSingleNodeLatency(config, pingMs)
                    appState.tunnelStatus = TunnelStatus.connected(pingMs)
                } else if (appState.cachedNodes.size > 1) {
                    val pool = appState.cachedNodes
                    val map = xrayCore.pingNodesBatch(pool, 5)
                    appState.updateNodeLatencies(map)
                    appState.hasCompletedLatencyTest = true
                    val ranked = XrayCore.rankNodesByLatency(pool, map)
                    appState.updateCachedNodes(ranked)

                    val best = ranked.firstOrNull()
                    val bestMs = best?.let { map[it.nodeKey()] }
                    if (best != null && bestMs != null && best.nodeKey() != config.nodeKey()) {
                        appState.updateProxyConfig(best)
                        val newPort = xrayCore.start(best)
                        currentLocalPort = newPort
                        if (!appState.useNativeWorkspace || waitingForAuthCompletion || webView != null) {
                            ensureWebProxyBoundLocked(newPort)
                        }
                        appState.tunnelStatus = TunnelStatus.connected(bestMs)
                        appState.showToast("已自动切换至更快节点：${best.name} (${bestMs}ms)")
                        if (!appState.useNativeWorkspace || waitingForAuthCompletion || webView != null) {
                            reloadPage()
                        }
                        onProxyReadyCallback?.invoke()
                        return@launch
                    }
                    appState.tunnelStatus = TunnelStatus.failed("节点超时不可达")
                } else {
                    appState.tunnelStatus = TunnelStatus.failed("节点超时不可达")
                }
            }
        } catch (t: Throwable) {
            val errMsg = t.message ?: t.javaClass.simpleName
            appState.isPageLoading = false
            appState.tunnelStatus = TunnelStatus.failed(errMsg)
            appState.pageLoadError = "代理隧道启动失败：$errMsg"
        }
    }

    fun getActiveLocalPort(): Int? = currentLocalPort

    fun loadURL(rawString: String) {
        val trimmed = rawString.trim()
        if (!Regex("^https?://\\S+", RegexOption.IGNORE_CASE).matches(trimmed)) {
            appState.isPageLoading = false
            appState.pageLoadError = "远程链接格式无效：$trimmed"
            return
        }
        appState.updateActiveURLString(trimmed)
        appState.pageLoadError = null
        val wv = webView
        if (wv == null) {
            pendingURLString = trimmed
            return
        }
        val port = currentLocalPort
        val directMode = appState.proxyConfig.protocolType == ProxyProtocolType.Direct
        if (!directMode && port != null && webProxyBoundPort != port) {
            scope.launch {
                try {
                    ensureWebProxyBoundLocked(port)
                } catch (_: Throwable) {
                }
                wv.loadUrl(trimmed)
            }
            return
        }
        if (directMode && webProxyBoundPort != null) {
            scope.launch {
                try {
                    ensureWebProxyBoundLocked(null)
                } catch (_: Throwable) {
                }
                wv.loadUrl(trimmed)
            }
            return
        }
        wv.loadUrl(trimmed)
    }

    fun reloadPage() {
        appState.pageLoadError = null
        val wv = webView ?: return
        val cur = wv.url
        if (!cur.isNullOrEmpty() && cur != "about:blank") {
            wv.reload()
        } else {
            loadURL(appState.activeURLString)
        }
    }

    fun goBackIfPossible(): Boolean {
        val wv = webView ?: return false
        return if (wv.canGoBack()) {
            wv.goBack()
            true
        } else {
            false
        }
    }

    suspend fun pingNodesPool(nodes: List<ProxyConfig>): Map<String, Int> =
        xrayCore.pingNodesBatch(nodes, 5)

    suspend fun refreshLatency() {
        val port = currentLocalPort
        if (appState.proxyConfig.protocolType == ProxyProtocolType.Direct || port == null) return
        val cfg = appState.proxyConfig
        val ms = XrayCore.probeActiveProxy(port)
        if (ms != null) {
            appState.updateSingleNodeLatency(cfg, ms)
            appState.tunnelStatus = TunnelStatus.connected(ms)
        } else {
            appState.tunnelStatus = TunnelStatus.failed("测速超时")
        }
    }

    fun sendMessageToRemote(text: String, autoSubmit: Boolean) {
        val trimmed = text.trim()
        if (trimmed.isEmpty() || webView == null) return
        val escapedLiteral = JSONObject.quote(trimmed)
        val submitFlag = if (autoSubmit) "true" else "false"
        lastInjectHitConfirmed = false
        val js = "window.__agyInjectMessage && window.__agyInjectMessage($escapedLiteral, $submitFlag);"
        runJS(js)

        mainHandler.postDelayed({
            if (!lastInjectHitConfirmed) {
                runJS(js)
            }
        }, 300L)
    }

    fun syncNativeInputBarMode(enabled: Boolean) {
        val flag = if (enabled) "true" else "false"
        runJS("window.__agySetNativeInputMode && window.__agySetNativeInputMode($flag);")
    }

    fun syncColorScheme(scheme: AppColorScheme, systemIsDark: Boolean) {
        val mode = scheme.toWebValue()
        val sysFlag = if (systemIsDark) "true" else "false"
        runJS("window.__agySetColorScheme && window.__agySetColorScheme('$mode', $sysFlag);")
    }

    fun triggerAttachmentPicker() {
        onRequestNativeAttachments()
    }

    fun attachNativeFiles(itemsJsonArray: String) {
        runJS("window.__agyAttachFiles && window.__agyAttachFiles($itemsJsonArray);")
    }

    fun removeAttachment(index: Int) {
        runJS("window.__agyRemoveAttachment && window.__agyRemoveAttachment($index);")
    }

    fun openRemoteModelMenu() {
        runJS("window.__agyOpenModelMenu && window.__agyOpenModelMenu();")
    }

    fun selectRemoteModel(modelName: String) {
        val escaped = JSONObject.quote(modelName)
        runJS("window.__agySelectModel && window.__agySelectModel($escaped);")
        appState.activeModelName = modelName
    }

    fun scrollToApprovalOrBottom() {
        runJS("window.__agyScrollToApprovalOrBottom && window.__agyScrollToApprovalOrBottom();")
    }

    fun destroy() {
        daemonClient.destroyBlocking()
        webView?.destroy()
        webView = null
    }

    private fun runJS(script: String) {
        val wv = webView ?: return
        if (Looper.myLooper() == Looper.getMainLooper()) {
            wv.evaluateJavascript(script, null)
        } else {
            mainHandler.post { wv.evaluateJavascript(script, null) }
        }
    }

    private fun injectBridgeScriptsNow() {
        val wv = webView ?: return
        try {
            val hideCss = BridgeScriptLoader.loadHideScrollbarsScript(appContext)
            val bridge = BridgeScriptLoader.loadAgyBridgeScript(appContext)
            wv.evaluateJavascript(hideCss, null)
            wv.evaluateJavascript(bridge) {
                syncNativeInputBarMode(appState.useNativeInputBar)
                syncColorScheme(appState.appColorScheme, appState.systemIsDark)
            }
        } catch (_: Throwable) {
            // 忽略注入异常
        }
    }

    private fun updateURLRelatedState(rawUrl: String) {
        val host = Uri.parse(rawUrl).host?.lowercase().orEmpty()
        val isAuth = host.contains("accounts.google.") || host.contains("accounts.youtube.")
        appState.isOnAuthPage = isAuth
        if (isAuth) {
            hasEnteredAuthPageSinceLogin = true
            appState.hasDetectedRemoteInput = false
        } else if (AppState.extractDeviceSlug(rawUrl) != null) {
            appState.updateActiveURLString(rawUrl)
            appState.recordDetectedDevice(rawUrl)
        }
    }

    private fun handleBridgeMessage(rawJson: String) {
        val obj = try {
            JSONObject(rawJson)
        } catch (_: Throwable) {
            return
        }
        when (obj.optString("type", "")) {
            "injectResult", "injectHit" -> {
                if (obj.optBoolean("ok", false)) {
                    lastInjectHitConfirmed = true
                } else {
                    val reason = obj.optString("reason", "")
                    if (reason.isNotEmpty()) {
                        appState.showToast(reason)
                    }
                }
            }

            "composerPresence" -> {
                val frameId = obj.optString("frameId", "main")
                val present = obj.optBoolean("present", false)
                if (present) {
                    framesWithComposer.add(frameId)
                } else {
                    framesWithComposer.remove(frameId)
                }
                appState.hasDetectedRemoteInput = !appState.isOnAuthPage && framesWithComposer.isNotEmpty()
            }

            "attachmentsUpdate" -> {
                val rawItems = obj.optJSONArray("items") ?: JSONArray()
                val mapped = mutableListOf<RemoteAttachment>()
                for (i in 0 until rawItems.length()) {
                    val item = rawItems.optJSONObject(i) ?: continue
                    val id = item.optString("id", "att_$i")
                    val name = item.optString("name", "图片")
                    val isImg = item.optBoolean("isImage", true)
                    val thumb = item.optString("thumbnail", "")
                    mapped.add(RemoteAttachment(id = id, name = name, isImage = isImg, thumbnailDataURL = thumb))
                }
                appState.pendingAttachments = mapped
            }

            "modelState" -> {
                val modelName = obj.optString("modelName", "")
                if (modelName.isNotEmpty()) {
                    appState.activeModelName = modelName
                }
            }

            "modelOptions" -> {
                val arr = obj.optJSONArray("options") ?: JSONArray()
                val cleaned = mutableListOf<String>()
                for (i in 0 until arr.length()) {
                    val opt = arr.optString(i, "").trim()
                    if (opt.isNotEmpty() && !cleaned.contains(opt)) {
                        cleaned.add(opt)
                    }
                }
                if (cleaned.isNotEmpty()) {
                    appState.availableModels = cleaned
                }
            }

            "approvalState" -> {
                val nextPending = obj.optBoolean("pending", false)
                if (nextPending && !appState.hasPendingApproval) {
                    Haptics.warning(appContext)
                }
                appState.hasPendingApproval = nextPending
                appState.pendingApprovalHint = obj.optString("hint", "")
            }

            "deviceMetadata" -> {
                val hostName = obj.optString("hostName", "").trim()
                val projectName = obj.optString("projectName", "").trim()
                val urlNow = currentPageURL.ifEmpty { appState.activeURLString }
                if (AppState.extractDeviceSlug(urlNow) != null) {
                    appState.recordDetectedDevice(urlNow, hostName, projectName)
                }
            }

            "urlChange" -> {
                val newUrl = obj.optString("url", "")
                if (newUrl.isNotEmpty()) {
                    currentPageURL = newUrl
                    updateURLRelatedState(newUrl)
                }
            }
        }
    }

    companion object {
        private const val TAG = "AgyXray"
    }
}
