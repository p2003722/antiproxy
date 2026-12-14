package top.pengyg.antiproxy.protocol

/**
 * 零依赖轻量 Markdown 递归块级与行内 AST 解析器
 * 支持：多级标题、递归引用块（内嵌列表/段落/代码块）、多级缩进列表、任务清单、表格、围栏代码块与递归嵌套行内样式
 */
data class MdListItem(
    val indentLevel: Int,
    val text: String
)

data class MdOrderedListItem(
    val indentLevel: Int,
    val number: Int,
    val text: String
)

data class MdTaskItem(
    val indentLevel: Int,
    val checked: Boolean,
    val text: String
)

sealed class MdBlock {
    data class Heading(val level: Int, val text: String) : MdBlock()
    data class Paragraph(val text: String) : MdBlock()
    data class CodeBlock(val lang: String, val code: String) : MdBlock()
    data class BulletList(val items: List<MdListItem>) : MdBlock()
    data class OrderedList(val items: List<MdOrderedListItem>) : MdBlock()
    data class TaskList(val items: List<MdTaskItem>) : MdBlock()
    data class Blockquote(val blocks: List<MdBlock>) : MdBlock()
    data class Table(val headers: List<String>, val rows: List<List<String>>) : MdBlock()
    data object Divider : MdBlock()
}

sealed class MdInlineToken {
    data class Plain(val text: String) : MdInlineToken()
    data class Bold(val children: List<MdInlineToken>) : MdInlineToken()
    data class Italic(val children: List<MdInlineToken>) : MdInlineToken()
    data class BoldItalic(val children: List<MdInlineToken>) : MdInlineToken()
    data class Strike(val children: List<MdInlineToken>) : MdInlineToken()
    data class InlineCode(val code: String) : MdInlineToken()
    data class Link(
        val labelTokens: List<MdInlineToken>,
        val labelPlain: String,
        val url: String
    ) : MdInlineToken()
}

object MarkdownParser {
    private val HEADING_REGEX = Regex("^(#{1,6})\\s+(.+?)\\s*#*$")
    private val DIVIDER_REGEX = Regex("^\\s*(?:[-*_]\\s*){3,}$")
    private val TASK_REGEX = Regex("^(\\s*)[-*+]\\s+\\[([ xX])]\\s+(.+)$")
    private val BULLET_REGEX = Regex("^(\\s*)[-*+]\\s+(.+)$")
    private val ORDERED_REGEX = Regex("^(\\s*)(\\d+)[.)]\\s+(.+)$")
    private val QUOTE_REGEX = Regex("^\\s*>\\s?(.*)$")
    private val TABLE_SEP_REGEX = Regex("^\\|?(?:\\s*:?-{2,}:?\\s*\\|)+\\s*:?-{2,}:?\\s*\\|?$")

    private const val MAX_BLOCK_DEPTH = 4
    private const val MAX_INLINE_DEPTH = 6

    private val ESCAPABLE_CHARS = charArrayOf(
        '*', '_', '`', '[', ']', '(', ')', '~', '\\', '#', '-', '.', '!', '>', '|'
    )

    fun parseMarkdownBlocks(markdown: String, depth: Int = 0): List<MdBlock> {
        if (markdown.isEmpty()) return emptyList()
        val lines = markdown.split(Regex("\\r?\\n"))
        val blocks = mutableListOf<MdBlock>()
        var i = 0

        while (i < lines.size) {
            val line = lines[i]
            val trimmed = line.trim()

            if (trimmed.isEmpty()) {
                i++
                continue
            }

            // 1. 围栏代码块（支持 ``` / ~~~ 以及流式未闭合平滑渲染）
            if (trimmed.startsWith("```") || trimmed.startsWith("~~~")) {
                val fenceChar = trimmed[0]
                var fenceLen = 0
                while (fenceLen < trimmed.length && trimmed[fenceLen] == fenceChar) {
                    fenceLen++
                }
                val fencePrefix = fenceChar.toString().repeat(fenceLen)
                val lang = trimmed.substring(fenceLen).trim()
                val codeLines = mutableListOf<String>()
                i++
                while (i < lines.size) {
                    val curTrim = lines[i].trim()
                    if (curTrim.startsWith(fencePrefix) && curTrim.drop(fenceLen).isBlank()) {
                        i++
                        break
                    }
                    codeLines.add(lines[i])
                    i++
                }
                blocks.add(MdBlock.CodeBlock(lang = lang, code = codeLines.joinToString("\n")))
                continue
            }

            // 2. 分割线
            if (DIVIDER_REGEX.matches(trimmed)) {
                blocks.add(MdBlock.Divider)
                i++
                continue
            }

            // 3. 标题
            val headingMatch = HEADING_REGEX.find(trimmed)
            if (headingMatch != null) {
                val level = headingMatch.groupValues[1].length.coerceIn(1, 6)
                blocks.add(MdBlock.Heading(level = level, text = headingMatch.groupValues[2].trim()))
                i++
                continue
            }

            // 4. GFM 表格（转义竖线不被拆分）
            if (trimmed.contains('|') && i + 1 < lines.size && TABLE_SEP_REGEX.matches(lines[i + 1].trim())) {
                val headers = splitTableRow(trimmed)
                i += 2
                val rows = mutableListOf<List<String>>()
                while (i < lines.size) {
                    val rTrim = lines[i].trim()
                    if (rTrim.isEmpty() || !rTrim.contains('|')) break
                    rows.add(splitTableRow(rTrim))
                    i++
                }
                blocks.add(MdBlock.Table(headers = headers, rows = rows))
                continue
            }

            // 5. 引用块（剥去前置 > 后递归解析内部完整 Markdown 结构）
            if (QUOTE_REGEX.matches(line)) {
                val qLines = mutableListOf<String>()
                while (i < lines.size) {
                    val qm = QUOTE_REGEX.find(lines[i]) ?: break
                    qLines.add(qm.groupValues[1])
                    i++
                }
                val innerMd = qLines.joinToString("\n")
                val innerBlocks = if (depth < MAX_BLOCK_DEPTH) {
                    parseMarkdownBlocks(innerMd, depth + 1)
                } else {
                    listOf(MdBlock.Paragraph(innerMd))
                }
                blocks.add(MdBlock.Blockquote(blocks = innerBlocks))
                continue
            }

            // 6. 任务清单（支持缩进与续行）
            if (TASK_REGEX.matches(line)) {
                val tasks = mutableListOf<MdTaskItem>()
                while (i < lines.size) {
                    val cur = lines[i]
                    val tm = TASK_REGEX.find(cur) ?: break
                    val level = computeIndentLevel(tm.groupValues[1])
                    val checked = tm.groupValues[2].equals("x", ignoreCase = true)
                    val sb = StringBuilder(tm.groupValues[3].trim())
                    i++
                    while (i < lines.size && isIndentedContinuationLine(lines[i])) {
                        sb.append(' ').append(lines[i].trim())
                        i++
                    }
                    tasks.add(MdTaskItem(indentLevel = level, checked = checked, text = sb.toString()))
                }
                blocks.add(MdBlock.TaskList(items = tasks))
                continue
            }

            // 7. 无序列表（支持多级缩进与缩进续行合并）
            if (BULLET_REGEX.matches(line)) {
                val items = mutableListOf<MdListItem>()
                while (i < lines.size) {
                    val cur = lines[i]
                    if (TASK_REGEX.matches(cur)) break
                    val bm = BULLET_REGEX.find(cur) ?: break
                    val level = computeIndentLevel(bm.groupValues[1])
                    val sb = StringBuilder(bm.groupValues[2].trim())
                    i++
                    while (i < lines.size && isIndentedContinuationLine(lines[i])) {
                        sb.append(' ').append(lines[i].trim())
                        i++
                    }
                    items.add(MdListItem(indentLevel = level, text = sb.toString()))
                }
                blocks.add(MdBlock.BulletList(items = items))
                continue
            }

            // 8. 有序列表（支持多级缩进与缩进续行合并）
            if (ORDERED_REGEX.matches(line)) {
                val items = mutableListOf<MdOrderedListItem>()
                while (i < lines.size) {
                    val om = ORDERED_REGEX.find(lines[i]) ?: break
                    val level = computeIndentLevel(om.groupValues[1])
                    val num = om.groupValues[2].toIntOrNull() ?: (items.size + 1)
                    val sb = StringBuilder(om.groupValues[3].trim())
                    i++
                    while (i < lines.size && isIndentedContinuationLine(lines[i])) {
                        sb.append(' ').append(lines[i].trim())
                        i++
                    }
                    items.add(MdOrderedListItem(indentLevel = level, number = num, text = sb.toString()))
                }
                blocks.add(MdBlock.OrderedList(items = items))
                continue
            }

            // 9. 普通段落（合并相邻普通行直到块分隔边界）
            val paraLines = mutableListOf<String>()
            while (i < lines.size) {
                val cur = lines[i]
                val cTrim = cur.trim()
                if (cTrim.isEmpty() || isBlockBoundaryLine(cur, lines, i)) {
                    break
                }
                paraLines.add(cur.trimEnd())
                i++
            }
            if (paraLines.isNotEmpty()) {
                blocks.add(MdBlock.Paragraph(text = paraLines.joinToString("\n")))
            } else {
                i++
            }
        }
        return blocks
    }

    fun parseInlineTokens(text: String, depth: Int = 0): List<MdInlineToken> {
        if (text.isEmpty()) return emptyList()
        if (depth >= MAX_INLINE_DEPTH) return listOf(MdInlineToken.Plain(text))

        val tokens = mutableListOf<MdInlineToken>()
        val plainBuf = StringBuilder()
        var i = 0
        val n = text.length

        fun flushPlain() {
            if (plainBuf.isNotEmpty()) {
                tokens.add(MdInlineToken.Plain(plainBuf.toString()))
                plainBuf.setLength(0)
            }
        }

        while (i < n) {
            val ch = text[i]

            // 1. 反斜杠转义
            if (ch == '\\' && i + 1 < n && text[i + 1] in ESCAPABLE_CHARS) {
                plainBuf.append(text[i + 1])
                i += 2
                continue
            }

            // 2. 行内代码（支持单反引号 `code` 与多反引号 ``code with ` tick``，内部不解析格式）
            if (ch == '`') {
                var tickCount = 1
                while (i + tickCount < n && text[i + tickCount] == '`') {
                    tickCount++
                }
                val close = findClosingBackticks(text, i + tickCount, tickCount)
                if (close > i + tickCount) {
                    flushPlain()
                    var rawCode = text.substring(i + tickCount, close)
                    if (rawCode.length >= 2 && rawCode.startsWith(' ') && rawCode.endsWith(' ') && rawCode.any { it != ' ' }) {
                        rawCode = rawCode.substring(1, rawCode.length - 1)
                    }
                    tokens.add(MdInlineToken.InlineCode(rawCode))
                    i = close + tickCount
                    continue
                }
            }

            // 3. 链接 [label](url)（label 支持嵌套行内代码/加粗）
            if (ch == '[') {
                val closeBracket = findClosingBracketSkippingCode(text, i + 1)
                if (closeBracket > i + 1 && closeBracket + 1 < n && text[closeBracket + 1] == '(') {
                    val closeParen = findClosingParenForUrl(text, closeBracket + 2)
                    if (closeParen > closeBracket + 2) {
                        val labelRaw = text.substring(i + 1, closeBracket)
                        val url = text.substring(closeBracket + 2, closeParen).trim().removeSurrounding("<", ">")
                        if (url.isNotEmpty() && !labelRaw.contains('\n') && !url.contains('\n')) {
                            flushPlain()
                            val labelTokens = parseInlineTokens(labelRaw, depth + 1)
                            val labelPlain = flattenPlainText(labelTokens).ifEmpty { labelRaw }
                            tokens.add(MdInlineToken.Link(labelTokens = labelTokens, labelPlain = labelPlain, url = url))
                            i = closeParen + 1
                            continue
                        }
                    }
                }
            }

            // 4. 粗斜体 ***text*** / ___text___（跳过内部行内代码）
            if (i + 2 < n && ((text[i] == '*' && text[i + 1] == '*' && text[i + 2] == '*') ||
                    (text[i] == '_' && text[i + 1] == '_' && text[i + 2] == '_'))
            ) {
                val delim = text.substring(i, i + 3)
                val close = findClosingDelimiterSkippingCode(text, delim, i + 3)
                if (close > i + 3) {
                    flushPlain()
                    val inner = text.substring(i + 3, close)
                    tokens.add(MdInlineToken.BoldItalic(parseInlineTokens(inner, depth + 1)))
                    i = close + 3
                    continue
                }
            }

            // 5. 粗体 **text** / __text__（跳过内部行内代码与转义，彻底解决 **不要写 `DNS = ...`** 失效问题）
            if (i + 1 < n && ((text[i] == '*' && text[i + 1] == '*') ||
                    (text[i] == '_' && text[i + 1] == '_'))
            ) {
                val delim = text.substring(i, i + 2)
                val close = findClosingDelimiterSkippingCode(text, delim, i + 2)
                if (close > i + 2) {
                    flushPlain()
                    val inner = text.substring(i + 2, close)
                    tokens.add(MdInlineToken.Bold(parseInlineTokens(inner, depth + 1)))
                    i = close + 2
                    continue
                }
            }

            // 6. 删除线 ~~text~~
            if (i + 1 < n && text[i] == '~' && text[i + 1] == '~') {
                val close = findClosingDelimiterSkippingCode(text, "~~", i + 2)
                if (close > i + 2) {
                    flushPlain()
                    val inner = text.substring(i + 2, close)
                    tokens.add(MdInlineToken.Strike(parseInlineTokens(inner, depth + 1)))
                    i = close + 2
                    continue
                }
            }

            // 7. 斜体 *text* 或 _text_（仅对非标识符内部触发，跳过内部行内代码）
            if (ch == '*' || ch == '_') {
                val prevIsWord = i > 0 && text[i - 1].isLetterOrDigit()
                val nextNotSpace = i + 1 < n && !text[i + 1].isWhitespace()
                if (!prevIsWord && nextNotSpace) {
                    val close = findClosingSingleEmSkippingCode(text, ch, i + 1)
                    if (close > i + 1) {
                        flushPlain()
                        val inner = text.substring(i + 1, close)
                        tokens.add(MdInlineToken.Italic(parseInlineTokens(inner, depth + 1)))
                        i = close + 1
                        continue
                    }
                }
            }

            plainBuf.append(ch)
            i++
        }

        flushPlain()
        return tokens
    }

    private fun computeIndentLevel(leadingSpaces: String): Int {
        var cols = 0
        for (c in leadingSpaces) {
            cols += if (c == '\t') 4 else 1
        }
        return (cols / 2).coerceIn(0, 3)
    }

    private fun isIndentedContinuationLine(line: String): Boolean {
        val trim = line.trim()
        if (trim.isEmpty()) return false
        if (!(line.startsWith("  ") || line.startsWith("\t"))) return false
        if (trim.startsWith("```") ||
            trim.startsWith("~~~") ||
            DIVIDER_REGEX.matches(trim) ||
            HEADING_REGEX.matches(trim) ||
            QUOTE_REGEX.matches(line) ||
            TASK_REGEX.matches(line) ||
            BULLET_REGEX.matches(line) ||
            ORDERED_REGEX.matches(line)
        ) {
            return false
        }
        return true
    }

    private fun isBlockBoundaryLine(cur: String, lines: List<String>, index: Int): Boolean {
        val cTrim = cur.trim()
        return cTrim.startsWith("```") ||
            cTrim.startsWith("~~~") ||
            DIVIDER_REGEX.matches(cTrim) ||
            HEADING_REGEX.matches(cTrim) ||
            QUOTE_REGEX.matches(cur) ||
            TASK_REGEX.matches(cur) ||
            BULLET_REGEX.matches(cur) ||
            ORDERED_REGEX.matches(cur) ||
            (cTrim.contains('|') && index + 1 < lines.size && TABLE_SEP_REGEX.matches(lines[index + 1].trim()))
    }

    private fun findClosingBackticks(text: String, start: Int, count: Int): Int {
        var idx = start
        val n = text.length
        while (idx < n) {
            if (text[idx] == '`') {
                var run = 1
                while (idx + run < n && text[idx + run] == '`') {
                    run++
                }
                if (run == count) {
                    return idx
                }
                idx += run
            } else {
                idx++
            }
        }
        return -1
    }

    private fun findClosingBracketSkippingCode(text: String, start: Int): Int {
        var idx = start
        val n = text.length
        while (idx < n) {
            val c = text[idx]
            if (c == '\\') {
                idx += 2
                continue
            }
            if (c == '\n') return -1
            if (c == '`') {
                var run = 1
                while (idx + run < n && text[idx + run] == '`') run++
                val close = findClosingBackticks(text, idx + run, run)
                if (close > 0) {
                    idx = close + run
                    continue
                }
            }
            if (c == ']') return idx
            idx++
        }
        return -1
    }

    private fun findClosingParenForUrl(text: String, start: Int): Int {
        var idx = start
        var depth = 0
        val n = text.length
        while (idx < n) {
            val c = text[idx]
            if (c == '\\') {
                idx += 2
                continue
            }
            if (c == '\n') return -1
            if (c == '(') depth++
            if (c == ')') {
                if (depth == 0) return idx
                depth--
            }
            idx++
        }
        return -1
    }

    private fun findClosingDelimiterSkippingCode(text: String, delim: String, start: Int): Int {
        var idx = start
        val n = text.length
        val dLen = delim.length
        while (idx <= n - dLen) {
            val c = text[idx]
            if (c == '\\') {
                idx += 2
                continue
            }
            if (c == '`') {
                var run = 1
                while (idx + run < n && text[idx + run] == '`') run++
                val close = findClosingBackticks(text, idx + run, run)
                if (close > 0) {
                    idx = close + run
                    continue
                }
            }
            if (text.regionMatches(idx, delim, 0, dLen)) {
                val prevNotSpace = idx > start && !text[idx - 1].isWhitespace()
                if (prevNotSpace) return idx
            }
            idx++
        }
        return -1
    }

    private fun findClosingSingleEmSkippingCode(text: String, ch: Char, start: Int): Int {
        var idx = start
        val n = text.length
        while (idx < n) {
            val c = text[idx]
            if (c == '\\') {
                idx += 2
                continue
            }
            if (c == '\n') return -1
            if (c == '`') {
                var run = 1
                while (idx + run < n && text[idx + run] == '`') run++
                val close = findClosingBackticks(text, idx + run, run)
                if (close > 0) {
                    idx = close + run
                    continue
                }
            }
            if (c == ch) {
                val prevNotSpace = idx > start && !text[idx - 1].isWhitespace()
                val nextNotSame = idx + 1 >= n || text[idx + 1] != ch
                val nextNotWord = ch != '_' || idx + 1 >= n || !text[idx + 1].isLetterOrDigit()
                if (prevNotSpace && nextNotSame && nextNotWord) {
                    return idx
                }
            }
            idx++
        }
        return -1
    }

    private fun flattenPlainText(tokens: List<MdInlineToken>): String = buildString {
        for (tok in tokens) {
            when (tok) {
                is MdInlineToken.Plain -> append(tok.text)
                is MdInlineToken.InlineCode -> append(tok.code)
                is MdInlineToken.Bold -> append(flattenPlainText(tok.children))
                is MdInlineToken.Italic -> append(flattenPlainText(tok.children))
                is MdInlineToken.BoldItalic -> append(flattenPlainText(tok.children))
                is MdInlineToken.Strike -> append(flattenPlainText(tok.children))
                is MdInlineToken.Link -> append(tok.labelPlain)
            }
        }
    }

    private fun splitTableRow(raw: String): List<String> {
        var s = raw.trim()
        if (s.startsWith('|')) s = s.substring(1)
        if (s.endsWith('|') && !s.endsWith("\\|")) s = s.dropLast(1)
        val cells = mutableListOf<String>()
        val cur = StringBuilder()
        var idx = 0
        while (idx < s.length) {
            if (s[idx] == '\\' && idx + 1 < s.length && s[idx + 1] == '|') {
                cur.append('|')
                idx += 2
                continue
            }
            if (s[idx] == '|') {
                cells.add(cur.toString().trim())
                cur.setLength(0)
            } else {
                cur.append(s[idx])
            }
            idx++
        }
        cells.add(cur.toString().trim())
        return cells
    }
}
