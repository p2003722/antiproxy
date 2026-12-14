import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { AppConstants, StorageKeys } from '../common/Constants';
import {
  createDefaultProxyConfig,
  normalizeLoadedProxyConfig,
  ProxyConfig,
  proxyNodeKey
} from '../model/ProxyConfig';
import {
  AppColorScheme,
  ALL_COLOR_SCHEMES,
  RememberedDevice,
  RemoteAttachment
} from '../model/RemoteModels';
import { TunnelStatus } from '../model/TunnelStatus';
import { ProxyURLParser } from '../parser/ProxyURLParser';
import { Haptics } from '../util/Haptics';

const EXCLUDED_MODEL_NAMES: string[] = ['High', 'Medium', 'Low', 'Turbo', 'Fast'];
const DEVICE_SLUG_REGEX: RegExp = /^https?:\/\/[^/]*antigravity\.google[^/]*\/r\/([^/?#]+)/i;

/**
 * 应用全局可观察状态（ArkUI 状态管理 V2 单例，负责持久化代理配置、记忆远程主机与 UI 实时态）
 */
@ObservedV2
export class AppState {
  @Trace proxyConfig: ProxyConfig = createDefaultProxyConfig();
  @Trace cachedNodes: ProxyConfig[] = [];
  @Trace nodeLatencies: Record<string, number> = {};
  @Trace hasCompletedLatencyTest: boolean = false;
  @Trace activeURLString: string = AppConstants.OFFICIAL_PORTAL_URL;
  @Trace rememberedDevices: RememberedDevice[] = [];
  @Trace hasCompletedOnboarding: boolean = false;
  @Trace showOnboardingSheet: boolean = false;
  @Trace useNativeInputBar: boolean = true;
  @Trace useNativeWorkspace: boolean = true;
  @Trace lastInstanceUuid: string = '';
  @Trace autoSendOnVoiceRelease: boolean = true;
  @Trace appColorScheme: AppColorScheme = AppColorScheme.System;
  @Trace systemIsDark: boolean = false;
  @Trace subscriptionURL: string = '';

  @Trace tunnelStatus: TunnelStatus = TunnelStatus.idle();
  @Trace pageProgress: number = 0;
  @Trace isPageLoading: boolean = true;
  @Trace pageLoadError: string | null = null;
  @Trace isOnAuthPage: boolean = false;
  @Trace hasDetectedRemoteInput: boolean = false;
  @Trace pendingAttachments: RemoteAttachment[] = [];
  @Trace activeModelName: string = '';
  @Trace availableModels: string[] = [];
  @Trace hasPendingApproval: boolean = false;
  @Trace pendingApprovalHint: string = '';
  @Trace toastMessage: string | null = null;

  private prefs: preferences.Preferences | null = null;
  private appContext: common.UIAbilityContext | null = null;
  private toastTimerId: number = -1;

  /**
   * 在 EntryAbility.onCreate 中初始化持久化存储并加载用户配置
   */
  init(context: common.UIAbilityContext): void {
    this.appContext = context;
    try {
      const p = preferences.getPreferencesSync(context, { name: StorageKeys.PREFS_NAME });
      this.prefs = p;

      // 1. 已记忆的远程设备
      const rawDevices = p.getSync(StorageKeys.REMEMBERED_DEVICES, '') as string;
      const loadedDevices: RememberedDevice[] = [];
      if (rawDevices.length > 0) {
        try {
          const parsed = JSON.parse(rawDevices) as RememberedDevice[];
          for (let i = 0; i < parsed.length; i++) {
            const item = parsed[i];
            if (item && typeof item.deviceSlug === 'string' &&
              EXCLUDED_MODEL_NAMES.indexOf(item.displayName) < 0) {
              loadedDevices.push({
                deviceSlug: item.deviceSlug,
                displayName: item.displayName || '',
                lastProjectName: item.lastProjectName || '',
                lastURLString: item.lastURLString || '',
                lastVisitedAt: typeof item.lastVisitedAt === 'number' ? item.lastVisitedAt : Date.now()
              });
            }
          }
        } catch (_) {
          // 忽略损坏缓存
        }
      }
      this.rememberedDevices = loadedDevices;

      // 2. 当前代理节点配置（同步自愈历史缓存中的 Unicode 转义节点名称）
      const rawProxy = p.getSync(StorageKeys.PROXY_CONFIG, '') as string;
      if (rawProxy.length > 0) {
        try {
          const parsedProxy = JSON.parse(rawProxy) as Partial<ProxyConfig>;
          const loaded = normalizeLoadedProxyConfig(parsedProxy);
          const originalName = loaded.name;
          AppState.sanitizeLoadedNode(loaded);
          this.proxyConfig = loaded;
          if (loaded.name !== originalName) {
            this.saveString(StorageKeys.PROXY_CONFIG, JSON.stringify(loaded));
          }
        } catch (_) {
          this.proxyConfig = createDefaultProxyConfig();
        }
      } else {
        this.proxyConfig = createDefaultProxyConfig();
      }

      // 3. 缓存节点池（同步自愈历史 Emoji 转义名称）
      const rawCached = p.getSync(StorageKeys.CACHED_NODES, '') as string;
      const loadedNodes: ProxyConfig[] = [];
      let cachedChanged = false;
      if (rawCached.length > 0) {
        try {
          const parsedList = JSON.parse(rawCached) as Partial<ProxyConfig>[];
          for (let i = 0; i < parsedList.length; i++) {
            const node = normalizeLoadedProxyConfig(parsedList[i]);
            if (AppState.sanitizeLoadedNode(node)) {
              cachedChanged = true;
            }
            loadedNodes.push(node);
          }
        } catch (_) {
          // 忽略
        }
      }
      this.cachedNodes = loadedNodes;
      if (cachedChanged) {
        this.saveString(StorageKeys.CACHED_NODES, JSON.stringify(loadedNodes));
      }

      // 4. 初始活跃地址（最近访问设备 -> 官方大厅）
      const savedURL = p.getSync(StorageKeys.ACTIVE_URL, '') as string;
      if (savedURL.length > 0) {
        this.activeURLString = savedURL;
      } else if (loadedDevices.length > 0) {
        this.activeURLString = loadedDevices[0].lastURLString;
      } else {
        this.activeURLString = AppConstants.OFFICIAL_PORTAL_URL;
      }

      // 5. 引导与交互偏好
      const completed = p.getSync(StorageKeys.HAS_COMPLETED_ONBOARDING, false) as boolean;
      this.hasCompletedOnboarding = completed;
      this.showOnboardingSheet = !completed;

      this.useNativeInputBar = p.getSync(StorageKeys.USE_NATIVE_INPUT_BAR, true) as boolean;
      this.useNativeWorkspace = p.getSync(StorageKeys.USE_NATIVE_WORKSPACE, true) as boolean;
      this.lastInstanceUuid = p.getSync(StorageKeys.LAST_INSTANCE_UUID, '') as string;
      this.autoSendOnVoiceRelease = p.getSync(StorageKeys.AUTO_SEND_ON_VOICE_RELEASE, true) as boolean;
      this.subscriptionURL = p.getSync(StorageKeys.SUB_URL, '') as string;

      const rawScheme = p.getSync(StorageKeys.APP_COLOR_SCHEME, AppColorScheme.System) as string;
      let matchedScheme = AppColorScheme.System;
      for (let i = 0; i < ALL_COLOR_SCHEMES.length; i++) {
        if (ALL_COLOR_SCHEMES[i] === rawScheme) {
          matchedScheme = ALL_COLOR_SCHEMES[i];
          break;
        }
      }
      this.appColorScheme = matchedScheme;
    } catch (_) {
      this.proxyConfig = createDefaultProxyConfig();
      this.activeURLString = AppConstants.OFFICIAL_PORTAL_URL;
      this.showOnboardingSheet = true;
    }
  }

  private static sanitizeLoadedNode(cfg: ProxyConfig): boolean {
    const cleaned = ProxyURLParser.decodeNodeNameEscapes(cfg.name);
    if (cleaned !== cfg.name) {
      cfg.name = cleaned;
      return true;
    }
    return false;
  }

  currentActiveDevice(): RememberedDevice | null {
    const slug = AppState.extractDeviceSlug(this.activeURLString);
    if (slug === null) {
      return null;
    }
    for (let i = 0; i < this.rememberedDevices.length; i++) {
      if (this.rememberedDevices[i].deviceSlug === slug) {
        return this.rememberedDevices[i];
      }
    }
    return null;
  }

  setProxyConfig(config: ProxyConfig): void {
    this.proxyConfig = config;
    this.saveString(StorageKeys.PROXY_CONFIG, JSON.stringify(config));
  }

  setCachedNodes(nodes: ProxyConfig[]): void {
    this.cachedNodes = nodes;
    this.saveString(StorageKeys.CACHED_NODES, JSON.stringify(nodes));
  }

  setNodeLatencies(map: Record<string, number>): void {
    const copy: Record<string, number> = {};
    const keys = Object.keys(map);
    for (let i = 0; i < keys.length; i++) {
      const k = keys[i];
      copy[k] = map[k];
    }
    this.nodeLatencies = copy;
  }

  setSingleNodeLatency(config: ProxyConfig, ms: number): void {
    const copy: Record<string, number> = {};
    const keys = Object.keys(this.nodeLatencies);
    for (let i = 0; i < keys.length; i++) {
      const k = keys[i];
      copy[k] = this.nodeLatencies[k];
    }
    copy[proxyNodeKey(config)] = ms;
    this.nodeLatencies = copy;
  }

  getNodeLatency(config: ProxyConfig): number | null {
    const key = proxyNodeKey(config);
    if (Object.keys(this.nodeLatencies).indexOf(key) >= 0) {
      return this.nodeLatencies[key];
    }
    return null;
  }

  setActiveURLString(urlString: string): void {
    this.activeURLString = urlString;
    this.saveString(StorageKeys.ACTIVE_URL, urlString);
  }

  setRememberedDevices(devices: RememberedDevice[]): void {
    this.rememberedDevices = devices;
    this.saveString(StorageKeys.REMEMBERED_DEVICES, JSON.stringify(devices));
  }

  setHasCompletedOnboarding(completed: boolean): void {
    this.hasCompletedOnboarding = completed;
    this.saveBool(StorageKeys.HAS_COMPLETED_ONBOARDING, completed);
  }

  setUseNativeInputBar(enabled: boolean): void {
    this.useNativeInputBar = enabled;
    this.saveBool(StorageKeys.USE_NATIVE_INPUT_BAR, enabled);
  }

  setUseNativeWorkspace(enabled: boolean): void {
    this.useNativeWorkspace = enabled;
    this.saveBool(StorageKeys.USE_NATIVE_WORKSPACE, enabled);
  }

  setLastInstanceUuid(uuid: string): void {
    this.lastInstanceUuid = uuid;
    this.saveString(StorageKeys.LAST_INSTANCE_UUID, uuid);
  }

  recordNativeInstance(uuid: string, hostName: string): void {
    if (uuid.length === 0) {
      return;
    }
    const targetUrl = `${AppConstants.OFFICIAL_PORTAL_URL}/r/${uuid}`;
    const list = this.rememberedDevices.slice();
    let foundIdx = -1;
    for (let i = 0; i < list.length; i++) {
      if (list[i].deviceSlug === uuid) {
        foundIdx = i;
        break;
      }
    }
    const displayName = hostName.trim().length > 0 ? hostName.trim() : `远程主机 ${uuid.slice(0, 8)}`;
    if (foundIdx >= 0) {
      const prev = list[foundIdx];
      list.splice(foundIdx, 1);
      list.unshift({
        deviceSlug: uuid,
        displayName: displayName,
        lastProjectName: prev.lastProjectName,
        lastURLString: targetUrl,
        lastVisitedAt: Date.now()
      });
    } else {
      list.unshift({
        deviceSlug: uuid,
        displayName: displayName,
        lastProjectName: '',
        lastURLString: targetUrl,
        lastVisitedAt: Date.now()
      });
    }
    this.setRememberedDevices(list);
  }

  setAutoSendOnVoiceRelease(enabled: boolean): void {
    this.autoSendOnVoiceRelease = enabled;
    this.saveBool(StorageKeys.AUTO_SEND_ON_VOICE_RELEASE, enabled);
  }

  setSubscriptionURL(url: string): void {
    this.subscriptionURL = url;
    this.saveString(StorageKeys.SUB_URL, url);
  }

  setAppColorScheme(scheme: AppColorScheme): void {
    this.appColorScheme = scheme;
    this.saveString(StorageKeys.APP_COLOR_SCHEME, scheme);
    this.applyColorMode();
  }

  setHasPendingApproval(pending: boolean, hint: string): void {
    const becamePending = !this.hasPendingApproval && pending;
    this.hasPendingApproval = pending;
    this.pendingApprovalHint = hint;
    if (becamePending) {
      Haptics.warning();
    }
  }

  /**
   * 同步系统外观模式到 ApplicationContext（控制原生页面与弹出面板主题）
   */
  applyColorMode(): void {
    if (!this.appContext) {
      return;
    }
    try {
      let mode = ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
      if (this.appColorScheme === AppColorScheme.Dark) {
        mode = ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
      } else if (this.appColorScheme === AppColorScheme.Light) {
        mode = ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;
      }
      this.appContext.getApplicationContext().setColorMode(mode);
    } catch (_) {
      // 忽略不支持的设备异常
    }
  }

  isEffectiveDark(): boolean {
    if (this.appColorScheme === AppColorScheme.Dark) {
      return true;
    }
    if (this.appColorScheme === AppColorScheme.Light) {
      return false;
    }
    return this.systemIsDark;
  }

  /**
   * 自动捕获远程主机路由与机器名称并写入记忆库
   */
  recordDetectedDevice(urlString: string, hostNameHint: string = '', projectHint: string = ''): void {
    const slug = AppState.extractDeviceSlug(urlString);
    if (slug === null) {
      return;
    }

    const cleanedHost = hostNameHint.trim();
    const cleanedProject = projectHint.trim();
    const list = this.rememberedDevices.slice();

    let foundIdx = -1;
    for (let i = 0; i < list.length; i++) {
      if (list[i].deviceSlug === slug) {
        foundIdx = i;
        break;
      }
    }

    if (foundIdx >= 0) {
      const prev = list[foundIdx];
      let nextName = prev.displayName;
      if (cleanedHost.length > 0 && (prev.displayName.startsWith('远程主机 ') || prev.displayName === slug)) {
        nextName = cleanedHost;
      }
      const updated: RememberedDevice = {
        deviceSlug: prev.deviceSlug,
        displayName: nextName,
        lastProjectName: cleanedProject.length > 0 ? cleanedProject : prev.lastProjectName,
        lastURLString: urlString,
        lastVisitedAt: Date.now()
      };
      list.splice(foundIdx, 1);
      list.unshift(updated);
      this.setRememberedDevices(list);
    } else {
      const shortCode = slug.slice(0, 8);
      const initialName = cleanedHost.length === 0 ? `远程主机 ${shortCode}` : cleanedHost;
      const newDevice: RememberedDevice = {
        deviceSlug: slug,
        displayName: initialName,
        lastProjectName: cleanedProject,
        lastURLString: urlString,
        lastVisitedAt: Date.now()
      };
      list.unshift(newDevice);
      this.setRememberedDevices(list);
      this.showToast(`已自动记忆设备：${initialName}`);
    }
  }

  renameDevice(slug: string, newName: string): void {
    const trimmed = newName.trim();
    if (trimmed.length === 0) {
      return;
    }
    const list = this.rememberedDevices.slice();
    for (let i = 0; i < list.length; i++) {
      if (list[i].deviceSlug === slug) {
        const prev = list[i];
        list[i] = {
          deviceSlug: prev.deviceSlug,
          displayName: trimmed,
          lastProjectName: prev.lastProjectName,
          lastURLString: prev.lastURLString,
          lastVisitedAt: prev.lastVisitedAt
        };
        this.setRememberedDevices(list);
        break;
      }
    }
  }

  removeDevice(slug: string): void {
    const filtered: RememberedDevice[] = [];
    for (let i = 0; i < this.rememberedDevices.length; i++) {
      if (this.rememberedDevices[i].deviceSlug !== slug) {
        filtered.push(this.rememberedDevices[i]);
      }
    }
    this.setRememberedDevices(filtered);
  }

  /**
   * 从 https://antigravity.google.com/r/<device-slug>... 中提取设备唯一路由标识
   */
  static extractDeviceSlug(urlString: string): string | null {
    const match = DEVICE_SLUG_REGEX.exec(urlString);
    if (!match || match.length < 2) {
      return null;
    }
    const slug = match[1].trim();
    return slug.length > 0 ? slug : null;
  }

  showToast(text: string): void {
    this.toastMessage = text;
    if (this.toastTimerId >= 0) {
      clearTimeout(this.toastTimerId);
    }
    this.toastTimerId = setTimeout(() => {
      if (this.toastMessage === text) {
        this.toastMessage = null;
      }
    }, 2400);
  }

  private saveString(key: string, value: string): void {
    if (!this.prefs) {
      return;
    }
    try {
      this.prefs.putSync(key, value);
      this.prefs.flush(() => {});
    } catch (_) {
      // 忽略持久化异常
    }
  }

  private saveBool(key: string, value: boolean): void {
    if (!this.prefs) {
      return;
    }
    try {
      this.prefs.putSync(key, value);
      this.prefs.flush(() => {});
    } catch (_) {
      // 忽略持久化异常
    }
  }
}

export const appState: AppState = new AppState();
