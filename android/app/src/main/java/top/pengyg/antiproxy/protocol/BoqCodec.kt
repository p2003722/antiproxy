package top.pengyg.antiproxy.protocol

import org.json.JSONArray
import org.json.JSONObject
import java.security.MessageDigest

const val CONNECT_FLAG_DATA = 0x00
const val CONNECT_FLAG_END_STREAM = 0x02

data class ConnectFrame(
    val flags: Int,
    val payload: ByteArray
)

data class ProxyHeaderEntry(
    val key: String,
    val value: String
)

data class ProxyCommandDecoded(
    val payload: ByteArray,
    val headers: List<ProxyHeaderEntry>
)

data class BoqStreamStatus(
    val code: Int,
    val message: String
)

/**
 * 编码 Connect 5 字节长度前缀帧：[flags:1B][length:4B BE][protoBytes]
 */
fun encodeConnectFrame(protoBytes: ByteArray, flags: Int = CONNECT_FLAG_DATA): ByteArray {
    val len = protoBytes.size
    val out = ByteArray(5 + len)
    out[0] = (flags and 0xFF).toByte()
    out[1] = ((len ushr 24) and 0xFF).toByte()
    out[2] = ((len ushr 16) and 0xFF).toByte()
    out[3] = ((len ushr 8) and 0xFF).toByte()
    out[4] = (len and 0xFF).toByte()
    if (len > 0) {
        System.arraycopy(protoBytes, 0, out, 5, len)
    }
    return out
}

/**
 * Connect 有状态流式拆帧器（处理任意分片边界与多帧粘包）
 */
class ConnectFrameDecoder {
    private var buffer = ByteArray(0)

    fun push(chunk: ByteArray): List<ConnectFrame> {
        if (chunk.isEmpty()) return emptyList()
        val merged = ByteArray(buffer.size + chunk.size)
        System.arraycopy(buffer, 0, merged, 0, buffer.size)
        System.arraycopy(chunk, 0, merged, buffer.size, chunk.size)
        buffer = merged

        val frames = mutableListOf<ConnectFrame>()
        var offset = 0
        while (offset + 5 <= buffer.size) {
            val flags = buffer[offset].toInt() and 0xFF
            val lenLong = ((buffer[offset + 1].toInt() and 0xFF).toLong() shl 24) or
                ((buffer[offset + 2].toInt() and 0xFF).toLong() shl 16) or
                ((buffer[offset + 3].toInt() and 0xFF).toLong() shl 8) or
                (buffer[offset + 4].toInt() and 0xFF).toLong()
            if (lenLong > buffer.size - offset - 5) {
                break
            }
            val len = lenLong.toInt()
            val payload = buffer.copyOfRange(offset + 5, offset + 5 + len)
            frames.add(ConnectFrame(flags = flags, payload = payload))
            offset += 5 + len
        }
        if (offset > 0) {
            buffer = buffer.copyOfRange(offset, buffer.size)
        }
        return frames
    }

    fun reset() {
        buffer = ByteArray(0)
    }
}

/**
 * 解析 Connect flags=0x02 末尾帧中的错误详情
 */
fun parseConnectEndError(payload: ByteArray): String? {
    if (payload.isEmpty()) return null
    val text = utf8Decode(payload).trim()
    if (text.isEmpty() || text == "{}") return null
    return try {
        val obj = JSONObject(text)
        val err = obj.optJSONObject("error") ?: return null
        val msg = err.optString("message", "")
        val code = err.optString("code", "").ifEmpty { "unknown" }
        if (msg.isNotEmpty()) "$code: $msg" else code
    } catch (_: Throwable) {
        null
    }
}

/**
 * 增量 UTF-8 字节流解码器（保留尚未凑齐的多字节前缀，防止跨包乱码）
 */
class Utf8StreamDecoder {
    private var pending = ByteArray(0)

    fun push(chunk: ByteArray): String {
        if (chunk.isEmpty()) return ""
        val combined = ByteArray(pending.size + chunk.size)
        System.arraycopy(pending, 0, combined, 0, pending.size)
        System.arraycopy(chunk, 0, combined, pending.size, chunk.size)

        var cutPos = combined.size
        // 从末尾向前回溯最多 3 字节查找被截断的多字节 UTF-8 起始字节
        var back = 1
        while (back <= 3 && combined.size - back >= 0) {
            val idx = combined.size - back
            val b = combined[idx].toInt() and 0xFF
            if ((b and 0x80) == 0) {
                break
            }
            if ((b and 0xC0) == 0xC0) {
                val expectedLen = when {
                    (b and 0xE0) == 0xC0 -> 2
                    (b and 0xF0) == 0xE0 -> 3
                    (b and 0xF8) == 0xF0 -> 4
                    else -> 0
                }
                if (expectedLen > 0 && back < expectedLen) {
                    cutPos = idx
                }
                break
            }
            back++
        }

        val completeSlice = if (cutPos == combined.size) combined else combined.copyOfRange(0, cutPos)
        pending = if (cutPos < combined.size) combined.copyOfRange(cutPos, combined.size) else ByteArray(0)
        return if (completeSlice.isNotEmpty()) utf8Decode(completeSlice) else ""
    }

    fun flush(): String {
        if (pending.isEmpty()) return ""
        val rest = utf8Decode(pending)
        pending = ByteArray(0)
        return rest
    }
}

/**
 * 剔除 Google Boq 可能携带的反 XSSI 前缀 ")]}'"
 */
fun stripJsonAntiXssi(raw: String): String {
    var s = raw.trim()
    if (s.startsWith(")]}'")) {
        val newlineIdx = s.indexOf('\n')
        s = if (newlineIdx >= 0) {
            s.substring(newlineIdx + 1).trim()
        } else {
            s.substring(4).trim()
        }
    }
    return s
}

/**
 * 构造 ListInstances 请求 JSPB JSON 体
 */
fun buildListInstancesBody(): String = "[]"

/**
 * 解析 ListInstances 响应 JSPB JSON（field 1: repeated InstanceDetails）
 */
fun parseListInstancesResponse(rawJson: String): List<RemoteInstance> {
    val cleaned = stripJsonAntiXssi(rawJson)
    if (cleaned.isEmpty()) return emptyList()
    val parsed = JSONArray(cleaned)
    if (parsed.length() == 0) return emptyList()
    val rawInstances = parsed.opt(0) as? JSONArray ?: return emptyList()

    val out = mutableListOf<RemoteInstance>()
    for (i in 0 until rawInstances.length()) {
        val item = rawInstances.opt(i) as? JSONArray ?: continue
        val uuid = item.opt(0) as? String ?: ""
        if (uuid.isEmpty()) continue

        var name = ""
        var version = ""
        var supportsChunking = false
        var webrtcMeshReady = false
        val meta = if (item.length() > 1) item.opt(1) as? JSONArray else null
        if (meta != null) {
            name = meta.opt(0) as? String ?: ""
            version = meta.opt(1) as? String ?: ""
            supportsChunking = meta.opt(2) == true
            webrtcMeshReady = meta.opt(3) == true
        }

        val status = if (item.length() > 2) (item.opt(2) as? Number)?.toInt() ?: 0 else 0
        var lastUpdatedSec = 0L
        val ts = if (item.length() > 3) item.opt(3) as? JSONArray else null
        if (ts != null && ts.length() > 0) {
            when (val secRaw = ts.opt(0)) {
                is Number -> lastUpdatedSec = secRaw.toLong()
                is String -> lastUpdatedSec = secRaw.toLongOrNull() ?: 0L
            }
        }

        out.add(
            RemoteInstance(
                uuid = uuid,
                name = name.ifEmpty { "主机-${uuid.take(6)}" },
                version = version,
                supportsChunking = supportsChunking,
                webrtcMeshReady = webrtcMeshReady,
                status = status,
                lastUpdatedSec = lastUpdatedSec
            )
        )
    }
    return out
}

/**
 * 构造 ProxyCommand / StreamProxyCommand 请求 JSPB JSON 信封
 */
fun buildProxyCommandBody(
    instanceUuid: String,
    rpcPath: String,
    payloadBytes: ByteArray,
    isStreaming: Boolean,
    userAgent: String
): String {
    val b64 = base64Encode(payloadBytes)
    val headersList = JSONArray()
    if (!isStreaming) {
        headersList.put(JSONArray().put("content-type").put("application/proto"))
    }
    headersList.put(JSONArray().put("x-is-streaming").put(if (isStreaming) "true" else "false"))
    headersList.put(JSONArray().put("x-jetski-remote-control-user-agent").put(userAgent))
    return JSONArray()
        .put(instanceUuid)
        .put(rpcPath)
        .put(b64)
        .put(headersList)
        .toString()
}

/**
 * 解析单帧 ProxyCommandResponse JSPB 数组：[payloadBase64, headers]
 */
fun parseProxyCommandArray(arr: JSONArray): ProxyCommandDecoded {
    val b64 = if (arr.length() > 0) arr.opt(0) as? String ?: "" else ""
    val payload = if (b64.isNotEmpty()) base64Decode(b64) else ByteArray(0)
    val headers = mutableListOf<ProxyHeaderEntry>()
    val rawHeaders = if (arr.length() > 1) arr.opt(1) as? JSONArray else null
    if (rawHeaders != null) {
        for (i in 0 until rawHeaders.length()) {
            val pair = rawHeaders.opt(i) as? JSONArray ?: continue
            if (pair.length() >= 2) {
                val k = pair.opt(0) as? String ?: ""
                val v = pair.opt(1) as? String ?: ""
                if (k.isNotEmpty()) {
                    headers.add(ProxyHeaderEntry(key = k, value = v))
                }
            }
        }
    }
    return ProxyCommandDecoded(payload = payload, headers = headers)
}

/**
 * 解析一元 ProxyCommand 响应文本
 */
fun parseProxyCommandResponse(rawJson: String): ProxyCommandDecoded {
    val cleaned = stripJsonAntiXssi(rawJson)
    if (cleaned.isEmpty()) return ProxyCommandDecoded(ByteArray(0), emptyList())
    val parsed = JSONArray(cleaned)
    return parseProxyCommandArray(parsed)
}

/**
 * Boq StreamProxyCommand 渐进二维 JSON 数组流式解析器
 * 服务端输出结构：[[frame0, frame1, ...], [statusCode, statusMessage, metadata]]
 */
class BoqStreamJsonParser(
    private val onFrame: (ProxyCommandDecoded) -> Unit,
    private val onStatus: (BoqStreamStatus) -> Unit
) {
    private val utf8Decoder = Utf8StreamDecoder()
    private val textBuffer = StringBuilder()
    private var scanIdx = 0
    private var prefixHandled = false
    private var depth = 0
    private var inString = false
    private var escaped = false

    // 状态机阶段：0=等待根数组, 1=等待frames子数组或status, 2=在frames子数组内, 3=frames已结束等待status, 4=已完成
    private var stage = 0
    private var captureStartIdx = -1

    fun pushBytes(chunk: ByteArray) {
        val text = utf8Decoder.push(chunk)
        if (text.isNotEmpty()) {
            pushText(text)
        }
    }

    fun finish() {
        val rest = utf8Decoder.flush()
        if (rest.isNotEmpty()) {
            pushText(rest)
        }
    }

    fun pushText(text: String) {
        if (text.isEmpty()) return
        textBuffer.append(text)

        if (!prefixHandled) {
            val trimmedStart = textBuffer.toString().trimStart()
            if (trimmedStart.length < 4 && !trimmedStart.startsWith("[")) {
                return
            }
            val cleaned = if (trimmedStart.startsWith(")]}'")) {
                val idx = trimmedStart.indexOf('\n')
                if (idx < 0 && trimmedStart.length < 8) {
                    return
                }
                if (idx >= 0) trimmedStart.substring(idx + 1) else trimmedStart.substring(4)
            } else {
                trimmedStart
            }
            textBuffer.setLength(0)
            textBuffer.append(cleaned)
            scanIdx = 0
            prefixHandled = true
        }

        while (scanIdx < textBuffer.length) {
            val ch = textBuffer[scanIdx]

            if (inString) {
                if (escaped) {
                    escaped = false
                } else if (ch == '\\') {
                    escaped = true
                } else if (ch == '"') {
                    inString = false
                }
                scanIdx++
                continue
            }

            if (ch == '"') {
                inString = true
                scanIdx++
                continue
            }

            if (ch == '[') {
                depth++
                if (stage == 0 && depth == 1) {
                    stage = 1
                } else if (stage == 1 && depth == 2) {
                    stage = 2
                } else if (stage == 2 && depth == 3) {
                    captureStartIdx = scanIdx
                } else if (stage == 3 && depth == 2) {
                    captureStartIdx = scanIdx
                }
            } else if (ch == ']') {
                if (stage == 2 && depth == 3 && captureStartIdx >= 0) {
                    val frameStr = textBuffer.substring(captureStartIdx, scanIdx + 1)
                    captureStartIdx = -1
                    compactBuffer(scanIdx + 1)
                    depth--
                    emitParsedFrame(frameStr)
                    continue
                } else if (stage == 2 && depth == 2) {
                    stage = 3
                    compactBuffer(scanIdx + 1)
                    depth--
                    continue
                } else if (stage == 3 && depth == 2 && captureStartIdx >= 0) {
                    val statusStr = textBuffer.substring(captureStartIdx, scanIdx + 1)
                    captureStartIdx = -1
                    stage = 4
                    compactBuffer(scanIdx + 1)
                    depth--
                    emitParsedStatus(statusStr)
                    continue
                }
                depth = maxOf(0, depth - 1)
            }

            scanIdx++
        }
    }

    private fun compactBuffer(consumedUntil: Int) {
        if (consumedUntil >= textBuffer.length) {
            textBuffer.setLength(0)
        } else if (consumedUntil > 0) {
            textBuffer.delete(0, consumedUntil)
        }
        scanIdx = 0
    }

    private fun emitParsedFrame(frameJson: String) {
        val parsed = try {
            JSONArray(frameJson)
        } catch (_: Throwable) {
            return
        }
        if (parsed.length() >= 2 && parsed.opt(0) is Number && parsed.opt(1) is String) {
            val code = (parsed.opt(0) as Number).toInt()
            val msg = parsed.opt(1) as String
            onStatus(BoqStreamStatus(code = code, message = msg))
            return
        }
        val decoded = parseProxyCommandArray(parsed)
        onFrame(decoded)
    }

    private fun emitParsedStatus(statusJson: String) {
        val parsed = try {
            JSONArray(statusJson)
        } catch (_: Throwable) {
            return
        }
        if (parsed.length() >= 1) {
            val code = (parsed.opt(0) as? Number)?.toInt() ?: 0
            val msg = if (parsed.length() >= 2) parsed.opt(1) as? String ?: "" else ""
            onStatus(BoqStreamStatus(code = code, message = msg))
        }
    }
}

/**
 * 标准 SHA-1 摘要实现（输出 40 位小写十六进制，用于 Google SAPISIDHASH 计算）
 */
fun sha1Hex(input: String): String {
    val digest = MessageDigest.getInstance("SHA-1").digest(utf8Encode(input))
    val sb = StringBuilder(digest.size * 2)
    for (b in digest) {
        val v = b.toInt() and 0xFF
        sb.append(Character.forDigit(v ushr 4, 16))
        sb.append(Character.forDigit(v and 0x0F, 16))
    }
    return sb.toString()
}

/**
 * 从 Cookie 串中按精确键名提取首个非空 Cookie 值（保留内部 "="）
 */
fun extractCookieValue(rawCookie: String, targetName: String): String {
    if (rawCookie.isEmpty() || targetName.isEmpty()) return ""
    val parts = rawCookie.split(';')
    for (rawPart in parts) {
        val entry = rawPart.trim()
        if (entry.isEmpty()) continue
        val eqIdx = entry.indexOf('=')
        if (eqIdx <= 0) continue
        val key = entry.substring(0, eqIdx).trim()
        if (key == targetName) {
            val value = entry.substring(eqIdx + 1).trim()
            if (value.isNotEmpty()) {
                return value
            }
        }
    }
    return ""
}

/**
 * 构造 Google Boq 第一方 Authorization 签名头（SAPISIDHASH / SAPISID1PHASH / SAPISID3PHASH）
 */
fun buildGoogleFirstPartyAuthHeader(
    rawCookie: String,
    origin: String,
    timestampSec: Long? = null
): String {
    val ts = timestampSec ?: (System.currentTimeMillis() / 1000L)
    val cleanOrigin = origin.trimEnd('/')
    val schemes = listOf(
        "SAPISID" to "SAPISIDHASH",
        "__Secure-1PAPISID" to "SAPISID1PHASH",
        "__Secure-3PAPISID" to "SAPISID3PHASH"
    )
    val tokens = mutableListOf<String>()
    for ((cookieName, schemeName) in schemes) {
        val cookieVal = extractCookieValue(rawCookie, cookieName)
        if (cookieVal.isNotEmpty()) {
            val digest = sha1Hex("$ts $cookieVal $cleanOrigin")
            tokens.add("$schemeName ${ts}_$digest")
        }
    }
    return tokens.joinToString(" ")
}
