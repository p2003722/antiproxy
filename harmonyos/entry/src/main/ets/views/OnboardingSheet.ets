import { BusinessError, pasteboard } from '@kit.BasicServicesKit';
import { http } from '@kit.NetworkKit';
import { AppConstants } from '../common/Constants';
import { XrayCore } from '../core/XrayCore';
import {
  cloneProxyConfig,
  createDefaultProxyConfig,
  ProxyConfig,
  proxyNodeKey,
  ProxyProtocolType,
  proxySummaryText
} from '../model/ProxyConfig';
import { ProxyURLParser } from '../parser/ProxyURLParser';
import { AppState, appState } from '../state/AppState';
import { WebCoordinator } from '../web/WebCoordinator';

/**
 * 首次启动使用指引面板（1:1 移植自 OnboardingSheetView.swift）
 */
@ComponentV2
export struct OnboardingSheet {
  @Param coordinator: WebCoordinator = new WebCoordinator();
  @Event onDismiss: () => void = () => {};

  @Local state: AppState = appState;
  @Local selectedConfig: ProxyConfig = createDefaultProxyConfig();
  @Local subscriptionURL: string = '';
  @Local fetchedNodes: ProxyConfig[] = [];
  @Local isFetching: boolean = false;
  @Local feedbackText: string | null = null;

  aboutToAppear(): void {
    this.selectedConfig = cloneProxyConfig(this.state.proxyConfig);
    this.subscriptionURL = this.state.subscriptionURL;
    if (this.state.cachedNodes.length > 0) {
      this.fetchedNodes = this.state.cachedNodes.slice();
    }
  }

  @Builder
  NodeSelectMenuBuilder() {
    Menu() {
      if (this.fetchedNodes.length === 0) {
        MenuItem({ content: proxySummaryText(this.selectedConfig) })
      } else {
        ForEach(this.fetchedNodes, (node: ProxyConfig, idx: number) => {
          MenuItem({ content: this.nodeOptionTitle(node) })
            .selected(proxyNodeKey(this.selectedConfig) === proxyNodeKey(node))
            .selectIcon(true)
            .onClick(() => {
              this.selectedConfig = cloneProxyConfig(node);
            })
        }, (node: ProxyConfig, idx: number) => `${idx}_${proxyNodeKey(node)}`)
      }
    }
  }

  private nodeOptionTitle(node: ProxyConfig): string {
    const ms = this.state.getNodeLatency(node);
    const suffix = ms !== null ? ` (${ms}ms)` : '';
    return `${node.name}${suffix}`;
  }

  private importClipboardNode(): void {
    try {
      const sysPasteboard = pasteboard.getSystemPasteboard();
      const raw = sysPasteboard.getDataSync().getPrimaryText();
      if (!raw || raw.length === 0) {
        this.feedbackText = '剪贴板为空，请先复制节点链接';
        return;
      }
      const list = ProxyURLParser.parseMultipleNodes(raw);
      if (list.length > 0) {
        this.fetchedNodes = list;
        this.selectedConfig = cloneProxyConfig(list[0]);
        this.feedbackText = `已识别节点：${list[0].name}`;
      } else {
        try {
          const single = ProxyURLParser.parseSingleURI(raw);
          this.selectedConfig = single;
          this.feedbackText = `已识别节点：${single.name}`;
        } catch (_) {
          this.feedbackText = '未识别到支持的节点格式';
        }
      }
    } catch (e) {
      const err = e as BusinessError;
      this.feedbackText = `读取剪贴板失败：${err.message || err.code}`;
    }
  }

  private async fetchNodes(): Promise<void> {
    const trimmed = this.subscriptionURL.trim();
    if (!/^https?:\/\/\S+/i.test(trimmed)) {
      this.feedbackText = '订阅地址格式有误';
      return;
    }
    this.state.setSubscriptionURL(trimmed);
    this.isFetching = true;

    const req = http.createHttp();
    try {
      const resp = await req.request(trimmed, {
        method: http.RequestMethod.GET,
        header: {
          'User-Agent': AppConstants.SUBSCRIPTION_USER_AGENT
        },
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 12000,
        readTimeout: 12000
      });

      if (resp.responseCode < 200 || resp.responseCode >= 400) {
        this.feedbackText = `拉取失败：HTTP ${resp.responseCode}`;
        return;
      }

      const text = typeof resp.result === 'string' ? resp.result : '';
      if (text.length === 0) {
        this.feedbackText = '订阅内容无法解析';
        return;
      }

      const nodes = ProxyURLParser.parseMultipleNodes(text);
      if (nodes.length === 0) {
        this.feedbackText = '未在订阅中找到兼容节点';
        return;
      }

      this.fetchedNodes = nodes;
      this.state.setCachedNodes(nodes);
      this.selectedConfig = cloneProxyConfig(nodes[0]);
      this.feedbackText = `已解析 ${nodes.length} 个节点，正在并发测速优选最快节点...`;

      const map = await this.coordinator.pingNodesPool(nodes);
      this.state.setNodeLatencies(map);
      this.state.hasCompletedLatencyTest = true;

      const ranked = XrayCore.rankNodesByLatency(nodes, map);
      this.fetchedNodes = ranked;
      this.state.setCachedNodes(ranked);

      if (ranked.length > 0) {
        const best = ranked[0];
        const bestKey = proxyNodeKey(best);
        if (Object.keys(map).indexOf(bestKey) >= 0) {
          const bestMs = map[bestKey];
          this.selectedConfig = cloneProxyConfig(best);
          this.feedbackText = `已自动优选最低延迟节点：${best.name} (${bestMs}ms)`;
          return;
        }
      }
      this.feedbackText = `已获取 ${nodes.length} 个节点，默认选中：${nodes[0].name}`;
    } catch (e) {
      const err = e as BusinessError;
      this.feedbackText = `拉取失败：${err.message || err.code || '网络异常'}`;
    } finally {
      this.isFetching = false;
      try {
        req.destroy();
      } catch (_) {
        // 忽略
      }
    }
  }

  private completeOnboarding(): void {
    const chosen = cloneProxyConfig(this.selectedConfig);
    this.state.setProxyConfig(chosen);
    this.state.setHasCompletedOnboarding(true);
    this.state.showOnboardingSheet = false;
    this.onDismiss();
    this.coordinator.applyProxyAndLoad(chosen, this.state.activeURLString).catch(() => {});
  }

  @Builder
  StepHeader(num: string, title: string, subtitle: string) {
    Row({ space: 12 }) {
      Text(num)
        .fontSize(11.5)
        .fontWeight(FontWeight.Medium)
        .fontFamily('monospace')
        .fontFeature('"tnum" 1')
        .fontColor($r('app.color.agy_text_secondary'))
        .textAlign(TextAlign.Center)
        .width(26)
        .height(26)
        .borderRadius(13)
        .backgroundColor($r('app.color.agy_fill_weak'))

      Column({ space: 5 }) {
        Text(title)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.agy_primary'))

        Text(subtitle)
          .fontSize(13)
          .fontColor($r('app.color.agy_text_secondary'))
          .lineHeight(19)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .alignItems(VerticalAlign.Top)
    .width('100%')
  }

  build() {
    Column() {
      Scroll() {
        Column({ space: 22 }) {
          // 顶部标题区
          Column({ space: 8 }) {
            Text('首次使用指引')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .letterSpacing(1.2)
              .fontColor($r('app.color.agy_text_secondary'))

            Text('欢迎使用 AGY 远程')
              .fontSize(22)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.agy_primary'))

            Text('无需开启手机全局 VPN，应用内独立连接并实时接管桌面端 Antigravity 会话。')
              .fontSize(13.5)
              .fontColor($r('app.color.agy_text_secondary'))
              .lineHeight(20)
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
          .padding({ top: 14 })

          // 步骤 01
          Column({ space: 10 }) {
            this.StepHeader(
              '01',
              '配置应用内代理通道（可选）',
              '若当前网络无法直连 Google，可粘贴机场订阅或剪贴板节点链接，仅作用于本应用。'
            )

            Column({ space: 10 }) {
              Row({ space: 8 }) {
                TextInput({
                  placeholder: '粘贴 Clash / 通用订阅链接',
                  text: this.subscriptionURL
                })
                  .type(InputType.URL)
                  .fontSize(13)
                  .fontColor($r('app.color.agy_primary'))
                  .placeholderColor($r('app.color.agy_text_tertiary'))
                  .backgroundColor($r('app.color.agy_fill_faint'))
                  .borderRadius(10)
                  .padding({ left: 11, right: 11, top: 8, bottom: 8 })
                  .layoutWeight(1)
                  .onChange((val: string) => {
                    this.subscriptionURL = val;
                  })

                if (this.isFetching) {
                  Stack() {
                    LoadingProgress().width(18).height(18)
                  }
                  .width(58)
                  .height(32)
                } else {
                  Button('拉取')
                    .fontSize(12.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.agy_on_primary'))
                    .backgroundColor($r('app.color.agy_primary'))
                    .height(32)
                    .padding({ left: 13, right: 13 })
                    .borderRadius(999)
                    .enabled(this.subscriptionURL.trim().length > 0 && !this.isFetching)
                    .onClick(() => {
                      this.fetchNodes().catch(() => {});
                    })
                }
              }
              .width('100%')

              Row({ space: 8 }) {
                PasteButton({
                  icon: PasteIconStyle.LINES,
                  text: PasteDescription.PASTE,
                  buttonType: ButtonType.Capsule
                })
                  .fontSize(12)
                  .iconSize(11)
                  .fontColor($r('app.color.agy_primary'))
                  .iconColor($r('app.color.agy_primary'))
                  .backgroundColor($r('app.color.agy_fill_weak'))
                  .padding({ left: 11, right: 11, top: 6, bottom: 6 })
                  .height(28)
                  .onClick((_event: ClickEvent, result: PasteButtonOnClickResult) => {
                    if (result === PasteButtonOnClickResult.SUCCESS) {
                      this.importClipboardNode();
                    } else {
                      this.feedbackText = '未获剪贴板授权';
                    }
                  })

                Blank().layoutWeight(1)

                Row({ space: 4 }) {
                  Text(
                    this.selectedConfig.protocolType === ProxyProtocolType.Direct
                      ? '当前：系统直连'
                      : this.selectedConfig.name
                  )
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.agy_text_secondary'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .constraintSize({ maxWidth: 160 })

                  if (this.fetchedNodes.length > 0) {
                    SymbolGlyph($r('sys.symbol.chevron_down'))
                      .fontSize(9)
                      .fontWeight(FontWeight.Bold)
                      .fontColor([$r('app.color.agy_text_secondary')])
                  }
                }
                .bindMenu(this.NodeSelectMenuBuilder())
              }
              .width('100%')

              if (this.feedbackText !== null) {
                Text(this.feedbackText)
                  .fontSize(12)
                  .fontColor($r('app.color.agy_text_secondary'))
                  .lineHeight(17)
                  .width('100%')
              }
            }
            .padding(12)
            .margin({ left: 38 })
            .backgroundColor($r('app.color.agy_fill_faint'))
            .borderRadius(14)
            .border({ width: 0.5, color: $r('app.color.agy_hairline') })
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')

          // 步骤 02
          this.StepHeader(
            '02',
            '登录账号并自动记忆远程设备',
            '首次使用 Google 密码或手机提示确认登录一次即可持久保持。点进任意在线电脑后将自动记忆该主机，顶栏可一键切换。'
          )

          // 步骤 03
          this.StepHeader(
            '03',
            '按住说话 · 松手直发 · 上滑取消',
            '底部悬浮输入岛支持对讲级实时语音识别，松手立即发送，上滑撤回；点顶栏波形按钮可随时切回网页原装输入框。'
          )
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')
        .padding({ left: 18, right: 18, top: 16, bottom: 20 })
      }
      .layoutWeight(1)
      .width('100%')

      Divider().strokeWidth(0.5).color($r('app.color.agy_hairline'))

      // 底部固定主操作栏
      Row({ space: 12 }) {
        if (this.selectedConfig.protocolType !== ProxyProtocolType.Direct) {
          Button('先用直连')
            .fontSize(13.5)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.agy_text_secondary'))
            .backgroundColor(Color.Transparent)
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .onClick(() => {
              this.selectedConfig = createDefaultProxyConfig();
              this.completeOnboarding();
            })
        }

        Blank().layoutWeight(1)

        Button() {
          Row({ space: 6 }) {
            Text('进入远程工作台')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.agy_on_primary'))
            SymbolGlyph($r('sys.symbol.arrow_right'))
              .fontSize(12)
              .fontWeight(FontWeight.Bold)
              .fontColor([$r('app.color.agy_on_primary')])
          }
          .padding({ left: 20, right: 20, top: 11, bottom: 11 })
        }
        .backgroundColor($r('app.color.agy_primary'))
        .borderRadius(999)
        .onClick(() => {
          this.completeOnboarding();
        })
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: 14, bottom: 14 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.agy_background'))
  }
}
