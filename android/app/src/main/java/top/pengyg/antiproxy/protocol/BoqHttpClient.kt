package top.pengyg.antiproxy.protocol

import android.os.Handler
import android.os.Looper
import android.util.Log
import android.webkit.CookieManager
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import okhttp3.Call
import okhttp3.ConnectionPool
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import top.pengyg.antiproxy.common.AppConstants
import java.io.IOException
import java.net.InetSocketAddress
import java.net.Proxy
import java.net.URLEncoder
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference

private const val TAG = "AgyBoqHttp"
private const val BOQ_BASE_URL = "https://antigravity.google.com"
private const val RPC_SERVICE_PATH = "/\$rpc/devtools_jetski_boq_api_proto.ApiService/"
private const val ANTIGRAVITY_TEST_HEADER_KEY = "x-antigravity-test-72e4dd1c-e8ae-4e97-873b-c3d3a01b735d"
private const val BOQ_PUBLIC_API_KEY = "AIzaSyCUicsvglkMf8CM2MPlGjopIcIxu3VJEDU"
private val JSON_PROTO_MEDIA_TYPE = "application/json+protobuf; charset=utf-8".toMediaType()

class BoqRpcError(
    message: String,
    val authRequired: Boolean = false,
    val statusCode: Int = 0
) : Exception(message)

interface StreamHandle {
    fun cancel()
}

interface StreamCallbacks {
    fun onMessage(protoBytes: ByteArray)
    fun onError(err: BoqRpcError)
    fun onClose()
}

/**
 * 远程桌面传输层统一抽象（一期为 Boq HTTP/2 中继，二期可扩展 WebRTC DataChannel 直连）
 */
interface RemoteTransport {
    suspend fun listInstances(): List<RemoteInstance>
    suspend fun unaryRpc(instanceUuid: String, rpcPath: String, requestBytes: ByteArray): ByteArray
    fun openStreamRpc(
        instanceUuid: String,
        rpcPath: String,
        requestBytes: ByteArray,
        callbacks: StreamCallbacks
    ): StreamHandle
}

/**
 * 基于 OkHttp 4（HTTP/2 多路复用连接池 + 透明 GZIP）+ WebView CookieManager 的 Boq HTTP 中继客户端
 */
class BoqHttpClient(
    private val getLocalProxyPort: () -> Int?,
    private val cookieProvider: () -> String = { fetchAndroidWebCookie() }
) : RemoteTransport {

    private val streamScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val mainHandler = Handler(Looper.getMainLooper())
    private val clientLock = Any()

    @Volatile
    private var cachedProxyPort: Int? = Int.MIN_VALUE

    @Volatile
    private var cachedUnaryClient: OkHttpClient? = null

    @Volatile
    private var cachedStreamClient: OkHttpClient? = null

    fun hasGoogleSessionCookie(): Boolean {
        return try {
            containsGoogleSessionCookie(cookieProvider())
        } catch (_: Throwable) {
            false
        }
    }

    private fun requireGoogleCookie(): String {
        val cookie = cookieProvider()
        if (!containsGoogleSessionCookie(cookie)) {
            Log.w(TAG, "未检测到有效 Google 会话 Cookie: keys=${summarizeCookieKeys(cookie)}")
            throw BoqRpcError("尚未登录 Google 账号或登录态已过期", authRequired = true, statusCode = 401)
        }
        return cookie
    }

    private fun obtainClients(): Pair<OkHttpClient, OkHttpClient> {
        val port = getLocalProxyPort()?.takeIf { it in 1..65535 }
        val curUnary = cachedUnaryClient
        val curStream = cachedStreamClient
        if (curUnary != null && curStream != null && cachedProxyPort == port) {
            return curUnary to curStream
        }
        synchronized(clientLock) {
            val recheckPort = getLocalProxyPort()?.takeIf { it in 1..65535 }
            val u2 = cachedUnaryClient
            val s2 = cachedStreamClient
            if (u2 != null && s2 != null && cachedProxyPort == recheckPort) {
                return u2 to s2
            }

            // 代理端口变更时淘汰旧连接池中的失效空闲连接，防止复用到旧节点端口
            cachedUnaryClient?.connectionPool?.evictAll()

            val proxy = if (recheckPort != null) {
                Proxy(Proxy.Type.HTTP, InetSocketAddress("127.0.0.1", recheckPort))
            } else {
                Proxy.NO_PROXY
            }
            val pool = ConnectionPool(6, 5, TimeUnit.MINUTES)
            val baseClient = OkHttpClient.Builder()
                .proxy(proxy)
                .connectionPool(pool)
                .protocols(listOf(Protocol.HTTP_2, Protocol.HTTP_1_1))
                .connectTimeout(20, TimeUnit.SECONDS)
                .writeTimeout(20, TimeUnit.SECONDS)
                .readTimeout(25, TimeUnit.SECONDS)
                .pingInterval(30, TimeUnit.SECONDS)
                .followRedirects(false)
                .followSslRedirects(false)
                .retryOnConnectionFailure(true)
                .build()

            // OkHttp newBuilder 自动共享同一 ConnectionPool 与 Dispatcher，确保流式与一元复用同一条 HTTP/2 连接
            val streamClient = baseClient.newBuilder()
                .readTimeout(0, TimeUnit.MILLISECONDS)
                .build()

            cachedProxyPort = recheckPort
            cachedUnaryClient = baseClient
            cachedStreamClient = streamClient
            return baseClient to streamClient
        }
    }

    private fun buildHeaders(cookie: String, isStreaming: Boolean?): Map<String, String> {
        val headers = LinkedHashMap<String, String>()
        headers["Content-Type"] = "application/json+protobuf"
        headers["User-Agent"] = AppConstants.DEFAULT_ANDROID_CHROME_UA
        headers["Accept-Language"] = "zh-CN,zh;q=0.9,en;q=0.8"
        headers["Sec-Fetch-Dest"] = "empty"
        headers["Sec-Fetch-Mode"] = "cors"
        headers["Sec-Fetch-Site"] = "same-origin"
        headers["X-User-Agent"] = "grpc-web-javascript/0.1"
        headers["X-Origin"] = BOQ_BASE_URL
        headers["X-Referer"] = BOQ_BASE_URL
        headers["Origin"] = BOQ_BASE_URL
        headers["Referer"] = "$BOQ_BASE_URL/"
        headers["Cookie"] = cookie
        headers["Accept"] = "*/*"

        val authHeader = buildGoogleFirstPartyAuthHeader(cookie, BOQ_BASE_URL)
        if (authHeader.isNotEmpty()) {
            headers["Authorization"] = authHeader
            headers["X-Goog-AuthUser"] = "0"
        }
        headers["X-Goog-Api-Key"] = BOQ_PUBLIC_API_KEY
        headers[ANTIGRAVITY_TEST_HEADER_KEY] = "true"
        if (isStreaming != null) {
            headers["x-is-streaming"] = if (isStreaming) "true" else "false"
            headers["x-jetski-remote-control-user-agent"] = AppConstants.ANTIGRAVITY_REMOTE_UA
        }
        return headers
    }

    override suspend fun listInstances(): List<RemoteInstance> {
        val cookie = requireGoogleCookie()
        val url = "${BOQ_BASE_URL}${RPC_SERVICE_PATH}ListInstances"
        val body = buildListInstancesBody()
        val t0 = System.currentTimeMillis()
        val (rawText, protoName) = postJsonText(url, body, cookie, isStreaming = null, timeoutMs = 20_000)
        val elapsed = System.currentTimeMillis() - t0
        return try {
            val list = parseListInstancesResponse(rawText)
            val descList = list.joinToString(", ") { "${it.name}(${it.status})" }
            Log.i(
                TAG,
                "ListInstances 成功: count=${list.size}, proto=$protoName, cost=${elapsed}ms, hosts=[$descList], cookieKeys=${summarizeCookieKeys(cookie)}"
            )
            list
        } catch (t: Throwable) {
            throw BoqRpcError("解析主机列表失败：${t.message ?: t.javaClass.simpleName}", authRequired = false, statusCode = 200)
        }
    }

    override suspend fun unaryRpc(instanceUuid: String, rpcPath: String, requestBytes: ByteArray): ByteArray {
        val cookie = requireGoogleCookie()
        val shortName = extractRpcShortName(rpcPath)
        val encodedName = URLEncoder.encode(shortName, "UTF-8")
        val url = "${BOQ_BASE_URL}${RPC_SERVICE_PATH}ProxyCommand?\$unique=$encodedName"
        val body = buildProxyCommandBody(
            instanceUuid = instanceUuid,
            rpcPath = rpcPath,
            payloadBytes = requestBytes,
            isStreaming = false,
            userAgent = AppConstants.ANTIGRAVITY_REMOTE_UA
        )
        val t0 = System.currentTimeMillis()
        val (rawText, protoName) = postJsonText(url, body, cookie, isStreaming = false, timeoutMs = 30_000)
        val elapsed = System.currentTimeMillis() - t0
        return try {
            val decoded = parseProxyCommandResponse(rawText)
            Log.i(TAG, "ProxyCommand 成功 ($shortName): proto=$protoName, cost=${elapsed}ms, payloadBytes=${decoded.payload.size}")
            decoded.payload
        } catch (t: Throwable) {
            throw BoqRpcError(
                "解析指令响应失败 ($shortName)：${t.message ?: t.javaClass.simpleName}",
                authRequired = false,
                statusCode = 200
            )
        }
    }

    override fun openStreamRpc(
        instanceUuid: String,
        rpcPath: String,
        requestBytes: ByteArray,
        callbacks: StreamCallbacks
    ): StreamHandle {
        val cookie = try {
            requireGoogleCookie()
        } catch (err: BoqRpcError) {
            mainHandler.post { callbacks.onError(err) }
            return object : StreamHandle {
                override fun cancel() {}
            }
        }

        val shortName = extractRpcShortName(rpcPath)
        val encodedName = URLEncoder.encode(shortName, "UTF-8")
        val url = "${BOQ_BASE_URL}${RPC_SERVICE_PATH}StreamProxyCommand?\$unique=$encodedName"
        val framedRequest = encodeConnectFrame(requestBytes, CONNECT_FLAG_DATA)
        val body = buildProxyCommandBody(
            instanceUuid = instanceUuid,
            rpcPath = rpcPath,
            payloadBytes = framedRequest,
            isStreaming = true,
            userAgent = AppConstants.ANTIGRAVITY_REMOTE_UA
        )

        val cancelled = AtomicBoolean(false)
        val callRef = AtomicReference<Call?>(null)
        val tOpen = System.currentTimeMillis()

        val job = streamScope.launch {
            var streamErrorMessage: String? = null
            val frameDecoder = ConnectFrameDecoder()
            var loggedFirstData = false
            var loggedFirstFrame = false
            val errorPreview = StringBuilder()

            val jsonParser = BoqStreamJsonParser(
                onFrame = { decoded ->
                    if (cancelled.get() || decoded.payload.isEmpty()) return@BoqStreamJsonParser
                    val frames = frameDecoder.push(decoded.payload)
                    for (frame in frames) {
                        if (frame.flags == CONNECT_FLAG_DATA) {
                            if (!loggedFirstFrame) {
                                loggedFirstFrame = true
                                Log.i(
                                    TAG,
                                    "Boq 流首帧解出 ($shortName): protoBytes=${frame.payload.size}, elapsed=${System.currentTimeMillis() - tOpen}ms"
                                )
                            }
                            val msgBytes = frame.payload
                            mainHandler.post {
                                if (!cancelled.get()) {
                                    callbacks.onMessage(msgBytes)
                                }
                            }
                        } else if (frame.flags == CONNECT_FLAG_END_STREAM) {
                            val endErr = parseConnectEndError(frame.payload)
                            if (endErr != null) {
                                streamErrorMessage = endErr
                            }
                        }
                    }
                },
                onStatus = { status ->
                    if (status.code != 0) {
                        streamErrorMessage = status.message.ifEmpty { "gRPC error ${status.code}" }
                    }
                }
            )

            try {
                val (_, streamClient) = obtainClients()
                val reqBuilder = Request.Builder()
                    .url(url)
                    .post(body.toRequestBody(JSON_PROTO_MEDIA_TYPE))
                for ((k, v) in buildHeaders(cookie, isStreaming = true)) {
                    reqBuilder.header(k, v)
                }

                val call = streamClient.newCall(reqBuilder.build())
                callRef.set(call)
                if (cancelled.get()) {
                    call.cancel()
                    return@launch
                }

                call.execute().use { resp ->
                    val httpCode = resp.code
                    val protoName = resp.protocol.toString()
                    val locationHeader = resp.header("Location").orEmpty().lowercase()
                    val contentType = resp.header("Content-Type").orEmpty().lowercase()
                    val receivedHeaderAuthError = locationHeader.contains("accounts.google.") ||
                        contentType.contains("text/html")

                    val rawStream = resp.body?.byteStream()
                    if (rawStream != null) {
                        val buf = ByteArray(8192)
                        while (!cancelled.get()) {
                            val readCount = rawStream.read(buf)
                            if (readCount < 0) break
                            if (readCount == 0) continue
                            val slice = buf.copyOfRange(0, readCount)
                            if (errorPreview.length < 512) {
                                val take = minOf(readCount, 512 - errorPreview.length)
                                errorPreview.append(utf8Decode(buf.copyOfRange(0, take)))
                            }
                            if (!loggedFirstData) {
                                loggedFirstData = true
                                Log.i(
                                    TAG,
                                    "Boq 流收到首包数据 ($shortName): proto=$protoName, bytes=$readCount, ttfb=${System.currentTimeMillis() - tOpen}ms"
                                )
                            }
                            if (httpCode in 200..299 && !receivedHeaderAuthError) {
                                jsonParser.pushBytes(slice)
                            }
                        }
                    }
                    if (httpCode in 200..299 && !receivedHeaderAuthError && !cancelled.get()) {
                        jsonParser.finish()
                    }
                    if (cancelled.get()) return@launch

                    val previewStr = errorPreview.toString()
                    val lowerPreview = previewStr.lowercase()
                    val isAuthFailure = receivedHeaderAuthError ||
                        httpCode == 401 ||
                        httpCode == 302 ||
                        httpCode == 303 ||
                        looksLikeLoginHtml(previewStr) ||
                        (httpCode == 403 && !lowerPreview.contains("api key") && !lowerPreview.contains("unregistered"))

                    if (isAuthFailure) {
                        Log.w(
                            TAG,
                            "Boq 流鉴权失败 ($shortName): HTTP $httpCode, hasAuth=${hasSapisidCookie(cookie)}, cookieKeys=${summarizeCookieKeys(cookie)}"
                        )
                        mainHandler.post {
                            if (!cancelled.get()) {
                                callbacks.onError(BoqRpcError("Google 登录态已过期，请重新登录", authRequired = true, statusCode = httpCode))
                            }
                        }
                        return@launch
                    }

                    if (httpCode !in 200..299) {
                        Log.w(
                            TAG,
                            "Boq 流响应异常 ($shortName): HTTP $httpCode, hasAuth=${hasSapisidCookie(cookie)}, preview=${previewStr.take(280)}"
                        )
                        mainHandler.post {
                            if (!cancelled.get()) {
                                callbacks.onError(BoqRpcError("中继流响应异常 (HTTP $httpCode)", authRequired = false, statusCode = httpCode))
                            }
                        }
                        return@launch
                    }

                    val errMsg = streamErrorMessage
                    if (errMsg != null) {
                        Log.w(TAG, "Boq 流业务错误 ($shortName): $errMsg, preview=${previewStr.take(280)}")
                        val isAuth = errMsg.lowercase().contains("unauthenticated")
                        mainHandler.post {
                            if (!cancelled.get()) {
                                callbacks.onError(BoqRpcError(errMsg, authRequired = isAuth, statusCode = httpCode))
                            }
                        }
                        return@launch
                    }

                    mainHandler.post {
                        if (!cancelled.get()) {
                            callbacks.onClose()
                        }
                    }
                }
            } catch (t: Throwable) {
                if (cancelled.get()) return@launch
                val msg = t.message ?: t.javaClass.simpleName
                Log.w(TAG, "流请求异常 ($shortName): $msg")
                mainHandler.post {
                    if (!cancelled.get()) {
                        callbacks.onError(BoqRpcError("流连接中断：$msg", authRequired = false, statusCode = 0))
                    }
                }
            } finally {
                callRef.set(null)
            }
        }

        return object : StreamHandle {
            override fun cancel() {
                if (cancelled.compareAndSet(false, true)) {
                    callRef.getAndSet(null)?.cancel()
                    job.cancel()
                }
            }
        }
    }

    private suspend fun postJsonText(
        url: String,
        body: String,
        cookie: String,
        isStreaming: Boolean?,
        timeoutMs: Int
    ): Pair<String, String> = withContext(Dispatchers.IO) {
        try {
            val (baseUnary, _) = obtainClients()
            val callClient = if (timeoutMs == 25_000) {
                baseUnary
            } else {
                baseUnary.newBuilder()
                    .readTimeout(timeoutMs.toLong(), TimeUnit.MILLISECONDS)
                    .build()
            }
            val reqBuilder = Request.Builder()
                .url(url)
                .post(body.toRequestBody(JSON_PROTO_MEDIA_TYPE))
            for ((k, v) in buildHeaders(cookie, isStreaming)) {
                reqBuilder.header(k, v)
            }

            callClient.newCall(reqBuilder.build()).execute().use { resp ->
                val code = resp.code
                val protoName = resp.protocol.toString()
                val rawText = resp.body?.string().orEmpty()
                val lowerRaw = rawText.lowercase()
                val locationHeader = resp.header("Location").orEmpty().lowercase()

                val isAuthFailure = code == 401 ||
                    code == 302 ||
                    code == 303 ||
                    locationHeader.contains("accounts.google.") ||
                    looksLikeLoginHtml(rawText) ||
                    (code == 403 && !lowerRaw.contains("api key") && !lowerRaw.contains("unregistered"))

                if (isAuthFailure) {
                    Log.w(
                        TAG,
                        "Boq HTTP $code ($url) hasAuth=${hasSapisidCookie(cookie)} cookieKeys=${summarizeCookieKeys(cookie)} body=${rawText.take(260)}"
                    )
                    throw BoqRpcError("Google 登录态已失效，请重新登录", authRequired = true, statusCode = code)
                }
                if (code !in 200..299) {
                    Log.w(
                        TAG,
                        "Boq HTTP $code ($url) hasAuth=${hasSapisidCookie(cookie)} cookieKeys=${summarizeCookieKeys(cookie)} body=${rawText.take(260)}"
                    )
                    throw BoqRpcError("中继请求失败 (HTTP $code)", authRequired = false, statusCode = code)
                }
                rawText to protoName
            }
        } catch (err: BoqRpcError) {
            throw err
        } catch (io: IOException) {
            throw BoqRpcError("网络请求失败：${io.message ?: io.javaClass.simpleName}", authRequired = false, statusCode = 0)
        } catch (t: Throwable) {
            throw BoqRpcError("网络请求失败：${t.message ?: t.javaClass.simpleName}", authRequired = false, statusCode = 0)
        }
    }

    suspend fun fetchImageBytes(imageUrl: String): ByteArray? = withContext(Dispatchers.IO) {
        val rawInput = imageUrl.trim()
        if (rawInput.isEmpty()) return@withContext null
        if (rawInput.startsWith("data:", ignoreCase = true)) {
            val commaIdx = rawInput.indexOf(',')
            if (commaIdx <= 0 || commaIdx >= rawInput.length - 1) return@withContext null
            val header = rawInput.substring(0, commaIdx)
            if (!header.contains("base64", ignoreCase = true)) return@withContext null
            val decoded = base64Decode(rawInput.substring(commaIdx + 1))
            return@withContext if (decoded.isEmpty() || decoded.size > 2 * 1024 * 1024) null else decoded
        }
        val cleanUrl = when {
            rawInput.startsWith("//") -> "https:$rawInput"
            rawInput.startsWith("http://", ignoreCase = true) -> "https://" + rawInput.substring(7)
            rawInput.startsWith("https://", ignoreCase = true) -> rawInput
            else -> return@withContext null
        }
        try {
            val (baseUnary, _) = obtainClients()
            val imgClient = baseUnary.newBuilder()
                .readTimeout(12, TimeUnit.SECONDS)
                .followRedirects(true)
                .followSslRedirects(true)
                .build()
            val req = Request.Builder()
                .url(cleanUrl)
                .header("User-Agent", AppConstants.DEFAULT_ANDROID_CHROME_UA)
                .header("Accept", "image/avif,image/webp,image/apng,image/*,*/*;q=0.8")
                .get()
                .build()
            imgClient.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) {
                    Log.w(TAG, "fetchImageBytes HTTP 非 2xx: code=${resp.code}")
                    return@withContext null
                }
                val raw = resp.body?.bytes() ?: return@withContext null
                if (raw.isEmpty() || raw.size > 2 * 1024 * 1024) null else raw
            }
        } catch (t: Throwable) {
            Log.w(TAG, "fetchImageBytes 请求异常: ${t.javaClass.simpleName}")
            null
        }
    }

    fun close() {
        streamScope.cancel()
        cachedUnaryClient?.connectionPool?.evictAll()
    }

    companion object {
        fun warmUpCookieCache() {
            try {
                CookieManager.getInstance().getCookie(BOQ_BASE_URL)
            } catch (_: Throwable) {
            }
        }

        fun fetchAndroidWebCookie(): String {
            return try {
                CookieManager.getInstance().getCookie(BOQ_BASE_URL).orEmpty()
            } catch (_: Throwable) {
                ""
            }
        }

        fun containsGoogleSessionCookie(rawCookie: String): Boolean {
            if (rawCookie.isBlank()) return false
            return rawCookie.contains("SID=") ||
                rawCookie.contains("__Secure-1PSID=") ||
                rawCookie.contains("__Secure-3PSID=") ||
                rawCookie.contains("APISID=")
        }

        private fun hasSapisidCookie(cookie: String): Boolean {
            return cookie.contains("SAPISID=") ||
                cookie.contains("__Secure-1PAPISID=") ||
                cookie.contains("__Secure-3PAPISID=")
        }

        private fun summarizeCookieKeys(cookie: String): String {
            if (cookie.isBlank()) return "empty(0)"
            val keys = cookie.split(';')
                .mapNotNull { part ->
                    val trimmed = part.trim()
                    if (trimmed.isEmpty()) return@mapNotNull null
                    val eqIdx = trimmed.indexOf('=')
                    val key = if (eqIdx > 0) trimmed.substring(0, eqIdx).trim() else trimmed
                    key.ifEmpty { null }
                }
            return "${keys.size}个[${keys.joinToString(",")}]"
        }

        private fun extractRpcShortName(rpcPath: String): String {
            val idx = rpcPath.lastIndexOf('/')
            return if (idx >= 0 && idx + 1 < rpcPath.length) rpcPath.substring(idx + 1) else "UnknownRpc"
        }

        private fun looksLikeLoginHtml(text: String): Boolean {
            val head = text.take(512).lowercase()
            return head.contains("<!doctype html") ||
                head.contains("<html") ||
                head.contains("accounts.google.") ||
                head.contains("service=antigravity")
        }

        fun clearGoogleCookies() {
            try {
                val cm = CookieManager.getInstance()
                cm.removeAllCookies(null)
                cm.flush()
            } catch (_: Throwable) {
            }
        }
    }
}
