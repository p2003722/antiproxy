import Foundation

nonisolated struct MdListItem: Equatable, Sendable {
    let indentLevel: Int
    let text: String
}

nonisolated struct MdOrderedListItem: Equatable, Sendable {
    let indentLevel: Int
    let number: Int
    let text: String
}

nonisolated struct MdTaskItem: Equatable, Sendable {
    let indentLevel: Int
    let checked: Bool
    let text: String
}

nonisolated indirect enum MdBlock: Equatable, Sendable {
    case heading(level: Int, text: String)
    case paragraph(text: String)
    case codeBlock(lang: String, code: String)
    case bulletList(items: [MdListItem])
    case orderedList(items: [MdOrderedListItem])
    case taskList(items: [MdTaskItem])
    case blockquote(blocks: [MdBlock])
    case table(headers: [String], rows: [[String]])
    case divider
}

nonisolated indirect enum MdInlineToken: Equatable, Sendable {
    case plain(String)
    case bold([MdInlineToken])
    case italic([MdInlineToken])
    case boldItalic([MdInlineToken])
    case strike([MdInlineToken])
    case inlineCode(String)
    case link(labelTokens: [MdInlineToken], labelPlain: String, url: String)
}

/// 零依赖轻量 Markdown 递归块级与行内 AST 解析器
nonisolated enum MarkdownParser {
    private static let headingRegex = try! NSRegularExpression(pattern: "^(#{1,6})\\s+(.+?)\\s*#*$")
    private static let dividerRegex = try! NSRegularExpression(pattern: "^\\s*(?:[-*_]\\s*){3,}$")
    private static let taskRegex = try! NSRegularExpression(pattern: "^(\\s*)[-*+]\\s+\\[([ xX])]\\s+(.+)$")
    private static let bulletRegex = try! NSRegularExpression(pattern: "^(\\s*)[-*+]\\s+(.+)$")
    private static let orderedRegex = try! NSRegularExpression(pattern: "^(\\s*)(\\d+)[.)]\\s+(.+)$")
    private static let quoteRegex = try! NSRegularExpression(pattern: "^\\s*>\\s?(.*)$")
    private static let tableSepRegex = try! NSRegularExpression(pattern: "^\\|?(?:\\s*:?-{2,}:?\\s*\\|)+\\s*:?-{2,}:?\\s*\\|?$")

    private static let maxBlockDepth = 4
    private static let maxInlineDepth = 6
    private static let escapableChars: Set<Character> = [
        "*", "_", "`", "[", "]", "(", ")", "~", "\\", "#", "-", ".", "!", ">", "|"
    ]

    static func parseMarkdownBlocks(_ markdown: String, depth: Int = 0) -> [MdBlock] {
        guard !markdown.isEmpty else { return [] }
        let normalized = markdown.replacing("\r\n", with: "\n").replacing("\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        var blocks: [MdBlock] = []
        var i = 0

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)

            if trimmed.isEmpty {
                i += 1
                continue
            }

            // 1. 围栏代码块（支持 ``` / ~~~ 以及流式未闭合平滑渲染）
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                let fenceChar = trimmed.first!
                var fenceLen = 0
                for ch in trimmed {
                    if ch == fenceChar { fenceLen += 1 } else { break }
                }
                let fencePrefix = String(repeating: fenceChar, count: fenceLen)
                let lang = String(trimmed.dropFirst(fenceLen)).trimmingCharacters(in: .whitespacesAndNewlines)
                var codeLines: [String] = []
                i += 1
                while i < lines.count {
                    let curTrim = lines[i].trimmingCharacters(in: .whitespacesAndNewlines)
                    if curTrim.hasPrefix(fencePrefix) &&
                        curTrim.dropFirst(fenceLen).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        i += 1
                        break
                    }
                    codeLines.append(lines[i])
                    i += 1
                }
                blocks.append(.codeBlock(lang: lang, code: codeLines.joined(separator: "\n")))
                continue
            }

            // 2. 分割线
            if matches(dividerRegex, trimmed) {
                blocks.append(.divider)
                i += 1
                continue
            }

            // 3. 标题
            if let hm = firstMatch(headingRegex, trimmed) {
                let level = min(6, max(1, captureGroup(hm, at: 1, in: trimmed).count))
                let text = captureGroup(hm, at: 2, in: trimmed).trimmingCharacters(in: .whitespacesAndNewlines)
                blocks.append(.heading(level: level, text: text))
                i += 1
                continue
            }

            // 4. GFM 表格（转义竖线不被拆分）
            if trimmed.contains("|") && i + 1 < lines.count && matches(tableSepRegex, lines[i + 1].trimmingCharacters(in: .whitespacesAndNewlines)) {
                let headers = splitTableRow(trimmed)
                i += 2
                var rows: [[String]] = []
                while i < lines.count {
                    let rTrim = lines[i].trimmingCharacters(in: .whitespacesAndNewlines)
                    if rTrim.isEmpty || !rTrim.contains("|") { break }
                    rows.append(splitTableRow(rTrim))
                    i += 1
                }
                blocks.append(.table(headers: headers, rows: rows))
                continue
            }

            // 5. 引用块（剥去前置 > 后递归解析内部完整 Markdown 结构）
            if matches(quoteRegex, line) {
                var qLines: [String] = []
                while i < lines.count {
                    guard let qm = firstMatch(quoteRegex, lines[i]) else { break }
                    qLines.append(captureGroup(qm, at: 1, in: lines[i]))
                    i += 1
                }
                let innerMd = qLines.joined(separator: "\n")
                let innerBlocks = depth < maxBlockDepth
                    ? parseMarkdownBlocks(innerMd, depth: depth + 1)
                    : [.paragraph(text: innerMd)]
                blocks.append(.blockquote(blocks: innerBlocks))
                continue
            }

            // 6. 任务清单（支持缩进与续行）
            if matches(taskRegex, line) {
                var tasks: [MdTaskItem] = []
                while i < lines.count {
                    let cur = lines[i]
                    guard let tm = firstMatch(taskRegex, cur) else { break }
                    let level = computeIndentLevel(captureGroup(tm, at: 1, in: cur))
                    let checked = captureGroup(tm, at: 2, in: cur).lowercased() == "x"
                    var combined = captureGroup(tm, at: 3, in: cur).trimmingCharacters(in: .whitespacesAndNewlines)
                    i += 1
                    while i < lines.count && isIndentedContinuationLine(lines[i]) {
                        combined += " " + lines[i].trimmingCharacters(in: .whitespacesAndNewlines)
                        i += 1
                    }
                    tasks.append(MdTaskItem(indentLevel: level, checked: checked, text: combined))
                }
                blocks.append(.taskList(items: tasks))
                continue
            }

            // 7. 无序列表（支持多级缩进与缩进续行合并）
            if matches(bulletRegex, line) {
                var items: [MdListItem] = []
                while i < lines.count {
                    let cur = lines[i]
                    if matches(taskRegex, cur) { break }
                    guard let bm = firstMatch(bulletRegex, cur) else { break }
                    let level = computeIndentLevel(captureGroup(bm, at: 1, in: cur))
                    var combined = captureGroup(bm, at: 2, in: cur).trimmingCharacters(in: .whitespacesAndNewlines)
                    i += 1
                    while i < lines.count && isIndentedContinuationLine(lines[i]) {
                        combined += " " + lines[i].trimmingCharacters(in: .whitespacesAndNewlines)
                        i += 1
                    }
                    items.append(MdListItem(indentLevel: level, text: combined))
                }
                blocks.append(.bulletList(items: items))
                continue
            }

            // 8. 有序列表（支持多级缩进与缩进续行合并）
            if matches(orderedRegex, line) {
                var items: [MdOrderedListItem] = []
                while i < lines.count {
                    let cur = lines[i]
                    guard let om = firstMatch(orderedRegex, cur) else { break }
                    let level = computeIndentLevel(captureGroup(om, at: 1, in: cur))
                    let num = Int(captureGroup(om, at: 2, in: cur)) ?? (items.count + 1)
                    var combined = captureGroup(om, at: 3, in: cur).trimmingCharacters(in: .whitespacesAndNewlines)
                    i += 1
                    while i < lines.count && isIndentedContinuationLine(lines[i]) {
                        combined += " " + lines[i].trimmingCharacters(in: .whitespacesAndNewlines)
                        i += 1
                    }
                    items.append(MdOrderedListItem(indentLevel: level, number: num, text: combined))
                }
                blocks.append(.orderedList(items: items))
                continue
            }

            // 9. 普通段落
            var paraLines: [String] = []
            while i < lines.count {
                let cur = lines[i]
                let cTrim = cur.trimmingCharacters(in: .whitespacesAndNewlines)
                if cTrim.isEmpty || isBlockBoundaryLine(cur, lines: lines, index: i) {
                    break
                }
                paraLines.append(trimTrailingWhitespace(cur))
                i += 1
            }
            if !paraLines.isEmpty {
                blocks.append(.paragraph(text: paraLines.joined(separator: "\n")))
            } else {
                i += 1
            }
        }
        return blocks
    }

    static func parseInlineTokens(_ text: String, depth: Int = 0) -> [MdInlineToken] {
        guard !text.isEmpty else { return [] }
        if depth >= maxInlineDepth { return [.plain(text)] }

        let chars = Array(text)
        let n = chars.count
        var tokens: [MdInlineToken] = []
        var plainBuf = ""
        var i = 0

        func flushPlain() {
            if !plainBuf.isEmpty {
                tokens.append(.plain(plainBuf))
                plainBuf = ""
            }
        }

        while i < n {
            let ch = chars[i]

            // 1. 反斜杠转义
            if ch == "\\" && i + 1 < n && escapableChars.contains(chars[i + 1]) {
                plainBuf.append(chars[i + 1])
                i += 2
                continue
            }

            // 2. 行内代码
            if ch == "`" {
                var tickCount = 1
                while i + tickCount < n && chars[i + tickCount] == "`" {
                    tickCount += 1
                }
                let close = findClosingBackticks(chars, start: i + tickCount, count: tickCount)
                if close > i + tickCount {
                    flushPlain()
                    var rawCode = String(chars[(i + tickCount)..<close])
                    if rawCode.count >= 2 && rawCode.hasPrefix(" ") && rawCode.hasSuffix(" ") && rawCode.contains(where: { $0 != " " }) {
                        rawCode = String(rawCode.dropFirst().dropLast())
                    }
                    tokens.append(.inlineCode(rawCode))
                    i = close + tickCount
                    continue
                }
            }

            // 3. 链接 [label](url)
            if ch == "[" {
                let closeBracket = findClosingBracketSkippingCode(chars, start: i + 1)
                if closeBracket > i + 1 && closeBracket + 1 < n && chars[closeBracket + 1] == "(" {
                    let closeParen = findClosingParenForUrl(chars, start: closeBracket + 2)
                    if closeParen > closeBracket + 2 {
                        let labelRaw = String(chars[(i + 1)..<closeBracket])
                        var url = String(chars[(closeBracket + 2)..<closeParen]).trimmingCharacters(in: .whitespacesAndNewlines)
                        if url.hasPrefix("<") && url.hasSuffix(">") && url.count >= 2 {
                            url = String(url.dropFirst().dropLast())
                        }
                        if !url.isEmpty && !labelRaw.contains("\n") && !url.contains("\n") {
                            flushPlain()
                            let labelTokens = parseInlineTokens(labelRaw, depth: depth + 1)
                            let labelPlain = flattenPlainText(labelTokens)
                            tokens.append(.link(labelTokens: labelTokens, labelPlain: labelPlain.isEmpty ? labelRaw : labelPlain, url: url))
                            i = closeParen + 1
                            continue
                        }
                    }
                }
            }

            // 4. 粗斜体 ***text*** / ___text___
            if i + 2 < n && ((chars[i] == "*" && chars[i + 1] == "*" && chars[i + 2] == "*") ||
                (chars[i] == "_" && chars[i + 1] == "_" && chars[i + 2] == "_")) {
                let delim = Array(chars[i..<(i + 3)])
                let close = findClosingDelimiterSkippingCode(chars, delim: delim, start: i + 3)
                if close > i + 3 {
                    flushPlain()
                    let inner = String(chars[(i + 3)..<close])
                    tokens.append(.boldItalic(parseInlineTokens(inner, depth: depth + 1)))
                    i = close + 3
                    continue
                }
            }

            // 5. 粗体 **text** / __text__
            if i + 1 < n && ((chars[i] == "*" && chars[i + 1] == "*") ||
                (chars[i] == "_" && chars[i + 1] == "_")) {
                let delim = Array(chars[i..<(i + 2)])
                let close = findClosingDelimiterSkippingCode(chars, delim: delim, start: i + 2)
                if close > i + 2 {
                    flushPlain()
                    let inner = String(chars[(i + 2)..<close])
                    tokens.append(.bold(parseInlineTokens(inner, depth: depth + 1)))
                    i = close + 2
                    continue
                }
            }

            // 6. 删除线 ~~text~~
            if i + 1 < n && chars[i] == "~" && chars[i + 1] == "~" {
                let close = findClosingDelimiterSkippingCode(chars, delim: ["~", "~"], start: i + 2)
                if close > i + 2 {
                    flushPlain()
                    let inner = String(chars[(i + 2)..<close])
                    tokens.append(.strike(parseInlineTokens(inner, depth: depth + 1)))
                    i = close + 2
                    continue
                }
            }

            // 7. 斜体 *text* 或 _text_
            if ch == "*" || ch == "_" {
                let prevIsWord = i > 0 && isLetterOrDigit(chars[i - 1])
                let nextNotSpace = i + 1 < n && !chars[i + 1].isWhitespace
                if !prevIsWord && nextNotSpace {
                    let close = findClosingSingleEmSkippingCode(chars, ch: ch, start: i + 1)
                    if close > i + 1 {
                        flushPlain()
                        let inner = String(chars[(i + 1)..<close])
                        tokens.append(.italic(parseInlineTokens(inner, depth: depth + 1)))
                        i = close + 1
                        continue
                    }
                }
            }

            plainBuf.append(ch)
            i += 1
        }

        flushPlain()
        return tokens
    }

    private static func isLetterOrDigit(_ ch: Character) -> Bool {
        ch.isLetter || ch.isNumber
    }

    private static func trimTrailingWhitespace(_ str: String) -> String {
        var s = str
        while let last = s.last, last.isWhitespace {
            s.removeLast()
        }
        return s
    }

    private static func computeIndentLevel(_ leadingSpaces: String) -> Int {
        var cols = 0
        for c in leadingSpaces {
            cols += (c == "\t") ? 4 : 1
        }
        return min(3, max(0, cols / 2))
    }

    private static func isIndentedContinuationLine(_ line: String) -> Bool {
        let trim = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if trim.isEmpty { return false }
        if !(line.hasPrefix("  ") || line.hasPrefix("\t")) { return false }
        if trim.hasPrefix("```") ||
            trim.hasPrefix("~~~") ||
            matches(dividerRegex, trim) ||
            matches(headingRegex, trim) ||
            matches(quoteRegex, line) ||
            matches(taskRegex, line) ||
            matches(bulletRegex, line) ||
            matches(orderedRegex, line) {
            return false
        }
        return true
    }

    private static func isBlockBoundaryLine(_ cur: String, lines: [String], index: Int) -> Bool {
        let cTrim = cur.trimmingCharacters(in: .whitespacesAndNewlines)
        return cTrim.hasPrefix("```") ||
            cTrim.hasPrefix("~~~") ||
            matches(dividerRegex, cTrim) ||
            matches(headingRegex, cTrim) ||
            matches(quoteRegex, cur) ||
            matches(taskRegex, cur) ||
            matches(bulletRegex, cur) ||
            matches(orderedRegex, cur) ||
            (cTrim.contains("|") && index + 1 < lines.count && matches(tableSepRegex, lines[index + 1].trimmingCharacters(in: .whitespacesAndNewlines)))
    }

    private static func findClosingBackticks(_ chars: [Character], start: Int, count: Int) -> Int {
        var idx = start
        let n = chars.count
        while idx < n {
            if chars[idx] == "`" {
                var run = 1
                while idx + run < n && chars[idx + run] == "`" {
                    run += 1
                }
                if run == count { return idx }
                idx += run
            } else {
                idx += 1
            }
        }
        return -1
    }

    private static func findClosingBracketSkippingCode(_ chars: [Character], start: Int) -> Int {
        var idx = start
        let n = chars.count
        while idx < n {
            let c = chars[idx]
            if c == "\\" { idx += 2; continue }
            if c == "\n" { return -1 }
            if c == "`" {
                var run = 1
                while idx + run < n && chars[idx + run] == "`" { run += 1 }
                let close = findClosingBackticks(chars, start: idx + run, count: run)
                if close > 0 { idx = close + run; continue }
            }
            if c == "]" { return idx }
            idx += 1
        }
        return -1
    }

    private static func findClosingParenForUrl(_ chars: [Character], start: Int) -> Int {
        var idx = start
        var depth = 0
        let n = chars.count
        while idx < n {
            let c = chars[idx]
            if c == "\\" { idx += 2; continue }
            if c == "\n" { return -1 }
            if c == "(" { depth += 1 }
            if c == ")" {
                if depth == 0 { return idx }
                depth -= 1
            }
            idx += 1
        }
        return -1
    }

    private static func findClosingDelimiterSkippingCode(_ chars: [Character], delim: [Character], start: Int) -> Int {
        var idx = start
        let n = chars.count
        let dLen = delim.count
        while idx <= n - dLen {
            let c = chars[idx]
            if c == "\\" { idx += 2; continue }
            if c == "`" {
                var run = 1
                while idx + run < n && chars[idx + run] == "`" { run += 1 }
                let close = findClosingBackticks(chars, start: idx + run, count: run)
                if close > 0 { idx = close + run; continue }
            }
            var matched = true
            for k in 0..<dLen where chars[idx + k] != delim[k] {
                matched = false
                break
            }
            if matched && idx > start && !chars[idx - 1].isWhitespace {
                return idx
            }
            idx += 1
        }
        return -1
    }

    private static func findClosingSingleEmSkippingCode(_ chars: [Character], ch: Character, start: Int) -> Int {
        var idx = start
        let n = chars.count
        while idx < n {
            let c = chars[idx]
            if c == "\\" { idx += 2; continue }
            if c == "\n" { return -1 }
            if c == "`" {
                var run = 1
                while idx + run < n && chars[idx + run] == "`" { run += 1 }
                let close = findClosingBackticks(chars, start: idx + run, count: run)
                if close > 0 { idx = close + run; continue }
            }
            if c == ch {
                let prevNotSpace = idx > start && !chars[idx - 1].isWhitespace
                let nextNotSame = idx + 1 >= n || chars[idx + 1] != ch
                let nextNotWord = ch != "_" || idx + 1 >= n || !isLetterOrDigit(chars[idx + 1])
                if prevNotSpace && nextNotSame && nextNotWord {
                    return idx
                }
            }
            idx += 1
        }
        return -1
    }

    static func flattenPlainText(_ tokens: [MdInlineToken]) -> String {
        var out = ""
        for tok in tokens {
            switch tok {
            case .plain(let t): out += t
            case .inlineCode(let c): out += c
            case .bold(let children), .italic(let children), .boldItalic(let children), .strike(let children):
                out += flattenPlainText(children)
            case .link(_, let labelPlain, _):
                out += labelPlain
            }
        }
        return out
    }

    private static func splitTableRow(_ raw: String) -> [String] {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("|") { s.removeFirst() }
        if s.hasSuffix("|") && !s.hasSuffix("\\|") { s.removeLast() }
        let chars = Array(s)
        var cells: [String] = []
        var cur = ""
        var idx = 0
        while idx < chars.count {
            if chars[idx] == "\\" && idx + 1 < chars.count && chars[idx + 1] == "|" {
                cur.append("|")
                idx += 2
                continue
            }
            if chars[idx] == "|" {
                cells.append(cur.trimmingCharacters(in: .whitespacesAndNewlines))
                cur = ""
            } else {
                cur.append(chars[idx])
            }
            idx += 1
        }
        cells.append(cur.trimmingCharacters(in: .whitespacesAndNewlines))
        return cells
    }

    private static func matches(_ regex: NSRegularExpression, _ text: String) -> Bool {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.firstMatch(in: text, options: [], range: range) != nil
    }

    private static func firstMatch(_ regex: NSRegularExpression, _ text: String) -> NSTextCheckingResult? {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.firstMatch(in: text, options: [], range: range)
    }

    private static func captureGroup(_ match: NSTextCheckingResult, at idx: Int, in text: String) -> String {
        guard idx < match.numberOfRanges else { return "" }
        let r = match.range(at: idx)
        guard r.location != NSNotFound, let swiftRange = Range(r, in: text) else { return "" }
        return String(text[swiftRange])
    }
}
