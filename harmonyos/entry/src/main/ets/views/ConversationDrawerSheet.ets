import {
  CascadeRunStatus,
  ConversationSummary,
  InstanceStatus,
  RemoteInstance
} from '../protocol/AgentModels';
import { RemoteWorkspaceController } from '../protocol/RemoteWorkspaceController';

/**
 * 原生主机与会话切换抽屉（替代网页版折叠侧边栏）
 */
@ComponentV2
export struct ConversationDrawerSheet {
  @Param controller: RemoteWorkspaceController = new RemoteWorkspaceController(() => null);
  @Event onDismiss: () => void = () => {};

  private isInstanceOnline(status: number): boolean {
    return status === InstanceStatus.CONNECTED || status === InstanceStatus.IDLE;
  }

  private isConversationActive(status: number): boolean {
    return status === CascadeRunStatus.RUNNING ||
      status === CascadeRunStatus.BUSY ||
      status === CascadeRunStatus.CANCELING;
  }

  private formatRelativeTime(sec: number): string {
    if (sec <= 0) {
      return '';
    }
    const diffSec = Math.max(0, Math.floor(Date.now() / 1000) - sec);
    if (diffSec < 60) {
      return '刚刚';
    }
    if (diffSec < 3600) {
      return `${Math.floor(diffSec / 60)} 分钟前`;
    }
    if (diffSec < 86400) {
      return `${Math.floor(diffSec / 3600)} 小时前`;
    }
    return `${Math.floor(diffSec / 86400)} 天前`;
  }

  build() {
    Column() {
      // 顶部标题与新建按钮
      Row({ space: 10 }) {
        Column({ space: 2 }) {
          Text('远程电脑与会话')
            .fontSize(17)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.agy_primary'))
          Text(`${this.controller.instances.length} 台主机 · ${this.controller.summaries.length} 个会话`)
            .fontSize(11.5)
            .fontColor($r('app.color.agy_text_secondary'))
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.plus'))
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor([$r('app.color.agy_on_primary')])
          Text('新建对话')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.agy_on_primary'))
        }
        .padding({ left: 12, right: 14, top: 7, bottom: 7 })
        .backgroundColor($r('app.color.agy_primary'))
        .borderRadius(999)
        .onClick(() => {
          this.controller.createNewConversation().catch(() => {});
          this.onDismiss();
        })
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: 18, bottom: 12 })

      Divider().strokeWidth(0.5).color($r('app.color.agy_hairline'))

      // 在线主机横向切换带
      if (this.controller.instances.length > 0) {
        Column({ space: 8 }) {
          Text('远程主机')
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.agy_text_secondary'))
            .padding({ left: 18, right: 18 })

          Scroll() {
            Row({ space: 8 }) {
              ForEach(this.controller.instances, (inst: RemoteInstance) => {
                Row({ space: 6 }) {
                  Row()
                    .width(7)
                    .height(7)
                    .borderRadius(999)
                    .backgroundColor(
                      this.isInstanceOnline(inst.status)
                        ? $r('app.color.agy_green')
                        : $r('app.color.agy_text_tertiary')
                    )

                  Text(inst.name)
                    .fontSize(13)
                    .fontWeight(
                      inst.uuid === this.controller.selectedInstanceUuid
                        ? FontWeight.Bold
                        : FontWeight.Normal
                    )
                    .fontColor(
                      inst.uuid === this.controller.selectedInstanceUuid
                        ? $r('app.color.agy_on_primary')
                        : $r('app.color.agy_primary')
                    )
                    .maxLines(1)

                  if (inst.version.length > 0) {
                    Text(`v${inst.version}`)
                      .fontSize(10.5)
                      .fontColor(
                        inst.uuid === this.controller.selectedInstanceUuid
                          ? $r('app.color.agy_on_primary')
                          : $r('app.color.agy_text_tertiary')
                      )
                      .opacity(0.8)
                  }
                }
                .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                .backgroundColor(
                  inst.uuid === this.controller.selectedInstanceUuid
                    ? $r('app.color.agy_primary')
                    : $r('app.color.agy_fill_faint')
                )
                .borderRadius(999)
                .border({ width: 0.6, color: $r('app.color.agy_hairline') })
                .onClick(() => {
                  this.controller.selectInstance(inst.uuid).catch(() => {});
                })
              }, (inst: RemoteInstance) => inst.uuid)
            }
            .padding({ left: 18, right: 18 })
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')
        }
        .width('100%')
        .padding({ top: 12, bottom: 12 })

        Divider().strokeWidth(0.5).color($r('app.color.agy_hairline'))
      }

      // 会话列表
      if (this.controller.summaries.length === 0) {
        Column({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.doc'))
            .fontSize(28)
            .fontColor([$r('app.color.agy_text_tertiary')])
          Text('当前主机暂无历史会话')
            .fontSize(14)
            .fontColor($r('app.color.agy_text_secondary'))
          Text('点击右上角「新建对话」即可立即向电脑端发送指令')
            .fontSize(12)
            .fontColor($r('app.color.agy_text_tertiary'))
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: 8 }) {
          ForEach(this.controller.summaries, (item: ConversationSummary) => {
            ListItem() {
              Column({ space: 6 }) {
                Row({ space: 6 }) {
                  if (this.isConversationActive(item.status)) {
                    Row()
                      .width(7)
                      .height(7)
                      .borderRadius(999)
                      .backgroundColor($r('app.color.agy_green'))
                  }
                  Text(item.summary.length > 0 ? item.summary : '未命名对话')
                    .fontSize(14.5)
                    .fontWeight(
                      item.cascadeId === this.controller.activeCascadeId
                        ? FontWeight.Bold
                        : FontWeight.Medium
                    )
                    .fontColor($r('app.color.agy_primary'))
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)

                  if (item.waitingCount > 0) {
                    Text(`待审批 ${item.waitingCount}`)
                      .fontSize(10.5)
                      .fontWeight(FontWeight.Bold)
                      .fontColor($r('app.color.agy_orange'))
                      .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                      .backgroundColor('#24FF9500')
                      .borderRadius(999)
                  }
                }
                .width('100%')

                Row({ space: 8 }) {
                  if (item.workspaceName.length > 0) {
                    Text(item.branchName.length > 0 ? `${item.workspaceName} · ${item.branchName}` : item.workspaceName)
                      .fontSize(11.5)
                      .fontColor($r('app.color.agy_text_secondary'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)
                  } else {
                    Blank().layoutWeight(1)
                  }

                  Text(`${item.stepCount} 步`)
                    .fontSize(11)
                    .fontColor($r('app.color.agy_text_tertiary'))

                  if (item.lastModifiedSec > 0) {
                    Text(this.formatRelativeTime(item.lastModifiedSec))
                      .fontSize(11)
                      .fontColor($r('app.color.agy_text_tertiary'))
                  }
                }
                .width('100%')
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 12, bottom: 12 })
              .backgroundColor(
                item.cascadeId === this.controller.activeCascadeId
                  ? $r('app.color.agy_fill_weak')
                  : $r('app.color.agy_fill_faint')
              )
              .borderRadius(14)
              .border({
                width: item.cascadeId === this.controller.activeCascadeId ? 1.0 : 0.5,
                color: item.cascadeId === this.controller.activeCascadeId
                  ? $r('app.color.agy_primary')
                  : $r('app.color.agy_hairline')
              })
              .onClick(() => {
                this.controller.selectConversation(item.cascadeId);
                this.onDismiss();
              })
            }
          }, (item: ConversationSummary) => `${item.cascadeId}_${item.lastModifiedSec}_${item.waitingCount}_${item.status}`)
        }
        .width('100%')
        .layoutWeight(1)
        .padding({ left: 16, right: 16, top: 12, bottom: 24 })
        .scrollBar(BarState.Off)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.agy_background'))
  }
}
