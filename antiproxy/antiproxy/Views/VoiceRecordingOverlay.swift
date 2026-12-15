import SwiftUI

/// 三模式语音录制 / 实时转写 / 上滑取消全屏浮层卡片
struct VoiceRecordingOverlay: View {
    let voiceController: VoiceInputController

    private let envelopeWeights: [CGFloat] = [0.46, 0.72, 0.94, 1.0, 0.94, 0.72, 0.46]

    private var modeBadgeText: String {
        if voiceController.isDraftFillOnly {
            return "语音填词 · 仅填入输入框"
        }
        switch voiceController.activeCaptureMode {
        case .onDeviceSpeech:
            return "端侧离线语音识别"
        case .systemSpeech:
            return "系统语音转文字"
        case .wavAudioClip:
            return "录制高保真语音附件"
        }
    }

    private var modeIconName: String {
        switch voiceController.activeCaptureMode {
        case .wavAudioClip: "waveform"
        case .onDeviceSpeech, .systemSpeech: "mic.fill"
        }
    }

    var body: some View {
        let cancelling = voiceController.isCancellingBySlideUp
        let accentColor: Color = cancelling ? AgyTheme.statusRed : AgyTheme.brandAccent

        ZStack {
            Color.black.opacity(0.28)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            VStack(spacing: 16) {
                HStack(spacing: 6) {
                    Image(systemName: cancelling ? "trash" : modeIconName)
                        .font(.caption.weight(.semibold))
                    Text(cancelling ? "松开手指即可取消" : modeBadgeText)
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(cancelling ? AgyTheme.statusRed : AgyTheme.secondaryText)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(
                    (cancelling ? AgyTheme.statusRed : AgyTheme.primaryText).opacity(0.10),
                    in: Capsule()
                )

                // 7 柱对称音频电平波形
                HStack(spacing: 6) {
                    ForEach(Array(voiceController.waveformLevels.enumerated()), id: \.offset) { idx, rawLevel in
                        let weight = envelopeWeights[idx % envelopeWeights.count]
                        let barHeight = max(8.0, CGFloat(rawLevel) * weight * 42.0)
                        Capsule()
                            .fill(accentColor)
                            .frame(width: 4.5, height: barHeight)
                            .animation(.linear(duration: 0.08), value: barHeight)
                    }
                }
                .frame(height: 46)

                if voiceController.isAudioClipMode {
                    Text(formatDuration(voiceController.recordingDurationSec))
                        .font(.title3.monospacedDigit().weight(.semibold))
                        .foregroundStyle(AgyTheme.primaryText)
                } else {
                    let preview = voiceController.liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
                    Text(preview.isEmpty ? "正在聆听，请说话..." : preview)
                        .font(.subheadline)
                        .foregroundStyle(preview.isEmpty ? AgyTheme.tertiaryText : AgyTheme.primaryText)
                        .multilineTextAlignment(.center)
                        .lineLimit(4)
                        .frame(maxWidth: 240)
                }

                Text(cancelling ? "向上滑出取消范围恢复录音" : "松手结束 · 向上滑动取消")
                    .font(.caption2)
                    .foregroundStyle(cancelling ? AgyTheme.statusRed : AgyTheme.tertiaryText)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 22)
            .frame(minWidth: 264, maxWidth: 310)
            .agyGlassCard(
                cornerRadius: 24,
                interactive: false,
                tint: cancelling
                    ? Color(light: Color(hex: 0xFEECEE, alpha: 0.88), dark: Color(hex: 0x3A1D22, alpha: 0.88))
                    : AgyTheme.composerGlassTint
            )
            .overlay {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(
                        cancelling ? AgyTheme.statusRed.opacity(0.45) : AgyTheme.glassHighlightEdge.opacity(0.55),
                        lineWidth: 0.7
                    )
            }
            .transition(.scale(scale: 0.94).combined(with: .opacity))
        }
    }

    private func formatDuration(_ sec: Int) -> String {
        let clamped = max(0, sec)
        let m = clamped / 60
        let s = clamped % 60
        return String(format: "%02d:%02d", m, s)
    }
}
