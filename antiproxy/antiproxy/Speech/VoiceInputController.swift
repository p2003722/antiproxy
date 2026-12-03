import Foundation
import AVFoundation
import Speech
import Observation

/// 微信对讲机级实时流式语音转文字控制器（支持实时分贝波形与上滑取消状态管理）
@MainActor
@Observable
final class VoiceInputController {
    var isRecording: Bool = false
    var isCancellingBySlideUp: Bool = false
    var liveTranscript: String = ""
    /// 7 根声波律动柱的归一化高度 (0.15 ~ 1.0)
    var waveformLevels: [CGFloat] = Array(repeating: 0.18, count: 7)
    var errorMessage: String?

    private let audioEngine = AVAudioEngine()
    private let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN")) ?? SFSpeechRecognizer()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?

    /// 请求麦克风与语音识别双权限并开始按住录音
    func startHoldToTalk() async {
        guard !isRecording else { return }
        errorMessage = nil

        let micGranted = await AVAudioApplication.requestRecordPermission()
        guard micGranted else {
            errorMessage = "请在系统设置中开启麦克风权限"
            return
        }

        let speechAuth = await Self.requestSpeechPermission()
        guard speechAuth == .authorized else {
            errorMessage = "请在系统设置中开启语音识别权限"
            return
        }

        guard let recognizer = speechRecognizer, recognizer.isAvailable else {
            errorMessage = "当前语音识别服务暂不可用"
            return
        }

        stopEngineInternal()
        liveTranscript = ""
        isCancellingBySlideUp = false

        do {
            #if !os(macOS)
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .allowBluetoothHFP, .duckOthers])
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            #endif

            let req = SFSpeechAudioBufferRecognitionRequest()
            req.shouldReportPartialResults = true
            if recognizer.supportsOnDeviceRecognition {
                req.requiresOnDeviceRecognition = false
            }
            self.recognitionRequest = req

            let inputNode = audioEngine.inputNode
            let recordingFormat = inputNode.outputFormat(forBus: 0)
            inputNode.removeTap(onBus: 0)

            Self.attachAudioTap(on: inputNode, format: recordingFormat, request: req) { [weak self] normalized in
                Task { @MainActor [weak self] in
                    self?.pushWaveformSample(normalized)
                }
            }

            audioEngine.prepare()
            try audioEngine.start()
            isRecording = true

            recognitionTask = recognizer.recognitionTask(with: req) { [weak self] result, error in
                let text = result?.bestTranscription.formattedString
                let hasError = error != nil
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if let text, !text.isEmpty {
                        self.liveTranscript = text
                    }
                    if hasError && !self.isRecording {
                        self.stopEngineInternal()
                    }
                }
            }
        } catch {
            stopEngineInternal()
            errorMessage = "启动录音失败：\(error.localizedDescription)"
        }
    }

    /// 松开手指时结束录音；若 cancelled 为 true 则丢弃文本不发送
    func finishHoldToTalk(cancelled: Bool) -> String? {
        guard isRecording else { return nil }
        let capturedText = liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        stopEngineInternal()
        isRecording = false
        isCancellingBySlideUp = false
        waveformLevels = Array(repeating: 0.18, count: 7)

        if cancelled {
            liveTranscript = ""
            return nil
        }
        liveTranscript = ""
        return capturedText.isEmpty ? nil : capturedText
    }

    private func stopEngineInternal() {
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        #if !os(macOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }

    private func pushWaveformSample(_ level: CGFloat) {
        guard isRecording else { return }
        var updated = waveformLevels
        updated.removeFirst()
        updated.append(level)
        waveformLevels = updated
    }

    nonisolated private static func attachAudioTap(
        on inputNode: AVAudioInputNode,
        format: AVAudioFormat,
        request: SFSpeechAudioBufferRecognitionRequest,
        onLevel: @escaping @Sendable (CGFloat) -> Void
    ) {
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
            let normalized = computeNormalizedLevel(from: buffer)
            onLevel(normalized)
        }
    }

    nonisolated private static func computeNormalizedLevel(from buffer: AVAudioPCMBuffer) -> CGFloat {
        guard let channelData = buffer.floatChannelData?[0] else { return 0.2 }
        let frameCount = Int(buffer.frameLength)
        guard frameCount > 0 else { return 0.2 }

        var sumSquares: Float = 0
        for i in 0 ..< frameCount {
            let sample = channelData[i]
            sumSquares += sample * sample
        }
        let rms = sqrt(sumSquares / Float(frameCount))
        let avgPower = 20 * log10(max(rms, 0.000_01))
        // 将 -50dB ~ -8dB 映射到 0.18 ~ 1.0
        let clamped = max(-50.0, min(-8.0, avgPower))
        let ratio = (clamped + 50.0) / 42.0
        return CGFloat(0.18 + ratio * 0.82)
    }

    nonisolated private static func requestSpeechPermission() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }
    }
}
