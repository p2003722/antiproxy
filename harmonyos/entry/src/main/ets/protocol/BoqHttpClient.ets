import { fetchWebCookie } from 'libxraybridge.so';
import { webview } from '@kit.ArkWeb';
import { http } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants } from '../common/Constants';
import { RemoteInstance } from './AgentModels';
import { utf8Decode } from './ProtoWire';
import {
  BoqStreamJsonParser,
  BoqStreamStatus,
  buildGoogleFirstPartyAuthHeader,
  buildListInstancesBody,
  buildProxyCommandBody,
  CONNECT_FLAG_DATA,
  CONNECT_FLAG_END_STREAM,
  ConnectFrameDecoder,
  encodeConnectFrame,
  parseConnectEndError,
  parseListInstancesResponse,
  parseProxyCommandResponse,
  ProxyCommandDecoded
} from './BoqCodec';

const DOMAIN = 0x0000;
const TAG = 'AgyBoqHttp';

const BOQ_BASE_URL = 'https://antigravity.google.com';
const RPC_SERVICE_PATH = '/$rpc/devtools_jetski_boq_api_proto.ApiService/';
const ANTIGRAVITY_TEST_HEADER_KEY = 'x-antigravity-test-72e4dd1c-e8ae-4e97-873b-c3d3a01b735d';
const BOQ_PUBLIC_API_KEY = 'AIzaSyCUicsvglkMf8CM2MPlGjopIcIxu3VJEDU';

export class BoqRpcError extends Error {
  readonly authRequired: boolean;
  readonly statusCode: number;

  constructor(message: string, authRequired: boolean = false, statusCode: number = 0) {
    super(message);
    this.name = 'BoqRpcError';
    this.authRequired = authRequired;
    this.statusCode = statusCode;
  }
}

export interface StreamHandle {
  cancel: () => void;
}

export interface StreamCallbacks {
  onMessage: (protoBytes: Uint8Array) => void;
  onError: (err: BoqRpcError) => void;
  onClose: () => void;
}

/**
 * 远程桌面传输层统一抽象（一期为 Boq HTTP 中继，二期可扩展 WebRTC DataChannel 直连）
 */
export interface RemoteTransport {
  listInstances(): Promise<RemoteInstance[]>;
  unaryRpc(instanceUuid: string, rpcPath: string, requestBytes: Uint8Array): Promise<Uint8Array>;
  openStreamRpc(
    instanceUuid: string,
    rpcPath: string,
    requestBytes: Uint8Array,
    callbacks: StreamCallbacks
  ): StreamHandle;
}

/**
 * 基于 @kit.NetworkKit + ArkWeb Cookie 的 Boq HTTP 中继传输客户端（经 127.0.0.1 Xray 代理出口）
 */
export class BoqHttpClient implements RemoteTransport {
  private readonly getLocalProxyPort: () => number | null;
  private webEngineReady: boolean = false;

  constructor(getLocalProxyPort: () => number | null) {
    this.getLocalProxyPort = getLocalProxyPort;
  }

  private ensureWebEngineReady(): void {
    if (this.webEngineReady) {
      return;
    }
    try {
      webview.WebviewController.initializeWebEngine();
      this.webEngineReady = true;
    } catch (_) {
      this.webEngineReady = true;
    }
  }

  private fetchCookieWithHttpOnly(): string {
    this.ensureWebEngineReady();
    let cookie = '';
    try {
      cookie = fetchWebCookie(BOQ_BASE_URL, false, true);
    } catch (_) {
      cookie = '';
    }
    if (!cookie || cookie.trim().length === 0) {
      try {
        cookie = webview.WebCookieManager.fetchCookieSync(BOQ_BASE_URL, false);
      } catch (_) {
        cookie = '';
      }
    }
    return cookie ? cookie : '';
  }

  hasGoogleSessionCookie(): boolean {
    try {
      const raw = this.fetchCookieWithHttpOnly();
      return BoqHttpClient.containsGoogleSessionCookie(raw);
    } catch (_) {
      return false;
    }
  }

  private requireGoogleCookie(): string {
    const cookie = this.fetchCookieWithHttpOnly();
    if (!BoqHttpClient.containsGoogleSessionCookie(cookie)) {
      const keySummary = BoqHttpClient.summarizeCookieKeys(cookie);
      hilog.warn(DOMAIN, TAG, '未检测到有效 Google 会话 Cookie: keys=%{public}s', keySummary);
      throw new BoqRpcError('尚未登录 Google 账号或登录态已过期', true, 401);
    }
    return cookie;
  }

  private static summarizeCookieKeys(cookie: string): string {
    if (!cookie || cookie.trim().length === 0) {
      return 'empty(0)';
    }
    const parts = cookie.split(';');
    const keys: string[] = [];
    for (let i = 0; i < parts.length; i++) {
      const item = parts[i].trim();
      if (item.length === 0) {
        continue;
      }
      const eqIdx = item.indexOf('=');
      const key = eqIdx > 0 ? item.slice(0, eqIdx).trim() : item;
      if (key.length > 0) {
        keys.push(key);
      }
    }
    return `${keys.length}个[${keys.join(',')}]`;
  }

  private static containsGoogleSessionCookie(rawCookie: string): boolean {
    if (!rawCookie || rawCookie.trim().length === 0) {
      return false;
    }
    return (
      rawCookie.includes('SID=') ||
      rawCookie.includes('__Secure-1PSID=') ||
      rawCookie.includes('__Secure-3PSID=') ||
      rawCookie.includes('APISID=')
    );
  }

  private buildUsingProxy(): boolean | http.HttpProxy {
    const port = this.getLocalProxyPort();
    if (port !== null && port > 0 && port <= 65535) {
      const cfg: http.HttpProxy = {
        host: '127.0.0.1',
        port: port,
        exclusionList: []
      };
      return cfg;
    }
    return false;
  }

  private buildHeaders(cookie: string, isStreaming: boolean | null): Record<string, string> {
    const headers: Record<string, string> = {
      'Content-Type': 'application/json+protobuf',
      'User-Agent': 'Mozilla/5.0 (Linux; Android 14; HarmonyOS) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/132.0.0.0 Mobile Safari/537.36',
      'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
      'Sec-Fetch-Dest': 'empty',
      'Sec-Fetch-Mode': 'cors',
      'Sec-Fetch-Site': 'same-origin',
      'X-User-Agent': 'grpc-web-javascript/0.1',
      'X-Origin': BOQ_BASE_URL,
      'X-Referer': BOQ_BASE_URL,
      'Origin': BOQ_BASE_URL,
      'Referer': `${BOQ_BASE_URL}/`,
      'Cookie': cookie,
      'Accept': '*/*'
    };
    const authHeader = buildGoogleFirstPartyAuthHeader(cookie, BOQ_BASE_URL);
    if (authHeader.length > 0) {
      headers['Authorization'] = authHeader;
      headers['X-Goog-AuthUser'] = '0';
    }
    headers['X-Goog-Api-Key'] = BOQ_PUBLIC_API_KEY;
    headers[ANTIGRAVITY_TEST_HEADER_KEY] = 'true';
    if (isStreaming !== null) {
      headers['x-is-streaming'] = isStreaming ? 'true' : 'false';
      headers['x-jetski-remote-control-user-agent'] = AppConstants.ANTIGRAVITY_REMOTE_UA;
    }
    return headers;
  }

  private static hasSapisidCookie(cookie: string): boolean {
    return (
      cookie.includes('SAPISID=') ||
      cookie.includes('__Secure-1PAPISID=') ||
      cookie.includes('__Secure-3PAPISID=')
    );
  }

  private static extractRpcShortName(rpcPath: string): string {
    const idx = rpcPath.lastIndexOf('/');
    return idx >= 0 && idx + 1 < rpcPath.length ? rpcPath.slice(idx + 1) : 'UnknownRpc';
  }

  private static looksLikeLoginHtml(text: string): boolean {
    const head = text.slice(0, 512).toLowerCase();
    return (
      head.includes('<!doctype html') ||
      head.includes('<html') ||
      head.includes('accounts.google.') ||
      head.includes('service=antigravity')
    );
  }

  async listInstances(): Promise<RemoteInstance[]> {
    const cookie = this.requireGoogleCookie();
    const url = `${BOQ_BASE_URL}${RPC_SERVICE_PATH}ListInstances`;
    const body = buildListInstancesBody();

    const rawText = await this.postJsonText(url, body, cookie, null, 20000);
    try {
      const list = parseListInstancesResponse(rawText);
      const descList: string[] = [];
      for (let i = 0; i < list.length; i++) {
        descList.push(`${list[i].name}(${list[i].status})`);
      }
      hilog.info(
        DOMAIN,
        TAG,
        'ListInstances 成功: count=%{public}d, hosts=[%{public}s], cookieKeys=%{public}s',
        list.length,
        descList.join(', '),
        BoqHttpClient.summarizeCookieKeys(cookie)
      );
      return list;
    } catch (e) {
      const msg = e instanceof Error ? e.message : String(e);
      throw new BoqRpcError(`解析主机列表失败：${msg}`, false, 200);
    }
  }

  async unaryRpc(instanceUuid: string, rpcPath: string, requestBytes: Uint8Array): Promise<Uint8Array> {
    const cookie = this.requireGoogleCookie();
    const shortName = BoqHttpClient.extractRpcShortName(rpcPath);
    const url = `${BOQ_BASE_URL}${RPC_SERVICE_PATH}ProxyCommand?$unique=${encodeURIComponent(shortName)}`;
    const body = buildProxyCommandBody(
      instanceUuid,
      rpcPath,
      requestBytes,
      false,
      AppConstants.ANTIGRAVITY_REMOTE_UA
    );

    const rawText = await this.postJsonText(url, body, cookie, false, 30000);
    try {
      const decoded = parseProxyCommandResponse(rawText);
      hilog.info(DOMAIN, TAG, 'ProxyCommand 成功 (%{public}s): payloadBytes=%{public}d', shortName, decoded.payload.length);
      return decoded.payload;
    } catch (e) {
      const msg = e instanceof Error ? e.message : String(e);
      throw new BoqRpcError(`解析指令响应失败 (${shortName})：${msg}`, false, 200);
    }
  }

  openStreamRpc(
    instanceUuid: string,
    rpcPath: string,
    requestBytes: Uint8Array,
    callbacks: StreamCallbacks
  ): StreamHandle {
    let cookie = '';
    try {
      cookie = this.requireGoogleCookie();
    } catch (e) {
      const err = e instanceof BoqRpcError ? e : new BoqRpcError('未登录 Google 账号', true, 401);
      Promise.resolve().then(() => {
        callbacks.onError(err);
      });
      return { cancel: () => {} };
    }

    const shortName = BoqHttpClient.extractRpcShortName(rpcPath);
    const url = `${BOQ_BASE_URL}${RPC_SERVICE_PATH}StreamProxyCommand?$unique=${encodeURIComponent(shortName)}`;
    const framedRequest = encodeConnectFrame(requestBytes, CONNECT_FLAG_DATA);
    const body = buildProxyCommandBody(
      instanceUuid,
      rpcPath,
      framedRequest,
      true,
      AppConstants.ANTIGRAVITY_REMOTE_UA
    );

    const req = http.createHttp();
    let cancelled = false;
    let finished = false;
    let streamErrorMessage: string | null = null;
    let receivedHeaderAuthError = false;
    let loggedFirstData = false;
    let loggedFirstFrame = false;
    let errorPreview = '';

    const frameDecoder = new ConnectFrameDecoder();
    const jsonParser = new BoqStreamJsonParser(
      (decoded: ProxyCommandDecoded) => {
        if (cancelled || finished || decoded.payload.length === 0) {
          return;
        }
        const frames = frameDecoder.push(decoded.payload);
        for (let i = 0; i < frames.length; i++) {
          const frame = frames[i];
          if (frame.flags === CONNECT_FLAG_DATA) {
            if (!loggedFirstFrame) {
              loggedFirstFrame = true;
              hilog.info(DOMAIN, TAG, 'Boq 流首帧解出 (%{public}s): protoBytes=%{public}d', shortName, frame.payload.length);
            }
            callbacks.onMessage(frame.payload);
          } else if (frame.flags === CONNECT_FLAG_END_STREAM) {
            const endErr = parseConnectEndError(frame.payload);
            if (endErr !== null) {
              streamErrorMessage = endErr;
            }
          }
        }
      },
      (status: BoqStreamStatus) => {
        if (status.code !== 0) {
          const detail = status.message.length > 0 ? status.message : `gRPC error ${status.code}`;
          streamErrorMessage = detail;
        }
      }
    );

    const cleanup = (): void => {
      try {
        req.off('headersReceive');
        req.off('dataReceive');
        req.off('dataEnd');
        req.destroy();
      } catch (_) {
        // 忽略清理异常
      }
    };

    req.on('headersReceive', (hdrsObj: Object) => {
      if (cancelled) {
        return;
      }
      const text = JSON.stringify(hdrsObj).toLowerCase();
      if (text.includes('accounts.google.') || text.includes('"content-type":"text/html')) {
        receivedHeaderAuthError = true;
      }
    });

    req.on('dataReceive', (chunk: ArrayBuffer) => {
      if (cancelled || finished) {
        return;
      }
      const bytes = new Uint8Array(chunk);
      if (errorPreview.length < 512 && bytes.length > 0) {
        errorPreview += utf8Decode(bytes.slice(0, Math.min(bytes.length, 512 - errorPreview.length)));
      }
      if (!loggedFirstData) {
        loggedFirstData = true;
        hilog.info(DOMAIN, TAG, 'Boq 流收到首包数据 (%{public}s): bytes=%{public}d', shortName, chunk.byteLength);
      }
      jsonParser.pushBytes(bytes);
    });

    req.on('dataEnd', () => {
      if (cancelled) {
        return;
      }
      jsonParser.finish();
    });

    req.requestInStream(url, {
      method: http.RequestMethod.POST,
      header: this.buildHeaders(cookie, true),
      extraData: body,
      usingProxy: this.buildUsingProxy(),
      connectTimeout: 30000,
      readTimeout: 0,
      usingCache: false
    }).then((httpCode: number) => {
      cleanup();
      if (cancelled || finished) {
        return;
      }
      finished = true;
      jsonParser.finish();

      if (receivedHeaderAuthError || httpCode === 401 || httpCode === 403 || httpCode === 302 || httpCode === 303) {
        hilog.warn(
          DOMAIN,
          TAG,
          'Boq 流鉴权失败 (%{public}s): HTTP %{public}d, hasAuth=%{public}s, cookieKeys=%{public}s',
          shortName,
          httpCode,
          BoqHttpClient.hasSapisidCookie(cookie) ? 'true' : 'false',
          BoqHttpClient.summarizeCookieKeys(cookie)
        );
        callbacks.onError(new BoqRpcError('Google 登录态已过期，请重新登录', true, httpCode));
        return;
      }
      if (httpCode < 200 || httpCode >= 300) {
        hilog.warn(
          DOMAIN,
          TAG,
          'Boq 流响应异常 (%{public}s): HTTP %{public}d, hasAuth=%{public}s, preview=%{public}s',
          shortName,
          httpCode,
          BoqHttpClient.hasSapisidCookie(cookie) ? 'true' : 'false',
          errorPreview.slice(0, 280)
        );
        callbacks.onError(new BoqRpcError(`中继流响应异常 (HTTP ${httpCode})`, false, httpCode));
        return;
      }
      if (streamErrorMessage !== null) {
        hilog.warn(
          DOMAIN,
          TAG,
          'Boq 流业务错误 (%{public}s): %{public}s, preview=%{public}s',
          shortName,
          streamErrorMessage,
          errorPreview.slice(0, 280)
        );
        const isAuth = streamErrorMessage.toLowerCase().includes('unauthenticated');
        callbacks.onError(new BoqRpcError(streamErrorMessage, isAuth, httpCode));
        return;
      }
      callbacks.onClose();
    }).catch((err: Object) => {
      cleanup();
      if (cancelled || finished) {
        return;
      }
      finished = true;
      const msg = err instanceof Error ? err.message : JSON.stringify(err);
      hilog.warn(DOMAIN, TAG, '流请求异常 (%{public}s): %{public}s', shortName, msg);
      callbacks.onError(new BoqRpcError(`流连接中断：${msg}`, false, 0));
    });

    return {
      cancel: () => {
        if (cancelled) {
          return;
        }
        cancelled = true;
        finished = true;
        cleanup();
      }
    };
  }

  private async postJsonText(
    url: string,
    body: string,
    cookie: string,
    isStreaming: boolean | null,
    timeoutMs: number
  ): Promise<string> {
    const req = http.createHttp();
    try {
      const resp = await req.request(url, {
        method: http.RequestMethod.POST,
        header: this.buildHeaders(cookie, isStreaming),
        extraData: body,
        expectDataType: http.HttpDataType.STRING,
        usingProxy: this.buildUsingProxy(),
        connectTimeout: timeoutMs,
        readTimeout: timeoutMs,
        usingCache: false
      });

      const code = resp.responseCode;
      const rawText = typeof resp.result === 'string' ? resp.result : String(resp.result);

      const lowerRaw = rawText.toLowerCase();
      const isAuthFailure =
        code === 401 ||
        code === 302 ||
        code === 303 ||
        BoqHttpClient.looksLikeLoginHtml(rawText) ||
        (code === 403 && !lowerRaw.includes('api key') && !lowerRaw.includes('unregistered'));

      if (isAuthFailure) {
        hilog.warn(
          DOMAIN,
          TAG,
          'Boq HTTP %{public}d (%{public}s) hasAuth=%{public}s cookieKeys=%{public}s body=%{public}s',
          code,
          url,
          BoqHttpClient.hasSapisidCookie(cookie) ? 'true' : 'false',
          BoqHttpClient.summarizeCookieKeys(cookie),
          rawText.slice(0, 260)
        );
        throw new BoqRpcError('Google 登录态已失效，请重新登录', true, code);
      }
      if (code < 200 || code >= 300) {
        hilog.warn(
          DOMAIN,
          TAG,
          'Boq HTTP %{public}d (%{public}s) hasAuth=%{public}s cookieKeys=%{public}s body=%{public}s',
          code,
          url,
          BoqHttpClient.hasSapisidCookie(cookie) ? 'true' : 'false',
          BoqHttpClient.summarizeCookieKeys(cookie),
          rawText.slice(0, 260)
        );
        throw new BoqRpcError(`中继请求失败 (HTTP ${code})`, false, code);
      }
      return rawText;
    } catch (e) {
      if (e instanceof BoqRpcError) {
        throw e;
      }
      const msg = e instanceof Error ? e.message : JSON.stringify(e);
      throw new BoqRpcError(`网络请求失败：${msg}`, false, 0);
    } finally {
      try {
        req.destroy();
      } catch (_) {
        // 忽略销毁异常
      }
    }
  }
}
