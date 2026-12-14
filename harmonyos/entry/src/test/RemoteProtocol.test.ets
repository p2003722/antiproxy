import { describe, it, expect } from '@ohos/hypium';
import {
  ProtoReader,
  ProtoWriter,
  WIRE_FIXED32,
  WIRE_FIXED64,
  WIRE_LENGTH_DELIMITED,
  WIRE_VARINT,
  base64Decode,
  base64Encode,
  utf8Decode,
  utf8Encode
} from '../main/ets/protocol/ProtoWire';
import {
  BoqStreamJsonParser,
  BoqStreamStatus,
  CONNECT_FLAG_DATA,
  CONNECT_FLAG_END_STREAM,
  ConnectFrameDecoder,
  ProxyCommandDecoded,
  Utf8StreamDecoder,
  buildGoogleFirstPartyAuthHeader,
  buildListInstancesBody,
  buildProxyCommandBody,
  encodeConnectFrame,
  extractCookieValue,
  parseConnectEndError,
  parseListInstancesResponse,
  parseProxyCommandResponse,
  sha1Hex
} from '../main/ets/protocol/BoqCodec';
import {
  CascadeRunStatus,
  CortexStepStatus,
  PendingInteractionInfo,
  RemoteModelOption,
  UploadedMediaRef
} from '../main/ets/protocol/AgentModels';
import {
  AgentCodec,
  RPC_GET_STATUS
} from '../main/ets/protocol/AgentCodec';
import { ConversationStore } from '../main/ets/protocol/AgentStateReducer';

function concatByteArrays(parts: Uint8Array[]): Uint8Array {
  let total = 0;
  for (let i = 0; i < parts.length; i++) {
    total += parts[i].length;
  }
  const out = new Uint8Array(total);
  let offset = 0;
  for (let i = 0; i < parts.length; i++) {
    out.set(parts[i], offset);
    offset += parts[i].length;
  }
  return out;
}

function encodeVarintRaw(value: number): Uint8Array {
  const bytes: number[] = [];
  let v = value >>> 0;
  while (v >= 0x80) {
    bytes.push((v & 0x7f) | 0x80);
    v = v >>> 7;
  }
  bytes.push(v);
  return new Uint8Array(bytes);
}

function makeFieldTag(fieldNumber: number, wireType: number): Uint8Array {
  return encodeVarintRaw(((fieldNumber << 3) | wireType) >>> 0);
}

function makeFloat32Field(fieldNumber: number, val: number): Uint8Array {
  const buf = new ArrayBuffer(4);
  new DataView(buf).setFloat32(0, val, true);
  return concatByteArrays([makeFieldTag(fieldNumber, WIRE_FIXED32), new Uint8Array(buf)]);
}

function makeFloat64Field(fieldNumber: number, val: number): Uint8Array {
  const buf = new ArrayBuffer(8);
  new DataView(buf).setFloat64(0, val, true);
  return concatByteArrays([makeFieldTag(fieldNumber, WIRE_FIXED64), new Uint8Array(buf)]);
}

function makeTimestampBytes(seconds: number): Uint8Array {
  const w = new ProtoWriter();
  w.writeVarint(1, seconds, true);
  return w.toBytes();
}

function makeDurationBytes(seconds: number): Uint8Array {
  const w = new ProtoWriter();
  w.writeVarint(1, seconds, true);
  return w.toBytes();
}

export default function remoteProtocolTest() {
  describe('RemoteProtocolTest', () => {
    it('ProtoWire_全类型编解码与多字节字符', 0, () => {
      // 1. UTF-8 中文与 4 字节 Emoji / 组合 Emoji 无损往返
      const sampleText = '你好Antigravity🚀测试👨‍👩‍👧!';
      const utf8Bytes = utf8Encode(sampleText);
      expect(utf8Decode(utf8Bytes)).assertEqual(sampleText);

      // 2. Base64 余数为 0/1/2 的情况校验
      const rawA = new Uint8Array([0, 255, 65, 66]);
      const decodedA = base64Decode(base64Encode(rawA));
      expect(decodedA.length).assertEqual(4);
      expect(decodedA[0]).assertEqual(0);
      expect(decodedA[1]).assertEqual(255);
      expect(decodedA[2]).assertEqual(65);
      expect(decodedA[3]).assertEqual(66);
      expect(utf8Decode(base64Decode(base64Encode(utf8Bytes)))).assertEqual(sampleText);

      // 3. ProtoWriter + ProtoReader 各类标量、负 varint、packed varint、fixed32/64 与 skipField
      const w = new ProtoWriter();
      w.writeInt32(1, 42);
      w.writeInt32(2, -80);
      w.writeBool(3, true);
      w.writeBool(4, false, true);
      w.writeString(9, 'tail-ok');

      // 构造 packed field 5: [0, 3, 128, 999] 与 non-packed field 5: [5]
      const packedPayload = concatByteArrays([
        encodeVarintRaw(0),
        encodeVarintRaw(3),
        encodeVarintRaw(128),
        encodeVarintRaw(999)
      ]);
      const extraFields = concatByteArrays([
        makeFieldTag(5, WIRE_LENGTH_DELIMITED),
        encodeVarintRaw(packedPayload.length),
        packedPayload,
        makeFieldTag(5, WIRE_VARINT),
        encodeVarintRaw(5),
        makeFloat32Field(6, 0.75),
        makeFloat64Field(7, 123.5),
        makeFieldTag(88, WIRE_LENGTH_DELIMITED),
        encodeVarintRaw(3),
        new Uint8Array([1, 2, 3])
      ]);

      const combined = concatByteArrays([w.toBytes(), extraFields]);
      const r = new ProtoReader(combined);

      let f1 = 0;
      let f2 = 0;
      let f3 = false;
      let f4Seen = false;
      let f4Val = true;
      const f5: number[] = [];
      let f6 = 0;
      let f7 = 0;
      let f9 = '';

      while (r.hasMore()) {
        const tag = r.readTag();
        if (!tag) {
          break;
        }
        switch (tag.fieldNumber) {
          case 1:
            f1 = r.readInt32();
            break;
          case 2:
            f2 = r.readInt32();
            break;
          case 3:
            f3 = r.readBool();
            break;
          case 4:
            f4Seen = true;
            f4Val = r.readBool();
            break;
          case 5:
            r.readPackedVarints(tag.wireType, f5);
            break;
          case 6:
            f6 = r.readFloat();
            break;
          case 7:
            f7 = r.readDouble();
            break;
          case 9:
            f9 = r.readString();
            break;
          default:
            r.skipField(tag.wireType);
            break;
        }
      }

      expect(f1).assertEqual(42);
      expect(f2).assertEqual(-80);
      expect(f3).assertEqual(true);
      expect(f4Seen).assertEqual(true);
      expect(f4Val).assertEqual(false);
      expect(f5.length).assertEqual(5);
      expect(f5[0]).assertEqual(0);
      expect(f5[2]).assertEqual(128);
      expect(f5[3]).assertEqual(999);
      expect(f5[4]).assertEqual(5);
      expect(Math.abs(f6 - 0.75) < 1e-6).assertEqual(true);
      expect(Math.abs(f7 - 123.5) < 1e-9).assertEqual(true);
      expect(f9).assertEqual('tail-ok');
    });

    it('BoqCodec_ListInstances与ProxyCommand编解码', 0, () => {
      expect(buildListInstancesBody()).assertEqual('[]');

      const rawListResp =
        ")]}'\n" +
        '[[["uuid-alpha-1",["Mac Studio M4","2.40.1",true,false],1,[1760000100,0]],' +
        '["uuid-beta-2",["","",false,true],2,["1760000200"]]]]';
      const instances = parseListInstancesResponse(rawListResp);
      expect(instances.length).assertEqual(2);
      expect(instances[0].uuid).assertEqual('uuid-alpha-1');
      expect(instances[0].name).assertEqual('Mac Studio M4');
      expect(instances[0].version).assertEqual('2.40.1');
      expect(instances[0].supportsChunking).assertEqual(true);
      expect(instances[0].webrtcMeshReady).assertEqual(false);
      expect(instances[0].status).assertEqual(1);
      expect(instances[0].lastUpdatedSec).assertEqual(1760000100);

      expect(instances[1].name).assertEqual('主机-uuid-b');
      expect(instances[1].webrtcMeshReady).assertEqual(true);
      expect(instances[1].status).assertEqual(2);
      expect(instances[1].lastUpdatedSec).assertEqual(1760000200);

      const reqBody = buildProxyCommandBody(
        'uuid-alpha-1',
        RPC_GET_STATUS,
        new Uint8Array([1, 2, 3]),
        true,
        'AntigravityHarmonyTest/1.0'
      );
      const parsedReq = JSON.parse(reqBody) as Object[];
      expect(parsedReq.length).assertEqual(4);
      expect(parsedReq[0] as string).assertEqual('uuid-alpha-1');
      expect(parsedReq[1] as string).assertEqual(RPC_GET_STATUS);
      expect(parsedReq[2] as string).assertEqual('AQID');
      const streamHeaders = parsedReq[3] as string[][];
      expect(streamHeaders.length).assertEqual(2);
      expect(streamHeaders[0][0]).assertEqual('x-is-streaming');
      expect(streamHeaders[0][1]).assertEqual('true');
      expect(streamHeaders[1][0]).assertEqual('x-jetski-remote-control-user-agent');

      const unaryReqBody = buildProxyCommandBody(
        'uuid-alpha-1',
        RPC_GET_STATUS,
        new Uint8Array([1, 2, 3]),
        false,
        'AntigravityHarmonyTest/1.0'
      );
      const parsedUnaryReq = JSON.parse(unaryReqBody) as Object[];
      const unaryHeaders = parsedUnaryReq[3] as string[][];
      expect(unaryHeaders.length).assertEqual(3);
      expect(unaryHeaders[0][0]).assertEqual('content-type');
      expect(unaryHeaders[0][1]).assertEqual('application/proto');
      expect(unaryHeaders[1][0]).assertEqual('x-is-streaming');
      expect(unaryHeaders[1][1]).assertEqual('false');

      const unaryResp = ")]}'\n[\"AQID\",[[\"x-server\",\"boq-relay\"]]]";
      const decodedUnary = parseProxyCommandResponse(unaryResp);
      expect(decodedUnary.payload.length).assertEqual(3);
      expect(decodedUnary.payload[0]).assertEqual(1);
      expect(decodedUnary.payload[2]).assertEqual(3);
      expect(decodedUnary.headers.length).assertEqual(1);
      expect(decodedUnary.headers[0].key).assertEqual('x-server');
      expect(decodedUnary.headers[0].value).assertEqual('boq-relay');
    });

    it('ConnectFrameDecoder_半包粘包与EndStream错误解析', 0, () => {
      const frame1 = encodeConnectFrame(utf8Encode('hello-connect'), CONNECT_FLAG_DATA);
      const endJson = '{"error":{"code":"permission_denied","message":"需要重新登录"}}';
      const frame2 = encodeConnectFrame(utf8Encode(endJson), CONNECT_FLAG_END_STREAM);
      const joined = concatByteArrays([frame1, frame2]);

      const decoder = new ConnectFrameDecoder();
      const firstSplit = decoder.push(joined.slice(0, 3));
      expect(firstSplit.length).assertEqual(0);

      const secondSplit = decoder.push(joined.slice(3, 7));
      expect(secondSplit.length).assertEqual(0);

      const finalSplit = decoder.push(joined.slice(7));
      expect(finalSplit.length).assertEqual(2);
      expect(finalSplit[0].flags).assertEqual(CONNECT_FLAG_DATA);
      expect(utf8Decode(finalSplit[0].payload)).assertEqual('hello-connect');

      expect(finalSplit[1].flags).assertEqual(CONNECT_FLAG_END_STREAM);
      const errMsg = parseConnectEndError(finalSplit[1].payload);
      expect(errMsg).assertEqual('permission_denied: 需要重新登录');
      expect(parseConnectEndError(utf8Encode('{}'))).assertEqual(null);
    });

    it('BoqStreamJsonParser_防XSSI前缀_UTF8跨块与渐进状态流', 0, () => {
      // 测试 Utf8StreamDecoder 在 4 字节 Emoji 中间被强行切断时的缓存合并能力
      const emojiBytes = utf8Encode('前端🚀结束');
      const utf8Stream = new Utf8StreamDecoder();
      let assembled = '';
      // '前端' 占 6 字节，'🚀' 占 4 字节 (idx 6..9)，在 idx 8 切断 Emoji
      assembled += utf8Stream.push(emojiBytes.slice(0, 8));
      assembled += utf8Stream.push(emojiBytes.slice(8));
      assembled += utf8Stream.flush();
      expect(assembled).assertEqual('前端🚀结束');

      // 测试 BoqStreamJsonParser 渐进解析与末尾状态上报
      const frames: ProxyCommandDecoded[] = [];
      const statuses: BoqStreamStatus[] = [];
      const parser = new BoqStreamJsonParser(
        (decoded: ProxyCommandDecoded) => {
          frames.push(decoded);
        },
        (status: BoqStreamStatus) => {
          statuses.push(status);
        }
      );

      const payload1B64 = base64Encode(utf8Encode('第一帧内容🚀'));
      const payload2B64 = base64Encode(utf8Encode('第二帧内容'));
      const fullStream =
        ")]}'\n[[" +
        `["${payload1B64}",[["x-step","1"],["x-note","quoted\\"text"]]],` +
        `["${payload2B64}",[]]` +
        '],[0,"",[]]]';

      const streamBytes = utf8Encode(fullStream);
      // 逐小片 (5 字节步长) 推送，并校验首帧未等流结束即实时触发回调
      const firstFrameEndApprox = fullStream.indexOf(']]]') + 2;
      let checkedMidway = false;
      for (let off = 0; off < streamBytes.length; off += 5) {
        parser.pushBytes(streamBytes.slice(off, Math.min(off + 5, streamBytes.length)));
        if (!checkedMidway && off > firstFrameEndApprox && off < streamBytes.length - 10) {
          expect(frames.length >= 1).assertEqual(true);
          checkedMidway = true;
        }
      }
      parser.finish();

      expect(frames.length).assertEqual(2);
      expect(utf8Decode(frames[0].payload)).assertEqual('第一帧内容🚀');
      expect(frames[0].headers.length).assertEqual(2);
      expect(frames[0].headers[1].value).assertEqual('quoted"text');
      expect(utf8Decode(frames[1].payload)).assertEqual('第二帧内容');
      expect(statuses.length).assertEqual(1);
      expect(statuses[0].code).assertEqual(0);

      // 测试当服务端在帧数组位置直接返回异常状态元组 [13, "internal error", []]
      const errStatuses: BoqStreamStatus[] = [];
      const errParser = new BoqStreamJsonParser(
        (_: ProxyCommandDecoded) => {},
        (s: BoqStreamStatus) => {
          errStatuses.push(s);
        }
      );
      errParser.pushText(")]}'\n[[[13,\"internal error\",[]]],[13,\"internal error\",[]]]");
      errParser.finish();
      expect(errStatuses.length).assertEqual(2);
      expect(errStatuses[0].code).assertEqual(13);
      expect(errStatuses[0].message).assertEqual('internal error');
    });

    it('AgentCodec_GetUserStatus模型与配额解码', 0, () => {
      const moa1 = new ProtoWriter();
      moa1.writeInt32(1, 101);
      const model1 = new ProtoWriter();
      model1.writeString(1, 'Claude Sonnet 4.6');
      model1.writeMessage(2, moa1.toBytes());
      model1.writeBool(4, false, true);
      model1.writeBool(5, true);
      model1.writeBool(11, true);
      model1.writeString(14, '均衡编程模型');
      model1.writeMessage(15, makeFloat32Field(1, 0.75));
      model1.writeString(21, 'claude-sonnet-4-6');

      const moa2 = new ProtoWriter();
      moa2.writeInt32(2, 5);
      const model2 = new ProtoWriter();
      model2.writeString(1, 'Gemini Flash');
      model2.writeMessage(2, moa2.toBytes());
      model2.writeBool(4, true);
      model2.writeBool(5, false, true);
      model2.writeString(21, 'gemini-flash');

      const overrideCfg = new ProtoWriter();
      overrideCfg.writeMessage(1, model1.toBytes());
      overrideCfg.writeMessage(1, model2.toBytes());

      const defaultModel = new ProtoWriter();
      defaultModel.writeString(1, 'Old Default Model');
      const defaultCfg = new ProtoWriter();
      defaultCfg.writeMessage(1, defaultModel.toBytes());

      const userStatus = new ProtoWriter();
      userStatus.writeBool(1, true);
      userStatus.writeString(3, '测试用户');
      userStatus.writeString(7, 'tester@antigravity.dev');
      userStatus.writeMessage(33, defaultCfg.toBytes());
      userStatus.writeMessage(40, overrideCfg.toBytes());

      const resp = new ProtoWriter();
      resp.writeMessage(1, userStatus.toBytes());

      const decoded = AgentCodec.decodeGetUserStatusResponse(resp.toBytes());
      expect(decoded.isPro).assertEqual(true);
      expect(decoded.name).assertEqual('测试用户');
      expect(decoded.email).assertEqual('tester@antigravity.dev');
      expect(decoded.models.length).assertEqual(2);
      expect(decoded.models[0].label).assertEqual('Claude Sonnet 4.6');
      expect(decoded.models[0].modelId).assertEqual('claude-sonnet-4-6');
      expect(decoded.models[0].modelEnum).assertEqual(101);
      expect(decoded.models[0].isRecommended).assertEqual(true);
      expect(decoded.models[0].supportsImages).assertEqual(true);
      expect(Math.abs(decoded.models[0].remainingFraction - 0.75) < 1e-6).assertEqual(true);
      expect(decoded.models[1].aliasEnum).assertEqual(5);
      expect(decoded.models[1].disabled).assertEqual(true);
      expect(decoded.models[1].supportsImages).assertEqual(false);
    });

    it('JetboxSubscribeToSummaries与ConversationStore排序删除归并', 0, () => {
      const ws1 = new ProtoWriter();
      ws1.writeString(1, 'file:///workspace/alpha');
      ws1.writeString(4, 'main');

      const sum1 = new ProtoWriter();
      sum1.writeString(1, '修复连接模块');
      sum1.writeVarint(2, 4);
      sum1.writeMessage(3, makeTimestampBytes(1000));
      sum1.writeString(4, 'traj-1');
      sum1.writeInt32(5, CascadeRunStatus.IDLE);
      sum1.writeMessage(7, makeTimestampBytes(900));
      sum1.writeMessage(8, new Uint8Array([8, 1]));
      sum1.writeMessage(9, ws1.toBytes());

      const entry1 = new ProtoWriter();
      entry1.writeString(1, 'c1');
      entry1.writeMessage(2, sum1.toBytes());

      const sum2 = new ProtoWriter();
      sum2.writeString(1, '实现原生工作台');
      sum2.writeVarint(2, 10);
      sum2.writeMessage(3, makeTimestampBytes(2000));
      sum2.writeInt32(5, CascadeRunStatus.RUNNING);
      sum2.writeBool(30, true);

      const entry2 = new ProtoWriter();
      entry2.writeString(1, 'c2');
      entry2.writeMessage(2, sum2.toBytes());

      const batch1Proto = new ProtoWriter();
      batch1Proto.writeMessage(1, entry1.toBytes());
      batch1Proto.writeMessage(1, entry2.toBytes());

      const store = new ConversationStore();
      const batch1 = AgentCodec.decodeSubscribeSummariesResponse(batch1Proto.toBytes());
      const sorted1 = store.applySummariesUpdate(batch1.updates, batch1.deletes);

      expect(sorted1.length).assertEqual(2);
      expect(sorted1[0].cascadeId).assertEqual('c2');
      expect(sorted1[0].hasRunningSubagents).assertEqual(true);
      expect(sorted1[1].cascadeId).assertEqual('c1');
      expect(sorted1[1].workspaceName).assertEqual('alpha');
      expect(sorted1[1].branchName).assertEqual('main');
      expect(sorted1[1].waitingCount).assertEqual(1);

      // 第二批：更新 c1 时间戳并删除 c2
      const sum1Updated = new ProtoWriter();
      sum1Updated.writeString(1, '修复连接模块（已完成）');
      sum1Updated.writeMessage(3, makeTimestampBytes(3000));
      sum1Updated.writeInt32(5, CascadeRunStatus.IDLE);

      const entry1Updated = new ProtoWriter();
      entry1Updated.writeString(1, 'c1');
      entry1Updated.writeMessage(2, sum1Updated.toBytes());

      const batch2Proto = new ProtoWriter();
      batch2Proto.writeMessage(1, entry1Updated.toBytes());
      batch2Proto.writeString(2, 'c2');

      const batch2 = AgentCodec.decodeSubscribeSummariesResponse(batch2Proto.toBytes());
      const sorted2 = store.applySummariesUpdate(batch2.updates, batch2.deletes);

      expect(sorted2.length).assertEqual(1);
      expect(sorted2[0].cascadeId).assertEqual('c1');
      expect(sorted2[0].lastModifiedSec).assertEqual(3000);
      expect(sorted2[0].summary).assertEqual('修复连接模块（已完成）');
    });

    it('StreamAgentStateUpdates与ConversationStore稀疏步及待审批归并', 0, () => {
      // 构造 Step 0: user_input
      const userInput = new ProtoWriter();
      userInput.writeString(2, '请检查构建');
      userInput.writeMessage(5, new Uint8Array([8, 1]));
      userInput.writeMessage(9, new Uint8Array([8, 1]));
      const step0 = new ProtoWriter();
      step0.writeInt32(4, CortexStepStatus.DONE);
      step0.writeMessage(19, userInput.toBytes());

      // 构造 Step 2: planner_response
      const toolCall = new ProtoWriter();
      toolCall.writeString(2, 'read_file');
      const planner = new ProtoWriter();
      planner.writeString(3, '分析依赖树...');
      planner.writeMessage(7, toolCall.toBytes());
      planner.writeString(8, '已完成依赖分析。');
      planner.writeMessage(11, makeDurationBytes(4));
      const step2 = new ProtoWriter();
      step2.writeInt32(4, CortexStepStatus.DONE);
      step2.writeMessage(20, planner.toBytes());

      // 构造 Step 3: run_command WAITING
      const runCmd = new ProtoWriter();
      runCmd.writeString(25, 'npm test');
      const reqCmdInner = new ProtoWriter();
      reqCmdInner.writeString(1, 'npm test');
      const reqInter3 = new ProtoWriter();
      reqInter3.writeMessage(3, reqCmdInner.toBytes());
      const step3 = new ProtoWriter();
      step3.writeInt32(4, CortexStepStatus.WAITING);
      step3.writeMessage(28, runCmd.toBytes());
      step3.writeMessage(56, reqInter3.toBytes());

      // 构造 Step 5: code_action DONE
      const permSpec5 = new ProtoWriter();
      permSpec5.writeString(1, '/src/app.ets');
      const diffStats5 = new ProtoWriter();
      diffStats5.writeInt32(1, 18);
      diffStats5.writeInt32(2, 5);
      const codeAct = new ProtoWriter();
      codeAct.writeString(8, '优化主循环');
      codeAct.writeMessage(25, permSpec5.toBytes());
      codeAct.writeMessage(28, diffStats5.toBytes());
      const step5 = new ProtoWriter();
      step5.writeInt32(4, CortexStepStatus.DONE);
      step5.writeMessage(10, codeAct.toBytes());

      // 构造 sparse indices=[0, 2, 3, 5] 与 pageBounds=(-80, 12)
      const packedIndices = concatByteArrays([
        encodeVarintRaw(0),
        encodeVarintRaw(2),
        encodeVarintRaw(3),
        encodeVarintRaw(5)
      ]);
      const pageBounds = new ProtoWriter();
      pageBounds.writeInt32(1, -80, true);
      pageBounds.writeInt32(2, 12, true);

      const stepsUpdate = new ProtoWriter();
      const packedHeader = concatByteArrays([
        makeFieldTag(1, WIRE_LENGTH_DELIMITED),
        encodeVarintRaw(packedIndices.length),
        packedIndices
      ]);
      stepsUpdate.writeMessage(2, step0.toBytes());
      stepsUpdate.writeMessage(2, step2.toBytes());
      stepsUpdate.writeMessage(2, step3.toBytes());
      stepsUpdate.writeMessage(2, step5.toBytes());
      stepsUpdate.writeVarint(3, 12);
      stepsUpdate.writeMessage(4, pageBounds.toBytes());
      const stepsUpdateBytes = concatByteArrays([packedHeader, stepsUpdate.toBytes()]);

      // 构造 waiting_steps 中的 Step 4 (file_permission)
      const fp4 = new ProtoWriter();
      fp4.writeString(1, '/etc/hosts');
      fp4.writeBool(2, false, true);
      fp4.writeString(3, '读取本地域名映射');
      const reqInter4 = new ProtoWriter();
      reqInter4.writeMessage(19, fp4.toBytes());
      const step4 = new ProtoWriter();
      step4.writeInt32(4, CortexStepStatus.WAITING);
      step4.writeMessage(56, reqInter4.toBytes());
      const waitingEntry4 = new ProtoWriter();
      waitingEntry4.writeMessage(1, step4.toBytes());
      waitingEntry4.writeVarint(2, 4);

      const trajUpdate = new ProtoWriter();
      trajUpdate.writeMessage(1, stepsUpdateBytes);
      trajUpdate.writeMessage(9, waitingEntry4.toBytes());

      const stateUpdate = new ProtoWriter();
      stateUpdate.writeString(1, 'cid-1');
      stateUpdate.writeString(2, 'traj-9');
      stateUpdate.writeInt32(3, CascadeRunStatus.RUNNING);
      stateUpdate.writeMessage(7, trajUpdate.toBytes());

      const streamResp = new ProtoWriter();
      streamResp.writeMessage(1, stateUpdate.toBytes());

      const decodedUpdate = AgentCodec.decodeStreamAgentStateResponse(streamResp.toBytes());
      expect(decodedUpdate !== null).assertEqual(true);
      if (decodedUpdate === null) {
        return;
      }

      const store = new ConversationStore();
      store.resetActiveSession('cid-1');
      store.applyAgentStateUpdate(decodedUpdate);

      expect(store.trajectoryId).assertEqual('traj-9');
      expect(store.runStatus).assertEqual(CascadeRunStatus.RUNNING);
      expect(store.totalLength).assertEqual(12);
      expect(store.pageStart).assertEqual(-80);
      expect(store.pageEnd).assertEqual(12);

      const ordered = store.getOrderedSteps();
      expect(ordered.length).assertEqual(5);
      expect(ordered[0].stepIndex).assertEqual(0);
      expect(ordered[1].stepIndex).assertEqual(2);
      expect(ordered[2].stepIndex).assertEqual(3);
      expect(ordered[3].stepIndex).assertEqual(4);
      expect(ordered[4].stepIndex).assertEqual(5);

      expect(ordered[0].userText).assertEqual('请检查构建');
      expect(ordered[0].attachmentCount).assertEqual(2);
      expect(ordered[1].thinkingText).assertEqual('分析依赖树...');
      expect(ordered[1].responseText).assertEqual('已完成依赖分析。');
      expect(ordered[1].thinkingDurationSec).assertEqual(4);
      expect(ordered[1].toolCallNames.length).assertEqual(1);
      expect(ordered[1].toolCallNames[0]).assertEqual('read_file');
      expect(ordered[4].editInstruction).assertEqual('优化主循环');
      expect(ordered[4].editTargetUri).assertEqual('/src/app.ets');
      expect(ordered[4].editAdditions).assertEqual(18);
      expect(ordered[4].editDeletions).assertEqual(5);

      const waiting = store.getWaitingInteractions();
      expect(waiting.length).assertEqual(2);
      expect(waiting[0].kind).assertEqual('run_command');
      expect(waiting[0].stepIndex).assertEqual(3);
      expect(waiting[0].proposedCommand).assertEqual('npm test');
      expect(waiting[1].kind).assertEqual('file_permission');
      expect(waiting[1].stepIndex).assertEqual(4);
      expect(waiting[1].targetPath).assertEqual('/etc/hosts');

      // 校验非活跃会话的增量包被正确忽略
      const otherStateUpdate = new ProtoWriter();
      otherStateUpdate.writeString(1, 'cid-other');
      otherStateUpdate.writeString(2, 'traj-wrong');
      const otherResp = new ProtoWriter();
      otherResp.writeMessage(1, otherStateUpdate.toBytes());
      const otherDecoded = AgentCodec.decodeStreamAgentStateResponse(otherResp.toBytes());
      if (otherDecoded !== null) {
        store.applyAgentStateUpdate(otherDecoded);
      }
      expect(store.trajectoryId).assertEqual('traj-9');
    });

    it('SendUserCascadeMessage与SaveMediaAsArtifact编解码', 0, () => {
      const saveReqBytes = AgentCodec.encodeSaveMediaAsArtifactRequest(
        'image/png',
        new Uint8Array([137, 80, 78, 71]),
        'shot.png'
      );
      const saveReqReader = new ProtoReader(saveReqBytes);
      let mime = '';
      let inlineLen = 0;
      let dispName = '';
      while (saveReqReader.hasMore()) {
        const tag = saveReqReader.readTag();
        if (!tag) {
          break;
        }
        if (tag.fieldNumber === 1) {
          const mediaR = saveReqReader.readSubReader();
          while (mediaR.hasMore()) {
            const mt = mediaR.readTag();
            if (!mt) {
              break;
            }
            if (mt.fieldNumber === 1) {
              mime = mediaR.readString();
            } else if (mt.fieldNumber === 2) {
              inlineLen = mediaR.readBytes().length;
            } else if (mt.fieldNumber === 9) {
              dispName = mediaR.readString();
            } else {
              mediaR.skipField(mt.wireType);
            }
          }
        } else {
          saveReqReader.skipField(tag.wireType);
        }
      }
      expect(mime).assertEqual('image/png');
      expect(inlineLen).assertEqual(4);
      expect(dispName).assertEqual('shot.png');

      const saveResp = new ProtoWriter();
      saveResp.writeString(1, 'artifact://media/123');
      expect(AgentCodec.decodeSaveMediaAsArtifactResponse(saveResp.toBytes())).assertEqual('artifact://media/123');

      const modelOpt: RemoteModelOption = {
        label: 'Claude Sonnet 4.6',
        modelId: 'claude-sonnet-4-6',
        modelEnum: 101,
        aliasEnum: 0,
        disabled: false,
        isRecommended: true,
        supportsImages: true,
        remainingFraction: 1,
        description: ''
      };
      const mediaRefs: UploadedMediaRef[] = [
        {
          uri: 'artifact://media/123',
          mimeType: 'image/png',
          displayName: 'shot.png'
        }
      ];

      const sendReqBytes = AgentCodec.encodeSendUserMessageRequest(
        'cid-1',
        '帮我看这张截图',
        modelOpt,
        mediaRefs,
        'client-msg-99'
      );
      const sendReader = new ProtoReader(sendReqBytes);
      let cascadeId = '';
      let msgText = '';
      let clientMsgId = '';
      let foundModelEnum = 0;
      let foundModelId = '';
      let foundMediaUri = '';

      while (sendReader.hasMore()) {
        const tag = sendReader.readTag();
        if (!tag) {
          break;
        }
        switch (tag.fieldNumber) {
          case 1:
            cascadeId = sendReader.readString();
            break;
          case 2: {
            const itemR = sendReader.readSubReader();
            const itTag = itemR.readTag();
            if (itTag && itTag.fieldNumber === 1) {
              msgText = itemR.readString();
            }
            break;
          }
          case 5: {
            const cfgR = sendReader.readSubReader();
            while (cfgR.hasMore()) {
              const ct = cfgR.readTag();
              if (!ct) {
                break;
              }
              if (ct.fieldNumber === 1) {
                const planR = cfgR.readSubReader();
                while (planR.hasMore()) {
                  const pt = planR.readTag();
                  if (!pt) {
                    break;
                  }
                  if (pt.fieldNumber === 1) {
                    foundModelEnum = planR.readInt32();
                  } else if (pt.fieldNumber === 28) {
                    foundModelId = planR.readString();
                  } else {
                    planR.skipField(pt.wireType);
                  }
                }
              } else {
                cfgR.skipField(ct.wireType);
              }
            }
            break;
          }
          case 14: {
            const mr = sendReader.readSubReader();
            while (mr.hasMore()) {
              const mrt = mr.readTag();
              if (!mrt) {
                break;
              }
              if (mrt.fieldNumber === 5) {
                foundMediaUri = mr.readString();
              } else {
                mr.skipField(mrt.wireType);
              }
            }
            break;
          }
          case 29:
            clientMsgId = sendReader.readString();
            break;
          default:
            sendReader.skipField(tag.wireType);
            break;
        }
      }

      expect(cascadeId).assertEqual('cid-1');
      expect(msgText).assertEqual('帮我看这张截图');
      expect(foundModelEnum).assertEqual(101);
      expect(foundModelId).assertEqual('claude-sonnet-4-6');
      expect(foundMediaUri).assertEqual('artifact://media/123');
      expect(clientMsgId).assertEqual('client-msg-99');
    });

    it('HandleCascadeUserInteraction显式false编码与GetTurnDiff编解码', 0, () => {
      const cmdInteraction: PendingInteractionInfo = {
        kind: 'run_command',
        stepIndex: 3,
        title: '命令审批',
        detail: 'rm -rf temp',
        proposedCommand: 'rm -rf temp',
        targetPath: '',
        reason: '',
        actionDescription: ''
      };

      const rejectBytes = AgentCodec.encodeHandleUserInteractionRequest(
        'cid-1',
        'traj-9',
        3,
        cmdInteraction,
        false,
        'echo safe'
      );

      const outerR = new ProtoReader(rejectBytes);
      let seenAllowField = false;
      let allowVal = true;
      let finalCmd = '';
      let parsedStepIdx = -1;

      while (outerR.hasMore()) {
        const tag = outerR.readTag();
        if (!tag) {
          break;
        }
        if (tag.fieldNumber === 2) {
          const innerR = outerR.readSubReader();
          while (innerR.hasMore()) {
            const it = innerR.readTag();
            if (!it) {
              break;
            }
            if (it.fieldNumber === 2) {
              parsedStepIdx = innerR.readRawVarintNumber();
            } else if (it.fieldNumber === 5) {
              const subR = innerR.readSubReader();
              while (subR.hasMore()) {
                const st = subR.readTag();
                if (!st) {
                  break;
                }
                if (st.fieldNumber === 1) {
                  seenAllowField = true;
                  allowVal = subR.readBool();
                } else if (st.fieldNumber === 3) {
                  finalCmd = subR.readString();
                } else {
                  subR.skipField(st.wireType);
                }
              }
            } else {
              innerR.skipField(it.wireType);
            }
          }
        } else {
          outerR.skipField(tag.wireType);
        }
      }

      expect(parsedStepIdx).assertEqual(3);
      expect(seenAllowField).assertEqual(true);
      expect(allowVal).assertEqual(false);
      expect(finalCmd).assertEqual('echo safe');

      // 测试 GetTurnDiff 请求与响应
      const diffReq = AgentCodec.encodeGetTurnDiffRequest('cid-1', 7);
      const diffReqR = new ProtoReader(diffReq);
      let diffCid = '';
      let diffStep = -1;
      while (diffReqR.hasMore()) {
        const t = diffReqR.readTag();
        if (!t) {
          break;
        }
        if (t.fieldNumber === 1) {
          diffCid = diffReqR.readString();
        } else if (t.fieldNumber === 2) {
          diffStep = diffReqR.readRawVarintNumber();
        } else {
          diffReqR.skipField(t.wireType);
        }
      }
      expect(diffCid).assertEqual('cid-1');
      expect(diffStep).assertEqual(7);

      const fileDiffData = new ProtoWriter();
      fileDiffData.writeInt32(1, 12);
      fileDiffData.writeInt32(2, 3);
      fileDiffData.writeString(3, 'old line\nkeep');
      fileDiffData.writeString(4, 'new line\nkeep\nadded');
      fileDiffData.writeBool(5, false, true);

      const fileEntry = new ProtoWriter();
      fileEntry.writeString(1, 'file:///repo/entry/Index.ets');
      fileEntry.writeMessage(2, fileDiffData.toBytes());

      const diffResp = new ProtoWriter();
      diffResp.writeMessage(1, fileEntry.toBytes());
      diffResp.writeInt32(2, 12);
      diffResp.writeInt32(3, 3);

      const decodedDiff = AgentCodec.decodeGetTurnDiffResponse(diffResp.toBytes(), 7);
      expect(decodedDiff.stepIndex).assertEqual(7);
      expect(decodedDiff.totalAdditions).assertEqual(12);
      expect(decodedDiff.totalDeletions).assertEqual(3);
      expect(decodedDiff.files.length).assertEqual(1);
      expect(decodedDiff.files[0].displayPath).assertEqual('Index.ets');
      expect(decodedDiff.files[0].originalContents).assertEqual('old line\nkeep');
      expect(decodedDiff.files[0].modifiedContents).assertEqual('new line\nkeep\nadded');
    });

    it('BoqCodec_SHA1与SAPISIDHASH第一方鉴权头生成', 0, () => {
      // RFC 3174 标准 SHA-1 测试向量
      expect(sha1Hex('')).assertEqual('da39a3ee5e6b4b0d3255bfef95601890afd80709');
      expect(sha1Hex('abc')).assertEqual('a9993e364706816aba3e25717850c26c9cd0d89d');
      expect(sha1Hex('abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq')).assertEqual(
        '84983e441c3bd26ebaae4aa1f95129e5e54670f1'
      );

      // Cookie 解析（保留内部 '='）与三方案 SAPISIDHASH 生成
      const rawCookie = 'SID=sid0; SAPISID=s0/val=; __Secure-1PAPISID=s1/val; __Secure-3PAPISID=s3/val';
      expect(extractCookieValue(rawCookie, 'SAPISID')).assertEqual('s0/val=');
      expect(extractCookieValue(rawCookie, 'NOT_EXIST')).assertEqual('');

      const ts = 1700000000;
      const cleanOrigin = 'https://antigravity.google.com';
      const expected =
        `SAPISIDHASH ${ts}_${sha1Hex(`${ts} s0/val= ${cleanOrigin}`)} ` +
        `SAPISID1PHASH ${ts}_${sha1Hex(`${ts} s1/val ${cleanOrigin}`)} ` +
        `SAPISID3PHASH ${ts}_${sha1Hex(`${ts} s3/val ${cleanOrigin}`)}`;

      expect(buildGoogleFirstPartyAuthHeader(rawCookie, 'https://antigravity.google.com/', ts)).assertEqual(expected);
      expect(buildGoogleFirstPartyAuthHeader('SID=only_sid', cleanOrigin, ts)).assertEqual('');
    });

    it('StreamAgentStateUpdatesRequest切片编码与NotifyUser步骤解码', 0, () => {
      // 1. 正区间 (20, 100) 应编码 field 3 = Slice(20, 100)，并强制附带 field 5/6 = Slice(0, 0)
      const reqWithBounds = AgentCodec.encodeStreamAgentStateRequest('cid-pos', 'sub-1', 20, 100);
      const r1 = new ProtoReader(reqWithBounds);
      let cid1 = '';
      let sub1 = '';
      let seenF3 = false;
      let f3Start = -1;
      let f3End = -1;
      let verbosity1 = 0;
      let seenF5 = false;
      let f5Start = -1;
      let f5End = -1;
      let seenF6 = false;
      let f6Start = -1;
      let f6End = -1;

      while (r1.hasMore()) {
        const tag = r1.readTag();
        if (!tag) {
          break;
        }
        switch (tag.fieldNumber) {
          case 1:
            cid1 = r1.readString();
            break;
          case 2:
            sub1 = r1.readString();
            break;
          case 3: {
            seenF3 = true;
            const sr = r1.readSubReader();
            while (sr.hasMore()) {
              const st = sr.readTag();
              if (!st) {
                break;
              }
              if (st.fieldNumber === 1) {
                f3Start = sr.readInt32();
              } else if (st.fieldNumber === 2) {
                f3End = sr.readInt32();
              } else {
                sr.skipField(st.wireType);
              }
            }
            break;
          }
          case 4:
            verbosity1 = r1.readInt32();
            break;
          case 5: {
            seenF5 = true;
            const sr = r1.readSubReader();
            while (sr.hasMore()) {
              const st = sr.readTag();
              if (!st) {
                break;
              }
              if (st.fieldNumber === 1) {
                f5Start = sr.readInt32();
              } else if (st.fieldNumber === 2) {
                f5End = sr.readInt32();
              } else {
                sr.skipField(st.wireType);
              }
            }
            break;
          }
          case 6: {
            seenF6 = true;
            const sr = r1.readSubReader();
            while (sr.hasMore()) {
              const st = sr.readTag();
              if (!st) {
                break;
              }
              if (st.fieldNumber === 1) {
                f6Start = sr.readInt32();
              } else if (st.fieldNumber === 2) {
                f6End = sr.readInt32();
              } else {
                sr.skipField(st.wireType);
              }
            }
            break;
          }
          default:
            r1.skipField(tag.wireType);
            break;
        }
      }

      expect(cid1).assertEqual('cid-pos');
      expect(sub1).assertEqual('sub-1');
      expect(seenF3).assertEqual(true);
      expect(f3Start).assertEqual(20);
      expect(f3End).assertEqual(100);
      expect(verbosity1).assertEqual(2);
      expect(seenF5).assertEqual(true);
      expect(f5Start).assertEqual(0);
      expect(f5End).assertEqual(0);
      expect(seenF6).assertEqual(true);
      expect(f6Start).assertEqual(0);
      expect(f6End).assertEqual(0);

      // 2. 未知或零区间 (0, 0) 应省略 field 3，但仍保留 field 5/6 = Slice(0, 0)
      const reqNoBounds = AgentCodec.encodeStreamAgentStateRequest('cid-zero', 'sub-2', 0, 0);
      const r2 = new ProtoReader(reqNoBounds);
      let seenF3Empty = false;
      let seenF5Empty = false;
      let seenF6Empty = false;
      while (r2.hasMore()) {
        const tag = r2.readTag();
        if (!tag) {
          break;
        }
        if (tag.fieldNumber === 3) {
          seenF3Empty = true;
        } else if (tag.fieldNumber === 5) {
          seenF5Empty = true;
        } else if (tag.fieldNumber === 6) {
          seenF6Empty = true;
        }
        r2.skipField(tag.wireType);
      }
      expect(seenF3Empty).assertEqual(false);
      expect(seenF5Empty).assertEqual(true);
      expect(seenF6Empty).assertEqual(true);

      // 3. CortexStepNotifyUser 同时含 review_absolute_uris (1) 与 notification_content (2)
      const notifyInner = new ProtoWriter();
      notifyInner.writeString(1, '/Users/dev/project/entry/src/main/ets/pages/Index.ets');
      notifyInner.writeString(2, '已完成协议栈修复，全部单元测试均已通过。');
      notifyInner.writeBool(3, false, true);

      const stepWriter = new ProtoWriter();
      stepWriter.writeInt32(4, CortexStepStatus.DONE);
      stepWriter.writeMessage(94, notifyInner.toBytes());

      const decodedNotifyStep = AgentCodec.decodeStep(new ProtoReader(stepWriter.toBytes()), 9);
      expect(decodedNotifyStep.stepIndex).assertEqual(9);
      expect(decodedNotifyStep.kind).assertEqual('planner_response');
      expect(decodedNotifyStep.responseText).assertEqual('已完成协议栈修复，全部单元测试均已通过。');
    });
  });
}
