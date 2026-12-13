import { webview } from '@kit.ArkWeb';
import { AppColorScheme } from '../model/RemoteModels';
import { VoiceInputController } from '../speech/VoiceInputController';
import { AppState, appState } from '../state/AppState';
import { AttachmentPicker } from '../util/AttachmentPicker';
import { BridgeScriptLoader, LoadedBridgeScripts } from '../web/BridgeScriptLoader';
import { WebCoordinator } from '../web/WebCoordinator';
import { LoadErrorCard } from '../views/LoadErrorCard';
import { OnboardingSheet } from '../views/OnboardingSheet';
import { SettingsSheet } from '../views/SettingsSheet';
import { TopStatusBar } from '../views/TopStatusBar';
import { VoiceInputBar } from '../views/VoiceInputBar';
import { VoiceRecordingOverlay } from '../views/VoiceRecordingOverlay';

/**
 * 主工作台视图：全幅无割裂画布 + 顶栏状态胶囊 + 错误浮卡（阶段 D/E 将接入输入岛、声波浮层、设置与引导面板）
 */
@Entry
@ComponentV2
struct Index {
  @Local state: AppState = appState;
  @Local coordinator: WebCoordinator = new WebCoordinator();
  @Local voiceController: VoiceInputController = new VoiceInputController();
  @Local showSettingsSheet: boolean = false;
  @Local scripts: LoadedBridgeScripts = { hideScrollbarsJS: '', bridgeJS: '' };
  @Local webDarkMode: WebDarkMode = WebDarkMode.Auto;

  aboutToAppear(): void {
    const uiCtx = this.getUIContext();
    const hostCtx = uiCtx.getHostContext();
    if (hostCtx) {
      this.scripts = BridgeScriptLoader.buildWrappedScripts(hostCtx);
    }
    this.syncWebDarkSetting();
  }

  aboutToDisappear(): void {
    this.voiceController.release();
    this.coordinator.dispose();
  }

  @Monitor('state.appColorScheme', 'state.systemIsDark')
  onColorSchemeChanged(): void {
    this.syncWebDarkSetting();
    this.coordinator.syncWebColorScheme(this.state.appColorScheme, this.state.systemIsDark);
  }

  @Monitor('state.useNativeInputBar')
  onNativeInputModeChanged(): void {
    this.coordinator.syncNativeInputBarMode(this.state.useNativeInputBar);
  }

  private syncWebDarkSetting(): void {
    if (appState.appColorScheme === AppColorScheme.Dark) {
      this.webDarkMode = WebDarkMode.On;
    } else if (appState.appColorScheme === AppColorScheme.Light) {
      this.webDarkMode = WebDarkMode.Off;
    } else {
      this.webDarkMode = WebDarkMode.Auto;
    }
  }

  onBackPress(): boolean {
    try {
      if (this.coordinator.controller.accessBackward()) {
        this.coordinator.controller.backward();
        return true;
      }
    } catch (_) {
      // 忽略
    }
    return false;
  }

  @Builder
  SettingsSheetBuilder() {
    SettingsSheet({
      coordinator: this.coordinator,
      onDismiss: () => {
        this.showSettingsSheet = false;
      },
      onReopenOnboarding: () => {
        this.state.showOnboardingSheet = true;
      }
    })
  }

  @Builder
  OnboardingSheetBuilder() {
    OnboardingSheet({
      coordinator: this.coordinator,
      onDismiss: () => {
        this.state.showOnboardingSheet = false;
      }
    })
  }

  build() {
    Stack() {
      // 1. 底层全幅画布
      Column() {
        TopStatusBar({
          coordinator: this.coordinator,
          onOpenSettings: () => {
            this.showSettingsSheet = true;
          }
        })

        Stack({ alignContent: Alignment.Top }) {
          Web({ src: '', controller: this.coordinator.controller })
            .width('100%')
            .height('100%')
            .backgroundColor($r('app.color.agy_background'))
            .javaScriptAccess(true)
            .domStorageAccess(true)
            .fileAccess(false)
            .mixedMode(MixedMode.None)
            .darkMode(this.webDarkMode)
            .forceDarkAccess(false)
            .javaScriptProxy({
              object: this.coordinator.nativeBridge,
              name: 'agyNative',
              methodList: ['postMessage'],
              controller: this.coordinator.controller
            })
            .runJavaScriptOnDocumentEnd([
              { script: this.scripts.hideScrollbarsJS, scriptRules: ['*'] },
              { script: this.scripts.bridgeJS, scriptRules: ['*'] }
            ])
            .onControllerAttached(() => {
              this.coordinator.onControllerAttached();
            })
            .onPageBegin((event) => {
              this.coordinator.onPageBegin(event.url);
            })
            .onPageEnd((event) => {
              this.coordinator.onPageEnd(event.url);
            })
            .onProgressChange((event) => {
              this.coordinator.onProgressChange(event.newProgress);
            })
            .onRefreshAccessedHistory((event) => {
              this.coordinator.onRefreshAccessedHistory(event.url);
            })
            .onErrorReceive((event) => {
              if (event.request.isMainFrame()) {
                this.coordinator.onMainFrameError(
                  event.error.getErrorCode(),
                  event.error.getErrorInfo()
                );
              }
            })
            .onShowFileSelector((event) => {
              const acceptTypes = event.fileSelector.getAcceptType();
              const allowMulti = event.fileSelector.getMode() === FileSelectorMode.FileOpenMultipleMode;
              AttachmentPicker.pickFilesForWebSelector(acceptTypes, allowMulti).then((uris) => {
                event.result.handleFileList(uris);
              }).catch(() => {
                event.result.handleFileList([]);
              });
              return true;
            })
            .onPermissionRequest((event) => {
              event.request.deny();
            })

          // 顶部 1.5vp 极细单色进度丝（到达 90% 即自动隐退）
          if (appState.isPageLoading && appState.pageProgress > 0.02 && appState.pageProgress < 0.90) {
            Row() {
              Row()
                .width(`${Math.round(appState.pageProgress * 100)}%`)
                .height(1.5)
                .backgroundColor($r('app.color.agy_primary'))
                .opacity(0.65)
            }
            .width('100%')
            .height(1.5)
            .hitTestBehavior(HitTestMode.None)
          }
        }
        .layoutWeight(1)
        .width('100%')
      }
      .width('100%')
      .height('100%')
      .backgroundColor($r('app.color.agy_background'))
      .bindSheet(this.state.showOnboardingSheet, this.OnboardingSheetBuilder(), {
        height: SheetSize.LARGE,
        dragBar: true,
        showClose: false,
        onDisappear: () => {
          this.state.showOnboardingSheet = false;
        }
      })

      // 2. 顶部轻提示微胶囊与底部居中收敛悬浮输入岛
      Column() {
        if (this.state.toastMessage !== null) {
          Text(this.state.toastMessage)
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.agy_on_primary'))
            .padding({ left: 14, right: 14, top: 7, bottom: 7 })
            .backgroundColor($r('app.color.agy_primary'))
            .opacity(0.9)
            .borderRadius(999)
            .shadow({ radius: 10, color: '#1F000000', offsetY: 4 })
            .margin({ top: 52 })
            .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -12 })))
            .hitTestBehavior(HitTestMode.None)
        }

        Blank().layoutWeight(1).hitTestBehavior(HitTestMode.Transparent)

        if (this.state.useNativeInputBar && !this.state.isOnAuthPage && this.state.hasDetectedRemoteInput) {
          VoiceInputBar({
            voiceController: this.voiceController,
            coordinator: this.coordinator
          })
            .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: 24 })))
        }
      }
      .width('100%')
      .height('100%')
      .hitTestBehavior(HitTestMode.Transparent)

      // 3. 断网或代理异常卡片
      if (this.state.pageLoadError !== null) {
        LoadErrorCard({
          errorMessage: this.state.pageLoadError,
          onOpenSettings: () => {
            this.showSettingsSheet = true;
          },
          onRetry: () => {
            this.coordinator.reloadPage();
          }
        })
      }

      // 4. 中央实时语音声波浮层
      if (this.voiceController.isRecording) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('#14000000')
          .hitTestBehavior(HitTestMode.None)

        VoiceRecordingOverlay({
          voiceController: this.voiceController
        })
          .hitTestBehavior(HitTestMode.None)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.agy_background'))
    .bindSheet(this.showSettingsSheet, this.SettingsSheetBuilder(), {
      height: SheetSize.LARGE,
      dragBar: true,
      showClose: false,
      onDisappear: () => {
        this.showSettingsSheet = false;
      }
    })
  }
}
