import {
  AgentStateUpdateData,
  CascadeRunStatus,
  ConversationStep,
  ConversationSummary,
  CortexStepStatus,
  PendingInteractionInfo
} from './AgentModels';

/**
 * 纯 ArkTS 会话摘要与活跃轨迹状态归并器（零 @kit.* 依赖，可独立单测验证）
 */
export class ConversationStore {
  private readonly summaryMap: Map<string, ConversationSummary> = new Map<string, ConversationSummary>();
  private readonly stepMap: Map<number, ConversationStep> = new Map<number, ConversationStep>();

  activeCascadeId: string = '';
  trajectoryId: string = '';
  runStatus: number = CascadeRunStatus.UNSPECIFIED;
  totalLength: number = 0;
  pageStart: number = 0;
  pageEnd: number = 0;

  clearAll(): void {
    this.summaryMap.clear();
    this.resetActiveSession('');
  }

  resetActiveSession(cascadeId: string): void {
    this.activeCascadeId = cascadeId;
    this.trajectoryId = '';
    this.runStatus = CascadeRunStatus.UNSPECIFIED;
    this.totalLength = 0;
    this.pageStart = 0;
    this.pageEnd = 0;
    this.stepMap.clear();
  }

  applySummariesUpdate(updates: ConversationSummary[], deletes: string[]): ConversationSummary[] {
    for (let i = 0; i < updates.length; i++) {
      const item = updates[i];
      this.summaryMap.set(item.cascadeId, item);
    }
    for (let i = 0; i < deletes.length; i++) {
      this.summaryMap.delete(deletes[i]);
    }
    return this.getSortedSummaries();
  }

  getSortedSummaries(): ConversationSummary[] {
    const arr: ConversationSummary[] = [];
    this.summaryMap.forEach((value: ConversationSummary) => {
      arr.push(value);
    });
    arr.sort((a: ConversationSummary, b: ConversationSummary): number => {
      if (a.lastModifiedSec !== b.lastModifiedSec) {
        return b.lastModifiedSec - a.lastModifiedSec;
      }
      return b.createdSec - a.createdSec;
    });
    return arr;
  }

  applyAgentStateUpdate(update: AgentStateUpdateData): void {
    if (update.conversationId.length > 0 &&
      this.activeCascadeId.length > 0 &&
      update.conversationId !== this.activeCascadeId) {
      return;
    }

    if (update.trajectoryId.length > 0) {
      this.trajectoryId = update.trajectoryId;
    }
    if (update.status > 0) {
      this.runStatus = update.status;
    } else if (update.fullyIdle) {
      this.runStatus = CascadeRunStatus.IDLE;
    }

    if (update.stepsUpdate !== null) {
      const su = update.stepsUpdate;
      if (su.totalLength > 0) {
        this.totalLength = su.totalLength;
      }
      if (su.hasPageBounds) {
        this.pageStart = su.pageStart;
        this.pageEnd = su.pageEnd;
      }
      for (let i = 0; i < su.steps.length; i++) {
        const s = su.steps[i];
        this.stepMap.set(s.stepIndex, s);
      }
    }

    // 使用 waiting_steps 补充或覆盖当前处于 WAITING 的交互详情
    for (let i = 0; i < update.waitingSteps.length; i++) {
      const ws = update.waitingSteps[i];
      const existing = this.stepMap.get(ws.stepIndex);
      if (existing) {
        if (ws.step.pendingInteraction !== null) {
          existing.pendingInteraction = ws.step.pendingInteraction;
        }
        existing.status = CortexStepStatus.WAITING;
      } else {
        this.stepMap.set(ws.stepIndex, ws.step);
      }
    }
  }

  getOrderedSteps(): ConversationStep[] {
    const out: ConversationStep[] = [];
    this.stepMap.forEach((step: ConversationStep) => {
      out.push(step);
    });
    out.sort((a: ConversationStep, b: ConversationStep): number => a.stepIndex - b.stepIndex);
    return out;
  }

  getWaitingInteractions(): PendingInteractionInfo[] {
    const ordered = this.getOrderedSteps();
    const out: PendingInteractionInfo[] = [];
    for (let i = 0; i < ordered.length; i++) {
      const step = ordered[i];
      if (step.status === CortexStepStatus.WAITING && step.pendingInteraction !== null) {
        out.push(step.pendingInteraction);
      }
    }
    return out;
  }
}
