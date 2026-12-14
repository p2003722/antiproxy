import {
  AgentStateUpdateData,
  ConversationStep,
  ConversationSummary,
  CortexStepStatus,
  createDefaultStep,
  PendingInteractionInfo,
  PermissionScope,
  RemoteModelOption,
  RemoteProjectInfo,
  StepsUpdateData,
  SummaryUpdatesBatch,
  TurnDiffData,
  TurnFileDiff,
  UploadedMediaRef,
  UserStatusInfo,
  WaitingStepEntry
} from './AgentModels';
import {
  ProtoReader,
  ProtoWriter,
  utf8Decode,
  WIRE_LENGTH_DELIMITED,
  WIRE_VARINT
} from './ProtoWire';

export const LS_RPC_PREFIX = '/exa.language_server_pb.LanguageServerService/';

export const RPC_GET_STATUS = `${LS_RPC_PREFIX}GetStatus`;
export const RPC_READ_PROJECTS = `${LS_RPC_PREFIX}ReadProjects`;
export const RPC_GET_USER_STATUS = `${LS_RPC_PREFIX}GetUserStatus`;
export const RPC_SUBSCRIBE_SUMMARIES = `${LS_RPC_PREFIX}JetboxSubscribeToSummaries`;
export const RPC_SUBSCRIBE_STATE = `${LS_RPC_PREFIX}JetboxSubscribeToState`;
export const RPC_STREAM_AGENT_STATE = `${LS_RPC_PREFIX}StreamAgentStateUpdates`;
export const RPC_REQUEST_AGENT_PAGE = `${LS_RPC_PREFIX}RequestAgentStatePageUpdate`;
export const RPC_GET_CASCADE_TRAJECTORY = `${LS_RPC_PREFIX}GetCascadeTrajectory`;
export const RPC_START_CASCADE = `${LS_RPC_PREFIX}StartCascade`;
export const RPC_SEND_USER_MESSAGE = `${LS_RPC_PREFIX}SendUserCascadeMessage`;
export const RPC_CANCEL_CASCADE = `${LS_RPC_PREFIX}CancelCascadeInvocation`;
export const RPC_HANDLE_INTERACTION = `${LS_RPC_PREFIX}HandleCascadeUserInteraction`;
export const RPC_GET_TURN_DIFF = `${LS_RPC_PREFIX}GetTurnDiff`;
export const RPC_SAVE_MEDIA = `${LS_RPC_PREFIX}SaveMediaAsArtifact`;

const TRAJECTORY_VERBOSITY_PROD_UI = 2;

export class AgentCodec {
  /**
   * 构造通用 Metadata 消息（exa.codeium_common_pb.Metadata）
   */
  static encodeMetadata(sessionId: string = ''): Uint8Array {
    const w = new ProtoWriter();
    w.writeString(1, 'Antigravity');
    w.writeString(2, '2.40.0');
    w.writeString(4, 'zh-CN');
    w.writeString(5, 'harmonyos');
    w.writeString(7, '2.40.0');
    if (sessionId.length > 0) {
      w.writeString(10, sessionId);
    }
    w.writeString(12, 'antigravity-remote');
    return w.toBytes();
  }

  static encodeGetStatusRequest(): Uint8Array {
    const w = new ProtoWriter();
    w.writeMessage(1, AgentCodec.encodeMetadata());
    return w.toBytes();
  }

  static encodeReadProjectsRequest(ids: string[] = []): Uint8Array {
    const w = new ProtoWriter();
    for (let i = 0; i < ids.length; i++) {
      w.writeString(1, ids[i]);
    }
    return w.toBytes();
  }

  static decodeReadProjectsResponse(bytes: Uint8Array): RemoteProjectInfo[] {
    const out: RemoteProjectInfo[] = [];
    const reader = new ProtoReader(bytes);
    while (reader.hasMore()) {
      const tag = reader.readTag();
      if (!tag) {
        break;
      }
      if (tag.fieldNumber === 1 && tag.wireType === WIRE_LENGTH_DELIMITED) {
        out.push(AgentCodec.decodeProject(reader.readSubReader()));
      } else {
        reader.skipField(tag.wireType);
      }
    }
    return out;
  }

  private static decodeProject(r: ProtoReader): RemoteProjectInfo {
    const proj: RemoteProjectInfo = {
      id: '',
      name: '',
      updatedAtSec: 0,
      isWorkspaceOnly: false,
      archived: false,
      backendType: 0
    };
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      switch (tag.fieldNumber) {
        case 1:
          proj.id = r.readString();
          break;
        case 2:
          proj.name = r.readString();
          break;
        case 11:
          proj.updatedAtSec = AgentCodec.decodeTimestampSec(r.readSubReader());
          break;
        case 12:
          proj.isWorkspaceOnly = r.readBool();
          break;
        case 13:
          proj.archived = r.readBool();
          break;
        case 14:
          proj.backendType = r.readInt32();
          break;
        default:
          r.skipField(tag.wireType);
          break;
      }
    }
    return proj;
  }

  static encodeGetUserStatusRequest(instanceId: string = ''): Uint8Array {
    const w = new ProtoWriter();
    w.writeMessage(1, AgentCodec.encodeMetadata());
    if (instanceId.length > 0) {
      w.writeString(2, instanceId);
    }
    return w.toBytes();
  }

  static decodeGetUserStatusResponse(bytes: Uint8Array): UserStatusInfo {
    const info: UserStatusInfo = {
      isPro: false,
      name: '',
      email: '',
      models: []
    };
    const r = new ProtoReader(bytes);
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      if (tag.fieldNumber === 1 && tag.wireType === WIRE_LENGTH_DELIMITED) {
        AgentCodec.decodeUserStatusInto(r.readSubReader(), info);
      } else {
        r.skipField(tag.wireType);
      }
    }
    return info;
  }

  private static decodeUserStatusInto(r: ProtoReader, out: UserStatusInfo): void {
    let defaultModels: RemoteModelOption[] = [];
    let overrideModels: RemoteModelOption[] = [];
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      switch (tag.fieldNumber) {
        case 1:
          out.isPro = r.readBool();
          break;
        case 3:
          out.name = r.readString();
          break;
        case 7:
          out.email = r.readString();
          break;
        case 33:
          defaultModels = AgentCodec.decodeCascadeModelConfigData(r.readSubReader());
          break;
        case 40:
          overrideModels = AgentCodec.decodeCascadeModelConfigData(r.readSubReader());
          break;
        default:
          r.skipField(tag.wireType);
          break;
      }
    }
    out.models = overrideModels.length > 0 ? overrideModels : defaultModels;
  }

  private static decodeCascadeModelConfigData(r: ProtoReader): RemoteModelOption[] {
    const models: RemoteModelOption[] = [];
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      if (tag.fieldNumber === 1 && tag.wireType === WIRE_LENGTH_DELIMITED) {
        const model = AgentCodec.decodeClientModelConfig(r.readSubReader());
        if (model.label.length > 0) {
          models.push(model);
        }
      } else {
        r.skipField(tag.wireType);
      }
    }
    return models;
  }

  private static decodeClientModelConfig(r: ProtoReader): RemoteModelOption {
    const m: RemoteModelOption = {
      label: '',
      modelId: '',
      modelEnum: 0,
      aliasEnum: 0,
      disabled: false,
      isRecommended: false,
      supportsImages: true,
      remainingFraction: 1,
      description: ''
    };
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      switch (tag.fieldNumber) {
        case 1:
          m.label = r.readString();
          break;
        case 2:
          AgentCodec.decodeModelOrAlias(r.readSubReader(), m);
          break;
        case 4:
          m.disabled = r.readBool();
          break;
        case 5:
          m.supportsImages = r.readBool();
          break;
        case 11:
          m.isRecommended = r.readBool();
          break;
        case 14:
          m.description = r.readString();
          break;
        case 15:
          m.remainingFraction = AgentCodec.decodeQuotaInfo(r.readSubReader());
          break;
        case 21:
          m.modelId = r.readString();
          break;
        default:
          r.skipField(tag.wireType);
          break;
      }
    }
    return m;
  }

  private static decodeModelOrAlias(r: ProtoReader, out: RemoteModelOption): void {
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      if (tag.fieldNumber === 1) {
        out.modelEnum = r.readInt32();
      } else if (tag.fieldNumber === 2) {
        out.aliasEnum = r.readInt32();
      } else {
        r.skipField(tag.wireType);
      }
    }
  }

  private static decodeQuotaInfo(r: ProtoReader): number {
    let frac = 1;
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      if (tag.fieldNumber === 1) {
        frac = r.readFloat();
      } else {
        r.skipField(tag.wireType);
      }
    }
    return frac;
  }

  static encodeSubscribeSummariesRequest(backend: number = 0): Uint8Array {
    const w = new ProtoWriter();
    if (backend > 0) {
      w.writeInt32(2, backend);
    }
    return w.toBytes();
  }

  static decodeSubscribeSummariesResponse(bytes: Uint8Array): SummaryUpdatesBatch {
    const batch: SummaryUpdatesBatch = { updates: [], deletes: [] };
    const r = new ProtoReader(bytes);
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      if (tag.fieldNumber === 1 && tag.wireType === WIRE_LENGTH_DELIMITED) {
        const entry = AgentCodec.decodeSummaryMapEntry(r.readSubReader());
        if (entry !== null) {
          batch.updates.push(entry);
        }
      } else if (tag.fieldNumber === 2 && tag.wireType === WIRE_LENGTH_DELIMITED) {
        batch.deletes.push(r.readString());
      } else {
        r.skipField(tag.wireType);
      }
    }
    return batch;
  }

  private static decodeSummaryMapEntry(r: ProtoReader): ConversationSummary | null {
    let key = '';
    let valueReader: ProtoReader | null = null;
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      if (tag.fieldNumber === 1) {
        key = r.readString();
      } else if (tag.fieldNumber === 2 && tag.wireType === WIRE_LENGTH_DELIMITED) {
        valueReader = r.readSubReader();
      } else {
        r.skipField(tag.wireType);
      }
    }
    if (key.length === 0 || valueReader === null) {
      return null;
    }
    return AgentCodec.decodeTrajectorySummary(key, valueReader);
  }

  private static decodeTrajectorySummary(cascadeId: string, r: ProtoReader): ConversationSummary {
    const sum: ConversationSummary = {
      cascadeId: cascadeId,
      summary: '',
      stepCount: 0,
      status: 0,
      lastModifiedSec: 0,
      createdSec: 0,
      trajectoryId: '',
      workspaceName: '',
      workspaceUri: '',
      branchName: '',
      projectId: '',
      waitingCount: 0,
      hasRunningSubagents: false
    };
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      switch (tag.fieldNumber) {
        case 1:
          sum.summary = r.readString();
          break;
        case 2:
          sum.stepCount = r.readRawVarintNumber();
          break;
        case 3:
          sum.lastModifiedSec = AgentCodec.decodeTimestampSec(r.readSubReader());
          break;
        case 4:
          sum.trajectoryId = r.readString();
          break;
        case 5:
          sum.status = r.readInt32();
          break;
        case 7:
          sum.createdSec = AgentCodec.decodeTimestampSec(r.readSubReader());
          break;
        case 8:
          sum.waitingCount++;
          r.skipField(tag.wireType);
          break;
        case 9: {
          if (sum.workspaceUri.length === 0) {
            const ws = AgentCodec.decodeWorkspaceMetadata(r.readSubReader());
            if (ws.uri.length > 0) {
              sum.workspaceUri = ws.uri;
              sum.workspaceName = AgentCodec.extractBasename(ws.uri);
              sum.branchName = ws.branch;
            }
          } else {
            r.skipField(tag.wireType);
          }
          break;
        }
        case 17:
          AgentCodec.decodeTrajectoryMetadataIntoSummary(r.readSubReader(), sum);
          break;
        case 30:
          sum.hasRunningSubagents = r.readBool();
          break;
        default:
          r.skipField(tag.wireType);
          break;
      }
    }
    return sum;
  }

  private static decodeTrajectoryMetadataIntoSummary(r: ProtoReader, sum: ConversationSummary): void {
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      if (tag.fieldNumber === 7 && tag.wireType === WIRE_LENGTH_DELIMITED) {
        const uri = r.readString();
        if (sum.workspaceUri.length === 0 && uri.length > 0) {
          sum.workspaceUri = uri;
          sum.workspaceName = AgentCodec.extractBasename(uri);
        }
      } else if (tag.fieldNumber === 18) {
        sum.projectId = r.readString();
      } else {
        r.skipField(tag.wireType);
      }
    }
  }

  private static encodeSlice(startIndex: number, endIndexExclusive: number): Uint8Array {
    const w = new ProtoWriter();
    w.writeInt32(1, startIndex, true);
    w.writeInt32(2, endIndexExclusive, true);
    return w.toBytes();
  }

  static encodeStreamAgentStateRequest(
    conversationId: string,
    subscriberId: string,
    startIndex: number = 0,
    endIndexExclusive: number = 0
  ): Uint8Array {
    const w = new ProtoWriter();
    w.writeString(1, conversationId);
    w.writeString(2, subscriberId);
    if (startIndex >= 0 && endIndexExclusive > startIndex) {
      w.writeMessage(3, AgentCodec.encodeSlice(startIndex, endIndexExclusive), true);
    }
    w.writeInt32(4, TRAJECTORY_VERBOSITY_PROD_UI, true);
    // 显式约束 generator/executor 元数据切片为 [0, 0)，防止服务端首帧倾倒数 MB 底层元数据
    const emptySlice = AgentCodec.encodeSlice(0, 0);
    w.writeMessage(5, emptySlice, true);
    w.writeMessage(6, emptySlice, true);
    return w.toBytes();
  }

  static encodeRequestAgentStatePageUpdate(
    conversationId: string,
    subscriberId: string,
    startIndex: number,
    endIndexExclusive: number
  ): Uint8Array {
    const w = new ProtoWriter();
    w.writeString(1, conversationId);
    w.writeString(2, subscriberId);
    w.writeMessage(3, AgentCodec.encodeSlice(startIndex, endIndexExclusive), true);
    return w.toBytes();
  }

  static decodeStreamAgentStateResponse(bytes: Uint8Array): AgentStateUpdateData | null {
    const r = new ProtoReader(bytes);
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      if (tag.fieldNumber === 1 && tag.wireType === WIRE_LENGTH_DELIMITED) {
        return AgentCodec.decodeAgentStateUpdate(r.readSubReader());
      } else {
        r.skipField(tag.wireType);
      }
    }
    return null;
  }

  private static decodeAgentStateUpdate(r: ProtoReader): AgentStateUpdateData {
    const data: AgentStateUpdateData = {
      conversationId: '',
      trajectoryId: '',
      status: 0,
      fullyIdle: false,
      stepsUpdate: null,
      waitingSteps: []
    };
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      switch (tag.fieldNumber) {
        case 1:
          data.conversationId = r.readString();
          break;
        case 2:
          data.trajectoryId = r.readString();
          break;
        case 3:
          data.status = r.readInt32();
          break;
        case 7:
          AgentCodec.decodeTrajectoryUpdate(r.readSubReader(), data);
          break;
        case 18:
          data.fullyIdle = r.readBool();
          break;
        default:
          r.skipField(tag.wireType);
          break;
      }
    }
    return data;
  }

  private static decodeTrajectoryUpdate(r: ProtoReader, out: AgentStateUpdateData): void {
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      switch (tag.fieldNumber) {
        case 1:
          out.stepsUpdate = AgentCodec.decodeStepsUpdate(r.readSubReader());
          break;
        case 6:
          if (out.status === 0) {
            out.status = r.readInt32();
          } else {
            r.skipField(tag.wireType);
          }
          break;
        case 9: {
          const entry = AgentCodec.decodeWaitingStepWithIndex(r.readSubReader());
          if (entry !== null) {
            out.waitingSteps.push(entry);
          }
          break;
        }
        case 10:
          out.fullyIdle = r.readBool();
          break;
        default:
          r.skipField(tag.wireType);
          break;
      }
    }
  }

  private static decodeStepsUpdate(r: ProtoReader): StepsUpdateData {
    const data: StepsUpdateData = {
      indices: [],
      steps: [],
      totalLength: 0,
      hasPageBounds: false,
      pageStart: 0,
      pageEnd: 0
    };
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      switch (tag.fieldNumber) {
        case 1:
          r.readPackedVarints(tag.wireType, data.indices);
          break;
        case 2:
          data.steps.push(AgentCodec.decodeStep(r.readSubReader(), data.steps.length));
          break;
        case 3:
          data.totalLength = r.readRawVarintNumber();
          break;
        case 4: {
          const bounds = AgentCodec.decodeSlice(r.readSubReader());
          data.hasPageBounds = true;
          data.pageStart = bounds[0];
          data.pageEnd = bounds[1];
          break;
        }
        default:
          r.skipField(tag.wireType);
          break;
      }
    }
    // 根据 indices 对 steps 赋真实索引，并同步更新待交互请求的 stepIndex
    for (let i = 0; i < data.steps.length; i++) {
      if (i < data.indices.length) {
        AgentCodec.syncStepIndex(data.steps[i], data.indices[i]);
      }
    }
    return data;
  }

  private static syncStepIndex(step: ConversationStep, stepIndex: number): void {
    step.stepIndex = stepIndex;
    const pending = step.pendingInteraction;
    if (pending !== null) {
      pending.stepIndex = stepIndex;
    }
  }

  private static decodeWaitingStepWithIndex(r: ProtoReader): WaitingStepEntry | null {
    let step: ConversationStep | null = null;
    let stepIndex = -1;
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      if (tag.fieldNumber === 1 && tag.wireType === WIRE_LENGTH_DELIMITED) {
        step = AgentCodec.decodeStep(r.readSubReader(), 0);
      } else if (tag.fieldNumber === 2) {
        stepIndex = r.readRawVarintNumber();
      } else {
        r.skipField(tag.wireType);
      }
    }
    if (step === null || stepIndex < 0) {
      return null;
    }
    AgentCodec.syncStepIndex(step, stepIndex);
    return { stepIndex: stepIndex, step: step };
  }

  static decodeStep(r: ProtoReader, fallbackIndex: number): ConversationStep {
    const step = createDefaultStep(fallbackIndex);
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      switch (tag.fieldNumber) {
        case 1:
          step.stepType = r.readRawVarintNumber();
          break;
        case 4:
          step.status = r.readInt32();
          break;
        case 5:
          AgentCodec.decodeStepMetadata(r.readSubReader(), step);
          break;
        case 10:
          step.kind = 'code_action';
          AgentCodec.decodeCodeActionStep(r.readSubReader(), step);
          break;
        case 19:
          step.kind = 'user_input';
          AgentCodec.decodeUserInputStep(r.readSubReader(), step);
          break;
        case 20:
          step.kind = 'planner_response';
          AgentCodec.decodePlannerResponseStep(r.readSubReader(), step);
          break;
        case 24: {
          const errMsgText = AgentCodec.extractReadableTextFromProto(r.readBytes(), 1);
          if (errMsgText.length > 0 && step.errorMessage.length === 0) {
            step.errorMessage = errMsgText;
          }
          break;
        }
        case 28:
          step.kind = 'run_command';
          AgentCodec.decodeRunCommandStep(r.readSubReader(), step);
          break;
        case 31:
          step.errorMessage = AgentCodec.extractReadableTextFromProto(r.readBytes(), 1);
          break;
        case 56:
          step.pendingInteraction = AgentCodec.decodeRequestedInteraction(r.readSubReader(), step.stepIndex);
          break;
        case 93: {
          const boundarySummary = AgentCodec.extractReadableTextFromProto(r.readBytes(), 1);
          if (boundarySummary.length > 0 && step.toolSummary.length === 0) {
            step.toolSummary = boundarySummary;
          }
          break;
        }
        case 94:
          AgentCodec.decodeNotifyUserStep(r.readSubReader(), step);
          break;
        default:
          r.skipField(tag.wireType);
          break;
      }
    }

    if (step.pendingInteraction !== null) {
      step.pendingInteraction.stepIndex = step.stepIndex;
      if (step.pendingInteraction.kind === 'run_command' && step.pendingInteraction.proposedCommand.length === 0) {
        step.pendingInteraction.proposedCommand =
          step.proposedCommandLine.length > 0 ? step.proposedCommandLine : step.commandLine;
        step.pendingInteraction.detail = step.pendingInteraction.proposedCommand;
      }
    }
    return step;
  }

  private static decodeStepMetadata(r: ProtoReader, step: ConversationStep): void {
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      switch (tag.fieldNumber) {
        case 1:
          step.createdAtSec = AgentCodec.decodeTimestampSec(r.readSubReader());
          break;
        case 4: {
          const toolName = AgentCodec.decodeChatToolCallName(r.readSubReader());
          if (toolName.length > 0) {
            step.toolCallNames.push(toolName);
          }
          break;
        }
        case 30:
          step.toolSummary = r.readString();
          break;
        case 31:
          step.toolAction = r.readString();
          break;
        default:
          r.skipField(tag.wireType);
          break;
      }
    }
  }

  private static decodeUserInputStep(r: ProtoReader, step: ConversationStep): void {
    let query = '';
    let userResp = '';
    const itemTexts: string[] = [];
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      switch (tag.fieldNumber) {
        case 1:
          query = r.readString();
          break;
        case 2:
          userResp = r.readString();
          break;
        case 3: {
          const t = AgentCodec.decodeTextOrScopeItemText(r.readSubReader());
          if (t.length > 0) {
            itemTexts.push(t);
          }
          break;
        }
        case 5:
        case 9:
          step.attachmentCount++;
          r.skipField(tag.wireType);
          break;
        default:
          r.skipField(tag.wireType);
          break;
      }
    }
    if (userResp.length > 0) {
      step.userText = userResp;
    } else if (query.length > 0) {
      step.userText = query;
    } else if (itemTexts.length > 0) {
      step.userText = itemTexts.join('\n');
    }
  }

  private static decodeTextOrScopeItemText(r: ProtoReader): string {
    let text = '';
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      if (tag.fieldNumber === 1) {
        text = r.readString();
      } else {
        r.skipField(tag.wireType);
      }
    }
    return text;
  }

  private static decodePlannerResponseStep(r: ProtoReader, step: ConversationStep): void {
    let rawResp = '';
    let modifiedResp = '';
    let thinking = '';
    let rawThinking = '';
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      switch (tag.fieldNumber) {
        case 1:
          rawResp = r.readString();
          break;
        case 3:
          thinking = r.readString();
          break;
        case 7: {
          const name = AgentCodec.decodeChatToolCallName(r.readSubReader());
          if (name.length > 0) {
            step.toolCallNames.push(name);
          }
          break;
        }
        case 8:
          modifiedResp = r.readString();
          break;
        case 11:
          step.thinkingDurationSec = AgentCodec.decodeDurationSec(r.readSubReader());
          break;
        case 16:
          rawThinking = r.readString();
          break;
        default:
          r.skipField(tag.wireType);
          break;
      }
    }
    step.responseText = modifiedResp.length > 0 ? modifiedResp : rawResp;
    step.thinkingText = thinking.length > 0 ? thinking : rawThinking;
  }

  private static decodeChatToolCallName(r: ProtoReader): string {
    let name = '';
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      if (tag.fieldNumber === 2) {
        name = r.readString();
      } else {
        r.skipField(tag.wireType);
      }
    }
    return name;
  }

  private static decodeNotifyUserStep(r: ProtoReader, step: ConversationStep): void {
    let content = '';
    const reviewFiles: string[] = [];
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      if (tag.fieldNumber === 1) {
        const uri = r.readString();
        if (uri.length > 0) {
          reviewFiles.push(AgentCodec.extractBasename(uri));
        }
      } else if (tag.fieldNumber === 2) {
        content = r.readString();
      } else {
        r.skipField(tag.wireType);
      }
    }
    if (content.length > 0) {
      step.kind = 'planner_response';
      step.responseText = content;
    } else if (reviewFiles.length > 0 && step.toolSummary.length === 0) {
      step.toolSummary = `通知审阅：${reviewFiles.join(', ')}`;
    }
  }

  private static decodeRunCommandStep(r: ProtoReader, step: ConversationStep): void {
    let fullOut = '';
    let snapshotOut = '';
    let stdoutText = '';
    let stderrText = '';
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      switch (tag.fieldNumber) {
        case 2:
          step.cwd = r.readString();
          break;
        case 4:
          stdoutText = r.readString();
          break;
        case 5:
          stderrText = r.readString();
          break;
        case 6:
          step.exitCode = r.readInt32();
          break;
        case 14:
          step.userRejected = r.readBool();
          break;
        case 21:
          fullOut = AgentCodec.decodeRunCommandOutput(r.readSubReader());
          break;
        case 23:
          step.commandLine = r.readString();
          break;
        case 25:
          step.proposedCommandLine = r.readString();
          break;
        case 26:
          snapshotOut = AgentCodec.decodeRunCommandOutput(r.readSubReader());
          break;
        default:
          r.skipField(tag.wireType);
          break;
      }
    }
    if (fullOut.length > 0) {
      step.commandOutput = fullOut;
    } else if (snapshotOut.length > 0) {
      step.commandOutput = snapshotOut;
    } else {
      const merged = [stdoutText, stderrText].filter((s: string) => s.length > 0).join('\n');
      step.commandOutput = merged;
    }
  }

  private static decodeRunCommandOutput(r: ProtoReader): string {
    let full = '';
    let truncated = '';
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      if (tag.fieldNumber === 1) {
        full = r.readString();
      } else if (tag.fieldNumber === 2) {
        truncated = r.readString();
      } else {
        r.skipField(tag.wireType);
      }
    }
    return full.length > 0 ? full : truncated;
  }

  private static decodeCodeActionStep(r: ProtoReader, step: ConversationStep): void {
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      switch (tag.fieldNumber) {
        case 8:
          step.editInstruction = r.readString();
          break;
        case 25: {
          const perm = AgentCodec.decodeFilePermissionSpec(r.readSubReader());
          if (perm.path.length > 0) {
            step.editTargetUri = perm.path;
          }
          break;
        }
        case 28:
          AgentCodec.decodeDiffStats(r.readSubReader(), step);
          break;
        default:
          r.skipField(tag.wireType);
          break;
      }
    }
  }

  private static decodeDiffStats(r: ProtoReader, step: ConversationStep): void {
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      if (tag.fieldNumber === 1) {
        step.editAdditions = r.readInt32();
      } else if (tag.fieldNumber === 2) {
        step.editDeletions = r.readInt32();
      } else {
        r.skipField(tag.wireType);
      }
    }
  }

  private static decodeRequestedInteraction(r: ProtoReader, stepIndex: number): PendingInteractionInfo | null {
    let info: PendingInteractionInfo | null = null;
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      switch (tag.fieldNumber) {
        case 3: {
          const cmd = AgentCodec.extractReadableTextFromProto(r.readBytes(), 1);
          info = {
            kind: 'run_command',
            stepIndex: stepIndex,
            title: '请求执行终端命令',
            detail: cmd,
            proposedCommand: cmd,
            targetPath: '',
            reason: '',
            actionDescription: ''
          };
          break;
        }
        case 16:
          r.skipField(tag.wireType);
          info = {
            kind: 'send_command_input',
            stepIndex: stepIndex,
            title: '请求向终端发送输入',
            detail: '后台进程正等待输入确认',
            proposedCommand: '',
            targetPath: '',
            reason: '',
            actionDescription: ''
          };
          break;
        case 19: {
          const fp = AgentCodec.decodeFilePermissionSpec(r.readSubReader());
          info = {
            kind: 'file_permission',
            stepIndex: stepIndex,
            title: fp.isDir ? '请求目录访问权限' : '请求文件操作权限',
            detail: fp.reason.length > 0 ? fp.reason : fp.path,
            proposedCommand: '',
            targetPath: fp.path,
            reason: fp.reason,
            actionDescription: ''
          };
          break;
        }
        case 21: {
          const perm = AgentCodec.decodePermissionSpec(r.readSubReader());
          const mainDetail = perm.actionDescription.length > 0
            ? perm.actionDescription
            : (perm.reason.length > 0 ? perm.reason : perm.target);
          info = {
            kind: 'permission',
            stepIndex: stepIndex,
            title: perm.action.length > 0 ? `请求权限：${perm.action}` : '敏感操作审批',
            detail: mainDetail,
            proposedCommand: '',
            targetPath: perm.target,
            reason: perm.reason,
            actionDescription: perm.actionDescription
          };
          break;
        }
        case 23:
          r.skipField(tag.wireType);
          info = {
            kind: 'approval',
            stepIndex: stepIndex,
            title: '等待操作审批',
            detail: '需要确认是否继续执行当前步骤',
            proposedCommand: '',
            targetPath: '',
            reason: '',
            actionDescription: ''
          };
          break;
        default:
          if (tag.wireType === WIRE_LENGTH_DELIMITED) {
            const desc = AgentCodec.extractReadableTextFromProto(r.readBytes(), 1);
            if (info === null) {
              info = {
                kind: 'other',
                stepIndex: stepIndex,
                title: '待处理交互确认',
                detail: desc.length > 0 ? desc : '该交互类型建议切回网页版或允许继续',
                proposedCommand: '',
                targetPath: '',
                reason: '',
                actionDescription: ''
              };
            }
          } else {
            r.skipField(tag.wireType);
          }
          break;
      }
    }
    return info;
  }

  private static decodeFilePermissionSpec(r: ProtoReader): FilePermissionParsed {
    const out: FilePermissionParsed = { path: '', isDir: false, reason: '' };
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      if (tag.fieldNumber === 1) {
        out.path = r.readString();
      } else if (tag.fieldNumber === 2) {
        out.isDir = r.readBool();
      } else if (tag.fieldNumber === 3) {
        out.reason = r.readString();
      } else {
        r.skipField(tag.wireType);
      }
    }
    return out;
  }

  private static decodePermissionSpec(r: ProtoReader): PermissionSpecParsed {
    const out: PermissionSpecParsed = { action: '', target: '', reason: '', actionDescription: '' };
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      switch (tag.fieldNumber) {
        case 1: {
          const res = AgentCodec.decodePermissionResource(r.readSubReader());
          out.action = res.action;
          out.target = res.target;
          break;
        }
        case 4:
          out.reason = r.readString();
          break;
        case 5:
          out.actionDescription = r.readString();
          break;
        default:
          r.skipField(tag.wireType);
          break;
      }
    }
    return out;
  }

  private static decodePermissionResource(r: ProtoReader): PermissionResourceParsed {
    const out: PermissionResourceParsed = { action: '', target: '' };
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      if (tag.fieldNumber === 1) {
        out.action = r.readString();
      } else if (tag.fieldNumber === 2) {
        out.target = r.readString();
      } else {
        r.skipField(tag.wireType);
      }
    }
    return out;
  }

  static encodeGetCascadeTrajectoryRequest(cascadeId: string): Uint8Array {
    const w = new ProtoWriter();
    w.writeString(1, cascadeId);
    w.writeInt32(3, TRAJECTORY_VERBOSITY_PROD_UI, true);
    return w.toBytes();
  }

  static decodeGetCascadeTrajectoryResponse(bytes: Uint8Array): AgentStateUpdateData {
    const out: AgentStateUpdateData = {
      conversationId: '',
      trajectoryId: '',
      status: 0,
      fullyIdle: false,
      stepsUpdate: {
        indices: [],
        steps: [],
        totalLength: 0,
        hasPageBounds: false,
        pageStart: 0,
        pageEnd: 0
      },
      waitingSteps: []
    };
    const r = new ProtoReader(bytes);
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      if (tag.fieldNumber === 1 && tag.wireType === WIRE_LENGTH_DELIMITED && out.stepsUpdate !== null) {
        const tr = r.readSubReader();
        while (tr.hasMore()) {
          const tt = tr.readTag();
          if (!tt) {
            break;
          }
          if (tt.fieldNumber === 1) {
            out.trajectoryId = tr.readString();
          } else if (tt.fieldNumber === 2 && tt.wireType === WIRE_LENGTH_DELIMITED) {
            const idx = out.stepsUpdate.steps.length;
            out.stepsUpdate.indices.push(idx);
            out.stepsUpdate.steps.push(AgentCodec.decodeStep(tr.readSubReader(), idx));
          } else {
            tr.skipField(tt.wireType);
          }
        }
      } else if (tag.fieldNumber === 2) {
        out.status = r.readInt32();
      } else if (tag.fieldNumber === 3 && out.stepsUpdate !== null) {
        out.stepsUpdate.totalLength = r.readRawVarintNumber();
      } else {
        r.skipField(tag.wireType);
      }
    }
    return out;
  }

  static encodeStartCascadeRequest(workspaceUris: string[], requestedModelEnum: number = 0): Uint8Array {
    const w = new ProtoWriter();
    w.writeMessage(1, AgentCodec.encodeMetadata());
    for (let i = 0; i < workspaceUris.length; i++) {
      w.writeString(8, workspaceUris[i]);
    }
    if (requestedModelEnum > 0) {
      w.writeInt32(14, requestedModelEnum);
    }
    return w.toBytes();
  }

  static decodeStartCascadeResponse(bytes: Uint8Array): string {
    const r = new ProtoReader(bytes);
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      if (tag.fieldNumber === 1) {
        return r.readString();
      } else {
        r.skipField(tag.wireType);
      }
    }
    return '';
  }

  static encodeSendUserMessageRequest(
    cascadeId: string,
    text: string,
    selectedModel: RemoteModelOption | null,
    mediaRefs: UploadedMediaRef[],
    clientMessageId: string
  ): Uint8Array {
    const w = new ProtoWriter();
    w.writeString(1, cascadeId);

    if (text.length > 0) {
      const itemW = new ProtoWriter();
      itemW.writeString(1, text);
      w.writeMessage(2, itemW.toBytes());
    }

    w.writeMessage(3, AgentCodec.encodeMetadata());

    if (selectedModel !== null) {
      const plannerW = new ProtoWriter();
      if (selectedModel.modelEnum > 0) {
        plannerW.writeInt32(1, selectedModel.modelEnum);
        const moaW = new ProtoWriter();
        moaW.writeInt32(1, selectedModel.modelEnum);
        plannerW.writeMessage(15, moaW.toBytes());
      } else if (selectedModel.aliasEnum > 0) {
        const moaW = new ProtoWriter();
        moaW.writeInt32(2, selectedModel.aliasEnum);
        plannerW.writeMessage(15, moaW.toBytes());
      }
      if (selectedModel.modelId.length > 0) {
        plannerW.writeString(28, selectedModel.modelId);
      } else if (selectedModel.label.length > 0) {
        plannerW.writeString(28, selectedModel.label);
      }
      const cfgW = new ProtoWriter();
      cfgW.writeMessage(1, plannerW.toBytes());
      w.writeMessage(5, cfgW.toBytes());
    }

    for (let i = 0; i < mediaRefs.length; i++) {
      const ref = mediaRefs[i];
      const mediaW = new ProtoWriter();
      mediaW.writeString(1, ref.mimeType);
      mediaW.writeString(5, ref.uri);
      mediaW.writeString(9, ref.displayName);
      w.writeMessage(14, mediaW.toBytes());
    }

    if (clientMessageId.length > 0) {
      w.writeString(29, clientMessageId);
    }
    return w.toBytes();
  }

  static encodeCancelCascadeRequest(cascadeId: string): Uint8Array {
    const w = new ProtoWriter();
    w.writeString(1, cascadeId);
    return w.toBytes();
  }

  static encodeHandleUserInteractionRequest(
    cascadeId: string,
    trajectoryId: string,
    stepIndex: number,
    interaction: PendingInteractionInfo,
    allow: boolean,
    editedCommand: string = ''
  ): Uint8Array {
    const outer = new ProtoWriter();
    outer.writeString(1, cascadeId);

    const inner = new ProtoWriter();
    if (trajectoryId.length > 0) {
      inner.writeString(1, trajectoryId);
    }
    inner.writeUInt32(2, stepIndex, true);

    switch (interaction.kind) {
      case 'run_command': {
        const sub = new ProtoWriter();
        sub.writeBool(1, allow, true);
        if (interaction.proposedCommand.length > 0) {
          sub.writeString(2, interaction.proposedCommand);
        }
        const finalCmd = editedCommand.length > 0 ? editedCommand : interaction.proposedCommand;
        if (finalCmd.length > 0) {
          sub.writeString(3, finalCmd);
        }
        inner.writeMessage(5, sub.toBytes(), true);
        break;
      }
      case 'send_command_input': {
        const sub = new ProtoWriter();
        sub.writeBool(1, allow, true);
        inner.writeMessage(16, sub.toBytes(), true);
        break;
      }
      case 'file_permission': {
        const sub = new ProtoWriter();
        sub.writeBool(1, allow, true);
        sub.writeInt32(2, PermissionScope.ONCE, true);
        if (interaction.targetPath.length > 0) {
          sub.writeString(3, interaction.targetPath);
        }
        inner.writeMessage(19, sub.toBytes(), true);
        break;
      }
      case 'permission': {
        const sub = new ProtoWriter();
        sub.writeBool(1, allow, true);
        sub.writeInt32(2, PermissionScope.ONCE, true);
        inner.writeMessage(21, sub.toBytes(), true);
        break;
      }
      default: {
        const sub = new ProtoWriter();
        sub.writeBool(1, allow, true);
        inner.writeMessage(23, sub.toBytes(), true);
        break;
      }
    }

    outer.writeMessage(2, inner.toBytes(), true);
    return outer.toBytes();
  }

  static encodeGetTurnDiffRequest(conversationId: string, stepIndex: number): Uint8Array {
    const w = new ProtoWriter();
    w.writeString(1, conversationId);
    w.writeUInt32(2, stepIndex, true);
    return w.toBytes();
  }

  static decodeGetTurnDiffResponse(bytes: Uint8Array, stepIndex: number): TurnDiffData {
    const diff: TurnDiffData = {
      stepIndex: stepIndex,
      totalAdditions: 0,
      totalDeletions: 0,
      files: []
    };
    const r = new ProtoReader(bytes);
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      switch (tag.fieldNumber) {
        case 1: {
          const item = AgentCodec.decodeFileDiffEntry(r.readSubReader());
          if (item !== null) {
            diff.files.push(item);
          }
          break;
        }
        case 2:
          diff.totalAdditions = r.readInt32();
          break;
        case 3:
          diff.totalDeletions = r.readInt32();
          break;
        default:
          r.skipField(tag.wireType);
          break;
      }
    }
    return diff;
  }

  private static decodeFileDiffEntry(r: ProtoReader): TurnFileDiff | null {
    let keyUri = '';
    let fileVal: TurnFileDiff | null = null;
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      if (tag.fieldNumber === 1) {
        keyUri = r.readString();
      } else if (tag.fieldNumber === 2 && tag.wireType === WIRE_LENGTH_DELIMITED) {
        fileVal = AgentCodec.decodeFileDiffData(r.readSubReader());
      } else {
        r.skipField(tag.wireType);
      }
    }
    if (keyUri.length === 0) {
      return null;
    }
    if (fileVal === null) {
      return {
        fileUri: keyUri,
        displayPath: AgentCodec.extractBasename(keyUri),
        additions: 0,
        deletions: 0,
        originalContents: '',
        modifiedContents: '',
        isArtifactFile: false
      };
    }
    fileVal.fileUri = keyUri;
    fileVal.displayPath = AgentCodec.extractBasename(keyUri);
    return fileVal;
  }

  private static decodeFileDiffData(r: ProtoReader): TurnFileDiff {
    const out: TurnFileDiff = {
      fileUri: '',
      displayPath: '',
      additions: 0,
      deletions: 0,
      originalContents: '',
      modifiedContents: '',
      isArtifactFile: false
    };
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      switch (tag.fieldNumber) {
        case 1:
          out.additions = r.readInt32();
          break;
        case 2:
          out.deletions = r.readInt32();
          break;
        case 3:
          out.originalContents = r.readString();
          break;
        case 4:
          out.modifiedContents = r.readString();
          break;
        case 5:
          out.isArtifactFile = r.readBool();
          break;
        default:
          r.skipField(tag.wireType);
          break;
      }
    }
    return out;
  }

  static encodeSaveMediaAsArtifactRequest(
    mimeType: string,
    inlineData: Uint8Array,
    displayName: string
  ): Uint8Array {
    const mediaW = new ProtoWriter();
    mediaW.writeString(1, mimeType);
    mediaW.writeBytes(2, inlineData);
    mediaW.writeString(9, displayName);

    const w = new ProtoWriter();
    w.writeMessage(1, mediaW.toBytes());
    return w.toBytes();
  }

  static decodeSaveMediaAsArtifactResponse(bytes: Uint8Array): string {
    const r = new ProtoReader(bytes);
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      if (tag.fieldNumber === 1) {
        return r.readString();
      } else {
        r.skipField(tag.wireType);
      }
    }
    return '';
  }

  private static decodeTimestampSec(r: ProtoReader): number {
    let sec = 0;
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      if (tag.fieldNumber === 1) {
        sec = r.readRawVarintNumber();
      } else {
        r.skipField(tag.wireType);
      }
    }
    return sec;
  }

  private static decodeDurationSec(r: ProtoReader): number {
    return AgentCodec.decodeTimestampSec(r);
  }

  private static decodeSlice(r: ProtoReader): [number, number] {
    let start = 0;
    let end = 0;
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      if (tag.fieldNumber === 1) {
        start = r.readInt32();
      } else if (tag.fieldNumber === 2) {
        end = r.readInt32();
      } else {
        r.skipField(tag.wireType);
      }
    }
    return [start, end];
  }

  private static decodeWorkspaceMetadata(r: ProtoReader): WorkspaceMetaParsed {
    const meta: WorkspaceMetaParsed = { uri: '', branch: '' };
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      if (tag.fieldNumber === 1) {
        meta.uri = r.readString();
      } else if (tag.fieldNumber === 2 && meta.uri.length === 0) {
        meta.uri = r.readString();
      } else if (tag.fieldNumber === 4) {
        meta.branch = r.readString();
      } else {
        r.skipField(tag.wireType);
      }
    }
    return meta;
  }

  /**
   * 递归扫描子 Protobuf 中的可读 UTF-8 字符串，用于错误详情、命令审批等容错文案提取
   */
  private static extractReadableTextFromProto(bytes: Uint8Array, depth: number): string {
    if (bytes.length === 0 || depth > 3) {
      return '';
    }
    const r = new ProtoReader(bytes);
    const candidates: string[] = [];
    while (r.hasMore()) {
      const tag = r.readTag();
      if (!tag) {
        break;
      }
      if (tag.wireType === WIRE_LENGTH_DELIMITED) {
        const raw = r.readBytes();
        if (raw.length === 0) {
          continue;
        }
        const nested = depth < 3 ? AgentCodec.extractReadableTextFromProto(raw, depth + 1) : '';
        if (nested.length > 0 && AgentCodec.looksLikeReadableText(nested)) {
          candidates.push(nested);
          continue;
        }
        const str = utf8Decode(raw);
        if (AgentCodec.looksLikeReadableText(str)) {
          candidates.push(str.trim());
        }
      } else {
        r.skipField(tag.wireType);
      }
    }
    return candidates.length > 0 ? candidates[0] : '';
  }

  private static looksLikeReadableText(text: string): boolean {
    const s = text.trim();
    if (s.length < 2 || s.includes('\uFFFD')) {
      return false;
    }
    for (let i = 0; i < s.length; i++) {
      const c = s.charCodeAt(i);
      if (c < 0x20 && c !== 0x09 && c !== 0x0a && c !== 0x0d) {
        return false;
      }
    }
    return true;
  }

  private static extractBasename(uriOrPath: string): string {
    const clean = uriOrPath.replace(/\/+$/, '');
    const slashIdx = clean.lastIndexOf('/');
    const backIdx = clean.lastIndexOf('\\');
    const idx = Math.max(slashIdx, backIdx);
    const base = idx >= 0 ? clean.slice(idx + 1) : clean;
    try {
      return decodeURIComponent(base);
    } catch (_) {
      return base;
    }
  }
}

interface WorkspaceMetaParsed {
  uri: string;
  branch: string;
}

interface FilePermissionParsed {
  path: string;
  isDir: boolean;
  reason: string;
}

interface PermissionResourceParsed {
  action: string;
  target: string;
}

interface PermissionSpecParsed {
  action: string;
  target: string;
  reason: string;
  actionDescription: string;
}
