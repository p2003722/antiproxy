package top.pengyg.antiproxy.common

/**
 * 全局应用常量（存储键、测试接口、默认模型列表与手势阈值，与 iOS / HarmonyOS 版本完全对齐）
 */
object StorageKeys {
    const val PREFS_NAME = "agy_public"
    const val PROXY_CONFIG = "agy.public.proxyConfig"
    const val CACHED_NODES = "agy.public.cachedNodes"
    const val ACTIVE_URL = "agy.public.activeURL"
    const val REMEMBERED_DEVICES = "agy.public.rememberedDevices"
    const val USE_NATIVE_INPUT_BAR = "agy.public.useNativeInputBar"
    const val AUTO_SEND_ON_VOICE_RELEASE = "agy.public.autoSendOnVoiceRelease"
    const val APP_COLOR_SCHEME = "agy.public.appColorScheme"
    const val HAS_COMPLETED_ONBOARDING = "agy.public.hasCompletedOnboarding"
    const val SUB_URL = "agy.public.subURL"
    const val USE_NATIVE_WORKSPACE = "agy.public.useNativeWorkspace"
    const val LAST_INSTANCE_UUID = "agy.public.lastInstanceUuid"
    const val LAST_INSTANCE_NAME = "agy.public.lastInstanceName"
    const val LAST_CASCADE_ID = "agy.public.lastCascadeId"
    const val LAST_CASCADE_TITLE = "agy.public.lastCascadeTitle"
    const val LAST_CASCADE_STEP_COUNT = "agy.public.lastCascadeStepCount"
    const val LAST_WORKSPACE_URI = "agy.public.lastWorkspaceUri"
    const val VOICE_RECOGNITION_ENGINE = "agy.public.voiceRecognitionEngine"
    const val SHERPA_MODEL_ID = "agy.public.sherpaModelId"
    const val HAS_PROMPTED_SHERPA_DOWNLOAD = "agy.public.hasPromptedSherpaDownload"
}

object AppConstants {
    const val OFFICIAL_PORTAL_URL = "https://antigravity.google.com"
    const val LATENCY_TEST_URL = "https://www.gstatic.com/generate_204"
    const val SUBSCRIPTION_USER_AGENT = "ClashMetaForAndroid/2.10.1"
    val DEFAULT_FALLBACK_MODELS = listOf(
        "Gemini 4 Hydrogen Medium",
        "Gemini 4 Carbon High",
        "Gemini 4 Flash",
        "Gemini 4 Pro"
    )
    const val CANCEL_SLIDE_THRESHOLD_DP = -56f
    const val MAX_ATTACHMENT_COUNT = 9
    const val MAX_ATTACHMENT_BYTES = 15 * 1024 * 1024L
    const val DEFAULT_ANDROID_CHROME_UA =
        "Mozilla/5.0 (Linux; Android 14; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/132.0.0.0 Mobile Safari/537.36"
    const val ANTIGRAVITY_REMOTE_UA = "AntigravityAndroidNative/1.0"
}
