import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// 首次启动使用指引面板（严格适配 iPhone 窄屏宽度与顶部大圆角，无横向溢出）
struct OnboardingSheetView: View {
    @Bindable var appState: AppState
    let coordinator: WebCoordinator
    @Environment(\.dismiss) private var dismiss

    @State private var selectedConfig: ProxyConfig
    @State private var subscriptionURL: String
    @State private var fetchedNodes: [ProxyConfig] = []
    @State private var isFetching: Bool = false
    @State private var feedbackText: String?

    init(appState: AppState, coordinator: WebCoordinator) {
        self.appState = appState
        self.coordinator = coordinator
        _selectedConfig = State(initialValue: appState.proxyConfig)
        _subscriptionURL = State(initialValue: appState.subscriptionURL)
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    // 顶部标题区
                    VStack(alignment: .leading, spacing: 8) {
                        Text("首次使用指引")
                            .font(.system(size: 11, weight: .semibold))
                            .tracking(1.2)
                            .foregroundStyle(.secondary)

                        Text("欢迎使用 AGY 远程")
                            .font(.system(size: 22, weight: .semibold))

                        Text("无需开启手机全局 VPN，应用内独立连接并实时接管桌面端 Antigravity 会话。")
                            .font(.system(size: 13.5))
                            .foregroundStyle(.secondary)
                            .lineSpacing(3)
                    }
                    #if os(macOS)
                    .padding(.top, 4)
                    #else
                    .padding(.top, 14)
                    #endif

                    // 步骤 01
                    stepBlock(
                        number: "01",
                        title: "配置应用内代理通道（可选）",
                        subtitle: "若当前网络无法直连 Google，可粘贴机场订阅或剪贴板节点链接，仅作用于本应用。"
                    ) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                TextField("粘贴 Clash / 通用订阅链接", text: $subscriptionURL)
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 13))
                                    #if !os(macOS)
                                    .keyboardType(.URL)
                                    .textInputAutocapitalization(.never)
                                    #endif
                                    .autocorrectionDisabled()
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 8)
                                    .background(.primary.opacity(0.05), in: .rect(cornerRadius: 10))

                                Button {
                                    Task { await fetchNodes() }
                                } label: {
                                    if isFetching {
                                        AgentLoadingIndicator(size: 14, color: AgyTheme.primaryText)
                                            .frame(width: 58, height: 32)
                                    } else {
                                        Text("拉取")
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .foregroundStyle(Color(light: .white, dark: .black))
                                            .padding(.horizontal, 13)
                                            .padding(.vertical, 7.5)
                                            .background(Color.primary, in: .capsule)
                                    }
                                }
                                .buttonStyle(SubtleScaleButtonStyle())
                                .fixedSize()
                                .disabled(subscriptionURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isFetching)
                            }

                            HStack(spacing: 8) {
                                Button {
                                    importClipboardNode()
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "doc.on.clipboard")
                                            .font(.system(size: 11))
                                        Text("粘贴单条节点")
                                            .font(.system(size: 12, weight: .medium))
                                    }
                                    .foregroundStyle(.primary)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 6)
                                    .background(.primary.opacity(0.06), in: .capsule)
                                }
                                .buttonStyle(SubtleScaleButtonStyle())
                                .fixedSize()

                                Spacer(minLength: 4)

                                Menu {
                                    if fetchedNodes.isEmpty {
                                        Text(selectedConfig.summaryText)
                                    } else {
                                        ForEach(fetchedNodes, id: \.self) { node in
                                            let msText = appState.nodeLatencies[node].map { " (\($0)ms)" } ?? ""
                                            Button {
                                                selectedConfig = node
                                            } label: {
                                                if selectedConfig == node {
                                                    Label("\(node.name)\(msText)", systemImage: "checkmark")
                                                } else {
                                                    Text("\(node.name)\(msText)")
                                                }
                                            }
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        Text(selectedConfig.protocolType == .direct ? "当前：系统直连" : selectedConfig.name)
                                            .font(.system(size: 12, weight: .medium))
                                            .lineLimit(1)
                                        if !fetchedNodes.isEmpty {
                                            Image(systemName: "chevron.up.chevron.down")
                                                .font(.system(size: 9, weight: .bold))
                                        }
                                    }
                                    .foregroundStyle(.secondary)
                                }
                            }

                            if let feedbackText {
                                Text(feedbackText)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(12)
                        .background(.primary.opacity(0.045), in: .rect(cornerRadius: 14))
                        .overlay {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(.primary.opacity(0.08), lineWidth: 0.5)
                        }
                        .padding(.top, 4)
                    }

                    // 步骤 02
                    stepBlock(
                        number: "02",
                        title: "登录账号并连接原生极速工作台",
                        subtitle: "首次完成 Google 登录即可长期保持会话。原生工作台直连电脑端 Antigravity 协议流，实时同步任务进度、文件与远端设置，也可随时在顶栏或「我的」中切回网页工作台。"
                    ) { EmptyView() }

                    // 步骤 03
                    stepBlock(
                        number: "03",
                        title: "三模式语音输入与长按填词",
                        subtitle: "支持端侧离线识别、系统实时识别与高保真 WAV 语音直发三种引擎，按住说话松手发送、上滑取消；在键盘模式下长按输入框同样可直接语音转写填词。"
                    ) { EmptyView() }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 16)
            }

            // 底部固定主操作栏
            HStack(spacing: 12) {
                if selectedConfig.protocolType != .direct {
                    Button {
                        selectedConfig = ProxyConfig()
                        completeOnboarding()
                    } label: {
                        Text("先用直连")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(SubtleScaleButtonStyle())
                }

                Spacer()

                Button {
                    completeOnboarding()
                } label: {
                    HStack(spacing: 6) {
                        Text("进入远程工作台")
                            .font(.system(size: 14, weight: .semibold))
                        Image(systemName: "arrow.right")
                            .font(.system(size: 12, weight: .bold))
                    }
                    .foregroundStyle(Color(light: .white, dark: .black))
                    .padding(.horizontal, 20)
                    .padding(.vertical, 11)
                    .background(Color.primary, in: .capsule)
                }
                .buttonStyle(SubtleScaleButtonStyle())
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(.primary.opacity(0.08))
                    .frame(height: 0.5)
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 500, minHeight: 540, idealHeight: 600)
        #else
        .presentationDragIndicator(.visible)
        #endif
        .background(.background)
    }

    private func stepBlock<Content: View>(
        number: String,
        title: String,
        subtitle: String,
        @ViewBuilder extra: () -> Content
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(number)
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 26, height: 26)
                .background(.primary.opacity(0.06), in: .circle)

            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))

                Text(subtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .lineSpacing(2.5)
                    .fixedSize(horizontal: false, vertical: true)

                extra()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func importClipboardNode() {
        #if canImport(UIKit)
        let raw = UIPasteboard.general.string
        #elseif canImport(AppKit)
        let raw = NSPasteboard.general.string(forType: .string)
        #else
        let raw: String? = nil
        #endif

        guard let raw, !raw.isEmpty else {
            feedbackText = "剪贴板为空，请先复制节点链接"
            return
        }
        let list = ProxyURLParser.parseMultipleNodes(from: raw)
        if let first = list.first {
            fetchedNodes = list
            selectedConfig = first
            feedbackText = "已识别节点：\(first.name)"
        } else if let single = try? ProxyURLParser.parseSingleURI(raw) {
            selectedConfig = single
            feedbackText = "已识别节点：\(single.name)"
        } else {
            feedbackText = "未识别到支持的节点格式"
        }
    }

    private func fetchNodes() async {
        let trimmed = subscriptionURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed) else {
            feedbackText = "订阅地址格式有误"
            return
        }
        appState.subscriptionURL = trimmed
        isFetching = true
        defer { isFetching = false }

        do {
            var req = URLRequest(url: url, timeoutInterval: 12)
            req.setValue(AppConstants.subscriptionUserAgent, forHTTPHeaderField: "User-Agent")
            let (data, _) = try await URLSession.shared.data(for: req)
            guard let text = String(data: data, encoding: .utf8) else {
                feedbackText = "订阅内容无法解析"
                return
            }
            let nodes = ProxyURLParser.parseMultipleNodes(from: text)
            if nodes.isEmpty {
                feedbackText = "未在订阅中找到兼容节点"
            } else {
                fetchedNodes = nodes
                appState.cachedNodes = nodes
                selectedConfig = nodes[0]
                feedbackText = "已解析 \(nodes.count) 个节点，正在并发测速优选最快节点..."
                let map = await coordinator.pingNodesPool(nodes)
                appState.nodeLatencies = map
                appState.hasCompletedLatencyTest = true
                let ranked = LocalProxyServer.rankNodesByLatency(nodes, latencies: map)
                fetchedNodes = ranked
                appState.cachedNodes = ranked
                if let best = ranked.first, let bestMs = map[best] {
                    selectedConfig = best
                    feedbackText = "已自动优选最低延迟节点：\(best.name) (\(bestMs)ms)"
                } else {
                    feedbackText = "已获取 \(nodes.count) 个节点，默认选中：\(nodes[0].name)"
                }
            }
        } catch {
            feedbackText = "拉取失败：\(error.localizedDescription)"
        }
    }

    private func completeOnboarding() {
        let subTrimmed = subscriptionURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if subTrimmed != appState.subscriptionURL {
            appState.subscriptionURL = subTrimmed
        }
        appState.proxyConfig = selectedConfig
        appState.hasCompletedOnboarding = true
        appState.showOnboardingSheet = false
        dismiss()
        Task {
            await coordinator.applyProxyAndLoad(config: selectedConfig, urlString: appState.activeURLString)
        }
    }
}
