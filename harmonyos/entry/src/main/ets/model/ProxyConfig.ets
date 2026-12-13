/**
 * 支持的内置代理协议类型（底层集成官方 Xray-core 支持 Reality / Vision / WS / gRPC / HTTPS / SOCKS5 全协议）
 */
export enum ProxyProtocolType {
  Direct = 'direct',
  VLESS = 'vless',
  VMess = 'vmess',
  Trojan = 'trojan',
  Shadowsocks = 'shadowsocks',
  HttpsConnect = 'https',
  Socks5 = 'socks5'
}

export const ALL_PROXY_PROTOCOLS: ProxyProtocolType[] = [
  ProxyProtocolType.Direct,
  ProxyProtocolType.VLESS,
  ProxyProtocolType.VMess,
  ProxyProtocolType.Trojan,
  ProxyProtocolType.Shadowsocks,
  ProxyProtocolType.HttpsConnect,
  ProxyProtocolType.Socks5
];

export function protocolDisplayName(type: ProxyProtocolType): string {
  switch (type) {
    case ProxyProtocolType.Direct:
      return '系统直连';
    case ProxyProtocolType.VLESS:
      return 'VLESS';
    case ProxyProtocolType.VMess:
      return 'VMess';
    case ProxyProtocolType.Trojan:
      return 'Trojan';
    case ProxyProtocolType.Shadowsocks:
      return 'Shadowsocks';
    case ProxyProtocolType.HttpsConnect:
      return 'HTTPS 代理';
    case ProxyProtocolType.Socks5:
      return 'SOCKS5';
  }
}

/**
 * 鸿蒙端所有非直连协议统一通过本地 Xray HTTP 入站隧道转发，避免 ArkWeb ProxyController 鉴权与 SOCKS5 兼容性差异
 */
export function requiresLocalTunnel(type: ProxyProtocolType): boolean {
  return type !== ProxyProtocolType.Direct;
}

/**
 * Shadowsocks 支持的主流 AEAD 与 2022 加密算法
 */
export const SHADOWSOCKS_CIPHERS: string[] = [
  'aes-256-gcm',
  'aes-128-gcm',
  'chacha20-ietf-poly1305',
  '2022-blake3-aes-128-gcm',
  '2022-blake3-aes-256-gcm',
  '2022-blake3-chacha20-poly1305'
];

/**
 * 代理节点完整配置（全兼容 VLESS Reality / Vision、VMess、Trojan、SS、WS/gRPC、HTTPS、SOCKS5）
 */
export interface ProxyConfig {
  name: string;
  protocolType: ProxyProtocolType;
  host: string;
  port: number;
  credential: string;
  username: string;
  sni: string;
  allowInsecureTLS: boolean;
  ssCipher: string;
  network: string;
  security: string;
  flow: string;
  realityPublicKey: string;
  realityShortId: string;
  fingerprint: string;
  transportPath: string;
  transportHost: string;
  vmessSecurity: string;
  rawURI: string;
}

export function createDefaultProxyConfig(): ProxyConfig {
  return {
    name: '默认节点',
    protocolType: ProxyProtocolType.Direct,
    host: '',
    port: 443,
    credential: '',
    username: '',
    sni: '',
    allowInsecureTLS: false,
    ssCipher: 'aes-256-gcm',
    network: 'tcp',
    security: '',
    flow: '',
    realityPublicKey: '',
    realityShortId: '',
    fingerprint: 'chrome',
    transportPath: '',
    transportHost: '',
    vmessSecurity: 'auto',
    rawURI: ''
  };
}

export function cloneProxyConfig(src: ProxyConfig): ProxyConfig {
  return {
    name: src.name,
    protocolType: src.protocolType,
    host: src.host,
    port: src.port,
    credential: src.credential,
    username: src.username,
    sni: src.sni,
    allowInsecureTLS: src.allowInsecureTLS,
    ssCipher: src.ssCipher,
    network: src.network,
    security: src.security,
    flow: src.flow,
    realityPublicKey: src.realityPublicKey,
    realityShortId: src.realityShortId,
    fingerprint: src.fingerprint,
    transportPath: src.transportPath,
    transportHost: src.transportHost,
    vmessSecurity: src.vmessSecurity,
    rawURI: src.rawURI
  };
}

export function normalizeLoadedProxyConfig(raw: Partial<ProxyConfig>): ProxyConfig {
  const def = createDefaultProxyConfig();
  return {
    name: typeof raw.name === 'string' ? raw.name : def.name,
    protocolType: isValidProtocolType(raw.protocolType) ? raw.protocolType as ProxyProtocolType : def.protocolType,
    host: typeof raw.host === 'string' ? raw.host : def.host,
    port: typeof raw.port === 'number' && raw.port > 0 && raw.port <= 65535 ? Math.floor(raw.port) : def.port,
    credential: typeof raw.credential === 'string' ? raw.credential : def.credential,
    username: typeof raw.username === 'string' ? raw.username : def.username,
    sni: typeof raw.sni === 'string' ? raw.sni : def.sni,
    allowInsecureTLS: typeof raw.allowInsecureTLS === 'boolean' ? raw.allowInsecureTLS : def.allowInsecureTLS,
    ssCipher: typeof raw.ssCipher === 'string' && raw.ssCipher.length > 0 ? raw.ssCipher : def.ssCipher,
    network: typeof raw.network === 'string' && raw.network.length > 0 ? raw.network : def.network,
    security: typeof raw.security === 'string' ? raw.security : def.security,
    flow: typeof raw.flow === 'string' ? raw.flow : def.flow,
    realityPublicKey: typeof raw.realityPublicKey === 'string' ? raw.realityPublicKey : def.realityPublicKey,
    realityShortId: typeof raw.realityShortId === 'string' ? raw.realityShortId : def.realityShortId,
    fingerprint: typeof raw.fingerprint === 'string' && raw.fingerprint.length > 0 ? raw.fingerprint : def.fingerprint,
    transportPath: typeof raw.transportPath === 'string' ? raw.transportPath : def.transportPath,
    transportHost: typeof raw.transportHost === 'string' ? raw.transportHost : def.transportHost,
    vmessSecurity: typeof raw.vmessSecurity === 'string' && raw.vmessSecurity.length > 0 ? raw.vmessSecurity : def.vmessSecurity,
    rawURI: typeof raw.rawURI === 'string' ? raw.rawURI : def.rawURI
  };
}

function isValidProtocolType(value: ProxyProtocolType | undefined): boolean {
  if (!value) {
    return false;
  }
  for (let i = 0; i < ALL_PROXY_PROTOCOLS.length; i++) {
    if (ALL_PROXY_PROTOCOLS[i] === value) {
      return true;
    }
  }
  return false;
}

export function isProxyConfigured(config: ProxyConfig): boolean {
  if (config.protocolType === ProxyProtocolType.Direct) {
    return true;
  }
  return config.host.trim().length > 0 && config.port > 0 && config.port <= 65535;
}

export function protocolBadgeText(config: ProxyConfig): string {
  if (config.protocolType === ProxyProtocolType.VLESS &&
    (config.security === 'reality' || config.realityPublicKey.length > 0)) {
    return 'Reality';
  }
  const label = protocolDisplayName(config.protocolType);
  if (config.network.length > 0 && config.network !== 'tcp') {
    return `${label}+${config.network.toUpperCase()}`;
  }
  return label;
}

export function proxySummaryText(config: ProxyConfig): string {
  if (config.protocolType === ProxyProtocolType.Direct) {
    return '系统网络直连';
  }
  const displayName = config.name.length === 0 ? `${config.host}:${config.port}` : config.name;
  return `${displayName} · ${protocolBadgeText(config)}`;
}

/**
 * 唯一节点键，用于替代 Swift 中 ProxyConfig 作为 Dictionary Key
 */
export function proxyNodeKey(config: ProxyConfig): string {
  return [
    config.protocolType,
    config.host,
    config.port.toString(),
    config.credential,
    config.name,
    config.network,
    config.transportPath,
    config.security
  ].join('|');
}
