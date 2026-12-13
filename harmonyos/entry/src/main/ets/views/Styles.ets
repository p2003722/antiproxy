import { TunnelStatus } from '../model/TunnelStatus';

/**
 * 全局视觉样式常量与基础辅助组件
 */
export function statusColorResource(status: TunnelStatus): Resource {
  switch (status.kind) {
    case 'connected':
      return $r('app.color.agy_green');
    case 'idle':
      return $r('app.color.agy_text_secondary');
    case 'connecting':
      return $r('app.color.agy_orange');
    case 'failed':
      return $r('app.color.agy_red');
  }
}

@ComponentV2
export struct HairlineDivider {
  @Param leadingPadding: number = 14;

  build() {
    Row() {
      Divider()
        .strokeWidth(0.5)
        .color($r('app.color.agy_hairline'))
    }
    .width('100%')
    .padding({ left: this.leadingPadding })
  }
}
