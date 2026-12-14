package top.pengyg.antiproxy.ui.components

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.CheckBox
import androidx.compose.material.icons.rounded.CheckBoxOutlineBlank
import androidx.compose.material.icons.rounded.ContentCopy
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLinkStyles
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.withLink
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import top.pengyg.antiproxy.protocol.MarkdownParser
import top.pengyg.antiproxy.protocol.MdBlock
import top.pengyg.antiproxy.protocol.MdInlineToken
import top.pengyg.antiproxy.ui.theme.LocalAgyPalette

/**
 * 原生 Markdown 富文本渲染组件（零外部依赖，支持递归引用块、多级缩进列表、嵌套行内样式、无斑马纹表格与语法高亮代码块）
 */
@Composable
fun MarkdownContent(
    markdown: String,
    modifier: Modifier = Modifier,
    baseFontSize: TextUnit = 15.5.sp,
    baseLineHeight: TextUnit = 25.sp,
    onOpenFile: ((String) -> Unit)? = null,
    onFeedback: (String) -> Unit = {}
) {
    val blocks = remember(markdown) { MarkdownParser.parseMarkdownBlocks(markdown) }
    if (blocks.isEmpty()) return

    SelectionContainer(modifier = modifier.fillMaxWidth()) {
        MarkdownBlocksColumn(
            blocks = blocks,
            baseFontSize = baseFontSize,
            baseLineHeight = baseLineHeight,
            inBlockquote = false,
            onOpenFile = onOpenFile,
            onFeedback = onFeedback
        )
    }
}

@Composable
private fun MarkdownBlocksColumn(
    blocks: List<MdBlock>,
    baseFontSize: TextUnit,
    baseLineHeight: TextUnit,
    inBlockquote: Boolean,
    onOpenFile: ((String) -> Unit)?,
    onFeedback: (String) -> Unit,
    modifier: Modifier = Modifier
) {
    val palette = LocalAgyPalette.current
    val context = LocalContext.current

    val linkColor = if (palette.isDark) Color(0xFF60A5FA) else Color(0xFF2563EB)
    val inlineCodeBg = if (palette.isDark) Color(0xFF26262B) else Color(0xFFF0F1F4)
    val inlineCodeFg = if (palette.isDark) Color(0xFFE4E4E8) else Color(0xFF1F2937)
    val textColor = if (inBlockquote) palette.secondaryText else palette.primaryText

    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(if (inBlockquote) 6.dp else 10.dp)
    ) {
        blocks.forEachIndexed { idx, block ->
            when (block) {
                is MdBlock.Heading -> {
                    val (fontSize, lineHeight, topPad) = when (block.level) {
                        1 -> Triple(20.sp, 28.sp, if (idx == 0) 0.dp else 14.dp)
                        2 -> Triple(17.5.sp, 25.sp, if (idx == 0) 0.dp else 12.dp)
                        3 -> Triple(16.sp, 23.sp, if (idx == 0) 0.dp else 10.dp)
                        else -> Triple(15.sp, 22.sp, if (idx == 0) 0.dp else 6.dp)
                    }
                    val headingWeight = if (block.level <= 2) FontWeight.Bold else FontWeight.SemiBold
                    MarkdownInlineText(
                        text = block.text,
                        fontSize = fontSize,
                        lineHeight = lineHeight,
                        fontWeight = headingWeight,
                        baseColor = palette.primaryText,
                        codeColor = inlineCodeFg,
                        inlineCodeBg = inlineCodeBg,
                        linkColor = linkColor,
                        onOpenFile = onOpenFile,
                        onFeedback = onFeedback,
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(top = topPad)
                    )
                }

                is MdBlock.Paragraph -> {
                    MarkdownInlineText(
                        text = block.text,
                        fontSize = baseFontSize,
                        lineHeight = baseLineHeight,
                        fontWeight = FontWeight.Normal,
                        baseColor = textColor,
                        codeColor = inlineCodeFg,
                        inlineCodeBg = inlineCodeBg,
                        linkColor = linkColor,
                        onOpenFile = onOpenFile,
                        onFeedback = onFeedback,
                        modifier = Modifier.fillMaxWidth()
                    )
                }

                is MdBlock.CodeBlock -> {
                    MarkdownCodeBlock(
                        lang = block.lang,
                        code = block.code,
                        onCopy = {
                            val ok = copyMarkdownText(context, block.code)
                            onFeedback(if (ok) "已复制代码" else "复制失败")
                        }
                    )
                }

                is MdBlock.BulletList -> {
                    Column(
                        modifier = Modifier.fillMaxWidth(),
                        verticalArrangement = Arrangement.spacedBy(7.dp)
                    ) {
                        block.items.forEach { item ->
                            val marker = when (item.indentLevel % 3) {
                                0 -> "·"
                                1 -> "◦"
                                else -> "▪"
                            }
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(start = (item.indentLevel * 16).dp),
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                                verticalAlignment = Alignment.Top
                            ) {
                                Text(
                                    text = marker,
                                    fontSize = baseFontSize,
                                    lineHeight = baseLineHeight,
                                    fontWeight = FontWeight.Bold,
                                    color = palette.secondaryText
                                )
                                MarkdownInlineText(
                                    text = item.text,
                                    fontSize = baseFontSize,
                                    lineHeight = baseLineHeight,
                                    fontWeight = FontWeight.Normal,
                                    baseColor = textColor,
                                    codeColor = inlineCodeFg,
                                    inlineCodeBg = inlineCodeBg,
                                    linkColor = linkColor,
                                    onOpenFile = onOpenFile,
                                    onFeedback = onFeedback,
                                    modifier = Modifier.weight(1f)
                                )
                            }
                        }
                    }
                }

                is MdBlock.OrderedList -> {
                    Column(
                        modifier = Modifier.fillMaxWidth(),
                        verticalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        block.items.forEach { item ->
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(start = (item.indentLevel * 16).dp),
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                                verticalAlignment = Alignment.Top
                            ) {
                                Text(
                                    text = "${item.number}.",
                                    fontSize = (baseFontSize.value - 0.5f).sp,
                                    lineHeight = baseLineHeight,
                                    fontWeight = FontWeight.Medium,
                                    fontFamily = FontFamily.Monospace,
                                    color = palette.secondaryText
                                )
                                MarkdownInlineText(
                                    text = item.text,
                                    fontSize = baseFontSize,
                                    lineHeight = baseLineHeight,
                                    fontWeight = FontWeight.Normal,
                                    baseColor = textColor,
                                    codeColor = inlineCodeFg,
                                    inlineCodeBg = inlineCodeBg,
                                    linkColor = linkColor,
                                    onOpenFile = onOpenFile,
                                    onFeedback = onFeedback,
                                    modifier = Modifier.weight(1f)
                                )
                            }
                        }
                    }
                }

                is MdBlock.TaskList -> {
                    Column(
                        modifier = Modifier.fillMaxWidth(),
                        verticalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        block.items.forEach { item ->
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(start = (item.indentLevel * 16).dp),
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                                verticalAlignment = Alignment.Top
                            ) {
                                Icon(
                                    imageVector = if (item.checked) Icons.Rounded.CheckBox else Icons.Rounded.CheckBoxOutlineBlank,
                                    contentDescription = null,
                                    tint = if (item.checked) palette.statusGreen else palette.tertiaryText,
                                    modifier = Modifier
                                        .padding(top = 3.dp)
                                        .size(16.dp)
                                )
                                MarkdownInlineText(
                                    text = item.text,
                                    fontSize = baseFontSize,
                                    lineHeight = baseLineHeight,
                                    fontWeight = FontWeight.Normal,
                                    baseColor = if (item.checked) palette.secondaryText else textColor,
                                    codeColor = inlineCodeFg,
                                    inlineCodeBg = inlineCodeBg,
                                    linkColor = linkColor,
                                    onOpenFile = onOpenFile,
                                    onFeedback = onFeedback,
                                    modifier = Modifier.weight(1f)
                                )
                            }
                        }
                    }
                }

                is MdBlock.Blockquote -> {
                    val quoteBg = if (palette.isDark) Color(0xFF1A1A1E) else Color(0xFFF6F7FA)
                    val barColor = palette.brandAccent
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(IntrinsicSize.Min)
                            .clip(RoundedCornerShape(10.dp))
                            .background(quoteBg)
                    ) {
                        Box(
                            modifier = Modifier
                                .width(3.dp)
                                .fillMaxHeight()
                                .background(barColor.copy(alpha = 0.72f))
                        )
                        Box(
                            modifier = Modifier
                                .weight(1f)
                                .padding(horizontal = 12.dp, vertical = 10.dp)
                        ) {
                            MarkdownBlocksColumn(
                                blocks = block.blocks,
                                baseFontSize = (baseFontSize.value - 0.5f).sp,
                                baseLineHeight = (baseLineHeight.value - 1.5f).sp,
                                inBlockquote = true,
                                onOpenFile = onOpenFile,
                                onFeedback = onFeedback
                            )
                        }
                    }
                }

                is MdBlock.Table -> {
                    MarkdownTableBlock(
                        headers = block.headers,
                        rows = block.rows,
                        codeColor = inlineCodeFg,
                        linkColor = linkColor,
                        inlineCodeBg = inlineCodeBg,
                        onOpenFile = onOpenFile,
                        onFeedback = onFeedback
                    )
                }

                MdBlock.Divider -> {
                    HorizontalDivider(
                        thickness = 0.6.dp,
                        color = palette.divider,
                        modifier = Modifier.padding(vertical = 4.dp)
                    )
                }
            }
        }
    }
}

@Composable
private fun MarkdownInlineText(
    text: String,
    fontSize: TextUnit,
    lineHeight: TextUnit,
    fontWeight: FontWeight,
    baseColor: Color,
    codeColor: Color,
    inlineCodeBg: Color,
    linkColor: Color,
    onOpenFile: ((String) -> Unit)?,
    onFeedback: (String) -> Unit,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val uriHandler = LocalUriHandler.current
    val tokens = remember(text) { MarkdownParser.parseInlineTokens(text) }

    val inlineCodeSize = remember(fontSize) { (fontSize.value * 0.88f).coerceAtLeast(11.5f).sp }

    val annotated = remember(tokens, baseColor, codeColor, inlineCodeBg, linkColor, inlineCodeSize, onOpenFile) {
        buildAnnotatedString {
            appendInlineTokens(
                tokens = tokens,
                baseColor = baseColor,
                codeColor = codeColor,
                codeBg = inlineCodeBg,
                codeSize = inlineCodeSize,
                linkColor = linkColor,
                onHandleLink = { url ->
                    if (url.startsWith("http://", ignoreCase = true) || url.startsWith("https://", ignoreCase = true)) {
                        try {
                            uriHandler.openUri(url)
                        } catch (_: Throwable) {
                            copyMarkdownText(context, url)
                            onFeedback("已复制链接：$url")
                        }
                    } else if (onOpenFile != null) {
                        onOpenFile(url)
                    } else {
                        copyMarkdownText(context, url)
                        val shortName = url.trimEnd('/').substringAfterLast('/').substringAfterLast('\\').ifEmpty { url }
                        onFeedback("已复制路径：$shortName")
                    }
                }
            )
        }
    }

    Text(
        text = annotated,
        style = TextStyle(
            fontSize = fontSize,
            lineHeight = lineHeight,
            fontWeight = fontWeight,
            color = baseColor
        ),
        modifier = modifier
    )
}

private fun AnnotatedString.Builder.appendInlineTokens(
    tokens: List<MdInlineToken>,
    baseColor: Color,
    codeColor: Color,
    codeBg: Color,
    codeSize: TextUnit,
    linkColor: Color,
    onHandleLink: (String) -> Unit
) {
    for (tok in tokens) {
        when (tok) {
            is MdInlineToken.Plain -> append(tok.text)

            is MdInlineToken.Bold -> withStyle(SpanStyle(fontWeight = FontWeight.SemiBold)) {
                appendInlineTokens(tok.children, baseColor, codeColor, codeBg, codeSize, linkColor, onHandleLink)
            }

            is MdInlineToken.Italic -> withStyle(SpanStyle(fontStyle = FontStyle.Italic)) {
                appendInlineTokens(tok.children, baseColor, codeColor, codeBg, codeSize, linkColor, onHandleLink)
            }

            is MdInlineToken.BoldItalic -> withStyle(
                SpanStyle(fontWeight = FontWeight.SemiBold, fontStyle = FontStyle.Italic)
            ) {
                appendInlineTokens(tok.children, baseColor, codeColor, codeBg, codeSize, linkColor, onHandleLink)
            }

            is MdInlineToken.Strike -> withStyle(
                SpanStyle(textDecoration = TextDecoration.LineThrough, color = baseColor.copy(alpha = 0.62f))
            ) {
                appendInlineTokens(tok.children, baseColor, codeColor, codeBg, codeSize, linkColor, onHandleLink)
            }

            is MdInlineToken.InlineCode -> withStyle(
                SpanStyle(
                    fontFamily = FontFamily.Monospace,
                    fontStyle = FontStyle.Normal,
                    fontWeight = FontWeight.Normal,
                    fontSize = codeSize,
                    color = codeColor,
                    background = codeBg
                )
            ) {
                append('\u2009')
                append(tok.code)
                append('\u2009')
            }

            is MdInlineToken.Link -> {
                val link = LinkAnnotation.Clickable(
                    tag = tok.url,
                    styles = TextLinkStyles(
                        style = SpanStyle(
                            color = linkColor,
                            textDecoration = TextDecoration.Underline,
                            fontWeight = FontWeight.Medium
                        )
                    ),
                    linkInteractionListener = { onHandleLink(tok.url) }
                )
                withLink(link) {
                    appendInlineTokens(tok.labelTokens, linkColor, linkColor, codeBg, codeSize, linkColor, onHandleLink)
                }
            }
        }
    }
}

@Composable
private fun MarkdownCodeBlock(
    lang: String,
    code: String,
    onCopy: () -> Unit
) {
    val palette = LocalAgyPalette.current
    val headerBg = if (palette.isDark) Color(0xFF1D1D21) else Color(0xFFEEF0F4)
    val bodyBg = if (palette.isDark) Color(0xFF161619) else Color(0xFFF6F7F9)
    val highlighted = remember(code, lang, palette.isDark) {
        highlightCodeSnippet(code, lang, palette.isDark)
    }

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(12.dp))
            .background(bodyBg)
            .border(0.6.dp, palette.border, RoundedCornerShape(12.dp))
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .background(headerBg)
                .padding(horizontal = 12.dp, vertical = 7.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                text = lang.ifEmpty { "code" }.lowercase(),
                fontSize = 11.sp,
                fontWeight = FontWeight.Medium,
                fontFamily = FontFamily.Monospace,
                color = palette.tertiaryText,
                modifier = Modifier.weight(1f)
            )
            Row(
                modifier = Modifier
                    .clip(RoundedCornerShape(6.dp))
                    .clickable { onCopy() }
                    .padding(horizontal = 6.dp, vertical = 2.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp)
            ) {
                Icon(
                    imageVector = Icons.Rounded.ContentCopy,
                    contentDescription = "复制代码",
                    tint = palette.secondaryText,
                    modifier = Modifier.size(12.dp)
                )
                Text(
                    text = "复制",
                    fontSize = 11.5.sp,
                    fontWeight = FontWeight.Medium,
                    color = palette.secondaryText
                )
            }
        }

        Box(
            modifier = Modifier
                .fillMaxWidth()
                .horizontalScroll(rememberScrollState())
        ) {
            Text(
                text = highlighted,
                style = TextStyle(
                    fontSize = 12.5.sp,
                    lineHeight = 19.sp,
                    fontFamily = FontFamily.Monospace,
                    fontStyle = FontStyle.Normal,
                    color = palette.primaryText
                ),
                modifier = Modifier.padding(horizontal = 13.dp, vertical = 11.dp)
            )
        }
    }
}

private val CODE_KEYWORDS = setOf(
    "fun", "val", "var", "class", "object", "interface", "enum", "sealed", "data", "private", "public",
    "internal", "override", "suspend", "return", "if", "else", "when", "for", "while", "break", "continue",
    "import", "package", "try", "catch", "finally", "throw", "null", "true", "false", "this", "super",
    "const", "let", "function", "async", "await", "export", "from", "def", "lambda", "with", "as",
    "sudo", "systemctl", "chmod", "chown", "echo", "cat", "tee", "grep", "curl", "wg", "ip", "iptables",
    "git", "adb", "gradlew", "docker", "restart", "enable", "status", "up", "down", "eof"
)

internal fun highlightCodeSnippet(code: String, lang: String, isDark: Boolean): AnnotatedString {
    if (code.isEmpty()) return AnnotatedString("")
    val commentColor = if (isDark) Color(0xFF6B7280) else Color(0xFF6E7781)
    val stringColor = if (isDark) Color(0xFF7EE787) else Color(0xFF0F766E)
    val keywordColor = if (isDark) Color(0xFF79C0FF) else Color(0xFF1D4ED8)
    val numberColor = if (isDark) Color(0xFFFFA657) else Color(0xFFB45309)
    val flagColor = if (isDark) Color(0xFFD2A8FF) else Color(0xFF6D28D9)

    val supportsHashComment = lang.isEmpty() ||
        lang.equals("bash", true) || lang.equals("sh", true) || lang.equals("zsh", true) ||
        lang.equals("shell", true) || lang.equals("python", true) || lang.equals("py", true) ||
        lang.equals("yaml", true) || lang.equals("yml", true) || lang.equals("ini", true) ||
        lang.equals("conf", true) || lang.equals("toml", true)

    return buildAnnotatedString {
        var i = 0
        val n = code.length
        while (i < n) {
            val ch = code[i]

            // 1. 行注释 // 或 #
            val isSlashComment = ch == '/' && i + 1 < n && code[i + 1] == '/'
            val isHashComment = supportsHashComment && ch == '#' && (i == 0 || code[i - 1].isWhitespace())
            if (isSlashComment || isHashComment) {
                val eol = code.indexOf('\n', i).let { if (it < 0) n else it }
                withStyle(SpanStyle(color = commentColor, fontStyle = FontStyle.Normal)) {
                    append(code.substring(i, eol))
                }
                i = eol
                continue
            }

            // 2. 字符串 "..." / '...'
            if (ch == '"' || ch == '\'') {
                var end = i + 1
                while (end < n) {
                    if (code[end] == '\\' && end + 1 < n) {
                        end += 2
                        continue
                    }
                    if (code[end] == ch) {
                        end++
                        break
                    }
                    if (code[end] == '\n') break
                    end++
                }
                withStyle(SpanStyle(color = stringColor, fontStyle = FontStyle.Normal)) {
                    append(code.substring(i, end))
                }
                i = end
                continue
            }

            // 3. CLI 选项标志 --flag
            if (ch == '-' && i + 1 < n && (code[i + 1] == '-' || code[i + 1].isLetter()) &&
                (i == 0 || code[i - 1].isWhitespace())
            ) {
                var end = i + 1
                while (end < n && (code[end].isLetterOrDigit() || code[end] == '-' || code[end] == '_')) {
                    end++
                }
                withStyle(SpanStyle(color = flagColor, fontStyle = FontStyle.Normal)) {
                    append(code.substring(i, end))
                }
                i = end
                continue
            }

            // 4. 数字或 IP 段字面量
            if (ch.isDigit() && (i == 0 || !code[i - 1].isLetterOrDigit())) {
                var end = i + 1
                while (end < n && (code[end].isDigit() || code[end] == '.' || code[end] == '/' || code[end] == ':')) {
                    end++
                }
                withStyle(SpanStyle(color = numberColor, fontStyle = FontStyle.Normal)) {
                    append(code.substring(i, end))
                }
                i = end
                continue
            }

            // 5. 标识符 / 关键字
            if (ch.isLetter() || ch == '_') {
                var end = i + 1
                while (end < n && (code[end].isLetterOrDigit() || code[end] == '_')) {
                    end++
                }
                val word = code.substring(i, end)
                if (word.lowercase() in CODE_KEYWORDS) {
                    withStyle(SpanStyle(color = keywordColor, fontWeight = FontWeight.Medium, fontStyle = FontStyle.Normal)) {
                        append(word)
                    }
                } else {
                    append(word)
                }
                i = end
                continue
            }

            append(ch)
            i++
        }
    }
}

@Composable
private fun MarkdownTableBlock(
    headers: List<String>,
    rows: List<List<String>>,
    codeColor: Color,
    linkColor: Color,
    inlineCodeBg: Color,
    onOpenFile: ((String) -> Unit)?,
    onFeedback: (String) -> Unit
) {
    val palette = LocalAgyPalette.current
    val colCount = maxOf(headers.size, rows.maxOfOrNull { it.size } ?: 0)
    if (colCount == 0) return

    val headerBg = if (palette.isDark) Color(0xFF171A21) else Color(0xFFF3F5F8)

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(10.dp))
            .border(0.6.dp, palette.border, RoundedCornerShape(10.dp))
            .horizontalScroll(rememberScrollState())
    ) {
        Column {
            if (headers.isNotEmpty()) {
                Row(modifier = Modifier.background(headerBg)) {
                    for (c in 0 until colCount) {
                        val cellText = headers.getOrElse(c) { "" }
                        Box(
                            modifier = Modifier
                                .widthIn(min = 84.dp, max = 220.dp)
                                .padding(horizontal = 11.dp, vertical = 8.dp)
                        ) {
                            MarkdownInlineText(
                                text = cellText,
                                fontSize = 12.5.sp,
                                lineHeight = 18.sp,
                                fontWeight = FontWeight.SemiBold,
                                baseColor = palette.primaryText,
                                codeColor = codeColor,
                                inlineCodeBg = inlineCodeBg,
                                linkColor = linkColor,
                                onOpenFile = onOpenFile,
                                onFeedback = onFeedback
                            )
                        }
                    }
                }
                HorizontalDivider(thickness = 0.6.dp, color = palette.divider)
            }

            rows.forEachIndexed { rIdx, row ->
                Row {
                    for (c in 0 until colCount) {
                        val cellText = row.getOrElse(c) { "" }
                        Box(
                            modifier = Modifier
                                .widthIn(min = 84.dp, max = 220.dp)
                                .padding(horizontal = 11.dp, vertical = 8.dp)
                        ) {
                            MarkdownInlineText(
                                text = cellText,
                                fontSize = 12.5.sp,
                                lineHeight = 18.sp,
                                fontWeight = FontWeight.Normal,
                                baseColor = palette.primaryText,
                                codeColor = codeColor,
                                inlineCodeBg = inlineCodeBg,
                                linkColor = linkColor,
                                onOpenFile = onOpenFile,
                                onFeedback = onFeedback
                            )
                        }
                    }
                }
                if (rIdx < rows.lastIndex) {
                    HorizontalDivider(thickness = 0.5.dp, color = palette.divider)
                }
            }
        }
    }
}

private fun copyMarkdownText(context: Context, text: String): Boolean {
    return try {
        val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager ?: return false
        cm.setPrimaryClip(ClipData.newPlainText("markdown", text))
        true
    } catch (_: Throwable) {
        false
    }
}
