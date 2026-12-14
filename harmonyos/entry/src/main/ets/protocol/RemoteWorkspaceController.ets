import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants } from '../common/Constants';
import { RemoteAttachment } from '../model/RemoteModels';
import { appState } from '../state/AppState';
import { AttachmentPicker } from '../util/AttachmentPicker';
import { Haptics } from '../util/Haptics';
import {
  AgentCodec,
  RPC_CANCEL_CASCADE,
  RPC_GET_CASCADE_TRAJECTORY,
  RPC_GET_TURN_DIFF,
  RPC_GET_USER_STATUS,
  RPC_HANDLE_INTERACTION,
  RPC_REQUEST_AGENT_PAGE,
  RPC_SAVE_MEDIA,
  RPC_SEND_USER_MESSAGE,
  RPC_START_CASCADE,
  RPC_STREAM_AGENT_STATE,
  RPC_SUBSCRIBE_SUMMARIES
} from './AgentCodec';
import {
  CascadeRunStatus,
  ConversationStep,
  ConversationSummary,
  InstanceStatus,
  NativePendingAttachment,
  PendingInteractionInfo,
  RemoteInstance,
  RemoteModelOption,
  TurnDiffData,
  UploadedMediaRef
} from './AgentModels';
import { ConversationStore } from './AgentStateReducer';
import { BoqHttpClient, BoqRpcError, StreamHandle } from './BoqHttpClient';
import { base64Decode } from './ProtoWire';

const DOMAIN = 0x0000;
const TAG = 'AgyRemoteCtrl';

/**
 * 鸿蒙原生远程工作台全局响应式控制器（ArkUI V2 @ObservedV2，统筹主机发现、流式对话、模型与审批操作）
 */
@ObservedV2
export class RemoteWorkspaceController {
  @Trace isAuthRequired: boolean = false;
  @Trace isConnecting: boolean = false;
  @Trace errorMessage: string | null = null;

  @Trace instances: RemoteInstance[] = [];
  @Trace selectedInstanceUuid: string = '';
  @Trace selectedInstanceName: string = '';
  @Trace selectedInstanceOnline: boolean = false;

  @Trace models: RemoteModelOption[] = [];
  @Trace selectedModel: RemoteModelOption | null = null;

  @Trace summaries: ConversationSummary[] = [];
  @Trace activeCascadeId: string = '';
  @Trace activeTitle: string = '';
  @Trace activeWorkspaceUri: string = '';
  @Trace activeRunStatus: number = CascadeRunStatus.UNSPECIFIED;

  @Trace steps: ConversationStep[] = [];
  @Trace waitingInteractions: PendingInteractionInfo[] = [];
  @Trace totalStepCount: number = 0;
  @Trace pageStartIndex: number = 0;
  @Trace hasReceivedStateSnapshot: boolean = false;

  @Trace pendingAttachments: NativePendingAttachment[] = [];
  @Trace isSending: boolean = false;
  @Trace isLoadingOlder: boolean = false;
  @Trace activeDiffData: TurnDiffData | null = null;
  @Trace isLoadingDiff: boolean = false;
  @Trace showDiffSheet: boolean = false;
  @Trace showConversationDrawer: boolean = false;

  private readonly client: BoqHttpClient;
  private readonly store: ConversationStore = new ConversationStore();

  private summariesStream: StreamHandle | null = null;
  private agentStateStream: StreamHandle | null = null;
  private activeSubscriberId: string = '';

  private summaryStreamSeq: number = 0;
  private agentStreamSeq: number = 0;
  private pollTimerId: number = -1;
  private summaryRetryTimerId: number = -1;
  private stateRetryTimerId: number = -1;
  private summaryRetryAttempt: number = 0;
  private stateRetryAttempt: number = 0;
  private disposed: boolean = false;

  constructor(getLocalProxyPort: () => number | null) {
    this.client = new BoqHttpClient(getLocalProxyPort);
  }

  /**
   * 同步供底部通用 VoiceInputBar 预览的附件数据结构
   */
  toRemoteAttachments(): RemoteAttachment[] {
    const out: RemoteAttachment[] = [];
    for (let i = 0; i < this.pendingAttachments.length; i++) {
      const item = this.pendingAttachments[i];
      out.push({
        id: item.id,
        name: item.name,
        isImage: item.isImage,
        thumbnailDataURL: item.thumbnailDataURL
      });
    }
    return out;
  }

  isRunning(): boolean {
    return this.activeRunStatus === CascadeRunStatus.RUNNING ||
      this.activeRunStatus === CascadeRunStatus.BUSY ||
      this.activeRunStatus === CascadeRunStatus.CANCELING;
  }

  /**
   * 启动或手动刷新原生工作台连接（校验登录态 -> 拉取主机列表 -> 订阅会话流与模型状态）
   */
  async startOrRefresh(): Promise<void> {
    if (this.disposed) {
      return;
    }
    if (!this.client.hasGoogleSessionCookie()) {
      this.enterAuthRequired();
      return;
    }

    this.isAuthRequired = false;
    this.isConnecting = true;
    this.errorMessage = null;

    try {
      const list = await this.client.listInstances();
      if (this.disposed) {
        return;
      }
      this.instances = list;
      this.isConnecting = false;
      this.startInstancePolling();

      if (list.length === 0) {
        this.selectedInstanceUuid = '';
        this.selectedInstanceName = '';
        this.selectedInstanceOnline = false;
        this.stopAllStreams();
        return;
      }

      const target = this.pickPreferredInstance(list);
      if (target !== null) {
        if (target.uuid !== this.selectedInstanceUuid) {
          await this.selectInstance(target.uuid);
        } else {
          this.selectedInstanceName = target.name;
          this.selectedInstanceOnline = RemoteWorkspaceController.isInstanceAvailable(target.status);
          if (this.summariesStream === null) {
            this.openSummariesStream(target.uuid);
          }
          if (this.activeCascadeId.length > 0 && this.agentStateStream === null) {
            this.openAgentStateStream(target.uuid, this.activeCascadeId);
          }
        }
      }
    } catch (e) {
      this.isConnecting = false;
      this.handleRpcError(e, '加载远程主机列表失败');
    }
  }

  private pickPreferredInstance(list: RemoteInstance[]): RemoteInstance | null {
    if (list.length === 0) {
      return null;
    }
    const rememberedUuid = appState.lastInstanceUuid;
    if (rememberedUuid.length > 0) {
      for (let i = 0; i < list.length; i++) {
        if (list[i].uuid === rememberedUuid && RemoteWorkspaceController.isInstanceAvailable(list[i].status)) {
          return list[i];
        }
      }
    }
    for (let i = 0; i < list.length; i++) {
      if (RemoteWorkspaceController.isInstanceAvailable(list[i].status)) {
        return list[i];
      }
    }
    return list[0];
  }

  private static isInstanceAvailable(status: number): boolean {
    return status === InstanceStatus.CONNECTED || status === InstanceStatus.IDLE;
  }

  private startInstancePolling(): void {
    if (this.pollTimerId >= 0) {
      return;
    }
    this.pollTimerId = setInterval(() => {
      if (this.disposed || this.isAuthRequired || !appState.useNativeWorkspace) {
        return;
      }
      this.client.listInstances().then((list: RemoteInstance[]) => {
        if (this.disposed) {
          return;
        }
        this.instances = list;
        for (let i = 0; i < list.length; i++) {
          if (list[i].uuid === this.selectedInstanceUuid) {
            this.selectedInstanceName = list[i].name;
            this.selectedInstanceOnline = RemoteWorkspaceController.isInstanceAvailable(list[i].status);
            break;
          }
        }
      }).catch((e: Object) => {
        if (e instanceof BoqRpcError && e.authRequired) {
          this.enterAuthRequired();
        }
      });
    }, 10000);
  }

  /**
   * 切换目标远程电脑主机
   */
  async selectInstance(uuid: string): Promise<void> {
    if (this.disposed || uuid.length === 0) {
      return;
    }
    let matched: RemoteInstance | null = null;
    for (let i = 0; i < this.instances.length; i++) {
      if (this.instances[i].uuid === uuid) {
        matched = this.instances[i];
        break;
      }
    }
    if (matched === null) {
      return;
    }

    this.selectedInstanceUuid = matched.uuid;
    this.selectedInstanceName = matched.name;
    this.selectedInstanceOnline = RemoteWorkspaceController.isInstanceAvailable(matched.status);
    appState.setLastInstanceUuid(matched.uuid);
    appState.recordNativeInstance(matched.uuid, matched.name);

    this.errorMessage = null;
    this.summaries = [];
    this.activeCascadeId = '';
    this.activeTitle = '';
    this.activeRunStatus = CascadeRunStatus.UNSPECIFIED;
    this.steps = [];
    this.waitingInteractions = [];
    this.totalStepCount = 0;
    this.pageStartIndex = 0;
    this.hasReceivedStateSnapshot = false;
    this.store.clearAll();
    appState.setHasPendingApproval(false, '');

    this.openSummariesStream(matched.uuid);
    this.loadUserModels(matched.uuid).catch(() => {});
  }

  private async loadUserModels(instanceUuid: string): Promise<void> {
    try {
      // 已处于远程控制隧道内部，不能携带 field 2 (remote_control_instance_id)，否则会触发桌面端拒绝二次联邦转发
      const reqBytes = AgentCodec.encodeGetUserStatusRequest('');
      const respBytes = await this.client.unaryRpc(instanceUuid, RPC_GET_USER_STATUS, reqBytes);
      if (this.disposed || instanceUuid !== this.selectedInstanceUuid) {
        return;
      }
      const userStatus = AgentCodec.decodeGetUserStatusResponse(respBytes);
      const enabledModels: RemoteModelOption[] = [];
      const modelLabels: string[] = [];
      for (let i = 0; i < userStatus.models.length; i++) {
        const m = userStatus.models[i];
        if (!m.disabled) {
          enabledModels.push(m);
          modelLabels.push(m.label);
        }
      }
      this.models = enabledModels;
      if (modelLabels.length > 0) {
        appState.availableModels = modelLabels;
      }
      this.syncSelectedModelWithAppState(enabledModels);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, '拉取远程模型配置失败: %{public}s', e instanceof Error ? e.message : String(e));
    }
  }

  private syncSelectedModelWithAppState(models: RemoteModelOption[]): void {
    if (models.length === 0) {
      return;
    }
    const preferredLabel = appState.activeModelName;
    if (preferredLabel.length > 0) {
      for (let i = 0; i < models.length; i++) {
        if (models[i].label === preferredLabel) {
          this.selectedModel = models[i];
          return;
        }
      }
    }
    if (this.selectedModel !== null) {
      for (let i = 0; i < models.length; i++) {
        if (models[i].label === this.selectedModel.label) {
          this.selectedModel = models[i];
          appState.activeModelName = models[i].label;
          return;
        }
      }
    }
    let rec: RemoteModelOption = models[0];
    for (let i = 0; i < models.length; i++) {
      if (models[i].isRecommended) {
        rec = models[i];
        break;
      }
    }
    this.selectedModel = rec;
    appState.activeModelName = rec.label;
  }

  selectModelByLabel(label: string): void {
    appState.activeModelName = label;
    for (let i = 0; i < this.models.length; i++) {
      if (this.models[i].label === label) {
        this.selectedModel = this.models[i];
        return;
      }
    }
    this.selectedModel = {
      label: label,
      modelId: '',
      modelEnum: 0,
      aliasEnum: 0,
      disabled: false,
      isRecommended: false,
      supportsImages: true,
      remainingFraction: 1,
      description: ''
    };
  }

  refreshModels(): void {
    if (this.selectedInstanceUuid.length > 0) {
      this.loadUserModels(this.selectedInstanceUuid).then(() => {
        appState.showToast('已同步远端模型列表');
      }).catch(() => {});
    }
  }

  private openSummariesStream(instanceUuid: string): void {
    if (this.summariesStream !== null) {
      this.summariesStream.cancel();
      this.summariesStream = null;
    }
    if (this.summaryRetryTimerId >= 0) {
      clearTimeout(this.summaryRetryTimerId);
      this.summaryRetryTimerId = -1;
    }

    this.summaryStreamSeq++;
    const seq = this.summaryStreamSeq;
    const reqBytes = AgentCodec.encodeSubscribeSummariesRequest(0);

    this.summariesStream = this.client.openStreamRpc(instanceUuid, RPC_SUBSCRIBE_SUMMARIES, reqBytes, {
      onMessage: (protoBytes: Uint8Array) => {
        if (this.disposed || seq !== this.summaryStreamSeq) {
          return;
        }
        this.summaryRetryAttempt = 0;
        const batch = AgentCodec.decodeSubscribeSummariesResponse(protoBytes);
        const sorted = this.store.applySummariesUpdate(batch.updates, batch.deletes);
        this.summaries = sorted;

        if (this.activeCascadeId.length === 0 && sorted.length > 0) {
          this.selectConversation(sorted[0].cascadeId);
        } else if (this.activeCascadeId.length > 0) {
          this.refreshActiveMetadataFromSummaries(sorted);
        }
      },
      onError: (err: BoqRpcError) => {
        if (this.disposed || seq !== this.summaryStreamSeq) {
          return;
        }
        this.summariesStream = null;
        if (err.authRequired) {
          this.enterAuthRequired();
          return;
        }
        this.scheduleSummaryReconnect(instanceUuid, seq);
      },
      onClose: () => {
        if (this.disposed || seq !== this.summaryStreamSeq) {
          return;
        }
        this.summariesStream = null;
        this.scheduleSummaryReconnect(instanceUuid, seq);
      }
    });
  }

  private scheduleSummaryReconnect(instanceUuid: string, seq: number): void {
    if (this.disposed || seq !== this.summaryStreamSeq || this.isAuthRequired) {
      return;
    }
    const delays = [1000, 2000, 5000, 10000];
    const delayMs = delays[Math.min(this.summaryRetryAttempt, delays.length - 1)];
    this.summaryRetryAttempt++;
    this.summaryRetryTimerId = setTimeout(() => {
      if (!this.disposed && seq === this.summaryStreamSeq && !this.isAuthRequired) {
        this.openSummariesStream(instanceUuid);
      }
    }, delayMs);
  }

  private refreshActiveMetadataFromSummaries(list: ConversationSummary[]): void {
    for (let i = 0; i < list.length; i++) {
      if (list[i].cascadeId === this.activeCascadeId) {
        this.activeTitle = list[i].summary.length > 0 ? list[i].summary : '当前对话';
        if (list[i].workspaceUri.length > 0) {
          this.activeWorkspaceUri = list[i].workspaceUri;
        }
        break;
      }
    }
  }

  /**
   * 选中并实时订阅某个远程会话的消息流
   */
  selectConversation(cascadeId: string): void {
    if (this.disposed || cascadeId.length === 0 || this.selectedInstanceUuid.length === 0) {
      return;
    }
    if (this.activeCascadeId === cascadeId && this.agentStateStream !== null) {
      return;
    }

    this.activeCascadeId = cascadeId;
    this.activeTitle = '加载会话中...';
    this.refreshActiveMetadataFromSummaries(this.summaries);
    this.store.resetActiveSession(cascadeId);
    this.steps = [];
    this.waitingInteractions = [];
    this.totalStepCount = 0;
    this.pageStartIndex = 0;
    this.hasReceivedStateSnapshot = false;
    this.errorMessage = null;
    appState.setHasPendingApproval(false, '');

    this.openAgentStateStream(this.selectedInstanceUuid, cascadeId);
  }

  private findSummaryStepCount(cascadeId: string): number {
    for (let i = 0; i < this.summaries.length; i++) {
      if (this.summaries[i].cascadeId === cascadeId) {
        return this.summaries[i].stepCount;
      }
    }
    return 0;
  }

  private openAgentStateStream(instanceUuid: string, cascadeId: string): void {
    if (this.agentStateStream !== null) {
      this.agentStateStream.cancel();
      this.agentStateStream = null;
    }
    if (this.stateRetryTimerId >= 0) {
      clearTimeout(this.stateRetryTimerId);
      this.stateRetryTimerId = -1;
    }

    this.agentStreamSeq++;
    const seq = this.agentStreamSeq;
    const subscriberId = RemoteWorkspaceController.generateUuid();
    this.activeSubscriberId = subscriberId;

    const knownStepCount = this.findSummaryStepCount(cascadeId);
    const startIndex = knownStepCount > 0 ? Math.max(0, knownStepCount - 60) : 0;
    const endIndex = knownStepCount > 0 ? knownStepCount + 20 : 0;
    const reqBytes = AgentCodec.encodeStreamAgentStateRequest(cascadeId, subscriberId, startIndex, endIndex);

    let fallbackTriggered = false;
    let receivedFrames = 0;

    this.agentStateStream = this.client.openStreamRpc(instanceUuid, RPC_STREAM_AGENT_STATE, reqBytes, {
      onMessage: (protoBytes: Uint8Array) => {
        if (this.disposed || seq !== this.agentStreamSeq) {
          return;
        }
        this.stateRetryAttempt = 0;
        receivedFrames++;
        try {
          const update = AgentCodec.decodeStreamAgentStateResponse(protoBytes);
          this.hasReceivedStateSnapshot = true;
          if (update !== null) {
            this.store.applyAgentStateUpdate(update);
            this.flushStoreToTrace();
            const su = update.stepsUpdate;
            if (receivedFrames <= 3 || su !== null) {
              hilog.info(
                DOMAIN,
                TAG,
                'AgentState 更新: frame=%{public}d, status=%{public}d, suSteps=%{public}d, total=%{public}d, page=%{public}d..%{public}d, waiting=%{public}d, storeSteps=%{public}d',
                receivedFrames,
                update.status,
                su !== null ? su.steps.length : -1,
                su !== null ? su.totalLength : -1,
                su !== null ? su.pageStart : -1,
                su !== null ? su.pageEnd : -1,
                update.waitingSteps.length,
                this.steps.length
              );
            }
            if (this.steps.length === 0 && !fallbackTriggered &&
              (knownStepCount > 0 || (su !== null && su.totalLength > 0))) {
              fallbackTriggered = true;
              this.fallbackFetchTrajectory(instanceUuid, cascadeId, seq).catch(() => {});
            }
          }
        } catch (e) {
          const msg = e instanceof Error ? e.message : String(e);
          hilog.error(DOMAIN, TAG, 'AgentState 解码异常: bytes=%{public}d, err=%{public}s', protoBytes.length, msg);
        }
      },
      onError: (err: BoqRpcError) => {
        if (this.disposed || seq !== this.agentStreamSeq) {
          return;
        }
        this.agentStateStream = null;
        if (err.authRequired) {
          this.enterAuthRequired();
          return;
        }
        if (this.steps.length === 0 && !fallbackTriggered) {
          fallbackTriggered = true;
          this.fallbackFetchTrajectory(instanceUuid, cascadeId, seq).catch(() => {});
        }
        this.scheduleStateReconnect(instanceUuid, cascadeId, seq);
      },
      onClose: () => {
        if (this.disposed || seq !== this.agentStreamSeq) {
          return;
        }
        this.agentStateStream = null;
        this.scheduleStateReconnect(instanceUuid, cascadeId, seq);
      }
    });
  }

  private scheduleStateReconnect(instanceUuid: string, cascadeId: string, seq: number): void {
    if (this.disposed || seq !== this.agentStreamSeq || this.isAuthRequired) {
      return;
    }
    const delays = [1000, 2000, 5000, 10000];
    const delayMs = delays[Math.min(this.stateRetryAttempt, delays.length - 1)];
    this.stateRetryAttempt++;
    this.stateRetryTimerId = setTimeout(() => {
      if (!this.disposed && seq === this.agentStreamSeq && !this.isAuthRequired &&
        this.activeCascadeId === cascadeId && this.selectedInstanceUuid === instanceUuid) {
        this.openAgentStateStream(instanceUuid, cascadeId);
      }
    }, delayMs);
  }

  private async fallbackFetchTrajectory(instanceUuid: string, cascadeId: string, seq: number): Promise<void> {
    try {
      const req = AgentCodec.encodeGetCascadeTrajectoryRequest(cascadeId);
      const resp = await this.client.unaryRpc(instanceUuid, RPC_GET_CASCADE_TRAJECTORY, req);
      if (this.disposed || seq !== this.agentStreamSeq) {
        return;
      }
      const snapshot = AgentCodec.decodeGetCascadeTrajectoryResponse(resp);
      snapshot.conversationId = cascadeId;
      this.hasReceivedStateSnapshot = true;
      this.store.applyAgentStateUpdate(snapshot);
      this.flushStoreToTrace();
      hilog.info(
        DOMAIN,
        TAG,
        'GetCascadeTrajectory 兜底成功: steps=%{public}d, total=%{public}d',
        this.steps.length,
        this.totalStepCount
      );
    } catch (e) {
      const msg = e instanceof Error ? e.message : String(e);
      hilog.warn(DOMAIN, TAG, 'GetCascadeTrajectory 兜底失败: %{public}s', msg);
    }
  }

  private flushStoreToTrace(): void {
    this.activeRunStatus = this.store.runStatus;
    this.totalStepCount = this.store.totalLength;
    this.pageStartIndex = this.store.pageStart;
    this.steps = this.store.getOrderedSteps();
    const waits = this.store.getWaitingInteractions();
    this.waitingInteractions = waits;

    if (waits.length > 0) {
      appState.setHasPendingApproval(true, waits[0].title);
    } else {
      appState.setHasPendingApproval(false, '');
    }
    if (this.activeTitle === '加载会话中...' || this.activeTitle.length === 0) {
      this.refreshActiveMetadataFromSummaries(this.summaries);
    }
  }

  /**
   * 向前翻页加载更早的历史对话步骤
   */
  async loadOlderSteps(): Promise<void> {
    if (this.disposed || this.isLoadingOlder || this.selectedInstanceUuid.length === 0 ||
      this.activeCascadeId.length === 0 || this.activeSubscriberId.length === 0) {
      return;
    }
    const curStart = this.pageStartIndex;
    if (curStart <= 0) {
      return;
    }
    const nextStart = Math.max(0, curStart - 60);
    const endIdx = this.store.pageEnd > 0 ? this.store.pageEnd : this.totalStepCount;
    this.isLoadingOlder = true;
    try {
      const req = AgentCodec.encodeRequestAgentStatePageUpdate(
        this.activeCascadeId,
        this.activeSubscriberId,
        nextStart,
        endIdx
      );
      await this.client.unaryRpc(this.selectedInstanceUuid, RPC_REQUEST_AGENT_PAGE, req);
    } catch (e) {
      this.handleRpcError(e, '加载历史步骤失败');
    } finally {
      this.isLoadingOlder = false;
    }
  }

  /**
   * 在当前工作区新建一个对话会话
   */
  async createNewConversation(workspaceUri?: string): Promise<string> {
    if (this.selectedInstanceUuid.length === 0) {
      appState.showToast('未连接远程主机');
      return '';
    }
    const uris: string[] = [];
    const targetWs = workspaceUri !== undefined && workspaceUri.length > 0
      ? workspaceUri
      : this.activeWorkspaceUri;
    if (targetWs.length > 0) {
      uris.push(targetWs);
    }
    const modelEnum = this.selectedModel ? this.selectedModel.modelEnum : 0;

    try {
      const req = AgentCodec.encodeStartCascadeRequest(uris, modelEnum);
      const resp = await this.client.unaryRpc(this.selectedInstanceUuid, RPC_START_CASCADE, req);
      const newCascadeId = AgentCodec.decodeStartCascadeResponse(resp);
      if (newCascadeId.length > 0) {
        this.selectConversation(newCascadeId);
        this.activeTitle = '新对话';
        return newCascadeId;
      }
      return '';
    } catch (e) {
      this.handleRpcError(e, '新建对话失败');
      return '';
    }
  }

  /**
   * 调起系统图库选择图片作为原生工作台待发附件
   */
  async pickNativeAttachments(): Promise<void> {
    const picked = await AttachmentPicker.pickImagesForInjection();
    if (picked.length === 0) {
      return;
    }
    const next = this.pendingAttachments.slice();
    for (let i = 0; i < picked.length; i++) {
      if (next.length >= AppConstants.MAX_ATTACHMENT_COUNT) {
        appState.showToast(`最多添加 ${AppConstants.MAX_ATTACHMENT_COUNT} 个附件`);
        break;
      }
      const item = picked[i];
      next.push({
        id: `${Date.now()}_${i}`,
        name: item.name,
        mime: item.mime,
        b64: item.b64,
        thumbnailDataURL: `data:${item.mime};base64,${item.b64}`,
        isImage: item.mime.startsWith('image/')
      });
    }
    this.pendingAttachments = next;
  }

  removeNativeAttachment(index: number): void {
    if (index < 0 || index >= this.pendingAttachments.length) {
      return;
    }
    const next = this.pendingAttachments.slice();
    next.splice(index, 1);
    this.pendingAttachments = next;
  }

  /**
   * 发送消息与待发图片附件至远程计算机会话（若无活跃会话则自动 StartCascade）
   */
  async sendMessage(rawText: string): Promise<boolean> {
    const text = rawText.trim();
    if ((text.length === 0 && this.pendingAttachments.length === 0) || this.selectedInstanceUuid.length === 0) {
      return false;
    }
    if (this.isSending) {
      return false;
    }

    this.isSending = true;
    try {
      let targetCascadeId = this.activeCascadeId;
      if (targetCascadeId.length === 0) {
        targetCascadeId = await this.createNewConversation();
        if (targetCascadeId.length === 0) {
          return false;
        }
      }

      const uploadedRefs: UploadedMediaRef[] = [];
      for (let i = 0; i < this.pendingAttachments.length; i++) {
        const att = this.pendingAttachments[i];
        const rawBytes = base64Decode(att.b64);
        const mediaReq = AgentCodec.encodeSaveMediaAsArtifactRequest(att.mime, rawBytes, att.name);
        const mediaResp = await this.client.unaryRpc(this.selectedInstanceUuid, RPC_SAVE_MEDIA, mediaReq);
        const uri = AgentCodec.decodeSaveMediaAsArtifactResponse(mediaResp);
        if (uri.length > 0) {
          uploadedRefs.push({
            uri: uri,
            mimeType: att.mime,
            displayName: att.name
          });
        }
      }

      const msgId = RemoteWorkspaceController.generateUuid();
      const req = AgentCodec.encodeSendUserMessageRequest(
        targetCascadeId,
        text,
        this.selectedModel,
        uploadedRefs,
        msgId
      );
      await this.client.unaryRpc(this.selectedInstanceUuid, RPC_SEND_USER_MESSAGE, req);
      this.pendingAttachments = [];
      Haptics.success();
      return true;
    } catch (e) {
      this.handleRpcError(e, '发送消息失败');
      return false;
    } finally {
      this.isSending = false;
    }
  }

  /**
   * 中断当前 AI 任务生成
   */
  async cancelGeneration(): Promise<void> {
    if (this.selectedInstanceUuid.length === 0 || this.activeCascadeId.length === 0) {
      return;
    }
    try {
      const req = AgentCodec.encodeCancelCascadeRequest(this.activeCascadeId);
      await this.client.unaryRpc(this.selectedInstanceUuid, RPC_CANCEL_CASCADE, req);
      appState.showToast('已发送停止请求');
    } catch (e) {
      this.handleRpcError(e, '停止生成失败');
    }
  }

  /**
   * 提交工具 / 命令 / 文件权限审批结果
   */
  async respondInteraction(
    interaction: PendingInteractionInfo,
    allow: boolean,
    editedCommand: string = ''
  ): Promise<void> {
    if (this.selectedInstanceUuid.length === 0 || this.activeCascadeId.length === 0) {
      return;
    }
    try {
      const req = AgentCodec.encodeHandleUserInteractionRequest(
        this.activeCascadeId,
        this.store.trajectoryId,
        interaction.stepIndex,
        interaction,
        allow,
        editedCommand
      );
      await this.client.unaryRpc(this.selectedInstanceUuid, RPC_HANDLE_INTERACTION, req);
      Haptics.impact();
      appState.showToast(allow ? '已批准继续执行' : '已拒绝该操作');
    } catch (e) {
      this.handleRpcError(e, '提交审批结果失败');
    }
  }

  /**
   * 拉取指定代码编辑步骤对应的全量文件 Diff 并在原生抽屉展示
   */
  async openTurnDiff(stepIndex: number): Promise<void> {
    if (this.selectedInstanceUuid.length === 0 || this.activeCascadeId.length === 0) {
      return;
    }
    this.isLoadingDiff = true;
    this.activeDiffData = null;
    this.showDiffSheet = true;
    try {
      const req = AgentCodec.encodeGetTurnDiffRequest(this.activeCascadeId, stepIndex);
      const resp = await this.client.unaryRpc(this.selectedInstanceUuid, RPC_GET_TURN_DIFF, req);
      this.activeDiffData = AgentCodec.decodeGetTurnDiffResponse(resp, stepIndex);
    } catch (e) {
      this.handleRpcError(e, '加载代码变更详情失败');
    } finally {
      this.isLoadingDiff = false;
    }
  }

  closeTurnDiff(): void {
    this.showDiffSheet = false;
  }

  private enterAuthRequired(): void {
    this.isAuthRequired = true;
    this.isConnecting = false;
    this.stopAllStreams();
  }

  private handleRpcError(err: Object, fallbackPrefix: string): void {
    if (err instanceof BoqRpcError) {
      if (err.authRequired) {
        this.enterAuthRequired();
        return;
      }
      this.errorMessage = err.message;
      appState.showToast(err.message);
      return;
    }
    const msg = err instanceof Error ? err.message : String(err);
    const full = `${fallbackPrefix}：${msg}`;
    this.errorMessage = full;
    appState.showToast(full);
  }

  private stopAllStreams(): void {
    this.summaryStreamSeq++;
    this.agentStreamSeq++;
    if (this.summariesStream !== null) {
      this.summariesStream.cancel();
      this.summariesStream = null;
    }
    if (this.agentStateStream !== null) {
      this.agentStateStream.cancel();
      this.agentStateStream = null;
    }
    if (this.summaryRetryTimerId >= 0) {
      clearTimeout(this.summaryRetryTimerId);
      this.summaryRetryTimerId = -1;
    }
    if (this.stateRetryTimerId >= 0) {
      clearTimeout(this.stateRetryTimerId);
      this.stateRetryTimerId = -1;
    }
  }

  dispose(): void {
    this.disposed = true;
    this.stopAllStreams();
    if (this.pollTimerId >= 0) {
      clearInterval(this.pollTimerId);
      this.pollTimerId = -1;
    }
  }

  private static generateUuid(): string {
    const hex = '0123456789abcdef';
    let out = '';
    for (let i = 0; i < 36; i++) {
      if (i === 8 || i === 13 || i === 18 || i === 23) {
        out += '-';
      } else if (i === 14) {
        out += '4';
      } else if (i === 19) {
        out += hex.charAt(8 + Math.floor(Math.random() * 4));
      } else {
        out += hex.charAt(Math.floor(Math.random() * 16));
      }
    }
    return out;
  }
}
