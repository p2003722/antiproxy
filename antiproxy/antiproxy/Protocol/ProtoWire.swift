import Foundation

nonisolated enum ProtoWireType {
    static let varint = 0
    static let fixed64 = 1
    static let lengthDelimited = 2
    static let fixed32 = 5
}

nonisolated struct ProtoTag: Sendable {
    let fieldNumber: Int
    let wireType: Int
}

nonisolated func utf8Encode(_ text: String) -> Data {
    Data(text.utf8)
}

nonisolated func utf8Decode(_ data: Data) -> String {
    String(decoding: data, as: UTF8.self)
}

nonisolated func base64Encode(_ data: Data) -> String {
    data.base64EncodedString()
}

/// 宽容 Base64 解码（兼容 URL 安全变体 - / _、空白过滤与缺省 "=" 补齐）
nonisolated func base64Decode(_ raw: String) -> Data {
    var clean = raw
        .replacing("-", with: "+")
        .replacing("_", with: "/")
        .filter { !$0.isWhitespace && !$0.isNewline }
    guard !clean.isEmpty else { return Data() }
    let mod = clean.count % 4
    switch mod {
    case 0: break
    case 2: clean += "=="
    case 3: clean += "="
    default: return Data()
    }
    return Data(base64Encoded: clean) ?? Data()
}

/// Protobuf 二进制序列化写入器（纯 Swift 实现，零外部依赖）
nonisolated final class ProtoWriter {
    private var buf: [UInt8]

    init(initialCapacity: Int = 128) {
        self.buf = []
        self.buf.reserveCapacity(max(16, initialCapacity))
    }

    private func writeRawBytes(_ data: Data) {
        guard !data.isEmpty else { return }
        buf.append(contentsOf: data)
    }

    /// 写入 Varint（负数按 64-bit 二进制补码编码为 10 字节 varint）
    func writeRawVarint(_ value: Int64) {
        var v = UInt64(bitPattern: value)
        while true {
            if (v & ~UInt64(0x7F)) == 0 {
                buf.append(UInt8(v & 0x7F))
                return
            } else {
                buf.append(UInt8((v & 0x7F) | 0x80))
                v >>= 7
            }
        }
    }

    func writeTag(fieldNumber: Int, wireType: Int) {
        let tag = (Int64(fieldNumber) << 3) | Int64(wireType & 0x07)
        writeRawVarint(tag)
    }

    func writeVarint(_ fieldNumber: Int, _ value: Int64, writeIfZero: Bool = false) {
        if !writeIfZero && value == 0 { return }
        writeTag(fieldNumber: fieldNumber, wireType: ProtoWireType.varint)
        writeRawVarint(value)
    }

    func writeInt32(_ fieldNumber: Int, _ value: Int, writeIfZero: Bool = false) {
        writeVarint(fieldNumber, Int64(value), writeIfZero: writeIfZero)
    }

    func writeUInt32(_ fieldNumber: Int, _ value: Int64, writeIfZero: Bool = false) {
        let unsigned = value & 0xFFFF_FFFF
        if !writeIfZero && unsigned == 0 { return }
        writeTag(fieldNumber: fieldNumber, wireType: ProtoWireType.varint)
        writeRawVarint(unsigned)
    }

    func writeBool(_ fieldNumber: Int, _ value: Bool, writeIfFalse: Bool = false) {
        if !writeIfFalse && !value { return }
        writeTag(fieldNumber: fieldNumber, wireType: ProtoWireType.varint)
        buf.append(value ? 1 : 0)
    }

    func writeBytes(_ fieldNumber: Int, _ data: Data, writeIfEmpty: Bool = false) {
        if !writeIfEmpty && data.isEmpty { return }
        writeTag(fieldNumber: fieldNumber, wireType: ProtoWireType.lengthDelimited)
        writeRawVarint(Int64(data.count))
        writeRawBytes(data)
    }

    func writeString(_ fieldNumber: Int, _ text: String, writeIfEmpty: Bool = false) {
        if !writeIfEmpty && text.isEmpty { return }
        let encoded = utf8Encode(text)
        writeTag(fieldNumber: fieldNumber, wireType: ProtoWireType.lengthDelimited)
        writeRawVarint(Int64(encoded.count))
        writeRawBytes(encoded)
    }

    func writeMessage(_ fieldNumber: Int, _ encodedSubMessage: Data, writeIfEmpty: Bool = false) {
        if !writeIfEmpty && encodedSubMessage.isEmpty { return }
        writeTag(fieldNumber: fieldNumber, wireType: ProtoWireType.lengthDelimited)
        writeRawVarint(Int64(encodedSubMessage.count))
        writeRawBytes(encodedSubMessage)
    }

    func toData() -> Data {
        Data(buf)
    }
}

/// Protobuf 二进制反序列化读取器
nonisolated final class ProtoReader {
    private let bytes: [UInt8]
    private var pos: Int = 0

    init(_ data: Data) {
        self.bytes = Array(data)
    }

    var hasMore: Bool {
        pos < bytes.count
    }

    func readTag() -> ProtoTag? {
        guard pos < bytes.count else { return nil }
        let raw = readRawVarintLong()
        let wireType = Int(raw & 0x07)
        let fieldNumber = Int(UInt64(bitPattern: raw) >> 3)
        guard fieldNumber > 0 else { return nil }
        return ProtoTag(fieldNumber: fieldNumber, wireType: wireType)
    }

    func readRawVarintLong() -> Int64 {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        var count = 0
        while pos < bytes.count && count < 10 {
            let b = UInt64(bytes[pos])
            pos += 1
            result |= (b & 0x7F) << shift
            if (b & 0x80) == 0 {
                return Int64(bitPattern: result)
            }
            shift += 7
            count += 1
        }
        return Int64(bitPattern: result)
    }

    func readRawVarintInt() -> Int {
        Int(truncatingIfNeeded: readRawVarintLong())
    }

    func readInt32() -> Int {
        Int(Int32(truncatingIfNeeded: readRawVarintLong()))
    }

    func readBool() -> Bool {
        readRawVarintLong() != 0
    }

    func readFloat() -> Float {
        guard pos + 4 <= bytes.count else {
            pos = bytes.count
            return 0
        }
        let bits = UInt32(bytes[pos])
            | (UInt32(bytes[pos + 1]) << 8)
            | (UInt32(bytes[pos + 2]) << 16)
            | (UInt32(bytes[pos + 3]) << 24)
        pos += 4
        return Float(bitPattern: bits)
    }

    func readDouble() -> Double {
        guard pos + 8 <= bytes.count else {
            pos = bytes.count
            return 0
        }
        var bits: UInt64 = 0
        for i in 0..<8 {
            bits |= UInt64(bytes[pos + i]) << (i * 8)
        }
        pos += 8
        return Double(bitPattern: bits)
    }

    func readBytes() -> Data {
        let lenLong = readRawVarintLong()
        guard lenLong > 0, pos < bytes.count else {
            return Data()
        }
        let safeLen = Int(min(Int64(bytes.count - pos), lenLong))
        let end = pos + safeLen
        let out = Data(bytes[pos..<end])
        pos = end
        return out
    }

    func readString() -> String {
        let data = readBytes()
        guard !data.isEmpty else { return "" }
        return utf8Decode(data)
    }

    func readSubReader() -> ProtoReader {
        ProtoReader(readBytes())
    }

    /// 兼容读取 repeated int32 / uint32（自动支持 packed 与逐项编码）
    func readPackedVarints(wireType: Int, into target: inout [Int]) {
        if wireType == ProtoWireType.varint {
            target.append(readRawVarintInt())
            return
        }
        if wireType == ProtoWireType.lengthDelimited {
            let sub = readSubReader()
            while sub.hasMore {
                target.append(sub.readRawVarintInt())
            }
            return
        }
        skipField(wireType)
    }

    func skipField(_ wireType: Int) {
        switch wireType {
        case ProtoWireType.varint:
            _ = readRawVarintLong()
        case ProtoWireType.fixed64:
            pos = min(bytes.count, pos + 8)
        case ProtoWireType.lengthDelimited:
            let lenLong = readRawVarintLong()
            if lenLong > 0 {
                let safeLen = Int(min(Int64(bytes.count - pos), lenLong))
                pos = min(bytes.count, pos + safeLen)
            }
        case ProtoWireType.fixed32:
            pos = min(bytes.count, pos + 4)
        default:
            pos = bytes.count
        }
    }
}

/// 无损替换 Protobuf 二进制流中的指定字段，未命中字段保持原始编码字节完全不变
nonisolated func patchProtoFields(_ original: Data, fieldPatches: [Int: Data?]) -> Data {
    guard !fieldPatches.isEmpty else { return original }
    let bytes = Array(original)
    var out: [UInt8] = []
    out.reserveCapacity(max(64, bytes.count + 32))
    var offset = 0

    func readVarintEnd(_ start: Int) -> Int {
        var i = start
        var count = 0
        while i < bytes.count && count < 10 {
            let b = bytes[i]
            i += 1
            count += 1
            if (b & 0x80) == 0 { break }
        }
        return i
    }

    func readVarintVal(_ start: Int, _ end: Int) -> Int64 {
        var res: UInt64 = 0
        var shift: UInt64 = 0
        for i in start..<end {
            let b = UInt64(bytes[i])
            res |= (b & 0x7F) << shift
            shift += 7
        }
        return Int64(bitPattern: res)
    }

    while offset < bytes.count {
        let tagStart = offset
        let tagEnd = readVarintEnd(tagStart)
        let rawTag = readVarintVal(tagStart, tagEnd)
        let fieldNumber = Int(UInt64(bitPattern: rawTag) >> 3)
        let wireType = Int(rawTag & 0x07)
        if fieldNumber <= 0 { break }

        let valueEnd: Int
        switch wireType {
        case ProtoWireType.varint:
            valueEnd = readVarintEnd(tagEnd)
        case ProtoWireType.fixed64:
            valueEnd = min(bytes.count, tagEnd + 8)
        case ProtoWireType.lengthDelimited:
            let lenEnd = readVarintEnd(tagEnd)
            let lenVal = max(0, readVarintVal(tagEnd, lenEnd))
            let safeLen = Int(min(Int64(bytes.count - lenEnd), lenVal))
            valueEnd = min(bytes.count, lenEnd + safeLen)
        case ProtoWireType.fixed32:
            valueEnd = min(bytes.count, tagEnd + 4)
        default:
            valueEnd = bytes.count
        }

        if fieldPatches[fieldNumber] == nil && !fieldPatches.keys.contains(fieldNumber) {
            out.append(contentsOf: bytes[tagStart..<valueEnd])
        }
        offset = valueEnd
    }

    for key in fieldPatches.keys.sorted() {
        if let encodedFieldBytes = fieldPatches[key] ?? nil, !encodedFieldBytes.isEmpty {
            out.append(contentsOf: encodedFieldBytes)
        }
    }
    return Data(out)
}
