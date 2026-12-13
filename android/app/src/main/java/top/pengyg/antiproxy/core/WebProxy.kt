package top.pengyg.antiproxy.core

import androidx.webkit.ProxyConfig as WebKitProxyConfig
import androidx.webkit.ProxyController
import androidx.webkit.WebViewFeature
import kotlinx.coroutines.suspendCancellableCoroutine
import java.util.concurrent.Executor
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

/**
 * AndroidX WebKit ProxyController 封装：仅作用于当前 App WebView，不创建系统 VPN
 */
object WebProxy {
    private val directExecutor = Executor { runnable -> runnable.run() }

    suspend fun applyLocalProxy(port: Int) {
        if (!WebViewFeature.isFeatureSupported(WebViewFeature.PROXY_OVERRIDE)) {
            throw IllegalStateException("当前系统 WebView 内核不支持应用内独立代理（ProxyController.PROXY_OVERRIDE）")
        }
        val config = WebKitProxyConfig.Builder()
            .addProxyRule("http://127.0.0.1:$port")
            .addBypassRule("127.0.0.1")
            .addBypassRule("localhost")
            .build()

        suspendCancellableCoroutine { cont ->
            try {
                ProxyController.getInstance().setProxyOverride(
                    config,
                    directExecutor
                ) {
                    if (cont.isActive) cont.resume(Unit)
                }
            } catch (t: Throwable) {
                if (cont.isActive) cont.resumeWithException(t)
            }
        }
    }

    suspend fun clearProxy() {
        if (!WebViewFeature.isFeatureSupported(WebViewFeature.PROXY_OVERRIDE)) return
        suspendCancellableCoroutine { cont ->
            try {
                ProxyController.getInstance().clearProxyOverride(
                    directExecutor
                ) {
                    if (cont.isActive) cont.resume(Unit)
                }
            } catch (_: Throwable) {
                if (cont.isActive) cont.resume(Unit)
            }
        }
    }
}
