import { RemoteInstance } from './AgentModels';
import { base64Decode, base64Encode, utf8Decode, utf8Encode } from './ProtoWire';

export const CONNECT_FLAG_DATA = 0x00;
export const CONNECT_FLAG_END_STREAM = 0x02;

export interface ConnectFrame {
  flags: number;
  payload: Uint8Array;
}

export interface ProxyHeaderEntry {
  key: string;
  value: string;
}

export interface ProxyCommandDecoded {
  payload: Uint8Array;
  headers: ProxyHeaderEntry[];
}

export interface BoqStreamStatus {
  code: number;
  message: string;
}

interface ConnectEndErrorDetail {
  code?: string;
  message?: string;
}

interface ConnectEndStreamJson {
  error?: ConnectEndErrorDetail;
}

/**
 * 编码 Connect 5 字节长度前缀帧：[flags:1B][length:4B BE][protoBytes]
 */
export function encodeConnectFrame(protoBytes: Uint8Array, flags: number = CONNECT_FLAG_DATA): Uint8Array {
  const len = protoBytes.length;
  const out = new Uint8Array(5 + len);
  out[0] = flags & 0xff;
  out[1] = (len >>> 24) & 0xff;
  out[2] = (len >>> 16) & 0xff;
  out[3] = (len >>> 8) & 0xff;
  out[4] = len & 0xff;
  if (len > 0) {
    out.set(protoBytes, 5);
  }
  return out;
}

/**
 * Connect 有状态流式拆帧器（处理任意分片边界与多帧粘包）
 */
export class ConnectFrameDecoder {
  private buffer: Uint8Array = new Uint8Array(0);

  push(chunk: Uint8Array): ConnectFrame[] {
    if (chunk.length === 0) {
      return [];
    }
    const merged = new Uint8Array(this.buffer.length + chunk.length);
    merged.set(this.buffer, 0);
    merged.set(chunk, this.buffer.length);
    this.buffer = merged;

    const frames: ConnectFrame[] = [];
    let offset = 0;
    while (offset + 5 <= this.buffer.length) {
      const flags = this.buffer[offset];
      const len =
        ((this.buffer[offset + 1] << 24) >>> 0) +
        (this.buffer[offset + 2] << 16) +
        (this.buffer[offset + 3] << 8) +
        this.buffer[offset + 4];
      if (offset + 5 + len > this.buffer.length) {
        break;
      }
      const payload = this.buffer.slice(offset + 5, offset + 5 + len);
      frames.push({ flags: flags, payload: payload });
      offset += 5 + len;
    }
    if (offset > 0) {
      this.buffer = this.buffer.slice(offset);
    }
    return frames;
  }

  reset(): void {
    this.buffer = new Uint8Array(0);
  }
}

/**
 * 解析 Connect flags=0x02 末尾帧中的错误详情
 */
export function parseConnectEndError(payload: Uint8Array): string | null {
  if (payload.length === 0) {
    return null;
  }
  const text = utf8Decode(payload).trim();
  if (text.length === 0 || text === '{}') {
    return null;
  }
  try {
    const parsed = JSON.parse(text) as ConnectEndStreamJson;
    if (parsed && parsed.error) {
      const msg = parsed.error.message ? parsed.error.message : '';
      const code = parsed.error.code ? parsed.error.code : 'unknown';
      return msg.length > 0 ? `${code}: ${msg}` : code;
    }
  } catch (_) {
    // 忽略非 JSON 尾帧
  }
  return null;
}

/**
 * 增量 UTF-8 字节流解码器（保留尚未凑齐的多字节前缀，防止跨包乱码）
 */
export class Utf8StreamDecoder {
  private pending: Uint8Array = new Uint8Array(0);

  push(chunk: Uint8Array): string {
    if (chunk.length === 0) {
      return '';
    }
    const combined = new Uint8Array(this.pending.length + chunk.length);
    combined.set(this.pending, 0);
    combined.set(chunk, this.pending.length);

    let cutPos = combined.length;
    // 从末尾向前回溯最多 3 字节查找被截断的多字节 UTF-8 起始字节
    for (let back = 1; back <= 3 && combined.length - back >= 0; back++) {
      const idx = combined.length - back;
      const b = combined[idx];
      if ((b & 0x80) === 0) {
        break;
      }
      if ((b & 0xc0) === 0xc0) {
        let expectedLen = 0;
        if ((b & 0xe0) === 0xc0) {
          expectedLen = 2;
        } else if ((b & 0xf0) === 0xe0) {
          expectedLen = 3;
        } else if ((b & 0xf8) === 0xf0) {
          expectedLen = 4;
        }
        if (expectedLen > 0 && back < expectedLen) {
          cutPos = idx;
        }
        break;
      }
    }

    const completeSlice = combined.slice(0, cutPos);
    this.pending = cutPos < combined.length ? combined.slice(cutPos) : new Uint8Array(0);
    return completeSlice.length > 0 ? utf8Decode(completeSlice) : '';
  }

  flush(): string {
    if (this.pending.length === 0) {
      return '';
    }
    const rest = utf8Decode(this.pending);
    this.pending = new Uint8Array(0);
    return rest;
  }
}

/**
 * 安全将 JSON 反序列化后的动态对象窄化为 Object[]（满足严格 ArkTS 无 any/unknown 约束）
 */
function asObjectArray(val: Object | null | undefined): Object[] | null {
  if (val === null || val === undefined || !Array.isArray(val)) {
    return null;
  }
  return val as Object[];
}

/**
 * 构造 ListInstances 请求 JSPB JSON 体
 */
export function buildListInstancesBody(): string {
  return '[]';
}

/**
 * 解析 ListInstances 响应 JSPB JSON（field 1: repeated InstanceDetails）
 */
export function parseListInstancesResponse(rawJson: string): RemoteInstance[] {
  const cleaned = stripJsonAntiXssi(rawJson);
  if (cleaned.length === 0) {
    return [];
  }
  const parsed = asObjectArray(JSON.parse(cleaned) as Object);
  if (parsed === null || parsed.length === 0) {
    return [];
  }
  const rawInstances = asObjectArray(parsed[0]);
  if (rawInstances === null) {
    return [];
  }

  const out: RemoteInstance[] = [];
  for (let i = 0; i < rawInstances.length; i++) {
    const item = asObjectArray(rawInstances[i]);
    if (item === null) {
      continue;
    }
    const uuid = typeof item[0] === 'string' ? (item[0] as string) : '';
    if (uuid.length === 0) {
      continue;
    }

    let name = '';
    let version = '';
    let supportsChunking = false;
    let webrtcMeshReady = false;
    const meta = item.length > 1 ? asObjectArray(item[1]) : null;
    if (meta !== null) {
      name = typeof meta[0] === 'string' ? (meta[0] as string) : '';
      version = typeof meta[1] === 'string' ? (meta[1] as string) : '';
      supportsChunking = meta[2] === true;
      webrtcMeshReady = meta[3] === true;
    }

    const status = item.length > 2 && typeof item[2] === 'number' ? (item[2] as number) : 0;
    let lastUpdatedSec = 0;
    const ts = item.length > 3 ? asObjectArray(item[3]) : null;
    if (ts !== null && ts.length > 0) {
      const secRaw: Object = ts[0];
      if (typeof secRaw === 'number') {
        lastUpdatedSec = secRaw as number;
      } else if (typeof secRaw === 'string') {
        const parsedSec = parseInt(secRaw as string, 10);
        if (!isNaN(parsedSec)) {
          lastUpdatedSec = parsedSec;
        }
      }
    }

    out.push({
      uuid: uuid,
      name: name.length > 0 ? name : `主机-${uuid.slice(0, 6)}`,
      version: version,
      supportsChunking: supportsChunking,
      webrtcMeshReady: webrtcMeshReady,
      status: status,
      lastUpdatedSec: lastUpdatedSec
    });
  }
  return out;
}

/**
 * 构造 ProxyCommand / StreamProxyCommand 请求 JSPB JSON 信封
 */
export function buildProxyCommandBody(
  instanceUuid: string,
  rpcPath: string,
  payloadBytes: Uint8Array,
  isStreaming: boolean,
  userAgent: string
): string {
  const b64 = base64Encode(payloadBytes);
  const headersList: string[][] = [];
  if (!isStreaming) {
    headersList.push(['content-type', 'application/proto']);
  }
  headersList.push(['x-is-streaming', isStreaming ? 'true' : 'false']);
  headersList.push(['x-jetski-remote-control-user-agent', userAgent]);
  return JSON.stringify([instanceUuid, rpcPath, b64, headersList]);
}

/**
 * 解析单帧 ProxyCommandResponse JSPB 数组：[payloadBase64, headers]
 */
export function parseProxyCommandArray(arr: Object[]): ProxyCommandDecoded {
  const b64 = arr.length > 0 && typeof arr[0] === 'string' ? (arr[0] as string) : '';
  const payload = b64.length > 0 ? base64Decode(b64) : new Uint8Array(0);
  const headers: ProxyHeaderEntry[] = [];
  const rawHeaders = arr.length > 1 ? asObjectArray(arr[1]) : null;
  if (rawHeaders !== null) {
    for (let i = 0; i < rawHeaders.length; i++) {
      const pair = asObjectArray(rawHeaders[i]);
      if (pair !== null && pair.length >= 2) {
        const k = typeof pair[0] === 'string' ? (pair[0] as string) : '';
        const v = typeof pair[1] === 'string' ? (pair[1] as string) : '';
        if (k.length > 0) {
          headers.push({ key: k, value: v });
        }
      }
    }
  }
  return { payload: payload, headers: headers };
}

/**
 * 解析一元 ProxyCommand 响应文本
 */
export function parseProxyCommandResponse(rawJson: string): ProxyCommandDecoded {
  const cleaned = stripJsonAntiXssi(rawJson);
  if (cleaned.length === 0) {
    return { payload: new Uint8Array(0), headers: [] };
  }
  const parsed = asObjectArray(JSON.parse(cleaned) as Object);
  if (parsed === null) {
    return { payload: new Uint8Array(0), headers: [] };
  }
  return parseProxyCommandArray(parsed);
}

/**
 * 剔除 Google Boq 可能携带的反 XSSI 前缀 ")]}'"
 */
export function stripJsonAntiXssi(raw: string): string {
  let s = raw.trim();
  if (s.startsWith(")]}'")) {
    const newlineIdx = s.indexOf('\n');
    if (newlineIdx >= 0) {
      s = s.slice(newlineIdx + 1).trim();
    } else {
      s = s.slice(4).trim();
    }
  }
  return s;
}

/**
 * Boq StreamProxyCommand 渐进二维 JSON 数组流式解析器
 * 服务端输出结构：[[frame0, frame1, ...], [statusCode, statusMessage, metadata]]
 */
export class BoqStreamJsonParser {
  private readonly utf8Decoder: Utf8StreamDecoder = new Utf8StreamDecoder();
  private readonly onFrame: (decoded: ProxyCommandDecoded) => void;
  private readonly onStatus: (status: BoqStreamStatus) => void;

  private textBuffer: string = '';
  private scanIdx: number = 0;
  private prefixHandled: boolean = false;
  private depth: number = 0;
  private inString: boolean = false;
  private escaped: boolean = false;

  // 状态机阶段：0=等待根数组, 1=等待frames子数组或status, 2=在frames子数组内, 3=frames已结束等待status, 4=已完成
  private stage: number = 0;
  private captureStartIdx: number = -1;

  constructor(
    onFrame: (decoded: ProxyCommandDecoded) => void,
    onStatus: (status: BoqStreamStatus) => void
  ) {
    this.onFrame = onFrame;
    this.onStatus = onStatus;
  }

  pushBytes(chunk: Uint8Array): void {
    const text = this.utf8Decoder.push(chunk);
    if (text.length > 0) {
      this.pushText(text);
    }
  }

  finish(): void {
    const rest = this.utf8Decoder.flush();
    if (rest.length > 0) {
      this.pushText(rest);
    }
  }

  pushText(text: string): void {
    if (text.length === 0) {
      return;
    }
    this.textBuffer += text;

    if (!this.prefixHandled) {
      const trimmedStart = this.textBuffer.trimStart();
      if (trimmedStart.length < 4 && !trimmedStart.startsWith('[')) {
        // 等待前导字符凑齐
        return;
      }
      if (trimmedStart.startsWith(")]}'")) {
        const idx = trimmedStart.indexOf('\n');
        if (idx < 0 && trimmedStart.length < 8) {
          return;
        }
        this.textBuffer = idx >= 0 ? trimmedStart.slice(idx + 1) : trimmedStart.slice(4);
      } else {
        this.textBuffer = trimmedStart;
      }
      this.scanIdx = 0;
      this.prefixHandled = true;
    }

    while (this.scanIdx < this.textBuffer.length) {
      const ch = this.textBuffer.charAt(this.scanIdx);

      if (this.inString) {
        if (this.escaped) {
          this.escaped = false;
        } else if (ch === '\\') {
          this.escaped = true;
        } else if (ch === '"') {
          this.inString = false;
        }
        this.scanIdx++;
        continue;
      }

      if (ch === '"') {
        this.inString = true;
        this.scanIdx++;
        continue;
      }

      if (ch === '[') {
        this.depth++;
        if (this.stage === 0 && this.depth === 1) {
          this.stage = 1;
        } else if (this.stage === 1 && this.depth === 2) {
          // 进入第 0 个子数组（frames 列表）
          this.stage = 2;
        } else if (this.stage === 2 && this.depth === 3) {
          // frames 列表中一帧的起点
          this.captureStartIdx = this.scanIdx;
        } else if (this.stage === 3 && this.depth === 2) {
          // 第 1 个子数组（gRPC 结束状态元组）起点
          this.captureStartIdx = this.scanIdx;
        }
      } else if (ch === ']') {
        if (this.stage === 2 && this.depth === 3 && this.captureStartIdx >= 0) {
          const frameStr = this.textBuffer.slice(this.captureStartIdx, this.scanIdx + 1);
          this.captureStartIdx = -1;
          this.emitParsedFrame(frameStr);
          // 裁剪已经完整消费的缓冲区，防止长流期间内存持续增长
          this.compactBuffer(this.scanIdx + 1);
          this.depth--;
          continue;
        } else if (this.stage === 2 && this.depth === 2) {
          // frames 列表闭合，准备接收末尾状态元组
          this.stage = 3;
          this.compactBuffer(this.scanIdx + 1);
          this.depth--;
          continue;
        } else if (this.stage === 3 && this.depth === 2 && this.captureStartIdx >= 0) {
          const statusStr = this.textBuffer.slice(this.captureStartIdx, this.scanIdx + 1);
          this.captureStartIdx = -1;
          this.emitParsedStatus(statusStr);
          this.stage = 4;
          this.compactBuffer(this.scanIdx + 1);
          this.depth--;
          continue;
        }
        this.depth = Math.max(0, this.depth - 1);
      }

      this.scanIdx++;
    }
  }

  private compactBuffer(consumedUntil: number): void {
    this.textBuffer = this.textBuffer.slice(consumedUntil);
    this.scanIdx = 0;
  }

  private emitParsedFrame(frameJson: string): void {
    let parsed: Object[] | null = null;
    try {
      parsed = asObjectArray(JSON.parse(frameJson) as Object);
    } catch (_) {
      // 忽略单帧损坏 JSON
      return;
    }
    if (parsed === null) {
      return;
    }
    // 兼容异常情况：当第一项直接就是数字状态码（例如 [13,"err",[]]）时当作状态上报
    if (parsed.length >= 2 && typeof parsed[0] === 'number' && typeof parsed[1] === 'string') {
      this.onStatus({ code: parsed[0] as number, message: parsed[1] as string });
      return;
    }
    const decoded = parseProxyCommandArray(parsed);
    this.onFrame(decoded);
  }

  private emitParsedStatus(statusJson: string): void {
    let parsed: Object[] | null = null;
    try {
      parsed = asObjectArray(JSON.parse(statusJson) as Object);
    } catch (_) {
      return;
    }
    if (parsed !== null && parsed.length >= 1) {
      const code = typeof parsed[0] === 'number' ? (parsed[0] as number) : 0;
      const msg = parsed.length >= 2 && typeof parsed[1] === 'string' ? (parsed[1] as string) : '';
      this.onStatus({ code: code, message: msg });
    }
  }
}

export function utf8StringToBytes(text: string): Uint8Array {
  return utf8Encode(text);
}

/**
 * 纯 ArkTS FIPS 180-4 SHA-1 摘要实现（输出 40 位小写十六进制，用于 Google SAPISIDHASH 计算）
 */
export function sha1Hex(input: string): string {
  const msg = utf8Encode(input);
  const msgLen = msg.length;
  const bitLenHi = Math.floor((msgLen * 8) / 0x100000000);
  const bitLenLo = (msgLen * 8) >>> 0;
  const paddedLen = (msgLen + 9 + 63) & ~63;
  const buf = new Uint8Array(paddedLen);
  if (msgLen > 0) {
    buf.set(msg, 0);
  }
  buf[msgLen] = 0x80;

  buf[paddedLen - 8] = (bitLenHi >>> 24) & 0xff;
  buf[paddedLen - 7] = (bitLenHi >>> 16) & 0xff;
  buf[paddedLen - 6] = (bitLenHi >>> 8) & 0xff;
  buf[paddedLen - 5] = bitLenHi & 0xff;
  buf[paddedLen - 4] = (bitLenLo >>> 24) & 0xff;
  buf[paddedLen - 3] = (bitLenLo >>> 16) & 0xff;
  buf[paddedLen - 2] = (bitLenLo >>> 8) & 0xff;
  buf[paddedLen - 1] = bitLenLo & 0xff;

  let h0 = 0x67452301 | 0;
  let h1 = 0xefcdab89 | 0;
  let h2 = 0x98badcfe | 0;
  let h3 = 0x10325476 | 0;
  let h4 = 0xc3d2e1f0 | 0;

  const w = new Int32Array(80);
  for (let offset = 0; offset < paddedLen; offset += 64) {
    for (let t = 0; t < 16; t++) {
      const i = offset + t * 4;
      w[t] = (buf[i] << 24) | (buf[i + 1] << 16) | (buf[i + 2] << 8) | buf[i + 3];
    }
    for (let t = 16; t < 80; t++) {
      const val = w[t - 3] ^ w[t - 8] ^ w[t - 14] ^ w[t - 16];
      w[t] = (val << 1) | (val >>> 31);
    }

    let a = h0;
    let b = h1;
    let c = h2;
    let d = h3;
    let e = h4;

    for (let t = 0; t < 80; t++) {
      let f = 0;
      let k = 0;
      if (t < 20) {
        f = (b & c) | (~b & d);
        k = 0x5a827999 | 0;
      } else if (t < 40) {
        f = b ^ c ^ d;
        k = 0x6ed9eba1 | 0;
      } else if (t < 60) {
        f = (b & c) | (b & d) | (c & d);
        k = 0x8f1bbcdc | 0;
      } else {
        f = b ^ c ^ d;
        k = 0xca62c1d6 | 0;
      }

      const rotA = (a << 5) | (a >>> 27);
      const temp = (rotA + f + e + k + w[t]) | 0;
      e = d;
      d = c;
      c = (b << 30) | (b >>> 2);
      b = a;
      a = temp;
    }

    h0 = (h0 + a) | 0;
    h1 = (h1 + b) | 0;
    h2 = (h2 + c) | 0;
    h3 = (h3 + d) | 0;
    h4 = (h4 + e) | 0;
  }

  return (
    ((h0 >>> 0).toString(16).padStart(8, '0')) +
    ((h1 >>> 0).toString(16).padStart(8, '0')) +
    ((h2 >>> 0).toString(16).padStart(8, '0')) +
    ((h3 >>> 0).toString(16).padStart(8, '0')) +
    ((h4 >>> 0).toString(16).padStart(8, '0'))
  );
}

/**
 * 从 Cookie 串中按精确键名提取首个非空 Cookie 值（保留内部 "="）
 */
export function extractCookieValue(rawCookie: string, targetName: string): string {
  if (!rawCookie || rawCookie.length === 0 || targetName.length === 0) {
    return '';
  }
  const parts = rawCookie.split(';');
  for (let i = 0; i < parts.length; i++) {
    const entry = parts[i].trim();
    if (entry.length === 0) {
      continue;
    }
    const eqIdx = entry.indexOf('=');
    if (eqIdx <= 0) {
      continue;
    }
    const key = entry.slice(0, eqIdx).trim();
    if (key === targetName) {
      const val = entry.slice(eqIdx + 1).trim();
      if (val.length > 0) {
        return val;
      }
    }
  }
  return '';
}

/**
 * 构造 Google Boq 第一方 Authorization 签名头（SAPISIDHASH / SAPISID1PHASH / SAPISID3PHASH）
 */
export function buildGoogleFirstPartyAuthHeader(
  rawCookie: string,
  origin: string,
  timestampSec?: number
): string {
  const ts = timestampSec !== undefined ? Math.floor(timestampSec) : Math.floor(Date.now() / 1000);
  const cleanOrigin = origin.replace(/\/+$/, '');
  const schemes: string[][] = [
    ['SAPISID', 'SAPISIDHASH'],
    ['__Secure-1PAPISID', 'SAPISID1PHASH'],
    ['__Secure-3PAPISID', 'SAPISID3PHASH']
  ];

  const tokens: string[] = [];
  for (let i = 0; i < schemes.length; i++) {
    const cookieName = schemes[i][0];
    const schemeName = schemes[i][1];
    const cookieVal = extractCookieValue(rawCookie, cookieName);
    if (cookieVal.length > 0) {
      const digest = sha1Hex(`${ts} ${cookieVal} ${cleanOrigin}`);
      tokens.push(`${schemeName} ${ts}_${digest}`);
    }
  }
  return tokens.join(' ');
}
