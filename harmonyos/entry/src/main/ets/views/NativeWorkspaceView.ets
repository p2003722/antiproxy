import { pasteboard } from '@kit.BasicServicesKit';
import {
  CascadeRunStatus,
  ConversationStep,
  CortexStepStatus,
  PendingInteractionInfo
} from '../protocol/AgentModels';
import { RemoteWorkspaceController } from '../protocol/RemoteWorkspaceController';
import { appState } from '../state/AppState';
import { ConversationDrawerSheet } from './ConversationDrawerSheet';
import { TurnDiffSheet } from './TurnDiffSheet';

interface ReplySegment {
  isCode: boolean;
  lang: string;
  content: string;
}

/**
 * 独立响应式步骤卡片（配合稳定 key 避免流式增量更新时重建整行引发闪烁）
 */
@ComponentV2
struct NativeStepCard {
  @Param step: ConversationStep = {
    stepIndex: 0,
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
  @Event onOpenDiff: (stepIndex: number) => void = () => {};
  @Event onRespondInteraction: (interaction: PendingInteractionInfo, allow: boolean) => void = () => {};

  @Local thinkingExpanded: boolean = false;
  @Local cmdOutputExpanded: boolean | null = null;

  private isCmdExpanded(): boolean {
    if (this.cmdOutputExpanded !== null) {
      return this.cmdOutputExpanded;
    }
    return (this.step.exitCode !== null && this.step.exitCode !== 0) ||
      this.step.status === CortexStepStatus.RUNNING;
  }

  private copyCodeText(text: string): void {
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      pasteboard.getSystemPasteboard().setDataSync(data);
      appState.showToast('已复制代码');
    } catch (_) {
      appState.showToast('复制失败');
    }
  }

  private splitReplySegments(text: string): ReplySegment[] {
    const segments: ReplySegment[] = [];
    const lines = text.split(/\r?\n/);
    let inCode = false;
    let codeLang = '';
    let buf: string[] = [];

    for (let i = 0; i < lines.length; i++) {
      const line = lines[i];
      const trimmed = line.trim();
      if (!inCode && trimmed.startsWith('```')) {
        if (buf.length > 0) {
          const para = buf.join('\n').trim();
          if (para.length > 0) {
            segments.push({ isCode: false, lang: '', content: para });
          }
          buf = [];
        }
        inCode = true;
        codeLang = trimmed.slice(3).trim();
      } else if (inCode && trimmed === '```') {
        segments.push({ isCode: true, lang: codeLang, content: buf.join('\n') });
        buf = [];
        inCode = false;
        codeLang = '';
      } else {
        buf.push(line);
      }
    }

    if (buf.length > 0) {
      const tail = inCode ? buf.join('\n') : buf.join('\n').trim();
      if (tail.length > 0) {
        segments.push({ isCode: inCode, lang: codeLang, content: tail });
      }
    }
    return segments;
  }

  @Builder
  PendingApprovalCard(interaction: PendingInteractionInfo) {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Row()
          .width(8)
          .height(8)
          .borderRadius(999)
          .backgroundColor($r('app.color.agy_orange'))
        Text(interaction.title)
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.agy_orange'))
          .layoutWeight(1)
      }
      .width('100%')

      if (interaction.detail.length > 0) {
        Text(interaction.detail)
          .fontSize(13)
          .fontFamily(interaction.proposedCommand.length > 0 || interaction.targetPath.length > 0 ? 'monospace' : 'sans-serif')
          .fontColor($r('app.color.agy_primary'))
          .padding(10)
          .width('100%')
          .backgroundColor($r('app.color.agy_fill_weak'))
          .borderRadius(10)
          .copyOption(CopyOptions.LocalDevice)
      }

      if (interaction.kind === 'other') {
        Text('提示：若需要选择特殊参数，可点顶栏「网页」按钮前往完整页面确认')
          .fontSize(11.5)
          .fontColor($r('app.color.agy_text_secondary'))
      }

      Row({ space: 10 }) {
        Button('拒绝')
          .layoutWeight(1)
          .height(38)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.agy_primary'))
          .backgroundColor($r('app.color.agy_fill_weak'))
          .borderRadius(999)
          .onClick(() => {
            this.onRespondInteraction(interaction, false);
          })

        Button('允许执行')
          .layoutWeight(1)
          .height(38)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.agy_on_primary'))
          .backgroundColor($r('app.color.agy_primary'))
          .borderRadius(999)
          .onClick(() => {
            this.onRespondInteraction(interaction, true);
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding(14)
    .backgroundColor('#14FF9500')
    .borderRadius(16)
    .border({ width: 1, color: '#66FF9500' })
  }

  build() {
    Column({ space: 8 }) {
      if (this.step.kind === 'user_input') {
        Row() {
          Blank().layoutWeight(1)
          Column({ space: 4 }) {
            if (this.step.attachmentCount > 0) {
              Text(`附加 ${this.step.attachmentCount} 个媒体文件`)
                .fontSize(11)
                .fontColor($r('app.color.agy_on_primary'))
                .opacity(0.8)
            }
            if (this.step.userText.length > 0) {
              Text(this.step.userText)
                .fontSize(14.5)
                .lineHeight(21)
                .fontColor($r('app.color.agy_on_primary'))
                .copyOption(CopyOptions.LocalDevice)
            }
          }
          .alignItems(HorizontalAlign.End)
          .padding({ left: 14, right: 14, top: 10, bottom: 10 })
          .backgroundColor($r('app.color.agy_primary'))
          .borderRadius(18)
          .constraintSize({ maxWidth: '84%' })
        }
        .width('100%')
      } else if (this.step.kind === 'planner_response') {
        Column({ space: 10 }) {
          if (this.step.thinkingText.length > 0) {
            Column({ space: 6 }) {
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.bolt'))
                  .fontSize(12)
                  .fontColor([$r('app.color.agy_text_secondary')])
                Text(this.step.thinkingDurationSec > 0 ? `思考过程 · ${this.step.thinkingDurationSec}s` : '思考过程')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.agy_text_secondary'))
                Blank().layoutWeight(1)
                SymbolGlyph($r('sys.symbol.chevron_down'))
                  .fontSize(10)
                  .fontColor([$r('app.color.agy_text_tertiary')])
                  .rotate({ angle: this.thinkingExpanded ? 180 : 0 })
              }
              .width('100%')
              .onClick(() => {
                this.thinkingExpanded = !this.thinkingExpanded;
              })

              if (this.thinkingExpanded) {
                Text(this.step.thinkingText)
                  .fontSize(12.5)
                  .lineHeight(18)
                  .fontColor($r('app.color.agy_text_secondary'))
                  .width('100%')
                  .copyOption(CopyOptions.LocalDevice)
              }
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 8, bottom: 8 })
            .backgroundColor($r('app.color.agy_fill_faint'))
            .borderRadius(12)
            .border({ width: 0.5, color: $r('app.color.agy_hairline') })
          }

          if (this.step.responseText.length > 0) {
            Column({ space: 10 }) {
              ForEach(this.splitReplySegments(this.step.responseText), (seg: ReplySegment, sIdx: number) => {
                if (seg.isCode) {
                  Column({ space: 0 }) {
                    Row({ space: 8 }) {
                      Text(seg.lang.length > 0 ? seg.lang : 'code')
                        .fontSize(11)
                        .fontFamily('monospace')
                        .fontColor($r('app.color.agy_text_secondary'))
                      Blank().layoutWeight(1)
                      Text('复制')
                        .fontSize(11)
                        .fontWeight(FontWeight.Medium)
                        .fontColor($r('app.color.agy_primary'))
                        .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                        .backgroundColor($r('app.color.agy_fill_weak'))
                        .borderRadius(6)
                        .onClick(() => {
                          this.copyCodeText(seg.content);
                        })
                    }
                    .width('100%')
                    .padding({ left: 12, right: 10, top: 7, bottom: 7 })
                    .backgroundColor($r('app.color.agy_fill_weak'))

                    Scroll() {
                      Text(seg.content)
                        .fontSize(12.5)
                        .lineHeight(18)
                        .fontFamily('monospace')
                        .fontColor($r('app.color.agy_primary'))
                        .padding(12)
                        .copyOption(CopyOptions.LocalDevice)
                    }
                    .scrollable(ScrollDirection.Horizontal)
                    .width('100%')
                  }
                  .width('100%')
                  .backgroundColor($r('app.color.agy_fill_faint'))
                  .borderRadius(12)
                  .border({ width: 0.5, color: $r('app.color.agy_hairline') })
                  .clip(true)
                } else {
                  Text(seg.content)
                    .fontSize(15)
                    .lineHeight(22.5)
                    .fontColor($r('app.color.agy_primary'))
                    .width('100%')
                    .copyOption(CopyOptions.LocalDevice)
                }
              }, (_seg: ReplySegment, sIdx: number) => `${this.step.stepIndex}_seg_${sIdx}`)
            }
            .width('100%')
          } else if (this.step.status === CortexStepStatus.GENERATING || this.step.status === CortexStepStatus.RUNNING) {
            Row({ space: 8 }) {
              LoadingProgress().width(16).height(16).color($r('app.color.agy_primary'))
              Text('正在思考与输出...')
                .fontSize(13)
                .fontColor($r('app.color.agy_text_secondary'))
            }
            .padding({ top: 4, bottom: 4 })
          }

          if (this.step.toolCallNames.length > 0) {
            Row({ space: 6 }) {
              ForEach(this.step.toolCallNames, (tool: string, tIdx: number) => {
                Text(tool)
                  .fontSize(11)
                  .fontFamily('monospace')
                  .fontColor($r('app.color.agy_text_secondary'))
                  .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                  .backgroundColor($r('app.color.agy_fill_faint'))
                  .borderRadius(999)
                  .border({ width: 0.5, color: $r('app.color.agy_hairline') })
              }, (tool: string, tIdx: number) => `${this.step.stepIndex}_tool_${tIdx}_${tool}`)
            }
            .width('100%')
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      } else if (this.step.kind === 'run_command') {
        Column({ space: 8 }) {
          Row({ space: 8 }) {
            Text('$')
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontFamily('monospace')
              .fontColor($r('app.color.agy_text_secondary'))
            Text(
              this.step.commandLine.length > 0
                ? this.step.commandLine
                : (this.step.proposedCommandLine.length > 0 ? this.step.proposedCommandLine : this.step.toolSummary)
            )
              .fontSize(12.5)
              .fontFamily('monospace')
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.agy_primary'))
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
              .copyOption(CopyOptions.LocalDevice)

            if (this.step.exitCode !== null && this.step.status === CortexStepStatus.DONE) {
              Text(this.step.exitCode === 0 ? '退出 0' : `退出 ${this.step.exitCode}`)
                .fontSize(10.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.step.exitCode === 0 ? $r('app.color.agy_green') : $r('app.color.agy_red'))
                .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                .backgroundColor(this.step.exitCode === 0 ? '#1A34C759' : '#1AFF3B30')
                .borderRadius(999)
            } else if (this.step.status === CortexStepStatus.RUNNING) {
              LoadingProgress().width(14).height(14).color($r('app.color.agy_primary'))
            }
          }
          .width('100%')

          if (this.step.commandOutput.length > 0) {
            Row({ space: 6 }) {
              Text(this.isCmdExpanded() ? '收起输出' : '查看终端输出')
                .fontSize(11.5)
                .fontColor($r('app.color.agy_text_secondary'))
              SymbolGlyph($r('sys.symbol.chevron_down'))
                .fontSize(10)
                .fontColor([$r('app.color.agy_text_tertiary')])
                .rotate({ angle: this.isCmdExpanded() ? 180 : 0 })
            }
            .onClick(() => {
              this.cmdOutputExpanded = !this.isCmdExpanded();
            })

            if (this.isCmdExpanded()) {
              Scroll() {
                Text(this.step.commandOutput)
                  .fontSize(11.5)
                  .lineHeight(17)
                  .fontFamily('monospace')
                  .fontColor($r('app.color.agy_text_secondary'))
                  .copyOption(CopyOptions.LocalDevice)
              }
              .scrollable(ScrollDirection.Horizontal)
              .width('100%')
              .constraintSize({ maxHeight: 220 })
              .padding(10)
              .backgroundColor($r('app.color.agy_fill_weak'))
              .borderRadius(10)
            }
          }
        }
        .width('100%')
        .padding(12)
        .backgroundColor($r('app.color.agy_fill_faint'))
        .borderRadius(14)
        .border({ width: 0.5, color: $r('app.color.agy_hairline') })
      } else if (this.step.kind === 'code_action') {
        Row({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.doc'))
            .fontSize(15)
            .fontColor([$r('app.color.agy_text_secondary')])

          Column({ space: 3 }) {
            Text(
              this.step.toolSummary.length > 0
                ? this.step.toolSummary
                : (this.step.editInstruction.length > 0 ? this.step.editInstruction : '代码变更步骤')
            )
              .fontSize(13.5)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.agy_primary'))
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })

            Row({ space: 8 }) {
              Text(`+${this.step.editAdditions}`)
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.agy_green'))
              Text(`-${this.step.editDeletions}`)
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.agy_red'))
              if (this.step.editTargetUri.length > 0) {
                Text(this.step.editTargetUri)
                  .fontSize(11)
                  .fontColor($r('app.color.agy_text_tertiary'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
              }
            }
            .width('100%')
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Text('Diff')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.agy_primary'))
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .backgroundColor($r('app.color.agy_fill_weak'))
            .borderRadius(999)
            .onClick(() => {
              this.onOpenDiff(this.step.stepIndex);
            })
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .backgroundColor($r('app.color.agy_fill_faint'))
        .borderRadius(14)
        .border({ width: 0.5, color: $r('app.color.agy_hairline') })
      } else {
        Row({ space: 8 }) {
          if (this.step.status === CortexStepStatus.RUNNING) {
            LoadingProgress().width(14).height(14).color($r('app.color.agy_primary'))
          } else {
            Row()
              .width(6)
              .height(6)
              .borderRadius(999)
              .backgroundColor(
                this.step.status === CortexStepStatus.ERROR
                  ? $r('app.color.agy_red')
                  : $r('app.color.agy_text_tertiary')
              )
          }
          Text(
            this.step.toolSummary.length > 0
              ? this.step.toolSummary
              : (this.step.toolAction.length > 0 ? this.step.toolAction : `执行步骤 #${this.step.stepIndex + 1}`)
          )
            .fontSize(12.5)
            .fontColor($r('app.color.agy_text_secondary'))
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 8, bottom: 8 })
        .backgroundColor($r('app.color.agy_fill_faint'))
        .borderRadius(12)
      }

      if (this.step.errorMessage.length > 0) {
        Text(`异常：${this.step.errorMessage}`)
          .fontSize(12.5)
          .fontColor($r('app.color.agy_red'))
          .padding({ left: 12, right: 12, top: 8, bottom: 8 })
          .width('100%')
          .backgroundColor('#14FF3B30')
          .borderRadius(10)
          .copyOption(CopyOptions.LocalDevice)
      }

      if (this.step.status === CortexStepStatus.WAITING && this.step.pendingInteraction !== null) {
        this.PendingApprovalCard(this.step.pendingInteraction)
      }
    }
    .width('100%')
  }
}

/**
 * 原生远程工作台主视图（基于 Boq HTTP 中继直连，保留一键切回网页版及 Google 登录兜底）
 */
@ComponentV2
export struct NativeWorkspaceView {
  @Param controller: RemoteWorkspaceController = new RemoteWorkspaceController(() => null);
  @Param scrollSignal: number = 0;
  @Event onRequestLogin: () => void = () => {};
  @Event onSwitchToWeb: () => void = () => {};
  @Event onOpenSettings: () => void = () => {};

  private readonly listScroller: Scroller = new Scroller();
  private lastStepCount: number = 0;

  @Monitor('scrollSignal')
  onScrollSignalChanged(): void {
    this.scrollToBottom();
  }

  @Monitor('controller.steps.length', 'controller.waitingInteractions.length')
  onStepsOrWaitingUpdated(): void {
    const curCount = this.controller.steps.length;
    if (curCount > this.lastStepCount || this.controller.waitingInteractions.length > 0) {
      this.scrollToBottom();
    }
    this.lastStepCount = curCount;
  }

  scrollToBottom(): void {
    setTimeout(() => {
      try {
        this.listScroller.scrollEdge(Edge.Bottom);
      } catch (_) {
        // 忽略未挂载时的滚动
      }
    }, 80);
  }

  private runStatusLabel(): string {
    switch (this.controller.activeRunStatus) {
      case CascadeRunStatus.RUNNING:
      case CascadeRunStatus.BUSY:
        return '运行中';
      case CascadeRunStatus.CANCELING:
        return '停止中';
      case CascadeRunStatus.IDLE:
        return '空闲';
      default:
        return '';
    }
  }

  @Builder
  DrawerSheetBuilder() {
    ConversationDrawerSheet({
      controller: this.controller,
      onDismiss: () => {
        this.controller.showConversationDrawer = false;
      }
    })
  }

  @Builder
  DiffSheetBuilder() {
    TurnDiffSheet({
      controller: this.controller,
      onDismiss: () => {
        this.controller.closeTurnDiff();
      }
    })
  }

  build() {
    Column() {
      // 1. 次级原生工作台条（选择电脑/会话 + 运行状态 + 新建）
      Row({ space: 8 }) {
        Row({ space: 6 }) {
          Row()
            .width(6.5)
            .height(6.5)
            .borderRadius(999)
            .backgroundColor(
              this.controller.selectedInstanceOnline
                ? $r('app.color.agy_green')
                : $r('app.color.agy_text_tertiary')
            )

          Text(
            this.controller.selectedInstanceName.length > 0
              ? `${this.controller.selectedInstanceName} · ${this.controller.activeTitle.length > 0 ? this.controller.activeTitle : '选择会话'}`
              : '未连接主机 · 点击选择'
          )
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.agy_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)

          SymbolGlyph($r('sys.symbol.chevron_down'))
            .fontSize(10)
            .fontWeight(FontWeight.Bold)
            .fontColor([$r('app.color.agy_text_tertiary')])
        }
        .layoutWeight(1)
        .padding({ left: 12, right: 12, top: 7, bottom: 7 })
        .backgroundColor($r('app.color.agy_fill_faint'))
        .borderRadius(999)
        .border({ width: 0.5, color: $r('app.color.agy_hairline') })
        .onClick(() => {
          this.controller.showConversationDrawer = true;
        })

        if (this.runStatusLabel().length > 0) {
          Text(this.runStatusLabel())
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.controller.isRunning() ? $r('app.color.agy_green') : $r('app.color.agy_text_secondary'))
            .padding({ left: 9, right: 9, top: 5, bottom: 5 })
            .backgroundColor(this.controller.isRunning() ? '#1A34C759' : $r('app.color.agy_fill_faint'))
            .borderRadius(999)
        }

        Stack() {
          SymbolGlyph($r('sys.symbol.plus'))
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor([$r('app.color.agy_primary')])
        }
        .width(32)
        .height(32)
        .borderRadius(16)
        .backgroundColor($r('app.color.agy_fill_faint'))
        .onClick(() => {
          this.controller.createNewConversation().catch(() => {});
        })
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 8, bottom: 8 })
      .backgroundColor($r('app.color.agy_background'))
      .bindSheet(this.controller.showConversationDrawer, this.DrawerSheetBuilder(), {
        height: SheetSize.LARGE,
        dragBar: true,
        showClose: false,
        onDisappear: () => {
          this.controller.showConversationDrawer = false;
        }
      })

      Divider().strokeWidth(0.5).color($r('app.color.agy_hairline'))

      // 2. 主内容态路由
      if (this.controller.isAuthRequired) {
        Column({ space: 14 }) {
          SymbolGlyph($r('sys.symbol.computer'))
            .fontSize(36)
            .fontColor([$r('app.color.agy_primary')])
          Text('需要登录 Google 账号')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.agy_primary'))
          Text('原生工作台将复用应用内 Xray 代理与 Web 登录态，登录后自动返回原生界面。')
            .fontSize(13.5)
            .lineHeight(20)
            .textAlign(TextAlign.Center)
            .fontColor($r('app.color.agy_text_secondary'))
            .padding({ left: 24, right: 24 })

          Button('去登录 Google 账号')
            .height(42)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.agy_on_primary'))
            .backgroundColor($r('app.color.agy_primary'))
            .padding({ left: 24, right: 24 })
            .borderRadius(999)
            .onClick(() => {
              this.onRequestLogin();
            })

          Text('配置代理节点')
            .fontSize(13)
            .fontColor($r('app.color.agy_text_secondary'))
            .padding({ top: 4 })
            .onClick(() => {
              this.onOpenSettings();
            })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .padding(20)
      } else if (this.controller.isConnecting && this.controller.instances.length === 0) {
        Column({ space: 12 }) {
          LoadingProgress().width(32).height(32).color($r('app.color.agy_primary'))
          Text('正在经 HTTP 中继连接远程电脑...')
            .fontSize(14)
            .fontColor($r('app.color.agy_text_secondary'))
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.controller.instances.length === 0) {
        Column({ space: 14 }) {
          SymbolGlyph($r('sys.symbol.computer'))
            .fontSize(34)
            .fontColor([$r('app.color.agy_text_tertiary')])
          Text('未检测到在线 Antigravity 主机')
            .fontSize(16.5)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.agy_primary'))
          Text(
            this.controller.errorMessage !== null
              ? this.controller.errorMessage
              : '请确认桌面端 Antigravity 已登录同一账号且开启远程控制。'
          )
            .fontSize(13)
            .lineHeight(19)
            .textAlign(TextAlign.Center)
            .fontColor($r('app.color.agy_text_secondary'))
            .padding({ left: 24, right: 24 })

          Row({ space: 10 }) {
            Button('重试连接')
              .height(38)
              .fontSize(14)
              .fontColor($r('app.color.agy_on_primary'))
              .backgroundColor($r('app.color.agy_primary'))
              .padding({ left: 20, right: 20 })
              .borderRadius(999)
              .onClick(() => {
                this.controller.startOrRefresh().catch(() => {});
              })

            Button('切换网页版')
              .height(38)
              .fontSize(14)
              .fontColor($r('app.color.agy_primary'))
              .backgroundColor($r('app.color.agy_fill_weak'))
              .padding({ left: 18, right: 18 })
              .borderRadius(999)
              .onClick(() => {
                this.onSwitchToWeb();
              })
          }
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .padding(20)
      } else if (this.controller.steps.length === 0) {
        Column({ space: 10 }) {
          if (this.controller.activeCascadeId.length > 0 && !this.controller.hasReceivedStateSnapshot) {
            LoadingProgress().width(28).height(28).color($r('app.color.agy_primary'))
          } else {
            SymbolGlyph($r('sys.symbol.waveform'))
              .fontSize(30)
              .fontColor([$r('app.color.agy_text_tertiary')])
          }
          Text(
            this.controller.activeCascadeId.length === 0
              ? '随时向电脑端下达任务'
              : (this.controller.hasReceivedStateSnapshot ? '当前会话暂无对话记录' : '正在同步会话消息流...')
          )
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.agy_primary'))
          Text('支持底部按住说话、多行键盘输入及相册图片直传')
            .fontSize(12.5)
            .fontColor($r('app.color.agy_text_secondary'))
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .padding({ left: 24, right: 24, bottom: 90 })
      } else {
        List({ space: 14, scroller: this.listScroller }) {
          if (this.controller.pageStartIndex > 0) {
            ListItem() {
              Row({ space: 6 }) {
                if (this.controller.isLoadingOlder) {
                  LoadingProgress().width(14).height(14).color($r('app.color.agy_primary'))
                }
                Text(
                  this.controller.isLoadingOlder
                    ? '正在加载历史步骤...'
                    : `加载更早步骤（还有 ${this.controller.pageStartIndex} 步）`
                )
                  .fontSize(12.5)
                  .fontColor($r('app.color.agy_text_secondary'))
              }
              .padding({ left: 14, right: 14, top: 7, bottom: 7 })
              .backgroundColor($r('app.color.agy_fill_faint'))
              .borderRadius(999)
              .onClick(() => {
                this.controller.loadOlderSteps().catch(() => {});
              })
            }
            .width('100%')
            .align(Alignment.Center)
          }

          ForEach(this.controller.steps, (step: ConversationStep) => {
            ListItem() {
              NativeStepCard({
                step: step,
                onOpenDiff: (stepIndex: number) => {
                  this.controller.openTurnDiff(stepIndex).catch(() => {});
                },
                onRespondInteraction: (interaction: PendingInteractionInfo, allow: boolean) => {
                  this.controller.respondInteraction(interaction, allow).catch(() => {});
                }
              })
            }
          }, (step: ConversationStep) => step.stepIndex.toString())

          // 底部安全留白，防止被悬浮输入岛遮挡最后一条回复或审批卡
          ListItem() {
            Column().width('100%').height(138)
          }
        }
        .width('100%')
        .layoutWeight(1)
        .padding({ left: 14, right: 14, top: 12 })
        .scrollBar(BarState.Off)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.agy_background'))
    .bindSheet(this.controller.showDiffSheet, this.DiffSheetBuilder(), {
      height: SheetSize.LARGE,
      dragBar: true,
      showClose: false,
      onDisappear: () => {
        this.controller.closeTurnDiff();
      }
    })
  }
}
