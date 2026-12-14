package top.pengyg.antiproxy

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import top.pengyg.antiproxy.speech.SherpaModelCatalog
import top.pengyg.antiproxy.speech.SherpaModelManager
import top.pengyg.antiproxy.speech.VoiceInputController
import top.pengyg.antiproxy.speech.VoiceRecognitionEngine
import java.io.File
import java.nio.file.Files

class SherpaSpeechTest {

    @Test
    fun `语音识别引擎枚举解析与非法值默认回退`() {
        assertEquals(VoiceRecognitionEngine.SHERPA_ONNX, VoiceRecognitionEngine.fromId("sherpa_onnx"))
        assertEquals(VoiceRecognitionEngine.SYSTEM, VoiceRecognitionEngine.fromId("system"))
        assertEquals(VoiceRecognitionEngine.AUDIO_CLIP, VoiceRecognitionEngine.fromId("audio_clip"))
        assertEquals(VoiceRecognitionEngine.SHERPA_ONNX, VoiceRecognitionEngine.fromId(null))
        assertEquals(VoiceRecognitionEngine.SHERPA_ONNX, VoiceRecognitionEngine.fromId("unknown_engine"))
    }

    @Test
    fun `模型目录查找与默认回退准确`() {
        val defaultSpec = SherpaModelCatalog.findById(null)
        assertEquals(SherpaModelCatalog.DEFAULT_MODEL_ID, defaultSpec.id)
        val senseVoice = SherpaModelCatalog.findById("sense-voice-int8")
        assertEquals("sense-voice-int8", senseVoice.id)
        assertEquals(defaultSpec.id, SherpaModelCatalog.findById("non-existent").id)
    }

    @Test
    fun `压缩包路径解压剥离顶层目录并拦截路径穿越`() {
        val tempRoot = Files.createTempDirectory("sherpa_extract_test").toFile()
        try {
            val normal = SherpaModelCatalog.resolveSafeExtractionTarget(
                tempRoot,
                "sherpa-onnx-paraformer-zh-small-2024-03-09/model.int8.onnx"
            )
            assertNotNull(normal)
            assertEquals(File(tempRoot, "model.int8.onnx").canonicalPath, normal!!.canonicalPath)

            // 必须拦截各种 ../ 路径穿越
            assertNull(SherpaModelCatalog.resolveSafeExtractionTarget(tempRoot, "../evil.so"))
            assertNull(SherpaModelCatalog.resolveSafeExtractionTarget(tempRoot, "pkg/../../evil.so"))
            assertNull(SherpaModelCatalog.resolveSafeExtractionTarget(tempRoot, "..\\evil.so"))
            assertNull(SherpaModelCatalog.resolveSafeExtractionTarget(tempRoot, ""))
        } finally {
            tempRoot.deleteRecursively()
        }
    }

    @Test
    fun `PCM16小端字节数组归一化为浮点波形精度正确`() {
        // 样本 0 = 0 (0x0000), 样本 1 = 32767 (0x7FFF), 样本 2 = -32768 (0x8000)
        val pcm = byteArrayOf(
            0x00, 0x00,
            0xFF.toByte(), 0x7F,
            0x00, 0x80.toByte(),
            0x55 // 多余的奇数字节应安全忽略
        )
        val samples = SherpaModelCatalog.pcm16LeBytesToFloatSamples(pcm)
        assertEquals(3, samples.size)
        assertEquals(0.0f, samples[0], 1e-5f)
        assertEquals(32767f / 32768f, samples[1], 1e-5f)
        assertEquals(-1.0f, samples[2], 1e-5f)
    }

    @Test
    fun `模型目录完整性校验能够区分完整与残缺文件`() {
        val tempRoot = Files.createTempDirectory("sherpa_ready_test").toFile()
        val spec = SherpaModelCatalog.findById(SherpaModelCatalog.DEFAULT_MODEL_ID)
        try {
            assertFalse(SherpaModelCatalog.isModelDirectoryReady(tempRoot, spec))

            // 仅写入过小占位文件仍判定为未就绪
            File(tempRoot, spec.modelFileName).writeBytes(ByteArray(1024))
            File(tempRoot, spec.tokensFileName).writeText("a 0\nb 1\n")
            assertFalse(SherpaModelCatalog.isModelDirectoryReady(tempRoot, spec))

            // 写入合规尺寸模型与词表后判定为就绪
            File(tempRoot, spec.modelFileName).writeBytes(ByteArray(1024 * 1024 + 64))
            File(tempRoot, spec.tokensFileName).writeText("token_line\n".repeat(30))
            assertTrue(SherpaModelCatalog.isModelDirectoryReady(tempRoot, spec))
        } finally {
            tempRoot.deleteRecursively()
        }
    }

    @Test
    fun `模型大小格式化输出符合人类阅读习惯`() {
        assertEquals("0 MB", SherpaModelManager.formatBytes(0L))
        assertEquals("74.3 MB", SherpaModelManager.formatBytes((74.3 * 1024 * 1024).toLong()))
        assertEquals("155 MB", SherpaModelManager.formatBytes(155L * 1024 * 1024))
    }

    @Test
    fun `输入框长按语音识别文本填入与追加拼接规则正确`() {
        assertEquals("你好世界", VoiceInputController.appendTranscriptToDraft("", "  你好世界  "))
        assertEquals("已有草稿", VoiceInputController.appendTranscriptToDraft("已有草稿", "   "))
        assertEquals("帮我看下这个问题", VoiceInputController.appendTranscriptToDraft("帮我看下", "这个问题"))
        assertEquals("hello world", VoiceInputController.appendTranscriptToDraft("hello", "world"))
        assertEquals("hello 你好", VoiceInputController.appendTranscriptToDraft("hello ", "你好"))
    }
}
