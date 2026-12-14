package top.pengyg.antiproxy.speech

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import okhttp3.Request
import org.apache.commons.compress.archivers.tar.TarArchiveInputStream
import org.apache.commons.compress.compressors.bzip2.BZip2CompressorInputStream
import java.io.BufferedInputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.net.InetSocketAddress
import java.net.Proxy
import java.util.Locale
import java.util.concurrent.TimeUnit

/**
 * Sherpa-ONNX 离线模型下载阶段
 */
enum class SherpaDownloadPhase {
    IDLE,
    DOWNLOADING,
    EXTRACTING,
    COMPLETED,
    FAILED
}

/**
 * Sherpa-ONNX 离线语音模型按需下载、解压校验与本地存储管理器
 *
 * 模型不会打包进 APK，仅在用户首次确认或于设置页主动触发时按需下载至应用私有目录，
 * 支持自动复用内置 Xray 本地代理端口与直连自适应，支持取消与一键删除释放空间。
 */
class SherpaModelManager(
    context: Context,
    private val getLocalProxyPort: () -> Int,
    private val onModelRemoved: (String) -> Unit = {}
) {
    private val appContext = context.applicationContext
    private val rootDir = File(appContext.filesDir, "sherpa-models")
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    private var downloadJob: Job? = null

    var installedModelIds by mutableStateOf<Set<String>>(emptySet())
        private set
    var installedSizesBytes by mutableStateOf<Map<String, Long>>(emptyMap())
        private set
    var activeDownloadModelId by mutableStateOf<String?>(null)
        private set
    var downloadPhase by mutableStateOf(SherpaDownloadPhase.IDLE)
        private set
    var downloadProgress by mutableFloatStateOf(0f)
        private set
    var downloadedBytes by mutableLongStateOf(0L)
        private set
    var totalBytes by mutableLongStateOf(0L)
        private set
    var statusMessage by mutableStateOf("")
        private set
    var errorMessage by mutableStateOf<String?>(null)
        private set

    init {
        refreshInstalledModels()
    }

    val isDownloading: Boolean
        get() = downloadPhase == SherpaDownloadPhase.DOWNLOADING ||
            downloadPhase == SherpaDownloadPhase.EXTRACTING

    fun getModelDir(modelId: String): File = File(rootDir, modelId)

    fun isModelInstalled(modelId: String): Boolean {
        val spec = SherpaModelCatalog.findById(modelId)
        return installedModelIds.contains(spec.id) &&
            SherpaModelCatalog.isModelDirectoryReady(getModelDir(spec.id), spec)
    }

    fun hasAnyInstalledModel(): Boolean = installedModelIds.isNotEmpty()

    fun refreshInstalledModels() {
        val ready = linkedSetOf<String>()
        val sizes = linkedMapOf<String, Long>()
        for (spec in SherpaModelCatalog.MODELS) {
            val dir = getModelDir(spec.id)
            if (SherpaModelCatalog.isModelDirectoryReady(dir, spec)) {
                ready.add(spec.id)
                sizes[spec.id] = computeDirectorySize(dir)
            }
        }
        installedModelIds = ready
        installedSizesBytes = sizes
    }

    /**
     * 按需下载并解压指定模型；如当前正在下载则忽略重复触发
     */
    fun startDownload(
        modelId: String,
        onCompleted: ((Boolean, String) -> Unit)? = null
    ) {
        val spec = SherpaModelCatalog.findById(modelId)
        if (isDownloading) return

        if (isModelInstalled(spec.id)) {
            downloadPhase = SherpaDownloadPhase.COMPLETED
            statusMessage = "模型已就绪"
            errorMessage = null
            onCompleted?.invoke(true, "模型已就绪")
            return
        }

        activeDownloadModelId = spec.id
        downloadPhase = SherpaDownloadPhase.DOWNLOADING
        downloadProgress = 0f
        downloadedBytes = 0L
        totalBytes = spec.approximateSizeMb * 1024L * 1024L
        statusMessage = "正在连接模型下载源..."
        errorMessage = null

        downloadJob = scope.launch {
            val result = runCatching {
                downloadAndExtractInternal(spec)
            }
            result.onSuccess {
                refreshInstalledModels()
                activeDownloadModelId = null
                downloadPhase = SherpaDownloadPhase.COMPLETED
                downloadProgress = 1f
                statusMessage = "${spec.displayName} 已就绪"
                errorMessage = null
                onCompleted?.invoke(true, "${spec.displayName} 下载完成，已启用离线识别")
            }.onFailure { err ->
                if (err is CancellationException) {
                    activeDownloadModelId = null
                    downloadPhase = SherpaDownloadPhase.IDLE
                    downloadProgress = 0f
                    statusMessage = "已取消下载"
                    errorMessage = null
                } else {
                    val msg = err.message?.takeIf { it.isNotBlank() } ?: "模型下载失败，请检查网络或代理状态"
                    activeDownloadModelId = null
                    downloadPhase = SherpaDownloadPhase.FAILED
                    statusMessage = msg
                    errorMessage = msg
                    onCompleted?.invoke(false, msg)
                }
            }
        }
    }

    fun cancelDownload() {
        downloadJob?.cancel()
        downloadJob = null
        activeDownloadModelId = null
        downloadPhase = SherpaDownloadPhase.IDLE
        downloadProgress = 0f
        statusMessage = "已取消下载"
        errorMessage = null
    }

    fun deleteModel(modelId: String): Boolean {
        val spec = SherpaModelCatalog.findById(modelId)
        if (activeDownloadModelId == spec.id && isDownloading) {
            cancelDownload()
        }
        onModelRemoved(spec.id)
        val dir = getModelDir(spec.id)
        val deleted = if (dir.exists()) dir.deleteRecursively() else true
        refreshInstalledModels()
        if (downloadPhase == SherpaDownloadPhase.COMPLETED && !isModelInstalled(spec.id)) {
            downloadPhase = SherpaDownloadPhase.IDLE
            statusMessage = ""
        }
        return deleted
    }

    private suspend fun downloadAndExtractInternal(spec: SherpaModelSpec) = withContext(Dispatchers.IO) {
        if (!rootDir.exists()) {
            rootDir.mkdirs()
        }
        val archiveFile = File(rootDir, "${spec.id}.tar.bz2.part")
        val stagingDir = File(rootDir, "${spec.id}.staging")
        val finalDir = getModelDir(spec.id)

        try {
            if (archiveFile.exists()) archiveFile.delete()
            if (stagingDir.exists()) stagingDir.deleteRecursively()

            val localPort = runCatching { getLocalProxyPort() }.getOrDefault(0)
            var downloadedOk = false
            var lastError: Throwable? = null

            // 优先走当前活跃代理端口，若无代理或代理失败则回退直连
            val proxyCandidates = buildList {
                if (localPort > 0) add(localPort)
                add(0)
            }
            for (port in proxyCandidates) {
                currentCoroutineContext().ensureActive()
                try {
                    withContext(Dispatchers.Main.immediate) {
                        statusMessage = if (port > 0) "正在经由代理通道下载模型..." else "正在直连下载模型..."
                    }
                    executeHttpDownload(spec.archiveUrl, archiveFile, port)
                    downloadedOk = true
                    break
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Throwable) {
                    lastError = e
                    archiveFile.delete()
                }
            }
            if (!downloadedOk) {
                throw lastError ?: IllegalStateException("无法连接模型下载地址")
            }

            currentCoroutineContext().ensureActive()
            withContext(Dispatchers.Main.immediate) {
                downloadPhase = SherpaDownloadPhase.EXTRACTING
                statusMessage = "正在解压并校验离线模型..."
            }

            stagingDir.mkdirs()
            extractTarBz2Safely(archiveFile, stagingDir)

            if (!SherpaModelCatalog.isModelDirectoryReady(stagingDir, spec)) {
                throw IllegalStateException("模型文件校验不完整，请重试下载")
            }

            if (finalDir.exists()) {
                finalDir.deleteRecursively()
            }
            if (!stagingDir.renameTo(finalDir)) {
                stagingDir.copyRecursively(finalDir, overwrite = true)
                stagingDir.deleteRecursively()
            }
        } finally {
            runCatching { if (archiveFile.exists()) archiveFile.delete() }
            runCatching { if (stagingDir.exists()) stagingDir.deleteRecursively() }
        }
    }

    private suspend fun executeHttpDownload(url: String, outputFile: File, proxyPort: Int) {
        val builder = OkHttpClient.Builder()
            .connectTimeout(25, TimeUnit.SECONDS)
            .readTimeout(60, TimeUnit.SECONDS)
            .followRedirects(true)
            .followSslRedirects(true)
        if (proxyPort > 0) {
            builder.proxy(Proxy(Proxy.Type.HTTP, InetSocketAddress("127.0.0.1", proxyPort)))
        }
        val client = builder.build()
        val request = Request.Builder()
            .url(url)
            .header("User-Agent", "AntigravityAndroid/1.1 SherpaDownloader")
            .build()

        client.newCall(request).execute().use { response ->
            if (!response.isSuccessful) {
                throw IllegalStateException("模型源响应异常（HTTP ${response.code}）")
            }
            val body = response.body ?: throw IllegalStateException("模型下载响应体为空")
            val contentLength = body.contentLength()
            var received = 0L
            var lastUiUpdateMs = 0L

            withContext(Dispatchers.Main.immediate) {
                if (contentLength > 0L) {
                    totalBytes = contentLength
                }
                downloadedBytes = 0L
                downloadProgress = 0f
            }

            body.byteStream().use { input ->
                FileOutputStream(outputFile).use { output ->
                    val buffer = ByteArray(64 * 1024)
                    while (true) {
                        currentCoroutineContext().ensureActive()
                        val read = input.read(buffer)
                        if (read <= 0) break
                        output.write(buffer, 0, read)
                        received += read

                        val now = System.currentTimeMillis()
                        if (now - lastUiUpdateMs >= 120L) {
                            lastUiUpdateMs = now
                            val currentTotal = if (contentLength > 0L) contentLength else totalBytes.coerceAtLeast(received)
                            val fraction = if (currentTotal > 0L) {
                                (received.toFloat() / currentTotal.toFloat()).coerceIn(0f, 0.99f)
                            } else {
                                0f
                            }
                            withContext(Dispatchers.Main.immediate) {
                                downloadedBytes = received
                                totalBytes = currentTotal
                                downloadProgress = fraction
                                statusMessage = "正在下载 ${formatBytes(received)} / ${formatBytes(currentTotal)}"
                            }
                        }
                    }
                    output.flush()
                }
            }

            withContext(Dispatchers.Main.immediate) {
                downloadedBytes = received
                if (contentLength > 0L) totalBytes = contentLength
                downloadProgress = 1f
            }
        }
    }

    private suspend fun extractTarBz2Safely(archiveFile: File, destDir: File) {
        BufferedInputStream(FileInputStream(archiveFile), 64 * 1024).use { fileIn ->
            BZip2CompressorInputStream(fileIn).use { bzIn ->
                TarArchiveInputStream(bzIn).use { tarIn ->
                    val buffer = ByteArray(64 * 1024)
                    while (true) {
                        currentCoroutineContext().ensureActive()
                        val entry = tarIn.nextEntry ?: break
                        if (entry.isDirectory) continue
                        val target = SherpaModelCatalog.resolveSafeExtractionTarget(destDir, entry.name)
                            ?: continue
                        target.parentFile?.let { parent ->
                            if (!parent.exists()) parent.mkdirs()
                        }
                        FileOutputStream(target).use { out ->
                            while (true) {
                                currentCoroutineContext().ensureActive()
                                val len = tarIn.read(buffer)
                                if (len <= 0) break
                                out.write(buffer, 0, len)
                            }
                        }
                    }
                }
            }
        }
    }

    private fun computeDirectorySize(dir: File): Long {
        if (!dir.exists()) return 0L
        return dir.walkTopDown().filter { it.isFile }.sumOf { it.length() }
    }

    companion object {
        fun formatBytes(bytes: Long): String {
            if (bytes <= 0L) return "0 MB"
            val mb = bytes / (1024.0 * 1024.0)
            return if (mb >= 100.0) {
                String.format(Locale.US, "%.0f MB", mb)
            } else {
                String.format(Locale.US, "%.1f MB", mb)
            }
        }
    }
}
