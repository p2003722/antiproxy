package top.pengyg.antiproxy.speech

import java.io.File

/**
 * 语音输入识别引擎模式（可在「我的」与「设置」中随时切换）
 */
enum class VoiceRecognitionEngine(
    val id: String,
    val shortLabel: String,
    val fullTitle: String,
    val description: String
) {
    SHERPA_ONNX(
        id = "sherpa_onnx",
        shortLabel = "离线转写",
        fullTitle = "Sherpa-ONNX 本地离线识别",
        description = "端侧神经网络推理，无需系统语音服务，按需下载模型后完全离线秒转中英文"
    ),
    SYSTEM(
        id = "system",
        shortLabel = "系统识别",
        fullTitle = "系统语音识别",
        description = "调用手机系统自带 SpeechRecognizer 服务，不占用额外模型存储空间"
    ),
    AUDIO_CLIP(
        id = "audio_clip",
        shortLabel = "直发语音",
        fullTitle = "原生语音消息（WAV）",
        description = "直接录制 16kHz 清晰语音作为音频附件发送给远端智能体收听"
    );

    companion object {
        fun fromId(raw: String?): VoiceRecognitionEngine {
            return entries.firstOrNull { it.id == raw } ?: SHERPA_ONNX
        }
    }
}

/**
 * Sherpa-ONNX 模型架构类型
 */
enum class SherpaModelArchitecture {
    PARAFORMER,
    SENSE_VOICE
}

/**
 * 可按需下载的 Sherpa-ONNX 官方离线语音模型定义
 */
data class SherpaModelSpec(
    val id: String,
    val displayName: String,
    val badge: String,
    val description: String,
    val approximateSizeMb: Int,
    val archiveUrl: String,
    val architecture: SherpaModelArchitecture,
    val modelFileName: String = "model.int8.onnx",
    val tokensFileName: String = "tokens.txt"
)

/**
 * 官方内置模型目录与安全校验工具
 */
object SherpaModelCatalog {
    const val DEFAULT_MODEL_ID = "paraformer-zh-small"

    val MODELS: List<SherpaModelSpec> = listOf(
        SherpaModelSpec(
            id = "paraformer-zh-small",
            displayName = "Paraformer 中英轻量版",
            badge = "推荐",
            description = "体积小巧、启动飞快，适合中英日常技术对话离线转写",
            approximateSizeMb = 74,
            archiveUrl = "https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/sherpa-onnx-paraformer-zh-small-2024-03-09.tar.bz2",
            architecture = SherpaModelArchitecture.PARAFORMER,
            modelFileName = "model.int8.onnx",
            tokensFileName = "tokens.txt"
        ),
        SherpaModelSpec(
            id = "sense-voice-int8",
            displayName = "SenseVoice 多语标点版",
            badge = "高精度",
            description = "支持中/英/粤/日/韩自动识别与自动标点数字规整（ITN）",
            approximateSizeMb = 155,
            archiveUrl = "https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/sherpa-onnx-sense-voice-zh-en-ja-ko-yue-int8-2024-07-17.tar.bz2",
            architecture = SherpaModelArchitecture.SENSE_VOICE,
            modelFileName = "model.int8.onnx",
            tokensFileName = "tokens.txt"
        )
    )

    fun findById(id: String?): SherpaModelSpec {
        return MODELS.firstOrNull { it.id == id } ?: MODELS.first()
    }

    /**
     * 安全解析归档内目标路径，防止压缩包条目通过 `../` 越界写文件（Zip Slip 防护）
     */
    fun resolveSafeExtractionTarget(destDir: File, rawEntryName: String): File? {
        val cleaned = rawEntryName
            .replace('\\', '/')
            .trimStart('/')
        if (cleaned.isEmpty()) return null
        val segments = cleaned.split('/').filter { it.isNotEmpty() }
        if (segments.isEmpty()) return null
        if (segments.any { it == ".." || it == "." }) return null
        // 去掉官方 tar.bz2 顶层单目录前缀，把模型文件扁平解压到目标目录
        val relativeSegments = if (segments.size > 1) segments.drop(1) else segments
        if (relativeSegments.isEmpty()) return null
        val target = File(destDir, relativeSegments.joinToString(File.separator))
        val canonicalDest = destDir.canonicalFile
        val canonicalTarget = target.canonicalFile
        val destPrefix = canonicalDest.path.let { if (it.endsWith(File.separator)) it else "$it${File.separator}" }
        if (canonicalTarget.path != canonicalDest.path && !canonicalTarget.path.startsWith(destPrefix)) {
            return null
        }
        return canonicalTarget
    }

    /**
     * 校验某模型目录是否包含完整可推理的模型与词表文件
     */
    fun isModelDirectoryReady(modelDir: File, spec: SherpaModelSpec): Boolean {
        val modelFile = File(modelDir, spec.modelFileName)
        val tokensFile = File(modelDir, spec.tokensFileName)
        return modelFile.isFile && modelFile.length() > 1024L * 1024L &&
            tokensFile.isFile && tokensFile.length() > 128L
    }

    /**
     * 将 16kHz 16-bit 小端 PCM 字节数组归一化为 Sherpa-ONNX 所需的 [-1.0, 1.0] 单精度浮点波形
     */
    fun pcm16LeBytesToFloatSamples(pcmBytes: ByteArray): FloatArray {
        val sampleCount = pcmBytes.size / 2
        if (sampleCount <= 0) return FloatArray(0)
        val out = FloatArray(sampleCount)
        for (i in 0 until sampleCount) {
            val lo = pcmBytes[i * 2].toInt() and 0xFF
            val hi = pcmBytes[i * 2 + 1].toInt()
            val sample = (hi shl 8) or lo
            out[i] = (sample / 32768.0f).coerceIn(-1.0f, 1.0f)
        }
        return out
    }
}
