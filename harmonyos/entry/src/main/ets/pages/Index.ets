import { hilog } from '@kit.PerformanceAnalysisKit';
import { webview } from '@kit.ArkWeb';
import { AppConstants } from '../common/Constants';
import { XrayCore } from '../core/XrayCore';
import { AppColorScheme } from '../model/RemoteModels';
import { RemoteWorkspaceController } from '../protocol/RemoteWorkspaceController';
import { VoiceInputController } from '../speech/VoiceInputController';
import { AppState, appState } from '../state/AppState';
import { AttachmentPicker } from '../util/AttachmentPicker';
import { BridgeScriptLoader, LoadedBridgeScripts } from '../web/BridgeScriptLoader';
import { WebCoordinator } from '../web/WebCoordinator';
import { LoadErrorCard } from '../views/LoadErrorCard';
import { NativeWorkspaceView } from '../views/NativeWorkspaceView';
import { OnboardingSheet } from '../views/OnboardingSheet';
import { SettingsSheet } from '../views/SettingsSheet';
import { TopStatusBar } from '../views/TopStatusBar';
import { VoiceInputBar } from '../views/VoiceInputBar';
import { VoiceRecordingOverlay } from '../views/VoiceRecordingOverlay';

/**
 * 主工作台视图：支持 Boq HTTP 中继原生远程工作台与完整网页兜底双模切换
 */
@Entry
@ComponentV2
struct Index {
  @Local state: AppState = appState;
  @Local coordinator: WebCoordinator = new WebCoordinator();
  @Local remoteController: RemoteWorkspaceController = new RemoteWorkspaceController(
    () => this.coordinator.getActiveLocalPort()
  );
  @Local voiceController: VoiceInputController = new VoiceInputController();
  @Local showSettingsSheet: boolean = false;
  @Local showLoginWebView: boolean = false;
  @Local scrollSignal: number = 0;
  @Local scripts: LoadedBridgeScripts = { hideScrollbarsJS: '', bridgeJS: '' };
  @Local webDarkMode: WebDarkMode = WebDarkMode.Auto;

  aboutToAppear(): void {
    const uiCtx = this.getUIContext();
    const hostCtx = uiCtx.getHostContext();
    if (hostCtx) {
      this.scripts = BridgeScriptLoader.buildWrappedScripts(hostCtx);
    }
    this.syncWebDarkSetting();

    this.coordinator.onProxyReadyCallback = () => {
      if (this.state.useNativeWorkspace && !this.showLoginWebView) {
        this.remoteController.startOrRefresh().catch(() => {});
      }
    };
    this.coordinator.onAuthPageCompletedCallback = () => {
      if (this.showLoginWebView) {
        this.showLoginWebView = false;
        this.state.setUseNativeWorkspace(true);
        this.remoteController.startOrRefresh().catch(() => {});
      }
    };

    if (this.state.useNativeWorkspace) {
      XrayCore.probeVersion().then((resp: string) => {
        hilog.info(0x0000, 'AgyXray', 'Xray 核心自检: %{public}s', resp);
      }).catch(() => {});
      this.coordinator.ensureTunnelReady().catch(() => {});
    }
  }

  aboutToDisappear(): void {
    this.voiceController.release();
    this.remoteController.dispose();
    this.coordinator.dispose();
  }

  private openGoogleLoginWebView(): void {
    this.showLoginWebView = true;
    this.coordinator.beginAuthLoginFlow();
  }

  private toggleWorkspaceMode(): void {
    if (this.showLoginWebView) {
      this.showLoginWebView = false;
      this.state.setUseNativeWorkspace(true);
      this.remoteController.startOrRefresh().catch(() => {});
      return;
    }
    const nextNative = !this.state.useNativeWorkspace;
    this.state.setUseNativeWorkspace(nextNative);
    if (nextNative) {
      this.remoteController.startOrRefresh().catch(() => {});
    } else {
      const targetUrl = this.remoteController.activeCascadeId.length > 0 && this.remoteController.selectedInstanceUuid.length > 0
        ? `${AppConstants.OFFICIAL_PORTAL_URL}/r/${this.remoteController.selectedInstanceUuid}`
        : this.state.activeURLString;
      this.coordinator.loadURL(targetUrl);
    }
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
          remoteController: this.remoteController,
          isShowingWebLogin: this.showLoginWebView,
          onOpenSettings: () => {
            this.showSettingsSheet = true;
          },
          onToggleWorkspaceMode: () => {
            this.toggleWorkspaceMode();
          },
          onScrollToApproval: () => {
            this.scrollSignal++;
          }
        })

        if (this.state.useNativeWorkspace && !this.showLoginWebView) {
          NativeWorkspaceView({
            controller: this.remoteController,
            scrollSignal: this.scrollSignal,
            onRequestLogin: () => {
              this.openGoogleLoginWebView();
            },
            onSwitchToWeb: () => {
              this.state.setUseNativeWorkspace(false);
              this.coordinator.loadURL(this.state.activeURLString);
            },
            onOpenSettings: () => {
              this.showSettingsSheet = true;
            }
          })
            .layoutWeight(1)
            .width('100%')
        } else {
          if (this.showLoginWebView) {
            Row({ space: 8 }) {
              Text('请在此完成 Google 账号登录，授权后将自动返回原生工作台')
                .fontSize(12)
                .fontColor($r('app.color.agy_text_secondary'))
                .layoutWeight(1)
              Text('返回原生')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.agy_primary'))
                .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                .backgroundColor($r('app.color.agy_fill_weak'))
                .borderRadius(999)
                .onClick(() => {
                  this.showLoginWebView = false;
                  this.remoteController.startOrRefresh().catch(() => {});
                })
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 7, bottom: 7 })
            .backgroundColor($r('app.color.agy_fill_faint'))
          }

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

        if (
          (this.state.useNativeWorkspace && !this.showLoginWebView &&
            this.remoteController.selectedInstanceUuid.length > 0 && !this.remoteController.isAuthRequired) ||
          ((!this.state.useNativeWorkspace || this.showLoginWebView) &&
            this.state.useNativeInputBar && !this.state.isOnAuthPage && this.state.hasDetectedRemoteInput)
        ) {
          VoiceInputBar({
            voiceController: this.voiceController,
            coordinator: this.coordinator,
            nativeMode: this.state.useNativeWorkspace && !this.showLoginWebView,
            isNativeRunning: this.remoteController.isRunning(),
            isNativeSending: this.remoteController.isSending,
            nativeAttachments: this.remoteController.toRemoteAttachments(),
            onNativeSend: (text: string) => {
              this.remoteController.sendMessage(text).catch(() => {});
            },
            onNativeStop: () => {
              this.remoteController.cancelGeneration().catch(() => {});
            },
            onNativePickAttachment: () => {
              this.remoteController.pickNativeAttachments().catch(() => {});
            },
            onNativeRemoveAttachment: (index: number) => {
              this.remoteController.removeNativeAttachment(index);
            },
            onNativeSelectModel: (label: string) => {
              this.remoteController.selectModelByLabel(label);
            },
            onNativeRefreshModels: () => {
              this.remoteController.refreshModels();
            }
          })
            .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: 24 })))
        }
      }
      .width('100%')
      .height('100%')
      .hitTestBehavior(HitTestMode.Transparent)

      // 3. 断网或代理异常卡片（仅在网页模式显示）
      if ((!this.state.useNativeWorkspace || this.showLoginWebView) && this.state.pageLoadError !== null) {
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
