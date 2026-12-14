package top.pengyg.antiproxy

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import top.pengyg.antiproxy.protocol.ChecklistStatus
import top.pengyg.antiproxy.protocol.ChecklistStepItem
import top.pengyg.antiproxy.protocol.ConversationStep
import top.pengyg.antiproxy.protocol.CortexStepStatus
import top.pengyg.antiproxy.protocol.InteractionKind
import top.pengyg.antiproxy.protocol.MarkdownParser
import top.pengyg.antiproxy.protocol.MdBlock
import top.pengyg.antiproxy.protocol.MdInlineToken
import top.pengyg.antiproxy.protocol.PendingInteractionInfo
import top.pengyg.antiproxy.protocol.StepVisualKind
import top.pengyg.antiproxy.protocol.SubagentInvocationItem
import top.pengyg.antiproxy.protocol.TaskBoundaryInfo
import top.pengyg.antiproxy.protocol.TaskBoundaryMode
import top.pengyg.antiproxy.protocol.TimelineDisplayItem
import top.pengyg.antiproxy.protocol.TimelineGrouper
import top.pengyg.antiproxy.ui.components.AGENT_LOADING_PERIOD_MS
import top.pengyg.antiproxy.ui.components.computeAgentDotAlphas
import top.pengyg.antiproxy.ui.components.computeAgentLoadingProgress
import top.pengyg.antiproxy.ui.components.computeSegmentContinuousFromX
import top.pengyg.antiproxy.ui.components.computeSegmentIndexFromX
import top.pengyg.antiproxy.ui.components.computeSwitchFractionFromX

class MarkdownAndTimelineTest {

    @Test
    fun markdownParser_块级与行内多格式解析() {
        val md = """
            # 一级标题
            这是一段包含 **粗体**、*斜体*、`行内代码`、~~删除线~~ 以及 [链接](https://antigravity.google.com) 的说明。

            - 无序项 A
            - 无序项 B

            1. 有序一
            2. 有序二

            - [x] 已完成任务
            - [ ] 待办任务

            > 引用注意事项

            | 列1 | 列2 |
            | --- | --- |
            | A | `B` |

            ---

            ```kotlin
            fun greet() = println("ok")
            ```
        """.trimIndent()

        val blocks = MarkdownParser.parseMarkdownBlocks(md)
        assertTrue(blocks[0] is MdBlock.Heading)
        assertEquals(1, (blocks[0] as MdBlock.Heading).level)
        assertEquals("一级标题", (blocks[0] as MdBlock.Heading).text)

        assertTrue(blocks[1] is MdBlock.Paragraph)
        val tokens = MarkdownParser.parseInlineTokens((blocks[1] as MdBlock.Paragraph).text)
        assertTrue(tokens.any { it is MdInlineToken.Bold && (it.children.firstOrNull() as? MdInlineToken.Plain)?.text == "粗体" })
        assertTrue(tokens.any { it is MdInlineToken.Italic && (it.children.firstOrNull() as? MdInlineToken.Plain)?.text == "斜体" })
        assertTrue(tokens.any { it is MdInlineToken.InlineCode && it.code == "行内代码" })
        assertTrue(tokens.any { it is MdInlineToken.Strike && (it.children.firstOrNull() as? MdInlineToken.Plain)?.text == "删除线" })
        assertTrue(tokens.any { it is MdInlineToken.Link && it.labelPlain == "链接" && it.url == "https://antigravity.google.com" })

        assertTrue(blocks[2] is MdBlock.BulletList)
        val bullets = (blocks[2] as MdBlock.BulletList).items
        assertEquals(listOf("无序项 A", "无序项 B"), bullets.map { it.text })

        assertTrue(blocks[3] is MdBlock.OrderedList)
        val ordered = (blocks[3] as MdBlock.OrderedList).items
        assertEquals(listOf(1 to "有序一", 2 to "有序二"), ordered.map { it.number to it.text })

        assertTrue(blocks[4] is MdBlock.TaskList)
        val tasks = (blocks[4] as MdBlock.TaskList).items
        assertEquals(listOf(true to "已完成任务", false to "待办任务"), tasks.map { it.checked to it.text })

        assertTrue(blocks[5] is MdBlock.Blockquote)
        val qBlocks = (blocks[5] as MdBlock.Blockquote).blocks
        assertTrue(qBlocks.firstOrNull() is MdBlock.Paragraph)
        assertEquals("引用注意事项", (qBlocks.first() as MdBlock.Paragraph).text)

        assertTrue(blocks[6] is MdBlock.Table)
        val table = blocks[6] as MdBlock.Table
        assertEquals(listOf("列1", "列2"), table.headers)
        assertEquals(listOf(listOf("A", "`B`")), table.rows)

        assertTrue(blocks[7] is MdBlock.Divider)

        assertTrue(blocks[8] is MdBlock.CodeBlock)
        val code = blocks[8] as MdBlock.CodeBlock
        assertEquals("kotlin", code.lang)
        assertTrue(code.code.contains("fun greet()"))
    }

    @Test
    fun markdownParser_引用块内嵌套列表与粗体嵌套行内代码() {
        val md = """
            > 配置注意点：
            > - **不要写 `DNS = ...`**：精简版 Linux 若无 `resolvconf` 会直接报错
            > - **`AllowedIPs` 范围**：上面的 `192.168.254.0/24` 仅允许指定网段
        """.trimIndent()

        val blocks = MarkdownParser.parseMarkdownBlocks(md)
        assertEquals(1, blocks.size)
        val quote = blocks[0] as MdBlock.Blockquote
        assertEquals(2, quote.blocks.size)
        assertTrue(quote.blocks[0] is MdBlock.Paragraph)
        assertEquals("配置注意点：", (quote.blocks[0] as MdBlock.Paragraph).text)

        val innerList = quote.blocks[1] as MdBlock.BulletList
        assertEquals(2, innerList.items.size)

        val item1Tokens = MarkdownParser.parseInlineTokens(innerList.items[0].text)
        val bold1 = item1Tokens.firstOrNull { it is MdInlineToken.Bold } as? MdInlineToken.Bold
        assertTrue(bold1 != null)
        assertEquals(2, bold1!!.children.size)
        assertEquals("不要写 ", (bold1.children[0] as MdInlineToken.Plain).text)
        assertEquals("DNS = ...", (bold1.children[1] as MdInlineToken.InlineCode).code)
        assertFalse(innerList.items[0].text.contains("不要写 \\`"))

        val item2Tokens = MarkdownParser.parseInlineTokens(innerList.items[1].text)
        val bold2 = item2Tokens.firstOrNull { it is MdInlineToken.Bold } as? MdInlineToken.Bold
        assertTrue(bold2 != null)
        assertEquals("AllowedIPs", (bold2!!.children[0] as MdInlineToken.InlineCode).code)
        assertEquals(" 范围", (bold2.children[1] as MdInlineToken.Plain).text)
    }

    @Test
    fun markdownParser_多级缩进列表与链接嵌套行内代码() {
        val md = """
            - **包含 `**` 的行内代码**：查看 [`MainActivity.kt`](file:///c:/MainActivity.kt)
              - 二级缩进子项
                - 三级缩进子项
        """.trimIndent()

        val blocks = MarkdownParser.parseMarkdownBlocks(md)
        assertEquals(1, blocks.size)
        val list = blocks[0] as MdBlock.BulletList
        assertEquals(3, list.items.size)
        assertEquals(0, list.items[0].indentLevel)
        assertEquals(1, list.items[1].indentLevel)
        assertEquals(2, list.items[2].indentLevel)

        val tokens = MarkdownParser.parseInlineTokens(list.items[0].text)
        val bold = tokens[0] as MdInlineToken.Bold
        assertTrue(bold.children.any { it is MdInlineToken.InlineCode && it.code == "**" })
        val link = tokens.firstOrNull { it is MdInlineToken.Link } as? MdInlineToken.Link
        assertTrue(link != null)
        assertEquals("MainActivity.kt", link!!.labelPlain)
        assertTrue(link.labelTokens.any { it is MdInlineToken.InlineCode && it.code == "MainActivity.kt" })
    }

    @Test
    fun timelineGrouper_保留用户消息与合并中间过程步骤() {
        val steps = listOf(
            ConversationStep(
                stepIndex = 0,
                status = CortexStepStatus.DONE,
                kind = StepVisualKind.USER_INPUT,
                userText = "帮我看下构建"
            ),
            ConversationStep(
                stepIndex = 1,
                status = CortexStepStatus.DONE,
                kind = StepVisualKind.CHECKLIST_UPDATE,
                checklistItems = listOf(ChecklistStepItem("检查脚本", ChecklistStatus.IN_PROGRESS))
            ),
            ConversationStep(
                stepIndex = 2,
                status = CortexStepStatus.DONE,
                kind = StepVisualKind.PLANNER_RESPONSE,
                thinkingText = "先读取目录",
                toolCallNames = mutableListOf("list_dir")
            ),
            ConversationStep(
                stepIndex = 3,
                status = CortexStepStatus.DONE,
                kind = StepVisualKind.RUN_COMMAND,
                commandLine = "./gradlew test",
                exitCode = 0
            ),
            ConversationStep(
                stepIndex = 4,
                status = CortexStepStatus.DONE,
                kind = StepVisualKind.TASK_BOUNDARY,
                taskBoundary = TaskBoundaryInfo("编译测试", "执行中", "汇总", TaskBoundaryMode.EXECUTION, "")
            ),
            ConversationStep(
                stepIndex = 5,
                status = CortexStepStatus.WAITING,
                kind = StepVisualKind.RUN_COMMAND,
                commandLine = "rm -rf build",
                pendingInteraction = PendingInteractionInfo(
                    InteractionKind.RUN_COMMAND, 5, "执行命令", "rm -rf build", "rm -rf build", "", "", ""
                )
            ),
            ConversationStep(
                stepIndex = 6,
                status = CortexStepStatus.DONE,
                kind = StepVisualKind.PLANNER_RESPONSE,
                responseText = "已完成测试，全部通过。"
            )
        )

        val grouped = TimelineGrouper.groupSteps(steps)
        assertEquals(5, grouped.size)
        assertTrue(grouped[0] is TimelineDisplayItem.UserMessage)
        assertEquals("帮我看下构建", (grouped[0] as TimelineDisplayItem.UserMessage).step.userText)

        assertTrue(grouped[1] is TimelineDisplayItem.ProcessGroup)
        val pg = grouped[1] as TimelineDisplayItem.ProcessGroup
        assertEquals(2, pg.steps.size)
        assertFalse(pg.isRunning)

        assertTrue(grouped[2] is TimelineDisplayItem.TaskBoundaryCard)
        assertTrue(grouped[3] is TimelineDisplayItem.ApprovalCard)
        assertTrue(grouped[4] is TimelineDisplayItem.AssistantReply)
        assertEquals("已完成测试，全部通过。", (grouped[4] as TimelineDisplayItem.AssistantReply).step.responseText)
    }

    @Test
    fun timelineGrouper_将子智能体步骤生成独立SubagentCard() {
        val steps = listOf(
            ConversationStep(
                stepIndex = 0,
                status = CortexStepStatus.DONE,
                kind = StepVisualKind.PLANNER_RESPONSE,
                thinkingText = "规划检查浏览器效果"
            ),
            ConversationStep(
                stepIndex = 1,
                status = CortexStepStatus.RUNNING,
                kind = StepVisualKind.SUBAGENT_CALL,
                subagentCalls = listOf(
                    SubagentInvocationItem(
                        conversationId = "sub-browser-9",
                        typeName = "browser",
                        role = "校验网页播放页",
                        prompt = "打开网页检查控件",
                        isBrowser = true
                    )
                )
            ),
            ConversationStep(
                stepIndex = 2,
                status = CortexStepStatus.DONE,
                kind = StepVisualKind.PLANNER_RESPONSE,
                responseText = "已派出子智能体核验。"
            )
        )

        val grouped = TimelineGrouper.groupSteps(steps)
        assertEquals(3, grouped.size)
        assertTrue(grouped[0] is TimelineDisplayItem.ProcessGroup)
        assertTrue(grouped[1] is TimelineDisplayItem.SubagentCard)
        val subCard = grouped[1] as TimelineDisplayItem.SubagentCard
        assertEquals("sub-browser-9", subCard.calls[0].conversationId)
        assertTrue(subCard.calls[0].isBrowser)
        assertTrue(grouped[2] is TimelineDisplayItem.AssistantReply)
    }

    @Test
    fun 四点加载动画全局相位同步与顺时针包络校验() {
        assertEquals(1400L, AGENT_LOADING_PERIOD_MS)
        assertEquals(0f, computeAgentLoadingProgress(0L), 0.0001f)
        assertEquals(0f, computeAgentLoadingProgress(1400L), 0.0001f)
        assertEquals(0.5f, computeAgentLoadingProgress(700L), 0.0001f)
        assertEquals(0.75f, computeAgentLoadingProgress(-350L), 0.0001f)

        // 同一单调时间戳对全屏任意多个实例始终算出完全一致的全局相位
        val sameTs = 987654321L
        val p1 = computeAgentLoadingProgress(sameTs)
        val p2 = computeAgentLoadingProgress(sameTs)
        assertEquals(p1, p2, 0.0f)

        // 验证 t=0 初始 4 个点透明度与官方 CSS agentStateDotTick 关键帧一致
        val initialAlphas = computeAgentDotAlphas(0f)
        assertEquals(4, initialAlphas.size)
        assertEquals(0.20f, initialAlphas[0], 0.02f)
        assertEquals(0.39f, initialAlphas[1], 0.02f)
        assertEquals(0.84f, initialAlphas[2], 0.02f)
        assertEquals(0.98f, initialAlphas[3], 0.02f)

        // 验证顺时针峰值依次落在：左下(3) -> 左上(0) -> 右上(1) -> 右下(2)
        val peakTimes = listOf(0.05f to 3, 0.30f to 0, 0.55f to 1, 0.80f to 2)
        for ((t, expectedPeakIdx) in peakTimes) {
            val alphas = computeAgentDotAlphas(t)
            val maxIdx = alphas.indices.maxByOrNull { alphas[it] } ?: -1
            assertEquals("t=$t 时最亮圆点索引应为 $expectedPeakIdx", expectedPeakIdx, maxIdx)
            assertEquals(1.00f, alphas[expectedPeakIdx], 0.02f)
            assertTrue(alphas.all { it in 0.20f..1.00f })
        }

        // 全周期任意细分采样均落在官方透明度区间 [0.20, 1.00]
        for (step in 0..100) {
            val alphas = computeAgentDotAlphas(step / 100f)
            assertTrue(alphas.all { it in 0.20f..1.00f })
        }
    }

    @Test
    fun 版本号格式包含语义化版本与CommitHash() {
        val display = BuildConfig.VERSION_DISPLAY
        val pattern = Regex("^v\\d+\\.\\d+\\.\\d+ \\(build ([0-9a-fA-F]{7,12}|local)\\)$")
        assertTrue("版本号格式异常：$display", pattern.matches(display))
        assertEquals("v${BuildConfig.BASE_VERSION_NAME} (build ${BuildConfig.GIT_COMMIT_HASH})", display)
    }

    @Test
    fun 液态玻璃分段与开关触控坐标归一化校验() {
        assertEquals(0, computeSegmentIndexFromX(-20f, 300f, 3, isLtr = true))
        assertEquals(0, computeSegmentIndexFromX(50f, 300f, 3, isLtr = true))
        assertEquals(1, computeSegmentIndexFromX(150f, 300f, 3, isLtr = true))
        assertEquals(2, computeSegmentIndexFromX(250f, 300f, 3, isLtr = true))
        assertEquals(2, computeSegmentIndexFromX(400f, 300f, 3, isLtr = true))
        assertEquals(2, computeSegmentIndexFromX(40f, 300f, 3, isLtr = false))
        assertEquals(0, computeSegmentIndexFromX(280f, 300f, 3, isLtr = false))

        assertEquals(0f, computeSwitchFractionFromX(0f, 100f, 40f, isLtr = true), 0.001f)
        assertEquals(0.5f, computeSwitchFractionFromX(50f, 100f, 40f, isLtr = true), 0.001f)
        assertEquals(1f, computeSwitchFractionFromX(80f, 100f, 40f, isLtr = true), 0.001f)
        assertEquals(1f, computeSwitchFractionFromX(200f, 100f, 40f, isLtr = true), 0.001f)
        assertEquals(1f, computeSwitchFractionFromX(0f, 100f, 40f, isLtr = false), 0.001f)

        // 连续滑块坐标计算校验（LTR / RTL / 边界 clamp / 单项退化）
        assertEquals(0f, computeSegmentContinuousFromX(-10f, 300f, 3, isLtr = true), 0.001f)
        assertEquals(0f, computeSegmentContinuousFromX(50f, 300f, 3, isLtr = true), 0.001f)
        assertEquals(1f, computeSegmentContinuousFromX(150f, 300f, 3, isLtr = true), 0.001f)
        assertEquals(1.5f, computeSegmentContinuousFromX(200f, 300f, 3, isLtr = true), 0.001f)
        assertEquals(2f, computeSegmentContinuousFromX(250f, 300f, 3, isLtr = true), 0.001f)
        assertEquals(2f, computeSegmentContinuousFromX(380f, 300f, 3, isLtr = true), 0.001f)
        assertEquals(2f, computeSegmentContinuousFromX(50f, 300f, 3, isLtr = false), 0.001f)
        assertEquals(0f, computeSegmentContinuousFromX(150f, 300f, 1, isLtr = true), 0.001f)
        assertEquals(0f, computeSegmentContinuousFromX(150f, 0f, 3, isLtr = true), 0.001f)
    }
}
