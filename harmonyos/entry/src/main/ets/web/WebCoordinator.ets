import { webview } from '@kit.ArkWeb';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants } from '../common/Constants';
import {
  isProxyConfigured,
  ProxyConfig,
  proxyNodeKey,
  ProxyProtocolType
} from '../model/ProxyConfig';
import {
  AppColorScheme,
  colorSchemeToWebValue,
  RemoteAttachment
} from '../model/RemoteModels';
import { TunnelStatus } from '../model/TunnelStatus';
import { WebProxy } from '../core/WebProxy';
import { XrayCore } from '../core/XrayCore';
import { AppState, appState } from '../state/AppState';
import { AttachmentPicker } from '../util/AttachmentPicker';

interface BridgeAttachmentRaw {
  id?: string;
  name?: string;
  isImage?: boolean;
  thumbnail?: string;
}

interface BridgeMessagePayload {
  type?: string;
  ok?: boolean;
  reason?: string;
  frameId?: string;
  present?: boolean;
  items?: BridgeAttachmentRaw[];
  modelName?: string;
  options?: string[];
  pending?: boolean;
  hint?: string;
  hostName?: string;
  projectName?: string;
  url?: string;
}

/**
 * 注入给 ArkWeb 网页端的原生桥接对象（挂载于 window.agyNative）
 */
export class AgyNativeBridge {
  private readonly onMessageCallback: (rawJson: string) => void;

  constructor(onMessageCallback: (rawJson: string) => void) {
    this.onMessageCallback = onMessageCallback;
  }

  postMessage(rawJson: string): void {
    this.onMessageCallback(rawJson);
  }
}

/**
 * 负责管理 ArkWeb 实例、应用内免 VPN 代理绑定以及与原生 ArkUI 的双向指令通信（移植自 WebCoordinator.swift）
 */
export class WebCoordinator {
  readonly controller: webview.WebviewController = new webview.WebviewController();
  readonly nativeBridge: AgyNativeBridge;
  private readonly xray: XrayCore = new XrayCore();

  private attached: boolean = false;
  private pendingURLString: string | null = null;
  private currentLocalPort: number | null = null;
  private lastInjectHitConfirmed: boolean = false;
  private framesWithComposer: Set<string> = new Set<string>();
  private currentPageURL: string = '';
  private hasEnteredAuthPageSinceLogin: boolean = false;
  onProxyReadyCallback: (() => void) | null = null;
  onAuthPageCompletedCallback: (() => void) | null = null;

  constructor() {
    this.nativeBridge = new AgyNativeBridge((rawJson: string) => {
      this.handleBridgeMessage(rawJson);
    });
  }

  getActiveLocalPort(): number | null {
    return this.currentLocalPort;
  }

  /**
   * ArkWeb 控制器挂载完成后配置独立 Chrome Mobile UA 并启动初始隧道与首屏加载
   */
  onControllerAttached(): void {
    this.attached = true;

    try {
      const defaultUA = this.controller.getUserAgent();
      const match = /Chrome\/(\d+\.\d+\.\d+\.\d+)/.exec(defaultUA);
      const chromeVer = match && match.length >= 2 ? match[1] : '132.0.0.0';
      const mobileUA =
        `Mozilla/5.0 (Linux; Android 14; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/${chromeVer} Mobile Safari/537.36`;
      this.controller.setCustomUserAgent(mobileUA);
    } catch (_) {
      try {
        this.controller.setCustomUserAgent(AppConstants.DEFAULT_ANDROID_CHROME_UA);
      } catch (__) {
        // 忽略
      }
    }

    if (this.pendingURLString !== null) {
      const pending = this.pendingURLString;
      this.pendingURLString = null;
      this.loadURL(pending);
    } else if (!appState.useNativeWorkspace || this.currentPageURL.length > 0) {
      const cfg = appState.proxyConfig;
      const target = appState.activeURLString;
      this.applyProxyAndLoad(cfg, target).catch(() => {});
    }

    XrayCore.probeVersion().then((resp: string) => {
      hilog.info(0x0000, 'AgyXray', 'Xray 核心自检: %{public}s', resp);
    }).catch(() => {});
  }

  /**
   * 仅确保本地 Xray 代理隧道就绪（供原生工作台冷启动直连使用，不强依赖 ArkWeb 挂载）
   */
  async ensureTunnelReady(config?: ProxyConfig): Promise<number | null> {
    const targetCfg = config !== undefined ? config : appState.proxyConfig;
    await this.applyProxyInternal(targetCfg, false);
    return this.currentLocalPort;
  }

  /**
   * 应用代理配置到 ArkWeb ProxyController（仅作用于当前 App，不触发系统全局 VPN）
   */
  async applyProxyAndLoad(config: ProxyConfig, urlString?: string): Promise<void> {
    const targetURLString = urlString !== undefined ? urlString : appState.activeURLString;
    if (urlString !== undefined) {
      appState.setActiveURLString(targetURLString);
    }
    await this.applyProxyInternal(config, !appState.useNativeWorkspace || this.attached);
  }

  private async applyProxyInternal(config: ProxyConfig, shouldLoadWeb: boolean): Promise<void> {
    const targetURLString = appState.activeURLString;
    appState.pageLoadError = null;
    appState.isPageLoading = shouldLoadWeb;

    if (config.protocolType === ProxyProtocolType.Direct) {
      await this.xray.stop();
      await WebProxy.clearProxy();
      this.currentLocalPort = null;
      appState.tunnelStatus = TunnelStatus.idle();
      if (this.onProxyReadyCallback !== null) {
        this.onProxyReadyCallback();
      }
      if (shouldLoadWeb) {
        this.loadURL(targetURLString);
      }
      return;
    }

    if (!isProxyConfigured(config)) {
      appState.tunnelStatus = TunnelStatus.failed('未填写节点地址');
      appState.isPageLoading = false;
      return;
    }

    appState.tunnelStatus = TunnelStatus.connecting();

    try {
      const localPort = await this.xray.start(config);
      this.currentLocalPort = localPort;
      await WebProxy.applyLocalProxy(localPort);

      if (this.onProxyReadyCallback !== null) {
        this.onProxyReadyCallback();
      }
      if (shouldLoadWeb) {
        this.loadURL(targetURLString);
      }

      // 直接通过本地 HTTP 代理端口测量端到端延迟
      const pingMs = await XrayCore.probeActiveProxy(localPort);
      if (pingMs !== null) {
        appState.setSingleNodeLatency(config, pingMs);
        appState.tunnelStatus = TunnelStatus.connected(pingMs);
      } else if (appState.cachedNodes.length > 1) {
        const pool = appState.cachedNodes;
        const map = await this.xray.pingNodesBatch(pool, 5);
        appState.setNodeLatencies(map);
        appState.hasCompletedLatencyTest = true;
        const ranked = XrayCore.rankNodesByLatency(pool, map);
        appState.setCachedNodes(ranked);

        if (ranked.length > 0) {
          const best = ranked[0];
          const bestKey = proxyNodeKey(best);
          const hasBest = Object.keys(map).indexOf(bestKey) >= 0;
          if (hasBest && bestKey !== proxyNodeKey(config)) {
            const bestMs = map[bestKey];
            appState.setProxyConfig(best);
            const newPort = await this.xray.start(best);
            this.currentLocalPort = newPort;
            await WebProxy.applyLocalProxy(newPort);
            appState.tunnelStatus = TunnelStatus.connected(bestMs);
            appState.showToast(`已自动切换至更快节点：${best.name} (${bestMs}ms)`);
            if (this.onProxyReadyCallback !== null) {
              this.onProxyReadyCallback();
            }
            if (shouldLoadWeb) {
              this.reloadPage();
            }
            return;
          }
        }
        appState.tunnelStatus = TunnelStatus.failed('节点超时不可达');
      } else {
        appState.tunnelStatus = TunnelStatus.failed('节点超时不可达');
      }
    } catch (e) {
      const errMsg = e instanceof Error ? e.message : String(e);
      appState.isPageLoading = false;
      appState.tunnelStatus = TunnelStatus.failed(errMsg);
      appState.pageLoadError = `代理隧道启动失败：${errMsg}`;
    }
  }

  beginAuthLoginFlow(): void {
    this.hasEnteredAuthPageSinceLogin = false;
    this.loadURL(AppConstants.OFFICIAL_PORTAL_URL);
  }

  loadURL(rawString: string): void {
    const trimmed = rawString.trim();
    if (!/^https?:\/\/\S+/i.test(trimmed)) {
      appState.isPageLoading = false;
      appState.pageLoadError = `远程链接格式无效：${trimmed}`;
      return;
    }
    appState.setActiveURLString(trimmed);
    appState.pageLoadError = null;
    if (!this.attached) {
      this.pendingURLString = trimmed;
      return;
    }
    try {
      this.controller.loadUrl(trimmed);
    } catch (_) {
      this.pendingURLString = trimmed;
    }
  }

  reloadPage(): void {
    appState.pageLoadError = null;
    if (!this.attached) {
      return;
    }
    try {
      const cur = this.controller.getUrl();
      if (cur && cur.length > 0 && cur !== 'about:blank') {
        this.controller.refresh();
        return;
      }
    } catch (_) {
      // 忽略并走 loadURL
    }
    this.loadURL(appState.activeURLString);
  }

  pingNodesPool(nodes: ProxyConfig[]): Promise<Record<string, number>> {
    return this.xray.pingNodesBatch(nodes, 5);
  }

  async refreshLatency(): Promise<void> {
    if (appState.proxyConfig.protocolType === ProxyProtocolType.Direct || this.currentLocalPort === null) {
      return;
    }
    const cfg = appState.proxyConfig;
    const ms = await XrayCore.probeActiveProxy(this.currentLocalPort);
    if (ms !== null) {
      appState.setSingleNodeLatency(cfg, ms);
      appState.tunnelStatus = TunnelStatus.connected(ms);
    } else {
      appState.tunnelStatus = TunnelStatus.failed('测速超时');
    }
  }

  sendMessageToRemote(text: string, autoSubmit: boolean): void {
    const trimmed = text.trim();
    if (trimmed.length === 0 || !this.attached) {
      return;
    }
    const escapedLiteral = JSON.stringify(trimmed);
    const submitFlag = autoSubmit ? 'true' : 'false';
    this.lastInjectHitConfirmed = false;
    this.runJS(`window.__agyInjectMessage && window.__agyInjectMessage(${escapedLiteral}, ${submitFlag});`);

    // 若 400ms 内主文档与所有子 iframe 均未回传 injectHit，再提示未找到输入框
    setTimeout(() => {
      if (!this.lastInjectHitConfirmed) {
        appState.showToast('未定位到远程会话输入框（请确认已进入对话页）');
      }
    }, 400);
  }

  syncNativeInputBarMode(enabled: boolean): void {
    const flag = enabled ? 'true' : 'false';
    this.runJS(`window.__agySetNativeInputMode && window.__agySetNativeInputMode(${flag});`);
  }

  syncWebColorScheme(scheme: AppColorScheme, systemIsDark: boolean): void {
    const mode = colorSchemeToWebValue(scheme);
    const sysFlag = systemIsDark ? 'true' : 'false';
    this.runJS(`window.__agySetColorScheme && window.__agySetColorScheme('${mode}', ${sysFlag});`);
  }

  /**
   * 点击 "+" 按钮拉起系统相册选图并直接注入到网页输入框
   */
  triggerAttachmentPicker(): void {
    AttachmentPicker.pickImagesForInjection().then((items) => {
      if (items.length === 0) {
        return;
      }
      const jsonArg = JSON.stringify(items);
      this.runJS(`window.__agyAttachFiles && window.__agyAttachFiles(${jsonArg});`);
    }).catch(() => {});
  }

  removeAttachment(index: number): void {
    this.runJS(`window.__agyRemoveAttachment && window.__agyRemoveAttachment(${index});`);
  }

  refreshModelOptions(): void {
    this.runJS('window.__agyOpenModelMenu && window.__agyOpenModelMenu();');
  }

  selectModel(modelName: string): void {
    const escaped = JSON.stringify(modelName);
    this.runJS(`window.__agySelectModel && window.__agySelectModel(${escaped});`);
  }

  scrollToApprovalOrBottom(): void {
    this.runJS('window.__agyScrollToApprovalOrBottom && window.__agyScrollToApprovalOrBottom();');
  }

  // MARK: - ArkWeb 页面生命周期回调

  onPageBegin(url: string): void {
    appState.pageLoadError = null;
    appState.isPageLoading = true;
    this.framesWithComposer.clear();
    appState.hasDetectedRemoteInput = false;
    this.handleURLUpdate(url);
  }

  onPageEnd(url: string): void {
    appState.isPageLoading = false;
    appState.pageLoadError = null;
    this.handleURLUpdate(url);
    this.syncNativeInputBarMode(appState.useNativeInputBar);
    this.syncWebColorScheme(appState.appColorScheme, appState.systemIsDark);

    // 若页面实际已通过代理成功加载，但此前探测包偶发超时，自动重测校准绿灯状态
    if (appState.proxyConfig.protocolType !== ProxyProtocolType.Direct && appState.tunnelStatus.kind === 'failed') {
      appState.tunnelStatus = TunnelStatus.connected(-1);
      this.refreshLatency().catch(() => {});
    }

    try {
      webview.WebCookieManager.saveCookieAsync().catch(() => {});
    } catch (_) {
      // 忽略
    }

    if (this.hasEnteredAuthPageSinceLogin && !appState.isOnAuthPage && this.onAuthPageCompletedCallback !== null) {
      const hostMatch = /^https?:\/\/([^/?#]+)/i.exec(url);
      const host = hostMatch && hostMatch.length >= 2 ? hostMatch[1].toLowerCase() : '';
      if (host.includes('antigravity.google')) {
        this.hasEnteredAuthPageSinceLogin = false;
        this.onAuthPageCompletedCallback();
      }
    }
  }

  onProgressChange(newProgress: number): void {
    appState.pageProgress = Math.max(0, Math.min(1, newProgress / 100));
  }

  onRefreshAccessedHistory(url: string): void {
    this.handleURLUpdate(url);
  }

  onMainFrameError(errorCode: number, errorInfo: string): void {
    // 忽略主动取消/重定向中断（Chromium net::ERR_ABORTED = -3）
    if (errorCode === -3 || errorInfo.includes('ERR_ABORTED')) {
      return;
    }
    appState.isPageLoading = false;
    appState.pageLoadError = errorInfo.length > 0 ? errorInfo : `网络加载异常 (${errorCode})`;
  }

  private handleURLUpdate(urlString: string): void {
    if (!urlString || urlString === 'about:blank') {
      return;
    }
    this.currentPageURL = urlString;
    const hostMatch = /^https?:\/\/([^/?#]+)/i.exec(urlString);
    const host = hostMatch && hostMatch.length >= 2 ? hostMatch[1].toLowerCase() : '';
    const isAuth = host.includes('accounts.google.') || host.includes('accounts.youtube.');
    if (isAuth) {
      this.hasEnteredAuthPageSinceLogin = true;
    }
    appState.isOnAuthPage = isAuth;

    if (!isAuth && AppState.extractDeviceSlug(urlString) !== null) {
      appState.setActiveURLString(urlString);
      appState.recordDetectedDevice(urlString);
    }
  }

  private handleBridgeMessage(rawJson: string): void {
    let body: BridgeMessagePayload;
    try {
      body = JSON.parse(rawJson) as BridgeMessagePayload;
    } catch (_) {
      return;
    }
    if (!body || typeof body.type !== 'string') {
      return;
    }

    switch (body.type) {
      case 'urlChange': {
        if (typeof body.url === 'string') {
          this.handleURLUpdate(body.url);
        }
        break;
      }
      case 'injectHit': {
        this.lastInjectHitConfirmed = true;
        break;
      }
      case 'injectResult': {
        if (body.ok === true) {
          this.lastInjectHitConfirmed = true;
        } else if (typeof body.reason === 'string' && body.reason.length > 0) {
          appState.showToast(body.reason);
        }
        break;
      }
      case 'composerPresence': {
        const frameId = typeof body.frameId === 'string' && body.frameId.length > 0 ? body.frameId : 'main';
        const present = body.present === true;
        if (present) {
          this.framesWithComposer.add(frameId);
        } else {
          this.framesWithComposer.delete(frameId);
        }
        appState.hasDetectedRemoteInput = this.framesWithComposer.size > 0;
        if (present && appState.availableModels.length === 0) {
          this.refreshModelOptions();
        }
        break;
      }
      case 'attachmentsUpdate': {
        if (Array.isArray(body.items)) {
          const parsed: RemoteAttachment[] = [];
          for (let i = 0; i < body.items.length; i++) {
            const item = body.items[i];
            if (!item || typeof item.id !== 'string') {
              continue;
            }
            const thumb = typeof item.thumbnail === 'string' && item.thumbnail.length > 0 ? item.thumbnail : '';
            parsed.push({
              id: item.id,
              name: typeof item.name === 'string' && item.name.length > 0 ? item.name : '图片',
              isImage: item.isImage !== false,
              thumbnailDataURL: thumb
            });
          }
          appState.pendingAttachments = parsed;
        }
        break;
      }
      case 'modelState': {
        if (typeof body.modelName === 'string' && body.modelName.length > 0) {
          appState.activeModelName = body.modelName;
        }
        break;
      }
      case 'modelOptions': {
        if (Array.isArray(body.options) && body.options.length > 0) {
          const filtered: string[] = [];
          for (let i = 0; i < body.options.length; i++) {
            if (typeof body.options[i] === 'string' && body.options[i].length > 0) {
              filtered.push(body.options[i]);
            }
          }
          if (filtered.length > 0) {
            appState.availableModels = filtered;
          }
        }
        break;
      }
      case 'approvalState': {
        const pending = body.pending === true;
        const hint = typeof body.hint === 'string' && body.hint.length > 0 ? body.hint : '待确认操作';
        appState.setHasPendingApproval(pending, hint);
        break;
      }
      case 'deviceMetadata': {
        const hostName = typeof body.hostName === 'string' ? body.hostName : '';
        const projectName = typeof body.projectName === 'string' ? body.projectName : '';
        let url = this.currentPageURL;
        try {
          const ctrlUrl = this.controller.getUrl();
          if (ctrlUrl && ctrlUrl.length > 0) {
            url = ctrlUrl;
          }
        } catch (_) {
          // 忽略
        }
        if (url.length > 0 && AppState.extractDeviceSlug(url) !== null) {
          appState.recordDetectedDevice(url, hostName, projectName);
        }
        break;
      }
      default:
        break;
    }
  }

  private runJS(script: string): void {
    if (!this.attached) {
      return;
    }
    try {
      this.controller.runJavaScript(script).catch(() => {});
    } catch (_) {
      // 未挂载或已销毁时静默忽略
    }
  }

  dispose(): void {
    this.xray.stop().catch(() => {});
    WebProxy.clearProxy().catch(() => {});
  }
}
