import Foundation

/// 全局持久化键名（与 Android / HarmonyOS 端保持一致）
nonisolated enum StorageKeys {
    static let proxyConfig = "agy.public.proxyConfig"
    static let cachedNodes = "agy.public.cachedNodes"
    static let activeURL = "agy.public.activeURL"
    static let rememberedDevices = "agy.public.rememberedDevices"
    static let useNativeInputBar = "agy.public.useNativeInputBar"
    static let autoSendOnVoiceRelease = "agy.public.autoSendOnVoiceRelease"
    static let appColorScheme = "agy.public.appColorScheme"
    static let hasCompletedOnboarding = "agy.public.hasCompletedOnboarding"
    static let subscriptionURL = "agy.public.subURL"
    static let useNativeWorkspace = "agy.public.useNativeWorkspace"
    static let lastInstanceUuid = "agy.public.lastInstanceUuid"
    static let lastInstanceName = "agy.public.lastInstanceName"
    static let lastCascadeId = "agy.public.lastCascadeId"
    static let lastCascadeTitle = "agy.public.lastCascadeTitle"
    static let lastCascadeStepCount = "agy.public.lastCascadeStepCount"
    static let lastWorkspaceUri = "agy.public.lastWorkspaceUri"
    static let voiceRecognitionEngine = "agy.public.voiceRecognitionEngine"
    static let hasPromptedVoiceHint = "agy.public.hasPromptedVoiceHint"
}

/// 全局业务与协议常量
nonisolated enum AppConstants {
    static let officialPortalURL = "https://antigravity.google.com"
    static let latencyTestURL = "https://www.gstatic.com/generate_204"
    static let subscriptionUserAgent = "ClashMetaForAndroid/2.10.1"
    static let defaultFallbackModels = [
        "Gemini 4 Hydrogen Medium",
        "Gemini 4 Carbon High",
        "Gemini 4 Flash",
        "Gemini 4 Pro"
    ]
    static let cancelSlideThreshold: Double = -56.0
    static let maxAttachmentCount: Int = 9
    static let maxAttachmentBytes: Int = 15 * 1024 * 1024

    static var platformSafariUA: String {
        #if os(macOS)
        return "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_5) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.0 Safari/605.1.15"
        #else
        return "Mozilla/5.0 (iPhone; CPU iPhone OS 27_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.0 Mobile/15E148 Safari/604.1"
        #endif
    }

    static var antigravityRemoteUA: String {
        #if os(macOS)
        return "AntigravityMacNative/1.2"
        #else
        return "AntigravityIOSNative/1.2"
        #endif
    }

    static var gitCommitHash: String {
        BuildMetadata.gitCommitHash
    }

    static var versionDisplay: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.2.0"
        return "v\(short) (build \(gitCommitHash))"
    }
}
