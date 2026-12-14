package top.pengyg.antiproxy.protocol

import java.net.URLDecoder

private val FILE_FRAGMENT_LINE_REGEX = Regex(
    "^L?(\\d+)(?:[C:]\\d+)?(?:-(?:L?(\\d+)(?:[C:]\\d+)?))?$",
    RegexOption.IGNORE_CASE
)
private val WINDOWS_ABS_PATH_REGEX = Regex("^[A-Za-z]:[/\\\\].*$")
private val FILE_URI_DRIVE_REGEX = Regex("^file:///([A-Za-z])(?::|%3[Aa])/(.*)$")

private val IMAGE_EXTENSIONS = setOf("png", "jpg", "jpeg", "webp", "gif", "bmp", "ico")
private val MARKDOWN_EXTENSIONS = setOf("md", "markdown", "mdx")
private val BINARY_EXTENSIONS = setOf(
    "pdf", "zip", "tar", "gz", "tgz", "rar", "7z", "jar", "aar", "apk", "ipa",
    "so", "dll", "exe", "dylib", "class", "dex", "wasm", "bin", "dat",
    "mp4", "mov", "webm", "mkv", "avi", "mp3", "wav", "ogg", "m4a", "flac", "aac",
    "ttf", "otf", "woff", "woff2", "db", "sqlite", "sqlite3"
)

/**
 * 安全的 URI 百分号解码（保留字面 '+' 不被当作空格）
 */
fun safeUrlDecodePath(raw: String): String {
    if (!raw.contains('%')) return raw
    return try {
        URLDecoder.decode(raw.replace("+", "%2B"), "UTF-8")
    } catch (_: Throwable) {
        raw
    }
}

/**
 * 依据图片文件头魔数嗅探精确 MIME 类型
 */
fun sniffImageMime(bytes: ByteArray): String? {
    if (bytes.size >= 8 &&
        bytes[0] == 0x89.toByte() &&
        bytes[1] == 0x50.toByte() &&
        bytes[2] == 0x4E.toByte() &&
        bytes[3] == 0x47.toByte()
    ) {
        return "image/png"
    }
    if (bytes.size >= 3 &&
        bytes[0] == 0xFF.toByte() &&
        bytes[1] == 0xD8.toByte() &&
        bytes[2] == 0xFF.toByte()
    ) {
        return "image/jpeg"
    }
    if (bytes.size >= 6) {
        val hdr = String(bytes, 0, 6, Charsets.US_ASCII)
        if (hdr == "GIF87a" || hdr == "GIF89a") {
            return "image/gif"
        }
    }
    if (bytes.size >= 12) {
        val riff = String(bytes, 0, 4, Charsets.US_ASCII)
        val webp = String(bytes, 8, 4, Charsets.US_ASCII)
        if (riff == "RIFF" && webp == "WEBP") {
            return "image/webp"
        }
    }
    if (bytes.size >= 2 && bytes[0] == 0x42.toByte() && bytes[1] == 0x4D.toByte()) {
        return "image/bmp"
    }
    return null
}

/**
 * 根据路径或文件名推导常见 MIME 类型
 */
fun guessMimeTypeByFileName(fileName: String): String {
    return when (fileName.substringAfterLast('.', "").lowercase()) {
        "jpg", "jpeg" -> "image/jpeg"
        "png" -> "image/png"
        "webp" -> "image/webp"
        "gif" -> "image/gif"
        "bmp" -> "image/bmp"
        "ico" -> "image/x-icon"
        "svg" -> "image/svg+xml"
        "md", "markdown", "mdx" -> "text/markdown"
        "json" -> "application/json"
        "pdf" -> "application/pdf"
        "wav" -> "audio/wav"
        "m4a" -> "audio/mp4"
        "mp3" -> "audio/mpeg"
        "ogg" -> "audio/ogg"
        "mp4" -> "video/mp4"
        "webm" -> "video/webm"
        "zip" -> "application/zip"
        else -> "application/octet-stream"
    }
}

/**
 * 解析 Markdown 或过程卡片中的 file:// 链接、本地路径与行号锚点（如 #L123-L145）
 */
fun parseFileLink(rawUrl: String, workspaceUri: String = ""): ParsedFileLink {
    val trimmed = rawUrl.trim()
    val hashIdx = trimmed.indexOf('#')
    val rawNoFrag = if (hashIdx >= 0) trimmed.substring(0, hashIdx) else trimmed
    val fragment = if (hashIdx >= 0 && hashIdx + 1 < trimmed.length) {
        safeUrlDecodePath(trimmed.substring(hashIdx + 1).trim())
    } else {
        ""
    }

    var startLine: Int? = null
    var endLine: Int? = null
    if (fragment.isNotEmpty()) {
        val m = FILE_FRAGMENT_LINE_REGEX.matchEntire(fragment)
        if (m != null) {
            val s = m.groupValues[1].toIntOrNull()
            val e = m.groupValues[2].toIntOrNull()
            if (s != null && s > 0) {
                if (e != null && e > 0) {
                    startLine = minOf(s, e)
                    endLine = maxOf(s, e)
                } else {
                    startLine = s
                    endLine = s
                }
            }
        }
    }

    val normalizedNoFrag = rawNoFrag.replace('\\', '/')
    val cleanUri = when {
        normalizedNoFrag.startsWith("file://", ignoreCase = true) -> {
            "file://" + normalizedNoFrag.substring(7)
        }
        normalizedNoFrag.startsWith("file:/", ignoreCase = true) -> {
            "file:///" + normalizedNoFrag.substring(6).trimStart('/')
        }
        WINDOWS_ABS_PATH_REGEX.matches(rawNoFrag) -> {
            "file:///${normalizedNoFrag.trimStart('/')}"
        }
        normalizedNoFrag.startsWith("/") -> {
            "file://$normalizedNoFrag"
        }
        normalizedNoFrag.contains("://") -> normalizedNoFrag
        else -> {
            val wsClean = normalizeWorkspaceBaseUri(workspaceUri)
            if (wsClean.isNotEmpty()) {
                "${wsClean.trimEnd('/')}/${normalizedNoFrag.trimStart('/')}"
            } else {
                "file:///${normalizedNoFrag.trimStart('/')}"
            }
        }
    }

    val decodedFullPath = extractHumanReadablePath(cleanUri)
    val decodedWsPath = if (workspaceUri.isNotBlank()) {
        extractHumanReadablePath(normalizeWorkspaceBaseUri(workspaceUri)).trimEnd('/')
    } else {
        ""
    }

    val displayPath = if (decodedWsPath.isNotEmpty() &&
        decodedFullPath.startsWith("$decodedWsPath/", ignoreCase = true)
    ) {
        decodedFullPath.substring(decodedWsPath.length + 1)
    } else {
        decodedFullPath
    }.ifEmpty { rawNoFrag }

    val fileName = displayPath.trimEnd('/').substringAfterLast('/').ifEmpty { displayPath }

    return ParsedFileLink(
        rawUrl = rawUrl,
        cleanUri = cleanUri,
        displayPath = displayPath,
        fileName = fileName,
        startLine = startLine,
        endLine = endLine
    )
}

private fun normalizeWorkspaceBaseUri(workspaceUri: String): String {
    val ws = workspaceUri.trim().replace('\\', '/')
    if (ws.isEmpty()) return ""
    return when {
        ws.startsWith("file://", ignoreCase = true) -> "file://" + ws.substring(7)
        WINDOWS_ABS_PATH_REGEX.matches(ws) -> "file:///${ws.trimStart('/')}"
        ws.startsWith("/") -> "file://$ws"
        else -> "file:///${ws.trimStart('/')}"
    }
}

private fun extractHumanReadablePath(uriOrPath: String): String {
    val body = when {
        uriOrPath.startsWith("file:///", ignoreCase = true) -> uriOrPath.substring(7)
        uriOrPath.startsWith("file://", ignoreCase = true) -> uriOrPath.substring(7)
        else -> uriOrPath
    }
    val decoded = safeUrlDecodePath(body).replace('\\', '/')
    // 将 /c:/Users/... 规整为 c:/Users/...
    return if (decoded.length >= 3 && decoded[0] == '/' && decoded[1].isLetter() && decoded[2] == ':') {
        decoded.substring(1)
    } else {
        decoded
    }
}

/**
 * 为跨平台路径差异（Windows 盘符大小写、冒号编码与空格编码）生成候选 file:// URI 列表
 */
fun buildFallbackFileUriVariants(cleanUri: String): List<String> {
    val out = LinkedHashSet<String>()
    val trimmed = cleanUri.trim()
    if (trimmed.isEmpty()) return emptyList()
    out.add(trimmed)

    fun addSpaceVariants(candidate: String) {
        out.add(candidate)
        if (candidate.contains(' ')) {
            out.add(candidate.replace(" ", "%20"))
        }
        if (candidate.contains("%20")) {
            out.add(candidate.replace("%20", " "))
        }
    }

    addSpaceVariants(trimmed)

    val driveMatch = FILE_URI_DRIVE_REGEX.matchEntire(trimmed)
    if (driveMatch != null) {
        val drive = driveMatch.groupValues[1]
        val rest = driveMatch.groupValues[2]
        val candidates = listOf(
            "file:///${drive.lowercase()}:/$rest",
            "file:///${drive.uppercase()}:/$rest",
            "file:///${drive.lowercase()}%3A/$rest",
            "file:///${drive.uppercase()}%3A/$rest"
        )
        candidates.forEach { addSpaceVariants(it) }
    }
    return out.toList()
}

/**
 * 根据扩展名与文件头内容分类远端文件（图片 / Markdown / 二进制 / 纯文本代码）
 */
fun classifyRemoteFileContent(
    fileName: String,
    mimeHint: String = "",
    bytes: ByteArray
): Pair<RemoteFileContentKind, String> {
    val ext = fileName.substringAfterLast('.', "").lowercase()
    val sniffedImg = sniffImageMime(bytes)

    if (ext in IMAGE_EXTENSIONS || sniffedImg != null || mimeHint.startsWith("image/", ignoreCase = true)) {
        if (ext != "svg") {
            val mime = sniffedImg
                ?: mimeHint.takeIf { it.startsWith("image/", ignoreCase = true) }
                ?: guessMimeTypeByFileName(fileName)
            return RemoteFileContentKind.IMAGE to mime
        }
    }

    if (ext in MARKDOWN_EXTENSIONS) {
        return RemoteFileContentKind.MARKDOWN to "text/markdown"
    }

    if (ext in BINARY_EXTENSIONS) {
        return RemoteFileContentKind.BINARY to guessMimeTypeByFileName(fileName)
    }

    // 魔数检测 NUL 字节识别未知二进制文件（排除常见 UTF-16 BOM）
    val hasUtf16Bom = bytes.size >= 2 && (
        (bytes[0] == 0xFF.toByte() && bytes[1] == 0xFE.toByte()) ||
            (bytes[0] == 0xFE.toByte() && bytes[1] == 0xFF.toByte())
        )
    if (!hasUtf16Bom && bytes.isNotEmpty()) {
        val inspectLen = minOf(bytes.size, 8000)
        for (i in 0 until inspectLen) {
            if (bytes[i] == 0.toByte()) {
                return RemoteFileContentKind.BINARY to guessMimeTypeByFileName(fileName)
            }
        }
    }

    return RemoteFileContentKind.TEXT to "text/plain"
}

/**
 * 依据文件名推断代码高亮语言标识
 */
fun inferCodeLanguageFromFileName(fileName: String): String {
    return when (fileName.substringAfterLast('.', "").lowercase()) {
        "kt", "kts" -> "kotlin"
        "java" -> "java"
        "ts", "tsx" -> "typescript"
        "js", "jsx", "mjs", "cjs" -> "javascript"
        "py", "pyw" -> "python"
        "go" -> "go"
        "rs" -> "rust"
        "swift" -> "swift"
        "c", "h", "cpp", "cc", "hpp" -> "cpp"
        "cs" -> "csharp"
        "json", "json5" -> "json"
        "xml", "html", "htm", "svg" -> "xml"
        "yaml", "yml" -> "yaml"
        "toml" -> "toml"
        "sh", "bash", "zsh" -> "bash"
        "ps1" -> "powershell"
        "sql" -> "sql"
        "md", "markdown" -> "markdown"
        "gradle" -> "groovy"
        "properties", "conf", "ini", "env" -> "ini"
        else -> ""
    }
}

/**
 * 格式化可读字节大小
 */
fun formatReadableFileSize(bytes: Long): String {
    if (bytes <= 0L) return ""
    return when {
        bytes < 1024L -> "$bytes B"
        bytes < 1024L * 1024L -> String.format(java.util.Locale.US, "%.1f KB", bytes / 1024.0)
        else -> String.format(java.util.Locale.US, "%.1f MB", bytes / (1024.0 * 1024.0))
    }
}
