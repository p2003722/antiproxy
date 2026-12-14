package top.pengyg.antiproxy.core

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import top.pengyg.antiproxy.common.AppConstants
import top.pengyg.antiproxy.model.ProxyConfig
import top.pengyg.antiproxy.model.ProxyProtocolType
import top.pengyg.antiproxy.model.requiresLocalTunnel
import top.pengyg.antiproxy.parser.ProxyURLParser
import java.net.HttpURLConnection
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.Proxy
import java.net.ServerSocket
import java.net.URL

/**
 * 本地 Xray 代理核心管理器（串行调度、端口分配、Xray JSON 生成与节点并发测速优选）
 */
class XrayCore(private val daemon: XrayDaemonClient) {
    private val serialMutex = Mutex()
    private var activeLocalPort: Int? = null
    private var activeConfig: ProxyConfig? = null

    /**
     * 启动或重启内置 Xray 核心，在 127.0.0.1 分配空闲 HTTP 入站端口并返回端口号
     */
    suspend fun start(config: ProxyConfig): Int = serialMutex.withLock {
        if (activeLocalPort != null) {
            stopInternal()
        }
        val port = allocateFreeLocalPort()
        val xrayJson = buildXrayConfigJSON(config, port)
        runXrayCore(xrayJson)
        activeLocalPort = port
        activeConfig = config
        port
    }

    /**
     * 停止当前运行中的 Xray 实例
     */
    suspend fun stop() {
        serialMutex.withLock {
            stopInternal()
        }
    }

    /**
     * 探测内置 Xray 核心版本（用于启动自检）
     */
    suspend fun probeVersion(): String {
        return try {
            invokeChecked("xrayVersion", null)
        } catch (t: Throwable) {
            t.message ?: t.toString()
        }
    }

    private suspend fun stopInternal() {
        try {
            daemon.invoke("stopXray", null, 5_000L)
        } catch (_: Throwable) {
            // stopXray 在未运行状态忽略非致命错误
        }
        activeLocalPort = null
        activeConfig = null
    }

    private suspend fun allocateFreeLocalPort(): Int {
        try {
            val port = ServerSocket(0, 1, InetAddress.getByName("127.0.0.1")).use { socket ->
                socket.reuseAddress = true
                socket.localPort
            }
            if (port in 1..65535) return port
        } catch (_: Throwable) {
            // 回退至守护进程分配端口
        }
        val payload = JSONObject().apply { put("count", 1) }
        val rawResp = invokeChecked("getFreePorts", payload)
        val parsed = JSONObject(rawResp)
        val ports = parsed.optJSONObject("data")?.optJSONArray("ports")
        if (ports != null && ports.length() > 0) {
            val first = ports.optInt(0, -1)
            if (first in 1..65535) return first
        }
        throw IllegalStateException("无法分配本地回环端口")
    }

    private suspend fun runXrayCore(configJson: String) {
        val payload = JSONObject().apply { put("xrayJson", configJson) }
        invokeChecked("runXray", payload)
    }

    private suspend fun invokeChecked(
        method: String,
        payload: JSONObject?,
        timeoutMs: Long = 15_000L
    ): String {
        val rawResponse = daemon.invoke(method, payload, timeoutMs)
        val parsed = try {
            JSONObject(rawResponse)
        } catch (t: Throwable) {
            if (method == "stopXray") return rawResponse
            throw IllegalStateException("隧道核心启动失败：核心返回数据无法解析", t)
        }
        val success = parsed.optBoolean("success", false)
        if (!success && method != "stopXray") {
            val errMsg = parsed.optString("error", "").ifEmpty { "未知核心错误" }
            throw IllegalStateException("隧道核心启动失败：$errMsg")
        }
        return rawResponse
    }

    /**
     * 批量并发测量各节点访问 Google 的真实 HTTP 代理延迟
     * 自动处理 LibXray 两个约束：(1) 单批最多 5 个；(2) 调用期间不能有活跃 coreServer
     */
    suspend fun pingNodesBatch(
        configs: List<ProxyConfig>,
        timeoutSeconds: Int = 5,
        testURL: String = AppConstants.LATENCY_TEST_URL
    ): Map<String, Int> {
        if (configs.isEmpty()) return emptyMap()

        return serialMutex.withLock {
            val resultsMap = mutableMapOf<String, Int>()
            val targets = mutableListOf<ProxyConfig>()
            val reqItems = mutableListOf<JSONObject>()

            for (cfg in configs) {
                if (requiresLocalTunnel(cfg.protocolType) && cfg.isConfigured) {
                    val xrayJson = buildPingOnlyJSON(cfg)
                    targets.add(cfg)
                    reqItems.add(
                        JSONObject().apply {
                            put("xrayJson", xrayJson)
                            put("outboundTag", "proxy")
                        }
                    )
                }
            }

            if (reqItems.isEmpty()) return@withLock resultsMap

            val prevConfig = activeConfig
            val prevPort = activeLocalPort
            if (prevConfig != null) {
                try {
                    daemon.invoke("stopXray", null, 5_000L)
                } catch (_: Throwable) {
                    // 忽略
                }
            }

            val chunkSize = 5
            var startIndex = 0
            while (startIndex < reqItems.size) {
                val endIndex = minOf(startIndex + chunkSize, reqItems.size)
                val chunkArr = JSONArray()
                for (idx in startIndex until endIndex) {
                    chunkArr.put(reqItems[idx])
                }
                val payload = JSONObject().apply {
                    put("configs", chunkArr)
                    put("timeout", timeoutSeconds)
                    put("url", testURL)
                }
                try {
                    val rawResp = invokeChecked("pingBatch", payload, (timeoutSeconds * 1000L) + 15_000L)
                    val respObj = JSONObject(rawResp)
                    val itemResults = respObj.optJSONObject("data")?.optJSONArray("results")
                    if (itemResults != null) {
                        for (offset in 0 until itemResults.length()) {
                            val targetIdx = startIndex + offset
                            if (targetIdx >= targets.size) break
                            val item = itemResults.optJSONObject(offset) ?: continue
                            val ok = item.optBoolean("success", false)
                            val delayVal = item.optDouble("delay", -1.0)
                            if (ok && !delayVal.isNaN() && delayVal >= 0.0) {
                                resultsMap[targets[targetIdx].nodeKey()] = maxOf(1, Math.round(delayVal).toInt())
                            }
                        }
                    }
                } catch (_: Throwable) {
                    // 单批测速失败不影响后续批次和原实例恢复
                }
                startIndex = endIndex
            }

            if (prevConfig != null && prevPort != null) {
                try {
                    val restoreJSON = buildXrayConfigJSON(prevConfig, prevPort)
                    runXrayCore(restoreJSON)
                } catch (_: Throwable) {
                    activeConfig = null
                    activeLocalPort = null
                }
            }

            resultsMap
        }
    }

    companion object {
        fun buildXrayConfigJSON(config: ProxyConfig, localPort: Int): String {
            val inbound = JSONObject().apply {
                put("tag", "http-in")
                put("listen", "127.0.0.1")
                put("port", localPort)
                put("protocol", "http")
                put("settings", JSONObject())
            }
            val outbound = buildOutboundJson(config)
            val root = JSONObject().apply {
                put("log", JSONObject().put("loglevel", "none"))
                put("inbounds", JSONArray().put(inbound))
                put("outbounds", JSONArray().put(outbound))
            }
            return root.toString()
        }

        fun buildPingOnlyJSON(config: ProxyConfig): String {
            val outbound = buildOutboundJson(config)
            val root = JSONObject().apply {
                put("log", JSONObject().put("loglevel", "none"))
                put("outbounds", JSONArray().put(outbound))
            }
            return root.toString()
        }

        private fun buildOutboundJson(config: ProxyConfig): JSONObject {
            val outbound = JSONObject().apply { put("tag", "proxy") }
            val net = config.network.ifEmpty { "tcp" }.lowercase()
            val isReality = config.security.equals("reality", ignoreCase = true) ||
                config.realityPublicKey.isNotEmpty()
            val effectiveSNI = config.sni.ifEmpty { config.host }
            val fp = config.fingerprint.ifEmpty { "chrome" }

            when (config.protocolType) {
                ProxyProtocolType.VLESS -> {
                    outbound.put("protocol", "vless")
                    val user = JSONObject().apply {
                        put("id", config.credential)
                        put("encryption", "none")
                        if (config.flow.isNotEmpty()) put("flow", config.flow)
                    }
                    val vnextItem = JSONObject().apply {
                        put("address", config.host)
                        put("port", config.port)
                        put("users", JSONArray().put(user))
                    }
                    outbound.put("settings", JSONObject().put("vnext", JSONArray().put(vnextItem)))

                    val sec = when {
                        isReality -> "reality"
                        config.security.equals("none", ignoreCase = true) -> "none"
                        config.sni.isNotEmpty() || config.security.equals("tls", ignoreCase = true) -> "tls"
                        else -> "none"
                    }
                    outbound.put(
                        "streamSettings",
                        buildStreamSettings(
                            net, sec, effectiveSNI, fp, config.allowInsecureTLS,
                            config.realityPublicKey, config.realityShortId,
                            config.transportPath, config.transportHost
                        )
                    )
                }

                ProxyProtocolType.VMess -> {
                    outbound.put("protocol", "vmess")
                    val user = JSONObject().apply {
                        put("id", config.credential)
                        put("alterId", 0)
                        put("security", config.vmessSecurity.ifEmpty { "auto" })
                    }
                    val vnextItem = JSONObject().apply {
                        put("address", config.host)
                        put("port", config.port)
                        put("users", JSONArray().put(user))
                    }
                    outbound.put("settings", JSONObject().put("vnext", JSONArray().put(vnextItem)))

                    val sec = if (config.security.equals("tls", ignoreCase = true)) "tls" else "none"
                    outbound.put(
                        "streamSettings",
                        buildStreamSettings(
                            net, sec, effectiveSNI, fp, config.allowInsecureTLS,
                            "", "", config.transportPath, config.transportHost
                        )
                    )
                }

                ProxyProtocolType.Trojan -> {
                    outbound.put("protocol", "trojan")
                    val serverItem = JSONObject().apply {
                        put("address", config.host)
                        put("port", config.port)
                        put("password", config.credential)
                    }
                    outbound.put("settings", JSONObject().put("servers", JSONArray().put(serverItem)))

                    val sec = if (isReality) "reality" else "tls"
                    outbound.put(
                        "streamSettings",
                        buildStreamSettings(
                            net, sec, effectiveSNI, fp, config.allowInsecureTLS,
                            config.realityPublicKey, config.realityShortId,
                            config.transportPath, config.transportHost
                        )
                    )
                }

                ProxyProtocolType.Shadowsocks -> {
                    outbound.put("protocol", "shadowsocks")
                    val serverItem = JSONObject().apply {
                        put("address", config.host)
                        put("port", config.port)
                        put("method", config.ssCipher)
                        put("password", config.credential)
                        put("uot", true)
                    }
                    outbound.put("settings", JSONObject().put("servers", JSONArray().put(serverItem)))
                }

                ProxyProtocolType.HttpsConnect -> {
                    outbound.put("protocol", "http")
                    val serverItem = JSONObject().apply {
                        put("address", config.host)
                        put("port", config.port)
                        if (config.username.isNotEmpty() || config.credential.isNotEmpty()) {
                            put(
                                "users",
                                JSONArray().put(
                                    JSONObject().apply {
                                        put("user", config.username)
                                        put("pass", config.credential)
                                    }
                                )
                            )
                        }
                    }
                    outbound.put("settings", JSONObject().put("servers", JSONArray().put(serverItem)))
                    outbound.put(
                        "streamSettings",
                        buildStreamSettings("tcp", "tls", effectiveSNI, fp, config.allowInsecureTLS, "", "", "", "")
                    )
                }

                ProxyProtocolType.Socks5 -> {
                    outbound.put("protocol", "socks")
                    val serverItem = JSONObject().apply {
                        put("address", config.host)
                        put("port", config.port)
                        if (config.username.isNotEmpty() || config.credential.isNotEmpty()) {
                            put(
                                "users",
                                JSONArray().put(
                                    JSONObject().apply {
                                        put("user", config.username)
                                        put("pass", config.credential)
                                    }
                                )
                            )
                        }
                    }
                    outbound.put("settings", JSONObject().put("servers", JSONArray().put(serverItem)))
                }

                ProxyProtocolType.Direct -> {
                    outbound.put("protocol", "freedom")
                }
            }
            return outbound
        }

        private fun buildStreamSettings(
            network: String,
            security: String,
            sni: String,
            fingerprint: String,
            allowInsecure: Boolean,
            realityPubKey: String,
            realityShortId: String,
            path: String,
            hostHeader: String
        ): JSONObject {
            val stream = JSONObject().apply {
                put("network", network)
                put("security", security)
            }
            if (security == "reality") {
                stream.put(
                    "realitySettings",
                    JSONObject().apply {
                        put("serverName", sni)
                        put("fingerprint", fingerprint)
                        put("publicKey", realityPubKey)
                        put("shortId", realityShortId)
                        put("spiderX", "")
                    }
                )
            } else if (security == "tls") {
                val tlsSettings = JSONObject().apply {
                    put("serverName", sni)
                    put("fingerprint", fingerprint)
                    if (allowInsecure) put("allowInsecure", true)
                }
                stream.put("tlsSettings", tlsSettings)
            }

            when (network) {
                "ws" -> {
                    val ws = JSONObject().put("path", path.ifEmpty { "/" })
                    if (hostHeader.isNotEmpty()) {
                        ws.put("headers", JSONObject().put("Host", hostHeader))
                    }
                    stream.put("wsSettings", ws)
                }
                "grpc" -> {
                    stream.put("grpcSettings", JSONObject().put("serviceName", path))
                }
                "httpupgrade" -> {
                    val hu = JSONObject().put("path", path.ifEmpty { "/" })
                    if (hostHeader.isNotEmpty()) hu.put("host", hostHeader)
                    stream.put("httpupgradeSettings", hu)
                }
            }
            return stream
        }

        /**
         * 通过已启动的 127.0.0.1 HTTP 本地代理发送真实 HTTP HEAD 请求测量端到端延迟
         */
        suspend fun probeActiveProxy(localPort: Int, timeoutMs: Int = 6000): Int? = withContext(Dispatchers.IO) {
            val proxy = Proxy(Proxy.Type.HTTP, InetSocketAddress("127.0.0.1", localPort))
            for (attempt in 0..1) {
                if (attempt > 0) delay(200L)
                var conn: HttpURLConnection? = null
                val start = System.currentTimeMillis()
                try {
                    conn = (URL(AppConstants.LATENCY_TEST_URL).openConnection(proxy) as HttpURLConnection).apply {
                        requestMethod = "HEAD"
                        connectTimeout = timeoutMs
                        readTimeout = timeoutMs
                        useCaches = false
                        instanceFollowRedirects = false
                    }
                    val code = conn.responseCode
                    if (code in 200..399) {
                        val elapsed = (System.currentTimeMillis() - start).toInt()
                        return@withContext maxOf(1, elapsed)
                    }
                } catch (_: Throwable) {
                    // 重试或返回失败
                } finally {
                    try {
                        conn?.disconnect()
                    } catch (_: Throwable) {
                    }
                }
            }
            null
        }

        /**
         * 通过当前本地代理（如有）或系统网络拉取机场订阅文本
         */
        suspend fun fetchSubscriptionText(rawUrl: String, localProxyPort: Int?): String = withContext(Dispatchers.IO) {
            val cleanUrl = rawUrl.trim()
            if (!Regex("^https?://\\S+", RegexOption.IGNORE_CASE).matches(cleanUrl)) {
                throw IllegalArgumentException("订阅链接格式无效，仅支持 http:// 或 https://")
            }

            suspend fun doFetch(proxy: Proxy): String {
                var conn: HttpURLConnection? = null
                return try {
                    conn = (URL(cleanUrl).openConnection(proxy) as HttpURLConnection).apply {
                        requestMethod = "GET"
                        connectTimeout = 12_000
                        readTimeout = 15_000
                        useCaches = false
                        instanceFollowRedirects = true
                        setRequestProperty("User-Agent", AppConstants.SUBSCRIPTION_USER_AGENT)
                    }
                    val code = conn.responseCode
                    if (code !in 200..299) {
                        throw IllegalStateException("服务器返回状态码 HTTP $code")
                    }
                    conn.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
                } finally {
                    try {
                        conn?.disconnect()
                    } catch (_: Throwable) {
                    }
                }
            }

            if (localProxyPort != null) {
                try {
                    return@withContext doFetch(Proxy(Proxy.Type.HTTP, InetSocketAddress("127.0.0.1", localProxyPort)))
                } catch (_: Throwable) {
                    // 代理拉取失败时自动回退直连再试一次（许多国内中转订阅需直连）
                }
            }
            doFetch(Proxy.NO_PROXY)
        }

        /**
         * 根据实测延迟择优排序（可用非香港节点按延迟升序最前，不可达置底）
         */
        fun rankNodesByLatency(nodes: List<ProxyConfig>, latencies: Map<String, Int>): List<ProxyConfig> {
            return nodes.withIndex()
                .sortedWith { lhs, rhs ->
                    val a = lhs.value
                    val b = rhs.value
                    val keyA = a.nodeKey()
                    val keyB = b.nodeKey()
                    val hasA = latencies.containsKey(keyA)
                    val hasB = latencies.containsKey(keyB)
                    if (hasA != hasB) return@sortedWith if (hasA) -1 else 1
                    if (hasA && hasB) {
                        val aHK = ProxyURLParser.isLikelyHongKongNode(a.name)
                        val bHK = ProxyURLParser.isLikelyHongKongNode(b.name)
                        if (aHK != bHK) return@sortedWith if (aHK) 1 else -1
                        val msA = latencies[keyA] ?: Int.MAX_VALUE
                        val msB = latencies[keyB] ?: Int.MAX_VALUE
                        if (msA != msB) return@sortedWith msA.compareTo(msB)
                    }
                    lhs.index.compareTo(rhs.index)
                }
                .map { it.value }
        }
    }
}
