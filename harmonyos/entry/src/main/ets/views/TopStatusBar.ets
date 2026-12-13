import { AppConstants } from '../common/Constants';
import { RememberedDevice } from '../model/RemoteModels';
import { appState } from '../state/AppState';
import { WebCoordinator } from '../web/WebCoordinator';
import { statusColorResource } from './Styles';

/**
 * 手机端紧凑顶栏（移植自 TopStatusCapsule.swift，严格控制窄屏横向预算防挤压断行）
 */
@ComponentV2
export struct TopStatusBar {
  @Param coordinator: WebCoordinator = new WebCoordinator();
  @Event onOpenSettings: () => void = () => {};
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
      Row({ space: 6 }) {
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
        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
        .backgroundColor($r('app.color.agy_fill_weak'))
        .borderRadius(999)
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

        // 2. 中部：远程设备记忆快速切换菜单
        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.computer'))
            .fontSize(11)
            .fontColor([$r('app.color.agy_text_secondary')])

          Text(appState.currentActiveDevice()?.displayName ?? '设备大厅')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.agy_text_secondary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: 112 })

          SymbolGlyph($r('sys.symbol.chevron_down'))
            .fontSize(9)
            .fontWeight(FontWeight.Bold)
            .fontColor([$r('app.color.agy_text_tertiary')])
        }
        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
        .backgroundColor($r('app.color.agy_fill_faint'))
        .borderRadius(999)
        .bindMenu(this.DeviceMenuBuilder())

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
          .padding({ left: 9, right: 9, top: 6, bottom: 6 })
          .backgroundColor('#24FF9500')
          .borderRadius(999)
          .onClick(() => {
            this.coordinator.scrollToApprovalOrBottom();
          })
        }

        Blank().layoutWeight(1)

        // 3. 右侧操作触发器（34vp 舒适点击区域）
        Row({ space: 2 }) {
          this.IconTrigger(
            'refresh',
            $r('sys.symbol.arrow_clockwise'),
            false,
            () => {
              this.coordinator.reloadPage();
              this.coordinator.refreshLatency().catch(() => {});
            }
          )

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

          this.IconTrigger(
            'settings',
            $r('sys.symbol.slider_horizontal_2'),
            false,
            () => {
              this.onOpenSettings();
            }
          )
        }
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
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
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor([active ? $r('app.color.agy_primary') : $r('app.color.agy_text_secondary')])
    }
    .width(34)
    .height(34)
    .borderRadius(17)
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
