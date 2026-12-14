/**
 * 应用全局常量定义（存储键、测试地址、默认模型列表等，与 iOS 端对齐）
 */
export class StorageKeys {
  static readonly PREFS_NAME: string = 'agy_public';
  static readonly PROXY_CONFIG: string = 'agy.public.proxyConfig';
  static readonly CACHED_NODES: string = 'agy.public.cachedNodes';
  static readonly ACTIVE_URL: string = 'agy.public.activeURL';
  static readonly REMEMBERED_DEVICES: string = 'agy.public.rememberedDevices';
  static readonly USE_NATIVE_INPUT_BAR: string = 'agy.public.useNativeInputBar';
  static readonly AUTO_SEND_ON_VOICE_RELEASE: string = 'agy.public.autoSendOnVoiceRelease';
  static readonly APP_COLOR_SCHEME: string = 'agy.public.appColorScheme';
  static readonly HAS_COMPLETED_ONBOARDING: string = 'agy.public.hasCompletedOnboarding';
  static readonly SUB_URL: string = 'agy.public.subURL';
  static readonly USE_NATIVE_WORKSPACE: string = 'agy.public.useNativeWorkspace';
  static readonly LAST_INSTANCE_UUID: string = 'agy.public.lastInstanceUuid';
}

export class AppConstants {
  static readonly OFFICIAL_PORTAL_URL: string = 'https://antigravity.google.com';
  static readonly LATENCY_TEST_URL: string = 'https://www.gstatic.com/generate_204';
  static readonly SUBSCRIPTION_USER_AGENT: string = 'ClashMetaForAndroid/2.10.1';
  static readonly DEFAULT_FALLBACK_MODELS: string[] = [
    'Gemini 4 Hydrogen Medium',
    'Gemini 4 Carbon High',
    'Gemini 4 Flash',
    'Gemini 4 Pro'
  ];
  static readonly CANCEL_SLIDE_THRESHOLD_VP: number = -56;
  static readonly MAX_ATTACHMENT_COUNT: number = 9;
  static readonly MAX_ATTACHMENT_BYTES: number = 15 * 1024 * 1024;
  static readonly DEFAULT_ANDROID_CHROME_UA: string =
    'Mozilla/5.0 (Linux; Android 14; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/132.0.0.0 Mobile Safari/537.36';
  static readonly ANTIGRAVITY_REMOTE_UA: string = 'Antigravity/2.40.0 HarmonyOS';
}
