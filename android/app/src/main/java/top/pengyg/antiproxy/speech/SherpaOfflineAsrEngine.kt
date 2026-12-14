package top.pengyg.antiproxy.speech

import com.k2fsa.sherpa.onnx.FeatureConfig
import com.k2fsa.sherpa.onnx.OfflineModelConfig
import com.k2fsa.sherpa.onnx.OfflineParaformerModelConfig
import com.k2fsa.sherpa.onnx.OfflineRecognizer
import com.k2fsa.sherpa.onnx.OfflineRecognizerConfig
import com.k2fsa.sherpa.onnx.OfflineSenseVoiceModelConfig
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.io.File

/**
 * Sherpa-ONNX 本地离线语音识别推理引擎封装
 *
 * 采用懒加载与单实例缓存：仅在首次触发离线转写时将模型载入内存，
 * 切换或删除模型时自动释放底层 C++ ONNX Runtime 资源。
 */
class SherpaOfflineAsrEngine(
    private val modelManager: SherpaModelManager
) {
    private val lock = Mutex()
    private var loadedModelId: String? = null
    private var recognizer: OfflineRecognizer? = null

    /**
     * 对 16kHz 16-bit 单声道小端 PCM 录音执行离线转写
     */
    suspend fun transcribePcm16(
        modelId: String,
        pcmBytes: ByteArray,
        sampleRate: Int = 16000
    ): String = withContext(Dispatchers.Default) {
        val samples = SherpaModelCatalog.pcm16LeBytesToFloatSamples(pcmBytes)
        if (samples.isEmpty()) return@withContext ""

        lock.withLock {
            val activeRecognizer = ensureRecognizerLoadedLocked(modelId)
            val stream = activeRecognizer.createStream()
            try {
                stream.acceptWaveform(samples, sampleRate)
                activeRecognizer.decode(stream)
                activeRecognizer.getResult(stream).text.trim()
            } finally {
                runCatching { stream.release() }
            }
        }
    }

    /**
     * 当指定模型被删除或不再使用时释放内存与原生句柄
     */
    fun releaseIfLoaded(modelId: String? = null) {
        val shouldRelease = modelId == null || loadedModelId == modelId
        if (!shouldRelease) return
        val old = recognizer
        recognizer = null
        loadedModelId = null
        runCatching { old?.release() }
    }

    private fun ensureRecognizerLoadedLocked(modelId: String): OfflineRecognizer {
        val spec = SherpaModelCatalog.findById(modelId)
        val existing = recognizer
        if (existing != null && loadedModelId == spec.id) {
            return existing
        }

        // 释放旧模型实例
        runCatching { existing?.release() }
        recognizer = null
        loadedModelId = null

        val dir = modelManager.getModelDir(spec.id)
        if (!SherpaModelCatalog.isModelDirectoryReady(dir, spec)) {
            throw IllegalStateException("离线语音模型未下载，请先按需下载后再使用")
        }

        val modelPath = File(dir, spec.modelFileName).absolutePath
        val tokensPath = File(dir, spec.tokensFileName).absolutePath
        val cpuThreads = Runtime.getRuntime().availableProcessors().coerceIn(2, 4)

        val modelConfig = when (spec.architecture) {
            SherpaModelArchitecture.PARAFORMER -> OfflineModelConfig(
                paraformer = OfflineParaformerModelConfig(model = modelPath),
                tokens = tokensPath,
                numThreads = cpuThreads,
                debug = false,
                provider = "cpu"
            )
            SherpaModelArchitecture.SENSE_VOICE -> OfflineModelConfig(
                senseVoice = OfflineSenseVoiceModelConfig(
                    model = modelPath,
                    language = "auto",
                    useInverseTextNormalization = true
                ),
                tokens = tokensPath,
                numThreads = cpuThreads,
                debug = false,
                provider = "cpu"
            )
        }

        val config = OfflineRecognizerConfig(
            featConfig = FeatureConfig(
                sampleRate = 16000,
                featureDim = 80
            ),
            modelConfig = modelConfig,
            decodingMethod = "greedy_search"
        )

        val created = OfflineRecognizer(assetManager = null, config = config)
        recognizer = created
        loadedModelId = spec.id
        return created
    }
}
