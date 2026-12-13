import {
  createDefaultProxyConfig,
  ProxyConfig,
  ProxyProtocolType,
  SHADOWSOCKS_CIPHERS
} from '../model/ProxyConfig';

/**
 * 节点链接与订阅解析异常（与 iOS 端文案一致）
 */
export class ProxyParseError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'ProxyParseError';
  }
}

interface ParsedGenericURI {
  scheme: string;
  user: string;
  password: string;
  host: string;
  port: number;
  hasExplicitPort: boolean;
  query: Record<string, string>;
  fragment: string;
}

interface VMessPayload {
  add?: string;
  port?: number | string;
  id?: string;
  ps?: string;
  net?: string;
  tls?: string;
  sni?: string;
  host?: string;
  path?: string;
  scy?: string;
}

interface UnicodeEscapeMatch {
  text: string;
  consumed: number;
}

interface IndexedNode {
  index: number;
  node: ProxyConfig;
}

/**
 * 全协议机场订阅与分享链接解析器（1:1 移植 iOS ProxyURLParser.swift，支持 VLESS Reality/Vision、VMess、Trojan、SS、HTTPS、SOCKS5 与 Clash YAML）
 */
export class ProxyURLParser {

  static isLikelyHongKongNode(name: string): boolean {
    const lower = name.toLowerCase();
    return lower.includes('香港') || lower.includes('hk') ||
      lower.includes('hong kong') || lower.includes('hongkong') ||
      name.includes('\uD83C\uDDED\uD83C\uDDF0');
  }

  static isRecommendedGeminiRegion(name: string): boolean {
    const lower = name.toLowerCase();
    const keywords: string[] = [
      '美国', '美西', '俄勒冈', '洛杉矶', '圣何塞', '西雅图', 'us', 'united states',
      '日本', '东京', '大阪', 'jp', 'japan',
      '新加坡', '狮城', 'sg', 'singapore',
      '台湾', '台北', '彰化', 'tw', 'taiwan',
      'gemini', 'ai',
      '\uD83C\uDDFA\uD83C\uDDF8', '\uD83C\uDDEF\uD83C\uDDF5', '\uD83C\uDDF8\uD83C\uDDEC', '\uD83C\uDDF9\uD83C\uDDFC'
    ];
    for (let i = 0; i < keywords.length; i++) {
      if (lower.includes(keywords[i])) {
        return true;
      }
    }
    return false;
  }

  /**
   * 解析单条或多行 Base64 / Clash YAML 订阅中的所有节点
   */
  static parseMultipleNodes(rawText: string): ProxyConfig[] {
    const trimmed = rawText.trim();
    if (trimmed.length === 0) {
      return [];
    }

    const decoded = ProxyURLParser.decodeBase64Flexible(trimmed);
    const decodedCandidate = decoded !== null ? decoded : trimmed;

    if (decodedCandidate.includes('proxies:')) {
      const clashNodes = ProxyURLParser.parseClashYAMLProxies(decodedCandidate);
      if (clashNodes.length > 0) {
        return ProxyURLParser.sortNodesForGemini(clashNodes);
      }
    }

    const rawLines = decodedCandidate.split(/\r?\n/);
    const configs: ProxyConfig[] = [];
    for (let i = 0; i < rawLines.length; i++) {
      const line = rawLines[i].trim();
      if (line.length === 0 || line.startsWith('#')) {
        continue;
      }
      try {
        const cfg = ProxyURLParser.parseSingleURI(line);
        configs.push(cfg);
      } catch (_) {
        // 跳过无法识别的单行
      }
    }
    return ProxyURLParser.sortNodesForGemini(configs);
  }

  /**
   * 解析单条分享链接（vless://, vmess://, trojan://, ss://, https://, socks5://）
   */
  static parseSingleURI(uriString: string): ProxyConfig {
    const raw = uriString.trim();
    if (raw.length === 0) {
      throw new ProxyParseError('粘贴内容为空');
    }

    const schemeIdx = raw.indexOf('://');
    if (schemeIdx < 0) {
      throw new ProxyParseError('节点格式无法解析：缺少协议头');
    }

    const scheme = raw.slice(0, schemeIdx).toLowerCase();
    switch (scheme) {
      case 'vless':
        return ProxyURLParser.parseVLESS(raw);
      case 'vmess':
        return ProxyURLParser.parseVMess(raw);
      case 'trojan':
        return ProxyURLParser.parseTrojan(raw);
      case 'ss':
        return ProxyURLParser.parseShadowsocks(raw);
      case 'https':
      case 'http':
        return ProxyURLParser.parseHTTPProxy(raw);
      case 'socks5':
      case 'socks':
        return ProxyURLParser.parseSocks5(raw);
      default:
        throw new ProxyParseError(`暂不支持该协议：${scheme}`);
    }
  }

  // MARK: - 完整 Clash YAML 解析（支持多行块状嵌套 reality-opts / ws-opts / grpc-opts 及单行流式字典）

  private static flushClashBlock(block: Record<string, string> | null, results: ProxyConfig[]): void {
    if (block !== null) {
      const cfg = ProxyURLParser.buildConfigFromClashMap(block);
      if (cfg !== null) {
        results.push(cfg);
      }
    }
  }

  private static parseClashYAMLProxies(yaml: string): ProxyConfig[] {
    const results: ProxyConfig[] = [];
    let inProxiesSection: boolean = false;
    let currentBlock: Record<string, string> | null = null;
    let blockBaseIndent: number = -1;
    let activeSubblockName: string = '';
    let subblockIndent: number = -1;

    const lines = yaml.split(/\r?\n/);
    for (let i = 0; i < lines.length; i++) {
      const rawLine = lines[i];
      const trimmed = rawLine.trim();
      if (trimmed.length === 0 || trimmed.startsWith('#')) {
        continue;
      }

      const leadingSpaces = ProxyURLParser.countLeadingSpaces(rawLine);

      if (!inProxiesSection) {
        if (leadingSpaces === 0 && (trimmed === 'proxies:' || trimmed.startsWith('proxies:'))) {
          inProxiesSection = true;
        }
        continue;
      }

      if (leadingSpaces === 0 && !trimmed.startsWith('-')) {
        ProxyURLParser.flushClashBlock(currentBlock, results);
        currentBlock = null;
        blockBaseIndent = -1;
        activeSubblockName = '';
        subblockIndent = -1;
        break;
      }

      if (trimmed.startsWith('- {') && trimmed.endsWith('}')) {
        ProxyURLParser.flushClashBlock(currentBlock, results);
        currentBlock = null;
        blockBaseIndent = -1;
        activeSubblockName = '';
        subblockIndent = -1;

        const inlineKV = ProxyURLParser.parseInlineYAMLDict(trimmed.slice(2));
        const cfg = ProxyURLParser.buildConfigFromClashMap(inlineKV);
        if (cfg !== null) {
          results.push(cfg);
        }
        continue;
      }

      if (trimmed.startsWith('-')) {
        ProxyURLParser.flushClashBlock(currentBlock, results);
        const newMap: Record<string, string> = {};
        const afterDash = trimmed.slice(1).trim();
        if (afterDash.length > 0) {
          const kv = ProxyURLParser.splitYAMLKeyValue(afterDash);
          if (kv !== null) {
            newMap[kv[0]] = kv[1];
          }
        }
        currentBlock = newMap;
        blockBaseIndent = -1;
        activeSubblockName = '';
        subblockIndent = -1;
        continue;
      }

      if (currentBlock === null) {
        continue;
      }
      if (blockBaseIndent < 0) {
        blockBaseIndent = leadingSpaces;
      }

      if (blockBaseIndent >= 0 && leadingSpaces <= blockBaseIndent) {
        activeSubblockName = '';
        subblockIndent = -1;
      }

      const kv = ProxyURLParser.splitYAMLKeyValue(trimmed);
      if (kv !== null) {
        const key: string = kv[0];
        const val: string = kv[1];
        if (activeSubblockName.length > 0 && blockBaseIndent >= 0 && leadingSpaces > blockBaseIndent) {
          if (val.length === 0) {
            subblockIndent = leadingSpaces;
            activeSubblockName = `${activeSubblockName}.${key}`;
          } else {
            if (subblockIndent >= 0 && leadingSpaces <= subblockIndent && activeSubblockName.includes('.')) {
              const dotIdx = activeSubblockName.indexOf('.');
              const parentSub = dotIdx >= 0 ? activeSubblockName.slice(0, dotIdx) : activeSubblockName;
              activeSubblockName = parentSub;
              currentBlock[`${parentSub}.${key}`] = val;
            } else {
              currentBlock[`${activeSubblockName}.${key}`] = val;
            }
          }
        } else if (val.length === 0) {
          activeSubblockName = key;
          subblockIndent = -1;
          currentBlock[`__has_${key}`] = 'true';
        } else {
          currentBlock[key] = val;
        }
      }
    }

    ProxyURLParser.flushClashBlock(currentBlock, results);
    return results;
  }

  private static countLeadingSpaces(line: string): number {
    let count = 0;
    for (let i = 0; i < line.length; i++) {
      const ch = line.charAt(i);
      if (ch === ' ' || ch === '\t') {
        count++;
      } else {
        break;
      }
    }
    return count;
  }

  private static parseInlineYAMLDict(text: string): Record<string, string> {
    const out: Record<string, string> = {};
    let inner = text.trim();
    if (inner.startsWith('{') && inner.endsWith('}')) {
      inner = inner.slice(1, inner.length - 1);
    }

    const tokens: string[] = [];
    let current = '';
    let braceDepth = 0;
    let inQuotes = false;
    let quoteChar = '"';
    let escaped = false;

    for (let i = 0; i < inner.length; i++) {
      const ch = inner.charAt(i);
      if (inQuotes) {
        current += ch;
        if (escaped) {
          escaped = false;
        } else if (ch === '\\' && quoteChar === '"') {
          escaped = true;
        } else if (ch === quoteChar) {
          inQuotes = false;
        }
      } else if (ch === '"' || ch === "'") {
        inQuotes = true;
        quoteChar = ch;
        current += ch;
      } else if (ch === '{') {
        braceDepth++;
        current += ch;
      } else if (ch === '}') {
        braceDepth = Math.max(0, braceDepth - 1);
        current += ch;
      } else if (ch === ',' && braceDepth === 0) {
        tokens.push(current);
        current = '';
      } else {
        current += ch;
      }
    }
    if (current.length > 0) {
      tokens.push(current);
    }

    for (let i = 0; i < tokens.length; i++) {
      const token = tokens[i];
      const colon = token.indexOf(':');
      if (colon < 0) {
        continue;
      }
      const key = token.slice(0, colon).trim().toLowerCase();
      const rawVal = token.slice(colon + 1).trim();
      if (rawVal.startsWith('{') && rawVal.endsWith('}')) {
        out[`__has_${key}`] = 'true';
        const sub = ProxyURLParser.parseInlineYAMLDict(rawVal);
        const subKeys = Object.keys(sub);
        for (let j = 0; j < subKeys.length; j++) {
          const sk = subKeys[j];
          out[`${key}.${sk}`] = sub[sk];
        }
      } else {
        out[key] = ProxyURLParser.stripSurroundingQuotes(rawVal);
      }
    }
    return out;
  }

  private static buildConfigFromClashMap(kv: Record<string, string>): ProxyConfig | null {
    const typeRaw = kv['type'];
    const server = kv['server'];
    const portStr = kv['port'];
    if (!typeRaw || !server || server.length === 0 || !portStr) {
      return null;
    }
    const type = typeRaw.toLowerCase();
    const port = ProxyURLParser.parsePortStrict(portStr);
    if (port === null) {
      return null;
    }

    const decodedName = kv['name'] ? ProxyURLParser.decodeNodeNameEscapes(kv['name']) : '';
    const name = decodedName.length > 0 ? decodedName : server;
    const network = (kv['network'] && kv['network'].length > 0 ? kv['network'] : 'tcp').toLowerCase();
    const fingerprint = kv['client-fingerprint'] || kv['fingerprint'] || 'chrome';
    const sni = kv['servername'] || kv['sni'] || server;
    const skipVerify = (kv['skip-cert-verify'] || '').toLowerCase() === 'true';
    const pubKey = kv['reality-opts.public-key'] || '';
    const shortId = kv['reality-opts.short-id'] || '';
    const wsPath = kv['ws-opts.path'] || kv['grpc-opts.grpc-service-name'] || '';
    const wsHost = kv['ws-opts.headers.host'] || sni;

    switch (type) {
      case 'vless': {
        const uuid = kv['uuid'];
        if (!uuid || uuid.length === 0) {
          return null;
        }
        const isReality = pubKey.length > 0 || kv['__has_reality-opts'] === 'true';
        const tlsEnabled = (kv['tls'] || '').toLowerCase() === 'true' || isReality;
        const security = isReality ? 'reality' : (tlsEnabled ? 'tls' : 'none');
        const cfg = createDefaultProxyConfig();
        cfg.name = name;
        cfg.protocolType = ProxyProtocolType.VLESS;
        cfg.host = server;
        cfg.port = port;
        cfg.credential = uuid;
        cfg.sni = sni;
        cfg.allowInsecureTLS = skipVerify;
        cfg.network = network;
        cfg.security = security;
        cfg.flow = kv['flow'] || '';
        cfg.realityPublicKey = pubKey;
        cfg.realityShortId = shortId;
        cfg.fingerprint = fingerprint;
        cfg.transportPath = wsPath;
        cfg.transportHost = wsHost;
        return cfg;
      }

      case 'vmess': {
        const uuid = kv['uuid'];
        if (!uuid || uuid.length === 0) {
          return null;
        }
        const tlsEnabled = (kv['tls'] || '').toLowerCase() === 'true';
        const cfg = createDefaultProxyConfig();
        cfg.name = name;
        cfg.protocolType = ProxyProtocolType.VMess;
        cfg.host = server;
        cfg.port = port;
        cfg.credential = uuid;
        cfg.sni = sni;
        cfg.allowInsecureTLS = skipVerify;
        cfg.network = network;
        cfg.security = tlsEnabled ? 'tls' : 'none';
        cfg.fingerprint = fingerprint;
        cfg.transportPath = wsPath;
        cfg.transportHost = wsHost;
        cfg.vmessSecurity = kv['cipher'] || 'auto';
        return cfg;
      }

      case 'trojan': {
        const password = kv['password'];
        if (password === undefined) {
          return null;
        }
        const isReality = pubKey.length > 0;
        const cfg = createDefaultProxyConfig();
        cfg.name = name;
        cfg.protocolType = ProxyProtocolType.Trojan;
        cfg.host = server;
        cfg.port = port;
        cfg.credential = password;
        cfg.sni = sni;
        cfg.allowInsecureTLS = skipVerify;
        cfg.network = network;
        cfg.security = isReality ? 'reality' : 'tls';
        cfg.realityPublicKey = pubKey;
        cfg.realityShortId = shortId;
        cfg.fingerprint = fingerprint;
        cfg.transportPath = wsPath;
        cfg.transportHost = wsHost;
        return cfg;
      }

      case 'ss': {
        if (kv['plugin'] !== undefined || kv['__has_plugin-opts'] === 'true') {
          return null;
        }
        const rawCipher = kv['cipher'];
        const password = kv['password'];
        if (!rawCipher || password === undefined) {
          return null;
        }
        const lowerCipher = rawCipher.toLowerCase();
        const normalizedCipher = lowerCipher === 'chacha20-poly1305' ? 'chacha20-ietf-poly1305' : lowerCipher;
        if (SHADOWSOCKS_CIPHERS.indexOf(normalizedCipher) < 0) {
          return null;
        }
        const cfg = createDefaultProxyConfig();
        cfg.name = name;
        cfg.protocolType = ProxyProtocolType.Shadowsocks;
        cfg.host = server;
        cfg.port = port;
        cfg.credential = password;
        cfg.ssCipher = normalizedCipher;
        return cfg;
      }

      case 'socks5': {
        const cfg = createDefaultProxyConfig();
        cfg.name = name;
        cfg.protocolType = ProxyProtocolType.Socks5;
        cfg.host = server;
        cfg.port = port;
        cfg.credential = kv['password'] || '';
        cfg.username = kv['username'] || '';
        return cfg;
      }

      case 'http': {
        if ((kv['tls'] || '').toLowerCase() !== 'true') {
          return null;
        }
        const cfg = createDefaultProxyConfig();
        cfg.name = name;
        cfg.protocolType = ProxyProtocolType.HttpsConnect;
        cfg.host = server;
        cfg.port = port;
        cfg.credential = kv['password'] || '';
        cfg.username = kv['username'] || '';
        cfg.sni = sni;
        cfg.allowInsecureTLS = skipVerify;
        return cfg;
      }

      default:
        return null;
    }
  }

  private static splitYAMLKeyValue(line: string): [string, string] | null {
    const colonIdx = line.indexOf(':');
    if (colonIdx < 0) {
      return null;
    }
    const key = line.slice(0, colonIdx).trim().toLowerCase();
    if (key.length === 0) {
      return null;
    }
    let val = line.slice(colonIdx + 1).trim();
    if (!val.startsWith('"') && !val.startsWith("'")) {
      const hashIdx = val.indexOf(' #');
      if (hashIdx >= 0) {
        val = val.slice(0, hashIdx).trim();
      }
    }
    val = ProxyURLParser.stripSurroundingQuotes(val);
    return [key, val];
  }

  private static stripSurroundingQuotes(text: string): string {
    const s = text.trim();
    if (s.length >= 2 && s.startsWith('"') && s.endsWith('"')) {
      return ProxyURLParser.unescapeYAMLDoubleQuoted(s.slice(1, s.length - 1));
    }
    if (s.length >= 2 && s.startsWith("'") && s.endsWith("'")) {
      return s.slice(1, s.length - 1).split("''").join("'");
    }
    return s;
  }

  /**
   * 统一解码节点名称中的 Emoji / Unicode 转义（\UXXXXXXXX、\\UXXXXXXXX、\u{...}、\uXXXX、HTML 数字实体）
   */
  static decodeNodeNameEscapes(text: string): string {
    if (!text.includes('\\') && !text.includes('&#')) {
      return text;
    }
    let out = '';
    let i = 0;
    while (i < text.length) {
      const ch = text.charAt(i);
      if (ch === '\\') {
        const match = ProxyURLParser.matchBackslashUnicode(text, i, false, true);
        if (match !== null) {
          out += match.text;
          i += match.consumed;
          continue;
        }
      } else if (ch === '&' && i + 3 < text.length && text.charAt(i + 1) === '#') {
        const entityMatch = ProxyURLParser.matchHtmlNumericEntity(text, i);
        if (entityMatch !== null) {
          out += entityMatch.text;
          i += entityMatch.consumed;
          continue;
        }
      }
      out += ch;
      i++;
    }
    return out;
  }

  private static unescapeYAMLDoubleQuoted(text: string): string {
    if (!text.includes('\\')) {
      return text;
    }
    let out = '';
    let i = 0;
    while (i < text.length) {
      if (text.charAt(i) === '\\' && i + 1 < text.length) {
        const match = ProxyURLParser.matchBackslashUnicode(text, i, true, false);
        if (match !== null) {
          out += match.text;
          i += match.consumed;
          continue;
        }
        const esc = text.charAt(i + 1);
        if (esc === '"') {
          out += '"';
        } else if (esc === '\\') {
          out += '\\';
        } else if (esc === '/') {
          out += '/';
        } else if (esc === 'n') {
          out += '\n';
        } else if (esc === 'r') {
          out += '\r';
        } else if (esc === 't') {
          out += '\t';
        } else {
          out += '\\' + esc;
        }
        i += 2;
      } else {
        out += text.charAt(i);
        i++;
      }
    }
    return out;
  }

  private static isValidNonSurrogateCodePoint(cp: number): boolean {
    return cp >= 0 && cp <= 0x10FFFF && (cp < 0xD800 || cp > 0xDFFF);
  }

  private static parseHexStrict(hex: string): number | null {
    if (hex.length === 0 || !/^[0-9a-fA-F]+$/.test(hex)) {
      return null;
    }
    const val = parseInt(hex, 16);
    return isNaN(val) ? null : val;
  }

  private static matchBackslashUnicode(
    text: string,
    backslashIndex: number,
    allowHexByte: boolean,
    allowDoubleSlash: boolean
  ): UnicodeEscapeMatch | null {
    let prefixLen = 1;
    if (allowDoubleSlash && backslashIndex + 1 < text.length && text.charAt(backslashIndex + 1) === '\\') {
      prefixLen = 2;
    }
    const tagIdx = backslashIndex + prefixLen;
    if (tagIdx >= text.length) {
      return null;
    }

    const tag = text.charAt(tagIdx);
    if (tag === 'U') {
      if (tagIdx + 9 <= text.length) {
        const hex = text.slice(tagIdx + 1, tagIdx + 9);
        const cp = ProxyURLParser.parseHexStrict(hex);
        if (cp !== null && ProxyURLParser.isValidNonSurrogateCodePoint(cp)) {
          return { text: String.fromCodePoint(cp), consumed: prefixLen + 9 };
        }
      }
      return null;
    }

    if (tag === 'u') {
      if (tagIdx + 1 < text.length && text.charAt(tagIdx + 1) === '{') {
        const closeIdx = text.indexOf('}', tagIdx + 2);
        const hexLen = closeIdx - (tagIdx + 2);
        if (closeIdx >= 0 && hexLen >= 1 && hexLen <= 6) {
          const cp = ProxyURLParser.parseHexStrict(text.slice(tagIdx + 2, closeIdx));
          if (cp !== null && ProxyURLParser.isValidNonSurrogateCodePoint(cp)) {
            return { text: String.fromCodePoint(cp), consumed: closeIdx - backslashIndex + 1 };
          }
        }
        return null;
      }

      if (tagIdx + 5 <= text.length) {
        const unit1 = ProxyURLParser.parseHexStrict(text.slice(tagIdx + 1, tagIdx + 5));
        if (unit1 === null) {
          return null;
        }
        const singleLen = prefixLen + 5;
        if (unit1 >= 0xD800 && unit1 <= 0xDBFF) {
          const nextIdx = backslashIndex + singleLen;
          let nextPrefix = 0;
          if (allowDoubleSlash && nextIdx + 1 < text.length &&
            text.charAt(nextIdx) === '\\' && text.charAt(nextIdx + 1) === '\\') {
            nextPrefix = 2;
          } else if (nextIdx < text.length && text.charAt(nextIdx) === '\\') {
            nextPrefix = 1;
          }
          if (nextPrefix > 0 && nextIdx + nextPrefix + 5 <= text.length && text.charAt(nextIdx + nextPrefix) === 'u') {
            const unit2 = ProxyURLParser.parseHexStrict(text.slice(nextIdx + nextPrefix + 1, nextIdx + nextPrefix + 5));
            if (unit2 !== null && unit2 >= 0xDC00 && unit2 <= 0xDFFF) {
              const cp = 0x10000 + ((unit1 - 0xD800) << 10) + (unit2 - 0xDC00);
              return { text: String.fromCodePoint(cp), consumed: singleLen + nextPrefix + 5 };
            }
          }
          return null;
        }
        if (unit1 >= 0xDC00 && unit1 <= 0xDFFF) {
          return null;
        }
        return { text: String.fromCharCode(unit1), consumed: singleLen };
      }
      return null;
    }

    if (tag === 'x' && allowHexByte && tagIdx + 3 <= text.length) {
      const code = ProxyURLParser.parseHexStrict(text.slice(tagIdx + 1, tagIdx + 3));
      if (code !== null) {
        return { text: String.fromCharCode(code), consumed: prefixLen + 3 };
      }
    }
    return null;
  }

  private static matchHtmlNumericEntity(text: string, ampIdx: number): UnicodeEscapeMatch | null {
    const semiIdx = text.indexOf(';', ampIdx + 2);
    if (semiIdx < 0 || semiIdx - ampIdx > 12) {
      return null;
    }
    const body = text.slice(ampIdx + 2, semiIdx);
    let cp: number | null = null;
    if ((body.startsWith('x') || body.startsWith('X')) && body.length >= 2 && body.length <= 7) {
      cp = ProxyURLParser.parseHexStrict(body.slice(1));
    } else if (/^[0-9]+$/.test(body)) {
      const parsed = parseInt(body, 10);
      if (!isNaN(parsed)) {
        cp = parsed;
      }
    }
    if (cp === null || cp <= 0 || !ProxyURLParser.isValidNonSurrogateCodePoint(cp)) {
      return null;
    }
    return { text: String.fromCodePoint(cp), consumed: semiIdx - ampIdx + 1 };
  }

  // MARK: - 单条 URI 解析（手写 URI 切分，不依赖系统 URL 类对自定义协议的差异行为）

  private static parseGenericURI(raw: string, defaultPort: number, label: string): ParsedGenericURI {
    const schemeIdx = raw.indexOf('://');
    if (schemeIdx < 0) {
      throw new ProxyParseError(`${label}地址无效`);
    }
    const scheme = raw.slice(0, schemeIdx).toLowerCase();
    let rest = raw.slice(schemeIdx + 3);

    let fragment = '';
    const hashIdx = rest.indexOf('#');
    if (hashIdx >= 0) {
      fragment = ProxyURLParser.safePercentDecode(rest.slice(hashIdx + 1));
      rest = rest.slice(0, hashIdx);
    }

    const query: Record<string, string> = {};
    const qIdx = rest.indexOf('?');
    if (qIdx >= 0) {
      const qStr = rest.slice(qIdx + 1);
      rest = rest.slice(0, qIdx);
      const pairs = qStr.split('&');
      for (let i = 0; i < pairs.length; i++) {
        const pair = pairs[i];
        if (pair.length === 0) {
          continue;
        }
        const eqIdx = pair.indexOf('=');
        if (eqIdx < 0) {
          query[ProxyURLParser.safePercentDecode(pair).toLowerCase()] = '';
        } else {
          const k = ProxyURLParser.safePercentDecode(pair.slice(0, eqIdx)).toLowerCase();
          const v = ProxyURLParser.safePercentDecode(pair.slice(eqIdx + 1));
          query[k] = v;
        }
      }
    }

    // 去除 authority 后的路径部分（保留 @ 前的 userinfo）
    const atIdx = rest.lastIndexOf('@');
    let user = '';
    let password = '';
    let hostPortPath = rest;
    if (atIdx >= 0) {
      const userInfo = rest.slice(0, atIdx);
      hostPortPath = rest.slice(atIdx + 1);
      const colonIdx = userInfo.indexOf(':');
      if (colonIdx >= 0) {
        user = ProxyURLParser.safePercentDecode(userInfo.slice(0, colonIdx));
        password = ProxyURLParser.safePercentDecode(userInfo.slice(colonIdx + 1));
      } else {
        user = ProxyURLParser.safePercentDecode(userInfo);
      }
    }

    const slashIdx = hostPortPath.indexOf('/');
    const hostPort = slashIdx >= 0 ? hostPortPath.slice(0, slashIdx) : hostPortPath;
    if (hostPort.length === 0) {
      throw new ProxyParseError(`${label}地址无效`);
    }

    let host = '';
    let port = defaultPort;
    let hasExplicitPort = false;

    if (hostPort.startsWith('[')) {
      const closeBracket = hostPort.indexOf(']');
      if (closeBracket < 0) {
        throw new ProxyParseError(`${label}地址无效`);
      }
      host = hostPort.slice(1, closeBracket);
      const afterBracket = hostPort.slice(closeBracket + 1);
      if (afterBracket.startsWith(':')) {
        const parsedPort = ProxyURLParser.parsePortStrict(afterBracket.slice(1));
        if (parsedPort === null) {
          throw new ProxyParseError(`${label}端口无效`);
        }
        port = parsedPort;
        hasExplicitPort = true;
      }
    } else {
      const colonIdx = hostPort.lastIndexOf(':');
      if (colonIdx >= 0) {
        host = hostPort.slice(0, colonIdx);
        const portPart = hostPort.slice(colonIdx + 1);
        if (portPart.length > 0) {
          const parsedPort = ProxyURLParser.parsePortStrict(portPart);
          if (parsedPort === null) {
            throw new ProxyParseError(`${label}端口无效`);
          }
          port = parsedPort;
          hasExplicitPort = true;
        }
      } else {
        host = hostPort;
      }
    }

    if (host.length === 0) {
      throw new ProxyParseError(`${label}地址无效`);
    }

    return {
      scheme: scheme,
      user: user,
      password: password,
      host: host,
      port: port,
      hasExplicitPort: hasExplicitPort,
      query: query,
      fragment: fragment
    };
  }

  private static parseVLESS(raw: string): ProxyConfig {
    const parsed = ProxyURLParser.parseGenericURI(raw, 443, 'VLESS');
    const q = parsed.query;
    const decodedRemark = ProxyURLParser.decodeNodeNameEscapes(parsed.fragment);
    const remark = decodedRemark.length > 0 ? decodedRemark : parsed.host;
    const network = (q['type'] || 'tcp').toLowerCase();
    const security = (q['security'] || 'tls').toLowerCase();
    const sni = q['sni'] || parsed.host;
    const pbk = q['pbk'] || '';
    const sid = q['sid'] || '';
    const flow = q['flow'] || '';
    const fp = q['fp'] || 'chrome';
    const path = q['path'] || q['servicename'] || '';
    const wsHost = q['host'] || sni;
    const allowInsecure = q['allowinsecure'] === '1' || q['allowinsecure'] === 'true';

    const cfg = createDefaultProxyConfig();
    cfg.name = remark;
    cfg.protocolType = ProxyProtocolType.VLESS;
    cfg.host = parsed.host;
    cfg.port = parsed.port;
    cfg.credential = parsed.user;
    cfg.sni = sni;
    cfg.allowInsecureTLS = allowInsecure;
    cfg.network = network;
    cfg.security = security;
    cfg.flow = flow;
    cfg.realityPublicKey = pbk;
    cfg.realityShortId = sid;
    cfg.fingerprint = fp;
    cfg.transportPath = path;
    cfg.transportHost = wsHost;
    cfg.rawURI = raw;
    return cfg;
  }

  private static parseVMess(raw: string): ProxyConfig {
    const payload = raw.slice('vmess://'.length);
    const jsonStr = ProxyURLParser.decodeBase64Flexible(payload);
    if (jsonStr === null) {
      throw new ProxyParseError('节点格式无法解析：VMess JSON 解析失败');
    }

    let dict: VMessPayload;
    try {
      dict = JSON.parse(jsonStr) as VMessPayload;
    } catch (_) {
      throw new ProxyParseError('节点格式无法解析：VMess JSON 解析失败');
    }

    const add = typeof dict.add === 'string' ? dict.add : '';
    if (add.length === 0) {
      throw new ProxyParseError('节点格式无法解析：VMess JSON 解析失败');
    }

    let portInt = 443;
    if (typeof dict.port === 'number' && dict.port > 0) {
      portInt = Math.min(65535, Math.floor(dict.port));
    } else if (typeof dict.port === 'string') {
      const parsedPort = ProxyURLParser.parsePortStrict(dict.port.trim());
      if (parsedPort !== null) {
        portInt = parsedPort;
      }
    }

    const id = typeof dict.id === 'string' ? dict.id : '';
    const psRaw = typeof dict.ps === 'string' ? ProxyURLParser.decodeNodeNameEscapes(dict.ps) : '';
    const ps = psRaw.length > 0 ? psRaw : add;
    const net = (typeof dict.net === 'string' && dict.net.length > 0 ? dict.net : 'tcp').toLowerCase();
    const tls = (typeof dict.tls === 'string' ? dict.tls : '').toLowerCase();
    const hostVal = typeof dict.host === 'string' ? dict.host : '';
    const sniRaw = typeof dict.sni === 'string' && dict.sni.length > 0 ? dict.sni : '';
    const sni = sniRaw.length > 0 ? sniRaw : (hostVal.length > 0 ? hostVal : add);
    const path = typeof dict.path === 'string' ? dict.path : '';
    const scy = typeof dict.scy === 'string' && dict.scy.length > 0 ? dict.scy : 'auto';

    const cfg = createDefaultProxyConfig();
    cfg.name = ps;
    cfg.protocolType = ProxyProtocolType.VMess;
    cfg.host = add;
    cfg.port = portInt;
    cfg.credential = id;
    cfg.sni = sni;
    cfg.network = net;
    cfg.security = tls === 'tls' ? 'tls' : 'none';
    cfg.transportPath = path;
    cfg.transportHost = hostVal;
    cfg.vmessSecurity = scy;
    cfg.rawURI = raw;
    return cfg;
  }

  private static parseTrojan(raw: string): ProxyConfig {
    const parsed = ProxyURLParser.parseGenericURI(raw, 443, 'Trojan');
    const q = parsed.query;
    const decodedRemark = ProxyURLParser.decodeNodeNameEscapes(parsed.fragment);
    const remark = decodedRemark.length > 0 ? decodedRemark : parsed.host;
    const network = (q['type'] || 'tcp').toLowerCase();
    const security = (q['security'] || 'tls').toLowerCase();
    const sni = q['sni'] || q['peer'] || parsed.host;
    const pbk = q['pbk'] || '';
    const sid = q['sid'] || '';
    const fp = q['fp'] || 'chrome';
    const path = q['path'] || q['servicename'] || '';
    const wsHost = q['host'] || sni;
    const allowInsecure = q['allowinsecure'] === '1' || q['allowinsecure'] === 'true';

    const cfg = createDefaultProxyConfig();
    cfg.name = remark;
    cfg.protocolType = ProxyProtocolType.Trojan;
    cfg.host = parsed.host;
    cfg.port = parsed.port;
    cfg.credential = parsed.user;
    cfg.sni = sni;
    cfg.allowInsecureTLS = allowInsecure;
    cfg.network = network;
    cfg.security = security;
    cfg.realityPublicKey = pbk;
    cfg.realityShortId = sid;
    cfg.fingerprint = fp;
    cfg.transportPath = path;
    cfg.transportHost = wsHost;
    cfg.rawURI = raw;
    return cfg;
  }

  private static parseShadowsocks(raw: string): ProxyConfig {
    let working = raw.slice('ss://'.length);
    let remark = '';
    const hashIdx = working.indexOf('#');
    if (hashIdx >= 0) {
      const frag = working.slice(hashIdx + 1);
      remark = ProxyURLParser.safePercentDecode(frag);
      working = working.slice(0, hashIdx);
    }

    const qIdx = working.indexOf('?');
    if (qIdx >= 0) {
      const queryPart = working.slice(qIdx + 1);
      if (queryPart.includes('plugin=')) {
        throw new ProxyParseError('暂不支持该协议：ss+plugin');
      }
      working = working.slice(0, qIdx);
    }

    let method = '';
    let password = '';
    let host = '';
    let port = 8388;

    const atIdx = working.lastIndexOf('@');
    if (atIdx >= 0) {
      const userInfoPart = working.slice(0, atIdx);
      const hostPortPart = working.slice(atIdx + 1);
      const decodedB64 = ProxyURLParser.decodeBase64Flexible(userInfoPart);
      const decodedUser = decodedB64 !== null ? decodedB64 : ProxyURLParser.safePercentDecode(userInfoPart);
      const colonIdx = decodedUser.indexOf(':');
      if (colonIdx < 0) {
        throw new ProxyParseError('节点格式无法解析：SS 加密方式与密码分隔失败');
      }
      method = decodedUser.slice(0, colonIdx).toLowerCase();
      password = decodedUser.slice(colonIdx + 1);
      const hp = ProxyURLParser.splitHostPort(hostPortPart);
      host = hp[0];
      port = hp[1];
    } else {
      const fullDecoded = ProxyURLParser.decodeBase64Flexible(working);
      if (fullDecoded === null) {
        throw new ProxyParseError('节点格式无法解析：SS Base64 内容无法解析');
      }
      const fullAtIdx = fullDecoded.lastIndexOf('@');
      if (fullAtIdx < 0) {
        throw new ProxyParseError('节点格式无法解析：SS Base64 内容无法解析');
      }
      const userSlice = fullDecoded.slice(0, fullAtIdx);
      const colonIdx = userSlice.indexOf(':');
      if (colonIdx < 0) {
        throw new ProxyParseError('节点格式无法解析：SS Base64 内容无法解析');
      }
      method = userSlice.slice(0, colonIdx).toLowerCase();
      password = userSlice.slice(colonIdx + 1);
      const hostPortPart = fullDecoded.slice(fullAtIdx + 1);
      const hp = ProxyURLParser.splitHostPort(hostPortPart);
      host = hp[0];
      port = hp[1];
    }

    const normalizedMethod = method === 'chacha20-poly1305' ? 'chacha20-ietf-poly1305' : method;
    if (SHADOWSOCKS_CIPHERS.indexOf(normalizedMethod) < 0) {
      throw new ProxyParseError(`暂不支持该协议：ss 算法 ${method}`);
    }

    const cfg = createDefaultProxyConfig();
    const cleanedRemark = ProxyURLParser.decodeNodeNameEscapes(remark);
    cfg.name = cleanedRemark.length === 0 ? host : cleanedRemark;
    cfg.protocolType = ProxyProtocolType.Shadowsocks;
    cfg.host = host;
    cfg.port = port;
    cfg.credential = password;
    cfg.ssCipher = normalizedMethod;
    cfg.rawURI = raw;
    return cfg;
  }

  private static parseHTTPProxy(raw: string): ProxyConfig {
    const parsed = ProxyURLParser.parseGenericURI(raw, 443, 'HTTPS 代理');
    const decodedRemark = ProxyURLParser.decodeNodeNameEscapes(parsed.fragment);
    const remark = decodedRemark.length > 0 ? decodedRemark : parsed.host;
    const cfg = createDefaultProxyConfig();
    cfg.name = remark;
    cfg.protocolType = ProxyProtocolType.HttpsConnect;
    cfg.host = parsed.host;
    cfg.port = parsed.port;
    cfg.credential = parsed.password;
    cfg.username = parsed.user;
    cfg.sni = parsed.host;
    cfg.rawURI = raw;
    return cfg;
  }

  private static parseSocks5(raw: string): ProxyConfig {
    const parsed = ProxyURLParser.parseGenericURI(raw, 1080, 'SOCKS5');
    const decodedRemark = ProxyURLParser.decodeNodeNameEscapes(parsed.fragment);
    const remark = decodedRemark.length > 0 ? decodedRemark : parsed.host;
    const cfg = createDefaultProxyConfig();
    cfg.name = remark;
    cfg.protocolType = ProxyProtocolType.Socks5;
    cfg.host = parsed.host;
    cfg.port = parsed.port;
    cfg.credential = parsed.password;
    cfg.username = parsed.user;
    cfg.rawURI = raw;
    return cfg;
  }

  // MARK: - 排序与解码辅助

  static sortNodesForGemini(nodes: ProxyConfig[]): ProxyConfig[] {
    const indexed: IndexedNode[] = [];
    for (let i = 0; i < nodes.length; i++) {
      indexed.push({ index: i, node: nodes[i] });
    }
    indexed.sort((lhs: IndexedNode, rhs: IndexedNode): number => {
      const a = lhs.node;
      const b = rhs.node;
      const aHK = ProxyURLParser.isLikelyHongKongNode(a.name);
      const bHK = ProxyURLParser.isLikelyHongKongNode(b.name);
      if (aHK !== bHK) {
        return aHK ? 1 : -1;
      }
      const aRec = ProxyURLParser.isRecommendedGeminiRegion(a.name);
      const bRec = ProxyURLParser.isRecommendedGeminiRegion(b.name);
      if (aRec !== bRec) {
        return aRec ? -1 : 1;
      }
      return lhs.index - rhs.index;
    });

    const out: ProxyConfig[] = [];
    for (let i = 0; i < indexed.length; i++) {
      out.push(indexed[i].node);
    }
    return out;
  }

  private static splitHostPort(str: string): [string, number] {
    const cleaned = str.trim();
    const colonIdx = cleaned.lastIndexOf(':');
    if (colonIdx < 0) {
      throw new ProxyParseError(`节点格式无法解析：主机与端口格式错误：${str}`);
    }
    const port = ProxyURLParser.parsePortStrict(cleaned.slice(colonIdx + 1));
    if (port === null) {
      throw new ProxyParseError(`节点格式无法解析：主机与端口格式错误：${str}`);
    }
    let host = cleaned.slice(0, colonIdx);
    while (host.startsWith('[')) {
      host = host.slice(1);
    }
    while (host.endsWith(']')) {
      host = host.slice(0, host.length - 1);
    }
    return [host, port];
  }

  private static parsePortStrict(raw: string): number | null {
    const trimmed = raw.trim();
    if (!/^\d+$/.test(trimmed)) {
      return null;
    }
    const val = Number.parseInt(trimmed, 10);
    if (Number.isNaN(val) || val <= 0 || val > 65535) {
      return null;
    }
    return val;
  }

  private static safePercentDecode(text: string): string {
    try {
      return decodeURIComponent(text);
    } catch (_) {
      return text;
    }
  }

  static decodeBase64Flexible(raw: string): string | null {
    let clean = raw
      .replace(/-/g, '+')
      .replace(/_/g, '/')
      .replace(/\r/g, '')
      .replace(/\n/g, '')
      .trim();
    if (clean.length === 0) {
      return null;
    }
    const remainder = clean.length % 4;
    if (remainder === 1) {
      return null;
    }
    if (remainder > 0) {
      clean += '='.repeat(4 - remainder);
    }
    if (!/^[A-Za-z0-9+/]+={0,2}$/.test(clean)) {
      return null;
    }

    const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
    const bytes: number[] = [];
    for (let i = 0; i < clean.length; i += 4) {
      const c0 = alphabet.indexOf(clean.charAt(i));
      const c1 = alphabet.indexOf(clean.charAt(i + 1));
      const ch2 = clean.charAt(i + 2);
      const ch3 = clean.charAt(i + 3);
      const c2 = ch2 === '=' ? 0 : alphabet.indexOf(ch2);
      const c3 = ch3 === '=' ? 0 : alphabet.indexOf(ch3);
      if (c0 < 0 || c1 < 0 || (ch2 !== '=' && c2 < 0) || (ch3 !== '=' && c3 < 0)) {
        return null;
      }
      if (ch2 === '=' && ch3 !== '=') {
        return null;
      }
      bytes.push((c0 << 2) | (c1 >> 4));
      if (ch2 !== '=') {
        bytes.push(((c1 & 0x0f) << 4) | (c2 >> 2));
      }
      if (ch3 !== '=') {
        bytes.push(((c2 & 0x03) << 6) | c3);
      }
    }

    return ProxyURLParser.decodeUtf8Strict(bytes);
  }

  private static decodeUtf8Strict(bytes: number[]): string | null {
    let out = '';
    let i = 0;
    while (i < bytes.length) {
      const b0 = bytes[i];
      if (b0 <= 0x7f) {
        out += String.fromCharCode(b0);
        i++;
      } else if ((b0 & 0xe0) === 0xc0) {
        if (i + 1 >= bytes.length) {
          return null;
        }
        const b1 = bytes[i + 1];
        if ((b1 & 0xc0) !== 0x80) {
          return null;
        }
        const cp = ((b0 & 0x1f) << 6) | (b1 & 0x3f);
        if (cp < 0x80) {
          return null;
        }
        out += String.fromCharCode(cp);
        i += 2;
      } else if ((b0 & 0xf0) === 0xe0) {
        if (i + 2 >= bytes.length) {
          return null;
        }
        const b1 = bytes[i + 1];
        const b2 = bytes[i + 2];
        if ((b1 & 0xc0) !== 0x80 || (b2 & 0xc0) !== 0x80) {
          return null;
        }
        const cp = ((b0 & 0x0f) << 12) | ((b1 & 0x3f) << 6) | (b2 & 0x3f);
        if (cp < 0x800 || (cp >= 0xd800 && cp <= 0xdfff)) {
          return null;
        }
        out += String.fromCharCode(cp);
        i += 3;
      } else if ((b0 & 0xf8) === 0xf0) {
        if (i + 3 >= bytes.length) {
          return null;
        }
        const b1 = bytes[i + 1];
        const b2 = bytes[i + 2];
        const b3 = bytes[i + 3];
        if ((b1 & 0xc0) !== 0x80 || (b2 & 0xc0) !== 0x80 || (b3 & 0xc0) !== 0x80) {
          return null;
        }
        const cp = ((b0 & 0x07) << 18) | ((b1 & 0x3f) << 12) | ((b2 & 0x3f) << 6) | (b3 & 0x3f);
        if (cp < 0x10000 || cp > 0x10ffff) {
          return null;
        }
        const adj = cp - 0x10000;
        out += String.fromCharCode(0xd800 + (adj >> 10), 0xdc00 + (adj & 0x3ff));
        i += 4;
      } else {
        return null;
      }
    }
    return out;
  }
}
