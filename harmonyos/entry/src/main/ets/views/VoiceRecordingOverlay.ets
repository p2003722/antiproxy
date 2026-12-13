import { VoiceInputController } from '../speech/VoiceInputController';

const ENVELOPE_WEIGHTS: number[] = [0.45, 0.72, 0.92, 1.0, 0.92, 0.72, 0.45];

/**
 * 按住说话时的精密声波遥测浮卡（1:1 移植自 VoiceRecordingOverlay.swift）
 */
@ComponentV2
export struct VoiceRecordingOverlay {
  @Param voiceController: VoiceInputController = new VoiceInputController();

  private displayTranscript(): string {
    if (this.voiceController.liveTranscript.length > 0) {
      return this.voiceController.liveTranscript;
    }
    return this.voiceController.isCancellingBySlideUp
      ? '松开后本条内容不会发送'
      : '请直接说出指令...';
  }

  build() {
    Column({ space: 14 }) {
      // 顶部极细编目眉标
      Row({ space: 6 }) {
        Row()
          .width(6)
          .height(6)
          .borderRadius(999)
          .backgroundColor(
            this.voiceController.isCancellingBySlideUp
              ? $r('app.color.agy_red')
              : $r('app.color.agy_green')
          )

        Text(this.voiceController.isCancellingBySlideUp ? '撤回语音指令' : '实时语音转写')
          .fontSize(10.5)
          .fontWeight(FontWeight.Medium)
          .letterSpacing(1.1)
          .fontColor(
            this.voiceController.isCancellingBySlideUp
              ? $r('app.color.agy_red')
              : $r('app.color.agy_text_secondary')
          )
      }

      // 中央对称包络声波频谱或撤回图标
      Stack() {
        if (this.voiceController.isCancellingBySlideUp) {
          SymbolGlyph($r('sys.symbol.arrow_uturn_down'))
            .fontSize(26)
            .fontWeight(FontWeight.Medium)
            .fontColor([$r('app.color.agy_red')])
        } else {
          Row({ space: 5 }) {
            ForEach(this.voiceController.waveformLevels, (rawLevel: number, index: number) => {
              Row()
                .width(3.5)
                .height(Math.max(6, rawLevel * ENVELOPE_WEIGHTS[index % ENVELOPE_WEIGHTS.length] * 38))
                .borderRadius(999)
                .backgroundColor($r('app.color.agy_primary'))
                .animation({ duration: 120, curve: Curve.EaseOut })
            }, (_item: number, index: number) => index.toString())
          }
          .alignItems(VerticalAlign.Center)
          .height(40)
        }
      }
      .height(40)

      // 实时识别文本区
      Text(this.displayTranscript())
        .fontSize(13.5)
        .fontWeight(FontWeight.Medium)
        .lineHeight(19)
        .textAlign(TextAlign.Center)
        .maxLines(3)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width(204)
        .fontColor(
          this.voiceController.liveTranscript.length === 0
            ? $r('app.color.agy_text_secondary')
            : $r('app.color.agy_primary')
        )

      // 底部微胶囊操作提示
      Text(this.voiceController.isCancellingBySlideUp ? '松开手指即取消' : '松开发送 · 上滑取消')
        .fontSize(11)
        .fontWeight(FontWeight.Medium)
        .fontColor(
          this.voiceController.isCancellingBySlideUp
            ? $r('app.color.agy_red')
            : $r('app.color.agy_text_secondary')
        )
        .padding({ left: 10, right: 10, top: 4, bottom: 4 })
        .backgroundColor(
          this.voiceController.isCancellingBySlideUp
            ? '#1FFF3B30'
            : $r('app.color.agy_fill_faint')
        )
        .borderRadius(999)
    }
    .padding({ left: 22, right: 22, top: 20, bottom: 20 })
    .borderRadius(24)
    .backgroundBlurStyle(BlurStyle.COMPONENT_ULTRA_THICK)
    .border({
      width: 0.75,
      color: this.voiceController.isCancellingBySlideUp
        ? '#59FF3B30'
        : $r('app.color.agy_hairline')
    })
    .shadow({ radius: 24, color: '#1F000000', offsetY: 10 })
  }
}
