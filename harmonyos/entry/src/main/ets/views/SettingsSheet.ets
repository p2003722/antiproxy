import { BusinessError, pasteboard } from '@kit.BasicServicesKit';
import { http } from '@kit.NetworkKit';
import { AppConstants } from '../common/Constants';
import { XrayCore } from '../core/XrayCore';
import {
  ALL_PROXY_PROTOCOLS,
  cloneProxyConfig,
  createDefaultProxyConfig,
  protocolBadgeText,
  protocolDisplayName,
  ProxyConfig,
  proxyNodeKey,
  ProxyProtocolType,
  proxySummaryText,
  SHADOWSOCKS_CIPHERS
} from '../model/ProxyConfig';
import {
  ALL_COLOR_SCHEMES,
  AppColorScheme,
  deviceSubtitleText,
  RememberedDevice
} from '../model/RemoteModels';
import { ProxyURLParser } from '../parser/ProxyURLParser';
import { AppState, appState } from '../state/AppState';
import { WebCoordinator } from '../web/WebCoordinator';
import { HairlineDivider, statusColorResource } from './Styles';

/**
 * 控制台设置面板（1:1 移植自 SettingsSheetView.swift：遥测头卡、一键粘贴与订阅拉取、节点列表、协议明细、记忆设备与外观同步）
 */
@ComponentV2
export struct SettingsSheet {
  @Param coordinator: WebCoordinator = new WebCoordinator();
  @Event onDismiss: () => void = () => {};
  @Event onReopenOnboarding: () => void = () => {};

  @Local state: AppState = appState;
  @Local editingConfig: ProxyConfig = createDefaultProxyConfig();
  @Local editingURL: string = '';
  @Local subscriptionURL: string = '';
  @Local fetchedNodes: ProxyConfig[] = [];
  @Local isFetchingSubscription: boolean = false;
  @Local isTestingSpeed: boolean = false;
  @Local statusBanner: string | null = null;

  aboutToAppear(): void {
    this.editingConfig = cloneProxyConfig(this.state.proxyConfig);
    this.editingURL = this.state.activeURLString;
    this.subscriptionURL = this.state.subscriptionURL;
    this.fetchedNodes = this.state.cachedNodes.slice();
  }

  private updateEditingConfig(mutator: (cfg: ProxyConfig) => void): void {
    const next = cloneProxyConfig(this.editingConfig);
    mutator(next);
    this.editingConfig = next;
  }

  private latencyNumberString(): string {
    switch (this.state.tunnelStatus.kind) {
      case 'connected':
        return this.state.tunnelStatus.latencyMs >= 0
          ? this.state.tunnelStatus.latencyMs.toString()
          : 'OK';
      case 'idle':
        return '—';
      case 'connecting':
        return '...';
      case 'failed':
        return 'ERR';
    }
  }

  private latencyUnitString(): string {
    if (this.state.tunnelStatus.kind === 'connected' && this.state.tunnelStatus.latencyMs >= 0) {
      return 'ms';
    }
    return '';
  }

  private needsSNIField(): boolean {
    const t = this.editingConfig.protocolType;
    return t === ProxyProtocolType.Trojan ||
      t === ProxyProtocolType.VLESS ||
      t === ProxyProtocolType.VMess ||
      t === ProxyProtocolType.HttpsConnect;
  }

  private isRealityVLESS(): boolean {
    return this.editingConfig.protocolType === ProxyProtocolType.VLESS &&
      (this.editingConfig.realityPublicKey.length > 0 || this.editingConfig.security === 'reality');
  }

  @Builder
  ProtocolMenuBuilder() {
    Menu() {
      ForEach(ALL_PROXY_PROTOCOLS, (pType: ProxyProtocolType) => {
        MenuItem({ content: protocolDisplayName(pType) })
          .selected(this.editingConfig.protocolType === pType)
          .selectIcon(true)
          .onClick(() => {
            this.updateEditingConfig((cfg: ProxyConfig) => {
              cfg.protocolType = pType;
            });
          })
      }, (pType: ProxyProtocolType) => pType)
    }
  }

  @Builder
  CipherMenuBuilder() {
    Menu() {
      ForEach(SHADOWSOCKS_CIPHERS, (cipher: string) => {
        MenuItem({ content: cipher })
          .selected(this.editingConfig.ssCipher === cipher)
          .selectIcon(true)
          .onClick(() => {
            this.updateEditingConfig((cfg: ProxyConfig) => {
              cfg.ssCipher = cipher;
            });
          })
      }, (cipher: string) => cipher)
    }
  }

  @Builder
  MenuPillLabel(title: string) {
    Row({ space: 5 }) {
      Text(title)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.agy_primary'))
        .maxLines(1)
      SymbolGlyph($r('sys.symbol.chevron_down'))
        .fontSize(9.5)
        .fontWeight(FontWeight.Bold)
        .fontColor([$r('app.color.agy_text_tertiary')])
    }
    .padding({ left: 11, right: 11, top: 6, bottom: 6 })
    .backgroundColor($r('app.color.agy_fill_weak'))
    .borderRadius(999)
  }

  @Builder
  NodeRow(node: ProxyConfig) {
    Row({ space: 10 }) {
      Row()
        .width(7)
        .height(7)
        .borderRadius(999)
        .backgroundColor(
          proxyNodeKey(this.editingConfig) === proxyNodeKey(node)
            ? $r('app.color.agy_primary')
            : $r('app.color.agy_hairline')
        )

      Text(node.name)
        .fontSize(13)
        .fontWeight(proxyNodeKey(this.editingConfig) === proxyNodeKey(node) ? FontWeight.Medium : FontWeight.Normal)
        .fontColor($r('app.color.agy_primary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)

      if (this.state.getNodeLatency(node) !== null) {
        Text(`${this.state.getNodeLatency(node)}ms`)
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontFamily('monospace')
          .fontFeature('"tnum" 1')
          .fontColor(
            (this.state.getNodeLatency(node) ?? 999) < 260
              ? $r('app.color.agy_green')
              : $r('app.color.agy_orange')
          )
      } else if (this.state.hasCompletedLatencyTest) {
        Text('超时')
          .fontSize(10.5)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.agy_red'))
      }

      if (ProxyURLParser.isLikelyHongKongNode(node.name)) {
        Text('香港受限')
          .fontSize(10.5)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.agy_orange'))
          .padding({ left: 7, right: 7, top: 3, bottom: 3 })
          .backgroundColor('#24FF9500')
          .borderRadius(999)
      } else {
        Text(protocolBadgeText(node))
          .fontSize(10.5)
          .fontWeight(FontWeight.Medium)
          .fontFamily('monospace')
          .fontColor($r('app.color.agy_text_secondary'))
          .padding({ left: 7, right: 7, top: 3, bottom: 3 })
          .backgroundColor($r('app.color.agy_fill_weak'))
          .borderRadius(999)
      }
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 10, bottom: 10 })
    .onClick(() => {
      this.editingConfig = cloneProxyConfig(node);
    })
  }

  private importFromClipboard(): void {
    try {
      const sysPasteboard = pasteboard.getSystemPasteboard();
      const raw = sysPasteboard.getDataSync().getPrimaryText();
      if (!raw || raw.length === 0) {
        this.statusBanner = '剪贴板为空，请先复制机场节点分享链接';
        return;
      }
      const parsedList = ProxyURLParser.parseMultipleNodes(raw);
      if (parsedList.length > 1) {
        this.fetchedNodes = parsedList;
        this.state.setCachedNodes(parsedList);
        this.editingConfig = cloneProxyConfig(parsedList[0]);
        this.runAutoSpeedTestAndSelectBest(parsedList).catch(() => {});
      } else if (parsedList.length === 1) {
        this.editingConfig = cloneProxyConfig(parsedList[0]);
        this.statusBanner = `已导入：${proxySummaryText(parsedList[0])}`;
      } else {
        try {
          const single = ProxyURLParser.parseSingleURI(raw);
          this.editingConfig = single;
          this.statusBanner = `已导入：${proxySummaryText(single)}`;
        } catch (parseErr) {
          this.statusBanner = parseErr instanceof Error ? parseErr.message : '节点格式无法解析';
        }
      }
    } catch (e) {
      const err = e as BusinessError;
      this.statusBanner = `读取剪贴板失败：${err.message || err.code}`;
    }
  }

  private async fetchSubscriptionNodes(): Promise<void> {
    const trimmed = this.subscriptionURL.trim();
    if (!/^https?:\/\/\S+/i.test(trimmed)) {
      this.statusBanner = '订阅链接格式无效';
      return;
    }
    this.state.setSubscriptionURL(trimmed);
    this.isFetchingSubscription = true;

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
      this.isFetchingSubscription = false;

      if (resp.responseCode < 200 || resp.responseCode >= 400) {
        this.statusBanner = `拉取订阅失败：HTTP ${resp.responseCode}`;
        return;
      }

      const text = typeof resp.result === 'string' ? resp.result : '';
      if (text.length === 0) {
        this.statusBanner = '订阅返回内容无法解码';
        return;
      }

      const nodes = ProxyURLParser.parseMultipleNodes(text);
      if (nodes.length === 0) {
        this.statusBanner = '未在订阅中找到支持的节点';
      } else {
        this.fetchedNodes = nodes;
        this.state.setCachedNodes(nodes);
        this.editingConfig = cloneProxyConfig(nodes[0]);
        await this.runAutoSpeedTestAndSelectBest(nodes);
      }
    } catch (e) {
      this.isFetchingSubscription = false;
      const err = e as BusinessError;
      this.statusBanner = `拉取订阅失败：${err.message || err.code || '网络异常'}`;
    } finally {
      try {
        req.destroy();
      } catch (_) {
        // 忽略
      }
    }
  }

  private async runAutoSpeedTestAndSelectBest(nodes: ProxyConfig[]): Promise<void> {
    if (nodes.length === 0) {
      return;
    }
    this.isTestingSpeed = true;
    this.statusBanner = `已解析 ${nodes.length} 个节点，正在并发测速优选最快线路...`;

    const latencyMap = await this.coordinator.pingNodesPool(nodes);
    this.state.setNodeLatencies(latencyMap);
    this.state.hasCompletedLatencyTest = true;

    const ranked = XrayCore.rankNodesByLatency(nodes, latencyMap);
    this.fetchedNodes = ranked;
    this.state.setCachedNodes(ranked);
    this.isTestingSpeed = false;

    const availCount = Object.keys(latencyMap).length;
    if (ranked.length > 0) {
      const best = ranked[0];
      const bestKey = proxyNodeKey(best);
      if (Object.keys(latencyMap).indexOf(bestKey) >= 0) {
        const bestMs = latencyMap[bestKey];
        this.editingConfig = cloneProxyConfig(best);
        this.statusBanner =
          `测速完成（${availCount}/${nodes.length} 可用）· 已自动优选最低延迟：${best.name} (${bestMs}ms)`;
        return;
      }
    }
    this.statusBanner = `已获取 ${nodes.length} 个节点，但当前网络下测速均超时，可手动点选节点尝试连接`;
  }

  private applyChangesAndClose(): void {
    const savedConfig = cloneProxyConfig(this.editingConfig);
    const savedURL = this.editingURL.trim();
    this.state.setProxyConfig(savedConfig);
    if (savedURL.length > 0) {
      this.state.setActiveURLString(savedURL);
    }
    this.onDismiss();
    this.coordinator.applyProxyAndLoad(savedConfig, this.state.activeURLString).catch(() => {});
  }

  build() {
    Column() {
      // 顶部导航头
      Row({ space: 12 }) {
        Column({ space: 2 }) {
          Text('连接与设备')
            .fontSize(17)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.agy_primary'))
            .maxLines(1)
          Text('应用级独立出口 · 自动记忆主机')
            .fontSize(11.5)
            .fontColor($r('app.color.agy_text_secondary'))
            .maxLines(1)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Row({ space: 8 }) {
          Button('取消')
            .fontSize(13.5)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.agy_text_secondary'))
            .backgroundColor($r('app.color.agy_fill_weak'))
            .height(32)
            .padding({ left: 13, right: 13 })
            .borderRadius(999)
            .onClick(() => {
              this.onDismiss();
            })

          Button('保存')
            .fontSize(13.5)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.agy_on_primary'))
            .backgroundColor($r('app.color.agy_primary'))
            .height(32)
            .padding({ left: 15, right: 15 })
            .borderRadius(999)
            .onClick(() => {
              this.applyChangesAndClose();
            })
        }
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: 18, bottom: 14 })

      Divider().strokeWidth(0.5).color($r('app.color.agy_hairline'))

      Scroll() {
        Column({ space: 20 }) {
          // 1. 顶部实时链路遥测头卡
          Row({ space: 12 }) {
            Column({ space: 4 }) {
              Row({ space: 6 }) {
                Row()
                  .width(6.5)
                  .height(6.5)
                  .borderRadius(999)
                  .backgroundColor(statusColorResource(this.state.tunnelStatus))
                Text('当前链路状态')
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.agy_text_secondary'))
              }

              Text(proxySummaryText(this.editingConfig))
                .fontSize(14.5)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.agy_primary'))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            Row({ space: 3 }) {
              Text(this.latencyNumberString())
                .fontSize(26)
                .fontWeight(FontWeight.Lighter)
                .fontFeature('"tnum" 1')
                .fontColor($r('app.color.agy_primary'))
              if (this.latencyUnitString().length > 0) {
                Text(this.latencyUnitString())
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.agy_text_secondary'))
              }
            }
            .alignItems(VerticalAlign.Bottom)
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 14, bottom: 14 })
          .backgroundColor($r('app.color.agy_fill_faint'))
          .borderRadius(16)
          .border({ width: 0.5, color: $r('app.color.agy_hairline') })

          if (this.statusBanner !== null) {
            Row({ space: 8 }) {
              Row()
                .width(5)
                .height(5)
                .borderRadius(999)
                .backgroundColor($r('app.color.agy_primary'))
                .margin({ top: 6 })
              Text(this.statusBanner)
                .fontSize(12.5)
                .fontColor($r('app.color.agy_primary'))
                .lineHeight(18)
                .layoutWeight(1)
            }
            .alignItems(VerticalAlign.Top)
            .width('100%')
            .padding({ left: 14, right: 14, top: 11, bottom: 11 })
            .backgroundColor($r('app.color.agy_fill_weak'))
            .borderRadius(12)
          }

          // 2. 机场订阅与剪贴板导入
          Column({ space: 8 }) {
            Row() {
              Text('快速导入第三方机场')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.agy_text_secondary'))
                .padding({ left: 4 })

              Blank().layoutWeight(1)

              if (this.fetchedNodes.length > 0) {
                Row({ space: 4 }) {
                  if (this.isTestingSpeed) {
                    LoadingProgress().width(14).height(14)
                  } else {
                    SymbolGlyph($r('sys.symbol.bolt'))
                      .fontSize(11)
                      .fontColor([$r('app.color.agy_text_secondary')])
                  }
                  Text(this.isTestingSpeed ? '正在测速优选...' : '重新测速优选')
                    .fontSize(11.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.agy_text_secondary'))
                }
                .enabled(!this.isTestingSpeed && !this.isFetchingSubscription)
                .onClick(() => {
                  this.runAutoSpeedTestAndSelectBest(this.fetchedNodes).catch(() => {});
                })
              }
            }
            .width('100%')

            Column() {
              // 剪贴板导入行：保留文案，右侧由系统安全控件 PasteButton 授权读取
              Row({ space: 12 }) {
                Stack() {
                  SymbolGlyph($r('sys.symbol.text_clipboard'))
                    .fontSize(15)
                    .fontWeight(FontWeight.Medium)
                    .fontColor([$r('app.color.agy_primary')])
                }
                .width(28)
                .height(28)
                .borderRadius(8)
                .backgroundColor($r('app.color.agy_fill_weak'))

                Column({ space: 2 }) {
                  Text('从剪贴板导入节点链接')
                    .fontSize(14)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.agy_primary'))
                  Text('支持 VLESS Reality · VMess · Trojan · SS')
                    .fontSize(11.5)
                    .fontColor($r('app.color.agy_text_tertiary'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                PasteButton({
                  icon: PasteIconStyle.LINES,
                  text: PasteDescription.PASTE,
                  buttonType: ButtonType.Capsule
                })
                  .fontSize(12)
                  .iconSize(11)
                  .fontColor($r('app.color.agy_on_primary'))
                  .iconColor($r('app.color.agy_on_primary'))
                  .backgroundColor($r('app.color.agy_primary'))
                  .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                  .height(30)
                  .onClick((_event: ClickEvent, result: PasteButtonOnClickResult) => {
                    if (result === PasteButtonOnClickResult.SUCCESS) {
                      this.importFromClipboard();
                    } else {
                      this.statusBanner = '未获剪贴板授权，请点击「粘贴」按钮重试';
                    }
                  })
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 12, bottom: 12 })

              HairlineDivider()

              Row({ space: 10 }) {
                TextInput({
                  placeholder: '粘贴 Clash / 通用订阅地址',
                  text: this.subscriptionURL
                })
                  .type(InputType.URL)
                  .fontSize(13.5)
                  .fontColor($r('app.color.agy_primary'))
                  .placeholderColor($r('app.color.agy_text_tertiary'))
                  .backgroundColor(Color.Transparent)
                  .padding(0)
                  .layoutWeight(1)
                  .onChange((val: string) => {
                    this.subscriptionURL = val;
                  })

                if (this.isFetchingSubscription) {
                  Stack() {
                    LoadingProgress().width(18).height(18)
                  }
                  .width(64)
                  .height(28)
                } else {
                  Button('拉取节点')
                    .fontSize(12.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.agy_on_primary'))
                    .backgroundColor($r('app.color.agy_primary'))
                    .height(28)
                    .padding({ left: 13, right: 13 })
                    .borderRadius(999)
                    .enabled(this.subscriptionURL.trim().length > 0 && !this.isFetchingSubscription)
                    .onClick(() => {
                      this.fetchSubscriptionNodes().catch(() => {});
                    })
                }
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 11, bottom: 11 })

              if (this.fetchedNodes.length > 0) {
                HairlineDivider()
                Scroll() {
                  Column() {
                    ForEach(this.fetchedNodes, (node: ProxyConfig, idx: number) => {
                      this.NodeRow(node)
                      if (idx < this.fetchedNodes.length - 1) {
                        HairlineDivider()
                      }
                    }, (node: ProxyConfig, idx: number) => `${idx}_${proxyNodeKey(node)}`)
                  }
                }
                .constraintSize({ maxHeight: 180 })
                .width('100%')
              }
            }
            .width('100%')
            .backgroundColor($r('app.color.agy_fill_faint'))
            .borderRadius(16)
            .border({ width: 0.5, color: $r('app.color.agy_hairline') })
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')

          // 3. 通道参数明细
          Column({ space: 8 }) {
            Text('通道参数明细')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.agy_text_secondary'))
              .padding({ left: 4 })

            Column() {
              Row({ space: 12 }) {
                Text('出口模式')
                  .fontSize(14)
                  .fontColor($r('app.color.agy_text_secondary'))
                Blank().layoutWeight(1)
                Stack() {
                  this.MenuPillLabel(protocolDisplayName(this.editingConfig.protocolType))
                }
                .bindMenu(this.ProtocolMenuBuilder())
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 11, bottom: 11 })

              if (this.editingConfig.protocolType !== ProxyProtocolType.Direct) {
                if (ProxyURLParser.isLikelyHongKongNode(this.editingConfig.name)) {
                  HairlineDivider()
                  Row({ space: 8 }) {
                    Row()
                      .width(6)
                      .height(6)
                      .borderRadius(999)
                      .backgroundColor($r('app.color.agy_orange'))
                      .margin({ top: 5 })
                    Text('香港节点通常无法访问 Gemini 服务，建议优先选择美国、日本或新加坡节点。')
                      .fontSize(12)
                      .fontColor($r('app.color.agy_orange'))
                      .lineHeight(17)
                      .layoutWeight(1)
                  }
                  .alignItems(VerticalAlign.Top)
                  .width('100%')
                  .padding({ left: 14, right: 14, top: 10, bottom: 10 })
                }

                HairlineDivider()
                Row({ space: 12 }) {
                  Text('节点备注')
                    .fontSize(14)
                    .fontColor($r('app.color.agy_text_secondary'))
                  TextInput({ placeholder: '节点显示名称', text: this.editingConfig.name })
                    .fontSize(14)
                    .fontColor($r('app.color.agy_primary'))
                    .placeholderColor($r('app.color.agy_text_tertiary'))
                    .textAlign(TextAlign.End)
                    .backgroundColor(Color.Transparent)
                    .padding(0)
                    .layoutWeight(1)
                    .onChange((val: string) => {
                      this.updateEditingConfig((cfg: ProxyConfig) => {
                        cfg.name = val;
                      });
                    })
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 11, bottom: 11 })

                HairlineDivider()
                Row({ space: 12 }) {
                  Text('主机地址')
                    .fontSize(14)
                    .fontColor($r('app.color.agy_text_secondary'))
                  TextInput({ placeholder: '域名或 IP', text: this.editingConfig.host })
                    .type(InputType.URL)
                    .fontSize(14)
                    .fontColor($r('app.color.agy_primary'))
                    .placeholderColor($r('app.color.agy_text_tertiary'))
                    .textAlign(TextAlign.End)
                    .backgroundColor(Color.Transparent)
                    .padding(0)
                    .layoutWeight(1)
                    .onChange((val: string) => {
                      this.updateEditingConfig((cfg: ProxyConfig) => {
                        cfg.host = val;
                      });
                    })
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 11, bottom: 11 })

                HairlineDivider()
                Row({ space: 12 }) {
                  Text('端口')
                    .fontSize(14)
                    .fontColor($r('app.color.agy_text_secondary'))
                  TextInput({
                    placeholder: '443',
                    text: this.editingConfig.port > 0 ? this.editingConfig.port.toString() : ''
                  })
                    .type(InputType.Number)
                    .fontSize(14)
                    .fontFeature('"tnum" 1')
                    .fontColor($r('app.color.agy_primary'))
                    .placeholderColor($r('app.color.agy_text_tertiary'))
                    .textAlign(TextAlign.End)
                    .backgroundColor(Color.Transparent)
                    .padding(0)
                    .layoutWeight(1)
                    .onChange((val: string) => {
                      const num = Number.parseInt(val.trim(), 10);
                      if (!Number.isNaN(num) && num >= 1 && num <= 65535) {
                        this.updateEditingConfig((cfg: ProxyConfig) => {
                          cfg.port = num;
                        });
                      }
                    })
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 11, bottom: 11 })

                if (this.editingConfig.protocolType === ProxyProtocolType.Shadowsocks) {
                  HairlineDivider()
                  Row({ space: 12 }) {
                    Text('加密算法')
                      .fontSize(14)
                      .fontColor($r('app.color.agy_text_secondary'))
                    Blank().layoutWeight(1)
                    Stack() {
                      this.MenuPillLabel(this.editingConfig.ssCipher)
                    }
                    .bindMenu(this.CipherMenuBuilder())
                  }
                  .width('100%')
                  .padding({ left: 14, right: 14, top: 11, bottom: 11 })
                }

                if (this.editingConfig.protocolType === ProxyProtocolType.HttpsConnect ||
                  this.editingConfig.protocolType === ProxyProtocolType.Socks5) {
                  HairlineDivider()
                  Row({ space: 12 }) {
                    Text('用户名')
                      .fontSize(14)
                      .fontColor($r('app.color.agy_text_secondary'))
                    TextInput({ placeholder: '可选', text: this.editingConfig.username })
                      .fontSize(14)
                      .fontColor($r('app.color.agy_primary'))
                      .placeholderColor($r('app.color.agy_text_tertiary'))
                      .textAlign(TextAlign.End)
                      .backgroundColor(Color.Transparent)
                      .padding(0)
                      .layoutWeight(1)
                      .onChange((val: string) => {
                        this.updateEditingConfig((cfg: ProxyConfig) => {
                          cfg.username = val;
                        });
                      })
                  }
                  .width('100%')
                  .padding({ left: 14, right: 14, top: 11, bottom: 11 })
                }

                HairlineDivider()
                Row({ space: 12 }) {
                  Text(
                    this.editingConfig.protocolType === ProxyProtocolType.VLESS ||
                    this.editingConfig.protocolType === ProxyProtocolType.VMess
                      ? 'UUID'
                      : '密钥'
                  )
                    .fontSize(14)
                    .fontColor($r('app.color.agy_text_secondary'))
                  TextInput({ placeholder: '必填', text: this.editingConfig.credential })
                    .type(InputType.Password)
                    .fontSize(14)
                    .fontColor($r('app.color.agy_primary'))
                    .placeholderColor($r('app.color.agy_text_tertiary'))
                    .textAlign(TextAlign.End)
                    .backgroundColor(Color.Transparent)
                    .padding(0)
                    .layoutWeight(1)
                    .onChange((val: string) => {
                      this.updateEditingConfig((cfg: ProxyConfig) => {
                        cfg.credential = val;
                      });
                    })
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 11, bottom: 11 })

                if (this.needsSNIField()) {
                  HairlineDivider()
                  Row({ space: 12 }) {
                    Text('SNI / 伪装域名')
                      .fontSize(14)
                      .fontColor($r('app.color.agy_text_secondary'))
                    TextInput({ placeholder: '默认同主机地址', text: this.editingConfig.sni })
                      .type(InputType.URL)
                      .fontSize(14)
                      .fontColor($r('app.color.agy_primary'))
                      .placeholderColor($r('app.color.agy_text_tertiary'))
                      .textAlign(TextAlign.End)
                      .backgroundColor(Color.Transparent)
                      .padding(0)
                      .layoutWeight(1)
                      .onChange((val: string) => {
                        this.updateEditingConfig((cfg: ProxyConfig) => {
                          cfg.sni = val;
                        });
                      })
                  }
                  .width('100%')
                  .padding({ left: 14, right: 14, top: 11, bottom: 11 })

                  if (this.isRealityVLESS()) {
                    HairlineDivider()
                    Row({ space: 12 }) {
                      Text('Reality 公钥')
                        .fontSize(14)
                        .fontColor($r('app.color.agy_text_secondary'))
                      TextInput({ placeholder: 'pbk', text: this.editingConfig.realityPublicKey })
                        .fontSize(14)
                        .fontColor($r('app.color.agy_primary'))
                        .placeholderColor($r('app.color.agy_text_tertiary'))
                        .textAlign(TextAlign.End)
                        .backgroundColor(Color.Transparent)
                        .padding(0)
                        .layoutWeight(1)
                        .onChange((val: string) => {
                          this.updateEditingConfig((cfg: ProxyConfig) => {
                            cfg.realityPublicKey = val;
                          });
                        })
                    }
                    .width('100%')
                    .padding({ left: 14, right: 14, top: 11, bottom: 11 })

                    HairlineDivider()
                    Row({ space: 12 }) {
                      Text('Short ID')
                        .fontSize(14)
                        .fontColor($r('app.color.agy_text_secondary'))
                      TextInput({ placeholder: 'sid', text: this.editingConfig.realityShortId })
                        .fontSize(14)
                        .fontColor($r('app.color.agy_primary'))
                        .placeholderColor($r('app.color.agy_text_tertiary'))
                        .textAlign(TextAlign.End)
                        .backgroundColor(Color.Transparent)
                        .padding(0)
                        .layoutWeight(1)
                        .onChange((val: string) => {
                          this.updateEditingConfig((cfg: ProxyConfig) => {
                            cfg.realityShortId = val;
                          });
                        })
                    }
                    .width('100%')
                    .padding({ left: 14, right: 14, top: 11, bottom: 11 })
                  } else {
                    HairlineDivider()
                    Row({ space: 12 }) {
                      Text('跳过证书校验')
                        .fontSize(14)
                        .fontColor($r('app.color.agy_text_secondary'))
                      Blank().layoutWeight(1)
                      Toggle({ type: ToggleType.Switch, isOn: this.editingConfig.allowInsecureTLS })
                        .selectedColor($r('app.color.agy_primary'))
                        .onChange((isOn: boolean) => {
                          this.updateEditingConfig((cfg: ProxyConfig) => {
                            cfg.allowInsecureTLS = isOn;
                          });
                        })
                    }
                    .width('100%')
                    .padding({ left: 14, right: 14, top: 9, bottom: 9 })
                  }
                }
              }
            }
            .width('100%')
            .backgroundColor($r('app.color.agy_fill_faint'))
            .borderRadius(16)
            .border({ width: 0.5, color: $r('app.color.agy_hairline') })
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')

          // 4. 自动捕获的远程设备记忆库
          Column({ space: 8 }) {
            Row() {
              Text('已记忆的远程设备')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.agy_text_secondary'))
                .padding({ left: 4 })
              Blank().layoutWeight(1)
              Text('回设备大厅')
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.agy_text_secondary'))
                .onClick(() => {
                  this.editingURL = AppConstants.OFFICIAL_PORTAL_URL;
                  this.statusBanner = '已选定设备总览大厅，点右上角「保存」即刻前往';
                })
            }
            .width('100%')

            Column() {
              if (this.state.rememberedDevices.length === 0) {
                Row({ space: 8 }) {
                  Text('—')
                    .fontSize(13)
                    .fontFamily('monospace')
                    .fontColor($r('app.color.agy_text_tertiary'))
                  Text('尚未捕获远程设备 · 登录并点进任意在线电脑后将自动记录')
                    .fontSize(12.5)
                    .fontColor($r('app.color.agy_text_secondary'))
                    .layoutWeight(1)
                }
                .alignItems(VerticalAlign.Top)
                .width('100%')
                .padding({ left: 14, right: 14, top: 14, bottom: 14 })
              } else {
                ForEach(this.state.rememberedDevices, (device: RememberedDevice, idx: number) => {
                  Row({ space: 10 }) {
                    Row({ space: 10 }) {
                      Row()
                        .width(7)
                        .height(7)
                        .borderRadius(999)
                        .backgroundColor(
                          AppState.extractDeviceSlug(this.editingURL) === device.deviceSlug
                            ? $r('app.color.agy_primary')
                            : $r('app.color.agy_hairline')
                        )

                      Column({ space: 2 }) {
                        Text(device.displayName)
                          .fontSize(13.5)
                          .fontWeight(
                            AppState.extractDeviceSlug(this.editingURL) === device.deviceSlug
                              ? FontWeight.Medium
                              : FontWeight.Normal
                          )
                          .fontColor($r('app.color.agy_primary'))
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        Text(deviceSubtitleText(device))
                          .fontSize(11.5)
                          .fontColor($r('app.color.agy_text_tertiary'))
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)
                    }
                    .layoutWeight(1)
                    .onClick(() => {
                      this.editingURL = device.lastURLString;
                    })

                    Stack() {
                      SymbolGlyph($r('sys.symbol.xmark'))
                        .fontSize(10)
                        .fontWeight(FontWeight.Bold)
                        .fontColor([$r('app.color.agy_text_tertiary')])
                    }
                    .width(26)
                    .height(26)
                    .borderRadius(13)
                    .backgroundColor($r('app.color.agy_fill_weak'))
                    .onClick(() => {
                      const wasSelected = AppState.extractDeviceSlug(this.editingURL) === device.deviceSlug;
                      this.state.removeDevice(device.deviceSlug);
                      if (wasSelected) {
                        this.editingURL = AppConstants.OFFICIAL_PORTAL_URL;
                      }
                    })
                  }
                  .width('100%')
                  .padding({ left: 14, right: 14, top: 11, bottom: 11 })

                  if (idx < this.state.rememberedDevices.length - 1) {
                    HairlineDivider()
                  }
                }, (device: RememberedDevice) => device.deviceSlug)
              }
            }
            .width('100%')
            .backgroundColor($r('app.color.agy_fill_faint'))
            .borderRadius(16)
            .border({ width: 0.5, color: $r('app.color.agy_hairline') })
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')

          // 5. 交互习惯与新手引导
          Column({ space: 8 }) {
            Text('交互偏好与帮助')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.agy_text_secondary'))
              .padding({ left: 4 })

            Column() {
              Row({ space: 12 }) {
                Text('启用原生底部悬浮输入岛')
                  .fontSize(14)
                  .fontColor($r('app.color.agy_text_secondary'))
                Blank().layoutWeight(1)
                Toggle({ type: ToggleType.Switch, isOn: this.state.useNativeInputBar })
                  .selectedColor($r('app.color.agy_primary'))
                  .onChange((isOn: boolean) => {
                    this.state.setUseNativeInputBar(isOn);
                  })
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 9, bottom: 9 })

              HairlineDivider()

              Row({ space: 12 }) {
                Text('松开语音后直接发送')
                  .fontSize(14)
                  .fontColor($r('app.color.agy_text_secondary'))
                Blank().layoutWeight(1)
                Toggle({ type: ToggleType.Switch, isOn: this.state.autoSendOnVoiceRelease })
                  .selectedColor($r('app.color.agy_primary'))
                  .onChange((isOn: boolean) => {
                    this.state.setAutoSendOnVoiceRelease(isOn);
                  })
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 9, bottom: 9 })

              HairlineDivider()

              Column({ space: 8 }) {
                Text('外观模式（应用与网页同步）')
                  .fontSize(13.5)
                  .fontColor($r('app.color.agy_text_secondary'))

                Row({ space: 4 }) {
                  ForEach(ALL_COLOR_SCHEMES, (scheme: AppColorScheme) => {
                    Text(scheme)
                      .fontSize(12.5)
                      .fontWeight(this.state.appColorScheme === scheme ? FontWeight.Medium : FontWeight.Normal)
                      .fontColor(
                        this.state.appColorScheme === scheme
                          ? $r('app.color.agy_on_primary')
                          : $r('app.color.agy_text_secondary')
                      )
                      .textAlign(TextAlign.Center)
                      .layoutWeight(1)
                      .height(30)
                      .borderRadius(9)
                      .backgroundColor(
                        this.state.appColorScheme === scheme
                          ? $r('app.color.agy_primary')
                          : Color.Transparent
                      )
                      .onClick(() => {
                        this.state.setAppColorScheme(scheme);
                      })
                  }, (scheme: AppColorScheme) => scheme)
                }
                .width('100%')
                .padding(3)
                .backgroundColor($r('app.color.agy_fill_weak'))
                .borderRadius(11)
              }
              .alignItems(HorizontalAlign.Start)
              .width('100%')
              .padding({ left: 14, right: 14, top: 11, bottom: 11 })

              HairlineDivider()

              Row() {
                Text('重新查看首次使用指引')
                  .fontSize(14)
                  .fontColor($r('app.color.agy_primary'))
                Blank().layoutWeight(1)
                SymbolGlyph($r('sys.symbol.chevron_right'))
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor([$r('app.color.agy_text_tertiary')])
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 13, bottom: 13 })
              .onClick(() => {
                this.onDismiss();
                setTimeout(() => {
                  this.onReopenOnboarding();
                }, 250);
              })
            }
            .width('100%')
            .backgroundColor($r('app.color.agy_fill_faint'))
            .borderRadius(16)
            .border({ width: 0.5, color: $r('app.color.agy_hairline') })
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 16, bottom: 24 })
      }
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.agy_background'))
  }
}
