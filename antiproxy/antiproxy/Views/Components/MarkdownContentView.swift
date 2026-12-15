import SwiftUI

/// 原生 Markdown 富文本与代码块语法高亮渲染器
struct MarkdownContentView: View {
    let markdown: String
    var baseTextColor: Color = AgyTheme.primaryText
    var fontSize: CGFloat = 15
    var onOpenFile: ((String) -> Void)? = nil

    @Environment(\.openURL) private var systemOpenURL

    var body: some View {
        let blocks = MarkdownParser.parseMarkdownBlocks(markdown)
        MarkdownBlocksColumn(
            blocks: blocks,
            baseTextColor: baseTextColor,
            fontSize: fontSize,
            depth: 0
        )
        .environment(\.openURL, OpenURLAction { url in
            if url.scheme == "agy-file",
               let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
               let rawPath = components.queryItems?.first(where: { $0.name == "raw" })?.value,
               !rawPath.isEmpty {
                onOpenFile?(rawPath)
                return .handled
            }
            let raw = url.absoluteString
            if isLocalFileReference(raw) {
                onOpenFile?(raw)
                return .handled
            }
            return .systemAction
        })
    }

    private func isLocalFileReference(_ raw: String) -> Bool {
        let lower = raw.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("mailto:") {
            return false
        }
        return true
    }
}

private struct MarkdownBlocksColumn: View {
    let blocks: [MdBlock]
    let baseTextColor: Color
    let fontSize: CGFloat
    let depth: Int

    var body: some View {
        VStack(alignment: .leading, spacing: depth == 0 ? 10 : 6) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                renderBlock(block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func renderBlock(_ block: MdBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            let headingSize: CGFloat = switch level {
            case 1: fontSize + 6
            case 2: fontSize + 4
            case 3: fontSize + 2
            case 4: fontSize + 1
            default: fontSize
            }
            MarkdownInlineTextView(
                text: text,
                baseTextColor: baseTextColor,
                font: .system(size: headingSize, weight: .semibold),
                lineSpacing: 3
            )
            .padding(.top, level <= 2 ? 4 : 2)

        case .paragraph(let text):
            MarkdownInlineTextView(
                text: text,
                baseTextColor: baseTextColor,
                font: .system(size: fontSize),
                lineSpacing: 4
            )

        case .codeBlock(let lang, let code):
            MarkdownCodeBlockView(lang: lang, code: code)

        case .bulletList(let items):
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .top, spacing: 8) {
                        Text("•")
                            .font(.system(size: fontSize, weight: .semibold))
                            .foregroundStyle(AgyTheme.secondaryText)
                            .frame(width: 14, alignment: .center)
                        MarkdownInlineTextView(
                            text: item.text,
                            baseTextColor: baseTextColor,
                            font: .system(size: fontSize),
                            lineSpacing: 3
                        )
                    }
                    .padding(.leading, CGFloat(max(0, item.indentLevel)) * 16)
                }
            }

        case .orderedList(let items):
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .top, spacing: 8) {
                        Text("\(item.number).")
                            .font(.system(size: fontSize - 0.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(AgyTheme.secondaryText)
                            .frame(minWidth: 20, alignment: .trailing)
                        MarkdownInlineTextView(
                            text: item.text,
                            baseTextColor: baseTextColor,
                            font: .system(size: fontSize),
                            lineSpacing: 3
                        )
                    }
                    .padding(.leading, CGFloat(max(0, item.indentLevel)) * 16)
                }
            }

        case .taskList(let items):
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: item.checked ? "checkmark.square.fill" : "square")
                            .font(.system(size: fontSize - 1))
                            .foregroundStyle(item.checked ? AgyTheme.statusGreen : AgyTheme.tertiaryText)
                            .padding(.top, 2)
                        MarkdownInlineTextView(
                            text: item.text,
                            baseTextColor: item.checked ? AgyTheme.secondaryText : baseTextColor,
                            font: .system(size: fontSize),
                            lineSpacing: 3
                        )
                    }
                    .padding(.leading, CGFloat(max(0, item.indentLevel)) * 16)
                }
            }

        case .blockquote(let subBlocks):
            if let alert = GitHubAlertKind.extract(from: subBlocks) {
                MarkdownAlertCardView(
                    kind: alert.kind,
                    blocks: alert.blocks,
                    fontSize: max(13.5, fontSize - 0.5),
                    depth: depth + 1
                )
            } else {
                HStack(alignment: .top, spacing: 0) {
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(AgyTheme.brandAccent.opacity(0.65))
                        .frame(width: 2.5)
                    AnyView(
                        MarkdownBlocksColumn(
                            blocks: subBlocks,
                            baseTextColor: AgyTheme.secondaryText,
                            fontSize: max(13, fontSize - 0.5),
                            depth: depth + 1
                        )
                    )
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                }
                .background(AgyTheme.surfaceMaterial.opacity(0.55), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

        case .table(let headers, let rows):
            MarkdownTableView(headers: headers, rows: rows, fontSize: max(12.5, fontSize - 1.5))

        case .divider:
            Divider()
                .overlay(AgyTheme.divider)
                .padding(.vertical, 4)
        }
    }
}

// MARK: - 行内富文本渲染

private struct MarkdownInlineTextView: View {
    let text: String
    let baseTextColor: Color
    let font: Font
    let lineSpacing: CGFloat

    var body: some View {
        let tokens = MarkdownParser.parseInlineTokens(text)
        let attr = buildAttributedString(from: tokens)
        Text(attr)
            .font(font)
            .foregroundStyle(baseTextColor)
            .lineSpacing(lineSpacing)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func buildAttributedString(from tokens: [MdInlineToken]) -> AttributedString {
        var result = AttributedString()
        for token in tokens {
            result.append(renderToken(token))
        }
        return result
    }

    private func renderToken(_ token: MdInlineToken) -> AttributedString {
        switch token {
        case .plain(let s):
            return AttributedString(s)

        case .bold(let children):
            var sub = buildAttributedString(from: children)
            sub.inlinePresentationIntent = .stronglyEmphasized
            return sub

        case .italic(let children):
            var sub = buildAttributedString(from: children)
            sub.inlinePresentationIntent = .emphasized
            return sub

        case .boldItalic(let children):
            var sub = buildAttributedString(from: children)
            sub.inlinePresentationIntent = [.stronglyEmphasized, .emphasized]
            return sub

        case .strike(let children):
            var sub = buildAttributedString(from: children)
            sub.strikethroughStyle = .single
            sub.foregroundColor = AgyTheme.secondaryText
            return sub

        case .inlineCode(let code):
            var attr = AttributedString("\u{202F}\(code)\u{202F}")
            attr.font = .system(size: 13.5, design: .monospaced)
            attr.backgroundColor = AgyTheme.inlineCodeBackground
            attr.foregroundColor = AgyTheme.primaryText
            return attr

        case .link(let labelTokens, _, let urlStr):
            var sub = buildAttributedString(from: labelTokens)
            sub.foregroundColor = AgyTheme.brandAccent
            sub.underlineStyle = .single
            if let resolved = resolveOpenableURL(urlStr) {
                sub.link = resolved
            }
            return sub
        }
    }

    private func resolveOpenableURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("mailto:") {
            return URL(string: trimmed)
        }
        var comps = URLComponents()
        comps.scheme = "agy-file"
        comps.host = "open"
        comps.queryItems = [URLQueryItem(name: "raw", value: trimmed)]
        return comps.url
    }
}

// MARK: - 代码块与语法高亮

private struct MarkdownCodeBlockView: View {
    let lang: String
    let code: String
    @Environment(\.colorScheme) private var colorScheme
    @State private var copied: Bool = false

    var body: some View {
        let isDark = colorScheme == .dark
        let highlighted = MarkdownCodeHighlighter.highlight(code: code, lang: lang, isDark: isDark)

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(lang.isEmpty ? "代码片段" : lang)
                    .font(.caption2.monospaced().weight(.medium))
                    .foregroundStyle(AgyTheme.secondaryText)
                Spacer()
                Button {
                    if AgyClipboard.copy(code) {
                        AgyHaptics.light()
                        copied = true
                        Task {
                            try? await Task.sleep(for: .seconds(1.6))
                            copied = false
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .font(.caption2)
                        Text(copied ? "已复制" : "复制")
                            .font(.caption2.weight(.medium))
                    }
                    .foregroundStyle(copied ? AgyTheme.statusGreen : AgyTheme.secondaryText)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(AgyTheme.glassInnerControl, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider().overlay(AgyTheme.divider)

            ScrollView(.horizontal) {
                Text(highlighted)
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(AgyTheme.primaryText)
                    .lineSpacing(4.2)
                    .textSelection(.enabled)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)
            }
        }
        .background(AgyTheme.codeBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(AgyTheme.border.opacity(0.6), lineWidth: 0.5)
        )
    }
}

// MARK: - GitHub Alerts 语义提示卡解析与视图

private enum GitHubAlertKind {
    case note
    case tip
    case important
    case warning
    case caution

    var title: String {
        switch self {
        case .note: return "提示"
        case .tip: return "技巧"
        case .important: return "重要"
        case .warning: return "注意"
        case .caution: return "警告"
        }
    }

    var iconName: String {
        switch self {
        case .note: return "info.circle.fill"
        case .tip: return "lightbulb.fill"
        case .important: return "exclamationmark.bubble.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .caution: return "flame.fill"
        }
    }

    var accentColor: Color {
        switch self {
        case .note: return AgyTheme.brandAccent
        case .tip: return AgyTheme.statusGreen
        case .important: return Color(hex: 0x8B5CF6)
        case .warning: return AgyTheme.statusOrange
        case .caution: return AgyTheme.statusRed
        }
    }

    static func extract(from subBlocks: [MdBlock]) -> (kind: GitHubAlertKind, blocks: [MdBlock])? {
        guard case .paragraph(let firstText) = subBlocks.first else { return nil }
        let trimmed = firstText.trimmingCharacters(in: .whitespacesAndNewlines)
        let mappings: [(tag: String, kind: GitHubAlertKind)] = [
            ("[!NOTE]", .note),
            ("[!TIP]", .tip),
            ("[!IMPORTANT]", .important),
            ("[!WARNING]", .warning),
            ("[!CAUTION]", .caution)
        ]

        let upper = trimmed.uppercased()
        for entry in mappings where upper.hasPrefix(entry.tag) {
            let suffix = trimmed.dropFirst(entry.tag.count)
            // 确保标记后面是空白、换行或结束，避免误匹配普通文本
            guard suffix.isEmpty || suffix.first?.isWhitespace == true else { continue }
            let remainingText = String(suffix).trimmingCharacters(in: .whitespacesAndNewlines)
            var outBlocks = Array(subBlocks.dropFirst())
            if !remainingText.isEmpty {
                outBlocks.insert(.paragraph(text: remainingText), at: 0)
            }
            return (entry.kind, outBlocks)
        }
        return nil
    }
}

private struct MarkdownAlertCardView: View {
    let kind: GitHubAlertKind
    let blocks: [MdBlock]
    let fontSize: CGFloat
    let depth: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: kind.iconName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(kind.accentColor)
                Text(kind.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(kind.accentColor)
            }

            if !blocks.isEmpty {
                AnyView(
                    MarkdownBlocksColumn(
                        blocks: blocks,
                        baseTextColor: AgyTheme.primaryText,
                        fontSize: fontSize,
                        depth: depth
                    )
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(kind.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(kind.accentColor.opacity(0.24), lineWidth: 0.6)
        }
    }
}

enum MarkdownCodeHighlighter {
    private static let keywords: Set<String> = [
        "fun", "val", "var", "let", "const", "func", "struct", "class", "enum", "protocol",
        "extension", "interface", "sealed", "data", "private", "public", "internal", "fileprivate",
        "override", "suspend", "return", "if", "else", "switch", "case", "default", "when", "for",
        "while", "break", "continue", "import", "package", "try", "catch", "finally", "throw",
        "throws", "async", "await", "actor", "nonisolated", "guard", "defer", "self", "super",
        "null", "nil", "true", "false", "function", "export", "from", "def", "lambda", "with", "as",
        "sudo", "systemctl", "chmod", "chown", "echo", "cat", "tee", "grep", "curl", "git", "adb",
        "docker", "swift", "xcodebuild"
    ]

    static func highlight(code: String, lang: String, isDark: Bool) -> AttributedString {
        guard !code.isEmpty else { return AttributedString() }
        let commentColor = Color(hex: isDark ? 0x6B7280 : 0x6E7781)
        let stringColor = Color(hex: isDark ? 0x7EE787 : 0x0F766E)
        let keywordColor = Color(hex: isDark ? 0x79C0FF : 0x1D4ED8)
        let numberColor = Color(hex: isDark ? 0xFFA657 : 0xB45309)
        let flagColor = Color(hex: isDark ? 0xD2A8FF : 0x6D28D9)

        let lowerLang = lang.lowercased()
        let supportsHashComment = lowerLang.isEmpty ||
            ["bash", "sh", "zsh", "shell", "python", "py", "yaml", "yml", "ini", "conf", "toml"].contains(lowerLang)

        let chars = Array(code)
        let n = chars.count
        var result = AttributedString()
        var i = 0

        while i < n {
            let ch = chars[i]
            let isSlashComment = ch == "/" && i + 1 < n && chars[i + 1] == "/"
            let isHashComment = supportsHashComment && ch == "#" && (i == 0 || chars[i - 1].isWhitespace)
            if isSlashComment || isHashComment {
                var eol = i
                while eol < n && chars[eol] != "\n" { eol += 1 }
                var seg = AttributedString(String(chars[i..<eol]))
                seg.foregroundColor = commentColor
                result.append(seg)
                i = eol
                continue
            }

            if ch == "\"" || ch == "'" {
                var end = i + 1
                while end < n {
                    if chars[end] == "\\" && end + 1 < n {
                        end += 2
                        continue
                    }
                    if chars[end] == ch {
                        end += 1
                        break
                    }
                    if chars[end] == "\n" { break }
                    end += 1
                }
                var seg = AttributedString(String(chars[i..<end]))
                seg.foregroundColor = stringColor
                result.append(seg)
                i = end
                continue
            }

            if ch == "-" && i + 1 < n && (chars[i + 1] == "-" || chars[i + 1].isLetter) &&
                (i == 0 || chars[i - 1].isWhitespace) {
                var end = i + 1
                while end < n && (chars[end].isLetter || chars[end].isNumber || chars[end] == "-" || chars[end] == "_") {
                    end += 1
                }
                var seg = AttributedString(String(chars[i..<end]))
                seg.foregroundColor = flagColor
                result.append(seg)
                i = end
                continue
            }

            if ch.isNumber && (i == 0 || !(chars[i - 1].isLetter || chars[i - 1].isNumber)) {
                var end = i + 1
                while end < n && (chars[end].isNumber || chars[end] == "." || chars[end] == "/" || chars[end] == ":") {
                    end += 1
                }
                var seg = AttributedString(String(chars[i..<end]))
                seg.foregroundColor = numberColor
                result.append(seg)
                i = end
                continue
            }

            if ch.isLetter || ch == "_" {
                var end = i + 1
                while end < n && (chars[end].isLetter || chars[end].isNumber || chars[end] == "_") {
                    end += 1
                }
                let word = String(chars[i..<end])
                var seg = AttributedString(word)
                if keywords.contains(word.lowercased()) {
                    seg.foregroundColor = keywordColor
                }
                result.append(seg)
                i = end
                continue
            }

            var end = i + 1
            while end < n {
                let c = chars[end]
                if c == "/" || c == "#" || c == "\"" || c == "'" || c == "-" || c.isNumber || c.isLetter || c == "_" {
                    break
                }
                end += 1
            }
            result.append(AttributedString(String(chars[i..<end])))
            i = end
        }
        return result
    }
}

// MARK: - 横向滚动表格视图

private struct MarkdownTableView: View {
    let headers: [String]
    let rows: [[String]]
    let fontSize: CGFloat

    var body: some View {
        let colCount = max(headers.count, rows.map(\.count).max() ?? 0)
        ScrollView(.horizontal) {
            VStack(alignment: .leading, spacing: 0) {
                if !headers.isEmpty {
                    tableRow(cells: headers, colCount: colCount, isHeader: true)
                    Divider().overlay(AgyTheme.divider)
                }
                ForEach(Array(rows.enumerated()), id: \.offset) { idx, row in
                    tableRow(cells: row, colCount: colCount, isHeader: false)
                    if idx + 1 < rows.count {
                        Divider().overlay(AgyTheme.divider)
                    }
                }
            }
            .background(AgyTheme.surfaceGroup, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(AgyTheme.border, lineWidth: 0.5)
            )
        }
    }

    private func tableRow(cells: [String], colCount: Int, isHeader: Bool) -> some View {
        HStack(spacing: 0) {
            ForEach(0..<colCount, id: \.self) { colIdx in
                let cellText = colIdx < cells.count ? cells[colIdx] : ""
                MarkdownInlineTextView(
                    text: cellText,
                    baseTextColor: AgyTheme.primaryText,
                    font: .system(size: fontSize, weight: isHeader ? .semibold : .regular),
                    lineSpacing: 2
                )
                .frame(minWidth: 92, maxWidth: 220, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(isHeader ? AgyTheme.pillBackground : .clear)

                if colIdx + 1 < colCount {
                    Divider().overlay(AgyTheme.divider)
                }
            }
        }
    }
}
