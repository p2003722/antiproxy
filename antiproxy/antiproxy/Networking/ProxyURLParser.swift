import Foundation

/// 全协议机场订阅与分享链接解析器（完整支持 VLESS Reality / Vision、VMess、Trojan、Shadowsocks、WS/gRPC、HTTPS、SOCKS5）
nonisolated enum ProxyURLParser {
    enum ParseError: LocalizedError {
        case emptyInput
        case unsupportedScheme(String)
        case malformedFormat(String)

        var errorDescription: String? {
            switch self {
            case .emptyInput:
                return "粘贴内容为空"
            case .unsupportedScheme(let scheme):
                return "暂不支持该协议：\(scheme)"
            case .malformedFormat(let detail):
                return "节点格式无法解析：\(detail)"
            }
        }
    }

    static func isLikelyHongKongNode(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.contains("香港") || lower.contains("hk") || lower.contains("hong kong") || lower.contains("hongkong") || name.contains("\u{1F1ED}\u{1F1F0}")
    }

    static func isRecommendedGeminiRegion(_ name: String) -> Bool {
        let lower = name.lowercased()
        let keywords = [
            "美国", "美西", "俄勒冈", "洛杉矶", "圣何塞", "西雅图", "us", "united states",
            "日本", "东京", "大阪", "jp", "japan",
            "新加坡", "狮城", "sg", "singapore",
            "台湾", "台北", "彰化", "tw", "taiwan",
            "gemini", "ai",
            "\u{1F1FA}\u{1F1F8}", "\u{1F1EF}\u{1F1F5}", "\u{1F1F8}\u{1F1EC}", "\u{1F1F9}\u{1F1FC}"
        ]
        return keywords.contains { lower.contains($0) }
    }

    /// 解析单条或多行 Base64 / Clash YAML 订阅中的所有节点（含 VLESS Reality、VMess、Trojan、SS 等）
    static func parseMultipleNodes(from rawText: String) -> [ProxyConfig] {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let decodedCandidate = decodeBase64Flexible(trimmed) ?? trimmed

        if decodedCandidate.contains("proxies:") {
            let clashNodes = parseClashYAMLProxies(decodedCandidate)
            if !clashNodes.isEmpty {
                return sortNodesForGemini(clashNodes)
            }
        }

        let lines = decodedCandidate
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }

        var configs: [ProxyConfig] = []
        for line in lines {
            if let cfg = try? parseSingleURI(line) {
                configs.append(cfg)
            }
        }
        return sortNodesForGemini(configs)
    }

    /// 解析单条分享链接（vless://, vmess://, trojan://, ss://, https://, socks5://）
    static func parseSingleURI(_ uriString: String) throws -> ProxyConfig {
        let raw = uriString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { throw ParseError.emptyInput }

        guard let schemeRange = raw.range(of: "://") else {
            throw ParseError.malformedFormat("缺少协议头")
        }

        let scheme = String(raw[..<schemeRange.lowerBound]).lowercased()
        switch scheme {
        case "vless":
            return try parseVLESS(raw)
        case "vmess":
            return try parseVMess(raw)
        case "trojan":
            return try parseTrojan(raw)
        case "ss":
            return try parseShadowsocks(raw)
        case "https", "http":
            return try parseHTTPProxy(raw)
        case "socks5", "socks":
            return try parseSocks5(raw)
        default:
            throw ParseError.unsupportedScheme(scheme)
        }
    }

    // MARK: - 完整 Clash YAML 解析（支持多行块状嵌套 reality-opts / ws-opts / grpc-opts 及单行流式字典）

    private static func parseClashYAMLProxies(_ yaml: String) -> [ProxyConfig] {
        var results: [ProxyConfig] = []
        var inProxiesSection = false
        var currentBlock: [String: String]?
        var blockBaseIndent: Int?
        var activeSubblockName: String?
        var subblockIndent: Int?

        func flushCurrentBlock() {
            if let block = currentBlock, let cfg = buildConfigFromClashMap(block) {
                results.append(cfg)
            }
            currentBlock = nil
            blockBaseIndent = nil
            activeSubblockName = nil
            subblockIndent = nil
        }

        for rawLine in yaml.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }

            let leadingSpaces = rawLine.prefix { $0 == " " || $0 == "\t" }.count

            if !inProxiesSection {
                if leadingSpaces == 0 && (trimmed == "proxies:" || trimmed.hasPrefix("proxies:")) {
                    inProxiesSection = true
                }
                continue
            }

            // 遇到下一个顶层段（如 proxy-groups: / rules:）则停止
            if leadingSpaces == 0 && !trimmed.hasPrefix("-") {
                flushCurrentBlock()
                break
            }

            // 单行流式字典 - { name: ..., type: ..., reality-opts: { public-key: ..., short-id: ... } }
            if trimmed.hasPrefix("- {") && trimmed.hasSuffix("}") {
                flushCurrentBlock()
                let inlineKV = parseInlineYAMLDict(String(trimmed.dropFirst(2)))
                if let cfg = buildConfigFromClashMap(inlineKV) {
                    results.append(cfg)
                }
                continue
            }

            // 多行块状新元素 - name: "..."
            if trimmed.hasPrefix("-") {
                flushCurrentBlock()
                var newMap: [String: String] = [:]
                let afterDash = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
                if !afterDash.isEmpty, let (k, v) = splitYAMLKeyValue(afterDash) {
                    newMap[k] = v
                }
                currentBlock = newMap
                blockBaseIndent = nil
                activeSubblockName = nil
                subblockIndent = nil
                continue
            }

            // 多行块状元素的属性行（含 reality-opts / ws-opts / grpc-opts 嵌套键值提取）
            guard currentBlock != nil else { continue }
            if blockBaseIndent == nil {
                blockBaseIndent = leadingSpaces
            }

            if let baseIndent = blockBaseIndent, leadingSpaces <= baseIndent {
                activeSubblockName = nil
                subblockIndent = nil
            }

            if let (key, val) = splitYAMLKeyValue(trimmed) {
                if let subName = activeSubblockName, let baseIndent = blockBaseIndent, leadingSpaces > baseIndent {
                    if val.isEmpty {
                        // 三级子块（如 ws-opts.headers:）
                        subblockIndent = leadingSpaces
                        activeSubblockName = "\(subName).\(key)"
                    } else {
                        if let thirdIndent = subblockIndent, leadingSpaces <= thirdIndent && subName.contains(".") {
                            let parentSub = subName.components(separatedBy: ".").first ?? subName
                            activeSubblockName = parentSub
                            currentBlock?["\(parentSub).\(key)"] = val
                        } else {
                            currentBlock?["\(subName).\(key)"] = val
                        }
                    }
                } else if val.isEmpty {
                    activeSubblockName = key
                    subblockIndent = nil
                    currentBlock?["__has_\(key)"] = "true"
                } else {
                    currentBlock?[key] = val
                }
            }
        }

        flushCurrentBlock()
        return results
    }

    /// 解析单行流式 YAML 字典（支持一层或两层花括号嵌套，如 reality-opts: {public-key: xxx}）
    private static func parseInlineYAMLDict(_ text: String) -> [String: String] {
        var out: [String: String] = [:]
        var inner = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if inner.hasPrefix("{") && inner.hasSuffix("}") {
            inner = String(inner.dropFirst().dropLast())
        }

        var tokens: [String] = []
        var current = ""
        var braceDepth = 0
        var inQuotes = false
        var quoteChar: Character = "\""
        var escaped = false

        for ch in inner {
            if inQuotes {
                current.append(ch)
                if escaped {
                    escaped = false
                } else if ch == "\\" && quoteChar == "\"" {
                    escaped = true
                } else if ch == quoteChar {
                    inQuotes = false
                }
            } else if ch == "\"" || ch == "'" {
                inQuotes = true
                quoteChar = ch
                current.append(ch)
            } else if ch == "{" {
                braceDepth += 1
                current.append(ch)
            } else if ch == "}" {
                braceDepth = max(0, braceDepth - 1)
                current.append(ch)
            } else if ch == "," && braceDepth == 0 {
                tokens.append(current)
                current = ""
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty { tokens.append(current) }

        for token in tokens {
            guard let colon = token.firstIndex(of: ":") else { continue }
            let key = token[..<colon].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let rawVal = token[token.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines)
            if rawVal.hasPrefix("{") && rawVal.hasSuffix("}") {
                out["__has_\(key)"] = "true"
                let sub = parseInlineYAMLDict(rawVal)
                for (sk, sv) in sub {
                    out["\(key).\(sk)"] = sv
                }
            } else {
                out[key] = stripSurroundingQuotes(rawVal)
            }
        }
        return out
    }

    private static func buildConfigFromClashMap(_ kv: [String: String]) -> ProxyConfig? {
        guard let type = kv["type"]?.lowercased(),
              let server = kv["server"], !server.isEmpty,
              let portStr = kv["port"], let port = UInt16(portStr) else {
            return nil
        }
        let decodedName = decodeNodeNameEscapes(kv["name"] ?? "")
        let name = decodedName.isEmpty ? server : decodedName
        let network = (kv["network"] ?? "tcp").lowercased()
        let fingerprint = kv["client-fingerprint"] ?? kv["fingerprint"] ?? "chrome"
        let sni = kv["servername"] ?? kv["sni"] ?? server
        let skipVerify = kv["skip-cert-verify"]?.lowercased() == "true"
        let pubKey = kv["reality-opts.public-key"] ?? ""
        let shortId = kv["reality-opts.short-id"] ?? ""
        let wsPath = kv["ws-opts.path"] ?? kv["grpc-opts.grpc-service-name"] ?? ""
        let wsHost = kv["ws-opts.headers.host"] ?? sni

        switch type {
        case "vless":
            guard let uuid = kv["uuid"], !uuid.isEmpty else { return nil }
            let isReality = !pubKey.isEmpty || kv["__has_reality-opts"] == "true"
            let tlsEnabled = kv["tls"]?.lowercased() == "true" || isReality
            let security = isReality ? "reality" : (tlsEnabled ? "tls" : "none")
            return ProxyConfig(
                name: name,
                protocolType: .vless,
                host: server,
                port: port,
                credential: uuid,
                sni: sni,
                allowInsecureTLS: skipVerify,
                network: network,
                security: security,
                flow: kv["flow"] ?? "",
                realityPublicKey: pubKey,
                realityShortId: shortId,
                fingerprint: fingerprint,
                transportPath: wsPath,
                transportHost: wsHost
            )

        case "vmess":
            guard let uuid = kv["uuid"], !uuid.isEmpty else { return nil }
            let tlsEnabled = kv["tls"]?.lowercased() == "true"
            return ProxyConfig(
                name: name,
                protocolType: .vmess,
                host: server,
                port: port,
                credential: uuid,
                sni: sni,
                allowInsecureTLS: skipVerify,
                network: network,
                security: tlsEnabled ? "tls" : "none",
                fingerprint: fingerprint,
                transportPath: wsPath,
                transportHost: wsHost,
                vmessSecurity: kv["cipher"] ?? "auto"
            )

        case "trojan":
            guard let password = kv["password"] else { return nil }
            let isReality = !pubKey.isEmpty
            return ProxyConfig(
                name: name,
                protocolType: .trojan,
                host: server,
                port: port,
                credential: password,
                sni: sni,
                allowInsecureTLS: skipVerify,
                network: network,
                security: isReality ? "reality" : "tls",
                realityPublicKey: pubKey,
                realityShortId: shortId,
                fingerprint: fingerprint,
                transportPath: wsPath,
                transportHost: wsHost
            )

        case "ss":
            if kv["plugin"] != nil || kv["__has_plugin-opts"] == "true" { return nil }
            guard let rawCipher = kv["cipher"]?.lowercased(),
                  let password = kv["password"] else { return nil }
            let normalizedCipher = rawCipher == "chacha20-poly1305" ? "chacha20-ietf-poly1305" : rawCipher
            guard let ssCipher = ShadowsocksCipher(rawValue: normalizedCipher) else { return nil }
            return ProxyConfig(
                name: name,
                protocolType: .shadowsocks,
                host: server,
                port: port,
                credential: password,
                ssCipher: ssCipher
            )

        case "socks5":
            return ProxyConfig(
                name: name,
                protocolType: .socks5,
                host: server,
                port: port,
                credential: kv["password"] ?? "",
                username: kv["username"] ?? ""
            )

        case "http":
            guard kv["tls"]?.lowercased() == "true" else { return nil }
            return ProxyConfig(
                name: name,
                protocolType: .httpsConnect,
                host: server,
                port: port,
                credential: kv["password"] ?? "",
                username: kv["username"] ?? "",
                sni: sni,
                allowInsecureTLS: skipVerify
            )

        default:
            return nil
        }
    }

    private static func splitYAMLKeyValue(_ line: String) -> (String, String)? {
        guard let colonIdx = line.firstIndex(of: ":") else { return nil }
        let key = line[..<colonIdx].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return nil }
        var val = line[line.index(after: colonIdx)...].trimmingCharacters(in: .whitespacesAndNewlines)
        if !val.hasPrefix("\"") && !val.hasPrefix("'"), let hashIdx = val.range(of: " #") {
            val = String(val[..<hashIdx.lowerBound]).trimmingCharacters(in: .whitespaces)
        }
        val = stripSurroundingQuotes(val)
        return (key, val)
    }

    /// 剥离 YAML 首尾配对引号并解码双引号字符串中的转义序列
    private static func stripSurroundingQuotes(_ text: String) -> String {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.count >= 2 && s.hasPrefix("\"") && s.hasSuffix("\"") {
            let inner = String(s.dropFirst().dropLast())
            return unescapeYAMLDoubleQuoted(inner)
        }
        if s.count >= 2 && s.hasPrefix("'") && s.hasSuffix("'") {
            let inner = String(s.dropFirst().dropLast())
            return inner.replacingOccurrences(of: "''", with: "'")
        }
        return s
    }

    /// 统一解码节点名称中的 Emoji / Unicode 转义（\UXXXXXXXX、\\UXXXXXXXX、\u{...}、\uXXXX 成对代理项、HTML 数字实体）
    static func decodeNodeNameEscapes(_ text: String) -> String {
        guard text.contains("\\") || text.contains("&#") else { return text }
        let scalars = Array(text.unicodeScalars)
        var out: [Unicode.Scalar] = []
        out.reserveCapacity(scalars.count)
        var i = 0
        while i < scalars.count {
            let sc = scalars[i]
            if sc == Unicode.Scalar(92) { // '\\'
                if let match = matchBackslashUnicode(scalars, at: i, allowHexByte: false, allowDoubleSlash: true) {
                    out.append(match.scalar)
                    i += match.consumed
                    continue
                }
            } else if sc == Unicode.Scalar(38), i + 3 < scalars.count, scalars[i + 1] == Unicode.Scalar(35) { // "&#"
                if let match = matchHtmlNumericEntity(scalars, at: i) {
                    out.append(match.scalar)
                    i += match.consumed
                    continue
                }
            }
            out.append(sc)
            i += 1
        }
        return String(String.UnicodeScalarView(out))
    }

    private static func unescapeYAMLDoubleQuoted(_ text: String) -> String {
        guard text.contains("\\") else { return text }
        let scalars = Array(text.unicodeScalars)
        var out: [Unicode.Scalar] = []
        out.reserveCapacity(scalars.count)
        var i = 0
        while i < scalars.count {
            let sc = scalars[i]
            if sc == Unicode.Scalar(92), i + 1 < scalars.count { // '\\'
                if let match = matchBackslashUnicode(scalars, at: i, allowHexByte: true, allowDoubleSlash: false) {
                    out.append(match.scalar)
                    i += match.consumed
                    continue
                }
                let esc = scalars[i + 1]
                switch esc.value {
                case 34: out.append(Unicode.Scalar(34)!)  // '"'
                case 92: out.append(Unicode.Scalar(92)!)  // '\\'
                case 47: out.append(Unicode.Scalar(47)!)  // '/'
                case 110: out.append(Unicode.Scalar(10)!) // '\n'
                case 114: out.append(Unicode.Scalar(13)!) // '\r'
                case 116: out.append(Unicode.Scalar(9)!)  // '\t'
                default:
                    out.append(sc)
                    out.append(esc)
                }
                i += 2
            } else {
                out.append(sc)
                i += 1
            }
        }
        return String(String.UnicodeScalarView(out))
    }

    private static func parseHexUInt32(_ scalars: [Unicode.Scalar], start: Int, count: Int) -> UInt32? {
        guard start >= 0, count > 0, start + count <= scalars.count else { return nil }
        var val: UInt32 = 0
        for idx in start..<(start + count) {
            let v = scalars[idx].value
            let digit: UInt32
            if v >= 48 && v <= 57 {
                digit = v - 48
            } else if v >= 65 && v <= 70 {
                digit = v - 55
            } else if v >= 97 && v <= 102 {
                digit = v - 87
            } else {
                return nil
            }
            val = (val << 4) | digit
        }
        return val
    }

    private static func matchBackslashUnicode(
        _ scalars: [Unicode.Scalar],
        at backslashIndex: Int,
        allowHexByte: Bool,
        allowDoubleSlash: Bool
    ) -> (scalar: Unicode.Scalar, consumed: Int)? {
        var prefixLen = 1
        if allowDoubleSlash, backslashIndex + 1 < scalars.count, scalars[backslashIndex + 1].value == 92 {
            prefixLen = 2
        }
        let tagIdx = backslashIndex + prefixLen
        guard tagIdx < scalars.count else { return nil }
        let tagVal = scalars[tagIdx].value

        if tagVal == 85 { // 'U'
            guard let cp = parseHexUInt32(scalars, start: tagIdx + 1, count: 8),
                  let scalar = Unicode.Scalar(cp) else { return nil }
            return (scalar, prefixLen + 9)
        }

        if tagVal == 117 { // 'u'
            if tagIdx + 1 < scalars.count, scalars[tagIdx + 1].value == 123 { // '{'
                var closeIdx = tagIdx + 2
                while closeIdx < scalars.count && closeIdx - (tagIdx + 2) <= 6 {
                    if scalars[closeIdx].value == 125 { break } // '}'
                    closeIdx += 1
                }
                let hexLen = closeIdx - (tagIdx + 2)
                guard closeIdx < scalars.count,
                      scalars[closeIdx].value == 125,
                      hexLen >= 1, hexLen <= 6,
                      let cp = parseHexUInt32(scalars, start: tagIdx + 2, count: hexLen),
                      let scalar = Unicode.Scalar(cp) else { return nil }
                return (scalar, closeIdx - backslashIndex + 1)
            }

            guard let unit1 = parseHexUInt32(scalars, start: tagIdx + 1, count: 4) else { return nil }
            let singleLen = prefixLen + 5
            if unit1 >= 0xD800 && unit1 <= 0xDBFF {
                let nextIdx = backslashIndex + singleLen
                let nextPrefix: Int
                if allowDoubleSlash, nextIdx + 1 < scalars.count, scalars[nextIdx].value == 92, scalars[nextIdx + 1].value == 92 {
                    nextPrefix = 2
                } else if nextIdx < scalars.count, scalars[nextIdx].value == 92 {
                    nextPrefix = 1
                } else {
                    nextPrefix = 0
                }
                guard nextPrefix > 0,
                      nextIdx + nextPrefix < scalars.count,
                      scalars[nextIdx + nextPrefix].value == 117,
                      let unit2 = parseHexUInt32(scalars, start: nextIdx + nextPrefix + 1, count: 4),
                      unit2 >= 0xDC00 && unit2 <= 0xDFFF else { return nil }
                let cp = 0x10000 + ((unit1 - 0xD800) << 10) + (unit2 - 0xDC00)
                guard let scalar = Unicode.Scalar(cp) else { return nil }
                return (scalar, singleLen + nextPrefix + 5)
            }
            guard let scalar = Unicode.Scalar(unit1) else { return nil }
            return (scalar, singleLen)
        }

        if tagVal == 120, allowHexByte { // 'x'
            guard let code = parseHexUInt32(scalars, start: tagIdx + 1, count: 2),
                  let scalar = Unicode.Scalar(code) else { return nil }
            return (scalar, prefixLen + 3)
        }

        return nil
    }

    private static func matchHtmlNumericEntity(_ scalars: [Unicode.Scalar], at ampIdx: Int) -> (scalar: Unicode.Scalar, consumed: Int)? {
        var semiIdx = ampIdx + 2
        while semiIdx < scalars.count && semiIdx - ampIdx <= 12 {
            if scalars[semiIdx].value == 59 { break } // ';'
            semiIdx += 1
        }
        guard semiIdx < scalars.count, scalars[semiIdx].value == 59, semiIdx > ampIdx + 2 else { return nil }

        let bodyStart = ampIdx + 2
        let cp: UInt32?
        if scalars[bodyStart].value == 120 || scalars[bodyStart].value == 88 { // 'x' / 'X'
            let hexLen = semiIdx - (bodyStart + 1)
            cp = (hexLen >= 1 && hexLen <= 6) ? parseHexUInt32(scalars, start: bodyStart + 1, count: hexLen) : nil
        } else {
            var acc: UInt32 = 0
            var valid = true
            for idx in bodyStart..<semiIdx {
                let v = scalars[idx].value
                if v < 48 || v > 57 {
                    valid = false
                    break
                }
                if acc > 0x10FFFF {
                    valid = false
                    break
                }
                acc = acc * 10 + (v - 48)
            }
            cp = valid ? acc : nil
        }

        guard let value = cp, value > 0, let scalar = Unicode.Scalar(value) else { return nil }
        return (scalar, semiIdx - ampIdx + 1)
    }

    // MARK: - 单条 URI 解析（vless / vmess / trojan / ss / https / socks5）

    private static func parseVLESS(_ raw: String) throws -> ProxyConfig {
        guard let comps = URLComponents(string: raw),
              let host = comps.host, !host.isEmpty else {
            throw ParseError.malformedFormat("VLESS 地址无效")
        }
        let queryDict = queryMap(from: comps.queryItems)
        let port = UInt16(comps.port ?? 443)
        let uuid = comps.user?.removingPercentEncoding ?? ""
        let decodedRemark = decodeNodeNameEscapes(comps.fragment?.removingPercentEncoding ?? comps.fragment ?? "")
        let remark = decodedRemark.isEmpty ? host : decodedRemark
        let network = (queryDict["type"] ?? "tcp").lowercased()
        let security = (queryDict["security"] ?? "tls").lowercased()
        let sni = queryDict["sni"] ?? host
        let pbk = queryDict["pbk"] ?? ""
        let sid = queryDict["sid"] ?? ""
        let flow = queryDict["flow"] ?? ""
        let fp = queryDict["fp"] ?? "chrome"
        let path = queryDict["path"] ?? queryDict["servicename"] ?? ""
        let wsHost = queryDict["host"] ?? sni
        let allowInsecure = queryDict["allowinsecure"] == "1" || queryDict["allowinsecure"] == "true"

        return ProxyConfig(
            name: remark,
            protocolType: .vless,
            host: host,
            port: port,
            credential: uuid,
            sni: sni,
            allowInsecureTLS: allowInsecure,
            network: network,
            security: security,
            flow: flow,
            realityPublicKey: pbk,
            realityShortId: sid,
            fingerprint: fp,
            transportPath: path,
            transportHost: wsHost,
            rawURI: raw
        )
    }

    private static func parseVMess(_ raw: String) throws -> ProxyConfig {
        let payload = String(raw.dropFirst("vmess://".count))
        guard let jsonStr = decodeBase64Flexible(payload),
              let jsonData = jsonStr.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let add = dict["add"] as? String, !add.isEmpty else {
            throw ParseError.malformedFormat("VMess JSON 解析失败")
        }
        let portInt: Int
        if let p = dict["port"] as? Int {
            portInt = p
        } else if let pStr = dict["port"] as? String, let p = Int(pStr) {
            portInt = p
        } else {
            portInt = 443
        }
        let id = dict["id"] as? String ?? ""
        let psRaw = decodeNodeNameEscapes(dict["ps"] as? String ?? "")
        let ps = psRaw.isEmpty ? add : psRaw
        let net = (dict["net"] as? String ?? "tcp").lowercased()
        let tls = (dict["tls"] as? String ?? "").lowercased()
        let sni = (dict["sni"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (dict["host"] as? String) ?? add
        let path = dict["path"] as? String ?? ""
        let hostHeader = dict["host"] as? String ?? ""
        let scy = dict["scy"] as? String ?? "auto"

        return ProxyConfig(
            name: ps,
            protocolType: .vmess,
            host: add,
            port: UInt16(clamping: portInt),
            credential: id,
            sni: sni,
            network: net,
            security: tls == "tls" ? "tls" : "none",
            transportPath: path,
            transportHost: hostHeader,
            vmessSecurity: scy,
            rawURI: raw
        )
    }

    private static func parseTrojan(_ raw: String) throws -> ProxyConfig {
        guard let comps = URLComponents(string: raw),
              let host = comps.host, !host.isEmpty else {
            throw ParseError.malformedFormat("Trojan 地址无效")
        }
        let queryDict = queryMap(from: comps.queryItems)
        let port = UInt16(comps.port ?? 443)
        let password = comps.user?.removingPercentEncoding ?? ""
        let decodedRemark = decodeNodeNameEscapes(comps.fragment?.removingPercentEncoding ?? comps.fragment ?? "")
        let remark = decodedRemark.isEmpty ? host : decodedRemark
        let network = (queryDict["type"] ?? "tcp").lowercased()
        let security = (queryDict["security"] ?? "tls").lowercased()
        let sni = queryDict["sni"] ?? queryDict["peer"] ?? host
        let pbk = queryDict["pbk"] ?? ""
        let sid = queryDict["sid"] ?? ""
        let fp = queryDict["fp"] ?? "chrome"
        let path = queryDict["path"] ?? queryDict["servicename"] ?? ""
        let wsHost = queryDict["host"] ?? sni
        let allowInsecure = queryDict["allowinsecure"] == "1" || queryDict["allowinsecure"] == "true"

        return ProxyConfig(
            name: remark,
            protocolType: .trojan,
            host: host,
            port: port,
            credential: password,
            sni: sni,
            allowInsecureTLS: allowInsecure,
            network: network,
            security: security,
            realityPublicKey: pbk,
            realityShortId: sid,
            fingerprint: fp,
            transportPath: path,
            transportHost: wsHost,
            rawURI: raw
        )
    }

    private static func parseShadowsocks(_ raw: String) throws -> ProxyConfig {
        var working = String(raw.dropFirst("ss://".count))
        var remark = ""
        if let hashIdx = working.firstIndex(of: "#") {
            let frag = String(working[working.index(after: hashIdx)...])
            remark = frag.removingPercentEncoding ?? frag
            working = String(working[..<hashIdx])
        }
        if let qIdx = working.firstIndex(of: "?") {
            let queryPart = String(working[working.index(after: qIdx)...])
            if queryPart.contains("plugin=") {
                throw ParseError.unsupportedScheme("ss+plugin")
            }
            working = String(working[..<qIdx])
        }

        var method = ""
        var password = ""
        var host = ""
        var port: UInt16 = 8388

        if let atIdx = working.lastIndex(of: "@") {
            let userInfoPart = String(working[..<atIdx])
            let hostPortPart = String(working[working.index(after: atIdx)...])
            let decodedUser = decodeBase64Flexible(userInfoPart) ?? userInfoPart.removingPercentEncoding ?? userInfoPart
            guard let colonIdx = decodedUser.firstIndex(of: ":") else {
                throw ParseError.malformedFormat("SS 加密方式与密码分隔失败")
            }
            method = String(decodedUser[..<colonIdx]).lowercased()
            password = String(decodedUser[decodedUser.index(after: colonIdx)...])
            (host, port) = try splitHostPort(hostPortPart)
        } else {
            guard let fullDecoded = decodeBase64Flexible(working),
                  let atIdx = fullDecoded.lastIndex(of: "@"),
                  let colonIdx = fullDecoded[..<atIdx].firstIndex(of: ":") else {
                throw ParseError.malformedFormat("SS Base64 内容无法解析")
            }
            method = String(fullDecoded[..<colonIdx]).lowercased()
            password = String(fullDecoded[fullDecoded.index(after: colonIdx)..<atIdx])
            let hostPortPart = String(fullDecoded[fullDecoded.index(after: atIdx)...])
            (host, port) = try splitHostPort(hostPortPart)
        }

        let normalizedMethod = method == "chacha20-poly1305" ? "chacha20-ietf-poly1305" : method
        guard let ssCipher = ShadowsocksCipher(rawValue: normalizedMethod) else {
            throw ParseError.unsupportedScheme("ss 算法 \(method)")
        }

        let cleanedRemark = decodeNodeNameEscapes(remark)
        return ProxyConfig(
            name: cleanedRemark.isEmpty ? host : cleanedRemark,
            protocolType: .shadowsocks,
            host: host,
            port: port,
            credential: password,
            ssCipher: ssCipher,
            rawURI: raw
        )
    }

    private static func parseHTTPProxy(_ raw: String) throws -> ProxyConfig {
        guard let comps = URLComponents(string: raw),
              let host = comps.host, !host.isEmpty else {
            throw ParseError.malformedFormat("HTTPS 代理地址无效")
        }
        let port = UInt16(comps.port ?? 443)
        let username = comps.user?.removingPercentEncoding ?? ""
        let password = comps.password?.removingPercentEncoding ?? ""
        let decodedRemark = decodeNodeNameEscapes(comps.fragment?.removingPercentEncoding ?? comps.fragment ?? "")
        let remark = decodedRemark.isEmpty ? host : decodedRemark
        return ProxyConfig(
            name: remark,
            protocolType: .httpsConnect,
            host: host,
            port: port,
            credential: password,
            username: username,
            sni: host,
            rawURI: raw
        )
    }

    private static func parseSocks5(_ raw: String) throws -> ProxyConfig {
        guard let comps = URLComponents(string: raw),
              let host = comps.host, !host.isEmpty else {
            throw ParseError.malformedFormat("SOCKS5 地址无效")
        }
        let port = UInt16(comps.port ?? 1080)
        let username = comps.user?.removingPercentEncoding ?? ""
        let password = comps.password?.removingPercentEncoding ?? ""
        let decodedRemark = decodeNodeNameEscapes(comps.fragment?.removingPercentEncoding ?? comps.fragment ?? "")
        let remark = decodedRemark.isEmpty ? host : decodedRemark
        return ProxyConfig(
            name: remark,
            protocolType: .socks5,
            host: host,
            port: port,
            credential: password,
            username: username,
            rawURI: raw
        )
    }

    // MARK: - 排序与解码辅助

    private static func sortNodesForGemini(_ nodes: [ProxyConfig]) -> [ProxyConfig] {
        // 稳定分区：保持机场订阅原有的主力节点编号顺序（01, 02...），仅将推荐区前置、香港受限节点置底
        let enumerated = Array(nodes.enumerated())
        return enumerated.sorted { lhs, rhs in
            let a = lhs.element
            let b = rhs.element
            let aHK = isLikelyHongKongNode(a.name)
            let bHK = isLikelyHongKongNode(b.name)
            if aHK != bHK { return !aHK }
            let aRec = isRecommendedGeminiRegion(a.name)
            let bRec = isRecommendedGeminiRegion(b.name)
            if aRec != bRec { return aRec }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    private static func splitHostPort(_ str: String) throws -> (String, UInt16) {
        guard let colonIdx = str.lastIndex(of: ":"),
              let port = UInt16(str[str.index(after: colonIdx)...]) else {
            throw ParseError.malformedFormat("主机与端口格式错误：\(str)")
        }
        let host = String(str[..<colonIdx]).trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        return (host, port)
    }

    private static func queryMap(from items: [URLQueryItem]?) -> [String: String] {
        var map: [String: String] = [:]
        items?.forEach { item in
            if let val = item.value {
                map[item.name.lowercased()] = val
            }
        }
        return map
    }

    private static func decodeBase64Flexible(_ raw: String) -> String? {
        var clean = raw
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")
        let remainder = clean.count % 4
        if remainder > 0 {
            clean += String(repeating: "=", count: 4 - remainder)
        }
        guard let data = Data(base64Encoded: clean),
              let str = String(data: data, encoding: .utf8) else {
            return nil
        }
        return str
    }
}
