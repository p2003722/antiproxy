import { ProxyProtocolType } from '../model/ProxyConfig';
import { appState } from '../state/AppState';

/**
 * 断网或代理异常居中浮卡（移植自 MainWorkspaceView.swift 错误卡片）
 */
@ComponentV2
export struct LoadErrorCard {
  @Param errorMessage: string = '';
  @Event onOpenSettings: () => void = () => {};
  @Event onRetry: () => void = () => {};

  build() {
    Column({ space: 14 }) {
      Row({ space: 8 }) {
        Row()
          .width(7)
          .height(7)
          .borderRadius(999)
          .backgroundColor($r('app.color.agy_red'))
        Text('连接受阻')
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .letterSpacing(1.0)
          .fontColor($r('app.color.agy_text_secondary'))
      }

      Text('无法连接至远程工作台')
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.agy_primary'))

      Text(this.errorMessage)
        .fontSize(12.5)
        .fontColor($r('app.color.agy_text_secondary'))
        .lineHeight(18)

      if (appState.proxyConfig.protocolType === ProxyProtocolType.Direct) {
        Text('当前处于系统直连模式。若本机未开启全局代理，请导入机场节点后重试。')
          .fontSize(12)
          .fontColor($r('app.color.agy_text_tertiary'))
          .lineHeight(17)
      }

      Row({ space: 10 }) {
        Button('配置代理节点')
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.agy_on_primary'))
          .backgroundColor($r('app.color.agy_primary'))
          .height(34)
          .padding({ left: 16, right: 16 })
          .borderRadius(999)
          .onClick(() => {
            this.onOpenSettings();
          })

        Button('重试')
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.agy_primary'))
          .backgroundColor($r('app.color.agy_fill_weak'))
          .height(34)
          .padding({ left: 16, right: 16 })
          .borderRadius(999)
          .onClick(() => {
            this.onRetry();
          })
      }
      .padding({ top: 4 })
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .constraintSize({ maxWidth: 320 })
    .padding(24)
    .borderRadius(22)
    .backgroundBlurStyle(BlurStyle.COMPONENT_ULTRA_THICK)
    .border({
      width: 0.75,
      color: $r('app.color.agy_hairline')
    })
    .shadow({
      radius: 24,
      color: '#1A000000',
      offsetY: 8
    })
    .margin({ left: 24, right: 24 })
  }
}
