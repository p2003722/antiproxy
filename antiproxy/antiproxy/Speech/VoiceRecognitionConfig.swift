import Foundation

/// 语音输入识别引擎模式（可在「我的」与「设置」中随时切换）
nonisolated enum VoiceRecognitionEngine: String, Codable, CaseIterable, Identifiable, Sendable {
    case onDevice = "on_device"
    case system = "system"
    case audioClip = "audio_clip"

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .onDevice: return "端侧离线"
        case .system: return "系统识别"
        case .audioClip: return "直发语音"
        }
    }

    var fullTitle: String {
        switch self {
        case .onDevice: return "设备端离线识别（推荐）"
        case .system: return "系统语音识别"
        case .audioClip: return "原生语音消息（WAV）"
        }
    }

    var description: String {
        switch self {
        case .onDevice:
            return "优先使用 Apple 设备端离线语音模型实时转写，无需额外下载模型包"
        case .system:
            return "调用系统 SFSpeechRecognizer 在线增强识别，标点与多语种准确度更高"
        case .audioClip:
            return "录制 16kHz 单声道 WAV 清晰语音作为音频附件直接发送给远端智能体"
        }
    }

    static func fromId(_ raw: String?) -> VoiceRecognitionEngine {
        guard let raw, let matched = Self(rawValue: raw) else {
            return .onDevice
        }
        return matched
    }
}

/// 语音采集结果：端侧/系统识别输出转写文本；直发语音或回退录音输出 WAV 语音附件
nonisolated enum VoiceCaptureResult: Sendable {
    case transcript(String)
    case audioClip(wavBytes: Data, durationSec: Int, fileName: String)
}

/// 单次按住说话实际采用的底层采集模式
nonisolated enum ActiveVoiceCaptureMode: Sendable {
    case onDeviceSpeech
    case systemSpeech
    case wavAudioClip
}
