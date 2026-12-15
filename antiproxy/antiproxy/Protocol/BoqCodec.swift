import Foundation
import CryptoKit

nonisolated enum ConnectFlags {
    static let data = 0x00
    static let endStream = 0x02
}

nonisolated struct ConnectFrame: Sendable {
    let flags: Int
    let payload: Data
}

nonisolated struct ProxyHeaderEntry: Sendable {
    let key: String
    let value: String
}

nonisolated struct ProxyCommandDecoded: Sendable {
    let payload: Data
    let headers: [ProxyHeaderEntry]
}

nonisolated struct BoqStreamStatus: Sendable {
    let code: Int
    let message: String
}

/// 编码 Connect 5 字节长度前缀帧：[flags:1B][length:4B BE][protoBytes]
nonisolated func encodeConnectFrame(_ protoBytes: Data, flags: Int = ConnectFlags.data) -> Data {
    let len = protoBytes.count
    var out = Data(count: 5 + len)
    out[0] = UInt8(flags & 0xFF)
    out[1] = UInt8((len >> 24) & 0xFF)
    out[2] = UInt8((len >> 16) & 0xFF)
    out[3] = UInt8((len >> 8) & 0xFF)
    out[4] = UInt8(len & 0xFF)
    if len > 0 {
        out.replaceSubrange(5..<(5 + len), with: protoBytes)
    }
    return out
}

/// Connect 有状态流式拆帧器（处理任意分片边界与多帧粘包）
nonisolated final class ConnectFrameDecoder {
    private var buffer = Data()

    func push(_ chunk: Data) -> [ConnectFrame] {
        guard !chunk.isEmpty else { return [] }
        buffer.append(chunk)

        var frames: [ConnectFrame] = []
        var offset = 0
        while offset + 5 <= buffer.count {
            let flags = Int(buffer[buffer.startIndex + offset])
            let lenLong: UInt64 = (UInt64(buffer[buffer.startIndex + offset + 1]) << 24)
                | (UInt64(buffer[buffer.startIndex + offset + 2]) << 16)
                | (UInt64(buffer[buffer.startIndex + offset + 3]) << 8)
                | UInt64(buffer[buffer.startIndex + offset + 4])
            if lenLong > UInt64(buffer.count - offset - 5) {
                break
            }
            let len = Int(lenLong)
            let start = buffer.startIndex + offset + 5
            let payload = Data(buffer[start..<(start + len)])
            frames.append(ConnectFrame(flags: flags, payload: payload))
            offset += 5 + len
        }
        if offset > 0 {
            buffer = Data(buffer[(buffer.startIndex + offset)...])
        }
        return frames
    }

    func reset() {
        buffer.removeAll(keepingCapacity: false)
    }
}

/// 解析 Connect flags=0x02 末尾帧中的错误详情
nonisolated func parseConnectEndError(_ payload: Data) -> String? {
    guard !payload.isEmpty else { return nil }
    let text = utf8Decode(payload).trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty, text != "{}" else { return nil }
    guard let data = text.data(using: .utf8),
          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let err = obj["error"] as? [String: Any] else {
        return nil
    }
    let msg = err["message"] as? String ?? ""
    let rawCode = err["code"] as? String ?? ""
    let code = rawCode.isEmpty ? "unknown" : rawCode
    return msg.isEmpty ? code : "\(code): \(msg)"
}

/// 增量 UTF-8 字节流解码器（保留尚未凑齐的多字节前缀，防止跨包乱码）
nonisolated final class Utf8StreamDecoder {
    private var pending = Data()

    func push(_ chunk: Data) -> String {
        guard !chunk.isEmpty else { return "" }
        var combined = Data()
        combined.reserveCapacity(pending.count + chunk.count)
        combined.append(pending)
        combined.append(chunk)

        var cutPos = combined.count
        var back = 1
        while back <= 3 && combined.count - back >= 0 {
            let idx = combined.count - back
            let b = combined[idx]
            if (b & 0x80) == 0 {
                break
            }
            if (b & 0xC0) == 0xC0 {
                let expectedLen: Int
                if (b & 0xE0) == 0xC0 {
                    expectedLen = 2
                } else if (b & 0xF0) == 0xE0 {
                    expectedLen = 3
                } else if (b & 0xF8) == 0xF0 {
                    expectedLen = 4
                } else {
                    expectedLen = 0
                }
                if expectedLen > 0 && back < expectedLen {
                    cutPos = idx
                }
                break
            }
            back += 1
        }

        let completeSlice = cutPos == combined.count ? combined : Data(combined.prefix(cutPos))
        pending = cutPos < combined.count ? Data(combined.suffix(combined.count - cutPos)) : Data()
        return completeSlice.isEmpty ? "" : utf8Decode(completeSlice)
    }

    func flush() -> String {
        guard !pending.isEmpty else { return "" }
        let rest = utf8Decode(pending)
        pending.removeAll(keepingCapacity: false)
        return rest
    }
}

/// 剔除 Google Boq 可能携带的反 XSSI 前缀 ")]}'"
nonisolated func stripJsonAntiXssi(_ raw: String) -> String {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.hasPrefix(")]}'") {
        if let newlineIdx = trimmed.firstIndex(of: "\n") {
            return String(trimmed[trimmed.index(after: newlineIdx)...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return String(trimmed.dropFirst(4)).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    return trimmed
}

/// 构造 ListInstances 请求 JSPB JSON 体
nonisolated func buildListInstancesBody() -> String {
    "[]"
}

/// 解析 ListInstances 响应 JSPB JSON（field 1: repeated InstanceDetails）
nonisolated func parseListInstancesResponse(_ rawJson: String) -> [RemoteInstance] {
    let cleaned = stripJsonAntiXssi(rawJson)
    guard !cleaned.isEmpty,
          let data = cleaned.data(using: .utf8),
          let parsed = try? JSONSerialization.jsonObject(with: data) as? [Any],
          let rawInstances = parsed.first as? [Any] else {
        return []
    }

    var out: [RemoteInstance] = []
    for rawItem in rawInstances {
        guard let item = rawItem as? [Any],
              let uuid = item.first as? String,
              !uuid.isEmpty else {
            continue
        }

        var name = ""
        var version = ""
        var supportsChunking = false
        var webrtcMeshReady = false
        if item.count > 1, let meta = item[1] as? [Any] {
            if meta.count > 0 { name = meta[0] as? String ?? "" }
            if meta.count > 1 { version = meta[1] as? String ?? "" }
            if meta.count > 2 { supportsChunking = (meta[2] as? Bool) == true }
            if meta.count > 3 { webrtcMeshReady = (meta[3] as? Bool) == true }
        }

        let status: Int
        if item.count > 2, let num = item[2] as? NSNumber {
            status = num.intValue
        } else {
            status = 0
        }

        var lastUpdatedSec: Int64 = 0
        if item.count > 3, let ts = item[3] as? [Any], let secRaw = ts.first {
            if let num = secRaw as? NSNumber {
                lastUpdatedSec = num.int64Value
            } else if let str = secRaw as? String, let parsedSec = Int64(str) {
                lastUpdatedSec = parsedSec
            }
        }

        out.append(
            RemoteInstance(
                uuid: uuid,
                name: name.isEmpty ? "主机-\(String(uuid.prefix(6)))" : name,
                version: version,
                supportsChunking: supportsChunking,
                webrtcMeshReady: webrtcMeshReady,
                status: status,
                lastUpdatedSec: lastUpdatedSec
            )
        )
    }
    return out
}

/// 构造 ProxyCommand / StreamProxyCommand 请求 JSPB JSON 信封
nonisolated func buildProxyCommandBody(
    instanceUuid: String,
    rpcPath: String,
    payloadBytes: Data,
    isStreaming: Bool,
    userAgent: String
) -> String {
    let b64 = base64Encode(payloadBytes)
    var headersList: [[String]] = []
    if !isStreaming {
        headersList.append(["content-type", "application/proto"])
    }
    headersList.append(["x-is-streaming", isStreaming ? "true" : "false"])
    headersList.append(["x-jetski-remote-control-user-agent", userAgent])

    let bodyArray: [Any] = [instanceUuid, rpcPath, b64, headersList]
    guard let jsonData = try? JSONSerialization.data(withJSONObject: bodyArray),
          let str = String(data: jsonData, encoding: .utf8) else {
        return "[]"
    }
    return str
}

/// 解析单帧 ProxyCommandResponse JSPB 数组：[payloadBase64, headers]
nonisolated func parseProxyCommandArray(_ arr: [Any]) -> ProxyCommandDecoded {
    let b64 = arr.first as? String ?? ""
    let payload = b64.isEmpty ? Data() : base64Decode(b64)
    var headers: [ProxyHeaderEntry] = []
    if arr.count > 1, let rawHeaders = arr[1] as? [Any] {
        for pairRaw in rawHeaders {
            guard let pair = pairRaw as? [Any], pair.count >= 2 else { continue }
            let k = pair[0] as? String ?? ""
            let v = pair[1] as? String ?? ""
            if !k.isEmpty {
                headers.append(ProxyHeaderEntry(key: k, value: v))
            }
        }
    }
    return ProxyCommandDecoded(payload: payload, headers: headers)
}

/// 解析一元 ProxyCommand 响应文本
nonisolated func parseProxyCommandResponse(_ rawJson: String) -> ProxyCommandDecoded {
    let cleaned = stripJsonAntiXssi(rawJson)
    guard !cleaned.isEmpty,
          let data = cleaned.data(using: .utf8),
          let parsed = try? JSONSerialization.jsonObject(with: data) as? [Any] else {
        return ProxyCommandDecoded(payload: Data(), headers: [])
    }
    return parseProxyCommandArray(parsed)
}

/// Boq StreamProxyCommand 渐进二维 JSON 数组流式解析器
/// 服务端输出结构：[[frame0, frame1, ...], [statusCode, statusMessage, metadata]]
nonisolated final class BoqStreamJsonParser {
    private let onFrame: (ProxyCommandDecoded) -> Void
    private let onStatus: (BoqStreamStatus) -> Void

    private let utf8Decoder = Utf8StreamDecoder()
    private var chars: [Character] = []
    private var scanIdx = 0
    private var prefixHandled = false
    private var depth = 0
    private var inString = false
    private var escaped = false

    // 状态机阶段：0=等待根数组, 1=等待frames子数组或status, 2=在frames子数组内, 3=frames已结束等待status, 4=已完成
    private var stage = 0
    private var captureStartIdx = -1

    init(
        onFrame: @escaping (ProxyCommandDecoded) -> Void,
        onStatus: @escaping (BoqStreamStatus) -> Void
    ) {
        self.onFrame = onFrame
        self.onStatus = onStatus
    }

    func pushBytes(_ chunk: Data) {
        let text = utf8Decoder.push(chunk)
        if !text.isEmpty {
            pushText(text)
        }
    }

    func finish() {
        let rest = utf8Decoder.flush()
        if !rest.isEmpty {
            pushText(rest)
        }
    }

    func pushText(_ text: String) {
        guard !text.isEmpty else { return }
        chars.append(contentsOf: text)

        if !prefixHandled {
            let currentStr = String(chars)
            let trimmedStart = String(currentStr.drop(while: { $0.isWhitespace || $0.isNewline }))
            if trimmedStart.count < 4 && !trimmedStart.hasPrefix("[") {
                return
            }
            let cleaned: String
            if trimmedStart.hasPrefix(")]}'") {
                if let idx = trimmedStart.firstIndex(of: "\n") {
                    cleaned = String(trimmedStart[trimmedStart.index(after: idx)...])
                } else if trimmedStart.count < 8 {
                    return
                } else {
                    cleaned = String(trimmedStart.dropFirst(4))
                }
            } else {
                cleaned = trimmedStart
            }
            chars = Array(cleaned)
            scanIdx = 0
            prefixHandled = true
        }

        while scanIdx < chars.count {
            let ch = chars[scanIdx]

            if inString {
                if escaped {
                    escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else if ch == "\"" {
                    inString = false
                }
                scanIdx += 1
                continue
            }

            if ch == "\"" {
                inString = true
                scanIdx += 1
                continue
            }

            if ch == "[" {
                depth += 1
                if stage == 0 && depth == 1 {
                    stage = 1
                } else if stage == 1 && depth == 2 {
                    stage = 2
                } else if stage == 2 && depth == 3 {
                    captureStartIdx = scanIdx
                } else if stage == 3 && depth == 2 {
                    captureStartIdx = scanIdx
                }
            } else if ch == "]" {
                if stage == 2 && depth == 3 && captureStartIdx >= 0 {
                    let frameStr = String(chars[captureStartIdx...scanIdx])
                    captureStartIdx = -1
                    compactBuffer(consumedUntil: scanIdx + 1)
                    depth -= 1
                    emitParsedFrame(frameStr)
                    continue
                } else if stage == 2 && depth == 2 {
                    stage = 3
                    compactBuffer(consumedUntil: scanIdx + 1)
                    depth -= 1
                    continue
                } else if stage == 3 && depth == 2 && captureStartIdx >= 0 {
                    let statusStr = String(chars[captureStartIdx...scanIdx])
                    captureStartIdx = -1
                    stage = 4
                    compactBuffer(consumedUntil: scanIdx + 1)
                    depth -= 1
                    emitParsedStatus(statusStr)
                    continue
                }
                depth = max(0, depth - 1)
            }

            scanIdx += 1
        }
    }

    private func compactBuffer(consumedUntil: Int) {
        if consumedUntil >= chars.count {
            chars.removeAll(keepingCapacity: true)
        } else if consumedUntil > 0 {
            chars.removeFirst(consumedUntil)
        }
        scanIdx = 0
    }

    private func emitParsedFrame(_ frameJson: String) {
        guard let data = frameJson.data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: data) as? [Any] else {
            return
        }
        if parsed.count >= 2,
           let num = parsed[0] as? NSNumber,
           !(parsed[0] is Bool),
           let msg = parsed[1] as? String {
            onStatus(BoqStreamStatus(code: num.intValue, message: msg))
            return
        }
        let decoded = parseProxyCommandArray(parsed)
        onFrame(decoded)
    }

    private func emitParsedStatus(_ statusJson: String) {
        guard let data = statusJson.data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: data) as? [Any],
              !parsed.isEmpty else {
            return
        }
        let code = (parsed[0] as? NSNumber)?.intValue ?? 0
        let msg = parsed.count >= 2 ? (parsed[1] as? String ?? "") : ""
        onStatus(BoqStreamStatus(code: code, message: msg))
    }
}

/// 标准 SHA-1 摘要实现（输出 40 位小写十六进制，用于 Google SAPISIDHASH 计算）
nonisolated func sha1Hex(_ input: String) -> String {
    let digest = Insecure.SHA1.hash(data: utf8Encode(input))
    return digest.map { String(format: "%02x", $0) }.joined()
}

/// 从 Cookie 串中按精确键名提取首个非空 Cookie 值（保留内部 "="）
nonisolated func extractCookieValue(_ rawCookie: String, targetName: String) -> String {
    guard !rawCookie.isEmpty, !targetName.isEmpty else { return "" }
    for rawPart in rawCookie.split(separator: ";") {
        let entry = rawPart.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !entry.isEmpty, let eqIdx = entry.firstIndex(of: "="), eqIdx > entry.startIndex else { continue }
        let key = entry[..<eqIdx].trimmingCharacters(in: .whitespacesAndNewlines)
        if key == targetName {
            let value = entry[entry.index(after: eqIdx)...].trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty {
                return String(value)
            }
        }
    }
    return ""
}

/// 构造 Google Boq 第一方 Authorization 签名头（SAPISIDHASH / SAPISID1PHASH / SAPISID3PHASH）
nonisolated func buildGoogleFirstPartyAuthHeader(
    rawCookie: String,
    origin: String,
    timestampSec: Int64? = nil
) -> String {
    let ts = timestampSec ?? Int64(Date.now.timeIntervalSince1970)
    var cleanOrigin = origin
    while cleanOrigin.hasSuffix("/") {
        cleanOrigin.removeLast()
    }
    let schemes: [(cookieName: String, schemeName: String)] = [
        ("SAPISID", "SAPISIDHASH"),
        ("__Secure-1PAPISID", "SAPISID1PHASH"),
        ("__Secure-3PAPISID", "SAPISID3PHASH")
    ]
    var tokens: [String] = []
    for (cookieName, schemeName) in schemes {
        let cookieVal = extractCookieValue(rawCookie, targetName: cookieName)
        if !cookieVal.isEmpty {
            let digest = sha1Hex("\(ts) \(cookieVal) \(cleanOrigin)")
            tokens.append("\(schemeName) \(ts)_\(digest)")
        }
    }
    return tokens.joined(separator: " ")
}
