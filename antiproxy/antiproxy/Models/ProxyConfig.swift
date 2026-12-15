import Foundation

/// 支持的内置代理协议类型（底层集成官方 Xray-core 支持 Reality / Vision / WS / gRPC 全协议）
nonisolated enum ProxyProtocolType: String, Codable, CaseIterable, Identifiable, Sendable {
    case direct = "系统直连"
    case vless = "VLESS"
    case vmess = "VMess"
    case trojan = "Trojan"
    case shadowsocks = "Shadowsocks"
    case httpsConnect = "HTTPS 代理"
    case socks5 = "SOCKS5"

    var id: String { rawValue }

    /// 是否通过内置 Xray 核心在本地回环建立加密隧道
    var requiresLocalTunnel: Bool {
        switch self {
        case .vless, .vmess, .trojan, .shadowsocks:
            return true
        case .direct, .httpsConnect, .socks5:
            return false
        }
    }
}

/// Shadowsocks 支持的主流 AEAD 与 2022 加密算法
nonisolated enum ShadowsocksCipher: String, Codable, CaseIterable, Identifiable, Sendable {
    case aes256GCM = "aes-256-gcm"
    case aes128GCM = "aes-128-gcm"
    case chacha20Poly1305 = "chacha20-ietf-poly1305"
    case blake3AES128GCM = "2022-blake3-aes-128-gcm"
    case blake3AES256GCM = "2022-blake3-aes-256-gcm"
    case blake3ChaCha20Poly1305 = "2022-blake3-chacha20-poly1305"

    var id: String { rawValue }

    var keyByteCount: Int {
        switch self {
        case .aes128GCM, .blake3AES128GCM: return 16
        case .aes256GCM, .chacha20Poly1305, .blake3AES256GCM, .blake3ChaCha20Poly1305: return 32
        }
    }

    var saltByteCount: Int { keyByteCount }
}

/// 代理节点完整配置（全兼容 VLESS Reality / Vision、VMess、Trojan、SS、WS/gRPC、HTTPS、SOCKS5）
nonisolated struct ProxyConfig: Codable, Equatable, Hashable, Sendable {
    var name: String = "默认节点"
    var protocolType: ProxyProtocolType = .direct
    var host: String = ""
    var port: UInt16 = 443
    /// 密码（Trojan / SS / SOCKS5 / HTTPS 密码）或 UUID（VLESS / VMess）
    var credential: String = ""
    /// 用户名（HTTPS / SOCKS5 可选鉴权）
    var username: String = ""
    /// TLS / Reality SNI 域名
    var sni: String = ""
    /// 是否跳过后端证书校验
    var allowInsecureTLS: Bool = false
    /// Shadowsocks 加密方式
    var ssCipher: ShadowsocksCipher = .aes256GCM
    /// 传输层协议：tcp / ws / grpc / httpupgrade
    var network: String = "tcp"
    /// 安全层类型："" / "none" / "tls" / "reality"
    var security: String = ""
    /// XTLS 流控（如 xtls-rprx-vision）
    var flow: String = ""
    /// Reality 服务端公钥 (pbk)
    var realityPublicKey: String = ""
    /// Reality 短标识 (sid)
    var realityShortId: String = ""
    /// uTLS 客户端指纹（默认 chrome）
    var fingerprint: String = "chrome"
    /// WebSocket Path 或 gRPC serviceName
    var transportPath: String = ""
    /// WebSocket Host 请求头
    var transportHost: String = ""
    /// VMess alterId / security
    var vmessSecurity: String = "auto"
    /// 原始分享链接备份
    var rawURI: String = ""

    var isConfigured: Bool {
        if protocolType == .direct { return true }
        return !host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && port > 0
    }

    var protocolBadgeText: String {
        if protocolType == .vless && (security == "reality" || !realityPublicKey.isEmpty) {
            return "Reality"
        }
        if network != "tcp" && !network.isEmpty {
            return "\(protocolType.rawValue)+\(network.uppercased())"
        }
        return protocolType.rawValue
    }

    var summaryText: String {
        switch protocolType {
        case .direct:
            return "系统网络直连"
        default:
            let displayName = name.isEmpty ? "\(host):\(port)" : name
            return "\(displayName) · \(protocolBadgeText)"
        }
    }

    /// 稳定的节点唯一标识键（用于延迟映射、去重与节点比较）
    var nodeKey: String {
        "\(protocolType.rawValue)|\(host)|\(port)|\(credential)|\(network)|\(security)|\(sni)|\(realityPublicKey)"
    }
}
