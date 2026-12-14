package top.pengyg.antiproxy.protocol

import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.Base64

const val WIRE_VARINT = 0
const val WIRE_FIXED64 = 1
const val WIRE_LENGTH_DELIMITED = 2
const val WIRE_FIXED32 = 5

data class ProtoTag(
    val fieldNumber: Int,
    val wireType: Int
)

/**
 * 将字符串编码为 UTF-8 字节序列（兼容四字节 Emoji 代理对）
 */
fun utf8Encode(text: String): ByteArray = text.toByteArray(Charsets.UTF_8)

/**
 * 将 UTF-8 字节序列解码为字符串
 */
fun utf8Decode(bytes: ByteArray): String = String(bytes, Charsets.UTF_8)

/**
 * 标准 Base64 编码
 */
fun base64Encode(bytes: ByteArray): String = Base64.getEncoder().encodeToString(bytes)

/**
 * 宽容 Base64 解码（兼容 URL 安全变体 - / _、空白过滤与缺省 "=" 补齐）
 */
fun base64Decode(raw: String): ByteArray {
    val clean = raw
        .replace('-', '+')
        .replace('_', '/')
        .replace(Regex("\\s+"), "")
    if (clean.isEmpty()) return ByteArray(0)
    val mod = clean.length % 4
    val padded = when (mod) {
        0 -> clean
        2 -> "$clean=="
        3 -> "$clean="
        else -> return ByteArray(0)
    }
    return try {
        Base64.getDecoder().decode(padded)
    } catch (_: Throwable) {
        ByteArray(0)
    }
}

/**
 * Protobuf 二进制序列化写入器（纯 Kotlin/JVM 实现，零外部依赖）
 */
class ProtoWriter(initialCapacity: Int = 128) {
    private var buf = ByteArray(maxOf(16, initialCapacity))
    private var pos = 0

    private fun ensureCapacity(extra: Int) {
        val needed = pos + extra
        if (needed <= buf.size) return
        var nextCap = buf.size * 2
        while (nextCap < needed) {
            nextCap *= 2
        }
        buf = buf.copyOf(nextCap)
    }

    private fun writeByte(b: Int) {
        ensureCapacity(1)
        buf[pos++] = (b and 0xFF).toByte()
    }

    private fun writeRawBytes(data: ByteArray) {
        if (data.isEmpty()) return
        ensureCapacity(data.size)
        System.arraycopy(data, 0, buf, pos, data.size)
        pos += data.size
    }

    /**
     * 写入 Varint（负数按 64-bit 二进制补码编码为 10 字节 varint）
     */
    fun writeRawVarint(value: Long) {
        var v = value
        while (true) {
            if ((v and 0x7FL.inv()) == 0L) {
                writeByte(v.toInt())
                return
            } else {
                writeByte((v.toInt() and 0x7F) or 0x80)
                v = v ushr 7
            }
        }
    }

    fun writeTag(fieldNumber: Int, wireType: Int) {
        val tag = (fieldNumber.toLong() shl 3) or (wireType and 0x07).toLong()
        writeRawVarint(tag)
    }

    fun writeVarint(fieldNumber: Int, value: Long, writeIfZero: Boolean = false) {
        if (!writeIfZero && value == 0L) return
        writeTag(fieldNumber, WIRE_VARINT)
        writeRawVarint(value)
    }

    fun writeInt32(fieldNumber: Int, value: Int, writeIfZero: Boolean = false) {
        writeVarint(fieldNumber, value.toLong(), writeIfZero)
    }

    fun writeUInt32(fieldNumber: Int, value: Long, writeIfZero: Boolean = false) {
        val unsigned = value and 0xFFFFFFFFL
        if (!writeIfZero && unsigned == 0L) return
        writeTag(fieldNumber, WIRE_VARINT)
        writeRawVarint(unsigned)
    }

    fun writeBool(fieldNumber: Int, value: Boolean, writeIfFalse: Boolean = false) {
        if (!writeIfFalse && !value) return
        writeTag(fieldNumber, WIRE_VARINT)
        writeByte(if (value) 1 else 0)
    }

    fun writeBytes(fieldNumber: Int, data: ByteArray, writeIfEmpty: Boolean = false) {
        if (!writeIfEmpty && data.isEmpty()) return
        writeTag(fieldNumber, WIRE_LENGTH_DELIMITED)
        writeRawVarint(data.size.toLong())
        writeRawBytes(data)
    }

    fun writeString(fieldNumber: Int, text: String, writeIfEmpty: Boolean = false) {
        if (!writeIfEmpty && text.isEmpty()) return
        val encoded = utf8Encode(text)
        writeTag(fieldNumber, WIRE_LENGTH_DELIMITED)
        writeRawVarint(encoded.size.toLong())
        writeRawBytes(encoded)
    }

    fun writeMessage(fieldNumber: Int, encodedSubMessage: ByteArray, writeIfEmpty: Boolean = false) {
        if (!writeIfEmpty && encodedSubMessage.isEmpty()) return
        writeTag(fieldNumber, WIRE_LENGTH_DELIMITED)
        writeRawVarint(encodedSubMessage.size.toLong())
        writeRawBytes(encodedSubMessage)
    }

    fun toBytes(): ByteArray = buf.copyOf(pos)
}

/**
 * Protobuf 二进制反序列化读取器（所有字节读取显式做 & 0xFF 防有符号扩展）
 */
class ProtoReader(private val data: ByteArray) {
    private var pos = 0

    fun hasMore(): Boolean = pos < data.size

    fun readTag(): ProtoTag? {
        if (pos >= data.size) return null
        val raw = readRawVarintLong()
        val wireType = (raw and 0x07L).toInt()
        val fieldNumber = (raw ushr 3).toInt()
        if (fieldNumber <= 0) return null
        return ProtoTag(fieldNumber = fieldNumber, wireType = wireType)
    }

    fun readRawVarintLong(): Long {
        var result = 0L
        var shift = 0
        var count = 0
        while (pos < data.size && count < 10) {
            val b = data[pos++].toInt() and 0xFF
            result = result or ((b.toLong() and 0x7FL) shl shift)
            if ((b and 0x80) == 0) {
                return result
            }
            shift += 7
            count++
        }
        return result
    }

    fun readRawVarintInt(): Int = readRawVarintLong().toInt()

    fun readInt32(): Int = readRawVarintLong().toInt()

    fun readBool(): Boolean = readRawVarintLong() != 0L

    fun readFloat(): Float {
        if (pos + 4 > data.size) {
            pos = data.size
            return 0f
        }
        val v = ByteBuffer.wrap(data, pos, 4).order(ByteOrder.LITTLE_ENDIAN).float
        pos += 4
        return v
    }

    fun readDouble(): Double {
        if (pos + 8 > data.size) {
            pos = data.size
            return 0.0
        }
        val v = ByteBuffer.wrap(data, pos, 8).order(ByteOrder.LITTLE_ENDIAN).double
        pos += 8
        return v
    }

    fun readBytes(): ByteArray {
        val lenLong = readRawVarintLong()
        if (lenLong <= 0L || pos >= data.size) {
            return ByteArray(0)
        }
        val safeLen = if (lenLong > Int.MAX_VALUE) Int.MAX_VALUE else lenLong.toInt()
        val end = minOf(data.size, pos + safeLen)
        val out = data.copyOfRange(pos, end)
        pos = end
        return out
    }

    fun readString(): String {
        val bytes = readBytes()
        if (bytes.isEmpty()) return ""
        return utf8Decode(bytes)
    }

    fun readSubReader(): ProtoReader = ProtoReader(readBytes())

    /**
     * 兼容读取 repeated int32 / uint32（自动支持 packed 与逐项编码）
     */
    fun readPackedVarints(wireType: Int, target: MutableList<Int>) {
        if (wireType == WIRE_VARINT) {
            target.add(readRawVarintInt())
            return
        }
        if (wireType == WIRE_LENGTH_DELIMITED) {
            val sub = readSubReader()
            while (sub.hasMore()) {
                target.add(sub.readRawVarintInt())
            }
            return
        }
        skipField(wireType)
    }

    fun skipField(wireType: Int) {
        when (wireType) {
            WIRE_VARINT -> readRawVarintLong()
            WIRE_FIXED64 -> pos = minOf(data.size, pos + 8)
            WIRE_LENGTH_DELIMITED -> {
                val lenLong = readRawVarintLong()
                if (lenLong > 0L) {
                    val safeLen = if (lenLong > Int.MAX_VALUE) Int.MAX_VALUE else lenLong.toInt()
                    pos = minOf(data.size, pos + safeLen)
                }
            }
            WIRE_FIXED32 -> pos = minOf(data.size, pos + 4)
            else -> pos = data.size
        }
    }
}

/**
 * 无损替换 Protobuf 二进制流中的指定字段，未命中字段保持原始编码字节完全不变
 */
fun patchProtoFields(original: ByteArray, fieldPatches: Map<Int, ByteArray?>): ByteArray {
    if (fieldPatches.isEmpty()) return original.copyOf()
    val out = java.io.ByteArrayOutputStream(maxOf(64, original.size + 32))
    var offset = 0

    fun readVarintEnd(start: Int): Int {
        var i = start
        var count = 0
        while (i < original.size && count < 10) {
            val b = original[i].toInt() and 0xFF
            i++
            count++
            if ((b and 0x80) == 0) break
        }
        return i
    }

    fun readVarintVal(start: Int, end: Int): Long {
        var res = 0L
        var shift = 0
        for (i in start until end) {
            val b = original[i].toInt() and 0xFF
            res = res or ((b.toLong() and 0x7FL) shl shift)
            shift += 7
        }
        return res
    }

    while (offset < original.size) {
        val tagStart = offset
        val tagEnd = readVarintEnd(tagStart)
        val rawTag = readVarintVal(tagStart, tagEnd)
        val fieldNumber = (rawTag ushr 3).toInt()
        val wireType = (rawTag and 0x07L).toInt()
        if (fieldNumber <= 0) break

        val valueEnd = when (wireType) {
            WIRE_VARINT -> readVarintEnd(tagEnd)
            WIRE_FIXED64 -> minOf(original.size, tagEnd + 8)
            WIRE_LENGTH_DELIMITED -> {
                val lenEnd = readVarintEnd(tagEnd)
                val lenVal = readVarintVal(tagEnd, lenEnd).coerceAtLeast(0L)
                val safeLen = if (lenVal > Int.MAX_VALUE) Int.MAX_VALUE else lenVal.toInt()
                minOf(original.size, lenEnd + safeLen)
            }
            WIRE_FIXED32 -> minOf(original.size, tagEnd + 4)
            else -> original.size
        }

        if (!fieldPatches.containsKey(fieldNumber)) {
            out.write(original, tagStart, valueEnd - tagStart)
        }
        offset = valueEnd
    }

    for (encodedFieldBytes in fieldPatches.values) {
        if (encodedFieldBytes != null && encodedFieldBytes.isNotEmpty()) {
            out.write(encodedFieldBytes)
        }
    }
    return out.toByteArray()
}
