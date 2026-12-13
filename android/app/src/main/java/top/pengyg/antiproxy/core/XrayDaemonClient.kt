package top.pengyg.antiproxy.core

import android.content.Context
import android.net.ConnectivityManager
import android.util.Log
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedReader
import java.io.BufferedWriter
import java.io.File
import java.io.InputStreamReader
import java.io.OutputStreamWriter
import java.net.Inet6Address
import java.nio.charset.StandardCharsets

/**
 * 原生纯 Go 守护二进制 (libxraydaemon.so) 进程管理与 JSON-RPC over stdin/stdout 通信客户端
 */
class XrayDaemonClient(context: Context) {
    private val appContext = context.applicationContext
    private val mutex = Mutex()

    @Volatile
    private var process: Process? = null
    private var writer: BufferedWriter? = null
    private var reader: BufferedReader? = null
    private var lastDnsSignature: String = ""

    /**
     * 串行调用 libxraydaemon.so，内置崩溃自愈与活跃网络 DNS 同步
     */
    suspend fun invoke(method: String, payload: JSONObject? = null, timeoutMs: Long = 15_000L): String {
        return mutex.withLock {
            withContext(Dispatchers.IO) {
                val needDnsSync = method == "runXray" || method == "pingBatch" || method == "testXray"
                val wasRunning = isProcessAlive()
                ensureProcessStartedLocked()

                if (needDnsSync && wasRunning) {
                    syncActiveDnsIfChangedLocked()
                }

                val reqObj = JSONObject().apply {
                    put("apiVersion", 3)
                    put("method", method)
                    if (payload != null) {
                        put("payload", payload)
                    }
                }
                val reqLine = reqObj.toString()

                val rawResp = try {
                    withTimeout(timeoutMs) {
                        writeAndReadLineLocked(reqLine)
                    }
                } catch (t: Throwable) {
                    Log.w(TAG, "调用 [$method] 失败，重建守护进程: ${t.message}")
                    destroyProcessLocked()
                    if (t.message?.contains("Timed out") == true) {
                        throw IllegalStateException("代理核心响应超时（$method）", t)
                    }
                    throw t
                }
                rawResp
            }
        }
    }

    /**
     * 优雅关闭后台守护进程
     */
    suspend fun shutdown() {
        mutex.withLock {
            withContext(Dispatchers.IO) {
                try {
                    if (isProcessAlive()) {
                        val stopReq = JSONObject().apply {
                            put("apiVersion", 3)
                            put("method", "stopXray")
                        }.toString()
                        withTimeout(1500L) {
                            writeAndReadLineLocked(stopReq)
                        }
                    }
                } catch (_: Throwable) {
                    // 忽略关闭期异常
                } finally {
                    destroyProcessLocked()
                }
            }
        }
    }

    fun destroyBlocking() {
        destroyProcessLocked()
    }

    private fun isProcessAlive(): Boolean {
        val p = process ?: return false
        return try {
            p.isAlive
        } catch (_: Throwable) {
            false
        }
    }

    private fun ensureProcessStartedLocked() {
        if (isProcessAlive() && writer != null && reader != null) return
        destroyProcessLocked()

        val binary = File(appContext.applicationInfo.nativeLibraryDir, DAEMON_BINARY_NAME)
        if (!binary.exists()) {
            throw IllegalStateException("未找到内置代理核心文件：${binary.absolutePath}")
        }
        if (!binary.canExecute()) {
            binary.setExecutable(true, true)
        }

        val dnsList = collectActiveDnsServers()
        lastDnsSignature = dnsList.joinToString(",")

        val pb = ProcessBuilder(binary.absolutePath)
        pb.environment()["AGY_DNS_SERVERS"] = lastDnsSignature
        pb.environment()["SSL_CERT_DIR"] = "/apex/com.android.conscrypt/cacerts:/system/etc/security/cacerts"
        pb.redirectErrorStream(false)

        val started = pb.start()
        process = started
        writer = BufferedWriter(OutputStreamWriter(started.outputStream, StandardCharsets.UTF_8))
        reader = BufferedReader(InputStreamReader(started.inputStream, StandardCharsets.UTF_8))

        // 后台消费 stderr 日志，避免缓冲区满阻塞子进程
        val errStream = started.errorStream
        Thread({
            try {
                BufferedReader(InputStreamReader(errStream, StandardCharsets.UTF_8)).use { errReader ->
                    while (true) {
                        val line = errReader.readLine() ?: break
                        if (line.isNotBlank()) {
                            Log.d(TAG, line)
                        }
                    }
                }
            } catch (_: Throwable) {
                // 进程结束退出线程
            }
        }, "xray-daemon-stderr").apply {
            isDaemon = true
            start()
        }
    }

    private fun syncActiveDnsIfChangedLocked() {
        val dnsList = collectActiveDnsServers()
        val sig = dnsList.joinToString(",")
        if (sig == lastDnsSignature || sig.isEmpty()) return

        val payload = JSONObject().apply {
            val arr = JSONArray()
            dnsList.forEach { arr.put(it) }
            put("servers", arr)
        }
        val reqLine = JSONObject().apply {
            put("apiVersion", 3)
            put("method", "updateDns")
            put("payload", payload)
        }.toString()

        try {
            writeAndReadLineLocked(reqLine)
            lastDnsSignature = sig
        } catch (_: Throwable) {
            // 忽略非致命同步失败
        }
    }

    private fun writeAndReadLineLocked(reqLine: String): String {
        val w = writer ?: throw IllegalStateException("守护进程写入通道未就绪")
        val r = reader ?: throw IllegalStateException("守护进程读取通道未就绪")
        w.write(reqLine)
        w.write("\n")
        w.flush()
        val resp = r.readLine() ?: throw IllegalStateException("代理核心进程意外退出")
        return resp
    }

    private fun destroyProcessLocked() {
        try {
            writer?.close()
        } catch (_: Throwable) {
        }
        try {
            reader?.close()
        } catch (_: Throwable) {
        }
        try {
            process?.destroyForcibly()
        } catch (_: Throwable) {
        }
        writer = null
        reader = null
        process = null
    }

    private fun collectActiveDnsServers(): List<String> {
        val out = mutableListOf<String>()
        try {
            val cm = appContext.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            val network = cm?.activeNetwork
            val linkProps = if (network != null) cm.getLinkProperties(network) else null
            linkProps?.dnsServers?.forEach { addr ->
                val raw = addr.hostAddress?.substringBefore('%')?.trim().orEmpty()
                if (raw.isNotEmpty()) {
                    val formatted = if (addr is Inet6Address || raw.contains(':')) {
                        "[$raw]:53"
                    } else {
                        "$raw:53"
                    }
                    if (!out.contains(formatted)) {
                        out.add(formatted)
                    }
                }
            }
        } catch (_: Throwable) {
            // 权限或系统服务异常时交由兜底 DNS 处理
        }
        for (fb in DEFAULT_FALLBACK_DNS) {
            if (!out.contains(fb)) {
                out.add(fb)
            }
        }
        return out
    }

    companion object {
        private const val TAG = "AgyXrayDaemon"
        private const val DAEMON_BINARY_NAME = "libxraydaemon.so"
        private val DEFAULT_FALLBACK_DNS = listOf("223.5.5.5:53", "8.8.8.8:53", "1.1.1.1:53")
    }
}
