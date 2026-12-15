import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// 自适应双端控制台设置面板（iOS 100% 贴合窄屏圆角无裁切，自定义无折行胶囊选择器）
struct SettingsSheetView: View {
    @Bindable var appState: AppState
    let coordinator: WebCoordinator
    @Environment(\.dismiss) private var dismiss

    @State private var editingConfig: ProxyConfig
    @State private var editingURL: String
    @State private var subscriptionURL: String
    @State private var fetchedNodes: [ProxyConfig]
    @State private var isFetchingSubscription: Bool = false
    @State private var isTestingSpeed: Bool = false
    @State private var statusBanner: String?

    init(appState: AppState, coordinator: WebCoordinator) {
        self.appState = appState
        self.coordinator = coordinator
        _editingConfig = State(initialValue: appState.proxyConfig)
        _editingURL = State(initialValue: appState.activeURLString)
        _subscriptionURL = State(initialValue: appState.subscriptionURL)
        _fetchedNodes = State(initialValue: appState.cachedNodes)
    }

    var body: some View {
        VStack(spacing: 0) {
            // 顶部导航头（避让 iOS Sheet 顶部大圆角弧度，紧凑不超宽）
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("连接与设备")
                        .font(.system(size: 17, weight: .semibold))
                        .lineLimit(1)
                    Text("应用级独立出口 · 自动记忆主机")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 8) {
                    Button {
                        dismiss()
                    } label: {
                        Text("取消")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 7)
                            .background(.primary.opacity(0.07), in: .capsule)
                    }
                    .buttonStyle(SubtleScaleButtonStyle())

                    Button {
                        applyChangesAndClose()
                    } label: {
                        Text("保存")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(Color(light: .white, dark: .black))
                            .padding(.horizontal, 15)
                            .padding(.vertical, 7)
                            .background(Color.primary, in: .capsule)
                    }
                    .buttonStyle(SubtleScaleButtonStyle())
                }
                .fixedSize()
            }
            .padding(.horizontal, 18)
            #if os(macOS)
            .padding(.vertical, 14)
            #else
            .padding(.top, 22)
            .padding(.bottom, 14)
            #endif
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(.primary.opacity(0.08))
                    .frame(height: 0.5)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // MARK: 1. 顶部实时链路遥测头卡
                    telemetryHeader

                    if let statusBanner {
                        HStack(alignment: .top, spacing: 8) {
                            Circle()
                                .fill(Color.primary)
                                .frame(width: 5, height: 5)
                                .padding(.top, 6)
                            Text(statusBanner)
                                .font(.system(size: 12.5))
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.primary.opacity(0.06), in: .rect(cornerRadius: 12))
                    }

                    // MARK: 2. 机场订阅与剪贴板导入
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            sectionHeader("快速导入第三方机场")
                            Spacer()
                            if !fetchedNodes.isEmpty {
                                Button {
                                    Task { await runAutoSpeedTestAndSelectBest(on: fetchedNodes) }
                                } label: {
                                    HStack(spacing: 4) {
                                        if isTestingSpeed {
                                            AgentLoadingIndicator(size: 12, color: AgyTheme.secondaryText)
                                        } else {
                                            Image(systemName: "bolt.horizontal.circle")
                                                .font(.system(size: 11))
                                        }
                                        Text(isTestingSpeed ? "正在测速优选..." : "重新测速优选")
                                            .font(.system(size: 11.5, weight: .medium))
                                    }
                                    .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .disabled(isTestingSpeed || isFetchingSubscription)
                            }
                        }

                        VStack(spacing: 0) {
                            Button {
                                importFromClipboard()
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "doc.on.clipboard")
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(.primary)
                                        .frame(width: 28, height: 28)
                                        .background(.primary.opacity(0.06), in: .rect(cornerRadius: 8))

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("从剪贴板导入节点链接")
                                            .font(.system(size: 14, weight: .medium))
                                            .foregroundStyle(.primary)
                                        Text("支持 VLESS Reality · VMess · Trojan · SS")
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(.tertiary)
                                            .lineLimit(1)
                                    }

                                    Spacer(minLength: 4)

                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)

                            hairlineDivider

                            HStack(spacing: 10) {
                                cleanURLField("粘贴 Clash / 通用订阅地址", text: $subscriptionURL)
                                    .font(.system(size: 13.5))
                                    .frame(maxWidth: .infinity)

                                Button {
                                    Task { await fetchSubscriptionNodes() }
                                } label: {
                                    if isFetchingSubscription {
                                        AgentLoadingIndicator(size: 14, color: AgyTheme.primaryText)
                                            .frame(width: 64, height: 28)
                                    } else {
                                        Text("拉取节点")
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .foregroundStyle(Color(light: .white, dark: .black))
                                            .padding(.horizontal, 13)
                                            .padding(.vertical, 6.5)
                                            .background(Color.primary, in: .capsule)
                                    }
                                }
                                .buttonStyle(SubtleScaleButtonStyle())
                                .fixedSize()
                                .disabled(subscriptionURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isFetchingSubscription)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)

                            if !fetchedNodes.isEmpty {
                                hairlineDivider
                                ScrollView {
                                    VStack(spacing: 0) {
                                        ForEach(fetchedNodes, id: \.self) { node in
                                            nodeRow(node)
                                            if node != fetchedNodes.last {
                                                hairlineDivider
                                            }
                                        }
                                    }
                                }
                                .frame(maxHeight: 180)
                            }
                        }
                        .surfaceGroup()
                    }

                    // MARK: 3. 通道协议与参数微调（自定义胶囊 Menu 替代丑陋折行蓝字 Picker）
                    VStack(alignment: .leading, spacing: 8) {
                        sectionHeader("通道参数明细")

                        VStack(spacing: 0) {
                            settingRow("出口模式") {
                                Menu {
                                    ForEach(ProxyProtocolType.allCases) { type in
                                        Button {
                                            editingConfig.protocolType = type
                                        } label: {
                                            if editingConfig.protocolType == type {
                                                Label(type.rawValue, systemImage: "checkmark")
                                            } else {
                                                Text(type.rawValue)
                                            }
                                        }
                                    }
                                } label: {
                                    menuPillLabel(editingConfig.protocolType.rawValue)
                                }
                            }

                            if editingConfig.protocolType != .direct {
                                if ProxyURLParser.isLikelyHongKongNode(editingConfig.name) {
                                    hairlineDivider
                                    HStack(alignment: .top, spacing: 8) {
                                        Circle()
                                            .fill(.orange)
                                            .frame(width: 6, height: 6)
                                            .padding(.top, 5)
                                        Text("香港节点通常无法访问 Gemini 服务，建议优先选择美国、日本或新加坡节点。")
                                            .font(.system(size: 12))
                                            .foregroundStyle(.orange)
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }

                                hairlineDivider
                                settingRow("节点备注") {
                                    TextField("节点显示名称", text: $editingConfig.name)
                                        .textFieldStyle(.plain)
                                        .multilineTextAlignment(.trailing)
                                }

                                hairlineDivider
                                settingRow("主机地址") {
                                    cleanURLField("域名或 IP", text: $editingConfig.host)
                                        .multilineTextAlignment(.trailing)
                                }

                                hairlineDivider
                                settingRow("端口") {
                                    TextField("443", value: $editingConfig.port, format: .number.grouping(.never))
                                        .textFieldStyle(.plain)
                                        .monospacedDigit()
                                        #if !os(macOS)
                                        .keyboardType(.numberPad)
                                        #endif
                                        .multilineTextAlignment(.trailing)
                                }

                                if editingConfig.protocolType == .shadowsocks {
                                    hairlineDivider
                                    settingRow("加密算法") {
                                        Menu {
                                            ForEach(ShadowsocksCipher.allCases) { cipher in
                                                Button {
                                                    editingConfig.ssCipher = cipher
                                                } label: {
                                                    if editingConfig.ssCipher == cipher {
                                                        Label(cipher.rawValue, systemImage: "checkmark")
                                                    } else {
                                                        Text(cipher.rawValue)
                                                    }
                                                }
                                            }
                                        } label: {
                                            menuPillLabel(editingConfig.ssCipher.rawValue)
                                        }
                                    }
                                }

                                if editingConfig.protocolType == .httpsConnect || editingConfig.protocolType == .socks5 {
                                    hairlineDivider
                                    settingRow("用户名") {
                                        cleanPlainField("可选", text: $editingConfig.username)
                                            .multilineTextAlignment(.trailing)
                                    }
                                }

                                hairlineDivider
                                settingRow(editingConfig.protocolType == .vless || editingConfig.protocolType == .vmess ? "UUID" : "密钥") {
                                    SecureField("必填", text: $editingConfig.credential)
                                        .textFieldStyle(.plain)
                                        #if !os(macOS)
                                        .textInputAutocapitalization(.never)
                                        #endif
                                        .autocorrectionDisabled()
                                        .multilineTextAlignment(.trailing)
                                }

                                if editingConfig.protocolType == .trojan || editingConfig.protocolType == .vless || editingConfig.protocolType == .vmess || editingConfig.protocolType == .httpsConnect {
                                    hairlineDivider
                                    settingRow("SNI / 伪装域名") {
                                        cleanURLField("默认同主机地址", text: $editingConfig.sni)
                                            .multilineTextAlignment(.trailing)
                                    }

                                    if editingConfig.protocolType == .vless && (!editingConfig.realityPublicKey.isEmpty || editingConfig.security == "reality") {
                                        hairlineDivider
                                        settingRow("Reality 公钥") {
                                            cleanPlainField("pbk", text: $editingConfig.realityPublicKey)
                                                .multilineTextAlignment(.trailing)
                                        }

                                        hairlineDivider
                                        settingRow("Short ID") {
                                            cleanPlainField("sid", text: $editingConfig.realityShortId)
                                                .multilineTextAlignment(.trailing)
                                        }
                                    } else {
                                        hairlineDivider
                                        settingRow("跳过证书校验") {
                                            Toggle("", isOn: $editingConfig.allowInsecureTLS)
                                                .labelsHidden()
                                        }
                                    }
                                }
                            }
                        }
                        .surfaceGroup()
                    }

                    // MARK: 4. 自动捕获的远程设备记忆库
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            sectionHeader("已记忆的远程设备")
                            Spacer()
                            Button {
                                editingURL = RememberedDevice.officialPortalURL
                                statusBanner = "已选定设备总览大厅，点右上角「保存」即刻前往"
                            } label: {
                                Text("回设备大厅")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }

                        VStack(spacing: 0) {
                            if appState.rememberedDevices.isEmpty {
                                HStack(alignment: .top, spacing: 8) {
                                    Text("—")
                                        .font(.system(size: 13, design: .monospaced))
                                        .foregroundStyle(.tertiary)
                                    Text("尚未捕获远程设备 · 登录并点进任意在线电脑后将自动记录")
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 14)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                ForEach(appState.rememberedDevices) { device in
                                    let isSelected = AppState.extractDeviceSlug(from: editingURL) == device.deviceSlug
                                    HStack(spacing: 10) {
                                        Button {
                                            editingURL = device.lastURLString
                                        } label: {
                                            HStack(spacing: 10) {
                                                Circle()
                                                    .fill(isSelected ? Color.primary : Color.primary.opacity(0.16))
                                                    .frame(width: 7, height: 7)

                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text(device.displayName)
                                                        .font(.system(size: 13.5, weight: isSelected ? .semibold : .medium))
                                                        .foregroundStyle(.primary)
                                                        .lineLimit(1)
                                                    Text(device.subtitleText)
                                                        .font(.system(size: 11.5))
                                                        .foregroundStyle(.tertiary)
                                                        .lineLimit(1)
                                                }
                                                Spacer(minLength: 4)
                                            }
                                            .contentShape(.rect)
                                        }
                                        .buttonStyle(.plain)

                                        Button {
                                            appState.removeDevice(slug: device.deviceSlug)
                                            if isSelected {
                                                editingURL = RememberedDevice.officialPortalURL
                                            }
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.system(size: 10, weight: .bold))
                                                .foregroundStyle(.tertiary)
                                                .frame(width: 26, height: 26)
                                                .background(.primary.opacity(0.06), in: .circle)
                                        }
                                        .buttonStyle(SubtleScaleButtonStyle())
                                        .accessibilityLabel("移除该设备记忆")
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 11)

                                    if device.deviceSlug != appState.rememberedDevices.last?.deviceSlug {
                                        hairlineDivider
                                    }
                                }
                            }
                        }
                        .surfaceGroup()
                    }

                    // MARK: 5. 交互习惯与新手引导
                    VStack(alignment: .leading, spacing: 8) {
                        sectionHeader("交互偏好与帮助")

                        VStack(spacing: 0) {
                            settingRow("启用原生底部悬浮输入岛") {
                                Toggle("", isOn: $appState.useNativeInputBar)
                                    .labelsHidden()
                            }

                            hairlineDivider
                            settingRow("松开语音后直接发送") {
                                Toggle("", isOn: $appState.autoSendOnVoiceRelease)
                                    .labelsHidden()
                            }

                            hairlineDivider
                            VStack(alignment: .leading, spacing: 8) {
                                Text("外观模式（应用与网页同步）")
                                    .font(.system(size: 13.5))
                                    .foregroundStyle(.secondary)

                                Picker("外观模式", selection: $appState.appColorScheme) {
                                    ForEach(AppColorScheme.allCases) { scheme in
                                        Text(scheme.rawValue).tag(scheme)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .labelsHidden()
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)

                            hairlineDivider
                            Button {
                                dismiss()
                                Task { @MainActor in
                                    try? await Task.sleep(for: .milliseconds(250))
                                    appState.showOnboardingSheet = true
                                }
                            } label: {
                                HStack {
                                    Text("重新查看首次使用指引")
                                        .font(.system(size: 14))
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 13)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                        }
                        .surfaceGroup()
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 16)
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 500, minHeight: 560, idealHeight: 640)
        #else
        .presentationDragIndicator(.visible)
        #endif
        .background(.background)
    }

    // MARK: - 子模块构建

    private var telemetryHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(telemetryDotColor)
                        .frame(width: 6.5, height: 6.5)
                    Text("当前链路状态")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }

                Text(editingConfig.summaryText)
                    .font(.system(size: 14.5, weight: .semibold))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(latencyNumberString)
                    .font(.system(size: 26, weight: .light))
                    .monospacedDigit()
                if !latencyUnitString.isEmpty {
                    Text(latencyUnitString)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            .fixedSize()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .surfaceGroup()
    }

    private func menuPillLabel(_ title: String) -> some View {
        HStack(spacing: 5) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 5.5)
        .background(.primary.opacity(0.06), in: .capsule)
        .fixedSize()
    }

    private func nodeRow(_ node: ProxyConfig) -> some View {
        let isSelected = editingConfig == node
        let isHK = ProxyURLParser.isLikelyHongKongNode(node.name)
        let latencyMs = appState.nodeLatencies[node]

        return Button {
            editingConfig = node
        } label: {
            HStack(spacing: 10) {
                Circle()
                    .fill(isSelected ? Color.primary : Color.primary.opacity(0.16))
                    .frame(width: 7, height: 7)

                Text(node.name)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if let ms = latencyMs {
                    Text("\(ms)ms")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(ms < 260 ? Color.green : Color.orange)
                        .fixedSize()
                } else if appState.hasCompletedLatencyTest {
                    Text("超时")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.red.opacity(0.75))
                        .fixedSize()
                }

                if isHK {
                    Text("香港受限")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(Color.orange.opacity(0.14), in: .capsule)
                        .fixedSize()
                } else {
                    Text(node.protocolBadgeText)
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(.primary.opacity(0.07), in: .capsule)
                        .fixedSize()
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.leading, 4)
    }

    private func settingRow<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 8)
            content()
                .font(.system(size: 14))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private var hairlineDivider: some View {
        Rectangle()
            .fill(.primary.opacity(0.07))
            .frame(height: 0.5)
            .padding(.leading, 14)
    }

    private func cleanURLField(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .textFieldStyle(.plain)
            #if !os(macOS)
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
            #endif
            .autocorrectionDisabled()
    }

    private func cleanPlainField(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .textFieldStyle(.plain)
            #if !os(macOS)
            .textInputAutocapitalization(.never)
            #endif
            .autocorrectionDisabled()
    }

    private var latencyNumberString: String {
        switch appState.tunnelStatus {
        case .connected(let ms):
            return ms.map(String.init) ?? "OK"
        case .idle:
            return "—"
        case .connecting:
            return "..."
        case .failed:
            return "ERR"
        }
    }

    private var latencyUnitString: String {
        if case .connected(let ms) = appState.tunnelStatus, ms != nil {
            return "ms"
        }
        return ""
    }

    private var telemetryDotColor: Color {
        switch appState.tunnelStatus {
        case .connected: return .green
        case .idle: return .secondary
        case .connecting: return .orange
        case .failed: return .red
        }
    }

    // MARK: - 导入与保存操作

    private func importFromClipboard() {
        #if canImport(UIKit)
        let clipboardRaw = UIPasteboard.general.string
        #elseif canImport(AppKit)
        let clipboardRaw = NSPasteboard.general.string(forType: .string)
        #else
        let clipboardRaw: String? = nil
        #endif

        guard let raw = clipboardRaw, !raw.isEmpty else {
            statusBanner = "剪贴板为空，请先复制机场节点分享链接"
            return
        }
        let parsedList = ProxyURLParser.parseMultipleNodes(from: raw)
        if parsedList.count > 1 {
            fetchedNodes = parsedList
            appState.cachedNodes = parsedList
            editingConfig = parsedList[0]
            Task { await runAutoSpeedTestAndSelectBest(on: parsedList) }
        } else if let single = parsedList.first {
            editingConfig = single
            statusBanner = "已导入：\(single.summaryText)"
        } else {
            do {
                editingConfig = try ProxyURLParser.parseSingleURI(raw)
                statusBanner = "已导入：\(editingConfig.summaryText)"
            } catch {
                statusBanner = error.localizedDescription
            }
        }
    }

    private func fetchSubscriptionNodes() async {
        let trimmed = subscriptionURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed) else {
            statusBanner = "订阅链接格式无效"
            return
        }
        appState.subscriptionURL = trimmed
        isFetchingSubscription = true

        do {
            var req = URLRequest(url: url, timeoutInterval: 12)
            req.setValue(AppConstants.subscriptionUserAgent, forHTTPHeaderField: "User-Agent")
            let (data, _) = try await URLSession.shared.data(for: req)
            isFetchingSubscription = false

            guard let text = String(data: data, encoding: .utf8) else {
                statusBanner = "订阅返回内容无法解码"
                return
            }
            let nodes = ProxyURLParser.parseMultipleNodes(from: text)
            if nodes.isEmpty {
                statusBanner = "未在订阅中找到支持的节点"
            } else {
                fetchedNodes = nodes
                appState.cachedNodes = nodes
                editingConfig = nodes[0]
                await runAutoSpeedTestAndSelectBest(on: nodes)
            }
        } catch {
            isFetchingSubscription = false
            statusBanner = "拉取订阅失败：\(error.localizedDescription)"
        }
    }

    /// 对节点列表执行并发真连接测速，按真实延迟排序并自动选中最快可用节点
    private func runAutoSpeedTestAndSelectBest(on nodes: [ProxyConfig]) async {
        guard !nodes.isEmpty else { return }
        isTestingSpeed = true
        statusBanner = "已解析 \(nodes.count) 个节点，正在并发测速优选最快线路..."
        let latencyMap = await coordinator.pingNodesPool(nodes)
        appState.nodeLatencies = latencyMap
        appState.hasCompletedLatencyTest = true

        let ranked = LocalProxyServer.rankNodesByLatency(nodes, latencies: latencyMap)
        fetchedNodes = ranked
        appState.cachedNodes = ranked
        isTestingSpeed = false

        if let best = ranked.first, let bestMs = latencyMap[best] {
            editingConfig = best
            statusBanner = "测速完成（\(latencyMap.count)/\(nodes.count) 可用）· 已自动优选最低延迟：\(best.name) (\(bestMs)ms)"
        } else {
            statusBanner = "已获取 \(nodes.count) 个节点，但当前网络下测速均超时，可手动点选节点尝试连接"
        }
    }

    private func applyChangesAndClose() {
        appState.proxyConfig = editingConfig
        appState.activeURLString = editingURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let subTrimmed = subscriptionURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if subTrimmed != appState.subscriptionURL {
            appState.subscriptionURL = subTrimmed
        }
        dismiss()
        Task {
            await coordinator.applyProxyAndLoad(config: editingConfig, urlString: appState.activeURLString)
        }
    }
}

private extension View {
    func surfaceGroup() -> some View {
        self
            .background(.primary.opacity(0.045), in: .rect(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(.primary.opacity(0.08), lineWidth: 0.5)
            }
    }
}
