import { BusinessError, pasteboard } from '@kit.BasicServicesKit';
import { AppConstants } from '../common/Constants';
import {
  QUICK_SLASH_COMMANDS,
  QuickSlashCommand,
  RemoteAttachment
} from '../model/RemoteModels';
import { VoiceInputController } from '../speech/VoiceInputController';
import { appState } from '../state/AppState';
import { Haptics } from '../util/Haptics';
import { WebCoordinator } from '../web/WebCoordinator';

/**
 * 悬浮收敛式双模输入岛（1:1 移植自 VoiceInputBar.swift：附件预览条、模型切换与快捷指令胶囊、对讲级按住说话与多行键盘输入）
 */
@ComponentV2
export struct VoiceInputBar {
  @Param voiceController: VoiceInputController = new VoiceInputController();
  @Param coordinator: WebCoordinator = new WebCoordinator();
  @Param nativeMode: boolean = false;
  @Param isNativeRunning: boolean = false;
  @Param isNativeSending: boolean = false;
  @Param nativeAttachments: RemoteAttachment[] = [];
  @Event onNativeSend: (text: string) => void = () => {};
  @Event onNativeStop: () => void = () => {};
  @Event onNativePickAttachment: () => void = () => {};
  @Event onNativeRemoveAttachment: (index: number) => void = () => {};
  @Event onNativeSelectModel: (label: string) => void = () => {};
  @Event onNativeRefreshModels: () => void = () => {};

  @Local isKeyboardMode: boolean = false;
  @Local draftText: string = '';
  @Local isPressingVoice: boolean = false;
  @Local touchStartY: number = 0;
  @Local currentDy: number = 0;

  private readonly textAreaController: TextAreaController = new TextAreaController();
  private readonly controlHeight: number = 44;
  private readonly outerRadius: number = 26;
  private readonly containerPadding: number = 5;
  private readonly innerRadius: number = 21;

  private effectiveAttachments(): RemoteAttachment[] {
    return this.nativeMode ? this.nativeAttachments : appState.pendingAttachments;
  }

  private getModelOptions(): string[] {
    return appState.availableModels.length > 0
      ? appState.availableModels
      : AppConstants.DEFAULT_FALLBACK_MODELS;
  }

  private shortenModelName(raw: string): string {
    return raw.replace('Gemini 4 ', '');
  }

  @Builder
  ModelMenuBuilder() {
    Menu() {
      MenuItemGroup({ header: '选择远端对话模型' }) {
        ForEach(this.getModelOptions(), (option: string) => {
          MenuItem({ content: option })
            .selected(option === appState.activeModelName)
            .selectIcon(true)
            .onClick(() => {
              appState.activeModelName = option;
              if (this.nativeMode) {
                this.onNativeSelectModel(option);
              } else {
                this.coordinator.selectModel(option);
              }
            })
        }, (option: string) => option)
      }

      MenuItemGroup() {
        MenuItem({ content: this.nativeMode ? '同步远端可用模型列表' : '刷新网页可用模型列表' })
          .onClick(() => {
            if (this.nativeMode) {
              this.onNativeRefreshModels();
            } else {
              this.coordinator.refreshModelOptions();
            }
          })
      }
    }
  }

  @Builder
  AttachmentThumbnailCard(item: RemoteAttachment, index: number) {
    Stack({ alignContent: Alignment.TopEnd }) {
      Stack() {
        if (item.thumbnailDataURL.length > 0) {
          Image(item.thumbnailDataURL)
            .width(56)
            .height(56)
            .objectFit(ImageFit.Cover)
        } else {
          Column({ space: 4 }) {
            SymbolGlyph(item.isImage ? $r('sys.symbol.picture') : $r('sys.symbol.doc'))
              .fontSize(16)
              .fontColor([$r('app.color.agy_text_secondary')])
            Text(item.name)
              .fontSize(9)
              .fontColor($r('app.color.agy_text_tertiary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .width('100%')
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .backgroundColor($r('app.color.agy_fill_weak'))
        }
      }
      .width(56)
      .height(56)
      .borderRadius(12)
      .clip(true)
      .border({ width: 0.6, color: $r('app.color.agy_hairline') })

      Stack() {
        SymbolGlyph($r('sys.symbol.xmark'))
          .fontSize(9)
          .fontWeight(FontWeight.Bold)
          .fontColor(['#FFFFFFFF'])
      }
      .width(18)
      .height(18)
      .borderRadius(9)
      .backgroundColor('#BF000000')
      .border({ width: 0.5, color: '#4DFFFFFF' })
      .offset({ x: 5, y: -5 })
      .onClick(() => {
        if (this.nativeMode) {
          this.onNativeRemoveAttachment(index);
        } else {
          this.coordinator.removeAttachment(index);
        }
      })
    }
    .padding({ top: 6, right: 5 })
  }

  private holdSurfaceBackground(): Resource {
    if (!this.voiceController.isRecording) {
      return $r('app.color.agy_fill_faint');
    }
    return this.voiceController.isCancellingBySlideUp
      ? $r('app.color.agy_red')
      : $r('app.color.agy_primary');
  }

  private holdButtonTitle(): string {
    if (!this.voiceController.isRecording) {
      return '按住 说话';
    }
    return this.voiceController.isCancellingBySlideUp ? '松开取消发送' : '松开 立即发送';
  }

  private dispatchTextMessage(text: string): void {
    if (this.nativeMode) {
      this.onNativeSend(text);
    } else {
      this.coordinator.sendMessageToRemote(text, true);
    }
  }

  private submitDraftText(): void {
    const trimmed = this.draftText.trim();
    if (trimmed.length === 0 && (!this.nativeMode || this.nativeAttachments.length === 0)) {
      return;
    }
    this.dispatchTextMessage(trimmed);
    this.draftText = '';
    Haptics.success();
  }

  private handleQuickCommand(cmd: QuickSlashCommand): void {
    if (cmd.autoSubmit) {
      this.dispatchTextMessage(cmd.commandText);
      Haptics.success();
    } else {
      this.draftText = cmd.commandText;
      this.switchToKeyboardAndFocus();
    }
  }

  private switchToKeyboardAndFocus(): void {
    this.isKeyboardMode = true;
    setTimeout(() => {
      try {
        this.getUIContext().getFocusController().requestFocus('agyDraftInput');
      } catch (_) {
        // 忽略聚焦异常
      }
    }, 60);
  }

  private handlePasteSuccess(): void {
    try {
      const sysPasteboard = pasteboard.getSystemPasteboard();
      const pasteData = sysPasteboard.getDataSync();
      const text = pasteData.getPrimaryText();
      if (!text || text.length === 0) {
        appState.showToast('剪贴板为空');
        return;
      }
      this.draftText = this.draftText.length === 0 ? text : `${this.draftText}\n${text}`;
      this.switchToKeyboardAndFocus();
    } catch (e) {
      const err = e as BusinessError;
      appState.showToast(`读取剪贴板失败：${err.message || err.code}`);
    }
  }

  private handleVoiceTouch(ev: TouchEvent): void {
    const pt = ev.changedTouches && ev.changedTouches.length > 0
      ? ev.changedTouches[0]
      : (ev.touches && ev.touches.length > 0 ? ev.touches[0] : null);

    if (ev.type === TouchType.Down) {
      this.isPressingVoice = true;
      this.touchStartY = pt ? pt.windowY : 0;
      this.currentDy = 0;
      Haptics.impact();
      const hostCtx = this.getUIContext().getHostContext();
      if (hostCtx) {
        this.voiceController.startHoldToTalk(hostCtx).catch(() => {});
      }
      return;
    }

    if (!this.isPressingVoice) {
      return;
    }

    if (ev.type === TouchType.Move) {
      if (pt) {
        this.currentDy = pt.windowY - this.touchStartY;
        const shouldCancel = this.currentDy < AppConstants.CANCEL_SLIDE_THRESHOLD_VP;
        if (this.voiceController.isCancellingBySlideUp !== shouldCancel) {
          this.voiceController.isCancellingBySlideUp = shouldCancel;
          if (shouldCancel) {
            Haptics.warning();
          }
        }
      }
      return;
    }

    if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
      this.isPressingVoice = false;
      const cancelled =
        ev.type === TouchType.Cancel ||
        this.currentDy < AppConstants.CANCEL_SLIDE_THRESHOLD_VP;

      this.voiceController.finishHoldToTalk(cancelled).then((recognized) => {
        if (recognized !== null && recognized.length > 0) {
          Haptics.success();
          if (appState.autoSendOnVoiceRelease) {
            this.dispatchTextMessage(recognized);
          } else {
            this.draftText = recognized;
            this.switchToKeyboardAndFocus();
          }
        } else if (cancelled) {
          appState.showToast('已取消语音发送');
        }
      }).catch(() => {});
    }
  }

  build() {
    Column({ space: 8 }) {
      // 0. 附件缩略图预览条
      if (this.effectiveAttachments().length > 0) {
        Scroll() {
          Row({ space: 10 }) {
            ForEach(this.effectiveAttachments(), (item: RemoteAttachment, index: number) => {
              this.AttachmentThumbnailCard(item, index)
            }, (item: RemoteAttachment) => item.id)
          }
          .padding({ left: 14, right: 14 })
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')
        .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: 12 })))
      }

      // 1. 极简快捷指令 + 远端模型切换微标签
      Scroll() {
        Row({ space: 6 }) {
          // 模型切换胶囊
          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.bolt'))
              .fontSize(11)
              .fontColor([$r('app.color.agy_primary')])
            Text(appState.activeModelName.length === 0 ? '模型' : this.shortenModelName(appState.activeModelName))
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.agy_primary'))
              .maxLines(1)
            SymbolGlyph($r('sys.symbol.chevron_down'))
              .fontSize(9)
              .fontWeight(FontWeight.Bold)
              .fontColor([$r('app.color.agy_text_tertiary')])
          }
          .padding({ left: 11, right: 11, top: 6, bottom: 6 })
          .borderRadius(999)
          .backgroundBlurStyle(BlurStyle.Regular)
          .border({ width: 0.6, color: $r('app.color.agy_hairline') })
          .bindMenu(this.ModelMenuBuilder())

          ForEach(QUICK_SLASH_COMMANDS, (cmd: QuickSlashCommand) => {
            Text(cmd.label)
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontFamily(cmd.label.startsWith('/') ? 'monospace' : 'sans-serif')
              .fontColor($r('app.color.agy_text_secondary'))
              .padding({ left: 11, right: 11, top: 6, bottom: 6 })
              .borderRadius(999)
              .backgroundBlurStyle(BlurStyle.Regular)
              .border({ width: 0.5, color: $r('app.color.agy_hairline') })
              .onClick(() => {
                this.handleQuickCommand(cmd);
              })
          }, (cmd: QuickSlashCommand) => cmd.id)

          // 系统安全控件 PasteButton 替代直接剪贴板访问，无需受限权限即可一键粘贴
          PasteButton({
            icon: PasteIconStyle.LINES,
            text: PasteDescription.PASTE,
            buttonType: ButtonType.Capsule
          })
            .fontSize(12)
            .iconSize(11)
            .fontColor($r('app.color.agy_text_secondary'))
            .iconColor($r('app.color.agy_text_secondary'))
            .backgroundColor($r('app.color.agy_fill_weak'))
            .padding({ left: 11, right: 11, top: 6, bottom: 6 })
            .height(28)
            .onClick((_event: ClickEvent, result: PasteButtonOnClickResult) => {
              if (result === PasteButtonOnClickResult.SUCCESS) {
                this.handlePasteSuccess();
              } else {
                appState.showToast('未获剪贴板授权');
              }
            })
        }
        .padding({ left: 14, right: 14 })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')

      // 2. 核心一体式悬浮输入岛
      Row({ space: 6 }) {
        // 选择图片按钮 "+"
        Stack() {
          SymbolGlyph($r('sys.symbol.plus'))
            .fontSize(17)
            .fontWeight(FontWeight.Medium)
            .fontColor([$r('app.color.agy_text_secondary')])
        }
        .width(this.controlHeight)
        .height(this.controlHeight)
        .borderRadius(this.innerRadius)
        .backgroundColor($r('app.color.agy_fill_weak'))
        .onClick(() => {
          if (this.nativeMode) {
            this.onNativePickAttachment();
          } else {
            this.coordinator.triggerAttachmentPicker();
          }
        })

        // 键盘 / 语音模式切换
        Stack() {
          SymbolGlyph(this.isKeyboardMode ? $r('sys.symbol.waveform') : $r('sys.symbol.keyboard'))
            .fontSize(17)
            .fontWeight(FontWeight.Medium)
            .fontColor([$r('app.color.agy_text_secondary')])
        }
        .width(this.controlHeight)
        .height(this.controlHeight)
        .borderRadius(this.innerRadius)
        .backgroundColor($r('app.color.agy_fill_weak'))
        .onClick(() => {
          if (this.isKeyboardMode) {
            this.isKeyboardMode = false;
            this.textAreaController.stopEditing();
          } else {
            this.switchToKeyboardAndFocus();
          }
        })

        if (this.isKeyboardMode) {
          TextArea({
            placeholder: '输入指令...',
            text: this.draftText,
            controller: this.textAreaController
          })
            .id('agyDraftInput')
            .layoutWeight(1)
            .fontSize(15)
            .fontColor($r('app.color.agy_primary'))
            .placeholderColor($r('app.color.agy_text_tertiary'))
            .backgroundColor(Color.Transparent)
            .padding({ left: 8, right: 8, top: 10, bottom: 10 })
            .constraintSize({ minHeight: this.controlHeight, maxHeight: 120 })
            .maxLines(5)
            .enterKeyType(EnterKeyType.Send)
            .onChange((val: string) => {
              this.draftText = val;
            })
            .onSubmit((_enterKey: EnterKeyType) => {
              this.submitDraftText();
            })

          if (this.nativeMode && this.isNativeRunning && this.draftText.trim().length === 0 && this.nativeAttachments.length === 0) {
            Stack() {
              Row()
                .width(12)
                .height(12)
                .borderRadius(3)
                .backgroundColor($r('app.color.agy_on_primary'))
            }
            .width(this.controlHeight)
            .height(this.controlHeight)
            .borderRadius(this.innerRadius)
            .backgroundColor($r('app.color.agy_red'))
            .onClick(() => {
              this.onNativeStop();
            })
          } else {
            Stack() {
              if (this.nativeMode && this.isNativeSending) {
                LoadingProgress().width(18).height(18).color($r('app.color.agy_on_primary'))
              } else {
                SymbolGlyph($r('sys.symbol.arrow_up'))
                  .fontSize(16)
                  .fontWeight(FontWeight.Bold)
                  .fontColor([
                    (this.draftText.trim().length > 0 || (this.nativeMode && this.nativeAttachments.length > 0))
                      ? $r('app.color.agy_on_primary')
                      : $r('app.color.agy_text_tertiary')
                  ])
              }
            }
            .width(this.controlHeight)
            .height(this.controlHeight)
            .borderRadius(this.innerRadius)
            .backgroundColor(
              (this.draftText.trim().length > 0 || (this.nativeMode && this.nativeAttachments.length > 0))
                ? $r('app.color.agy_primary')
                : $r('app.color.agy_fill_weak')
            )
            .enabled(!this.isNativeSending && (this.draftText.trim().length > 0 || (this.nativeMode && this.nativeAttachments.length > 0)))
            .onClick(() => {
              this.submitDraftText();
            })
          }
        } else {
          // 微信级按住说话触控条
          Row({ space: 8 }) {
            SymbolGlyph(
              this.voiceController.isRecording
                ? (this.voiceController.isCancellingBySlideUp
                  ? $r('sys.symbol.arrow_uturn_down')
                  : $r('sys.symbol.waveform'))
                : $r('sys.symbol.mic_fill')
            )
              .fontSize(16)
              .fontWeight(FontWeight.Medium)
              .fontColor([
                this.voiceController.isRecording
                  ? $r('app.color.agy_on_primary')
                  : $r('app.color.agy_primary')
              ])

            Text(this.holdButtonTitle())
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor(
                this.voiceController.isRecording
                  ? $r('app.color.agy_on_primary')
                  : $r('app.color.agy_primary')
              )
              .maxLines(1)
          }
          .justifyContent(FlexAlign.Center)
          .layoutWeight(1)
          .height(this.controlHeight)
          .borderRadius(this.innerRadius)
          .backgroundColor(this.holdSurfaceBackground())
          .scale({
            x: this.voiceController.isRecording ? 0.985 : 1.0,
            y: this.voiceController.isRecording ? 0.985 : 1.0
          })
          .onTouch((ev: TouchEvent) => {
            this.handleVoiceTouch(ev);
          })

          if (this.nativeMode && this.isNativeRunning) {
            Stack() {
              Row()
                .width(12)
                .height(12)
                .borderRadius(3)
                .backgroundColor($r('app.color.agy_on_primary'))
            }
            .width(this.controlHeight)
            .height(this.controlHeight)
            .borderRadius(this.innerRadius)
            .backgroundColor($r('app.color.agy_red'))
            .onClick(() => {
              this.onNativeStop();
            })
          }
        }
      }
      .alignItems(VerticalAlign.Bottom)
      .width('100%')
      .padding(this.containerPadding)
      .borderRadius(this.outerRadius)
      .backgroundBlurStyle(BlurStyle.COMPONENT_ULTRA_THICK)
      .border({
        width: 0.75,
        color: this.voiceController.isRecording
          ? (this.voiceController.isCancellingBySlideUp ? '#73FF3B30' : '#47111111')
          : $r('app.color.agy_hairline')
      })
      .shadow({ radius: 18, color: '#14000000', offsetY: 6 })
      .margin({ left: 12, right: 12 })
    }
    .width('100%')
    .constraintSize({ maxWidth: 660 })
    .padding({ bottom: 6 })
  }
}
