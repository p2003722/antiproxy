package top.pengyg.antiproxy.parser

import org.json.JSONObject
import top.pengyg.antiproxy.model.ProxyConfig
import top.pengyg.antiproxy.model.ProxyProtocolType
import top.pengyg.antiproxy.model.SHADOWSOCKS_CIPHERS
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.nio.charset.CodingErrorAction
import java.nio.charset.StandardCharsets
import java.util.Base64

class ProxyParseError(message: String) : Exception(message)

private data class ParsedGenericURI(
    val scheme: String,
    val user: String,
    val password: String,
    val host: String,
    val port: Int,
    val hasExplicitPort: Boolean,
    val query: Map<String, String>,
    val fragment: String
)

/**
 * 全协议节点链接与 Clash YAML / Base64 订阅解析器（1:1 对齐 iOS / HarmonyOS 实现）
 */
object ProxyURLParser {

    fun isLikelyHongKongNode(name: String): Boolean {
        val lower = name.lowercase()
        return lower.contains("香港") ||
            lower.contains("hk") ||
            lower.contains("hong kong") ||
            lower.contains("hongkong") ||
            name.contains("\uD83C\uDDED\uD83C\uDDF0")
    }

    fun isRecommendedGeminiRegion(name: String): Boolean {
        val lower = name.lowercase()
        val keywords = listOf(
            "美国", "美西", "俄勒冈", "洛杉矶", "圣何塞", "西雅图", "us", "united states",
            "日本", "东京", "大阪", "jp", "japan",
            "新加坡", "狮城", "sg", "singapore",
            "台湾", "台北", "彰化", "tw", "taiwan",
            "gemini", "ai",
            "\uD83C\uDDFA\uD83C\uDDF8", "\uD83C\uDDEF\uD83C\uDDF5", "\uD83C\uDDF8\uD83C\uDDEC", "\uD83C\uDDF9\uD83C\uDDFC"
        )
        return keywords.any { lower.contains(it) }
    }

    /**
     * 解析单条或多行 Base64 / Clash YAML 订阅中的所有有效节点，并按 Gemini 区域策略排序
     */
    fun parseMultipleNodes(rawText: String): List<ProxyConfig> {
        val trimmed = rawText.trim()
        if (trimmed.isEmpty()) return emptyList()

        val decoded = decodeBase64Flexible(trimmed)
        val candidate = decoded ?: trimmed

        if (candidate.contains("proxies:")) {
            val clashNodes = parseClashYAMLProxies(candidate)
            if (clashNodes.isNotEmpty()) {
                return sortNodesForGemini(clashNodes)
            }
        }

        val configs = mutableListOf<ProxyConfig>()
        val lines = candidate.split(Regex("\\r?\\n"))
        for (rawLine in lines) {
            val line = rawLine.trim()
            if (line.isEmpty() || line.startsWith("#")) continue
            try {
                configs.add(parseSingleURI(line))
            } catch (_: Throwable) {
                // 跳过单行非节点文本或暂不支持的协议
            }
        }
        return sortNodesForGemini(configs)
    }

    /**
     * 解析单条分享链接（vless://, vmess://, trojan://, ss://, https://, socks5://）
     */
    fun parseSingleURI(uriString: String): ProxyConfig {
        val raw = uriString.trim()
        if (raw.isEmpty()) {
            throw ProxyParseError("粘贴内容为空")
        }
        val schemeIdx = raw.indexOf("://")
        if (schemeIdx < 0) {
            throw ProxyParseError("节点格式无法解析：缺少协议头")
        }
        return when (val scheme = raw.substring(0, schemeIdx).lowercase()) {
            "vless" -> parseVLESS(raw)
            "vmess" -> parseVMess(raw)
            "trojan" -> parseTrojan(raw)
            "ss" -> parseShadowsocks(raw)
            "https", "http" -> parseHTTPProxy(raw)
            "socks5", "socks" -> parseSocks5(raw)
            else -> throw ProxyParseError("暂不支持该协议：$scheme")
        }
    }

    // MARK: - Clash YAML 解析（支持多行块状嵌套及单行流式字典）

    private fun parseClashYAMLProxies(yaml: String): List<ProxyConfig> {
        val results = mutableListOf<ProxyConfig>()
        var inProxiesSection = false
        var currentBlock: MutableMap<String, String>? = null
        var blockBaseIndent = -1
        var activeSubblockName = ""
        var subblockIndent = -1

        fun flushBlock() {
            currentBlock?.let { block ->
                buildConfigFromClashMap(block)?.let { results.add(it) }
            }
        }

        val lines = yaml.split(Regex("\\r?\\n"))
        for (rawLine in lines) {
            val trimmed = rawLine.trim()
            if (trimmed.isEmpty() || trimmed.startsWith("#")) continue

            val leadingSpaces = countLeadingSpaces(rawLine)
            if (!inProxiesSection) {
                if (leadingSpaces == 0 && (trimmed == "proxies:" || trimmed.startsWith("proxies:"))) {
                    inProxiesSection = true
                }
                continue
            }

            if (leadingSpaces == 0 && !trimmed.startsWith("-")) {
                flushBlock()
                currentBlock = null
                break
            }

            if (trimmed.startsWith("- {") && trimmed.endsWith("}")) {
                flushBlock()
                currentBlock = null
                blockBaseIndent = -1
                activeSubblockName = ""
                subblockIndent = -1

                val inlineMap = parseInlineYAMLDict(trimmed.substring(2))
                buildConfigFromClashMap(inlineMap)?.let { results.add(it) }
                continue
            }

            if (trimmed.startsWith("-")) {
                flushBlock()
                val newMap = mutableMapOf<String, String>()
                val afterDash = trimmed.substring(1).trim()
                if (afterDash.isNotEmpty()) {
                    splitYAMLKeyValue(afterDash)?.let { (k, v) -> newMap[k] = v }
                }
                currentBlock = newMap
                blockBaseIndent = -1
                activeSubblockName = ""
                subblockIndent = -1
                continue
            }

            val block = currentBlock ?: continue
            if (blockBaseIndent < 0) {
                blockBaseIndent = leadingSpaces
            }
            if (blockBaseIndent >= 0 && leadingSpaces <= blockBaseIndent) {
                activeSubblockName = ""
                subblockIndent = -1
            }

            val kv = splitYAMLKeyValue(trimmed) ?: continue
            val key = kv.first
            val valStr = kv.second
            if (activeSubblockName.isNotEmpty() && blockBaseIndent >= 0 && leadingSpaces > blockBaseIndent) {
                if (valStr.isEmpty()) {
                    subblockIndent = leadingSpaces
                    activeSubblockName = "$activeSubblockName.$key"
                } else {
                    if (subblockIndent >= 0 && leadingSpaces <= subblockIndent && activeSubblockName.contains('.')) {
                        val dotIdx = activeSubblockName.indexOf('.')
                        val parentSub = if (dotIdx >= 0) activeSubblockName.substring(0, dotIdx) else activeSubblockName
                        activeSubblockName = parentSub
                        block["$parentSub.$key"] = valStr
                    } else {
                        block["$activeSubblockName.$key"] = valStr
                    }
                }
            } else if (valStr.isEmpty()) {
                activeSubblockName = key
                subblockIndent = -1
                block["__has_$key"] = "true"
            } else {
                block[key] = valStr
            }
        }

        flushBlock()
        return results
    }

    private fun countLeadingSpaces(line: String): Int {
        var count = 0
        for (ch in line) {
            if (ch == ' ' || ch == '\t') count++ else break
        }
        return count
    }

    private fun parseInlineYAMLDict(text: String): MutableMap<String, String> {
        val out = mutableMapOf<String, String>()
        var inner = text.trim()
        if (inner.startsWith("{") && inner.endsWith("}")) {
            inner = inner.substring(1, inner.length - 1)
        }

        val tokens = mutableListOf<String>()
        val current = StringBuilder()
        var braceDepth = 0
        var inQuotes = false
        var quoteChar = '"'
        var escaped = false

        for (ch in inner) {
            when {
                inQuotes -> {
                    current.append(ch)
                    if (escaped) {
                        escaped = false
                    } else if (ch == '\\' && quoteChar == '"') {
                        escaped = true
                    } else if (ch == quoteChar) {
                        inQuotes = false
                    }
                }
                ch == '"' || ch == '\'' -> {
                    inQuotes = true
                    quoteChar = ch
                    current.append(ch)
                }
                ch == '{' -> {
                    braceDepth++
                    current.append(ch)
                }
                ch == '}' -> {
                    braceDepth = maxOf(0, braceDepth - 1)
                    current.append(ch)
                }
                ch == ',' && braceDepth == 0 -> {
                    tokens.add(current.toString())
                    current.clear()
                }
                else -> current.append(ch)
            }
        }
        if (current.isNotEmpty()) {
            tokens.add(current.toString())
        }

        for (token in tokens) {
            val colon = token.indexOf(':')
            if (colon < 0) continue
            val key = token.substring(0, colon).trim().lowercase()
            val rawVal = token.substring(colon + 1).trim()
            if (rawVal.startsWith("{") && rawVal.endsWith("}")) {
                out["__has_$key"] = "true"
                val sub = parseInlineYAMLDict(rawVal)
                for ((sk, sv) in sub) {
                    out["$key.$sk"] = sv
                }
            } else {
                out[key] = stripSurroundingQuotes(rawVal)
            }
        }
        return out
    }

    private fun buildConfigFromClashMap(kv: Map<String, String>): ProxyConfig? {
        val type = kv["type"]?.lowercase() ?: return null
        val server = kv["server"]?.takeIf { it.isNotEmpty() } ?: return null
        val port = parsePortStrict(kv["port"] ?: return null) ?: return null

        val name = decodeNodeNameEscapes(kv["name"] ?: "").takeIf { it.isNotEmpty() } ?: server
        val network = kv["network"]?.takeIf { it.isNotEmpty() }?.lowercase() ?: "tcp"
        val fingerprint = kv["client-fingerprint"] ?: kv["fingerprint"] ?: "chrome"
        val sni = kv["servername"] ?: kv["sni"] ?: server
        val skipVerify = kv["skip-cert-verify"]?.lowercase() == "true"
        val pubKey = kv["reality-opts.public-key"] ?: ""
        val shortId = kv["reality-opts.short-id"] ?: ""
        val wsPath = kv["ws-opts.path"] ?: kv["grpc-opts.grpc-service-name"] ?: ""
        val wsHost = kv["ws-opts.headers.host"] ?: sni

        return when (type) {
            "vless" -> {
                val uuid = kv["uuid"]?.takeIf { it.isNotEmpty() } ?: return null
                val isReality = pubKey.isNotEmpty() || kv["__has_reality-opts"] == "true"
                val tlsEnabled = kv["tls"]?.lowercase() == "true" || isReality
                val security = when {
                    isReality -> "reality"
                    tlsEnabled -> "tls"
                    else -> "none"
                }
                ProxyConfig(
                    name = name,
                    protocolType = ProxyProtocolType.VLESS,
                    host = server,
                    port = port,
                    credential = uuid,
                    sni = sni,
                    allowInsecureTLS = skipVerify,
                    network = network,
                    security = security,
                    flow = kv["flow"] ?: "",
                    realityPublicKey = pubKey,
                    realityShortId = shortId,
                    fingerprint = fingerprint,
                    transportPath = wsPath,
                    transportHost = wsHost
                )
            }

            "vmess" -> {
                val uuid = kv["uuid"]?.takeIf { it.isNotEmpty() } ?: return null
                val tlsEnabled = kv["tls"]?.lowercase() == "true"
                ProxyConfig(
                    name = name,
                    protocolType = ProxyProtocolType.VMess,
                    host = server,
                    port = port,
                    credential = uuid,
                    sni = sni,
                    allowInsecureTLS = skipVerify,
                    network = network,
                    security = if (tlsEnabled) "tls" else "none",
                    fingerprint = fingerprint,
                    transportPath = wsPath,
                    transportHost = wsHost,
                    vmessSecurity = kv["cipher"]?.takeIf { it.isNotEmpty() } ?: "auto"
                )
            }

            "trojan" -> {
                val password = kv["password"] ?: return null
                val isReality = pubKey.isNotEmpty()
                ProxyConfig(
                    name = name,
                    protocolType = ProxyProtocolType.Trojan,
                    host = server,
                    port = port,
                    credential = password,
                    sni = sni,
                    allowInsecureTLS = skipVerify,
                    network = network,
                    security = if (isReality) "reality" else "tls",
                    realityPublicKey = pubKey,
                    realityShortId = shortId,
                    fingerprint = fingerprint,
                    transportPath = wsPath,
                    transportHost = wsHost
                )
            }

            "ss" -> {
                if (kv.containsKey("plugin") || kv["__has_plugin-opts"] == "true") return null
                val rawCipher = kv["cipher"] ?: return null
                val password = kv["password"] ?: return null
                val lower = rawCipher.lowercase()
                val normalizedCipher = if (lower == "chacha20-poly1305") "chacha20-ietf-poly1305" else lower
                if (!SHADOWSOCKS_CIPHERS.contains(normalizedCipher)) return null
                ProxyConfig(
                    name = name,
                    protocolType = ProxyProtocolType.Shadowsocks,
                    host = server,
                    port = port,
                    credential = password,
                    ssCipher = normalizedCipher
                )
            }

            "socks5" -> ProxyConfig(
                name = name,
                protocolType = ProxyProtocolType.Socks5,
                host = server,
                port = port,
                credential = kv["password"] ?: "",
                username = kv["username"] ?: ""
            )

            "http" -> {
                if (kv["tls"]?.lowercase() != "true") return null
                ProxyConfig(
                    name = name,
                    protocolType = ProxyProtocolType.HttpsConnect,
                    host = server,
                    port = port,
                    credential = kv["password"] ?: "",
                    username = kv["username"] ?: "",
                    sni = sni,
                    allowInsecureTLS = skipVerify
                )
            }

            else -> null
        }
    }

    private fun splitYAMLKeyValue(line: String): Pair<String, String>? {
        val colonIdx = line.indexOf(':')
        if (colonIdx < 0) return null
        val key = line.substring(0, colonIdx).trim().lowercase()
        if (key.isEmpty()) return null
        var valStr = line.substring(colonIdx + 1).trim()
        if (!valStr.startsWith("\"") && !valStr.startsWith("'")) {
            val hashIdx = valStr.indexOf(" #")
            if (hashIdx >= 0) {
                valStr = valStr.substring(0, hashIdx).trim()
            }
        }
        return key to stripSurroundingQuotes(valStr)
    }

    private fun stripSurroundingQuotes(text: String): String {
        val s = text.trim()
        if (s.length >= 2 && s.startsWith("\"") && s.endsWith("\"")) {
            return unescapeYAMLDoubleQuoted(s.substring(1, s.length - 1))
        }
        if (s.length >= 2 && s.startsWith("'") && s.endsWith("'")) {
            return s.substring(1, s.length - 1).replace("''", "'")
        }
        return s
    }

    /**
     * 解码 YAML 双引号字符串中的 Unicode（\UXXXXXXXX / \u{...} / \uXXXX / \xXX）及常见控制字符转义
     */
    private fun unescapeYAMLDoubleQuoted(text: String): String {
        if (!text.contains('\\')) return text
        val out = StringBuilder(text.length)
        var i = 0
        while (i < text.length) {
            if (text[i] == '\\' && i + 1 < text.length) {
                val unicodeConsumed = appendDecodedBackslashUnicode(text, i, out, allowHexByte = true, allowDoubleSlash = false)
                if (unicodeConsumed > 0) {
                    i += unicodeConsumed
                    continue
                }
                val esc = text[i + 1]
                when (esc) {
                    '"' -> out.append('"')
                    '\\' -> out.append('\\')
                    '/' -> out.append('/')
                    'n' -> out.append('\n')
                    'r' -> out.append('\r')
                    't' -> out.append('\t')
                    else -> {
                        out.append('\\')
                        out.append(esc)
                    }
                }
                i += 2
            } else {
                out.append(text[i])
                i++
            }
        }
        return out.toString()
    }

    /**
     * 统一解码节点名称中的各类 Emoji / Unicode 转义（\UXXXXXXXX、\\UXXXXXXXX、\u{...}、\uXXXX、HTML 数字实体）
     */
    fun decodeNodeNameEscapes(text: String): String {
        if (!text.contains('\\') && !text.contains("&#")) return text
        val out = StringBuilder(text.length)
        var i = 0
        while (i < text.length) {
            if (text[i] == '\\') {
                val consumed = appendDecodedBackslashUnicode(text, i, out, allowHexByte = false, allowDoubleSlash = true)
                if (consumed > 0) {
                    i += consumed
                    continue
                }
            } else if (text[i] == '&' && i + 3 < text.length && text[i + 1] == '#') {
                val consumed = appendDecodedHtmlEntity(text, i, out)
                if (consumed > 0) {
                    i += consumed
                    continue
                }
            }
            out.append(text[i])
            i++
        }
        return out.toString()
    }

    private fun appendDecodedBackslashUnicode(
        text: String,
        backslashIndex: Int,
        out: StringBuilder,
        allowHexByte: Boolean,
        allowDoubleSlash: Boolean
    ): Int {
        var prefixLen = 1
        if (allowDoubleSlash && backslashIndex + 1 < text.length && text[backslashIndex + 1] == '\\') {
            prefixLen = 2
        }
        val tagIdx = backslashIndex + prefixLen
        if (tagIdx >= text.length) return 0

        return when (text[tagIdx]) {
            'U' -> {
                if (tagIdx + 9 <= text.length) {
                    val hex = text.substring(tagIdx + 1, tagIdx + 9)
                    val cp = hex.toIntOrNull(16)
                    if (cp != null && isValidNonSurrogateCodePoint(cp)) {
                        out.append(Character.toChars(cp))
                        prefixLen + 9
                    } else {
                        0
                    }
                } else {
                    0
                }
            }
            'u' -> {
                val braceConsumed = appendDecodedBraceUnicode(text, tagIdx + 1, prefixLen + 1, out)
                if (braceConsumed > 0) return braceConsumed

                if (tagIdx + 5 <= text.length) {
                    val hex = text.substring(tagIdx + 1, tagIdx + 5)
                    val unit1 = hex.toIntOrNull(16) ?: return 0
                    val singleLen = prefixLen + 5
                    if (unit1 in 0xD800..0xDBFF) {
                        // 高代理项尝试向后配对低代理 \uYYYY / \\uYYYY
                        val nextIdx = backslashIndex + singleLen
                        val nextPrefix = if (allowDoubleSlash && nextIdx + 1 < text.length &&
                            text[nextIdx] == '\\' && text[nextIdx + 1] == '\\'
                        ) {
                            2
                        } else if (nextIdx < text.length && text[nextIdx] == '\\') {
                            1
                        } else {
                            0
                        }
                        if (nextPrefix > 0 && nextIdx + nextPrefix + 5 <= text.length && text[nextIdx + nextPrefix] == 'u') {
                            val hex2 = text.substring(nextIdx + nextPrefix + 1, nextIdx + nextPrefix + 5)
                            val unit2 = hex2.toIntOrNull(16)
                            if (unit2 != null && unit2 in 0xDC00..0xDFFF) {
                                val cp = 0x10000 + ((unit1 - 0xD800) shl 10) + (unit2 - 0xDC00)
                                out.append(Character.toChars(cp))
                                return singleLen + nextPrefix + 5
                            }
                        }
                        return 0
                    }
                    if (unit1 in 0xDC00..0xDFFF) return 0
                    out.append(Char(unit1))
                    singleLen
                } else {
                    0
                }
            }
            'x' -> {
                if (allowHexByte && tagIdx + 3 <= text.length) {
                    val hex = text.substring(tagIdx + 1, tagIdx + 3)
                    val code = hex.toIntOrNull(16)
                    if (code != null) {
                        out.append(Char(code))
                        prefixLen + 3
                    } else {
                        0
                    }
                } else {
                    0
                }
            }
            else -> 0
        }
    }

    private fun appendDecodedBraceUnicode(
        text: String,
        contentStart: Int,
        consumedBeforeContent: Int,
        out: StringBuilder
    ): Int {
        if (contentStart >= text.length || text[contentStart] != '{') return 0
        val closeIdx = text.indexOf('}', contentStart + 1)
        if (closeIdx < 0 || closeIdx - (contentStart + 1) !in 1..6) return 0
        val hex = text.substring(contentStart + 1, closeIdx)
        val cp = hex.toIntOrNull(16) ?: return 0
        if (!isValidNonSurrogateCodePoint(cp)) return 0
        out.append(Character.toChars(cp))
        return consumedBeforeContent + (closeIdx - contentStart + 1)
    }

    private fun appendDecodedHtmlEntity(text: String, ampIdx: Int, out: StringBuilder): Int {
        val semiIdx = text.indexOf(';', ampIdx + 2)
        if (semiIdx < 0 || semiIdx - ampIdx > 12) return 0
        val body = text.substring(ampIdx + 2, semiIdx)
        val cp = when {
            body.startsWith("x", ignoreCase = true) && body.length in 2..7 ->
                body.substring(1).toIntOrNull(16)
            body.isNotEmpty() && body.all { it.isDigit() } ->
                body.toIntOrNull(10)
            else -> null
        } ?: return 0
        if (cp <= 0 || !isValidNonSurrogateCodePoint(cp)) return 0
        out.append(Character.toChars(cp))
        return semiIdx - ampIdx + 1
    }

    private fun isValidNonSurrogateCodePoint(cp: Int): Boolean =
        cp in 0..0x10FFFF && cp !in 0xD800..0xDFFF

    // MARK: - 单条 URI 解析

    private fun parseGenericURI(raw: String, defaultPort: Int, label: String): ParsedGenericURI {
        val schemeIdx = raw.indexOf("://")
        if (schemeIdx < 0) throw ProxyParseError("${label}地址无效")
        val scheme = raw.substring(0, schemeIdx).lowercase()
        var rest = raw.substring(schemeIdx + 3)

        var fragment = ""
        val hashIdx = rest.indexOf('#')
        if (hashIdx >= 0) {
            fragment = safePercentDecode(rest.substring(hashIdx + 1))
            rest = rest.substring(0, hashIdx)
        }

        val query = mutableMapOf<String, String>()
        val qIdx = rest.indexOf('?')
        if (qIdx >= 0) {
            val qStr = rest.substring(qIdx + 1)
            rest = rest.substring(0, qIdx)
            for (pair in qStr.split('&')) {
                if (pair.isEmpty()) continue
                val eqIdx = pair.indexOf('=')
                if (eqIdx < 0) {
                    query[safePercentDecode(pair).lowercase()] = ""
                } else {
                    val k = safePercentDecode(pair.substring(0, eqIdx)).lowercase()
                    val v = safePercentDecode(pair.substring(eqIdx + 1))
                    query[k] = v
                }
            }
        }

        val atIdx = rest.lastIndexOf('@')
        var user = ""
        var password = ""
        var hostPortPath = rest
        if (atIdx >= 0) {
            val userInfo = rest.substring(0, atIdx)
            hostPortPath = rest.substring(atIdx + 1)
            val colonIdx = userInfo.indexOf(':')
            if (colonIdx >= 0) {
                user = safePercentDecode(userInfo.substring(0, colonIdx))
                password = safePercentDecode(userInfo.substring(colonIdx + 1))
            } else {
                user = safePercentDecode(userInfo)
            }
        }

        val slashIdx = hostPortPath.indexOf('/')
        val hostPort = if (slashIdx >= 0) hostPortPath.substring(0, slashIdx) else hostPortPath
        if (hostPort.isEmpty()) throw ProxyParseError("${label}地址无效")

        var host = ""
        var port = defaultPort
        var hasExplicitPort = false

        if (hostPort.startsWith("[")) {
            val closeBracket = hostPort.indexOf(']')
            if (closeBracket < 0) throw ProxyParseError("${label}地址无效")
            host = hostPort.substring(1, closeBracket)
            val afterBracket = hostPort.substring(closeBracket + 1)
            if (afterBracket.startsWith(":")) {
                val parsedPort = parsePortStrict(afterBracket.substring(1))
                    ?: throw ProxyParseError("${label}端口无效")
                port = parsedPort
                hasExplicitPort = true
            }
        } else {
            val colonIdx = hostPort.lastIndexOf(':')
            if (colonIdx >= 0) {
                host = hostPort.substring(0, colonIdx)
                val portPart = hostPort.substring(colonIdx + 1)
                if (portPart.isNotEmpty()) {
                    val parsedPort = parsePortStrict(portPart)
                        ?: throw ProxyParseError("${label}端口无效")
                    port = parsedPort
                    hasExplicitPort = true
                }
            } else {
                host = hostPort
            }
        }

        if (host.isEmpty()) throw ProxyParseError("${label}地址无效")
        return ParsedGenericURI(scheme, user, password, host, port, hasExplicitPort, query, fragment)
    }

    private fun parseVLESS(raw: String): ProxyConfig {
        val parsed = parseGenericURI(raw, 443, "VLESS")
        val q = parsed.query
        val remark = decodeNodeNameEscapes(parsed.fragment).ifEmpty { parsed.host }
        val network = (q["type"] ?: "tcp").lowercase()
        val security = (q["security"] ?: "tls").lowercase()
        val sni = q["sni"]?.takeIf { it.isNotEmpty() } ?: parsed.host
        val pbk = q["pbk"] ?: ""
        val sid = q["sid"] ?: ""
        val flow = q["flow"] ?: ""
        val fp = q["fp"]?.takeIf { it.isNotEmpty() } ?: "chrome"
        val path = q["path"] ?: q["servicename"] ?: ""
        val wsHost = q["host"]?.takeIf { it.isNotEmpty() } ?: sni
        val allowInsecure = q["allowinsecure"] == "1" || q["allowinsecure"] == "true"

        return ProxyConfig(
            name = remark,
            protocolType = ProxyProtocolType.VLESS,
            host = parsed.host,
            port = parsed.port,
            credential = parsed.user,
            sni = sni,
            allowInsecureTLS = allowInsecure,
            network = network,
            security = security,
            flow = flow,
            realityPublicKey = pbk,
            realityShortId = sid,
            fingerprint = fp,
            transportPath = path,
            transportHost = wsHost,
            rawURI = raw
        )
    }

    private fun parseVMess(raw: String): ProxyConfig {
        val payload = raw.substring("vmess://".length)
        val jsonStr = decodeBase64Flexible(payload)
            ?: throw ProxyParseError("节点格式无法解析：VMess JSON 解析失败")

        val dict = try {
            JSONObject(jsonStr)
        } catch (_: Throwable) {
            throw ProxyParseError("节点格式无法解析：VMess JSON 解析失败")
        }

        val add = dict.optString("add", "")
        if (add.isEmpty()) {
            throw ProxyParseError("节点格式无法解析：VMess JSON 解析失败")
        }

        var portInt = 443
        val rawPortObj = dict.opt("port")
        when (rawPortObj) {
            is Number -> {
                val p = rawPortObj.toInt()
                if (p > 0) portInt = minOf(65535, p)
            }
            is String -> {
                parsePortStrict(rawPortObj)?.let { portInt = it }
            }
        }

        val id = dict.optString("id", "")
        val ps = decodeNodeNameEscapes(dict.optString("ps", "")).ifEmpty { add }
        val net = dict.optString("net", "tcp").ifEmpty { "tcp" }.lowercase()
        val tls = dict.optString("tls", "").lowercase()
        val hostVal = dict.optString("host", "")
        val sniRaw = dict.optString("sni", "")
        val sni = when {
            sniRaw.isNotEmpty() -> sniRaw
            hostVal.isNotEmpty() -> hostVal
            else -> add
        }
        val path = dict.optString("path", "")
        val scy = dict.optString("scy", "auto").ifEmpty { "auto" }

        return ProxyConfig(
            name = ps,
            protocolType = ProxyProtocolType.VMess,
            host = add,
            port = portInt,
            credential = id,
            sni = sni,
            network = net,
            security = if (tls == "tls") "tls" else "none",
            transportPath = path,
            transportHost = hostVal,
            vmessSecurity = scy,
            rawURI = raw
        )
    }

    private fun parseTrojan(raw: String): ProxyConfig {
        val parsed = parseGenericURI(raw, 443, "Trojan")
        val q = parsed.query
        val remark = decodeNodeNameEscapes(parsed.fragment).ifEmpty { parsed.host }
        val network = (q["type"] ?: "tcp").lowercase()
        val security = (q["security"] ?: "tls").lowercase()
        val sni = q["sni"]?.takeIf { it.isNotEmpty() }
            ?: q["peer"]?.takeIf { it.isNotEmpty() }
            ?: parsed.host
        val pbk = q["pbk"] ?: ""
        val sid = q["sid"] ?: ""
        val fp = q["fp"]?.takeIf { it.isNotEmpty() } ?: "chrome"
        val path = q["path"] ?: q["servicename"] ?: ""
        val wsHost = q["host"]?.takeIf { it.isNotEmpty() } ?: sni
        val allowInsecure = q["allowinsecure"] == "1" || q["allowinsecure"] == "true"

        return ProxyConfig(
            name = remark,
            protocolType = ProxyProtocolType.Trojan,
            host = parsed.host,
            port = parsed.port,
            credential = parsed.user,
            sni = sni,
            allowInsecureTLS = allowInsecure,
            network = network,
            security = security,
            realityPublicKey = pbk,
            realityShortId = sid,
            fingerprint = fp,
            transportPath = path,
            transportHost = wsHost,
            rawURI = raw
        )
    }

    private fun parseShadowsocks(raw: String): ProxyConfig {
        var working = raw.substring("ss://".length)
        var remark = ""
        val hashIdx = working.indexOf('#')
        if (hashIdx >= 0) {
            remark = safePercentDecode(working.substring(hashIdx + 1))
            working = working.substring(0, hashIdx)
        }

        val qIdx = working.indexOf('?')
        if (qIdx >= 0) {
            val queryPart = working.substring(qIdx + 1)
            if (queryPart.contains("plugin=")) {
                throw ProxyParseError("暂不支持该协议：ss+plugin")
            }
            working = working.substring(0, qIdx)
        }

        val method: String
        val password: String
        val host: String
        val port: Int

        val atIdx = working.lastIndexOf('@')
        if (atIdx >= 0) {
            val userInfoPart = working.substring(0, atIdx)
            val hostPortPart = working.substring(atIdx + 1)
            val decodedUser = decodeBase64Flexible(userInfoPart) ?: safePercentDecode(userInfoPart)
            val colonIdx = decodedUser.indexOf(':')
            if (colonIdx < 0) {
                throw ProxyParseError("节点格式无法解析：SS 加密方式与密码分隔失败")
            }
            method = decodedUser.substring(0, colonIdx).lowercase()
            password = decodedUser.substring(colonIdx + 1)
            val hp = splitHostPort(hostPortPart)
            host = hp.first
            port = hp.second
        } else {
            val fullDecoded = decodeBase64Flexible(working)
                ?: throw ProxyParseError("节点格式无法解析：SS Base64 内容无法解析")
            val fullAtIdx = fullDecoded.lastIndexOf('@')
            if (fullAtIdx < 0) {
                throw ProxyParseError("节点格式无法解析：SS Base64 内容无法解析")
            }
            val userSlice = fullDecoded.substring(0, fullAtIdx)
            val colonIdx = userSlice.indexOf(':')
            if (colonIdx < 0) {
                throw ProxyParseError("节点格式无法解析：SS Base64 内容无法解析")
            }
            method = userSlice.substring(0, colonIdx).lowercase()
            password = userSlice.substring(colonIdx + 1)
            val hp = splitHostPort(fullDecoded.substring(fullAtIdx + 1))
            host = hp.first
            port = hp.second
        }

        val normalizedMethod = if (method == "chacha20-poly1305") "chacha20-ietf-poly1305" else method
        if (!SHADOWSOCKS_CIPHERS.contains(normalizedMethod)) {
            throw ProxyParseError("暂不支持该协议：ss 算法 $method")
        }

        return ProxyConfig(
            name = decodeNodeNameEscapes(remark).ifEmpty { host },
            protocolType = ProxyProtocolType.Shadowsocks,
            host = host,
            port = port,
            credential = password,
            ssCipher = normalizedMethod,
            rawURI = raw
        )
    }

    private fun parseHTTPProxy(raw: String): ProxyConfig {
        val parsed = parseGenericURI(raw, 443, "HTTPS 代理")
        return ProxyConfig(
            name = decodeNodeNameEscapes(parsed.fragment).ifEmpty { parsed.host },
            protocolType = ProxyProtocolType.HttpsConnect,
            host = parsed.host,
            port = parsed.port,
            credential = parsed.password,
            username = parsed.user,
            sni = parsed.host,
            rawURI = raw
        )
    }

    private fun parseSocks5(raw: String): ProxyConfig {
        val parsed = parseGenericURI(raw, 1080, "SOCKS5")
        return ProxyConfig(
            name = decodeNodeNameEscapes(parsed.fragment).ifEmpty { parsed.host },
            protocolType = ProxyProtocolType.Socks5,
            host = parsed.host,
            port = parsed.port,
            credential = parsed.password,
            username = parsed.user,
            rawURI = raw
        )
    }

    fun sortNodesForGemini(nodes: List<ProxyConfig>): List<ProxyConfig> {
        return nodes.withIndex()
            .sortedWith { lhs, rhs ->
                val aHK = isLikelyHongKongNode(lhs.value.name)
                val bHK = isLikelyHongKongNode(rhs.value.name)
                if (aHK != bHK) return@sortedWith if (aHK) 1 else -1

                val aRec = isRecommendedGeminiRegion(lhs.value.name)
                val bRec = isRecommendedGeminiRegion(rhs.value.name)
                if (aRec != bRec) return@sortedWith if (aRec) -1 else 1

                lhs.index.compareTo(rhs.index)
            }
            .map { it.value }
    }

    private fun splitHostPort(str: String): Pair<String, Int> {
        val cleaned = str.trim()
        val colonIdx = cleaned.lastIndexOf(':')
        if (colonIdx < 0) {
            throw ProxyParseError("节点格式无法解析：主机与端口格式错误：$str")
        }
        val port = parsePortStrict(cleaned.substring(colonIdx + 1))
            ?: throw ProxyParseError("节点格式无法解析：主机与端口格式错误：$str")
        var host = cleaned.substring(0, colonIdx)
        while (host.startsWith("[")) host = host.substring(1)
        while (host.endsWith("]")) host = host.substring(0, host.length - 1)
        return host to port
    }

    private fun parsePortStrict(raw: String): Int? {
        val trimmed = raw.trim()
        if (trimmed.isEmpty() || !trimmed.all { it.isDigit() }) return null
        val value = trimmed.toIntOrNull() ?: return null
        return if (value in 1..65535) value else null
    }

    private fun safePercentDecode(text: String): String {
        if (!text.contains('%')) return text
        return try {
            val out = ByteArrayOutputStream(text.length)
            var i = 0
            while (i < text.length) {
                val ch = text[i]
                if (ch == '%' && i + 2 < text.length) {
                    val hi = Character.digit(text[i + 1], 16)
                    val lo = Character.digit(text[i + 2], 16)
                    if (hi >= 0 && lo >= 0) {
                        out.write((hi shl 4) or lo)
                        i += 3
                        continue
                    }
                }
                val bytes = ch.toString().toByteArray(StandardCharsets.UTF_8)
                out.write(bytes)
                i++
            }
            String(out.toByteArray(), StandardCharsets.UTF_8)
        } catch (_: Throwable) {
            text
        }
    }

    fun decodeBase64Flexible(raw: String): String? {
        var clean = raw
            .replace('-', '+')
            .replace('_', '/')
            .replace("\r", "")
            .replace("\n", "")
            .trim()
        if (clean.isEmpty()) return null
        val remainder = clean.length % 4
        if (remainder == 1) return null
        if (remainder > 0) {
            clean += "=".repeat(4 - remainder)
        }
        if (!Regex("^[A-Za-z0-9+/]+={0,2}$").matches(clean)) return null

        val bytes = try {
            Base64.getDecoder().decode(clean)
        } catch (_: IllegalArgumentException) {
            return null
        }

        return try {
            val decoder = StandardCharsets.UTF_8.newDecoder()
                .onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT)
            decoder.decode(ByteBuffer.wrap(bytes)).toString()
        } catch (_: Throwable) {
            null
        }
    }
}
