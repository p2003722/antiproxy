import { invokeAsync } from 'libxraybridge.so';
import { http } from '@kit.NetworkKit';
import { AppConstants } from '../common/Constants';
import {
  isProxyConfigured,
  ProxyConfig,
  proxyNodeKey,
  ProxyProtocolType,
  requiresLocalTunnel
} from '../model/ProxyConfig';
import { ProxyURLParser } from '../parser/ProxyURLParser';

interface LibXrayPortsData {
  ports?: number[];
}

interface LibXrayPingItem {
  success?: boolean;
  delay?: number;
}

interface LibXrayPingData {
  results?: LibXrayPingItem[];
}

interface LibXrayResponse<T> {
  success?: boolean;
  error?: string;
  data?: T;
}

interface IndexedConfig {
  index: number;
  node: ProxyConfig;
}

/**
 * 睡眠辅助函数
 */
function delayMs(ms: number): Promise<void> {
  return new Promise<void>((resolve) => {
    setTimeout(() => {
      resolve();
    }, ms);
  });
}

/**
 * 应用内私有本地回环隧道管理器（底层由官方 LibXray 核心通过 NAPI 驱动，统一使用 127.0.0.1 HTTP 入站）
 */
export class XrayCore {
  private serialTail: Promise<void> = Promise.resolve();
  private activeLocalPort: number | null = null;
  private activeConfig: ProxyConfig | null = null;

  /**
   * 串行调度执行器（等价 iOS 串行 DispatchQueue，防止同时启停或与 pingBatch 冲突）
   */
  private enqueue<T>(task: () => Promise<T>): Promise<T> {
    const run = this.serialTail.then(() => task(), () => task());
    this.serialTail = run.then(
      () => {},
      () => {}
    );
    return run;
  }

  /**
   * 启动或重启内置 Xray 核心，在 127.0.0.1 分配空闲 HTTP 入站端口并返回端口号
   */
  start(config: ProxyConfig): Promise<number> {
    return this.enqueue<number>(async () => {
      await this.stopInternal();
      const port = await XrayCore.allocateFreeLocalPort();
      const xrayJson = XrayCore.buildXrayConfigJSON(config, port);
      await XrayCore.runXrayCore(xrayJson);
      this.activeLocalPort = port;
      this.activeConfig = config;
      return port;
    });
  }

  /**
   * 停止当前运行中的 Xray 实例
   */
  stop(): Promise<void> {
    return this.enqueue<void>(async () => {
      await this.stopInternal();
    });
  }

  private async stopInternal(): Promise<void> {
    try {
      await XrayCore.invokeLibXray('stopXray', null);
    } catch (_) {
      // stopXray 在未运行状态下忽略非致命错误
    }
    this.activeLocalPort = null;
    this.activeConfig = null;
  }

  // MARK: - LibXray NAPI JSON 桥接 (API Version 3)

  private static async allocateFreeLocalPort(): Promise<number> {
    const payload: Record<string, Object> = { 'count': 1 };
    const rawResp = await XrayCore.invokeLibXray('getFreePorts', payload);
    const parsed = JSON.parse(rawResp) as LibXrayResponse<LibXrayPortsData>;
    const ports = parsed.data?.ports;
    if (ports && ports.length > 0) {
      const first = Math.floor(ports[0]);
      if (first > 0 && first <= 65535) {
        return first;
      }
    }
    throw new Error('无法分配本地回环端口');
  }

  private static async runXrayCore(configJson: string): Promise<void> {
    const payload: Record<string, Object> = { 'xrayJson': configJson };
    await XrayCore.invokeLibXray('runXray', payload);
  }

  /**
   * 探测内置 Xray 核心版本（用于启动自检）
   */
  static async probeVersion(): Promise<string> {
    try {
      return await XrayCore.invokeLibXray('xrayVersion', null);
    } catch (e) {
      return e instanceof Error ? e.message : String(e);
    }
  }

  private static async invokeLibXray(method: string, payload: Record<string, Object> | null): Promise<string> {
    const reqObj: Record<string, Object> = {
      'apiVersion': 3,
      'method': method
    };
    if (payload !== null) {
      reqObj['payload'] = payload;
    }
    const reqStr = JSON.stringify(reqObj);

    let rawResponse = '';
    try {
      rawResponse = await invokeAsync(reqStr);
    } catch (e) {
      const msg = e instanceof Error ? e.message : String(e);
      if (
        msg.includes('does not provide an export name') ||
        msg.includes('invokeAsync') ||
        msg.includes('is not a function')
      ) {
        throw new Error(
          '内置代理核心加载失败：当前设备无法加载 libxray 原生库（模拟器 x86_64 不受支持，请使用 arm64 真机）'
        );
      }
      throw e instanceof Error ? e : new Error(msg);
    }

    try {
      const json = JSON.parse(rawResponse) as LibXrayResponse<Object>;
      const success = json.success === true;
      if (!success && method !== 'stopXray') {
        const errMsg = json.error && json.error.length > 0 ? json.error : '未知核心错误';
        throw new Error(`隧道核心启动失败：${errMsg}`);
      }
    } catch (e) {
      if (e instanceof Error && e.message.startsWith('隧道核心启动失败：')) {
        throw e;
      }
      if (method !== 'stopXray') {
        throw new Error('隧道核心启动失败：核心返回数据无法解析');
      }
    }
    return rawResponse;
  }

  // MARK: - 生成标准 Xray-core Inbound / Outbound 与 StreamSettings 配置

  static buildXrayConfigJSON(config: ProxyConfig, localPort: number): string {
    const inboundSettings: Record<string, Object> = {};
    const inbound: Record<string, Object> = {
      'tag': 'http-in',
      'listen': '127.0.0.1',
      'port': localPort,
      'protocol': 'http',
      'settings': inboundSettings
    };

    const outbound = XrayCore.buildOutboundDictionary(config);
    const logObj: Record<string, Object> = { 'loglevel': 'none' };
    const inbounds: Object[] = [inbound];
    const outbounds: Object[] = [outbound];

    const root: Record<string, Object> = {
      'log': logObj,
      'inbounds': inbounds,
      'outbounds': outbounds
    };
    return JSON.stringify(root);
  }

  private static buildOutboundDictionary(config: ProxyConfig): Record<string, Object> {
    const outbound: Record<string, Object> = {
      'tag': 'proxy'
    };

    const net = config.network.length === 0 ? 'tcp' : config.network.toLowerCase();
    const isReality = config.security.toLowerCase() === 'reality' || config.realityPublicKey.length > 0;
    const effectiveSNI = config.sni.length === 0 ? config.host : config.sni;
    const fp = config.fingerprint.length === 0 ? 'chrome' : config.fingerprint;

    switch (config.protocolType) {
      case ProxyProtocolType.VLESS: {
        outbound['protocol'] = 'vless';
        const user: Record<string, Object> = {
          'id': config.credential,
          'encryption': 'none'
        };
        if (config.flow.length > 0) {
          user['flow'] = config.flow;
        }
        const users: Object[] = [user];
        const vnextItem: Record<string, Object> = {
          'address': config.host,
          'port': config.port,
          'users': users
        };
        const vnextList: Object[] = [vnextItem];
        const settingsObj: Record<string, Object> = { 'vnext': vnextList };
        outbound['settings'] = settingsObj;

        let sec = 'none';
        if (isReality) {
          sec = 'reality';
        } else if (config.security.toLowerCase() === 'none') {
          sec = 'none';
        } else if (config.sni.length > 0 || config.security.toLowerCase() === 'tls') {
          sec = 'tls';
        }
        outbound['streamSettings'] = XrayCore.buildStreamSettings(
          net,
          sec,
          effectiveSNI,
          fp,
          config.allowInsecureTLS,
          config.realityPublicKey,
          config.realityShortId,
          config.transportPath,
          config.transportHost
        );
        break;
      }

      case ProxyProtocolType.VMess: {
        outbound['protocol'] = 'vmess';
        const user: Record<string, Object> = {
          'id': config.credential,
          'alterId': 0,
          'security': config.vmessSecurity.length === 0 ? 'auto' : config.vmessSecurity
        };
        const users: Object[] = [user];
        const vnextItem: Record<string, Object> = {
          'address': config.host,
          'port': config.port,
          'users': users
        };
        const vnextList: Object[] = [vnextItem];
        const settingsObj: Record<string, Object> = { 'vnext': vnextList };
        outbound['settings'] = settingsObj;

        const sec = config.security.toLowerCase() === 'tls' ? 'tls' : 'none';
        outbound['streamSettings'] = XrayCore.buildStreamSettings(
          net,
          sec,
          effectiveSNI,
          fp,
          config.allowInsecureTLS,
          '',
          '',
          config.transportPath,
          config.transportHost
        );
        break;
      }

      case ProxyProtocolType.Trojan: {
        outbound['protocol'] = 'trojan';
        const serverItem: Record<string, Object> = {
          'address': config.host,
          'port': config.port,
          'password': config.credential
        };
        const servers: Object[] = [serverItem];
        const settingsObj: Record<string, Object> = { 'servers': servers };
        outbound['settings'] = settingsObj;

        const sec = isReality ? 'reality' : 'tls';
        outbound['streamSettings'] = XrayCore.buildStreamSettings(
          net,
          sec,
          effectiveSNI,
          fp,
          config.allowInsecureTLS,
          config.realityPublicKey,
          config.realityShortId,
          config.transportPath,
          config.transportHost
        );
        break;
      }

      case ProxyProtocolType.Shadowsocks: {
        outbound['protocol'] = 'shadowsocks';
        const serverItem: Record<string, Object> = {
          'address': config.host,
          'port': config.port,
          'method': config.ssCipher,
          'password': config.credential,
          'uot': true
        };
        const servers: Object[] = [serverItem];
        const settingsObj: Record<string, Object> = { 'servers': servers };
        outbound['settings'] = settingsObj;
        break;
      }

      case ProxyProtocolType.HttpsConnect: {
        outbound['protocol'] = 'http';
        const serverItem: Record<string, Object> = {
          'address': config.host,
          'port': config.port
        };
        if (config.username.length > 0 || config.credential.length > 0) {
          const userObj: Record<string, Object> = {
            'user': config.username,
            'pass': config.credential
          };
          const users: Object[] = [userObj];
          serverItem['users'] = users;
        }
        const servers: Object[] = [serverItem];
        const settingsObj: Record<string, Object> = { 'servers': servers };
        outbound['settings'] = settingsObj;
        outbound['streamSettings'] = XrayCore.buildStreamSettings(
          'tcp',
          'tls',
          effectiveSNI,
          fp,
          config.allowInsecureTLS,
          '',
          '',
          '',
          ''
        );
        break;
      }

      case ProxyProtocolType.Socks5: {
        outbound['protocol'] = 'socks';
        const serverItem: Record<string, Object> = {
          'address': config.host,
          'port': config.port
        };
        if (config.username.length > 0 || config.credential.length > 0) {
          const userObj: Record<string, Object> = {
            'user': config.username,
            'pass': config.credential
          };
          const users: Object[] = [userObj];
          serverItem['users'] = users;
        }
        const servers: Object[] = [serverItem];
        const settingsObj: Record<string, Object> = { 'servers': servers };
        outbound['settings'] = settingsObj;
        break;
      }

      default:
        outbound['protocol'] = 'freedom';
        break;
    }

    return outbound;
  }

  private static buildStreamSettings(
    network: string,
    security: string,
    sni: string,
    fingerprint: string,
    allowInsecure: boolean,
    realityPubKey: string,
    realityShortId: string,
    path: string,
    hostHeader: string
  ): Record<string, Object> {
    const stream: Record<string, Object> = {
      'network': network,
      'security': security
    };

    if (security === 'reality') {
      const realitySettings: Record<string, Object> = {
        'serverName': sni,
        'fingerprint': fingerprint,
        'publicKey': realityPubKey,
        'shortId': realityShortId,
        'spiderX': ''
      };
      stream['realitySettings'] = realitySettings;
    } else if (security === 'tls') {
      const tlsSettings: Record<string, Object> = {
        'serverName': sni,
        'fingerprint': fingerprint
      };
      // 新版 Xray 已弃用 allowInsecure 字段，仅在用户明确要求跳过校验时写入
      if (allowInsecure) {
        tlsSettings['allowInsecure'] = true;
      }
      stream['tlsSettings'] = tlsSettings;
    }

    if (network === 'ws') {
      const ws: Record<string, Object> = {
        'path': path.length === 0 ? '/' : path
      };
      if (hostHeader.length > 0) {
        const headers: Record<string, Object> = { 'Host': hostHeader };
        ws['headers'] = headers;
      }
      stream['wsSettings'] = ws;
    } else if (network === 'grpc') {
      const grpc: Record<string, Object> = {
        'serviceName': path
      };
      stream['grpcSettings'] = grpc;
    } else if (network === 'httpupgrade') {
      const hu: Record<string, Object> = {
        'path': path.length === 0 ? '/' : path
      };
      if (hostHeader.length > 0) {
        hu['host'] = hostHeader;
      }
      stream['httpupgradeSettings'] = hu;
    }

    return stream;
  }

  /**
   * 构建仅含单条 Outbound 的最小测速配置（供 LibXray pingBatch 内存并发真连接测速使用）
   */
  static buildPingOnlyJSON(config: ProxyConfig): string {
    const outbound = XrayCore.buildOutboundDictionary(config);
    const logObj: Record<string, Object> = { 'loglevel': 'none' };
    const outbounds: Object[] = [outbound];
    const root: Record<string, Object> = {
      'log': logObj,
      'outbounds': outbounds
    };
    return JSON.stringify(root);
  }

  /**
   * 批量并发测量各节点访问 Google 的真实 HTTP 代理延迟
   * 自动处理 LibXray 两个硬限制：(1) 单批最多 5 个配置；(2) 调用期间不能有活跃 coreServer
   */
  pingNodesBatch(
    configs: ProxyConfig[],
    timeoutSeconds: number = 5,
    testURL: string = AppConstants.LATENCY_TEST_URL
  ): Promise<Record<string, number>> {
    if (configs.length === 0) {
      const emptyMap: Record<string, number> = {};
      return Promise.resolve(emptyMap);
    }

    return this.enqueue<Record<string, number>>(async () => {
      const resultsMap: Record<string, number> = {};
      const xrayTargets: ProxyConfig[] = [];
      const xrayReqItems: Object[] = [];

      for (let i = 0; i < configs.length; i++) {
        const cfg = configs[i];
        if (requiresLocalTunnel(cfg.protocolType) && isProxyConfigured(cfg)) {
          const xrayJson = XrayCore.buildPingOnlyJSON(cfg);
          const item: Record<string, Object> = {
            'xrayJson': xrayJson,
            'outboundTag': 'proxy'
          };
          xrayTargets.push(cfg);
          xrayReqItems.push(item);
        }
      }

      if (xrayReqItems.length === 0) {
        return resultsMap;
      }

      // 暂存当前运行中的实例参数，测速期间释放 coreServer 锁，测完在原端口无感恢复
      const prevConfig = this.activeConfig;
      const prevPort = this.activeLocalPort;
      if (prevConfig !== null) {
        try {
          await XrayCore.invokeLibXray('stopXray', null);
        } catch (_) {
          // 忽略
        }
      }

      const chunkSize = 5;
      let startIndex = 0;
      while (startIndex < xrayReqItems.length) {
        const endIndex = Math.min(startIndex + chunkSize, xrayReqItems.length);
        const chunkItems: Object[] = xrayReqItems.slice(startIndex, endIndex);
        const payload: Record<string, Object> = {
          'configs': chunkItems,
          'timeout': timeoutSeconds,
          'url': testURL
        };
        try {
          const rawResp = await XrayCore.invokeLibXray('pingBatch', payload);
          const parsed = JSON.parse(rawResp) as LibXrayResponse<LibXrayPingData>;
          const itemResults = parsed.data?.results;
          if (itemResults) {
            for (let offset = 0; offset < itemResults.length; offset++) {
              const targetIdx = startIndex + offset;
              if (targetIdx >= xrayTargets.length) {
                break;
              }
              const item = itemResults[offset];
              const ok = item.success === true;
              const d = item.delay;
              if (ok && typeof d === 'number' && !Number.isNaN(d) && d >= 0) {
                resultsMap[proxyNodeKey(xrayTargets[targetIdx])] = Math.max(1, Math.round(d));
              }
            }
          }
        } catch (_) {
          // 单批测速异常不影响其余批次与实例恢复
        }
        startIndex = endIndex;
      }

      if (prevConfig !== null && prevPort !== null) {
        try {
          const restoreJSON = XrayCore.buildXrayConfigJSON(prevConfig, prevPort);
          await XrayCore.runXrayCore(restoreJSON);
        } catch (_) {
          this.activeConfig = null;
          this.activeLocalPort = null;
        }
      }

      return resultsMap;
    });
  }

  /**
   * 直接通过已启动的 127.0.0.1 HTTP 本地代理发送真实 HTTP HEAD 请求测量端到端延迟
   */
  static async probeActiveProxy(localPort: number, timeoutMs: number = 6000): Promise<number | null> {
    const proxyCfg: http.HttpProxy = {
      host: '127.0.0.1',
      port: localPort,
      exclusionList: []
    };

    for (let attempt = 0; attempt < 2; attempt++) {
      if (attempt > 0) {
        await delayMs(200);
      }
      const req = http.createHttp();
      const start = Date.now();
      try {
        const resp = await req.request(AppConstants.LATENCY_TEST_URL, {
          method: http.RequestMethod.HEAD,
          usingProxy: proxyCfg,
          connectTimeout: timeoutMs,
          readTimeout: timeoutMs,
          usingCache: false
        });
        req.destroy();
        if (resp.responseCode >= 200 && resp.responseCode <= 399) {
          const elapsed = Date.now() - start;
          return Math.max(1, elapsed);
        }
      } catch (_) {
        try {
          req.destroy();
        } catch (__) {
          // 忽略销毁异常
        }
      }
    }
    return null;
  }

  /**
   * 根据真实测速结果对节点列表智能择优排序（可用非香港节点按延迟升序排最前，不可达置底）
   */
  static rankNodesByLatency(nodes: ProxyConfig[], latencies: Record<string, number>): ProxyConfig[] {
    const indexed: IndexedConfig[] = [];
    for (let i = 0; i < nodes.length; i++) {
      indexed.push({ index: i, node: nodes[i] });
    }
    indexed.sort((lhs: IndexedConfig, rhs: IndexedConfig): number => {
      const a = lhs.node;
      const b = rhs.node;
      const keyA = proxyNodeKey(a);
      const keyB = proxyNodeKey(b);
      const hasA = Object.keys(latencies).indexOf(keyA) >= 0;
      const hasB = Object.keys(latencies).indexOf(keyB) >= 0;
      if (hasA !== hasB) {
        return hasA ? -1 : 1;
      }
      if (hasA && hasB) {
        const aHK = ProxyURLParser.isLikelyHongKongNode(a.name);
        const bHK = ProxyURLParser.isLikelyHongKongNode(b.name);
        if (aHK !== bHK) {
          return aHK ? 1 : -1;
        }
        const msA = latencies[keyA];
        const msB = latencies[keyB];
        if (msA !== msB) {
          return msA - msB;
        }
      }
      return lhs.index - rhs.index;
    });

    const ranked: ProxyConfig[] = [];
    for (let i = 0; i < indexed.length; i++) {
      ranked.push(indexed[i].node);
    }
    return ranked;
  }
}
