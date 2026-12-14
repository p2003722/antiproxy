package top.pengyg.antiproxy.ui.components

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.Undo
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import top.pengyg.antiproxy.speech.ActiveVoiceCaptureMode
import top.pengyg.antiproxy.speech.VoiceInputController
import top.pengyg.antiproxy.ui.theme.LocalAgyPalette

private val ENVELOPE_WEIGHTS = floatArrayOf(0.45f, 0.72f, 0.92f, 1.0f, 0.92f, 0.72f, 0.45f)

/**
 * 中央实时语音转写声波遥测浮卡（对称 7 柱包络频谱 + 上滑撤回状态）
 */
@Composable
fun VoiceRecordingOverlay(
    voiceController: VoiceInputController,
    modifier: Modifier = Modifier
) {
    val palette = LocalAgyPalette.current
    val cancelling = voiceController.isCancellingBySlideUp
    val transcribing = voiceController.isTranscribing
    val liveText = voiceController.liveTranscript
    val captureMode = voiceController.activeCaptureMode
    val durationSec = voiceController.recordingDurationSec

    val borderColor by animateColorAsState(
        targetValue = if (cancelling) palette.statusRed.copy(alpha = 0.42f) else palette.border,
        label = "overlayBorder"
    )

    val formattedTime = String.format("%d:%02d", durationSec / 60, durationSec % 60)
    val displayTranscript = when {
        transcribing -> "正在通过 Sherpa-ONNX 离线转写..."
        cancelling -> "松开后本条语音不会发送"
        captureMode == ActiveVoiceCaptureMode.SHERPA_OFFLINE -> "离线聆听中 $formattedTime"
        captureMode == ActiveVoiceCaptureMode.WAV_AUDIO_CLIP -> "正在录制语音 $formattedTime"
        liveText.isNotEmpty() -> liveText
        else -> "请直接说出指令..."
    }

    Column(
        modifier = modifier
            .shadow(elevation = 16.dp, shape = RoundedCornerShape(24.dp), ambientColor = Color.Black.copy(alpha = 0.16f))
            .clip(RoundedCornerShape(24.dp))
            .background(palette.surfaceMaterial)
            .border(0.75.dp, borderColor, RoundedCornerShape(24.dp))
            .padding(horizontal = 22.dp, vertical = 20.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(14.dp)
    ) {
        // 顶部状态指示
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp)
        ) {
            Box(
                modifier = Modifier
                    .size(6.dp)
                    .clip(CircleShape)
                    .background(if (cancelling) palette.statusRed else palette.statusGreen)
            )
            Text(
                text = when {
                    transcribing -> "Sherpa-ONNX 离线转写"
                    cancelling -> "撤回语音消息"
                    captureMode == ActiveVoiceCaptureMode.SHERPA_OFFLINE -> "Sherpa-ONNX 离线识别"
                    captureMode == ActiveVoiceCaptureMode.WAV_AUDIO_CLIP -> "原生语音录制"
                    else -> "系统实时转写"
                },
                fontSize = 11.sp,
                fontWeight = FontWeight.SemiBold,
                letterSpacing = 0.8.sp,
                color = if (cancelling) palette.statusRed else palette.secondaryText
            )
        }

        // 中央波形区 / 撤回图标
        Box(
            modifier = Modifier.height(40.dp),
            contentAlignment = Alignment.Center
        ) {
            if (transcribing) {
                AgentLoadingIndicator(size = 24.dp, color = palette.brandAccent)
            } else if (cancelling) {
                Icon(
                    imageVector = Icons.AutoMirrored.Rounded.Undo,
                    contentDescription = "撤回语音指令",
                    tint = palette.statusRed,
                    modifier = Modifier.size(28.dp)
                )
            } else {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(5.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    voiceController.waveformLevels.forEachIndexed { idx, raw ->
                        val weight = ENVELOPE_WEIGHTS[idx % ENVELOPE_WEIGHTS.size]
                        val targetHeight = maxOf(6f, raw * weight * 38f).dp
                        val animatedHeight by animateDpAsState(
                            targetValue = targetHeight,
                            animationSpec = spring(stiffness = Spring.StiffnessMediumLow, dampingRatio = 0.68f),
                            label = "bar$idx"
                        )
                        Box(
                            modifier = Modifier
                                .width(3.5.dp)
                                .height(animatedHeight)
                                .clip(CircleShape)
                                .background(palette.primaryText)
                        )
                    }
                }
            }
        }

        // 实时识别文本
        Text(
            text = displayTranscript,
            fontSize = 13.5.sp,
            fontWeight = FontWeight.Medium,
            lineHeight = 19.sp,
            textAlign = TextAlign.Center,
            maxLines = 3,
            overflow = TextOverflow.Ellipsis,
            color = if (liveText.isEmpty()) palette.secondaryText else palette.primaryText,
            modifier = Modifier.width(204.dp)
        )

        // 底部提示微胶囊
        Text(
            text = when {
                transcribing -> "本地端侧推理中，请稍候"
                cancelling -> "松开手指即取消"
                voiceController.isDraftFillOnly -> "松开填入输入框 · 上滑取消"
                else -> "松开发送 · 上滑取消"
            },
            fontSize = 11.sp,
            fontWeight = FontWeight.Medium,
            color = if (cancelling) palette.statusRed else palette.secondaryText,
            modifier = Modifier
                .clip(CircleShape)
                .background(
                    if (cancelling) palette.statusRed.copy(alpha = 0.14f) else palette.pillBackground
                )
                .padding(horizontal = 10.dp, vertical = 4.dp)
        )
    }
}
