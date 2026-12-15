import AVFoundation
import Foundation
import Observation
import Speech
#if canImport(UIKit)
import UIKit
#endif

/// 非 MainActor 隔离的音频采集桥接器（运行在 AVAudioEngine 实时音频回调线程）
private nonisolated final class VoiceAudioTapBridge: @unchecked Sendable {
    private let lock = NSLock()
    private var pcmBuffer = Data()
    private let maxPcmBytes = 16_000 * 2 * 60 // 最长 60 秒 16kHz 16-bit 单声道 PCM
    private let targetFormat: AVAudioFormat
    private var converter: AVAudioConverter?
    private let recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private let onLevel: @Sendable (Float) -> Void

    init(
        recognitionRequest: SFSpeechAudioBufferRecognitionRequest?,
        onLevel: @escaping @Sendable (Float) -> Void
    ) {
        self.targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: 16_000,
            channels: 1,
            interleaved: true
        )!
        self.recognitionRequest = recognitionRequest
        self.onLevel = onLevel
    }

    func handleBuffer(_ buffer: AVAudioPCMBuffer) {
        recognitionRequest?.append(buffer)

        let level = Self.computeBufferLevel(buffer)
        onLevel(level)

        if recognitionRequest == nil {
            appendConvertedPcm16(from: buffer)
        }
    }

    func drainPcmData() -> Data {
        lock.lock()
        defer { lock.unlock() }
        let out = pcmBuffer
        pcmBuffer.removeAll(keepingCapacity: false)
        return out
    }

    private func appendConvertedPcm16(from buffer: AVAudioPCMBuffer) {
        lock.lock()
        defer { lock.unlock() }
        guard pcmBuffer.count < maxPcmBytes else { return }

        let srcFormat = buffer.format
        if srcFormat.commonFormat == .pcmFormatInt16,
           srcFormat.sampleRate == 16_000,
           srcFormat.channelCount == 1,
           let channelData = buffer.int16ChannelData {
            let byteCount = Int(buffer.frameLength) * 2
            let raw = Data(bytes: channelData[0], count: byteCount)
            appendCapped(raw)
            return
        }

        if converter == nil || converter?.inputFormat != srcFormat {
            converter = AVAudioConverter(from: srcFormat, to: targetFormat)
        }
        guard let converter else { return }

        let ratio = 16_000.0 / max(1.0, srcFormat.sampleRate)
        let outFrameCap = max(1, AVAudioFrameCount(Double(buffer.frameLength) * ratio + 64))
        guard let outBuf = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outFrameCap) else {
            return
        }

        final class InputBox: @unchecked Sendable {
            var consumed = false
            let buf: AVAudioPCMBuffer
            init(_ buf: AVAudioPCMBuffer) { self.buf = buf }
        }
        let box = InputBox(buffer)
        var convError: NSError?
        converter.convert(to: outBuf, error: &convError) { _, outStatus in
            if box.consumed {
                outStatus.pointee = .noDataNow
                return nil
            }
            box.consumed = true
            outStatus.pointee = .haveData
            return box.buf
        }
        guard convError == nil,
              outBuf.frameLength > 0,
              let channelData = outBuf.int16ChannelData else { return }

        let byteCount = Int(outBuf.frameLength) * 2
        let raw = Data(bytes: channelData[0], count: byteCount)
        appendCapped(raw)
    }

    private func appendCapped(_ chunk: Data) {
        let remaining = maxPcmBytes - pcmBuffer.count
        guard remaining > 0 else { return }
        if chunk.count <= remaining {
            pcmBuffer.append(chunk)
        } else {
            pcmBuffer.append(chunk.prefix(remaining))
        }
    }

    private static func computeBufferLevel(_ buffer: AVAudioPCMBuffer) -> Float {
        let frames = Int(buffer.frameLength)
        guard frames > 0 else { return 0.14 }

        var sumSquares: Double = 0
        if let floatData = buffer.floatChannelData {
            let ptr = floatData[0]
            let stride = max(1, frames / 128)
            var count = 0
            var idx = 0
            while idx < frames {
                let sample = Double(ptr[idx])
                sumSquares += sample * sample
                count += 1
                idx += stride
            }
            let rms = sqrt(sumSquares / Double(max(1, count)))
            return min(1.0, max(0.14, Float(rms * 6.5)))
        }
        if let int16Data = buffer.int16ChannelData {
            let ptr = int16Data[0]
            let stride = max(1, frames / 128)
            var count = 0
            var idx = 0
            while idx < frames {
                let sample = Double(ptr[idx]) / 32768.0
                sumSquares += sample * sample
                count += 1
                idx += stride
            }
            let rms = sqrt(sumSquares / Double(max(1, count)))
            return min(1.0, max(0.14, Float(rms * 6.5)))
        }
        return 0.18
    }
}

/// 跨平台三引擎语音控制器（支持本机离线识别、系统语音识别与 16kHz WAV 音频直发）
@Observable
@MainActor
final class VoiceInputController {
    @ObservationIgnored private let appState: AppState?

    var isRecording: Bool = false
    var isTranscribing: Bool = false
    var isDraftFillOnly: Bool = false
    var activeCaptureMode: ActiveVoiceCaptureMode = .systemSpeech
    var recordingDurationSec: Int = 0
    var isCancellingBySlideUp: Bool = false
    var liveTranscript: String = ""
    var waveformLevels: [Float] = Array(repeating: 0.18, count: 7)
    var errorMessage: String? = nil

    var isAudioClipMode: Bool {
        activeCaptureMode == .wavAudioClip
    }

    @ObservationIgnored private var audioEngine: AVAudioEngine?
    @ObservationIgnored private var speechRecognizer: SFSpeechRecognizer?
    @ObservationIgnored private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var recognitionTask: SFSpeechRecognitionTask?
    @ObservationIgnored private var tapBridge: VoiceAudioTapBridge?
    @ObservationIgnored private var durationTimerTask: Task<Void, Never>?
    @ObservationIgnored private var sessionId: String = ""
    @ObservationIgnored private var recordStartUptimeMs: Int64 = 0
    @ObservationIgnored private var isFinalTranscriptReceived: Bool = false
    @ObservationIgnored private var finalTranscriptWaiters: [CheckedContinuation<Void, Never>] = []

    init(appState: AppState? = nil) {
        self.appState = appState
    }

    func updateCancellingBySlideUp(_ cancelling: Bool) {
        guard isCancellingBySlideUp != cancelling else { return }
        isCancellingBySlideUp = cancelling
        if cancelling {
            AgyHaptics.warning()
        } else {
            AgyHaptics.light()
        }
    }

    /// 检查当前设备是否支持中文离线端侧语音识别
    func isOnDeviceRecognitionSupported() -> Bool {
        let zhRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN")) ?? SFSpeechRecognizer()
        return zhRecognizer?.supportsOnDeviceRecognition ?? false
    }

    /// 判断当前引擎是否处于“转文字”模式
    func canTranscribeSpeechToText() -> Bool {
        let engine = appState?.voiceRecognitionEngine ?? .system
        return engine == .onDevice || engine == .system
    }

    private func decideCaptureMode(forceTextOnly: Bool) -> ActiveVoiceCaptureMode {
        let engine = appState?.voiceRecognitionEngine ?? .system
        if forceTextOnly {
            return engine == .onDevice ? .onDeviceSpeech : .systemSpeech
        }
        switch engine {
        case .onDevice: return .onDeviceSpeech
        case .system: return .systemSpeech
        case .audioClip: return .wavAudioClip
        }
    }

    func startHoldToTalk(forceTextOnly: Bool = false) async {
        guard !isRecording, !isTranscribing else { return }

        errorMessage = nil
        liveTranscript = ""
        recordingDurationSec = 0
        isCancellingBySlideUp = false
        waveformLevels = Array(repeating: 0.18, count: 7)
        isFinalTranscriptReceived = false

        let mode = decideCaptureMode(forceTextOnly: forceTextOnly)
        activeCaptureMode = mode
        isDraftFillOnly = forceTextOnly

        let micGranted = await requestMicrophonePermission()
        guard micGranted else {
            errorMessage = "未获得麦克风权限，请在系统设置中允许访问麦克风"
            AgyHaptics.error()
            return
        }

        if mode != .wavAudioClip {
            let speechStatus = await requestSpeechPermission()
            guard speechStatus == .authorized else {
                errorMessage = "未获得语音识别权限，请在系统设置中开启语音识别"
                AgyHaptics.error()
                return
            }
        }

        let newSessionId = UUID().uuidString
        sessionId = newSessionId
        recordStartUptimeMs = Int64(ProcessInfo.processInfo.systemUptime * 1000)

        do {
            try startAudioPipeline(sessionId: newSessionId, mode: mode)
            isRecording = true
            startDurationTicker(sessionId: newSessionId)
            AgyHaptics.medium()
        } catch {
            teardownAudioPipeline(deactivateSession: true)
            errorMessage = "无法启动录音引擎：\(error.localizedDescription)"
            AgyHaptics.error()
        }
    }

    func finishHoldToTalk(cancelled: Bool) async -> VoiceCaptureResult? {
        guard isRecording else { return nil }

        let currentSessionId = sessionId
        let elapsedMs = Int64(ProcessInfo.processInfo.systemUptime * 1000) - recordStartUptimeMs
        let capturedMode = activeCaptureMode
        let bridge = tapBridge

        durationTimerTask?.cancel()
        durationTimerTask = nil

        if cancelled || isCancellingBySlideUp || elapsedMs < 400 {
            let tooShort = !cancelled && !isCancellingBySlideUp && elapsedMs < 400
            teardownAudioPipeline(deactivateSession: true)
            resetCaptureState()
            if tooShort {
                errorMessage = "说话时间太短，请按住说话"
            }
            return nil
        }

        isRecording = false

        if capturedMode == .wavAudioClip {
            teardownAudioPipeline(deactivateSession: true)
            let pcmData = bridge?.drainPcmData() ?? Data()
            let estimatedSec = max(1, max(recordingDurationSec, Int(elapsedMs / 1000)))
            resetCaptureState()
            guard pcmData.count >= 3200 else {
                errorMessage = "未录制到有效语音，请重试"
                return nil
            }
            let wavData = Self.wrapPcmAsWav(pcmData)
            let stamp = Int64(Date.now.timeIntervalSince1970)
            AgyHaptics.success()
            return .audioClip(wavBytes: wavData, durationSec: estimatedSec, fileName: "voice_\(stamp).wav")
        }

        // 语音识别模式：停止采集并短暂等待尾包识别结束（最长 650ms）
        stopInputTapKeepRecognizerRunning()
        if !isFinalTranscriptReceived {
            isTranscribing = true
            await waitForFinalTranscript(timeoutMs: 650)
        }

        let text = liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        if sessionId == currentSessionId {
            teardownAudioPipeline(deactivateSession: true)
            resetCaptureState()
        }

        if text.isEmpty {
            errorMessage = "未识别到清晰语音，请靠近麦克风重试"
            return nil
        }
        AgyHaptics.success()
        return .transcript(text)
    }

    func destroy() {
        durationTimerTask?.cancel()
        durationTimerTask = nil
        teardownAudioPipeline(deactivateSession: false)
        resetCaptureState()
    }

    // MARK: - 音频采集与识别管线

    private func startAudioPipeline(sessionId: String, mode: ActiveVoiceCaptureMode) throws {
        teardownAudioPipeline(deactivateSession: false)

        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
        try session.setActive(true, options: .notifyOthersOnDeactivation)
        #endif

        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            throw NSError(domain: "AgyVoice", code: -1, userInfo: [NSLocalizedDescriptionKey: "当前麦克风输入格式不可用"])
        }

        var request: SFSpeechAudioBufferRecognitionRequest? = nil
        if mode != .wavAudioClip {
            let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN")) ?? SFSpeechRecognizer()
            guard let recognizer, recognizer.isAvailable else {
                throw NSError(domain: "AgyVoice", code: -2, userInfo: [NSLocalizedDescriptionKey: "系统语音识别服务暂不可用"])
            }
            let speechReq = SFSpeechAudioBufferRecognitionRequest()
            speechReq.shouldReportPartialResults = true
            if mode == .onDeviceSpeech {
                if recognizer.supportsOnDeviceRecognition {
                    speechReq.requiresOnDeviceRecognition = true
                } else {
                    speechReq.requiresOnDeviceRecognition = false
                    appState?.showToast("当前设备暂未就绪中文离线语音模型，已临时切换系统语音识别")
                }
            }
            self.speechRecognizer = recognizer
            self.recognitionRequest = speechReq
            request = speechReq

            self.recognitionTask = recognizer.recognitionTask(with: speechReq) { [weak self] result, error in
                let text = result?.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let isFinal = result?.isFinal ?? false
                let errDesc = error?.localizedDescription
                Task { @MainActor [weak self] in
                    guard let self, self.sessionId == sessionId else { return }
                    if !text.isEmpty {
                        self.liveTranscript = text
                    }
                    if isFinal || errDesc != nil {
                        self.isFinalTranscriptReceived = true
                        self.resolveFinalWaiters()
                    }
                }
            }
        }

        let bridge = VoiceAudioTapBridge(recognitionRequest: request) { [weak self] level in
            Task { @MainActor [weak self] in
                guard let self, self.sessionId == sessionId, self.isRecording else { return }
                var next = self.waveformLevels
                if next.count >= 7 {
                    next.removeFirst()
                    next.append(level)
                    self.waveformLevels = next
                }
            }
        }
        self.tapBridge = bridge

        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { buffer, _ in
            bridge.handleBuffer(buffer)
        }

        engine.prepare()
        try engine.start()
        self.audioEngine = engine
    }

    private func stopInputTapKeepRecognizerRunning() {
        audioEngine?.stop()
        audioEngine?.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()
    }

    private func teardownAudioPipeline(deactivateSession: Bool) {
        audioEngine?.stop()
        audioEngine?.inputNode.removeTap(onBus: 0)
        audioEngine = nil

        recognitionRequest?.endAudio()
        recognitionRequest = nil

        recognitionTask?.cancel()
        recognitionTask = nil
        speechRecognizer = nil
        tapBridge = nil
        resolveFinalWaiters()

        if deactivateSession {
            #if os(iOS)
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            #endif
        }
    }

    private func resetCaptureState() {
        isRecording = false
        isTranscribing = false
        isDraftFillOnly = false
        isCancellingBySlideUp = false
        recordingDurationSec = 0
        waveformLevels = Array(repeating: 0.18, count: 7)
    }

    private func startDurationTicker(sessionId: String) {
        durationTimerTask?.cancel()
        durationTimerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                guard let self, self.sessionId == sessionId, self.isRecording else { break }
                let elapsedSec = Int((Int64(ProcessInfo.processInfo.systemUptime * 1000) - self.recordStartUptimeMs) / 1000)
                if elapsedSec != self.recordingDurationSec {
                    self.recordingDurationSec = elapsedSec
                }
            }
        }
    }

    private func waitForFinalTranscript(timeoutMs: Int) async {
        guard !isFinalTranscriptReceived else { return }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { @MainActor [weak self] in
                await withCheckedContinuation { cont in
                    guard let self, !self.isFinalTranscriptReceived else {
                        cont.resume()
                        return
                    }
                    self.finalTranscriptWaiters.append(cont)
                }
            }
            group.addTask {
                try? await Task.sleep(for: .milliseconds(timeoutMs))
            }
            await group.next()
            group.cancelAll()
            resolveFinalWaiters()
        }
    }

    private func resolveFinalWaiters() {
        let waiters = finalTranscriptWaiters
        finalTranscriptWaiters.removeAll()
        for waiter in waiters {
            waiter.resume()
        }
    }

    private func requestMicrophonePermission() async -> Bool {
        #if os(iOS)
        return await withCheckedContinuation { cont in
            AVAudioApplication.requestRecordPermission { granted in
                cont.resume(returning: granted)
            }
        }
        #else
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return true
        case .notDetermined:
            return await withCheckedContinuation { cont in
                AVCaptureDevice.requestAccess(for: .audio) { granted in
                    cont.resume(returning: granted)
                }
            }
        default:
            return false
        }
        #endif
    }

    private func requestSpeechPermission() async -> SFSpeechRecognizerAuthorizationStatus {
        let current = SFSpeechRecognizer.authorizationStatus()
        if current != .notDetermined {
            return current
        }
        return await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { status in
                cont.resume(returning: status)
            }
        }
    }

    // MARK: - 静态可测纯函数工具（与安卓端对齐）

    /// 将语音识别结果安全追加到当前输入草稿（ASCII 词边界自动补充空格）
    nonisolated static func appendTranscriptToDraft(_ existingDraft: String, recognizedText: String) -> String {
        let clean = recognizedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return existingDraft }
        guard !existingDraft.isEmpty else { return clean }
        guard let lastChar = existingDraft.last, let firstChar = clean.first else { return existingDraft }
        let needSpace = isAsciiWordChar(lastChar) && isAsciiWordChar(firstChar)
        return needSpace ? "\(existingDraft) \(clean)" : "\(existingDraft)\(clean)"
    }

    private nonisolated static func isAsciiWordChar(_ ch: Character) -> Bool {
        guard let scalar = ch.unicodeScalars.first, ch.unicodeScalars.count == 1 else { return false }
        let v = scalar.value
        return (v >= 0x61 && v <= 0x7A) || (v >= 0x41 && v <= 0x5A) || (v >= 0x30 && v <= 0x39)
    }

    /// 为 16-bit PCM 字节流封装标准 44 字节 RIFF/WAVE 文件头
    nonisolated static func wrapPcmAsWav(
        _ pcmData: Data,
        sampleRate: Int = 16_000,
        channels: Int = 1,
        bitsPerSample: Int = 16
    ) -> Data {
        let byteRate = UInt32(sampleRate * channels * (bitsPerSample / 8))
        let blockAlign = UInt16(channels * (bitsPerSample / 8))
        let dataLen = UInt32(pcmData.count)
        let chunkSize = UInt32(36) + dataLen

        var out = Data(capacity: 44 + pcmData.count)
        out.append(contentsOf: [0x52, 0x49, 0x46, 0x46]) // "RIFF"
        appendUInt32LE(chunkSize, to: &out)
        out.append(contentsOf: [0x57, 0x41, 0x56, 0x45]) // "WAVE"
        out.append(contentsOf: [0x66, 0x6D, 0x74, 0x20]) // "fmt "
        appendUInt32LE(16, to: &out)                      // Subchunk1Size (PCM=16)
        appendUInt16LE(1, to: &out)                       // AudioFormat (PCM=1)
        appendUInt16LE(UInt16(channels), to: &out)
        appendUInt32LE(UInt32(sampleRate), to: &out)
        appendUInt32LE(byteRate, to: &out)
        appendUInt16LE(blockAlign, to: &out)
        appendUInt16LE(UInt16(bitsPerSample), to: &out)
        out.append(contentsOf: [0x64, 0x61, 0x74, 0x61]) // "data"
        appendUInt32LE(dataLen, to: &out)
        out.append(pcmData)
        return out
    }

    private nonisolated static func appendUInt32LE(_ val: UInt32, to data: inout Data) {
        var le = val.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    private nonisolated static func appendUInt16LE(_ val: UInt16, to data: inout Data) {
        var le = val.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }
}
