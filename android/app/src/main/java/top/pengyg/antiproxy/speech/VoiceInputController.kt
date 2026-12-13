package top.pengyg.antiproxy.speech

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.ContextCompat
import kotlinx.coroutines.CompletableDeferred
import java.util.UUID

/**
 * 微信对讲机手感实时流式语音识别控制器（基于 Android SpeechRecognizer，支持 7 柱动态波形与上滑取消）
 */
class VoiceInputController(
    private val context: Context,
    private val onRequestRecordAudioPermission: suspend () -> Boolean
) {
    private val mainHandler = Handler(Looper.getMainLooper())
    private var speechRecognizer: SpeechRecognizer? = null
    private var activeSessionId: String? = null
    private var hasAudioPermissionDeferred: CompletableDeferred<Boolean>? = null

    var isRecording by mutableStateOf(false)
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
     * 请求麦克风权限并开启流式语音识别
     */
    suspend fun startHoldToTalk() {
        if (isRecording) return
        val sessionId = UUID.randomUUID().toString()
        activeSessionId = sessionId
        errorMessage = null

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
                return
            }
        }

        if (!SpeechRecognizer.isRecognitionAvailable(context)) {
            errorMessage = "当前设备暂未提供系统语音识别服务，请点击左下角切换键盘输入"
            return
        }

        mainHandler.post {
            if (activeSessionId != sessionId) return@post
            try {
                stopRecognizerInternal()
                liveTranscript = ""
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
            } catch (t: Throwable) {
                stopRecognizerInternal()
                isRecording = false
                errorMessage = "启动语音识别失败：${t.message ?: t.javaClass.simpleName}"
            }
        }
    }

    /**
     * 松手结束录音；若 cancelled 为 true 则丢弃文本
     */
    fun finishHoldToTalk(cancelled: Boolean): String? {
        activeSessionId = null
        if (!isRecording) return null
        val captured = liveTranscript.trim()
        stopRecognizerInternal()
        isRecording = false
        isCancellingBySlideUp = false
        waveformLevels = List(7) { 0.18f }
        liveTranscript = ""
        if (cancelled) return null
        return captured.ifEmpty { null }
    }

    fun destroy() {
        activeSessionId = null
        mainHandler.post {
            stopRecognizerInternal()
        }
        hasAudioPermissionDeferred?.cancel()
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

    private fun createListener(sessionId: String): RecognitionListener = object : RecognitionListener {
        override fun onReadyForSpeech(params: Bundle?) {}
        override fun onBeginningOfSpeech() {}
        override fun onRmsChanged(rmsdB: Float) {
            if (activeSessionId != sessionId || !isRecording) return
            // 将 SpeechRecognizer RMS dB (-2f .. 10f) 平滑映射到 0.18f .. 1.0f 频谱柱
            val clamped = rmsdB.coerceIn(-2f, 10f)
            val norm = ((clamped + 2f) / 12f).coerceIn(0f, 1f)
            val boosted = Math.pow(norm.toDouble(), 0.72).toFloat()
            val level = 0.18f + boosted * 0.82f
            val updated = waveformLevels.drop(1) + level
            waveformLevels = updated
        }

        override fun onBufferReceived(buffer: ByteArray?) {}
        override fun onEndOfSpeech() {}

        override fun onError(error: Int) {
            if (activeSessionId != sessionId) return
            val msg = when (error) {
                SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "请在系统设置中开启麦克风权限"
                SpeechRecognizer.ERROR_NETWORK, SpeechRecognizer.ERROR_NETWORK_TIMEOUT ->
                    "系统语音识别服务网络异常，请检查网络或切换键盘输入"
                SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> null
                else -> "语音识别异常（错误码：$error），可切换键盘输入"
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
}
