/**
 * Boq HTTP 中继及 Antigravity LanguageServer 强类型领域模型（纯 ArkTS，无 @kit.* 依赖）
 */

export enum InstanceStatus {
  UNSPECIFIED = 0,
  CONNECTED = 1,
  DISCONNECTED = 2,
  IDLE = 3
}

export enum CascadeRunStatus {
  UNSPECIFIED = 0,
  IDLE = 1,
  RUNNING = 2,
  CANCELING = 3,
  BUSY = 4
}

export enum CortexStepStatus {
  UNSPECIFIED = 0,
  PENDING = 1,
  RUNNING = 2,
  DONE = 3,
  INVALID = 4,
  CLEARED = 5,
  CANCELED = 6,
  ERROR = 7,
  GENERATING = 8,
  WAITING = 9,
  QUEUED = 11,
  INTERRUPTED = 12
}

export enum PermissionScope {
  UNSPECIFIED = 0,
  ONCE = 1,
  CONVERSATION = 2,
  WORKSPACE = 3,
  GLOBAL = 4,
  PROJECT = 5
}

export interface RemoteInstance {
  uuid: string;
  name: string;
  version: string;
  supportsChunking: boolean;
  webrtcMeshReady: boolean;
  status: number;
  lastUpdatedSec: number;
}

export interface RemoteProjectInfo {
  id: string;
  name: string;
  updatedAtSec: number;
  isWorkspaceOnly: boolean;
  archived: boolean;
  backendType: number;
}

export interface RemoteModelOption {
  label: string;
  modelId: string;
  modelEnum: number;
  aliasEnum: number;
  disabled: boolean;
  isRecommended: boolean;
  supportsImages: boolean;
  remainingFraction: number;
  description: string;
}

export interface UserStatusInfo {
  isPro: boolean;
  name: string;
  email: string;
  models: RemoteModelOption[];
}

export type InteractionKind =
  | 'run_command'
  | 'send_command_input'
  | 'file_permission'
  | 'permission'
  | 'approval'
  | 'other';

export interface PendingInteractionInfo {
  kind: InteractionKind;
  stepIndex: number;
  title: string;
  detail: string;
  proposedCommand: string;
  targetPath: string;
  reason: string;
  actionDescription: string;
}

export interface ConversationSummary {
  cascadeId: string;
  summary: string;
  stepCount: number;
  status: number;
  lastModifiedSec: number;
  createdSec: number;
  trajectoryId: string;
  workspaceName: string;
  workspaceUri: string;
  branchName: string;
  projectId: string;
  waitingCount: number;
  hasRunningSubagents: boolean;
}

export type StepVisualKind =
  | 'user_input'
  | 'planner_response'
  | 'run_command'
  | 'code_action'
  | 'tool_generic';

export interface ConversationStep {
  stepIndex: number;
  stepType: number;
  status: number;
  kind: StepVisualKind;
  createdAtSec: number;
  toolSummary: string;
  toolAction: string;
  errorMessage: string;
  userText: string;
  attachmentCount: number;
  thinkingText: string;
  thinkingDurationSec: number;
  responseText: string;
  toolCallNames: string[];
  commandLine: string;
  proposedCommandLine: string;
  cwd: string;
  exitCode: number | null;
  commandOutput: string;
  userRejected: boolean;
  editInstruction: string;
  editTargetUri: string;
  editAdditions: number;
  editDeletions: number;
  pendingInteraction: PendingInteractionInfo | null;
}

export interface WaitingStepEntry {
  stepIndex: number;
  step: ConversationStep;
}

export interface StepsUpdateData {
  indices: number[];
  steps: ConversationStep[];
  totalLength: number;
  hasPageBounds: boolean;
  pageStart: number;
  pageEnd: number;
}

export interface AgentStateUpdateData {
  conversationId: string;
  trajectoryId: string;
  status: number;
  fullyIdle: boolean;
  stepsUpdate: StepsUpdateData | null;
  waitingSteps: WaitingStepEntry[];
}

export interface SummaryUpdatesBatch {
  updates: ConversationSummary[];
  deletes: string[];
}

export interface TurnFileDiff {
  fileUri: string;
  displayPath: string;
  additions: number;
  deletions: number;
  originalContents: string;
  modifiedContents: string;
  isArtifactFile: boolean;
}

export interface TurnDiffData {
  stepIndex: number;
  totalAdditions: number;
  totalDeletions: number;
  files: TurnFileDiff[];
}

export interface UploadedMediaRef {
  uri: string;
  mimeType: string;
  displayName: string;
}

export interface NativePendingAttachment {
  id: string;
  name: string;
  mime: string;
  b64: string;
  thumbnailDataURL: string;
  isImage: boolean;
}

export function createDefaultStep(stepIndex: number): ConversationStep {
  return {
    stepIndex: stepIndex,
    stepType: 0,
    status: CortexStepStatus.UNSPECIFIED,
    kind: 'tool_generic',
    createdAtSec: 0,
    toolSummary: '',
    toolAction: '',
    errorMessage: '',
    userText: '',
    attachmentCount: 0,
    thinkingText: '',
    thinkingDurationSec: 0,
    responseText: '',
    toolCallNames: [],
    commandLine: '',
    proposedCommandLine: '',
    cwd: '',
    exitCode: null,
    commandOutput: '',
    userRejected: false,
    editInstruction: '',
    editTargetUri: '',
    editAdditions: 0,
    editDeletions: 0,
    pendingInteraction: null
  };
}
