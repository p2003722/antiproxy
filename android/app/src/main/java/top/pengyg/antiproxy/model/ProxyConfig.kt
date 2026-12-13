package top.pengyg.antiproxy.model

import org.json.JSONObject

/**
 * 支持的内置代理协议类型（底层通过静态 Xray 核心支持 VLESS Reality / Vision / VMess / Trojan / SS / HTTPS / SOCKS5）
 */
enum class ProxyProtocolType(val rawValue: String, val displayName: String) {
    Direct("direct", "系统直连"),
    VLESS("vless", "VLESS"),
    VMess("vmess", "VMess"),
    Trojan("trojan", "Trojan"),
    Shadowsocks("shadowsocks", "Shadowsocks"),
    HttpsConnect("https", "HTTPS 代理"),
    Socks5("socks5", "SOCKS5");

    companion object {
        fun fromRaw(raw: String?): ProxyProtocolType {
            if (raw.isNullOrEmpty()) return Direct
            return entries.firstOrNull { it.rawValue == raw } ?: Direct
        }
    }
}

val ALL_PROXY_PROTOCOLS: List<ProxyProtocolType> = ProxyProtocolType.entries.toList()

fun requiresLocalTunnel(type: ProxyProtocolType): Boolean = type != ProxyProtocolType.Direct

/**
 * Shadowsocks 主流加密算法（含 AEAD 与 2022）
 */
val SHADOWSOCKS_CIPHERS: List<String> = listOf(
    "aes-256-gcm",
    "aes-128-gcm",
    "chacha20-ietf-poly1305",
    "2022-blake3-aes-128-gcm",
    "2022-blake3-aes-256-gcm",
    "2022-blake3-chacha20-poly1305"
)

/**
 * 单条代理节点配置模型
 */
data class ProxyConfig(
    val name: String = "默认节点",
    val protocolType: ProxyProtocolType = ProxyProtocolType.Direct,
    val host: String = "",
    val port: Int = 443,
    val credential: String = "",
    val username: String = "",
    val sni: String = "",
    val allowInsecureTLS: Boolean = false,
    val ssCipher: String = "aes-256-gcm",
    val network: String = "tcp",
    val security: String = "",
    val flow: String = "",
    val realityPublicKey: String = "",
    val realityShortId: String = "",
    val fingerprint: String = "chrome",
    val transportPath: String = "",
    val transportHost: String = "",
    val vmessSecurity: String = "auto",
    val rawURI: String = ""
) {
    val isConfigured: Boolean
        get() = protocolType == ProxyProtocolType.Direct ||
            (host.trim().isNotEmpty() && port in 1..65535)

    fun protocolBadgeText(): String {
        if (protocolType == ProxyProtocolType.VLESS &&
            (security == "reality" || realityPublicKey.isNotEmpty())
        ) {
            return "Reality"
        }
        val label = protocolType.displayName
        return if (network.isNotEmpty() && network != "tcp") {
            "$label+${network.uppercase()}"
        } else {
            label
        }
    }

    fun summaryText(): String {
        if (protocolType == ProxyProtocolType.Direct) {
            return "系统网络直连"
        }
        val displayName = name.ifEmpty { "$host:$port" }
        return "$displayName · ${protocolBadgeText()}"
    }

    fun nodeKey(): String = listOf(
        protocolType.rawValue,
        host,
        port.toString(),
        credential,
        name,
        network,
        transportPath,
        security
    ).joinToString("|")

    fun toJson(): JSONObject = JSONObject().apply {
        put("name", name)
        put("protocolType", protocolType.rawValue)
        put("host", host)
        put("port", port)
        put("credential", credential)
        put("username", username)
        put("sni", sni)
        put("allowInsecureTLS", allowInsecureTLS)
        put("ssCipher", ssCipher)
        put("network", network)
        put("security", security)
        put("flow", flow)
        put("realityPublicKey", realityPublicKey)
        put("realityShortId", realityShortId)
        put("fingerprint", fingerprint)
        put("transportPath", transportPath)
        put("transportHost", transportHost)
        put("vmessSecurity", vmessSecurity)
        put("rawURI", rawURI)
    }

    companion object {
        fun fromJson(obj: JSONObject?): ProxyConfig {
            if (obj == null) return ProxyConfig()
            val rawPort = obj.optInt("port", 443)
            val safePort = if (rawPort in 1..65535) rawPort else 443
            return ProxyConfig(
                name = obj.optString("name", "默认节点"),
                protocolType = ProxyProtocolType.fromRaw(obj.optString("protocolType", "")),
                host = obj.optString("host", ""),
                port = safePort,
                credential = obj.optString("credential", ""),
                username = obj.optString("username", ""),
                sni = obj.optString("sni", ""),
                allowInsecureTLS = obj.optBoolean("allowInsecureTLS", false),
                ssCipher = obj.optString("ssCipher", "aes-256-gcm").ifEmpty { "aes-256-gcm" },
                network = obj.optString("network", "tcp").ifEmpty { "tcp" },
                security = obj.optString("security", ""),
                flow = obj.optString("flow", ""),
                realityPublicKey = obj.optString("realityPublicKey", ""),
                realityShortId = obj.optString("realityShortId", ""),
                fingerprint = obj.optString("fingerprint", "chrome").ifEmpty { "chrome" },
                transportPath = obj.optString("transportPath", ""),
                transportHost = obj.optString("transportHost", ""),
                vmessSecurity = obj.optString("vmessSecurity", "auto").ifEmpty { "auto" },
                rawURI = obj.optString("rawURI", "")
            )
        }
    }
}
