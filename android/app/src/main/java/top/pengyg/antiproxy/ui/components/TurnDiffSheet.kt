package top.pengyg.antiproxy.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Description
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import top.pengyg.antiproxy.protocol.RemoteWorkspaceController
import top.pengyg.antiproxy.protocol.TurnFileDiff
import top.pengyg.antiproxy.ui.theme.LocalAgyPalette

private enum class DiffLineKind {
    SAME,
    ADD,
    DEL,
    INFO
}

private data class DiffRenderLine(
    val prefix: String,
    val text: String,
    val kind: DiffLineKind
)

/**
 * 原生代码变更 Diff 抽屉（展示 GetTurnDiff 返回的增删统计与行级对比）
 */
@Composable
fun TurnDiffSheet(
    controller: RemoteWorkspaceController,
    onDismiss: () -> Unit
) {
    val palette = LocalAgyPalette.current
    val expandedPaths = remember { mutableStateMapOf<String, Boolean>() }

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 340.dp, max = 660.dp)
            .navigationBarsPadding()
    ) {
        // 顶栏
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 18.dp, vertical = 16.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(2.dp)
            ) {
                Text(
                    text = "代码变更详情",
                    fontSize = 17.sp,
                    fontWeight = FontWeight.Medium,
                    color = palette.primaryText
                )
                val diff = controller.activeDiffData
                if (diff != null) {
                    Text(
                        text = "${diff.files.size} 个文件 · 新增 +${diff.totalAdditions} · 删除 -${diff.totalDeletions}",
                        fontSize = 11.5.sp,
                        color = palette.secondaryText
                    )
                }
            }

            Text(
                text = "关闭",
                fontSize = 13.5.sp,
                fontWeight = FontWeight.Medium,
                color = palette.secondaryText,
                modifier = Modifier
                    .clip(CircleShape)
                    .background(palette.pillBackground)
                    .clickable { onDismiss() }
                    .padding(horizontal = 14.dp, vertical = 7.dp)
            )
        }

        HorizontalDivider(thickness = 0.5.dp, color = palette.divider)

        val diffData = controller.activeDiffData
        when {
            controller.isLoadingDiff -> {
                Column(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxWidth(),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(10.dp, Alignment.CenterVertically)
                ) {
                    AgentLoadingIndicator(
                        size = 24.dp,
                        color = palette.primaryText
                    )
                    Text(
                        text = "正在从远程计算机拉取 Diff 数据...",
                        fontSize = 13.sp,
                        color = palette.secondaryText
                    )
                }
            }

            diffData == null || diffData.files.isEmpty() -> {
                Column(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxWidth(),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterVertically)
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Description,
                        contentDescription = null,
                        tint = palette.tertiaryText,
                        modifier = Modifier.size(28.dp)
                    )
                    Text(
                        text = "当前步骤未包含可展示的文件变更",
                        fontSize = 13.5.sp,
                        color = palette.secondaryText
                    )
                }
            }

            else -> {
                LazyColumn(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxWidth(),
                    contentPadding = PaddingValues(horizontal = 14.dp, vertical = 12.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    itemsIndexed(
                        items = diffData.files,
                        key = { _, file -> "${file.fileUri}_${file.additions}_${file.deletions}" }
                    ) { idx, file ->
                        val expanded = expandedPaths[file.fileUri] ?: (idx == 0)
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(14.dp))
                                .background(palette.pillBackground.copy(alpha = palette.pillBackground.alpha * 0.72f))
                                .border(0.5.dp, palette.border, RoundedCornerShape(14.dp))
                        ) {
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clickable { expandedPaths[file.fileUri] = !expanded }
                                    .padding(horizontal = 14.dp, vertical = 12.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                Icon(
                                    imageVector = Icons.Rounded.Description,
                                    contentDescription = null,
                                    tint = palette.secondaryText,
                                    modifier = Modifier.size(15.dp)
                                )
                                Text(
                                    text = file.displayPath,
                                    fontSize = 13.5.sp,
                                    fontWeight = FontWeight.Medium,
                                    color = palette.primaryText,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier.weight(1f)
                                )
                                Text(
                                    text = "+${file.additions}",
                                    fontSize = 12.sp,
                                    fontWeight = FontWeight.Medium,
                                    color = palette.statusGreen
                                )
                                Text(
                                    text = "-${file.deletions}",
                                    fontSize = 12.sp,
                                    fontWeight = FontWeight.Medium,
                                    color = palette.statusRed
                                )
                                Icon(
                                    imageVector = Icons.Rounded.KeyboardArrowDown,
                                    contentDescription = null,
                                    tint = palette.tertiaryText,
                                    modifier = Modifier
                                        .size(14.dp)
                                        .rotate(if (expanded) 180f else 0f)
                                )
                            }

                            if (expanded) {
                                HorizontalDivider(thickness = 0.5.dp, color = palette.divider)
                                val lines = remember(file.fileUri, file.originalContents, file.modifiedContents) {
                                    computeDiffLines(file)
                                }
                                Box(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .horizontalScroll(rememberScrollState())
                                        .padding(vertical = 6.dp)
                                ) {
                                    SelectionContainer {
                                        Column {
                                            lines.forEach { line ->
                                                val bg = when (line.kind) {
                                                    DiffLineKind.ADD -> palette.statusGreen.copy(alpha = 0.14f)
                                                    DiffLineKind.DEL -> palette.statusRed.copy(alpha = 0.14f)
                                                    else -> Color.Transparent
                                                }
                                                val fg = when (line.kind) {
                                                    DiffLineKind.ADD -> palette.statusGreen
                                                    DiffLineKind.DEL -> palette.statusRed
                                                    DiffLineKind.INFO -> palette.tertiaryText
                                                    DiffLineKind.SAME -> palette.primaryText
                                                }
                                                Text(
                                                    text = "${line.prefix} ${line.text}",
                                                    fontSize = 11.5.sp,
                                                    fontFamily = FontFamily.Monospace,
                                                    color = fg,
                                                    modifier = Modifier
                                                        .fillMaxWidth()
                                                        .background(bg)
                                                        .padding(start = 10.dp, end = 14.dp, top = 2.dp, bottom = 2.dp)
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

private fun computeDiffLines(file: TurnFileDiff): List<DiffRenderLine> {
    val oldLines = if (file.originalContents.isNotEmpty()) file.originalContents.split(Regex("\\r?\\n")) else emptyList()
    val newLines = if (file.modifiedContents.isNotEmpty()) file.modifiedContents.split(Regex("\\r?\\n")) else emptyList()

    if (oldLines.size.toLong() * newLines.size.toLong() > 60_000L) {
        val fallback = mutableListOf(
            DiffRenderLine(
                prefix = "!",
                text = "文件较大（原 ${oldLines.size} 行 -> 新 ${newLines.size} 行），展示修改后前 80 行预览：",
                kind = DiffLineKind.INFO
            )
        )
        newLines.take(80).forEach { line ->
            fallback.add(DiffRenderLine(prefix = "+", text = line, kind = DiffLineKind.ADD))
        }
        return fallback
    }

    val m = oldLines.size
    val n = newLines.size
    val cols = n + 1
    val dp = IntArray((m + 1) * cols)

    for (i in m - 1 downTo 0) {
        for (j in n - 1 downTo 0) {
            dp[i * cols + j] = if (oldLines[i] == newLines[j]) {
                dp[(i + 1) * cols + (j + 1)] + 1
            } else {
                maxOf(dp[(i + 1) * cols + j], dp[i * cols + (j + 1)])
            }
        }
    }

    val raw = mutableListOf<DiffRenderLine>()
    var i = 0
    var j = 0
    while (i < m && j < n) {
        if (oldLines[i] == newLines[j]) {
            raw.add(DiffRenderLine(" ", oldLines[i], DiffLineKind.SAME))
            i++
            j++
        } else if (dp[(i + 1) * cols + j] >= dp[i * cols + (j + 1)]) {
            raw.add(DiffRenderLine("-", oldLines[i], DiffLineKind.DEL))
            i++
        } else {
            raw.add(DiffRenderLine("+", newLines[j], DiffLineKind.ADD))
            j++
        }
    }
    while (i < m) {
        raw.add(DiffRenderLine("-", oldLines[i], DiffLineKind.DEL))
        i++
    }
    while (j < n) {
        raw.add(DiffRenderLine("+", newLines[j], DiffLineKind.ADD))
        j++
    }

    val keep = BooleanArray(raw.size)
    for (k in raw.indices) {
        if (raw[k].kind == DiffLineKind.ADD || raw[k].kind == DiffLineKind.DEL) {
            val s = maxOf(0, k - 2)
            val e = minOf(raw.size - 1, k + 2)
            for (p in s..e) {
                keep[p] = true
            }
        }
    }

    val compact = mutableListOf<DiffRenderLine>()
    var skipping = false
    for (k in raw.indices) {
        if (keep[k]) {
            skipping = false
            compact.add(raw[k])
        } else if (!skipping) {
            skipping = true
            compact.add(DiffRenderLine("...", "（省略未变更行）", DiffLineKind.INFO))
        }
    }
    return compact
}
