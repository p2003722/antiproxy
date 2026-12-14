package top.pengyg.antiproxy

import org.json.JSONArray
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import top.pengyg.antiproxy.protocol.AgentCodec
import top.pengyg.antiproxy.protocol.AskQuestionAnswer
import top.pengyg.antiproxy.protocol.AskQuestionEntryInfo
import top.pengyg.antiproxy.protocol.AskQuestionOptionItem
import top.pengyg.antiproxy.protocol.BoqStreamJsonParser
import top.pengyg.antiproxy.protocol.BoqStreamStatus
import top.pengyg.antiproxy.protocol.CONNECT_FLAG_DATA
import top.pengyg.antiproxy.protocol.CONNECT_FLAG_END_STREAM
import top.pengyg.antiproxy.protocol.CascadeRunStatus
import top.pengyg.antiproxy.protocol.ChecklistStatus
import top.pengyg.antiproxy.protocol.ConnectFrameDecoder
import top.pengyg.antiproxy.protocol.ContextWindowSpec
import top.pengyg.antiproxy.protocol.ConversationStore
import top.pengyg.antiproxy.protocol.CortexStepStatus
import top.pengyg.antiproxy.protocol.InteractionKind
import top.pengyg.antiproxy.protocol.ModelChildLayout
import top.pengyg.antiproxy.protocol.ModelMenuNode
import top.pengyg.antiproxy.protocol.ModelSelection
import top.pengyg.antiproxy.protocol.ModelSortGroup
import top.pengyg.antiproxy.protocol.ModelSortSection
import top.pengyg.antiproxy.protocol.ModelVariantGroup
import top.pengyg.antiproxy.protocol.PendingInteractionInfo
import top.pengyg.antiproxy.protocol.PermissionGrantsInfo
import top.pengyg.antiproxy.protocol.ProtoReader
import top.pengyg.antiproxy.protocol.ProtoWriter
import top.pengyg.antiproxy.protocol.ProxyCommandDecoded
import top.pengyg.antiproxy.protocol.RPC_GET_STATUS
import top.pengyg.antiproxy.protocol.RemoteFileContentKind
import top.pengyg.antiproxy.protocol.RemoteFileType
import top.pengyg.antiproxy.protocol.RemoteModelOption
import top.pengyg.antiproxy.protocol.SiteRuleMode
import top.pengyg.antiproxy.protocol.StepVisualKind
import top.pengyg.antiproxy.protocol.TaskBoundaryMode
import top.pengyg.antiproxy.protocol.ThinkingLevelOption
import top.pengyg.antiproxy.protocol.UploadedMediaRef
import top.pengyg.antiproxy.protocol.Utf8StreamDecoder
import top.pengyg.antiproxy.protocol.WIRE_FIXED32
import top.pengyg.antiproxy.protocol.WIRE_FIXED64
import top.pengyg.antiproxy.protocol.WIRE_LENGTH_DELIMITED
import top.pengyg.antiproxy.protocol.WIRE_VARINT
import top.pengyg.antiproxy.protocol.applyBrowserSiteRule
import top.pengyg.antiproxy.protocol.base64Decode
import top.pengyg.antiproxy.protocol.base64Encode
import top.pengyg.antiproxy.protocol.buildFallbackFileUriVariants
import top.pengyg.antiproxy.protocol.buildGoogleFirstPartyAuthHeader
import top.pengyg.antiproxy.protocol.buildListInstancesBody
import top.pengyg.antiproxy.protocol.buildProxyCommandBody
import top.pengyg.antiproxy.protocol.classifyRemoteFileContent
import top.pengyg.antiproxy.protocol.encodeConnectFrame
import top.pengyg.antiproxy.protocol.extractBrowserSiteRules
import top.pengyg.antiproxy.protocol.extractCookieValue
import top.pengyg.antiproxy.protocol.inferCodeLanguageFromFileName
import top.pengyg.antiproxy.protocol.parseConnectEndError
import top.pengyg.antiproxy.protocol.parseFileLink
import top.pengyg.antiproxy.protocol.parseListInstancesResponse
import top.pengyg.antiproxy.protocol.parseProxyCommandResponse
import top.pengyg.antiproxy.protocol.patchProtoFields
import top.pengyg.antiproxy.protocol.sha1Hex
import top.pengyg.antiproxy.protocol.utf8Decode
import top.pengyg.antiproxy.protocol.utf8Encode
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder

class RemoteProtocolTest {

    private fun concatByteArrays(vararg parts: ByteArray): ByteArray {
        val bos = ByteArrayOutputStream()
        for (p in parts) {
            bos.write(p)
        }
        return bos.toByteArray()
    }

    private fun encodeVarintRaw(value: Long): ByteArray {
        val bos = ByteArrayOutputStream()
        var v = value
        while (true) {
            if ((v and 0x7FL.inv()) == 0L) {
                bos.write(v.toInt())
                return bos.toByteArray()
            } else {
                bos.write((v.toInt() and 0x7F) or 0x80)
                v = v ushr 7
            }
        }
    }

    private fun makeFieldTag(fieldNumber: Int, wireType: Int): ByteArray =
        encodeVarintRaw(((fieldNumber.toLong() shl 3) or wireType.toLong()))

    private fun makeFloat32Field(fieldNumber: Int, value: Float): ByteArray {
        val bb = ByteBuffer.allocate(4).order(ByteOrder.LITTLE_ENDIAN).putFloat(value)
        return concatByteArrays(makeFieldTag(fieldNumber, WIRE_FIXED32), bb.array())
    }

    private fun makeFloat64Field(fieldNumber: Int, value: Double): ByteArray {
        val bb = ByteBuffer.allocate(8).order(ByteOrder.LITTLE_ENDIAN).putDouble(value)
        return concatByteArrays(makeFieldTag(fieldNumber, WIRE_FIXED64), bb.array())
    }

    private fun makeTimestampBytes(seconds: Long): ByteArray {
        val w = ProtoWriter()
        w.writeVarint(1, seconds, writeIfZero = true)
        return w.toBytes()
    }

    private fun makeDurationBytes(seconds: Long): ByteArray {
        val w = ProtoWriter()
        w.writeVarint(1, seconds, writeIfZero = true)
        return w.toBytes()
    }

    @Test
    fun protoWire_全类型编解码与多字节字符() {
        // 1. UTF-8 中文与 4 字节 Emoji / 组合 Emoji 无损往返
        val sampleText = "你好Antigravity🚀测试👨‍👩‍👧!"
        val utf8Bytes = utf8Encode(sampleText)
        assertEquals(sampleText, utf8Decode(utf8Bytes))

        // 2. Base64 余数为 0/1/2 的情况校验
        val rawA = byteArrayOf(0, -1, 65, 66)
        val decodedA = base64Decode(base64Encode(rawA))
        assertEquals(4, decodedA.size)
        assertEquals(0, decodedA[0].toInt() and 0xFF)
        assertEquals(255, decodedA[1].toInt() and 0xFF)
        assertEquals(65, decodedA[2].toInt() and 0xFF)
        assertEquals(66, decodedA[3].toInt() and 0xFF)
        assertEquals(sampleText, utf8Decode(base64Decode(base64Encode(utf8Bytes))))

        // 3. ProtoWriter + ProtoReader 各类标量、负 varint、packed varint、fixed32/64 与 skipField
        val w = ProtoWriter()
        w.writeInt32(1, 42)
        w.writeInt32(2, -80)
        w.writeBool(3, true)
        w.writeBool(4, false, writeIfFalse = true)
        w.writeString(9, "tail-ok")

        val packedPayload = concatByteArrays(
            encodeVarintRaw(0),
            encodeVarintRaw(3),
            encodeVarintRaw(128),
            encodeVarintRaw(999)
        )
        val extraFields = concatByteArrays(
            makeFieldTag(5, WIRE_LENGTH_DELIMITED),
            encodeVarintRaw(packedPayload.size.toLong()),
            packedPayload,
            makeFieldTag(5, WIRE_VARINT),
            encodeVarintRaw(5),
            makeFloat32Field(6, 0.75f),
            makeFloat64Field(7, 123.5),
            makeFieldTag(88, WIRE_LENGTH_DELIMITED),
            encodeVarintRaw(3),
            byteArrayOf(1, 2, 3)
        )

        val combined = concatByteArrays(w.toBytes(), extraFields)
        val r = ProtoReader(combined)

        var f1 = 0
        var f2 = 0
        var f3 = false
        var f4Seen = false
        var f4Val = true
        val f5 = mutableListOf<Int>()
        var f6 = 0f
        var f7 = 0.0
        var f9 = ""

        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> f1 = r.readInt32()
                2 -> f2 = r.readInt32()
                3 -> f3 = r.readBool()
                4 -> {
                    f4Seen = true
                    f4Val = r.readBool()
                }
                5 -> r.readPackedVarints(tag.wireType, f5)
                6 -> f6 = r.readFloat()
                7 -> f7 = r.readDouble()
                9 -> f9 = r.readString()
                else -> r.skipField(tag.wireType)
            }
        }

        assertEquals(42, f1)
        assertEquals(-80, f2)
        assertTrue(f3)
        assertTrue(f4Seen)
        assertFalse(f4Val)
        assertEquals(5, f5.size)
        assertEquals(0, f5[0])
        assertEquals(128, f5[2])
        assertEquals(999, f5[3])
        assertEquals(5, f5[4])
        assertTrue(kotlin.math.abs(f6 - 0.75f) < 1e-6f)
        assertTrue(kotlin.math.abs(f7 - 123.5) < 1e-9)
        assertEquals("tail-ok", f9)
    }

    @Test
    fun boqCodec_ListInstances与ProxyCommand编解码() {
        assertEquals("[]", buildListInstancesBody())

        val rawListResp =
            ")]}'\n" +
                "[[[\"uuid-alpha-1\",[\"Mac Studio M4\",\"2.40.1\",true,false],1,[1760000100,0]]," +
                "[\"uuid-beta-2\",[\"\",\"\",false,true],2,[\"1760000200\"]]]]"
        val instances = parseListInstancesResponse(rawListResp)
        assertEquals(2, instances.size)
        assertEquals("uuid-alpha-1", instances[0].uuid)
        assertEquals("Mac Studio M4", instances[0].name)
        assertEquals("2.40.1", instances[0].version)
        assertTrue(instances[0].supportsChunking)
        assertFalse(instances[0].webrtcMeshReady)
        assertEquals(1, instances[0].status)
        assertEquals(1760000100L, instances[0].lastUpdatedSec)

        assertEquals("主机-uuid-b", instances[1].name)
        assertTrue(instances[1].webrtcMeshReady)
        assertEquals(2, instances[1].status)
        assertEquals(1760000200L, instances[1].lastUpdatedSec)

        val streamReqBody = buildProxyCommandBody(
            "uuid-alpha-1",
            RPC_GET_STATUS,
            byteArrayOf(1, 2, 3),
            isStreaming = true,
            userAgent = "AntigravityAndroidTest/1.0"
        )
        val parsedStreamReq = JSONArray(streamReqBody)
        assertEquals(4, parsedStreamReq.length())
        assertEquals("uuid-alpha-1", parsedStreamReq.getString(0))
        assertEquals(RPC_GET_STATUS, parsedStreamReq.getString(1))
        assertEquals("AQID", parsedStreamReq.getString(2))
        val streamHeaders = parsedStreamReq.getJSONArray(3)
        assertEquals(2, streamHeaders.length())
        assertEquals("x-is-streaming", streamHeaders.getJSONArray(0).getString(0))
        assertEquals("true", streamHeaders.getJSONArray(0).getString(1))
        assertEquals("x-jetski-remote-control-user-agent", streamHeaders.getJSONArray(1).getString(0))

        val unaryReqBody = buildProxyCommandBody(
            "uuid-alpha-1",
            RPC_GET_STATUS,
            byteArrayOf(1, 2, 3),
            isStreaming = false,
            userAgent = "AntigravityAndroidTest/1.0"
        )
        val unaryHeaders = JSONArray(unaryReqBody).getJSONArray(3)
        assertEquals(3, unaryHeaders.length())
        assertEquals("content-type", unaryHeaders.getJSONArray(0).getString(0))
        assertEquals("application/proto", unaryHeaders.getJSONArray(0).getString(1))
        assertEquals("x-is-streaming", unaryHeaders.getJSONArray(1).getString(0))
        assertEquals("false", unaryHeaders.getJSONArray(1).getString(1))

        val unaryResp = ")]}'\n[\"AQID\",[[\"x-server\",\"boq-relay\"]]]"
        val decodedUnary = parseProxyCommandResponse(unaryResp)
        assertEquals(3, decodedUnary.payload.size)
        assertEquals(1, decodedUnary.payload[0].toInt() and 0xFF)
        assertEquals(3, decodedUnary.payload[2].toInt() and 0xFF)
        assertEquals(1, decodedUnary.headers.size)
        assertEquals("x-server", decodedUnary.headers[0].key)
        assertEquals("boq-relay", decodedUnary.headers[0].value)
    }

    @Test
    fun connectFrameDecoder_半包粘包与EndStream错误解析() {
        val frame1 = encodeConnectFrame(utf8Encode("hello-connect"), CONNECT_FLAG_DATA)
        val endJson = "{\"error\":{\"code\":\"permission_denied\",\"message\":\"需要重新登录\"}}"
        val frame2 = encodeConnectFrame(utf8Encode(endJson), CONNECT_FLAG_END_STREAM)
        val joined = concatByteArrays(frame1, frame2)

        val decoder = ConnectFrameDecoder()
        assertEquals(0, decoder.push(joined.copyOfRange(0, 3)).size)
        assertEquals(0, decoder.push(joined.copyOfRange(3, 7)).size)

        val finalSplit = decoder.push(joined.copyOfRange(7, joined.size))
        assertEquals(2, finalSplit.size)
        assertEquals(CONNECT_FLAG_DATA, finalSplit[0].flags)
        assertEquals("hello-connect", utf8Decode(finalSplit[0].payload))

        assertEquals(CONNECT_FLAG_END_STREAM, finalSplit[1].flags)
        assertEquals("permission_denied: 需要重新登录", parseConnectEndError(finalSplit[1].payload))
        assertNull(parseConnectEndError(utf8Encode("{}")))
    }

    @Test
    fun boqStreamJsonParser_防XSSI前缀_UTF8跨块与渐进状态流() {
        val emojiBytes = utf8Encode("前端🚀结束")
        val utf8Stream = Utf8StreamDecoder()
        val assembled = StringBuilder()
        assembled.append(utf8Stream.push(emojiBytes.copyOfRange(0, 8)))
        assembled.append(utf8Stream.push(emojiBytes.copyOfRange(8, emojiBytes.size)))
        assembled.append(utf8Stream.flush())
        assertEquals("前端🚀结束", assembled.toString())

        val frames = mutableListOf<ProxyCommandDecoded>()
        val statuses = mutableListOf<BoqStreamStatus>()
        val parser = BoqStreamJsonParser(
            onFrame = { frames.add(it) },
            onStatus = { statuses.add(it) }
        )

        val payload1B64 = base64Encode(utf8Encode("第一帧内容🚀"))
        val payload2B64 = base64Encode(utf8Encode("第二帧内容"))
        val fullStream =
            ")]}'\n[[" +
                "[\"$payload1B64\",[[\"x-step\",\"1\"],[\"x-note\",\"quoted\\\"text\"]]], " +
                "[\"$payload2B64\",[]]" +
                "],[0,\"\",[]]]"

        val streamBytes = utf8Encode(fullStream)
        val firstFrameEndApprox = fullStream.indexOf("]]]") + 2
        var checkedMidway = false
        var off = 0
        while (off < streamBytes.size) {
            val end = minOf(off + 5, streamBytes.size)
            parser.pushBytes(streamBytes.copyOfRange(off, end))
            if (!checkedMidway && off > firstFrameEndApprox && off < streamBytes.size - 10) {
                assertTrue(frames.isNotEmpty())
                checkedMidway = true
            }
            off += 5
        }
        parser.finish()

        assertEquals(2, frames.size)
        assertEquals("第一帧内容🚀", utf8Decode(frames[0].payload))
        assertEquals(2, frames[0].headers.size)
        assertEquals("quoted\"text", frames[0].headers[1].value)
        assertEquals("第二帧内容", utf8Decode(frames[1].payload))
        assertEquals(1, statuses.size)
        assertEquals(0, statuses[0].code)

        val errStatuses = mutableListOf<BoqStreamStatus>()
        val errParser = BoqStreamJsonParser(
            onFrame = {},
            onStatus = { errStatuses.add(it) }
        )
        errParser.pushText(")]}'\n[[[13,\"internal error\",[]]],[13,\"internal error\",[]]]")
        errParser.finish()
        assertEquals(2, errStatuses.size)
        assertEquals(13, errStatuses[0].code)
        assertEquals("internal error", errStatuses[0].message)
    }

    @Test
    fun agentCodec_GetUserStatus模型与配额解码() {
        val moa1 = ProtoWriter().apply { writeInt32(1, 101) }
        val model1 = ProtoWriter().apply {
            writeString(1, "Claude Sonnet 4.6")
            writeMessage(2, moa1.toBytes())
            writeBool(4, false, writeIfFalse = true)
            writeBool(5, true)
            writeBool(11, true)
            writeString(14, "均衡编程模型")
            writeMessage(15, makeFloat32Field(1, 0.75f))
            writeString(21, "claude-sonnet-4-6")
        }

        val moa2 = ProtoWriter().apply { writeInt32(2, 5) }
        val model2 = ProtoWriter().apply {
            writeString(1, "Gemini Flash")
            writeMessage(2, moa2.toBytes())
            writeBool(4, true)
            writeBool(5, false, writeIfFalse = true)
            writeString(21, "gemini-flash")
        }

        val overrideCfg = ProtoWriter().apply {
            writeMessage(1, model1.toBytes())
            writeMessage(1, model2.toBytes())
        }
        val defaultModel = ProtoWriter().apply { writeString(1, "Old Default Model") }
        val defaultCfg = ProtoWriter().apply { writeMessage(1, defaultModel.toBytes()) }

        val userStatus = ProtoWriter().apply {
            writeBool(1, true)
            writeString(3, "测试用户")
            writeString(7, "tester@antigravity.dev")
            writeMessage(33, defaultCfg.toBytes())
            writeMessage(40, overrideCfg.toBytes())
        }
        val resp = ProtoWriter().apply { writeMessage(1, userStatus.toBytes()) }

        val decoded = AgentCodec.decodeGetUserStatusResponse(resp.toBytes())
        assertTrue(decoded.isPro)
        assertEquals("测试用户", decoded.name)
        assertEquals("tester@antigravity.dev", decoded.email)
        assertEquals(2, decoded.models.size)
        assertEquals("Claude Sonnet 4.6", decoded.models[0].label)
        assertEquals("claude-sonnet-4-6", decoded.models[0].modelId)
        assertEquals(101, decoded.models[0].modelEnum)
        assertTrue(decoded.models[0].isRecommended)
        assertTrue(decoded.models[0].supportsImages)
        assertTrue(kotlin.math.abs(decoded.models[0].remainingFraction - 0.75f) < 1e-6f)
        assertEquals(5, decoded.models[1].aliasEnum)
        assertTrue(decoded.models[1].disabled)
        assertFalse(decoded.models[1].supportsImages)
    }

    @Test
    fun jetboxSubscribeToSummaries与ConversationStore排序删除归并() {
        val ws1 = ProtoWriter().apply {
            writeString(1, "file:///workspace/alpha")
            writeString(4, "main")
        }
        val sum1 = ProtoWriter().apply {
            writeString(1, "修复连接模块")
            writeVarint(2, 4)
            writeMessage(3, makeTimestampBytes(1000))
            writeString(4, "traj-1")
            writeInt32(5, CascadeRunStatus.IDLE)
            writeMessage(7, makeTimestampBytes(900))
            writeMessage(8, byteArrayOf(8, 1))
            writeMessage(9, ws1.toBytes())
        }
        val entry1 = ProtoWriter().apply {
            writeString(1, "c1")
            writeMessage(2, sum1.toBytes())
        }

        val sum2 = ProtoWriter().apply {
            writeString(1, "实现原生工作台")
            writeVarint(2, 10)
            writeMessage(3, makeTimestampBytes(2000))
            writeInt32(5, CascadeRunStatus.RUNNING)
            writeBool(30, true)
        }
        val entry2 = ProtoWriter().apply {
            writeString(1, "c2")
            writeMessage(2, sum2.toBytes())
        }

        val batch1Proto = ProtoWriter().apply {
            writeMessage(1, entry1.toBytes())
            writeMessage(1, entry2.toBytes())
        }

        val store = ConversationStore()
        val batch1 = AgentCodec.decodeSubscribeSummariesResponse(batch1Proto.toBytes())
        val sorted1 = store.applySummariesUpdate(batch1.updates, batch1.deletes)

        assertEquals(2, sorted1.size)
        assertEquals("c2", sorted1[0].cascadeId)
        assertTrue(sorted1[0].hasRunningSubagents)
        assertEquals("c1", sorted1[1].cascadeId)
        assertEquals("alpha", sorted1[1].workspaceName)
        assertEquals("main", sorted1[1].branchName)
        assertEquals(1, sorted1[1].waitingCount)

        val sum1Updated = ProtoWriter().apply {
            writeString(1, "修复连接模块（已完成）")
            writeMessage(3, makeTimestampBytes(3000))
            writeInt32(5, CascadeRunStatus.IDLE)
        }
        val entry1Updated = ProtoWriter().apply {
            writeString(1, "c1")
            writeMessage(2, sum1Updated.toBytes())
        }
        val batch2Proto = ProtoWriter().apply {
            writeMessage(1, entry1Updated.toBytes())
            writeString(2, "c2")
        }

        val batch2 = AgentCodec.decodeSubscribeSummariesResponse(batch2Proto.toBytes())
        val sorted2 = store.applySummariesUpdate(batch2.updates, batch2.deletes)

        assertEquals(1, sorted2.size)
        assertEquals("c1", sorted2[0].cascadeId)
        assertEquals(3000L, sorted2[0].lastModifiedSec)
        assertEquals("修复连接模块（已完成）", sorted2[0].summary)
    }

    @Test
    fun streamAgentStateUpdates与ConversationStore稀疏步及待审批归并() {
        val userInput = ProtoWriter().apply {
            writeString(2, "请检查构建")
            writeMessage(5, byteArrayOf(8, 1))
            writeMessage(9, byteArrayOf(8, 1))
        }
        val step0 = ProtoWriter().apply {
            writeInt32(4, CortexStepStatus.DONE)
            writeMessage(19, userInput.toBytes())
        }

        val toolCall = ProtoWriter().apply { writeString(2, "read_file") }
        val planner = ProtoWriter().apply {
            writeString(3, "分析依赖树...")
            writeMessage(7, toolCall.toBytes())
            writeString(8, "已完成依赖分析。")
            writeMessage(11, makeDurationBytes(4))
        }
        val step2 = ProtoWriter().apply {
            writeInt32(4, CortexStepStatus.DONE)
            writeMessage(20, planner.toBytes())
        }

        val runCmd = ProtoWriter().apply { writeString(25, "npm test") }
        val reqCmdInner = ProtoWriter().apply { writeString(1, "npm test") }
        val reqInter3 = ProtoWriter().apply { writeMessage(3, reqCmdInner.toBytes()) }
        val step3 = ProtoWriter().apply {
            writeInt32(4, CortexStepStatus.WAITING)
            writeMessage(28, runCmd.toBytes())
            writeMessage(56, reqInter3.toBytes())
        }

        val permSpec5 = ProtoWriter().apply { writeString(1, "/src/App.kt") }
        val diffStats5 = ProtoWriter().apply {
            writeInt32(1, 18)
            writeInt32(2, 5)
        }
        val codeAct = ProtoWriter().apply {
            writeString(8, "优化主循环")
            writeMessage(25, permSpec5.toBytes())
            writeMessage(28, diffStats5.toBytes())
        }
        val step5 = ProtoWriter().apply {
            writeInt32(4, CortexStepStatus.DONE)
            writeMessage(10, codeAct.toBytes())
        }

        val packedIndices = concatByteArrays(
            encodeVarintRaw(0),
            encodeVarintRaw(2),
            encodeVarintRaw(3),
            encodeVarintRaw(5)
        )
        val pageBounds = ProtoWriter().apply {
            writeInt32(1, 10, writeIfZero = true)
            writeInt32(2, 90, writeIfZero = true)
        }
        val stepsUpdate = ProtoWriter().apply {
            writeMessage(2, step0.toBytes())
            writeMessage(2, step2.toBytes())
            writeMessage(2, step3.toBytes())
            writeMessage(2, step5.toBytes())
            writeVarint(3, 90)
            writeMessage(4, pageBounds.toBytes())
        }
        val packedHeader = concatByteArrays(
            makeFieldTag(1, WIRE_LENGTH_DELIMITED),
            encodeVarintRaw(packedIndices.size.toLong()),
            packedIndices
        )
        val stepsUpdateBytes = concatByteArrays(packedHeader, stepsUpdate.toBytes())

        val fp4 = ProtoWriter().apply {
            writeString(1, "/etc/hosts")
            writeBool(2, false, writeIfFalse = true)
            writeString(3, "读取本地域名映射")
        }
        val reqInter4 = ProtoWriter().apply { writeMessage(19, fp4.toBytes()) }
        val step4 = ProtoWriter().apply {
            writeInt32(4, CortexStepStatus.WAITING)
            writeMessage(56, reqInter4.toBytes())
        }
        val waitingEntry4 = ProtoWriter().apply {
            writeMessage(1, step4.toBytes())
            writeVarint(2, 4)
        }

        val trajUpdate = ProtoWriter().apply {
            writeMessage(1, stepsUpdateBytes)
            writeMessage(9, waitingEntry4.toBytes())
        }
        val stateUpdate = ProtoWriter().apply {
            writeString(1, "cid-1")
            writeString(2, "traj-9")
            writeInt32(3, CascadeRunStatus.RUNNING)
            writeMessage(7, trajUpdate.toBytes())
        }
        val streamResp = ProtoWriter().apply { writeMessage(1, stateUpdate.toBytes()) }

        val decodedUpdate = AgentCodec.decodeStreamAgentStateResponse(streamResp.toBytes())
        assertNotNull(decodedUpdate)
        decodedUpdate!!

        val store = ConversationStore()
        store.resetActiveSession("cid-1")
        store.applyAgentStateUpdate(decodedUpdate)

        assertEquals("traj-9", store.trajectoryId)
        assertEquals(CascadeRunStatus.RUNNING, store.runStatus)
        assertEquals(90, store.totalLength)
        assertEquals(10, store.pageStart)
        assertEquals(90, store.pageEnd)

        val ordered = store.getOrderedSteps()
        assertEquals(5, ordered.size)
        assertEquals(0, ordered[0].stepIndex)
        assertEquals(2, ordered[1].stepIndex)
        assertEquals(3, ordered[2].stepIndex)
        assertEquals(4, ordered[3].stepIndex)
        assertEquals(5, ordered[4].stepIndex)

        assertEquals("请检查构建", ordered[0].userText)
        assertEquals(2, ordered[0].attachmentCount)
        assertEquals("分析依赖树...", ordered[1].thinkingText)
        assertEquals("已完成依赖分析。", ordered[1].responseText)
        assertEquals(4, ordered[1].thinkingDurationSec)
        assertEquals(listOf("read_file"), ordered[1].toolCallNames)
        assertEquals("优化主循环", ordered[4].editInstruction)
        assertEquals("/src/App.kt", ordered[4].editTargetUri)
        assertEquals(18, ordered[4].editAdditions)
        assertEquals(5, ordered[4].editDeletions)

        val waiting = store.getWaitingInteractions()
        assertEquals(2, waiting.size)
        assertEquals(InteractionKind.RUN_COMMAND, waiting[0].kind)
        assertEquals(3, waiting[0].stepIndex)
        assertEquals("npm test", waiting[0].proposedCommand)
        assertEquals(InteractionKind.FILE_PERMISSION, waiting[1].kind)
        assertEquals(4, waiting[1].stepIndex)
        assertEquals("/etc/hosts", waiting[1].targetPath)

        // 校验非活跃会话增量包被正确忽略
        val otherStateUpdate = ProtoWriter().apply {
            writeString(1, "cid-other")
            writeString(2, "traj-wrong")
        }
        val otherResp = ProtoWriter().apply { writeMessage(1, otherStateUpdate.toBytes()) }
        AgentCodec.decodeStreamAgentStateResponse(otherResp.toBytes())?.let {
            store.applyAgentStateUpdate(it)
        }
        assertEquals("traj-9", store.trajectoryId)
    }

    @Test
    fun sendUserCascadeMessage与SaveMediaAsArtifact编解码() {
        val saveReqBytes = AgentCodec.encodeSaveMediaAsArtifactRequest(
            "image/png",
            byteArrayOf(137.toByte(), 80, 78, 71),
            "shot.png"
        )
        val saveReqReader = ProtoReader(saveReqBytes)
        var mime = ""
        var inlineLen = 0
        var dispName = ""
        while (saveReqReader.hasMore()) {
            val tag = saveReqReader.readTag() ?: break
            if (tag.fieldNumber == 1) {
                val mediaR = saveReqReader.readSubReader()
                while (mediaR.hasMore()) {
                    val mt = mediaR.readTag() ?: break
                    when (mt.fieldNumber) {
                        1 -> mime = mediaR.readString()
                        2 -> inlineLen = mediaR.readBytes().size
                        9 -> dispName = mediaR.readString()
                        else -> mediaR.skipField(mt.wireType)
                    }
                }
            } else {
                saveReqReader.skipField(tag.wireType)
            }
        }
        assertEquals("image/png", mime)
        assertEquals(4, inlineLen)
        assertEquals("shot.png", dispName)

        val saveResp = ProtoWriter().apply { writeString(1, "artifact://media/123") }
        assertEquals("artifact://media/123", AgentCodec.decodeSaveMediaAsArtifactResponse(saveResp.toBytes()))

        val modelOpt = RemoteModelOption(
            label = "Claude Sonnet 4.6",
            modelId = "claude-sonnet-4-6",
            modelEnum = 101,
            aliasEnum = 0,
            disabled = false,
            isRecommended = true,
            supportsImages = true,
            remainingFraction = 1f,
            description = ""
        )
        val mediaRefs = listOf(
            UploadedMediaRef(uri = "artifact://media/123", mimeType = "image/png", displayName = "shot.png")
        )
        val sendReqBytes = AgentCodec.encodeSendUserMessageRequest(
            "cid-1",
            "帮我看这张截图",
            modelOpt,
            mediaRefs,
            "client-msg-99"
        )
        val sendReader = ProtoReader(sendReqBytes)
        var cascadeId = ""
        var msgText = ""
        var clientMsgId = ""
        var foundModelEnum = 0
        var foundModelId = ""
        var foundMediaUri = ""

        while (sendReader.hasMore()) {
            val tag = sendReader.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> cascadeId = sendReader.readString()
                2 -> {
                    val itemR = sendReader.readSubReader()
                    val itTag = itemR.readTag()
                    if (itTag != null && itTag.fieldNumber == 1) {
                        msgText = itemR.readString()
                    }
                }
                5 -> {
                    val cfgR = sendReader.readSubReader()
                    while (cfgR.hasMore()) {
                        val ct = cfgR.readTag() ?: break
                        if (ct.fieldNumber == 1) {
                            val planR = cfgR.readSubReader()
                            while (planR.hasMore()) {
                                val pt = planR.readTag() ?: break
                                when (pt.fieldNumber) {
                                    1 -> foundModelEnum = planR.readInt32()
                                    28 -> foundModelId = planR.readString()
                                    else -> planR.skipField(pt.wireType)
                                }
                            }
                        } else {
                            cfgR.skipField(ct.wireType)
                        }
                    }
                }
                14 -> {
                    val mr = sendReader.readSubReader()
                    while (mr.hasMore()) {
                        val mrt = mr.readTag() ?: break
                        if (mrt.fieldNumber == 5) {
                            foundMediaUri = mr.readString()
                        } else {
                            mr.skipField(mrt.wireType)
                        }
                    }
                }
                29 -> clientMsgId = sendReader.readString()
                else -> sendReader.skipField(tag.wireType)
            }
        }

        assertEquals("cid-1", cascadeId)
        assertEquals("帮我看这张截图", msgText)
        assertEquals(101, foundModelEnum)
        assertEquals("claude-sonnet-4-6", foundModelId)
        assertEquals("artifact://media/123", foundMediaUri)
        assertEquals("client-msg-99", clientMsgId)
    }

    @Test
    fun handleCascadeUserInteraction显式false编码与GetTurnDiff编解码() {
        val cmdInteraction = PendingInteractionInfo(
            kind = InteractionKind.RUN_COMMAND,
            stepIndex = 3,
            title = "命令审批",
            detail = "rm -rf temp",
            proposedCommand = "rm -rf temp",
            targetPath = "",
            reason = "",
            actionDescription = ""
        )

        val rejectBytes = AgentCodec.encodeHandleUserInteractionRequest(
            "cid-1",
            "traj-9",
            3,
            cmdInteraction,
            allow = false,
            editedCommand = "echo safe"
        )

        val outerR = ProtoReader(rejectBytes)
        var seenAllowField = false
        var allowVal = true
        var finalCmd = ""
        var parsedStepIdx = -1

        while (outerR.hasMore()) {
            val tag = outerR.readTag() ?: break
            if (tag.fieldNumber == 2) {
                val innerR = outerR.readSubReader()
                while (innerR.hasMore()) {
                    val it = innerR.readTag() ?: break
                    when (it.fieldNumber) {
                        2 -> parsedStepIdx = innerR.readRawVarintInt()
                        5 -> {
                            val subR = innerR.readSubReader()
                            while (subR.hasMore()) {
                                val st = subR.readTag() ?: break
                                when (st.fieldNumber) {
                                    1 -> {
                                        seenAllowField = true
                                        allowVal = subR.readBool()
                                    }
                                    3 -> finalCmd = subR.readString()
                                    else -> subR.skipField(st.wireType)
                                }
                            }
                        }
                        else -> innerR.skipField(it.wireType)
                    }
                }
            } else {
                outerR.skipField(tag.wireType)
            }
        }

        assertEquals(3, parsedStepIdx)
        assertTrue(seenAllowField)
        assertFalse(allowVal)
        assertEquals("echo safe", finalCmd)

        val diffReq = AgentCodec.encodeGetTurnDiffRequest("cid-1", 7)
        val diffReqR = ProtoReader(diffReq)
        var diffCid = ""
        var diffStep = -1
        while (diffReqR.hasMore()) {
            val t = diffReqR.readTag() ?: break
            when (t.fieldNumber) {
                1 -> diffCid = diffReqR.readString()
                2 -> diffStep = diffReqR.readRawVarintInt()
                else -> diffReqR.skipField(t.wireType)
            }
        }
        assertEquals("cid-1", diffCid)
        assertEquals(7, diffStep)

        val fileDiffData = ProtoWriter().apply {
            writeInt32(1, 12)
            writeInt32(2, 3)
            writeString(3, "old line\nkeep")
            writeString(4, "new line\nkeep\nadded")
            writeBool(5, false, writeIfFalse = true)
        }
        val fileEntry = ProtoWriter().apply {
            writeString(1, "file:///repo/app/MainActivity.kt")
            writeMessage(2, fileDiffData.toBytes())
        }
        val diffResp = ProtoWriter().apply {
            writeMessage(1, fileEntry.toBytes())
            writeInt32(2, 12)
            writeInt32(3, 3)
        }

        val decodedDiff = AgentCodec.decodeGetTurnDiffResponse(diffResp.toBytes(), 7)
        assertEquals(7, decodedDiff.stepIndex)
        assertEquals(12, decodedDiff.totalAdditions)
        assertEquals(3, decodedDiff.totalDeletions)
        assertEquals(1, decodedDiff.files.size)
        assertEquals("MainActivity.kt", decodedDiff.files[0].displayPath)
        assertEquals("old line\nkeep", decodedDiff.files[0].originalContents)
        assertEquals("new line\nkeep\nadded", decodedDiff.files[0].modifiedContents)
    }

    @Test
    fun boqCodec_SHA1与SAPISIDHASH第一方鉴权头生成() {
        assertEquals("da39a3ee5e6b4b0d3255bfef95601890afd80709", sha1Hex(""))
        assertEquals("a9993e364706816aba3e25717850c26c9cd0d89d", sha1Hex("abc"))
        assertEquals(
            "84983e441c3bd26ebaae4aa1f95129e5e54670f1",
            sha1Hex("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq")
        )

        val rawCookie = "SID=sid0; SAPISID=s0/val=; __Secure-1PAPISID=s1/val; __Secure-3PAPISID=s3/val"
        assertEquals("s0/val=", extractCookieValue(rawCookie, "SAPISID"))
        assertEquals("", extractCookieValue(rawCookie, "NOT_EXIST"))

        val ts = 1700000000L
        val cleanOrigin = "https://antigravity.google.com"
        val expected =
            "SAPISIDHASH ${ts}_${sha1Hex("$ts s0/val= $cleanOrigin")} " +
                "SAPISID1PHASH ${ts}_${sha1Hex("$ts s1/val $cleanOrigin")} " +
                "SAPISID3PHASH ${ts}_${sha1Hex("$ts s3/val $cleanOrigin")}"

        assertEquals(expected, buildGoogleFirstPartyAuthHeader(rawCookie, "https://antigravity.google.com/", ts))
        assertEquals("", buildGoogleFirstPartyAuthHeader("SID=only_sid", cleanOrigin, ts))
    }

    @Test
    fun streamAgentStateUpdatesRequest切片编码与NotifyUser步骤解码() {
        // 1. 正区间 (20, 100) 应编码 field 3 = Slice(20, 100)，并强制附带 field 5/6 = Slice(0, 0)
        val reqWithBounds = AgentCodec.encodeStreamAgentStateRequest("cid-pos", "sub-1", 20, 100)
        val r1 = ProtoReader(reqWithBounds)
        var cid1 = ""
        var sub1 = ""
        var seenF3 = false
        var f3Start = -1
        var f3End = -1
        var verbosity1 = 0
        var seenF5 = false
        var f5Start = -1
        var f5End = -1
        var seenF6 = false
        var f6Start = -1
        var f6End = -1

        while (r1.hasMore()) {
            val tag = r1.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> cid1 = r1.readString()
                2 -> sub1 = r1.readString()
                3 -> {
                    seenF3 = true
                    val sr = r1.readSubReader()
                    while (sr.hasMore()) {
                        val st = sr.readTag() ?: break
                        when (st.fieldNumber) {
                            1 -> f3Start = sr.readInt32()
                            2 -> f3End = sr.readInt32()
                            else -> sr.skipField(st.wireType)
                        }
                    }
                }
                4 -> verbosity1 = r1.readInt32()
                5 -> {
                    seenF5 = true
                    val sr = r1.readSubReader()
                    while (sr.hasMore()) {
                        val st = sr.readTag() ?: break
                        when (st.fieldNumber) {
                            1 -> f5Start = sr.readInt32()
                            2 -> f5End = sr.readInt32()
                            else -> sr.skipField(st.wireType)
                        }
                    }
                }
                6 -> {
                    seenF6 = true
                    val sr = r1.readSubReader()
                    while (sr.hasMore()) {
                        val st = sr.readTag() ?: break
                        when (st.fieldNumber) {
                            1 -> f6Start = sr.readInt32()
                            2 -> f6End = sr.readInt32()
                            else -> sr.skipField(st.wireType)
                        }
                    }
                }
                else -> r1.skipField(tag.wireType)
            }
        }

        assertEquals("cid-pos", cid1)
        assertEquals("sub-1", sub1)
        assertTrue(seenF3)
        assertEquals(20, f3Start)
        assertEquals(100, f3End)
        assertEquals(2, verbosity1)
        assertTrue(seenF5)
        assertEquals(0, f5Start)
        assertEquals(0, f5End)
        assertTrue(seenF6)
        assertEquals(0, f6Start)
        assertEquals(0, f6End)

        // 2. 未知或零区间 (0, 0) 应省略 field 3，但仍保留 field 5/6 = Slice(0, 0)
        val reqNoBounds = AgentCodec.encodeStreamAgentStateRequest("cid-zero", "sub-2", 0, 0)
        val r2 = ProtoReader(reqNoBounds)
        var seenF3Empty = false
        var seenF5Empty = false
        var seenF6Empty = false
        while (r2.hasMore()) {
            val tag = r2.readTag() ?: break
            when (tag.fieldNumber) {
                3 -> seenF3Empty = true
                5 -> seenF5Empty = true
                6 -> seenF6Empty = true
            }
            r2.skipField(tag.wireType)
        }
        assertFalse(seenF3Empty)
        assertTrue(seenF5Empty)
        assertTrue(seenF6Empty)

        // 3. CortexStepNotifyUser 同时含 review_absolute_uris (1) 与 notification_content (2)
        val notifyInner = ProtoWriter().apply {
            writeString(1, "/Users/dev/project/app/MainActivity.kt")
            writeString(2, "已完成协议栈修复，全部单元测试均已通过。")
            writeBool(3, false, writeIfFalse = true)
        }
        val stepWriter = ProtoWriter().apply {
            writeInt32(4, CortexStepStatus.DONE)
            writeMessage(94, notifyInner.toBytes())
        }

        val decodedNotifyStep = AgentCodec.decodeStep(ProtoReader(stepWriter.toBytes()), 9)
        assertEquals(9, decodedNotifyStep.stepIndex)
        assertEquals(StepVisualKind.PLANNER_RESPONSE, decodedNotifyStep.kind)
        assertEquals("已完成协议栈修复，全部单元测试均已通过。", decodedNotifyStep.responseText)
    }

    @Test
    fun getUserStatus二级模型分组与家族聚合() {
        val mNeonLow = ProtoWriter().apply {
            writeString(1, "Neon (Low)")
            writeMessage(2, ProtoWriter().apply { writeInt32(1, 201) }.toBytes())
            writeString(21, "neon-low")
            writeString(16, "快")
        }
        val mNeonHigh = ProtoWriter().apply {
            writeString(1, "Neon (High)")
            writeMessage(2, ProtoWriter().apply { writeInt32(1, 202) }.toBytes())
            writeBool(11, true)
            writeString(21, "neon-high")
            writeString(16, "推荐")
        }
        val mClaude = ProtoWriter().apply {
            writeString(1, "Claude Sonnet 4.6")
            writeMessage(2, ProtoWriter().apply { writeInt32(1, 203) }.toBytes())
            writeString(21, "claude-sonnet-4-6")
        }

        val grp1 = ProtoWriter().apply {
            writeString(1, "核心编程模型")
            writeString(2, "Neon (Low)")
            writeString(2, "Neon (High)")
            writeString(2, "Claude Sonnet 4.6")
        }
        val sort1 = ProtoWriter().apply {
            writeString(1, "默认排序")
            writeMessage(2, grp1.toBytes())
        }

        val lvlLow = ProtoWriter().apply {
            writeString(1, "low")
            writeString(2, "Low")
        }
        val lvlHigh = ProtoWriter().apply {
            writeString(1, "high")
            writeString(2, "High")
        }
        val variantList = ProtoWriter().apply {
            writeString(1, "Neon")
            writeMessage(2, lvlLow.toBytes())
            writeMessage(2, lvlHigh.toBytes())
            writeString(3, "high")
        }
        val groupedEntry = ProtoWriter().apply {
            writeString(1, "neon")
            writeMessage(2, variantList.toBytes())
        }

        val cfgData = ProtoWriter().apply {
            writeMessage(1, mNeonLow.toBytes())
            writeMessage(1, mNeonHigh.toBytes())
            writeMessage(1, mClaude.toBytes())
            writeMessage(2, sort1.toBytes())
            writeMessage(7, groupedEntry.toBytes())
        }
        val userStatus = ProtoWriter().apply { writeMessage(40, cfgData.toBytes()) }
        val resp = ProtoWriter().apply { writeMessage(1, userStatus.toBytes()) }

        val decoded = AgentCodec.decodeGetUserStatusResponse(resp.toBytes())
        assertEquals(3, decoded.models.size)
        assertEquals(1, decoded.modelSorts.size)
        assertEquals(1, decoded.groupedModels.size)

        val catalog = AgentCodec.buildModelFamilyCatalog(decoded.models, decoded.modelSorts, decoded.groupedModels)
        assertEquals(2, catalog.size)
        assertEquals("Neon", catalog[0].displayName)
        assertEquals("核心编程模型", catalog[0].groupName)
        assertEquals(2, catalog[0].variants.size)
        assertEquals("Neon (High)", catalog[0].defaultOption.label)
        assertEquals("Low", catalog[0].variants[0].effortLabel)
        assertEquals("High", catalog[0].variants[1].effortLabel)
        assertEquals("Claude Sonnet 4.6", catalog[1].displayName)
        assertEquals(1, catalog[1].variants.size)
    }

    @Test
    fun antigravity进度组件_任务边界_上下文_后台任务与AskQuestion编解码() {
        // 1. update_steps (CortexStepGeneric via StepRenderInfo.markdown)
        val tcSteps = ProtoWriter().apply { writeString(2, "update_steps") }
        val metaSteps = ProtoWriter().apply { writeMessage(4, tcSteps.toBytes()) }
        val renderSteps = ProtoWriter().apply {
            writeString(1, "任务清单")
            writeString(
                2,
                "- [x] 实现协议层\n- [>] 重构界面UI\n- [ ] 编译验证\n- [-] 跳过历史项\n- [!] 记录已知警告"
            )
            writeBool(4, true)
        }
        val genResSteps = ProtoWriter().apply { writeMessage(3, renderSteps.toBytes()) }
        val genSteps = ProtoWriter().apply { writeMessage(2, genResSteps.toBytes()) }
        val stepChecklist = ProtoWriter().apply {
            writeInt32(4, CortexStepStatus.DONE)
            writeMessage(5, metaSteps.toBytes())
            writeMessage(140, genSteps.toBytes())
        }
        val decodedChecklist = AgentCodec.decodeStep(ProtoReader(stepChecklist.toBytes()), 0)
        assertEquals(StepVisualKind.CHECKLIST_UPDATE, decodedChecklist.kind)
        assertEquals(5, decodedChecklist.checklistItems.size)
        assertEquals(ChecklistStatus.DONE, decodedChecklist.checklistItems[0].status)
        assertEquals(ChecklistStatus.IN_PROGRESS, decodedChecklist.checklistItems[1].status)
        assertEquals(ChecklistStatus.PENDING, decodedChecklist.checklistItems[2].status)
        assertEquals(ChecklistStatus.SKIPPED, decodedChecklist.checklistItems[3].status)
        assertEquals(ChecklistStatus.FAILED, decodedChecklist.checklistItems[4].status)

        // 2. update_focus + TaskBoundary + AskQuestion
        val tcFocus = ProtoWriter().apply { writeString(2, "update_focus") }
        val renderFocus = ProtoWriter().apply { writeString(1, "正在构建 CodeBuddy 风格界面") }
        val stepFocus = ProtoWriter().apply {
            writeInt32(4, CortexStepStatus.DONE)
            writeMessage(5, ProtoWriter().apply { writeMessage(4, tcFocus.toBytes()) }.toBytes())
            writeMessage(140, ProtoWriter().apply {
                writeMessage(2, ProtoWriter().apply { writeMessage(3, renderFocus.toBytes()) }.toBytes())
            }.toBytes())
        }
        val decodedFocus = AgentCodec.decodeStep(ProtoReader(stepFocus.toBytes()), 1)
        assertEquals(StepVisualKind.FOCUS_UPDATE, decodedFocus.kind)
        assertEquals("正在构建 CodeBuddy 风格界面", decodedFocus.focusText)

        val tbProto = ProtoWriter().apply {
            writeString(1, "重构原生客户端")
            writeString(2, "完成 UI 对齐")
            writeString(3, "## 摘要\n已接入 Markdown。")
            writeInt32(5, TaskBoundaryMode.EXECUTION)
        }
        val stepTb = ProtoWriter().apply {
            writeInt32(4, CortexStepStatus.DONE)
            writeMessage(93, tbProto.toBytes())
        }
        val decodedTb = AgentCodec.decodeStep(ProtoReader(stepTb.toBytes()), 2)
        assertEquals(StepVisualKind.TASK_BOUNDARY, decodedTb.kind)
        assertEquals("重构原生客户端", decodedTb.taskBoundary?.taskName)
        assertEquals(TaskBoundaryMode.EXECUTION, decodedTb.taskBoundary?.mode)

        // 3. AgentStateUpdate 携带 ContextWindowUsage, ExecutionStatus, BackgroundTasksUpdate, TurnsUpdate
        val ctxUsage = ProtoWriter().apply {
            writeInt32(3, 45000)
            writeInt32(4, 200000)
            writeBool(6, true)
        }
        val execStatus = ProtoWriter().apply {
            writeMessage(2, ProtoWriter().apply {
                writeInt32(1, 2)
                writeInt32(2, 5)
            }.toBytes())
        }
        val bgTask = ProtoWriter().apply {
            writeMessage(1, ProtoWriter().apply {
                writeString(1, "bg-1")
                writeString(2, "run_command")
                writeString(3, "gradlew assembleDebug")
                writeBool(8, false, writeIfFalse = true)
            }.toBytes())
        }
        val turnsUp = ProtoWriter().apply {
            writeVarint(2, 1)
            writeMessage(4, ProtoWriter().apply {
                writeVarint(1, 0, writeIfZero = true)
                writeVarint(2, 12)
            }.toBytes())
        }
        val stateUp = ProtoWriter().apply {
            writeString(1, "cid-x")
            writeMessage(17, ProtoWriter().apply { writeMessage(2, bgTask.toBytes()) }.toBytes())
            writeMessage(25, execStatus.toBytes())
            writeMessage(27, turnsUp.toBytes())
            writeMessage(28, ctxUsage.toBytes())
        }
        val decodedAgent = AgentCodec.decodeStreamAgentStateResponse(
            ProtoWriter().apply { writeMessage(1, stateUp.toBytes()) }.toBytes()
        )!!
        assertEquals(45000, decodedAgent.contextWindowUsage?.estimatedTokensUsed)
        assertEquals(200000, decodedAgent.contextWindowUsage?.maxContextTokens)
        assertTrue(decodedAgent.contextWindowUsage?.estimatedAfterCompaction == true)
        assertEquals(2, decodedAgent.executionStatus?.modelAttempt)
        assertEquals(1, decodedAgent.backgroundTasks?.size)
        assertEquals("gradlew assembleDebug", decodedAgent.backgroundTasks?.first()?.toolSummary)
        assertEquals(12, decodedAgent.turns?.first()?.startStepIndex)

        // 4. AskQuestion 编码回写校验
        val questions = listOf(
            AskQuestionEntryInfo(
                question = "选择执行方案？",
                options = listOf(
                    AskQuestionOptionItem("a", "仅安卓"),
                    AskQuestionOptionItem("b", "双端同步")
                ),
                isMultiSelect = false
            )
        )
        val askBytes = AgentCodec.encodeHandleAskQuestionRequest(
            cascadeId = "cid-x",
            trajectoryId = "traj-1",
            stepIndex = 8,
            questions = questions,
            answers = listOf(AskQuestionAnswer(selectedOptionIds = listOf("a"), writeInResponse = "优先测试")),
            cancelled = false
        )
        val outerR = ProtoReader(askBytes)
        var parsedSel = ""
        var parsedWriteIn = ""
        while (outerR.hasMore()) {
            val tag = outerR.readTag() ?: break
            if (tag.fieldNumber == 2) {
                val innerR = outerR.readSubReader()
                while (innerR.hasMore()) {
                    val it = innerR.readTag() ?: break
                    if (it.fieldNumber == 22) {
                        val askR = innerR.readSubReader()
                        while (askR.hasMore()) {
                            val at = askR.readTag() ?: break
                            if (at.fieldNumber == 1) {
                                val er = askR.readSubReader()
                                while (er.hasMore()) {
                                    val et = er.readTag() ?: break
                                    when (et.fieldNumber) {
                                        4 -> parsedSel = er.readString()
                                        5 -> parsedWriteIn = er.readString()
                                        else -> er.skipField(et.wireType)
                                    }
                                }
                            } else {
                                askR.skipField(at.wireType)
                            }
                        }
                    } else {
                        innerR.skipField(it.wireType)
                    }
                }
            } else {
                outerR.skipField(tag.wireType)
            }
        }
        assertEquals("a", parsedSel)
        assertEquals("优先测试", parsedWriteIn)
    }

    @Test
    fun buildModelMenuTree_合并Orchestrator三级树与上下文窗口多级嵌套() {
        val cwSpecs = listOf(
            ContextWindowSpec(name = "200k", description = "标准上下文", expensive = false),
            ContextWindowSpec(name = "1M", description = "超长上下文", expensive = true)
        )
        val neonLow = RemoteModelOption(
            label = "Gemini 4 Neon (Low)",
            modelId = "gemini-4-neon-low",
            modelEnum = 501,
            aliasEnum = 0,
            disabled = false,
            isRecommended = false,
            supportsImages = true,
            remainingFraction = 0.95f,
            description = ""
        )
        val neonHigh = RemoteModelOption(
            label = "Gemini 4 Neon (High)",
            modelId = "gemini-4-neon-high",
            modelEnum = 502,
            aliasEnum = 0,
            disabled = false,
            isRecommended = true,
            supportsImages = true,
            remainingFraction = 0.95f,
            description = "",
            tagTitle = "New",
            contextWindowOptions = cwSpecs
        )
        val neonXHigh = RemoteModelOption(
            label = "Gemini 4 Neon (Extra High)",
            modelId = "gemini-4-neon-xhigh",
            modelEnum = 503,
            aliasEnum = 0,
            disabled = false,
            isRecommended = false,
            supportsImages = true,
            remainingFraction = 0.95f,
            description = ""
        )
        val hydroHigh = RemoteModelOption(
            label = "Gemini 4 Hydrogen (High)",
            modelId = "gemini-4-hydrogen-high",
            modelEnum = 511,
            aliasEnum = 0,
            disabled = false,
            isRecommended = false,
            supportsImages = true,
            remainingFraction = 0.95f,
            description = ""
        )
        val orchCoord = RemoteModelOption(
            label = "Orchestrator",
            modelId = "gemini-pro-coordinator",
            modelEnum = 600,
            aliasEnum = 0,
            disabled = false,
            isRecommended = false,
            supportsImages = true,
            remainingFraction = 0.95f,
            description = "",
            tagTitle = "New"
        )
        val orchNeonVariant = RemoteModelOption(
            label = "Orchestrator (Neon Extra High)",
            modelId = "gemini-pro-orchestrator-neon-xhigh",
            modelEnum = 601,
            aliasEnum = 0,
            disabled = false,
            isRecommended = false,
            supportsImages = true,
            remainingFraction = 0.95f,
            description = ""
        )

        val grouped = listOf(
            ModelVariantGroup(
                groupKey = "gemini-4-neon",
                displayName = "Gemini 4 Neon",
                defaultThinkingSuffix = "high",
                thinkingLevels = listOf(
                    ThinkingLevelOption("low", "Low"),
                    ThinkingLevelOption("high", "High"),
                    ThinkingLevelOption("xhigh", "Extra High")
                )
            )
        )
        val sorts = listOf(
            ModelSortSection(
                name = "Recommended",
                groups = listOf(
                    ModelSortGroup(
                        groupName = "推荐模型",
                        modelLabels = listOf(
                            "Gemini 4 Neon (High)",
                            "Gemini 4 Hydrogen (High)",
                            "Orchestrator",
                            "Orchestrator (Neon Extra High)"
                        )
                    )
                )
            )
        )

        val roots = AgentCodec.buildModelMenuTree(
            models = listOf(neonLow, neonHigh, neonXHigh, hydroHigh, orchCoord, orchNeonVariant),
            sorts = sorts,
            groupedModels = grouped
        )

        // 1. 多个 Orchestrator 项合并为唯一的 1 个 Orchestrator 分支，绝不重复出现在根列表
        val orchRoots = roots.filter { it.title == "Orchestrator" }
        assertEquals(1, orchRoots.size)
        assertEquals(3, roots.size)

        // 2. 普通模型家族带上下文窗口时自动转为下钻 Branch -> Leaf("1M")（3 级嵌套）
        val neonRoot = roots[0] as ModelMenuNode.Branch
        assertEquals("Gemini 4 Neon", neonRoot.title)
        assertEquals(ModelChildLayout.LIST, neonRoot.childLayout)
        val highEffortBranch = neonRoot.children[1] as ModelMenuNode.Branch
        assertEquals("High", highEffortBranch.title)
        val cwLeaf1M = highEffortBranch.children.last() as ModelMenuNode.Leaf
        assertEquals("1M", cwLeaf1M.title)
        assertEquals("1M", cwLeaf1M.selection.contextWindowName)

        // 3. Orchestrator 树下包含「默认 (Gemini Pro)」+ 主力规划模型家族（排除执行器 Hydrogen）
        val orchRoot = orchRoots.first() as ModelMenuNode.Branch
        assertEquals(ModelChildLayout.LIST, orchRoot.childLayout)
        assertEquals("默认 (Gemini Pro)", orchRoot.children.first().title)
        assertFalse(orchRoot.children.any { it.title.contains("Hydrogen", ignoreCase = true) })
        val orchNeonFam = orchRoot.children[1] as ModelMenuNode.Branch
        assertEquals("Gemini 4 Neon", orchNeonFam.title)
        val orchXHighLeaf = orchNeonFam.children.last() as ModelMenuNode.Leaf
        assertEquals("Extra High", orchXHighLeaf.title)
        assertTrue(orchXHighLeaf.selection.isOrchestrator)
        assertEquals(503, orchXHighLeaf.selection.orchestratorPlanner?.modelEnum)
        assertEquals(511, orchXHighLeaf.selection.orchestratorExecutor?.modelEnum)

        // 4. 发包校验：Orchestrator 自定义 Planner + Executor 精确写入 PlanExecuteConfig (60 -> 1)
        val sendOrchBytes = AgentCodec.encodeSendUserMessageRequest(
            cascadeId = "cid-1",
            text = "测试多级模型",
            selection = orchXHighLeaf.selection,
            mediaRefs = emptyList(),
            clientMessageId = "m-1"
        )
        var parsedPlanModel = 0
        var parsedExecModel = 0
        val sr = ProtoReader(sendOrchBytes)
        while (sr.hasMore()) {
            val tag = sr.readTag() ?: break
            if (tag.fieldNumber == 5) {
                val cr = sr.readSubReader()
                while (cr.hasMore()) {
                    val ct = cr.readTag() ?: break
                    if (ct.fieldNumber == 1) {
                        val pr = cr.readSubReader()
                        while (pr.hasMore()) {
                            val pt = pr.readTag() ?: break
                            when (pt.fieldNumber) {
                                1 -> parsedPlanModel = pr.readInt32()
                                60 -> {
                                    val er = pr.readSubReader()
                                    while (er.hasMore()) {
                                        val et = er.readTag() ?: break
                                        if (et.fieldNumber == 1) parsedExecModel = er.readInt32()
                                        else er.skipField(et.wireType)
                                    }
                                }
                                else -> pr.skipField(pt.wireType)
                            }
                        }
                    } else {
                        cr.skipField(ct.wireType)
                    }
                }
            } else {
                sr.skipField(tag.wireType)
            }
        }
        assertEquals(503, parsedPlanModel)
        assertEquals(511, parsedExecModel)

        // 5. 发包校验：带 1M 上下文窗口时精确写入 CheckpointConfig (2 -> 36: "1M")
        val sendCwBytes = AgentCodec.encodeSendUserMessageRequest(
            cascadeId = "cid-1",
            text = "测试上下文窗口",
            selection = cwLeaf1M.selection,
            mediaRefs = emptyList(),
            clientMessageId = "m-2"
        )
        var parsedCwName = ""
        val sr2 = ProtoReader(sendCwBytes)
        while (sr2.hasMore()) {
            val tag = sr2.readTag() ?: break
            if (tag.fieldNumber == 5) {
                val cr = sr2.readSubReader()
                while (cr.hasMore()) {
                    val ct = cr.readTag() ?: break
                    if (ct.fieldNumber == 2) {
                        val ckR = cr.readSubReader()
                        while (ckR.hasMore()) {
                            val ckt = ckR.readTag() ?: break
                            if (ckt.fieldNumber == 36) parsedCwName = ckR.readString()
                            else ckR.skipField(ckt.wireType)
                        }
                    } else {
                        cr.skipField(ct.wireType)
                    }
                }
            } else {
                sr2.skipField(tag.wireType)
            }
        }
        assertEquals("1M", parsedCwName)
    }

    @Test
    fun decodeQuotaInfo与RetrieveUserQuotaSummary_覆盖满额零值重置与Claude共享组() {
        val nowMs = 1_750_000_000_000L
        val futureResetSec = 1_750_003_600L
        val pastResetSec = 1_749_999_000L

        // 1. 构造 GetUserStatus 中的不同 QuotaInfo 边缘形态：
        // mFull: 满额 1.0f；mZeroFuture: 配额用尽但 proto3 省略 float 0f，仅携带未来 reset_time；
        // mEmptyQi: 空 quota_info{}（无 remainingFraction 也无 reset_time）；mExpired: 携带已过期 reset_time（应按已重置 100% 处理）
        val mFull = ProtoWriter().apply {
            writeString(1, "Claude Opus 5.5 (Medium)")
            writeString(21, "claude-opus-5-5-medium")
            writeMessage(15, makeFloat32Field(1, 1.0f))
        }
        val mZeroFuture = ProtoWriter().apply {
            writeString(1, "Claude Sonnet 5.5 (Medium)")
            writeString(21, "claude-sonnet-5-5-medium")
            val ts = ProtoWriter().apply { writeVarint(1, futureResetSec) }
            val qi = ProtoWriter().apply { writeMessage(2, ts.toBytes()) }
            writeMessage(15, qi.toBytes(), writeIfEmpty = true)
        }
        val mEmptyQi = ProtoWriter().apply {
            writeString(1, "Claude Legacy")
            writeString(21, "claude-legacy")
            writeMessage(15, byteArrayOf(), writeIfEmpty = true)
        }
        val mExpired = ProtoWriter().apply {
            writeString(1, "Gemini Flash")
            writeString(21, "gemini-flash")
            val ts = ProtoWriter().apply { writeVarint(1, pastResetSec) }
            val qi = ProtoWriter().apply { writeMessage(2, ts.toBytes()) }
            writeMessage(15, qi.toBytes())
        }
        val cfg = ProtoWriter().apply {
            writeMessage(1, mFull.toBytes())
            writeMessage(1, mZeroFuture.toBytes())
            writeMessage(1, mEmptyQi.toBytes())
            writeMessage(1, mExpired.toBytes())
        }
        val us = ProtoWriter().apply { writeMessage(40, cfg.toBytes()) }
        val statusResp = ProtoWriter().apply { writeMessage(1, us.toBytes()) }
        val decodedModels = AgentCodec.decodeGetUserStatusResponse(statusResp.toBytes()).models

        // 满额 1.0f 完整保留
        val (fullFrac, _) = AgentCodec.resolveEffectiveQuota(decodedModels[0], emptyList(), nowMs)
        assertEquals(1.0f, fullFrac ?: -1f, 1e-5f)

        // proto3 省略 0f + 未来 reset_time -> 解析为 0.0f 并保留重置时间戳
        val (zeroFrac, zeroReset) = AgentCodec.resolveEffectiveQuota(decodedModels[1], emptyList(), nowMs)
        assertEquals(0.0f, zeroFrac ?: -1f, 1e-5f)
        assertEquals(futureResetSec, zeroReset)

        // 空 quota_info{}（0f 且无 reset_time）-> 视为无配额信息（null）
        val (emptyFrac, emptyReset) = AgentCodec.resolveEffectiveQuota(decodedModels[2], emptyList(), nowMs)
        assertNull(emptyFrac)
        assertEquals(0L, emptyReset)

        // 已过期 reset_time -> 自动重置回 100%
        val (expFrac, expReset) = AgentCodec.resolveEffectiveQuota(decodedModels[3], emptyList(), nowMs)
        assertEquals(1.0f, expFrac ?: -1f, 1e-5f)
        assertEquals(0L, expReset)

        // 2. 二进制解码 RetrieveUserQuotaSummaryResponse
        val resetTsBytes = ProtoWriter().apply { writeVarint(1, futureResetSec) }.toBytes()
        val bucketClaudeBytes = ProtoWriter().apply {
            writeString(1, "claude-bucket")
            writeString(2, "Claude")
            writeString(3, "5h")
            writeString(7, "Claude 共享配额池")
        }.toBytes() + makeFloat32Field(4, 0.64f) + ProtoWriter().apply { writeMessage(6, resetTsBytes) }.toBytes()

        val bucketDisabledBytes = ProtoWriter().apply {
            writeString(1, "claude-disabled")
            writeString(2, "Claude")
            writeBool(8, true)
        }.toBytes() + makeFloat32Field(4, 0.05f)

        val groupBytes = ProtoWriter().apply {
            writeMessage(1, bucketClaudeBytes)
            writeMessage(1, bucketDisabledBytes)
            writeString(2, "Claude")
            writeString(3, "Anthropic 共享额度")
        }.toBytes()
        val summaryPayload = ProtoWriter().apply { writeMessage(2, groupBytes) }.toBytes()
        val quotaResp = ProtoWriter().apply { writeMessage(1, summaryPayload) }.toBytes()

        val decodedGroups = AgentCodec.decodeRetrieveUserQuotaSummaryResponse(quotaResp)
        assertEquals(1, decodedGroups.size)
        assertEquals("Claude", decodedGroups[0].displayName)
        assertEquals(2, decodedGroups[0].buckets.size)
        assertEquals(0.64f, decodedGroups[0].buckets[0].remainingFraction ?: -1f, 1e-5f)
        assertTrue(decodedGroups[0].buckets[1].disabled)

        // 3. 当 RetrieveUserQuotaSummary 返回 "Claude" 共享桶时，禁用桶被忽略，未配单个 quotaInfo 的 Claude 模型也能精准匹配 64%
        val rawNoQiOpusLow = RemoteModelOption(
            label = "Claude Opus 5.5 (Low)",
            modelId = "claude-opus-5-5-low",
            modelEnum = 700,
            aliasEnum = 0,
            disabled = false,
            isRecommended = false,
            supportsImages = true,
            remainingFraction = 1f,
            description = "",
            hasQuotaInfo = false
        )
        val rawNoQiOpus = RemoteModelOption(
            label = "Claude Opus 5.5 (High)",
            modelId = "claude-opus-5-5-high",
            modelEnum = 701,
            aliasEnum = 0,
            disabled = false,
            isRecommended = true,
            supportsImages = true,
            remainingFraction = 1f,
            description = "",
            hasQuotaInfo = false
        )
        val rawNoQiSonnet = RemoteModelOption(
            label = "Claude Sonnet 5.5 (Medium)",
            modelId = "claude-sonnet-5-5-medium",
            modelEnum = 702,
            aliasEnum = 0,
            disabled = false,
            isRecommended = false,
            supportsImages = true,
            remainingFraction = 1f,
            description = "",
            hasQuotaInfo = false
        )
        val roots = AgentCodec.buildModelMenuTree(
            models = listOf(rawNoQiOpusLow, rawNoQiOpus, rawNoQiSonnet),
            sorts = emptyList(),
            groupedModels = emptyList(),
            quotaGroups = decodedGroups,
            nowMs = nowMs
        )
        val opusBranch = roots.first { it.title == "Claude Opus 5.5" } as ModelMenuNode.Branch
        val opusLeaf = opusBranch.children.last() as ModelMenuNode.Leaf
        val sonnetNode = roots.first { it.title.startsWith("Claude Sonnet 5.5") } as ModelMenuNode.Leaf
        assertEquals(0.64f, opusBranch.quotaFraction ?: -1f, 1e-5f)
        assertEquals(0.64f, opusLeaf.quotaFraction ?: -1f, 1e-5f)
        assertEquals(0.64f, sonnetNode.quotaFraction ?: -1f, 1e-5f)
        assertEquals(futureResetSec, opusLeaf.quotaResetTimeSec)
    }

    @Test
    fun wrapPcmAsWav_生成标准44字节RIFF头与正确数据长度() {
        val pcm = ByteArray(320) { (it % 127).toByte() }
        val wav = top.pengyg.antiproxy.speech.VoiceInputController.wrapPcmAsWav(pcm, sampleRate = 16000)
        assertEquals(44 + 320, wav.size)
        assertEquals("RIFF", String(wav, 0, 4, Charsets.US_ASCII))
        assertEquals("WAVE", String(wav, 8, 4, Charsets.US_ASCII))
        assertEquals("fmt ", String(wav, 12, 4, Charsets.US_ASCII))
        assertEquals("data", String(wav, 36, 4, Charsets.US_ASCII))
    }

    @Test
    fun cascadeSummary过滤子智能体_运行态与未读态精确区分() {
        // 1. 正常主会话 A：已完成但 lastModified(2000) > lastUserViewTime(1500) -> 应为完成未读（亮绿点），且归组到 1 个运行中子智能体
        val annA = ProtoWriter().apply {
            writeMessage(7, makeTimestampBytes(1500L))
            writeBool(8, false, writeIfFalse = true)
            writeBool(21, true) // plan_execute
        }
        val mainRunningA = ProtoWriter().apply {
            writeString(1, "Bilibili流媒体和下载系统架构设计")
            writeInt32(2, 611)
            writeMessage(3, makeTimestampBytes(2000L))
            writeInt32(5, CascadeRunStatus.IDLE)
            writeMessage(15, annA.toBytes())
            writeBool(30, true) // has_running_subagents
        }

        // 2. 正常主会话 B：状态 IDLE 且 lastModified(2000) <= lastUserViewTime(2000) -> 已读完结（无绿点，也非运行中）
        val annB = ProtoWriter().apply {
            writeMessage(7, makeTimestampBytes(2000L))
        }
        val mainReadDoneB = ProtoWriter().apply {
            writeString(1, "已读完结主会话")
            writeInt32(2, 42)
            writeMessage(3, makeTimestampBytes(2000L))
            writeInt32(5, CascadeRunStatus.IDLE)
            writeMessage(15, annB.toBytes())
        }

        // 3. 正常主会话 C：completed 状态但 lastModified(3000) > lastUserViewTime(2000) -> 未读完结（应显示绿点）
        val mainUnreadC = ProtoWriter().apply {
            writeString(1, "完成未读主会话")
            writeInt32(2, 18)
            writeMessage(3, makeTimestampBytes(3000L))
            writeInt32(5, CascadeRunStatus.IDLE)
            writeMessage(15, annB.toBytes())
        }

        // 4. 子智能体轨迹（summary 为空，正常原本会变成幽灵「未命名任务」）
        val subSpec = ProtoWriter().apply {
            writeString(1, "browser")
            writeString(2, "网页核验子智能体")
            writeInt32(8, 3) // FLASH
        }
        val metaSub = ProtoWriter().apply {
            writeString(5, "main-A") // parent_conversation_id
            writeString(6, "main-A")
            writeMessage(8, subSpec.toBytes())
        }
        val childSub = ProtoWriter().apply {
            writeString(1, "") // 空标题
            writeInt32(2, 21)
            writeMessage(3, makeTimestampBytes(2500L))
            writeInt32(5, CascadeRunStatus.RUNNING)
            writeMessage(17, metaSub.toBytes())
        }

        // 5. 无 parentConversationId 但 sourceMetadata.hideFromConversationList=true 且归属 main-B 的内部工具子轨迹
        val toolSrc = ProtoWriter().apply {
            writeString(1, "main-B")
            writeString(4, "代码研究子智能体")
        }
        val srcMeta = ProtoWriter().apply {
            writeMessage(1, toolSrc.toBytes())
            writeBool(3, true) // hide_from_conversation_list
        }
        val metaHidden = ProtoWriter().apply {
            writeMessage(12, srcMeta.toBytes())
            writeInt32(17, 1) // nesting_depth=1
        }
        val hiddenSub = ProtoWriter().apply {
            writeString(1, "")
            writeInt32(2, 8)
            writeMessage(3, makeTimestampBytes(1800L))
            writeInt32(5, CascadeRunStatus.IDLE)
            writeMessage(17, metaHidden.toBytes())
        }

        fun wrapEntry(key: String, valBytes: ByteArray): ByteArray {
            return ProtoWriter().apply {
                writeString(1, key)
                writeMessage(2, valBytes)
            }.toBytes()
        }

        val respBytes = ProtoWriter().apply {
            writeMessage(1, wrapEntry("main-A", mainRunningA.toBytes()))
            writeMessage(1, wrapEntry("main-B", mainReadDoneB.toBytes()))
            writeMessage(1, wrapEntry("main-C", mainUnreadC.toBytes()))
            writeMessage(1, wrapEntry("sub-1", childSub.toBytes()))
            writeMessage(1, wrapEntry("sub-hidden", hiddenSub.toBytes()))
        }.toBytes()

        val batch = AgentCodec.decodeSubscribeSummariesResponse(respBytes)
        val store = ConversationStore()
        val visible = store.applySummariesUpdate(batch.updates, batch.deletes)

        // 侧边栏顶层只应保留 3 条主会话，2 条子智能体/幽灵「未命名任务」全部过滤
        assertEquals(3, visible.size)
        assertFalse(visible.any { it.cascadeId == "sub-1" || it.cascadeId == "sub-hidden" })

        val a = visible.first { it.cascadeId == "main-A" }
        val b = visible.first { it.cascadeId == "main-B" }
        val c = visible.first { it.cascadeId == "main-C" }
        assertTrue(a.planExecute)
        assertTrue(a.isWorking)
        assertFalse(a.isUnreadCompleted()) // 运行中不能误判为未读绿点

        assertFalse(b.isWorking)
        assertFalse(b.isUnreadCompleted())

        assertFalse(c.isWorking)
        assertTrue(c.isUnreadCompleted())
        // 若传入本地刚点开的观阅时间戳（>=3000），未读绿点立即熄灭
        assertFalse(c.isUnreadCompleted(localViewSec = 3000L))

        val byParent = store.getAllSubagentsByParent()
        assertEquals(1, byParent["main-A"]?.size)
        assertEquals("网页核验子智能体", byParent["main-A"]!!.first().subagentDisplayName)
        assertTrue(byParent["main-A"]!!.first().isWorking)
        assertEquals(1, byParent["main-B"]?.size)
        assertEquals("代码研究子智能体", byParent["main-B"]!!.first().subagentDisplayName)
    }

    @Test
    fun encodeUpdateConversationAnnotationsRequest_正确编码已读时间与清除未读() {
        val req = AgentCodec.encodeUpdateConversationAnnotationsRequest(
            cascadeId = "cid-99",
            lastUserViewSec = 1765000123L,
            clearUnread = true
        )
        val r = ProtoReader(req)
        var parsedId = ""
        var parsedMerge = false
        var parsedViewSec = 0L
        var sawMarkedUnreadFalse = false
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> parsedId = r.readString()
                2 -> {
                    val ar = r.readSubReader()
                    while (ar.hasMore()) {
                        val at = ar.readTag() ?: break
                        when (at.fieldNumber) {
                            7 -> {
                                val ts = ar.readSubReader()
                                while (ts.hasMore()) {
                                    val tt = ts.readTag() ?: break
                                    if (tt.fieldNumber == 1) parsedViewSec = ts.readRawVarintLong()
                                    else ts.skipField(tt.wireType)
                                }
                            }
                            8 -> sawMarkedUnreadFalse = !ar.readBool()
                            else -> ar.skipField(at.wireType)
                        }
                    }
                }
                3 -> parsedMerge = r.readBool()
                else -> r.skipField(tag.wireType)
            }
        }
        assertEquals("cid-99", parsedId)
        assertTrue(parsedMerge)
        assertEquals(1765000123L, parsedViewSec)
        assertTrue(sawMarkedUnreadFalse)
    }

    @Test
    fun resolveObservedModelSelection_精确识别Orchestrator_Neon与普通模型并隔离Key() {
        val neonMed = RemoteModelOption(
            label = "Gemini 4 Neon (Medium)",
            modelId = "gemini-4-neon-medium",
            modelEnum = 1001,
            aliasEnum = 0,
            disabled = false,
            isRecommended = true,
            supportsImages = true,
            remainingFraction = 0.89f,
            description = ""
        )
        val neonXHigh = RemoteModelOption(
            label = "Gemini 4 Neon (XHigh)",
            modelId = "gemini-4-neon-xhigh",
            modelEnum = 1002,
            aliasEnum = 0,
            disabled = false,
            isRecommended = false,
            supportsImages = true,
            remainingFraction = 0.89f,
            description = ""
        )
        val hydrogenHigh = RemoteModelOption(
            label = "Gemini 4 Hydrogen (High)",
            modelId = "gemini-4-hydrogen-high",
            modelEnum = 1003,
            aliasEnum = 0,
            disabled = false,
            isRecommended = false,
            supportsImages = true,
            remainingFraction = 0.89f,
            description = ""
        )
        val orchNeon = RemoteModelOption(
            label = "Orchestrator (Neon)",
            modelId = "gemini-pro-orchestrator-neon",
            modelEnum = 2001,
            aliasEnum = 0,
            disabled = false,
            isRecommended = true,
            supportsImages = true,
            remainingFraction = 0.89f,
            description = ""
        )
        val models = listOf(neonMed, neonXHigh, hydrogenHigh, orchNeon)
        val grouped = listOf(
            ModelVariantGroup(
                groupKey = "gemini-4-neon",
                displayName = "Gemini 4 Neon",
                defaultThinkingSuffix = "medium",
                thinkingLevels = listOf(
                    ThinkingLevelOption("medium", "Medium"),
                    ThinkingLevelOption("xhigh", "XHigh")
                )
            )
        )
        val sorts = listOf(
            ModelSortSection(
                name = "recommended",
                groups = listOf(
                    ModelSortGroup(
                        "推荐模型",
                        listOf("Gemini 4 Neon (Medium)", "Gemini 4 Neon (XHigh)", "Orchestrator (Neon)", "Gemini 4 Hydrogen (High)")
                    )
                )
            )
        )

        // 注：模拟真实服务端行为（Orchestrator 允许进入 3 级规划选择或直接变体选择）
        // 这里先验证普通模型 vs planExecuteConfig(plan=1002, exec=1003) 从 AgentStateUpdate 解码并解析的场景
        val orchOptGeneric = RemoteModelOption(
            label = "Orchestrator",
            modelId = "gemini-pro-coordinator",
            modelEnum = 2000,
            aliasEnum = 0,
            disabled = false,
            isRecommended = false,
            supportsImages = true,
            remainingFraction = 0.89f,
            description = ""
        )
        val roots = AgentCodec.buildModelMenuTree(
            models = listOf(neonMed, neonXHigh, hydrogenHigh, orchOptGeneric),
            sorts = sorts,
            groupedModels = grouped
        )

        // 从 ExecutorMetadata (field 6 -> 10: cascade_config) 构造一帧 AgentStateUpdate 字节流
        val planExecW = ProtoWriter().apply { writeInt32(1, 1003) } // hydrogen-high
        val plannerCfgW = ProtoWriter().apply {
            writeInt32(1, 1002) // neon-xhigh
            writeMessage(60, planExecW.toBytes())
        }
        val cascadeCfgW = ProtoWriter().apply { writeMessage(1, plannerCfgW.toBytes()) }
        val execMetaW = ProtoWriter().apply { writeMessage(10, cascadeCfgW.toBytes()) }
        val stateUpdateW = ProtoWriter().apply {
            writeString(1, "cid-orch")
            writeInt32(3, CascadeRunStatus.RUNNING)
            writeMessage(6, execMetaW.toBytes())
        }
        val respW = ProtoWriter().apply { writeMessage(1, stateUpdateW.toBytes()) }

        val decodedState = AgentCodec.decodeStreamAgentStateResponse(respW.toBytes())
        assertNotNull(decodedState?.observedModelConfig)
        assertEquals(1002, decodedState!!.observedModelConfig!!.planModelEnum)
        assertEquals(1003, decodedState.observedModelConfig!!.executionModelEnum)

        val resolvedOrch = AgentCodec.resolveObservedModelSelection(
            observed = decodedState.observedModelConfig,
            summaryPlanExecute = false,
            models = listOf(neonMed, neonXHigh, hydrogenHigh, orchOptGeneric),
            roots = roots
        )
        assertNotNull(resolvedOrch)
        assertTrue(resolvedOrch!!.isOrchestrator)
        assertEquals(1002, resolvedOrch.effectivePlanModel.modelEnum)
        assertTrue(resolvedOrch.compactBadge.startsWith("Orchestrator"))

        // 验证当无 executionModelEnum 时解析为普通 Neon (XHigh)，且与 Orchestrator Key 严格不同
        val resolvedStd = AgentCodec.resolveObservedModelSelection(
            observed = decodedState.observedModelConfig!!.copy(executionModelEnum = 0),
            summaryPlanExecute = false,
            models = listOf(neonMed, neonXHigh, hydrogenHigh, orchOptGeneric),
            roots = roots
        )
        assertNotNull(resolvedStd)
        assertFalse(resolvedStd!!.isOrchestrator)
        assertEquals(1002, resolvedStd.effectivePlanModel.modelEnum)
        assertFalse(resolvedOrch.selectionKey == resolvedStd.selectionKey)

        // 再验证服务端直接发 Orchestrator(Neon/Carbon/Argon) 选项的场景
        val rootsDirect = AgentCodec.buildModelMenuTree(
            models = models,
            sorts = sorts,
            groupedModels = grouped
        )
        val resolvedDirectNeon = AgentCodec.resolveObservedModelSelection(
            observed = top.pengyg.antiproxy.protocol.ObservedModelConfig(planModelEnum = 2001),
            summaryPlanExecute = true,
            models = models,
            roots = rootsDirect
        )
        assertNotNull(resolvedDirectNeon)
        assertTrue(resolvedDirectNeon!!.isOrchestrator)
        assertEquals("gemini-pro-orchestrator-neon", resolvedDirectNeon.primaryModel.modelId)

        // 回归校验：当处于执行阶段（override 临时变为纯执行器 1003/1003）或切会话首帧空信号时，
        // 必须保留当前已选中的 Orchestrator Neon Extra High (1002)，绝不回退降级为 Medium (1001)
        val execOnlyObs = top.pengyg.antiproxy.protocol.ObservedModelConfig(
            planModelEnum = 1003,
            executionModelEnum = 1003
        )
        val keptDuringExec = AgentCodec.resolveObservedModelSelection(
            observed = execOnlyObs,
            summaryPlanExecute = true,
            models = listOf(neonMed, neonXHigh, hydrogenHigh, orchOptGeneric),
            roots = roots,
            currentSelection = resolvedOrch
        )
        assertNotNull(keptDuringExec)
        assertEquals(1002, keptDuringExec!!.effectivePlanModel.modelEnum)

        val keptOnEmptyFrame = AgentCodec.resolveObservedModelSelection(
            observed = top.pengyg.antiproxy.protocol.ObservedModelConfig(),
            summaryPlanExecute = true,
            models = listOf(neonMed, neonXHigh, hydrogenHigh, orchOptGeneric),
            roots = roots,
            currentSelection = resolvedOrch
        )
        assertNotNull(keptOnEmptyFrame)
        assertEquals(1002, keptOnEmptyFrame!!.effectivePlanModel.modelEnum)
    }

    @Test
    fun decodeSubagent与BrowserSteps_提取完整子智能体与浏览步骤() {
        // 1. 测试 field 143: CortexStepInvokeSubagent
        val specW = ProtoWriter().apply {
            writeString(1, "research")
            writeString(2, "代码审查助手")
            writeString(3, "检查协议边界")
            writeInt32(8, 4) // PRO
        }
        val resW = ProtoWriter().apply {
            writeString(1, "child-uuid-001")
        }
        val invW = ProtoWriter().apply {
            writeMessage(9, specW.toBytes())
            writeMessage(10, resW.toBytes())
        }
        val step1Bytes = ProtoWriter().apply {
            writeInt32(4, CortexStepStatus.DONE)
            writeMessage(143, invW.toBytes())
        }.toBytes()
        val step1 = AgentCodec.decodeStep(ProtoReader(step1Bytes), 10)
        assertEquals(StepVisualKind.SUBAGENT_CALL, step1.kind)
        assertEquals(1, step1.subagentCalls.size)
        assertEquals("child-uuid-001", step1.subagentCalls[0].conversationId)
        assertEquals("代码审查助手", step1.subagentCalls[0].role)
        assertEquals(4, step1.subagentCalls[0].modelTier)

        // 2. 测试 field 97: CortexStepBrowserSubagent
        val brW = ProtoWriter().apply {
            writeString(1, "打开 localhost:5174 并校验首页")
            writeString(3, "浏览器功能验真")
            writeString(8, "browser-sub-002")
        }
        val step2Bytes = ProtoWriter().apply {
            writeInt32(4, CortexStepStatus.RUNNING)
            writeMessage(97, brW.toBytes())
        }.toBytes()
        val step2 = AgentCodec.decodeStep(ProtoReader(step2Bytes), 11)
        assertEquals(StepVisualKind.SUBAGENT_CALL, step2.kind)
        assertEquals(1, step2.subagentCalls.size)
        assertTrue(step2.subagentCalls[0].isBrowser)
        assertEquals("browser-sub-002", step2.subagentCalls[0].conversationId)
        assertEquals("浏览器功能验真", step2.subagentCalls[0].role)

        // 3. 测试浏览器步骤 field 67 (open_browser_url)
        val openUrlPayload = ProtoWriter().apply {
            writeString(1, "http://localhost:5174/")
        }.toBytes()
        val step3Bytes = ProtoWriter().apply {
            writeInt32(4, CortexStepStatus.DONE)
            writeMessage(67, openUrlPayload)
        }.toBytes()
        val step3 = AgentCodec.decodeStep(ProtoReader(step3Bytes), 12)
        assertTrue(step3.toolSummary.contains("打开网页"))
        assertTrue(step3.detailSubtitle.contains("localhost:5174"))
    }

    @Test
    fun patchProtoFields_无损保留未知字段并准确更新与删除目标字段() {
        val original = ProtoWriter().apply {
            writeInt32(1, 2)
            writeInt32(34, 1)
            writeString(99, "未知插件配置")
            writeVarint(100, 123456L)
        }.toBytes()

        val patched = patchProtoFields(
            original = original,
            fieldPatches = mapOf(
                1 to AgentCodec.encodeProtoInt32Field(1, 3),
                34 to null,
                70 to AgentCodec.encodeProtoBoolField(70, true)
            )
        )

        var f1 = -1
        var hasF34 = false
        var f70 = false
        var f99 = ""
        var f100 = 0L
        val r = ProtoReader(patched)
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> f1 = r.readInt32()
                34 -> {
                    hasF34 = true
                    r.skipField(tag.wireType)
                }
                70 -> f70 = r.readBool()
                99 -> f99 = r.readString()
                100 -> f100 = r.readRawVarintLong()
                else -> r.skipField(tag.wireType)
            }
        }

        assertEquals(3, f1)
        assertFalse(hasF34)
        assertTrue(f70)
        assertEquals("未知插件配置", f99)
        assertEquals(123456L, f100)
    }

    @Test
    fun decodeUserStatus_提取头像订阅等级与AI积分() {
        val tierPayload = ProtoWriter().apply {
            writeString(2, "Google AI Pro")
            writeMessage(14, ProtoWriter().apply { writeVarint(2, 180L) }.toBytes())
            writeMessage(14, ProtoWriter().apply { writeVarint(2, 320L) }.toBytes())
        }.toBytes()

        val planPayload = ProtoWriter().apply {
            writeString(2, "Pro Plan")
        }.toBytes()

        val statusPayload = ProtoWriter().apply {
            writeBool(1, true)
            writeString(3, "测试用户")
            writeString(7, "tester@example.com")
            writeMessage(12, planPayload)
            writeVarint(28, 42L)
            writeVarint(29, 15L)
            writeString(35, "FallbackTier")
            writeMessage(36, tierPayload)
            writeString(38, "https://example.com/avatar.png")
        }.toBytes()

        val respBytes = ProtoWriter().apply {
            writeMessage(1, statusPayload)
        }.toBytes()

        val info = AgentCodec.decodeGetUserStatusResponse(respBytes)
        assertTrue(info.isPro)
        assertEquals("测试用户", info.name)
        assertEquals("tester@example.com", info.email)
        assertEquals("https://example.com/avatar.png", info.profilePictureUrl)
        assertEquals("Pro Plan", info.planName)
        assertEquals("Google AI Pro", info.tierName)
        assertEquals(500L, info.availableAiCredits)
        assertEquals(42L, info.usedPromptCredits)
        assertEquals(15L, info.usedFlowCredits)

        // 验证无 user_tier(36) 时降级读取 g1_tier(35)
        val fallbackResp = ProtoWriter().apply {
            writeMessage(1, ProtoWriter().apply {
                writeString(3, "普通用户")
                writeString(35, "G1Free")
            }.toBytes())
        }.toBytes()
        val fallbackInfo = AgentCodec.decodeGetUserStatusResponse(fallbackResp)
        assertEquals("G1Free", fallbackInfo.tierName)

        val profileBytes = ProtoWriter().apply {
            writeString(1, "https://example.com/profile.jpg")
        }.toBytes()
        assertEquals("https://example.com/profile.jpg", AgentCodec.decodeGetProfileDataResponse(profileBytes))
    }

    @Test
    fun decodeJetboxSubscribeToStateResponse与WriteRequest_往返无损保留桌面端配置() {
        val rawState = byteArrayOf(0x08, 0x01, 0x12, 0x04, 0x74, 0x65, 0x73, 0x74)
        val rawAppState = byteArrayOf(0x08, 0x02)
        val rawSettings = ProtoWriter().apply {
            writeInt32(23, 2)
            writeInt32(34, 1)
            writeBool(37, true)
            writeString(105, "desktop-extension-keep")
        }.toBytes()
        val rawUserConfig = ProtoWriter().apply {
            writeString(1, "custom-config-marker")
            writeMessage(2, rawSettings)
        }.toBytes()

        val subscribeResp = ProtoWriter().apply {
            writeMessage(1, rawState)
            writeMessage(2, rawAppState)
            writeMessage(3, rawUserConfig)
        }.toBytes()

        val snapshot = AgentCodec.decodeJetboxSubscribeToStateResponse(subscribeResp)
        assertEquals(2, snapshot.userSettings.browserJsExecutionPolicy)
        assertEquals(1, snapshot.userSettings.queuedMessageDeliveryStrategy)
        assertTrue(snapshot.userSettings.enableNotifications)

        val writeReq = AgentCodec.encodeJetboxWriteUserSettingsRequest(
            snapshot = snapshot,
            settingsFieldPatches = mapOf(
                34 to AgentCodec.encodeProtoInt32Field(34, 2),
                37 to AgentCodec.encodeProtoBoolField(37, false)
            )
        )

        val roundTrip = AgentCodec.decodeJetboxSubscribeToStateResponse(writeReq)
        assertTrue(rawState.contentEquals(roundTrip.rawStateBytes))
        assertTrue(rawAppState.contentEquals(roundTrip.rawAppStateBytes))
        assertEquals(2, roundTrip.userSettings.queuedMessageDeliveryStrategy)
        assertFalse(roundTrip.userSettings.enableNotifications)
        assertEquals(2, roundTrip.userSettings.browserJsExecutionPolicy)

        var preservedMarker = ""
        val cfgReader = ProtoReader(roundTrip.rawUserConfigBytes)
        while (cfgReader.hasMore()) {
            val tag = cfgReader.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> preservedMarker = cfgReader.readString()
                else -> cfgReader.skipField(tag.wireType)
            }
        }
        assertEquals("custom-config-marker", preservedMarker)

        var preservedExt = ""
        val settingsReader = ProtoReader(roundTrip.rawUserSettingsBytes)
        while (settingsReader.hasMore()) {
            val tag = settingsReader.readTag() ?: break
            when (tag.fieldNumber) {
                105 -> preservedExt = settingsReader.readString()
                else -> settingsReader.skipField(tag.wireType)
            }
        }
        assertEquals("desktop-extension-keep", preservedExt)
    }

    @Test
    fun browserSiteRules_解析更新并无损保留其他权限规则() {
        val initial = PermissionGrantsInfo(
            allow = listOf("run_command(git status)", "read_url(example.com)"),
            ask = listOf("execute_url(example.com)", "read_url(docs.test)"),
            deny = listOf("write_file(/etc/passwd)")
        )

        val extracted = extractBrowserSiteRules(initial)
        assertEquals(2, extracted.size)
        // 按允许/询问/拒绝排序，且同域名以更严格模式合并（example.com 为 ASK）
        assertEquals("docs.test", extracted[0].host)
        assertEquals(SiteRuleMode.ASK, extracted[0].mode)
        assertEquals("example.com", extracted[1].host)
        assertEquals(SiteRuleMode.ASK, extracted[1].mode)

        // 将 https://example.com/ 改为 ALLOW，同时新增 localhost:5174 为 DENY
        val updated = applyBrowserSiteRule(
            applyBrowserSiteRule(initial, "https://example.com/", SiteRuleMode.ALLOW),
            "localhost:5174",
            SiteRuleMode.DENY
        )

        // 非浏览器站点规则 100% 保留
        assertTrue(updated.allow.contains("run_command(git status)"))
        assertTrue(updated.deny.contains("write_file(/etc/passwd)"))
        assertTrue(updated.allow.contains("read_url(example.com)"))
        assertTrue(updated.allow.contains("execute_url(example.com)"))
        assertFalse(updated.ask.contains("execute_url(example.com)"))
        assertTrue(updated.deny.contains("read_url(localhost:5174)"))
        assertTrue(updated.deny.contains("execute_url(localhost:5174)"))

        // 删除 localhost:5174
        val removed = applyBrowserSiteRule(updated, "localhost:5174", null)
        assertFalse(removed.deny.any { it.contains("localhost:5174") })
        assertTrue(removed.deny.contains("write_file(/etc/passwd)"))
    }

    @Test
    fun decodeAndEncodeUpdateProject_完整解析并无损保留未知项目字段() {
        val resourceMsg = ProtoWriter().apply {
            writeMessage(1, ProtoWriter().apply { writeString(1, "file:///workspace/demo") }.toBytes())
        }.toBytes()
        val settingsMsg = ProtoWriter().apply {
            writeInt32(1, 2)
            writeInt32(2, 1)
            writeBool(3, true)
            writeInt32(4, 2)
            writeString(7, "export NODE_ENV=test")
            writeInt32(8, 6)
            writeString(99, "keep-project-setting-unknown")
        }.toBytes()
        val grantsWrapperMsg = ProtoWriter().apply {
            writeBool(3, true)
            writeMessage(
                2,
                AgentCodec.encodePermissionGrantsConfig(
                    PermissionGrantsInfo(allow = listOf("read_url(demo.local)", "execute_url(demo.local)"))
                )
            )
        }.toBytes()
        val projectMsg = ProtoWriter().apply {
            writeString(1, "proj-uuid-001")
            writeString(2, "示例项目")
            writeMessage(6, resourceMsg)
            writeMessage(9, grantsWrapperMsg)
            writeMessage(10, settingsMsg)
            writeBool(13, false)
            writeString(15, "keep-coordinator-config")
        }.toBytes()
        val readResp = ProtoWriter().apply {
            writeMessage(1, projectMsg)
        }.toBytes()

        val projects = AgentCodec.decodeReadProjectsResponse(readResp)
        assertEquals(1, projects.size)
        val p = projects[0]
        assertEquals("proj-uuid-001", p.id)
        assertEquals("示例项目", p.name)
        assertEquals(listOf("file:///workspace/demo"), p.folderUris)
        assertEquals(2, p.settings.autoExecutionPolicy)
        assertEquals(true, p.settings.sandboxMode)
        assertEquals("export NODE_ENV=test", p.settings.shellSetupScript)
        assertEquals(listOf("read_url(demo.local)", "execute_url(demo.local)"), p.permissionGrants.allow)

        // 发起改名 + 修改权限策略 + 更新站点规则
        val nextGrants = applyBrowserSiteRule(p.permissionGrants, "demo.local", SiteRuleMode.DENY)
        val updateReq = AgentCodec.encodeUpdateProjectRequest(
            project = p,
            topLevelPatches = mapOf(2 to AgentCodec.encodeProtoStringField(2, "重命名项目")),
            settingsPatches = mapOf(4 to AgentCodec.encodeProtoInt32Field(4, 3)),
            updatedGrants = nextGrants,
            rename = true
        )

        var reqProjectBytes = ByteArray(0)
        var reqRename = false
        val reqReader = ProtoReader(updateReq)
        while (reqReader.hasMore()) {
            val tag = reqReader.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> reqProjectBytes = reqReader.readBytes()
                3 -> reqRename = reqReader.readBool()
                else -> reqReader.skipField(tag.wireType)
            }
        }
        assertTrue(reqRename)
        val roundTrip = AgentCodec.decodeProjectBytes(reqProjectBytes)
        assertEquals("重命名项目", roundTrip.name)
        assertEquals(3, roundTrip.settings.autoExecutionPolicy)
        assertEquals("export NODE_ENV=test", roundTrip.settings.shellSetupScript)
        assertTrue(roundTrip.permissionGrants.deny.contains("read_url(demo.local)"))

        var preservedCoordinator = ""
        val rawProjReader = ProtoReader(reqProjectBytes)
        while (rawProjReader.hasMore()) {
            val tag = rawProjReader.readTag() ?: break
            when (tag.fieldNumber) {
                15 -> preservedCoordinator = rawProjReader.readString()
                else -> rawProjReader.skipField(tag.wireType)
            }
        }
        assertEquals("keep-coordinator-config", preservedCoordinator)

        var preservedSettingUnknown = ""
        val rawSettingsReader = ProtoReader(roundTrip.rawSettingsBytes)
        while (rawSettingsReader.hasMore()) {
            val tag = rawSettingsReader.readTag() ?: break
            when (tag.fieldNumber) {
                99 -> preservedSettingUnknown = rawSettingsReader.readString()
                else -> rawSettingsReader.skipField(tag.wireType)
            }
        }
        assertEquals("keep-project-setting-unknown", preservedSettingUnknown)
    }

    @Test
    fun decodeListProjectsResponse与DeleteProjectRequest_兼容ID列表与内联项目() {
        val idsResp = ProtoWriter().apply {
            writeString(1, "proj-a")
            writeString(1, "proj-b")
        }.toBytes()
        val decodedIds = AgentCodec.decodeListProjectsResponse(idsResp)
        assertEquals(listOf("proj-a", "proj-b"), decodedIds.projectIds)
        assertTrue(decodedIds.inlineProjects.isEmpty())

        val inlineItem = ProtoWriter().apply {
            writeString(1, "proj-inline-1")
            writeString(2, "内联测试项目")
        }.toBytes()
        val inlineResp = ProtoWriter().apply {
            writeMessage(1, inlineItem)
        }.toBytes()
        val decodedInline = AgentCodec.decodeListProjectsResponse(inlineResp)
        assertTrue(decodedInline.projectIds.isEmpty())
        assertEquals(1, decodedInline.inlineProjects.size)
        assertEquals("proj-inline-1", decodedInline.inlineProjects[0].id)
        assertEquals("内联测试项目", decodedInline.inlineProjects[0].name)

        val delReq = AgentCodec.encodeDeleteProjectRequest("proj-inline-1")
        val delReader = ProtoReader(delReq)
        val tag = delReader.readTag()
        assertNotNull(tag)
        assertEquals(1, tag!!.fieldNumber)
        assertEquals("proj-inline-1", delReader.readString())
    }

    @Test
    fun statUri与ReadFile编解码往返() {
        val statReq = AgentCodec.encodeStatUriRequest(
            uri = "file:///workspace/demo/src/App.kt",
            conversationId = "conv-demo-01",
            userInitiated = true,
            maxContentBytes = 10_485_760L
        )
        val sr = ProtoReader(statReq)
        var sUri = ""
        var sConv = ""
        var sInit = false
        var sMax = 0L
        while (sr.hasMore()) {
            val tag = sr.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> sUri = sr.readString()
                2 -> sConv = sr.readString()
                3 -> sInit = sr.readBool()
                4 -> sMax = sr.readRawVarintLong()
                else -> sr.skipField(tag.wireType)
            }
        }
        assertEquals("file:///workspace/demo/src/App.kt", sUri)
        assertEquals("conv-demo-01", sConv)
        assertTrue(sInit)
        assertEquals(10_485_760L, sMax)

        val inlinePayload = utf8Encode("fun main() {}")
        val tsBytes = ProtoWriter().apply { writeVarint(1, 1760000123L, writeIfZero = true) }.toBytes()
        val statRespBytes = ProtoWriter().apply {
            writeInt32(1, RemoteFileType.FILE)
            writeMessage(2, tsBytes)
            writeString(3, "file:///workspace/demo/src/App.kt")
            writeVarint(4, inlinePayload.size.toLong())
            writeBytes(5, inlinePayload)
        }.toBytes()
        val decodedStat = AgentCodec.decodeStatUriResponse(statRespBytes)
        assertEquals(RemoteFileType.FILE, decodedStat.fileType)
        assertEquals(1760000123L, decodedStat.modTimeSec)
        assertEquals("file:///workspace/demo/src/App.kt", decodedStat.normalizedUri)
        assertTrue(decodedStat.hasInlineContent)
        assertEquals("fun main() {}", utf8Decode(decodedStat.inlineContent!!))

        val dirRespBytes = ProtoWriter().apply {
            writeInt32(1, RemoteFileType.DIRECTORY)
            writeString(3, "file:///workspace/demo/src")
        }.toBytes()
        val decodedDir = AgentCodec.decodeStatUriResponse(dirRespBytes)
        assertEquals(RemoteFileType.DIRECTORY, decodedDir.fileType)
        assertFalse(decodedDir.hasInlineContent)

        val readReq = AgentCodec.encodeReadFileRequest(
            uri = "file:///workspace/demo/pic.png",
            conversationId = "conv-demo-01",
            userInitiated = false,
            offset = 0L
        )
        val rr = ProtoReader(readReq)
        var rUri = ""
        var rConv = ""
        var seenOffset = false
        var rOffset = -1L
        while (rr.hasMore()) {
            val tag = rr.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> rUri = rr.readString()
                2 -> rConv = rr.readString()
                4 -> {
                    seenOffset = true
                    rOffset = rr.readRawVarintLong()
                }
                else -> rr.skipField(tag.wireType)
            }
        }
        assertEquals("file:///workspace/demo/pic.png", rUri)
        assertEquals("conv-demo-01", rConv)
        assertTrue(seenOffset)
        assertEquals(0L, rOffset)

        val readRespBytes = ProtoWriter().apply {
            writeBytes(1, byteArrayOf(0x89.toByte(), 0x50, 0x4E, 0x47))
            writeInt32(2, 17)
            writeBool(3, true)
        }.toBytes()
        val decodedRead = AgentCodec.decodeReadFileResponse(readRespBytes)
        assertEquals(4, decodedRead.content.size)
        assertEquals(17, decodedRead.languageEnum)
        assertTrue(decodedRead.truncated)
    }

    @Test
    fun userInput附件解析支持Media缩略图与旧版ImageData() {
        val pngMagicThumb = byteArrayOf(
            0x89.toByte(), 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A
        )
        val legacyImage = ProtoWriter().apply {
            writeString(1, "AQI=")
            writeString(2, "image/jpeg")
            writeString(3, "legacy_photo.jpg")
            writeString(4, "file:///workspace/demo/legacy_photo.jpg")
        }.toBytes()
        val modernMediaThumb = ProtoWriter().apply {
            writeString(1, "image/jpeg")
            writeString(4, "桌面实拍图")
            writeBytes(6, pngMagicThumb)
            writeString(9, "shot_01.jpg")
            writeString(25, "file:///workspace/demo/.user_uploaded/shot_01.jpg")
        }.toBytes()
        // 单独精确写入 Media field 7 float (little-endian)
        val audioMediaBytes = ByteArrayOutputStream().apply {
            val head = ProtoWriter().apply {
                writeString(1, "audio/wav")
                writeString(5, "file:///workspace/demo/.user_uploaded/voice_01.wav")
                writeString(9, "voice_01.wav")
            }.toBytes()
            write(head)
            write((7 shl 3) or WIRE_FIXED32)
            write(ByteBuffer.allocate(4).order(ByteOrder.LITTLE_ENDIAN).putFloat(12.4f).array())
        }.toByteArray()

        val userInputInner = ProtoWriter().apply {
            writeString(2, "请检查图片与语音")
            writeMessage(5, legacyImage)
            writeMessage(9, modernMediaThumb)
            writeMessage(9, audioMediaBytes)
        }.toBytes()
        val stepBytes = ProtoWriter().apply {
            writeInt32(4, CortexStepStatus.DONE)
            writeMessage(19, userInputInner)
        }.toBytes()

        val step = AgentCodec.decodeStep(ProtoReader(stepBytes), 3)
        assertEquals(StepVisualKind.USER_INPUT, step.kind)
        assertEquals(3, step.attachments.size)

        assertEquals("legacy_photo.jpg", step.attachments[0].displayName)
        assertTrue(step.attachments[0].thumbnailDataURL.startsWith("data:image/jpeg;base64,AQI="))

        assertEquals("shot_01.jpg", step.attachments[1].displayName)
        assertEquals("file:///workspace/demo/.user_uploaded/shot_01.jpg", step.attachments[1].uri)
        assertTrue(step.attachments[1].thumbnailDataURL.startsWith("data:image/png;base64,"))

        assertEquals("voice_01.wav", step.attachments[2].displayName)
        assertTrue(step.attachments[2].isAudio)
        assertEquals(12, step.attachments[2].durationSec)
    }

    @Test
    fun fileLink解析行号区间与工作区相对路径与盘符回退() {
        val parsedWin = parseFileLink(
            rawUrl = "file:///c%3A/Work/Demo%20App/src/MainScreen.kt#L120-L148",
            workspaceUri = "file:///C:/Work/Demo App"
        )
        assertEquals("file:///c%3A/Work/Demo%20App/src/MainScreen.kt", parsedWin.cleanUri)
        assertEquals("src/MainScreen.kt", parsedWin.displayPath)
        assertEquals("MainScreen.kt", parsedWin.fileName)
        assertEquals(120, parsedWin.startLine)
        assertEquals(148, parsedWin.endLine)

        val parsedSingleLine = parseFileLink(
            rawUrl = "app/build.gradle.kts#L42",
            workspaceUri = "file:///workspace/project"
        )
        assertEquals("file:///workspace/project/app/build.gradle.kts", parsedSingleLine.cleanUri)
        assertEquals("app/build.gradle.kts", parsedSingleLine.displayPath)
        assertEquals(42, parsedSingleLine.startLine)
        assertEquals(42, parsedSingleLine.endLine)

        val parsedPlusZh = parseFileLink(
            rawUrl = "file:///workspace/%E4%B8%AD%E6%96%87+doc.md"
        )
        assertEquals("/workspace/中文+doc.md", parsedPlusZh.displayPath)

        val variants = buildFallbackFileUriVariants("file:///c:/Work/App+1/Test File.kt")
        assertTrue(variants.contains("file:///c:/Work/App+1/Test File.kt"))
        assertTrue(variants.contains("file:///C:/Work/App+1/Test File.kt"))
        assertTrue(variants.contains("file:///c%3A/Work/App+1/Test File.kt"))
        assertTrue(variants.contains("file:///c:/Work/App+1/Test%20File.kt"))
    }

    @Test
    fun remoteFile分类识别源码Markdown图片与二进制() {
        val ktRes = classifyRemoteFileContent("Controller.kt", "", utf8Encode("class Controller {}"))
        assertEquals(RemoteFileContentKind.TEXT, ktRes.first)
        assertEquals("kotlin", inferCodeLanguageFromFileName("Controller.kt"))

        val mdRes = classifyRemoteFileContent("README.md", "", utf8Encode("# 说明文档"))
        assertEquals(RemoteFileContentKind.MARKDOWN, mdRes.first)

        val pngBytes = byteArrayOf(0x89.toByte(), 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00)
        val imgRes = classifyRemoteFileContent("blob_without_ext", "", pngBytes)
        assertEquals(RemoteFileContentKind.IMAGE, imgRes.first)
        assertEquals("image/png", imgRes.second)

        val binBytes = byteArrayOf(0x7F, 0x45, 0x4C, 0x46, 0x00, 0x01)
        val binRes = classifyRemoteFileContent("unknown.dat", "", binBytes)
        assertEquals(RemoteFileContentKind.BINARY, binRes.first)
    }

    @Test
    fun revert与DeleteQueued编解码及当前轮次进度隔离() {
        // 1. GetRevertPreviewRequest / Response 往返（支持 -1 首步回退）
        val previewReq = AgentCodec.encodeGetRevertPreviewRequest("conv-demo-02", -1)
        val pr = ProtoReader(previewReq)
        var pCid = ""
        var pIdx = 99
        while (pr.hasMore()) {
            val tag = pr.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> pCid = pr.readString()
                2 -> pIdx = pr.readInt32()
                else -> pr.skipField(tag.wireType)
            }
        }
        assertEquals("conv-demo-02", pCid)
        assertEquals(-1, pIdx)

        val previewEntry = ProtoWriter().apply {
            writeString(1, "file:///workspace/demo/MainScreen.kt")
            writeInt32(3, 1)
        }.toBytes()
        val previewResp = ProtoWriter().apply {
            writeMessage(1, previewEntry)
        }.toBytes()
        val decodedPreview = AgentCodec.decodeGetRevertPreviewResponse(previewResp)
        assertEquals(1, decodedPreview.size)
        assertEquals("MainScreen.kt", decodedPreview[0].displayPath)
        assertEquals(1, decodedPreview[0].actionType)

        // 2. RevertToCascadeStepRequest（含 conversationOnly = true）
        val revertReq = AgentCodec.encodeRevertToCascadeStepRequest("conv-demo-02", 4, conversationOnly = true)
        val rr = ProtoReader(revertReq)
        var rCid = ""
        var rIdx = -99
        var rConvOnly = false
        while (rr.hasMore()) {
            val tag = rr.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> rCid = rr.readString()
                2 -> rIdx = rr.readInt32()
                6 -> rConvOnly = rr.readBool()
                else -> rr.skipField(tag.wireType)
            }
        }
        assertEquals("conv-demo-02", rCid)
        assertEquals(4, rIdx)
        assertTrue(rConvOnly)

        // 3. DeleteQueuedUserInputStepRequest
        val delQReq = AgentCodec.encodeDeleteQueuedUserInputStepRequest("conv-demo-02", 8)
        val dqr = ProtoReader(delQReq)
        var dqCid = ""
        var dqIdx = -1
        while (dqr.hasMore()) {
            val tag = dqr.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> dqCid = dqr.readString()
                2 -> dqIdx = dqr.readInt32()
                else -> dqr.skipField(tag.wireType)
            }
        }
        assertEquals("conv-demo-02", dqCid)
        assertEquals(8, dqIdx)

        // 4. ConversationStore 仅展示当前轮次进度，不回显上一轮已完成进度；且支持截断
        val store = ConversationStore()
        store.resetActiveSession("conv-demo-02")
        val s0 = top.pengyg.antiproxy.protocol.ConversationStep(
            stepIndex = 0,
            kind = StepVisualKind.USER_INPUT,
            status = CortexStepStatus.DONE,
            userText = "第一轮任务"
        )
        val s1 = top.pengyg.antiproxy.protocol.ConversationStep(
            stepIndex = 1,
            kind = StepVisualKind.CHECKLIST_UPDATE,
            status = CortexStepStatus.DONE,
            checklistItems = listOf(
                top.pengyg.antiproxy.protocol.ChecklistStepItem("旧步骤 1", ChecklistStatus.DONE),
                top.pengyg.antiproxy.protocol.ChecklistStepItem("旧步骤 2", ChecklistStatus.DONE)
            )
        )
        val s2 = top.pengyg.antiproxy.protocol.ConversationStep(
            stepIndex = 2,
            kind = StepVisualKind.FOCUS_UPDATE,
            status = CortexStepStatus.DONE,
            focusText = "旧轮次焦点"
        )
        val u1 = top.pengyg.antiproxy.protocol.AgentStateUpdateData(
            conversationId = "conv-demo-02",
            stepsUpdate = top.pengyg.antiproxy.protocol.StepsUpdateData(
                indices = mutableListOf(0, 1, 2),
                steps = mutableListOf(s0, s1, s2),
                totalLength = 3
            )
        )
        store.applyAgentStateUpdate(u1)
        assertEquals(2, store.getLatestChecklist().size)
        assertEquals("旧轮次焦点", store.getLatestFocusText())

        // 发送新一轮消息后，上一轮已完成进度必须清零不再显示
        val s3 = top.pengyg.antiproxy.protocol.ConversationStep(
            stepIndex = 3,
            kind = StepVisualKind.USER_INPUT,
            status = CortexStepStatus.DONE,
            userText = "第二轮新问题"
        )
        val u2 = top.pengyg.antiproxy.protocol.AgentStateUpdateData(
            conversationId = "conv-demo-02",
            stepsUpdate = top.pengyg.antiproxy.protocol.StepsUpdateData(
                indices = mutableListOf(3),
                steps = mutableListOf(s3),
                totalLength = 4
            )
        )
        store.applyAgentStateUpdate(u2)
        assertTrue(store.getLatestChecklist().isEmpty())
        assertEquals("", store.getLatestFocusText())

        // 撤回到第 3 步之前（保留 <= 2）
        store.truncateAfterStepIndex(2)
        assertEquals(3, store.getOrderedSteps().size)
        assertEquals(2, store.getLatestChecklist().size)
    }
}
