import SwiftUI

/// 按住说话时的精密声波遥测浮卡（对称包络频谱柱 + 1px 细光圈磨砂质感）
struct VoiceRecordingOverlay: View {
    let voiceController: VoiceInputController

    /// 对称包络权重，让声波呈现中间高两侧收敛的自然韵律
    private let envelopeWeights: [CGFloat] = [0.45, 0.72, 0.92, 1.0, 0.92, 0.72, 0.45]

    var body: some View {
        let cancelling = voiceController.isCancellingBySlideUp

        VStack(spacing: 14) {
            // 顶部极细编目眉标
            HStack(spacing: 6) {
                Circle()
                    .fill(cancelling ? Color.red : Color.green)
                    .frame(width: 6, height: 6)

                Text(cancelling ? "撤回语音指令" : "实时语音转写")
                    .font(.system(size: 10.5, weight: .semibold))
                    .tracking(1.1)
                    .foregroundStyle(cancelling ? .red : .secondary)
            }

            // 中央对称包络声波频谱或撤回图标
            ZStack {
                if cancelling {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 26, weight: .medium))
                        .foregroundStyle(.red)
                        .transition(.scale(scale: 0.85).combined(with: .opacity))
                } else {
                    HStack(spacing: 5) {
                        ForEach(Array(voiceController.waveformLevels.enumerated()), id: \.offset) { index, rawLevel in
                            let weight = envelopeWeights[index % envelopeWeights.count]
                            let barHeight = max(6, rawLevel * weight * 38)
                            Capsule()
                                .fill(Color.primary)
                                .frame(width: 3.5, height: barHeight)
                                .animation(.spring(response: 0.14, dampingFraction: 0.68), value: rawLevel)
                        }
                    }
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
            }
            .frame(height: 40)

            // 实时识别文本区
            Text(displayTranscript)
                .font(.system(size: 13.5, weight: .medium))
                .lineSpacing(3)
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .frame(width: 204)
                .foregroundStyle(voiceController.liveTranscript.isEmpty ? .secondary : .primary)

            // 底部微胶囊操作提示
            Text(cancelling ? "松开手指即取消" : "松开发送 · 上滑取消")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(cancelling ? .red : .secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    cancelling ? Color.red.opacity(0.12) : Color.primary.opacity(0.05),
                    in: .capsule
                )
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 20)
        .background(.ultraThickMaterial, in: .rect(cornerRadius: 24))
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(cancelling ? Color.red.opacity(0.35) : Color.primary.opacity(0.1), lineWidth: 0.75)
        }
        .shadow(color: .black.opacity(0.12), radius: 24, x: 0, y: 10)
        .animation(.spring(response: 0.24, dampingFraction: 0.8), value: cancelling)
    }

    private var displayTranscript: String {
        if !voiceController.liveTranscript.isEmpty {
            return voiceController.liveTranscript
        }
        return voiceController.isCancellingBySlideUp ? "松开后本条内容不会发送" : "请直接说出指令..."
    }
}
