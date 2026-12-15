import Foundation

private nonisolated let fileFragmentLineRegex = try! NSRegularExpression(
    pattern: "^L?(\\d+)(?:[C:]\\d+)?(?:-(?:L?(\\d+)(?:[C:]\\d+)?))?$",
    options: [.caseInsensitive]
)
private nonisolated let windowsAbsPathRegex = try! NSRegularExpression(pattern: "^[A-Za-z]:[/\\\\].*$")
private nonisolated let fileUriDriveRegex = try! NSRegularExpression(pattern: "^file:///([A-Za-z])(?::|%3[Aa])/(.*)$")

private nonisolated let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "webp", "gif", "bmp", "ico", "heic", "heif"]
private nonisolated let markdownExtensions: Set<String> = ["md", "markdown", "mdx"]
private nonisolated let binaryExtensions: Set<String> = [
    "pdf", "zip", "tar", "gz", "tgz", "rar", "7z", "jar", "aar", "apk", "ipa",
    "so", "dll", "exe", "dylib", "class", "dex", "wasm", "bin", "dat",
    "mp4", "mov", "webm", "mkv", "avi", "mp3", "wav", "ogg", "m4a", "flac", "aac",
    "ttf", "otf", "woff", "woff2", "db", "sqlite", "sqlite3"
]

/// 安全的 URI 百分号解码（保留字面 '+' 不被当作空格）
nonisolated func safeUrlDecodePath(_ raw: String) -> String {
    guard raw.contains("%") else { return raw }
    return raw.removingPercentEncoding ?? raw
}

/// 依据图片文件头魔数嗅探精确 MIME 类型
nonisolated func sniffImageMime(_ data: Data) -> String? {
    let bytes = Array(data.prefix(16))
    if bytes.count >= 8 && bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47 {
        return "image/png"
    }
    if bytes.count >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF {
        return "image/jpeg"
    }
    if bytes.count >= 6 {
        let hdr = String(bytes: bytes[0..<6], encoding: .ascii)
        if hdr == "GIF87a" || hdr == "GIF89a" {
            return "image/gif"
        }
    }
    if bytes.count >= 12 {
        let riff = String(bytes: bytes[0..<4], encoding: .ascii)
        let webp = String(bytes: bytes[8..<12], encoding: .ascii)
        if riff == "RIFF" && webp == "WEBP" {
            return "image/webp"
        }
    }
    if bytes.count >= 2 && bytes[0] == 0x42 && bytes[1] == 0x4D {
        return "image/bmp"
    }
    return nil
}

/// 根据路径或文件名推导常见 MIME 类型
nonisolated func guessMimeTypeByFileName(_ fileName: String) -> String {
    let ext = (fileName as NSString).pathExtension.lowercased()
    switch ext {
    case "jpg", "jpeg": return "image/jpeg"
    case "png": return "image/png"
    case "webp": return "image/webp"
    case "gif": return "image/gif"
    case "bmp": return "image/bmp"
    case "ico": return "image/x-icon"
    case "heic", "heif": return "image/heic"
    case "svg": return "image/svg+xml"
    case "md", "markdown", "mdx": return "text/markdown"
    case "json": return "application/json"
    case "pdf": return "application/pdf"
    case "wav": return "audio/wav"
    case "m4a": return "audio/mp4"
    case "mp3": return "audio/mpeg"
    case "ogg": return "audio/ogg"
    case "mp4": return "video/mp4"
    case "webm": return "video/webm"
    case "zip": return "application/zip"
    default: return "application/octet-stream"
    }
}

/// 解析 Markdown 或过程卡片中的 file:// 链接、本地路径与行号锚点（如 #L123-L145）
nonisolated func parseFileLink(_ rawUrl: String, workspaceUri: String = "") -> ParsedFileLink {
    let trimmed = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
    let rawNoFrag: String
    let fragment: String
    if let hashIdx = trimmed.firstIndex(of: "#") {
        rawNoFrag = String(trimmed[..<hashIdx])
        let afterHash = trimmed.index(after: hashIdx)
        fragment = afterHash < trimmed.endIndex
            ? safeUrlDecodePath(String(trimmed[afterHash...]).trimmingCharacters(in: .whitespacesAndNewlines))
            : ""
    } else {
        rawNoFrag = trimmed
        fragment = ""
    }

    var startLine: Int? = nil
    var endLine: Int? = nil
    if !fragment.isEmpty {
        let range = NSRange(fragment.startIndex..<fragment.endIndex, in: fragment)
        if let m = fileFragmentLineRegex.firstMatch(in: fragment, options: [], range: range) {
            let sStr = m.range(at: 1).location != NSNotFound ? String(fragment[Range(m.range(at: 1), in: fragment)!]) : ""
            let eStr = m.range(at: 2).location != NSNotFound ? String(fragment[Range(m.range(at: 2), in: fragment)!]) : ""
            if let s = Int(sStr), s > 0 {
                if let e = Int(eStr), e > 0 {
                    startLine = min(s, e)
                    endLine = max(s, e)
                } else {
                    startLine = s
                    endLine = s
                }
            }
        }
    }

    let normalizedNoFrag = rawNoFrag.replacing("\\", with: "/")
    let lowerNoFrag = normalizedNoFrag.lowercased()
    let cleanUri: String
    if lowerNoFrag.hasPrefix("file://") {
        cleanUri = "file://" + String(normalizedNoFrag.dropFirst(7))
    } else if lowerNoFrag.hasPrefix("file:/") {
        let rest = String(normalizedNoFrag.dropFirst(6)).drop(while: { $0 == "/" })
        cleanUri = "file:///" + String(rest)
    } else if matchesWindowsAbsPath(rawNoFrag) {
        let rest = normalizedNoFrag.drop(while: { $0 == "/" })
        cleanUri = "file:///" + String(rest)
    } else if normalizedNoFrag.hasPrefix("/") {
        cleanUri = "file://" + normalizedNoFrag
    } else if normalizedNoFrag.contains("://") {
        cleanUri = normalizedNoFrag
    } else {
        let wsClean = normalizeWorkspaceBaseUri(workspaceUri)
        if !wsClean.isEmpty {
            let base = trimTrailingSlashes(wsClean)
            let rel = String(normalizedNoFrag.drop(while: { $0 == "/" }))
            cleanUri = "\(base)/\(rel)"
        } else {
            let rel = String(normalizedNoFrag.drop(while: { $0 == "/" }))
            cleanUri = "file:///\(rel)"
        }
    }

    let decodedFullPath = extractHumanReadablePath(cleanUri)
    let decodedWsPath = workspaceUri.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        ? ""
        : trimTrailingSlashes(extractHumanReadablePath(normalizeWorkspaceBaseUri(workspaceUri)))

    var displayPath: String
    if !decodedWsPath.isEmpty && decodedFullPath.lowercased().hasPrefix((decodedWsPath + "/").lowercased()) {
        displayPath = String(decodedFullPath.dropFirst(decodedWsPath.count + 1))
    } else {
        displayPath = decodedFullPath
    }
    if displayPath.isEmpty { displayPath = rawNoFrag }

    let trimmedDisplay = trimTrailingSlashes(displayPath)
    let fileName: String
    if let lastSlash = trimmedDisplay.lastIndex(of: "/") {
        let tail = String(trimmedDisplay[trimmedDisplay.index(after: lastSlash)...])
        fileName = tail.isEmpty ? displayPath : tail
    } else {
        fileName = trimmedDisplay.isEmpty ? displayPath : trimmedDisplay
    }

    return ParsedFileLink(
        rawUrl: rawUrl,
        cleanUri: cleanUri,
        displayPath: displayPath,
        fileName: fileName,
        startLine: startLine,
        endLine: endLine
    )
}

private nonisolated func matchesWindowsAbsPath(_ text: String) -> Bool {
    let range = NSRange(text.startIndex..<text.endIndex, in: text)
    return windowsAbsPathRegex.firstMatch(in: text, options: [], range: range) != nil
}

private nonisolated func trimTrailingSlashes(_ text: String) -> String {
    var s = text
    while s.hasSuffix("/") {
        s.removeLast()
    }
    return s
}

private nonisolated func normalizeWorkspaceBaseUri(_ workspaceUri: String) -> String {
    let ws = workspaceUri.trimmingCharacters(in: .whitespacesAndNewlines).replacing("\\", with: "/")
    guard !ws.isEmpty else { return "" }
    if ws.lowercased().hasPrefix("file://") {
        return "file://" + String(ws.dropFirst(7))
    }
    if matchesWindowsAbsPath(ws) {
        return "file:///" + String(ws.drop(while: { $0 == "/" }))
    }
    if ws.hasPrefix("/") {
        return "file://" + ws
    }
    return "file:///" + String(ws.drop(while: { $0 == "/" }))
}

private nonisolated func extractHumanReadablePath(_ uriOrPath: String) -> String {
    let lower = uriOrPath.lowercased()
    let body: String
    if lower.hasPrefix("file:///") || lower.hasPrefix("file://") {
        body = String(uriOrPath.dropFirst(7))
    } else {
        body = uriOrPath
    }
    let decoded = safeUrlDecodePath(body).replacing("\\", with: "/")
    let chars = Array(decoded)
    if chars.count >= 3 && chars[0] == "/" && chars[1].isLetter && chars[2] == ":" {
        return String(chars.dropFirst())
    }
    return decoded
}

/// 为跨平台路径差异（Windows 盘符大小写、冒号编码与空格编码）生成候选 file:// URI 列表
nonisolated func buildFallbackFileUriVariants(_ cleanUri: String) -> [String] {
    let trimmed = cleanUri.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return [] }
    var out: [String] = []
    var seen = Set<String>()

    func appendUnique(_ value: String) {
        if seen.insert(value).inserted {
            out.append(value)
        }
    }

    func addSpaceVariants(_ candidate: String) {
        appendUnique(candidate)
        if candidate.contains(" ") {
            appendUnique(candidate.replacing(" ", with: "%20"))
        }
        if candidate.contains("%20") {
            appendUnique(candidate.replacing("%20", with: " "))
        }
    }

    addSpaceVariants(trimmed)

    let range = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
    if let driveMatch = fileUriDriveRegex.firstMatch(in: trimmed, options: [], range: range),
       let r1 = Range(driveMatch.range(at: 1), in: trimmed),
       let r2 = Range(driveMatch.range(at: 2), in: trimmed) {
        let drive = String(trimmed[r1])
        let rest = String(trimmed[r2])
        let candidates = [
            "file:///\(drive.lowercased()):/\(rest)",
            "file:///\(drive.uppercased()):/\(rest)",
            "file:///\(drive.lowercased())%3A/\(rest)",
            "file:///\(drive.uppercased())%3A/\(rest)"
        ]
        for cand in candidates {
            addSpaceVariants(cand)
        }
    }
    return out
}

/// 根据扩展名与文件头内容分类远端文件（图片 / Markdown / 二进制 / 纯文本代码）
nonisolated func classifyRemoteFileContent(
    fileName: String,
    mimeHint: String = "",
    bytes: Data
) -> (kind: RemoteFileContentKind, mimeType: String) {
    let ext = (fileName as NSString).pathExtension.lowercased()
    let sniffedImg = sniffImageMime(bytes)

    if imageExtensions.contains(ext) || sniffedImg != nil || mimeHint.lowercased().hasPrefix("image/") {
        if ext != "svg" {
            let mime = sniffedImg
                ?? (mimeHint.lowercased().hasPrefix("image/") ? mimeHint : nil)
                ?? guessMimeTypeByFileName(fileName)
            return (.image, mime)
        }
    }

    if markdownExtensions.contains(ext) {
        return (.markdown, "text/markdown")
    }

    if binaryExtensions.contains(ext) {
        return (.binary, guessMimeTypeByFileName(fileName))
    }

    // 魔数检测 NUL 字节识别未知二进制文件（排除常见 UTF-16 BOM）
    let byteArray = Array(bytes.prefix(8000))
    let hasUtf16Bom = byteArray.count >= 2 && (
        (byteArray[0] == 0xFF && byteArray[1] == 0xFE) ||
        (byteArray[0] == 0xFE && byteArray[1] == 0xFF)
    )
    if !hasUtf16Bom && !byteArray.isEmpty {
        if byteArray.contains(0) {
            return (.binary, guessMimeTypeByFileName(fileName))
        }
    }

    return (.text, "text/plain")
}

/// 依据文件名推断代码高亮语言标识
nonisolated func inferCodeLanguageFromFileName(_ fileName: String) -> String {
    switch (fileName as NSString).pathExtension.lowercased() {
    case "kt", "kts": return "kotlin"
    case "java": return "java"
    case "ts", "tsx": return "typescript"
    case "js", "jsx", "mjs", "cjs": return "javascript"
    case "py", "pyw": return "python"
    case "go": return "go"
    case "rs": return "rust"
    case "swift": return "swift"
    case "c", "h", "cpp", "cc", "hpp": return "cpp"
    case "cs": return "csharp"
    case "json", "json5": return "json"
    case "xml", "html", "htm", "svg": return "xml"
    case "yaml", "yml": return "yaml"
    case "toml": return "toml"
    case "sh", "bash", "zsh": return "bash"
    case "ps1": return "powershell"
    case "sql": return "sql"
    case "md", "markdown": return "markdown"
    case "gradle": return "groovy"
    case "properties", "conf", "ini", "env": return "ini"
    default: return ""
    }
}

/// 格式化可读字节大小
nonisolated func formatReadableFileSize(_ bytes: Int64) -> String {
    guard bytes > 0 else { return "" }
    if bytes < 1024 {
        return "\(bytes) B"
    } else if bytes < 1024 * 1024 {
        return String(format: "%.1f KB", Double(bytes) / 1024.0)
    } else {
        return String(format: "%.1f MB", Double(bytes) / (1024.0 * 1024.0))
    }
}
