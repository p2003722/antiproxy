package top.pengyg.antiproxy.speech

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.ContextCompat
import top.pengyg.antiproxy.state.AppState
import java.io.ByteArrayOutputStream
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.UUID
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.sqrt

/**
 * 语音采集结果：离线/系统识别时输出转写文本；直发语音或无识别服务回退时输出 WAV 语音消息
 */
sealed class VoiceCaptureResult {
    data class Transcript(val text: String) : VoiceCaptureResult()
    data class AudioClip(
        val wavBytes: ByteArray,
        val durationSec: Int,
        val fileName: String
    ) : VoiceCaptureResult()
}

/**
 * 当前单次按住说话实际采用的底层采集模式
 */
enum class ActiveVoiceCaptureMode {
    SHERPA_OFFLINE,
    SYSTEM_SPEECH,
    WAV_AUDIO_CLIP
}

/**
 * 三引擎对讲机手感语音控制器：
 * 1. Sherpa-ONNX 离线转文字（按需下载模型后本地 16kHz PCM 推理，完全离线）
 * 2. 系统 SpeechRecognizer 实时语音识别
 * 3. 原生 16kHz AudioRecord 录制 WAV 语音消息直发
 */
class VoiceInputController(
    private val context: Context,
    private val appState: AppState,
    val sherpaModelManager: SherpaModelManager,
    private val sherpaEngine: SherpaOfflineAsrEngine,
    private val onRequestRecordAudioPermission: suspend () -> Boolean
) {
    private val mainHandler = Handler(Looper.getMainLooper())
    private var speechRecognizer: SpeechRecognizer? = null
    private var activeSessionId: String? = null

    // 原生 AudioRecord 录音状态
    private val audioCaptureActive = AtomicBoolean(false)
    private var audioRecord: AudioRecord? = null
    private var audioThread: Thread? = null
    private var pcmBuffer: ByteArrayOutputStream? = null
    private var recordStartMs: Long = 0L

    var isRecording by mutableStateOf(false)
        private set
    var isTranscribing by mutableStateOf(false)
        private set
    var isDraftFillOnly by mutableStateOf(false)
        private set
    var activeCaptureMode by mutableStateOf(ActiveVoiceCaptureMode.WAV_AUDIO_CLIP)
        private set
    var isAudioClipMode by mutableStateOf(false)
        private set
    var recordingDurationSec by mutableIntStateOf(0)
        private set
    var isCancellingBySlideUp by mutableStateOf(false)
        private set
    var liveTranscript by mutableStateOf("")
        private set
    var waveformLevels by mutableStateOf(List(7) { 0.18f })
        private set
    var errorMessage by mutableStateOf<String?>(null)
        private set

    fun updateCancellingBySlideUp(cancelling: Boolean) {
        if (isCancellingBySlideUp != cancelling) {
            isCancellingBySlideUp = cancelling
        }
    }

    /**
     * 判断首次使用语音入口时是否需要弹出 Sherpa-ONNX 按需下载引导提示
     */
    fun shouldPromptSherpaDownloadOnVoiceEntry(): Boolean {
        return !appState.hasPromptedSherpaDownload &&
            !sherpaModelManager.hasAnyInstalledModel() &&
            !sherpaModelManager.isDownloading
    }

    /**
     * 解析当前可用的 Sherpa-ONNX 已安装模型 ID（优先用户所选，其次任意已下载模型）
     */
    fun resolveReadySherpaModelId(): String? {
        val preferred = appState.sherpaModelId
        if (sherpaModelManager.isModelInstalled(preferred)) return preferred
        return SherpaModelCatalog.MODELS.firstOrNull { sherpaModelManager.isModelInstalled(it.id) }?.id
    }

    /**
     * 判断当前是否开启了语音识别转文字功能（Sherpa-ONNX 离线转写或系统语音识别；直发语音 WAV 模式返回 false）
     */
    fun isSpeechRecognitionEnabled(): Boolean {
        return appState.voiceRecognitionEngine != VoiceRecognitionEngine.AUDIO_CLIP
    }

    /**
     * 判断当前是否具备实际可用的语音转文字能力（已安装 Sherpa 模型或系统存在语音识别服务）
     */
    fun canTranscribeSpeechToText(): Boolean {
        return when (appState.voiceRecognitionEngine) {
            VoiceRecognitionEngine.SHERPA_ONNX ->
                resolveReadySherpaModelId() != null || SpeechRecognizer.isRecognitionAvailable(context)
            VoiceRecognitionEngine.SYSTEM ->
                SpeechRecognizer.isRecognitionAvailable(context)
            VoiceRecognitionEngine.AUDIO_CLIP -> false
        }
    }

    /**
     * 请求麦克风权限并按当前引擎偏好启动语音采集
     * @param forceTextOnly 为 true 时仅允许走文字转写模式（绝不降级发送 WAV 音频附件），用于长按输入框直接填入草稿
     */
    suspend fun startHoldToTalk(forceTextOnly: Boolean = false) {
        if (isRecording || isTranscribing) return
        val sessionId = UUID.randomUUID().toString()
        activeSessionId = sessionId
        errorMessage = null
        isDraftFillOnly = forceTextOnly

        val hasPerm = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.RECORD_AUDIO
        ) == PackageManager.PERMISSION_GRANTED

        if (!hasPerm) {
            val granted = onRequestRecordAudioPermission()
            if (!granted || activeSessionId != sessionId) {
                if (!granted) {
                    errorMessage = "请在系统设置中开启麦克风权限"
                }
                isDraftFillOnly = false
                return
            }
        }

        val targetMode = decideCaptureMode(forceTextOnly = forceTextOnly)
        if (targetMode == null) {
            isDraftFillOnly = false
            errorMessage = "请先下载 Sherpa-ONNX 离线语音模型或开启系统语音识别"
            return
        }
        when (targetMode) {
            ActiveVoiceCaptureMode.SHERPA_OFFLINE -> startNativeAudioRecord(sessionId, ActiveVoiceCaptureMode.SHERPA_OFFLINE)
            ActiveVoiceCaptureMode.SYSTEM_SPEECH -> startSystemSpeechRecognizer(sessionId)
            ActiveVoiceCaptureMode.WAV_AUDIO_CLIP -> startNativeAudioRecord(sessionId, ActiveVoiceCaptureMode.WAV_AUDIO_CLIP)
        }
    }

    private fun decideCaptureMode(forceTextOnly: Boolean = false): ActiveVoiceCaptureMode? {
        return when (appState.voiceRecognitionEngine) {
            VoiceRecognitionEngine.SHERPA_ONNX -> {
                if (resolveReadySherpaModelId() != null) {
                    ActiveVoiceCaptureMode.SHERPA_OFFLINE
                } else if (SpeechRecognizer.isRecognitionAvailable(context)) {
                    ActiveVoiceCaptureMode.SYSTEM_SPEECH
                } else if (forceTextOnly) {
                    null
                } else {
                    ActiveVoiceCaptureMode.WAV_AUDIO_CLIP
                }
            }
            VoiceRecognitionEngine.SYSTEM -> {
                if (SpeechRecognizer.isRecognitionAvailable(context)) {
                    ActiveVoiceCaptureMode.SYSTEM_SPEECH
                } else if (forceTextOnly) {
                    null
                } else {
                    ActiveVoiceCaptureMode.WAV_AUDIO_CLIP
                }
            }
            VoiceRecognitionEngine.AUDIO_CLIP -> {
                if (forceTextOnly) null else ActiveVoiceCaptureMode.WAV_AUDIO_CLIP
            }
        }
    }

    private fun startSystemSpeechRecognizer(sessionId: String) {
        mainHandler.post {
            if (activeSessionId != sessionId) return@post
            try {
                stopRecognizerInternal()
                stopAudioRecordInternal()
                liveTranscript = ""
                activeCaptureMode = ActiveVoiceCaptureMode.SYSTEM_SPEECH
                isAudioClipMode = false
                recordingDurationSec = 0
                isCancellingBySlideUp = false
                waveformLevels = List(7) { 0.18f }

                val recognizer = SpeechRecognizer.createSpeechRecognizer(context.applicationContext)
                speechRecognizer = recognizer
                recognizer.setRecognitionListener(createListener(sessionId))

                val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                    putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                    putExtra(RecognizerIntent.EXTRA_LANGUAGE, "zh-CN")
                    putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                    putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
                    putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, context.packageName)
                }

                isRecording = true
                recognizer.startListening(intent)
            } catch (_: Throwable) {
                // 若系统识别器实例化异常，自动无感降级为原生 WAV 录音
                stopRecognizerInternal()
                startNativeAudioRecord(sessionId, ActiveVoiceCaptureMode.WAV_AUDIO_CLIP)
            }
        }
    }

    @SuppressLint("MissingPermission")
    private fun startNativeAudioRecord(sessionId: String, mode: ActiveVoiceCaptureMode) {
        mainHandler.post {
            if (activeSessionId != sessionId) return@post
            try {
                stopRecognizerInternal()
                stopAudioRecordInternal()

                val sampleRate = SAMPLE_RATE_HZ
                val minBuf = AudioRecord.getMinBufferSize(
                    sampleRate,
                    AudioFormat.CHANNEL_IN_MONO,
                    AudioFormat.ENCODING_PCM_16BIT
                )
                val bufferSize = maxOf(minBuf * 2, 4096)
                val recorder = AudioRecord(
                    MediaRecorder.AudioSource.MIC,
                    sampleRate,
                    AudioFormat.CHANNEL_IN_MONO,
                    AudioFormat.ENCODING_PCM_16BIT,
                    bufferSize
                )
                if (recorder.state != AudioRecord.STATE_INITIALIZED) {
                    recorder.release()
                    errorMessage = "麦克风初始化失败，请检查录音权限或关闭占用麦克风的应用"
                    return@post
                }

                val outStream = ByteArrayOutputStream(sampleRate * 2 * 4)
                audioRecord = recorder
                pcmBuffer = outStream
                recordStartMs = System.currentTimeMillis()
                audioCaptureActive.set(true)

                liveTranscript = ""
                activeCaptureMode = mode
                isAudioClipMode = (mode == ActiveVoiceCaptureMode.WAV_AUDIO_CLIP)
                recordingDurationSec = 0
                isCancellingBySlideUp = false
                waveformLevels = List(7) { 0.18f }
                isRecording = true

                recorder.startRecording()
                val worker = Thread({
                    val chunk = ByteArray(1600) // 约 50ms 音频帧
                    var lastUiTick = 0L
                    try {
                        while (audioCaptureActive.get()) {
                            val read = recorder.read(chunk, 0, chunk.size)
                            if (read > 0) {
                                if (outStream.size() + read <= MAX_PCM_BYTES) {
                                    outStream.write(chunk, 0, read)
                                }
                                val now = System.currentTimeMillis()
                                if (now - lastUiTick >= 70L) {
                                    lastUiTick = now
                                    val level = computePcm16Level(chunk, read)
                                    val sec = ((now - recordStartMs) / 1000L).toInt().coerceAtLeast(0)
                                    mainHandler.post {
                                        if (activeSessionId == sessionId && isRecording) {
                                            waveformLevels = waveformLevels.drop(1) + level
                                            recordingDurationSec = sec
                                        }
                                    }
                                }
                            } else if (read < 0) {
                                break
                            }
                        }
                    } catch (_: Throwable) {
                    }
                }, "AgyVoiceCapture")
                audioThread = worker
                worker.start()
            } catch (t: Throwable) {
                stopAudioRecordInternal()
                isRecording = false
                isAudioClipMode = false
                errorMessage = "启动录音失败：${t.message ?: t.javaClass.simpleName}"
            }
        }
    }

    /**
     * 松手结束语音采集；Sherpa-ONNX 模式下自动在后台线程执行离线转文字，cancelled 为 true 时直接丢弃
     */
    suspend fun finishHoldToTalk(cancelled: Boolean): VoiceCaptureResult? {
        activeSessionId = null
        if (!isRecording) return null

        val mode = activeCaptureMode
        val usesAudioRecord = mode == ActiveVoiceCaptureMode.SHERPA_OFFLINE ||
            mode == ActiveVoiceCaptureMode.WAV_AUDIO_CLIP
        val elapsedMs = if (usesAudioRecord && recordStartMs > 0L) {
            System.currentTimeMillis() - recordStartMs
        } else {
            0L
        }
        val capturedTranscript = liveTranscript.trim()

        val pcmBytes: ByteArray? = if (usesAudioRecord) {
            stopAudioRecordAndExtractPcm()
        } else {
            stopRecognizerInternal()
            null
        }

        isRecording = false
        isAudioClipMode = false
        recordingDurationSec = 0
        isCancellingBySlideUp = false
        waveformLevels = List(7) { 0.18f }
        liveTranscript = ""

        if (cancelled) {
            isDraftFillOnly = false
            return null
        }

        val result = when (mode) {
            ActiveVoiceCaptureMode.SHERPA_OFFLINE -> {
                if (pcmBytes == null || pcmBytes.isEmpty() || elapsedMs < 350L) {
                    errorMessage = "说话时间太短，请按住说话"
                    null
                } else {
                    val modelId = resolveReadySherpaModelId()
                    if (modelId == null) {
                        errorMessage = "离线模型未就绪，请前往「我的」下载模型"
                        null
                    } else {
                        isTranscribing = true
                        try {
                            val text = sherpaEngine.transcribePcm16(
                                modelId = modelId,
                                pcmBytes = pcmBytes,
                                sampleRate = SAMPLE_RATE_HZ
                            ).trim()
                            if (text.isEmpty()) {
                                errorMessage = "未识别到清晰语音，请靠近麦克风重试"
                                null
                            } else {
                                VoiceCaptureResult.Transcript(text)
                            }
                        } catch (t: Throwable) {
                            errorMessage = "离线识别失败：${t.message ?: t.javaClass.simpleName}"
                            null
                        } finally {
                            isTranscribing = false
                        }
                    }
                }
            }
            ActiveVoiceCaptureMode.WAV_AUDIO_CLIP -> {
                if (pcmBytes == null || pcmBytes.isEmpty() || elapsedMs < 450L) {
                    errorMessage = "说话时间太短，请按住说话"
                    null
                } else {
                    val durationSec = ((elapsedMs + 500L) / 1000L).toInt().coerceAtLeast(1)
                    val wav = wrapPcmAsWav(pcmBytes, SAMPLE_RATE_HZ, channels = 1, bitsPerSample = 16)
                    val stamp = SimpleDateFormat("HHmmss", Locale.US).format(Date())
                    VoiceCaptureResult.AudioClip(
                        wavBytes = wav,
                        durationSec = durationSec,
                        fileName = "语音消息_$stamp.wav"
                    )
                }
            }
            ActiveVoiceCaptureMode.SYSTEM_SPEECH -> {
                capturedTranscript.takeIf { it.isNotEmpty() }?.let { VoiceCaptureResult.Transcript(it) }
            }
        }
        isDraftFillOnly = false
        return result
    }

    fun destroy() {
        activeSessionId = null
        sherpaModelManager.cancelDownload()
        sherpaEngine.releaseIfLoaded()
        mainHandler.post {
            stopRecognizerInternal()
            stopAudioRecordInternal()
        }
    }

    private fun stopAudioRecordAndExtractPcm(): ByteArray? {
        audioCaptureActive.set(false)
        val rec = audioRecord
        audioRecord = null
        try {
            rec?.stop()
        } catch (_: Throwable) {
        }
        try {
            audioThread?.join(250L)
        } catch (_: Throwable) {
        }
        audioThread = null
        try {
            rec?.release()
        } catch (_: Throwable) {
        }
        val bytes = pcmBuffer?.toByteArray()
        pcmBuffer = null
        recordStartMs = 0L
        return bytes
    }

    private fun stopAudioRecordInternal() {
        stopAudioRecordAndExtractPcm()
    }

    private fun stopRecognizerInternal() {
        val current = speechRecognizer
        speechRecognizer = null
        if (current != null) {
            try {
                current.cancel()
            } catch (_: Throwable) {
            }
            try {
                current.destroy()
            } catch (_: Throwable) {
            }
        }
    }

    private fun computePcm16Level(buf: ByteArray, length: Int): Float {
        if (length < 2) return 0.18f
        var sumSq = 0.0
        var count = 0
        var i = 0
        while (i + 1 < length) {
            val lo = buf[i].toInt() and 0xFF
            val hi = buf[i + 1].toInt()
            val sample = (hi shl 8) or lo
            sumSq += sample.toDouble() * sample.toDouble()
            count++
            i += 2
        }
        if (count == 0) return 0.18f
        val rms = sqrt(sumSq / count.toDouble()) / 32768.0
        val norm = (rms * 5.2).coerceIn(0.0, 1.0).toFloat()
        return 0.18f + norm * 0.82f
    }

    private fun createListener(sessionId: String): RecognitionListener = object : RecognitionListener {
        override fun onReadyForSpeech(params: Bundle?) {}
        override fun onBeginningOfSpeech() {}
        override fun onRmsChanged(rmsdB: Float) {
            if (activeSessionId != sessionId || !isRecording) return
            val clamped = rmsdB.coerceIn(-2f, 10f)
            val norm = ((clamped + 2f) / 12f).coerceIn(0f, 1f)
            val boosted = Math.pow(norm.toDouble(), 0.72).toFloat()
            val level = 0.18f + boosted * 0.82f
            waveformLevels = waveformLevels.drop(1) + level
        }

        override fun onBufferReceived(buffer: ByteArray?) {}
        override fun onEndOfSpeech() {}

        override fun onError(error: Int) {
            if (activeSessionId != sessionId) return
            val msg = when (error) {
                SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "请在系统设置中开启麦克风权限"
                SpeechRecognizer.ERROR_NETWORK, SpeechRecognizer.ERROR_NETWORK_TIMEOUT ->
                    "系统语音识别服务网络异常，请检查网络或切换离线识别"
                SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> null
                else -> "语音识别异常（错误码：$error），可切换 Sherpa-ONNX 离线识别"
            }
            if (msg != null) {
                errorMessage = msg
            }
        }

        override fun onResults(results: Bundle?) {
            if (activeSessionId != sessionId) return
            val list = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
            val text = list?.firstOrNull()?.trim().orEmpty()
            if (text.isNotEmpty()) {
                liveTranscript = text
            }
        }

        override fun onPartialResults(partialResults: Bundle?) {
            if (activeSessionId != sessionId) return
            val list = partialResults?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
            val text = list?.firstOrNull()?.trim().orEmpty()
            if (text.isNotEmpty()) {
                liveTranscript = text
            }
        }

        override fun onEvent(eventType: Int, params: Bundle?) {}
    }

    companion object {
        private const val SAMPLE_RATE_HZ = 16_000
        private const val MAX_PCM_BYTES = SAMPLE_RATE_HZ * 2 * 60 // 最长 60 秒

        /**
         * 将语音识别文本安全填入或追加到已有输入草稿中
         */
        fun appendTranscriptToDraft(existingDraft: String, recognizedText: String): String {
            val clean = recognizedText.trim()
            if (clean.isEmpty()) return existingDraft
            if (existingDraft.isEmpty()) return clean
            val lastChar = existingDraft.last()
            val firstChar = clean.first()
            val needSpace = lastChar.isAsciiWordChar() && firstChar.isAsciiWordChar()
            return if (needSpace) "$existingDraft $clean" else "$existingDraft$clean"
        }

        private fun Char.isAsciiWordChar(): Boolean {
            return (this in 'a'..'z') || (this in 'A'..'Z') || (this in '0'..'9')
        }

        /**
         * 为 16-bit PCM 字节流封装标准 44 字节 RIFF/WAVE 头
         */
        fun wrapPcmAsWav(
            pcmData: ByteArray,
            sampleRate: Int = SAMPLE_RATE_HZ,
            channels: Int = 1,
            bitsPerSample: Int = 16
        ): ByteArray {
            val byteRate = sampleRate * channels * (bitsPerSample / 8)
            val blockAlign = channels * (bitsPerSample / 8)
            val dataLen = pcmData.size
            val chunkSize = 36 + dataLen
            val header = ByteArray(44)
            // "RIFF"
            header[0] = 'R'.code.toByte(); header[1] = 'I'.code.toByte(); header[2] = 'F'.code.toByte(); header[3] = 'F'.code.toByte()
            writeIntLE(header, 4, chunkSize)
            // "WAVE"
            header[8] = 'W'.code.toByte(); header[9] = 'A'.code.toByte(); header[10] = 'V'.code.toByte(); header[11] = 'E'.code.toByte()
            // "fmt "
            header[12] = 'f'.code.toByte(); header[13] = 'm'.code.toByte(); header[14] = 't'.code.toByte(); header[15] = ' '.code.toByte()
            writeIntLE(header, 16, 16) // PCM fmt chunk size
            writeShortLE(header, 20, 1) // AudioFormat = 1 (PCM)
            writeShortLE(header, 22, channels)
            writeIntLE(header, 24, sampleRate)
            writeIntLE(header, 28, byteRate)
            writeShortLE(header, 32, blockAlign)
            writeShortLE(header, 34, bitsPerSample)
            // "data"
            header[36] = 'd'.code.toByte(); header[37] = 'a'.code.toByte(); header[38] = 't'.code.toByte(); header[39] = 'a'.code.toByte()
            writeIntLE(header, 40, dataLen)
            return header + pcmData
        }

        private fun writeIntLE(out: ByteArray, offset: Int, value: Int) {
            out[offset] = (value and 0xFF).toByte()
            out[offset + 1] = ((value ushr 8) and 0xFF).toByte()
            out[offset + 2] = ((value ushr 16) and 0xFF).toByte()
            out[offset + 3] = ((value ushr 24) and 0xFF).toByte()
        }

        private fun writeShortLE(out: ByteArray, offset: Int, value: Int) {
            out[offset] = (value and 0xFF).toByte()
            out[offset + 1] = ((value ushr 8) and 0xFF).toByte()
        }
    }
}
