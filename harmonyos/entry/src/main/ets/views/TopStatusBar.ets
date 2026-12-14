import { AppConstants } from '../common/Constants';
import { RememberedDevice } from '../model/RemoteModels';
import { RemoteWorkspaceController } from '../protocol/RemoteWorkspaceController';
import { appState } from '../state/AppState';
import { WebCoordinator } from '../web/WebCoordinator';
import { statusColorResource } from './Styles';

/**
 * 手机端紧凑顶栏（移植自 TopStatusCapsule.swift，严格控制窄屏横向预算防挤压断行）
 */
@ComponentV2
export struct TopStatusBar {
  @Param coordinator: WebCoordinator = new WebCoordinator();
  @Param remoteController: RemoteWorkspaceController | null = null;
  @Param isShowingWebLogin: boolean = false;
  @Event onOpenSettings: () => void = () => {};
  @Event onToggleWorkspaceMode: () => void = () => {};
  @Event onScrollToApproval: () => void = () => {};
  @Local pressedKey: string = '';

  @Builder
  DeviceMenuBuilder() {
    Menu() {
      if (appState.rememberedDevices.length > 0) {
        MenuItemGroup({ header: '已记忆的远程设备' }) {
          ForEach(appState.rememberedDevices, (dev: RememberedDevice) => {
            MenuItem({
              content: dev.displayName
            })
              .selected(appState.currentActiveDevice()?.deviceSlug === dev.deviceSlug)
              .selectIcon(true)
              .onClick(() => {
                this.coordinator.loadURL(dev.lastURLString);
              })
          }, (dev: RememberedDevice) => dev.deviceSlug)
        }
      }

      MenuItemGroup() {
        MenuItem({ content: '所有远程设备大厅' })
          .onClick(() => {
            this.coordinator.loadURL(AppConstants.OFFICIAL_PORTAL_URL);
          })
      }
    }
  }

  build() {
    Column() {
      Row({ space: 4 }) {
        // 1. 左侧：精简链路状态与等宽毫秒延迟
        Row({ space: 5 }) {
          Row()
            .width(6.5)
            .height(6.5)
            .borderRadius(999)
            .backgroundColor(statusColorResource(appState.tunnelStatus))

          Text(appState.tunnelStatus.compactLabel)
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.agy_primary'))
            .fontFeature('"tnum" 1')
            .maxLines(1)
        }
        .padding({ left: 8, right: 8, top: 5, bottom: 5 })
        .backgroundColor($r('app.color.agy_fill_weak'))
        .borderRadius(999)
        .flexShrink(0)
        .scale({ x: this.pressedKey === 'status' ? 0.95 : 1, y: this.pressedKey === 'status' ? 0.95 : 1 })
        .onTouch((ev) => {
          if (ev.type === TouchType.Down) {
            this.pressedKey = 'status';
          } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
            this.pressedKey = '';
          }
        })
        .onClick(() => {
          this.onOpenSettings();
        })

        // 2. 中部动态容器：网页模式设备切换 + 待审批标记，受 layoutWeight(1) 与 clip 约束确保右侧按钮永不溢出
        Row({ space: 4 }) {
          if (!appState.useNativeWorkspace || this.isShowingWebLogin) {
            Row({ space: 3 }) {
              SymbolGlyph($r('sys.symbol.computer'))
                .fontSize(11)
                .fontColor([$r('app.color.agy_text_secondary')])
                .flexShrink(0)

              Text(appState.currentActiveDevice()?.displayName ?? '设备大厅')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.agy_text_secondary'))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .flexShrink(1)

              SymbolGlyph($r('sys.symbol.chevron_down'))
                .fontSize(9)
                .fontWeight(FontWeight.Bold)
                .fontColor([$r('app.color.agy_text_tertiary')])
                .flexShrink(0)
            }
            .padding({ left: 7, right: 7, top: 5, bottom: 5 })
            .backgroundColor($r('app.color.agy_fill_faint'))
            .borderRadius(999)
            .flexShrink(1)
            .bindMenu(this.DeviceMenuBuilder())
          }

          if (appState.hasPendingApproval) {
            Row({ space: 4 }) {
              Row()
                .width(6)
                .height(6)
                .borderRadius(999)
                .backgroundColor($r('app.color.agy_orange'))
              Text('待审批')
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.agy_orange'))
                .maxLines(1)
            }
            .padding({ left: 7, right: 7, top: 5, bottom: 5 })
            .backgroundColor('#24FF9500')
            .borderRadius(999)
            .flexShrink(0)
            .onClick(() => {
              if (appState.useNativeWorkspace && !this.isShowingWebLogin) {
                this.onScrollToApproval();
              } else {
                this.coordinator.scrollToApprovalOrBottom();
              }
            })
          }
        }
        .layoutWeight(1)
        .clip(true)

        // 3. 右侧操作触发器（原生/网页切换 + 刷新 + 设置）
        Row({ space: 2 }) {
          Text(appState.useNativeWorkspace && !this.isShowingWebLogin ? '网页' : '原生')
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.agy_primary'))
            .padding({ left: 8, right: 8, top: 5, bottom: 5 })
            .backgroundColor($r('app.color.agy_fill_faint'))
            .borderRadius(999)
            .onClick(() => {
              this.onToggleWorkspaceMode();
            })

          this.IconTrigger(
            'refresh',
            $r('sys.symbol.arrow_clockwise'),
            false,
            () => {
              if (appState.useNativeWorkspace && !this.isShowingWebLogin && this.remoteController !== null) {
                this.remoteController.startOrRefresh().catch(() => {});
              } else {
                this.coordinator.reloadPage();
              }
              this.coordinator.refreshLatency().catch(() => {});
            }
          )

          if (!appState.useNativeWorkspace || this.isShowingWebLogin) {
            this.IconTrigger(
              'toggleInput',
              $r('sys.symbol.waveform_circle'),
              appState.useNativeInputBar,
              () => {
                const nextVal = !appState.useNativeInputBar;
                appState.setUseNativeInputBar(nextVal);
                this.coordinator.syncNativeInputBarMode(nextVal);
                appState.showToast(nextVal ? '已启用原生悬浮输入岛' : '已恢复网页原生输入框');
              }
            )
          }

          this.IconTrigger(
            'settings',
            $r('sys.symbol.slider_horizontal_2'),
            false,
            () => {
              this.onOpenSettings();
            }
          )
        }
        .flexShrink(0)
      }
      .width('100%')
      .padding({ left: 10, right: 10, top: 6, bottom: 6 })
      .backgroundColor($r('app.color.agy_background'))

      Divider()
        .strokeWidth(0.5)
        .color($r('app.color.agy_hairline'))
    }
    .width('100%')
  }

  @Builder
  IconTrigger(key: string, symbolRes: Resource, active: boolean, onTap: () => void) {
    Stack() {
      SymbolGlyph(symbolRes)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor([active ? $r('app.color.agy_primary') : $r('app.color.agy_text_secondary')])
    }
    .width(30)
    .height(30)
    .borderRadius(15)
    .scale({ x: this.pressedKey === key ? 0.92 : 1, y: this.pressedKey === key ? 0.92 : 1 })
    .onTouch((ev) => {
      if (ev.type === TouchType.Down) {
        this.pressedKey = key;
      } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
        this.pressedKey = '';
      }
    })
    .onClick(() => {
      onTap();
    })
  }
}
