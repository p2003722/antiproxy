import SwiftUI

/// 原生协议工作台五态主界面（未登录、连接中、无在线主机、欢迎建议页、带吸顶进度的对话时间轴）
struct NativeWorkspaceView: View {
    let appState: AppState
    let controller: RemoteWorkspaceController
    let topContentPadding: CGFloat
    let bottomContentPadding: CGFloat
    let scrollTriggerNonce: Int
    let onRequestWebLogin: () -> Void
    let onSwitchToWeb: () -> Void
    let onOpenSettings: () -> Void
    let onSendSuggestion: (String) -> Void
    let onPreviewImages: ([StepAttachmentInfo], Int) -> Void
    let onLongPressUserStep: (ConversationStep) -> Void

    @State private var audioPlayer = VoiceClipAudioPlayer()
    @State private var isNearBottom: Bool = true
    @State private var scrollProxyRef: ScrollViewProxy? = nil
    @State private var autoLoadCooldown: Bool = false
    @State private var hasInitialBottomSettled: Bool = false
    @State private var lastTailItemId: String? = nil

    private let suggestionPrompts: [(title: String, prompt: String, icon: String)] = [
        ("分析当前项目结构与核心模块", "请帮我梳理当前工作区的项目结构与核心模块职责。", "chevron.left.forwardslash.chevron.right"),
        ("排查最近一次构建或运行报错", "请检查最近的构建或运行日志，定位报错原因并给出修复方案。", "ladybug"),
        ("审查当前未提交的代码改动", "请检查当前仓库中尚未提交的代码改动，评估风险并指出潜在问题。", "checklist"),
        ("检查服务状态与网络连通性", "请帮我检查当前环境的服务运行状态及网络端口连通情况。", "terminal")
    ]

    var body: some View {
        ZStack {
            AgyTheme.pageBackground.ignoresSafeArea()

            if controller.isAuthRequired {
                authRequiredView
            } else if controller.isConnecting && controller.instances.isEmpty && controller.steps.isEmpty {
                connectingView
            } else if controller.instances.isEmpty && controller.selectedInstanceUuid.isEmpty {
                noHostView
            } else if controller.activeCascadeId.isEmpty && controller.steps.isEmpty {
                welcomeSuggestionView
            } else {
                conversationTimelineView
            }
        }
        .onDisappear {
            audioPlayer.stop()
        }
    }

    // MARK: - 1. 未登录引导状态

    private var authRequiredView: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "person.badge.key.fill")
                .font(.system(size: 44))
                .foregroundStyle(AgyTheme.brandAccent)
            VStack(spacing: 6) {
                Text("登录 Google 账号以连接远程主机")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(AgyTheme.primaryText)
                Text("原生协议工作台通过端到端中继实时同步电脑端 Antigravity 对话、终端与文件改动")
                    .font(.subheadline)
                    .foregroundStyle(AgyTheme.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
            }

            VStack(spacing: 10) {
                Button {
                    AgyHaptics.medium()
                    onRequestWebLogin()
                } label: {
                    Text("登录 Google 账号")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: 240)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.glassProminent)

                Button {
                    onSwitchToWeb()
                } label: {
                    Text("切换网页工作台")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: 240)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.glass)
            }
            Spacer()
        }
        .padding(.top, topContentPadding)
        .padding(.bottom, bottomContentPadding)
    }

    // MARK: - 2. 连接中状态

    private var connectingView: some View {
        VStack(spacing: 14) {
            Spacer()
            AgentLoadingIndicator(size: 28, color: AgyTheme.primaryText)
            Text("正在连接 Antigravity 远程服务...")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(AgyTheme.primaryText)
            Text("当前线路：\(appState.proxyConfig.summaryText)")
                .font(.caption)
                .foregroundStyle(AgyTheme.tertiaryText)
            if let err = controller.errorMessage, !err.isEmpty {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(AgyTheme.statusRed)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
            Spacer()
        }
        .padding(.top, topContentPadding)
        .padding(.bottom, bottomContentPadding)
    }

    // MARK: - 3. 无在线主机空状态

    private var noHostView: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "desktopcomputer.trianglebadge.exclamationmark")
                .font(.system(size: 42))
                .foregroundStyle(AgyTheme.secondaryText)
            VStack(spacing: 6) {
                Text("未发现可用的 Antigravity 电脑主机")
                    .font(.headline)
                    .foregroundStyle(AgyTheme.primaryText)
                Text("请确保电脑端已启动 Antigravity 并开启 Remote Control，且代理网络可用")
                    .font(.caption)
                    .foregroundStyle(AgyTheme.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
            }
            HStack(spacing: 12) {
                Button("刷新主机") {
                    Task { await controller.startOrRefresh() }
                }
                .buttonStyle(.glassProminent)

                Button("节点设置") {
                    onOpenSettings()
                }
                .buttonStyle(.glass)
            }
            Spacer()
        }
        .padding(.top, topContentPadding)
        .padding(.bottom, bottomContentPadding)
    }

    // MARK: - 4. 欢迎页与快捷任务建议（对齐安卓 WorkBuddy 极简胶囊排版）

    private var welcomeSuggestionView: some View {
        let activeSpaceLabel = controller.activeWorkspaceUri
            .trimmingCharacters(in: CharacterSet(charactersIn: "/\\ "))
            .split(whereSeparator: { $0 == "/" || $0 == "\\" })
            .last
            .map(String.init) ?? ""

        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Spacer(minLength: 44)

                if !activeSpaceLabel.isEmpty {
                    HStack(spacing: 5) {
                        Image(systemName: "folder.fill")
                            .font(.caption2)
                            .foregroundStyle(AgyTheme.secondaryText)
                        Text(activeSpaceLabel)
                            .font(.caption)
                            .foregroundStyle(AgyTheme.secondaryText)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(AgyTheme.pillBackground, in: Capsule())
                }

                Text("今天想做点什么？")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(AgyTheme.primaryText)
                    .padding(.bottom, 8)

                VStack(alignment: .leading, spacing: 11) {
                    ForEach(suggestionPrompts, id: \.title) { item in
                        Button {
                            AgyHaptics.light()
                            onSendSuggestion(item.prompt)
                        } label: {
                            HStack(spacing: 9) {
                                Image(systemName: item.icon)
                                    .font(.subheadline)
                                    .foregroundStyle(AgyTheme.secondaryText)
                                Text(item.title)
                                    .font(.subheadline)
                                    .foregroundStyle(AgyTheme.primaryText.opacity(0.92))
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 15)
                            .padding(.vertical, 11)
                            .background(AgyTheme.pillBackground, in: Capsule())
                        }
                        .buttonStyle(SubtleScaleButtonStyle())
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.top, topContentPadding + 24)
            .padding(.bottom, bottomContentPadding + 24)
        }
        .overlay(alignment: .top) {
            ProgressiveScrollEdgeMist(direction: .top, height: topContentPadding + 24)
                .ignoresSafeArea(edges: .top)
        }
    }

    // MARK: - 5. 进行中对话时间轴

    private var conversationTimelineView: some View {
        let groupedItems = TimelineGrouper.groupSteps(controller.steps)
        let runningSubs = controller.activeConversationSubagents().filter(\.isWorking)
        let executionRetryText: String = {
            if let st = controller.executionStatus, st.modelAttempt > 1 {
                let maxAtt = max(st.modelAttempt, st.modelMaxAttempts)
                return "正在重试连接模型 (\(st.modelAttempt)/\(maxAtt))"
            }
            return ""
        }()

        return ZStack(alignment: .bottom) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 18) {
                        Color.clear.frame(height: topContentPadding + 4)

                        if controller.pageStartIndex > 0 {
                            Button {
                                Task { await triggerLoadOlderMessages(proxy: proxy, groupedItems: groupedItems) }
                            } label: {
                                HStack(spacing: 7) {
                                    if controller.isLoadingOlder {
                                        AgentLoadingIndicator(size: 13, color: AgyTheme.primaryText)
                                    } else {
                                        Image(systemName: "arrow.up.circle")
                                            .font(.caption)
                                    }
                                    Text(controller.isLoadingOlder
                                         ? "正在加载更早历史消息..."
                                         : "下拉或点此加载更早消息（还有 \(controller.pageStartIndex) 步）")
                                        .font(.caption.weight(.medium))
                                }
                                .foregroundStyle(AgyTheme.secondaryText)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(AgyTheme.surfaceMaterial, in: Capsule())
                                .overlay {
                                    Capsule().strokeBorder(AgyTheme.border.opacity(0.45), lineWidth: 0.5)
                                }
                            }
                            .buttonStyle(.plain)
                            .disabled(controller.isLoadingOlder)
                            .onAppear {
                                guard hasInitialBottomSettled else { return }
                                Task { await triggerLoadOlderMessages(proxy: proxy, groupedItems: groupedItems) }
                            }
                        }

                        if controller.stateLoadTimedOut && groupedItems.isEmpty {
                            HStack(spacing: 8) {
                                Image(systemName: "clock.badge.exclamationmark")
                                    .foregroundStyle(AgyTheme.statusOrange)
                                Text("历史记录同步较慢，请稍候或点击刷新")
                                    .font(.caption)
                                    .foregroundStyle(AgyTheme.secondaryText)
                                Spacer()
                                Button("重试") {
                                    controller.reloadActiveConversation()
                                }
                                .font(.caption.weight(.medium))
                            }
                            .padding(12)
                            .background(AgyTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }

                        ForEach(groupedItems) { item in
                            TimelineDisplayRowView(
                                item: item,
                                controller: controller,
                                audioPlayer: audioPlayer,
                                onOpenFile: { rawUrl in
                                    controller.openFilePreview(rawUrl: rawUrl)
                                },
                                onPreviewImages: onPreviewImages,
                                onLongPressUserStep: onLongPressUserStep,
                                onOpenTurnDiff: { stepIdx in
                                    Task { await controller.openTurnDiff(stepIndex: stepIdx) }
                                },
                                onOpenSubagent: { call in
                                    controller.openSubagentInspector(
                                        childCascadeId: call.conversationId,
                                        fallbackTitle: call.role.isEmpty ? call.taskName : call.role,
                                        fallbackModelHint: call.modelOption
                                    )
                                },
                                onRespondInteraction: { interaction, allow, editedCmd in
                                    Task {
                                        await controller.respondInteraction(
                                            interaction,
                                            allow: allow,
                                            editedCommand: editedCmd
                                        )
                                    }
                                },
                                onRespondAskQuestion: { stepIdx, qs, answers, cancelled in
                                    Task {
                                        await controller.respondAskQuestion(
                                            stepIndex: stepIdx,
                                            questions: qs,
                                            answers: answers,
                                            cancelled: cancelled
                                        )
                                    }
                                }
                            )
                            .id(item.id)
                        }

                        if !runningSubs.isEmpty {
                            ActiveSubagentsLiveCardView(subagents: runningSubs) { sub in
                                controller.openSubagentInspector(
                                    childCascadeId: sub.cascadeId,
                                    fallbackTitle: sub.subagentDisplayName
                                )
                            }
                        }

                        if controller.isRunning {
                            HStack(spacing: 8) {
                                AgentLoadingIndicator(size: 14, color: AgyTheme.primaryText)
                                Text(controller.activeFocusText.isEmpty ? "Antigravity 正在处理任务..." : controller.activeFocusText)
                                    .font(.caption)
                                    .foregroundStyle(AgyTheme.secondaryText)
                                    .lineLimit(1)
                                Spacer()
                            }
                            .padding(.top, 2)
                        }

                        Color.clear
                            .frame(height: bottomContentPadding + 24)
                            .id("__timeline_bottom__")
                            .onAppear { isNearBottom = true }
                            .onDisappear { isNearBottom = false }
                    }
                    .padding(.horizontal, 16)
                }
                .refreshable {
                    if controller.pageStartIndex > 0 {
                        await triggerLoadOlderMessages(proxy: proxy, groupedItems: groupedItems)
                    } else {
                        controller.reloadActiveConversation()
                    }
                }
                .onAppear {
                    scrollProxyRef = proxy
                    lastTailItemId = groupedItems.last?.id
                    scheduleInitialBottomSettle(proxy: proxy, shouldScroll: !groupedItems.isEmpty)
                }
                .onChange(of: controller.activeCascadeId) { _, _ in
                    lastTailItemId = groupedItems.last?.id
                    scheduleInitialBottomSettle(proxy: proxy, shouldScroll: !groupedItems.isEmpty)
                }
                .onChange(of: groupedItems.last?.id) { oldTail, newTail in
                    guard newTail != oldTail else { return }
                    lastTailItemId = newTail
                    if oldTail == nil || isNearBottom {
                        withAnimation(.easeOut(duration: 0.22)) {
                            proxy.scrollTo("__timeline_bottom__", anchor: .bottom)
                        }
                    }
                    if oldTail == nil && newTail != nil && !hasInitialBottomSettled {
                        scheduleInitialBottomSettle(proxy: proxy, shouldScroll: false)
                    }
                }
                .onChange(of: scrollTriggerNonce) { _, _ in
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        if let firstWait = controller.waitingInteractions.first,
                           let targetItemId = findItemId(forStepIndex: firstWait.stepIndex, in: groupedItems) {
                            proxy.scrollTo(targetItemId, anchor: .center)
                        } else {
                            proxy.scrollTo("__timeline_bottom__", anchor: .bottom)
                        }
                    }
                }
            }

            // 顶部与底部贯通式柔雾护盾（延伸至状态栏顶与屏幕底边，消除顶栏/输入舱/底栏接缝处的脏字穿透）
            VStack(spacing: 0) {
                ProgressiveScrollEdgeMist(direction: .top, height: topContentPadding + 58)
                    .ignoresSafeArea(edges: .top)
                Spacer()
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: AgyTheme.pageBackground.opacity(0.76), location: 0.24),
                        .init(color: AgyTheme.pageBackground.opacity(0.96), location: 0.56),
                        .init(color: AgyTheme.pageBackground.opacity(0.84), location: 0.84),
                        .init(color: AgyTheme.pageBackground.opacity(0.55), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: bottomContentPadding + 96)
                .ignoresSafeArea(edges: .bottom)
            }
            .allowsHitTesting(false)

            // 吸顶轮次进度横幅（独立顶对齐层，保持可点击展开）
            TaskProgressBannerView(
                checklist: controller.activeChecklist,
                focusText: controller.activeFocusText,
                taskBoundary: controller.latestTaskBoundary,
                backgroundTasks: controller.backgroundTasks,
                subagents: controller.activeConversationSubagents(),
                isRunning: controller.isRunning,
                executionRetryText: executionRetryText,
                onOpenSubagent: { sub in
                    controller.openSubagentInspector(
                        childCascadeId: sub.cascadeId,
                        fallbackTitle: sub.subagentDisplayName
                    )
                }
            )
            .padding(.top, topContentPadding + 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            // 回到底部悬浮液态玻璃圆钮（水平居中浮于输入舱上方，避免遮挡右侧句尾正文）
            if !isNearBottom {
                Button {
                    AgyHaptics.light()
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        scrollProxyRef?.scrollTo("__timeline_bottom__", anchor: .bottom)
                    }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AgyTheme.primaryText)
                        .frame(width: 38, height: 38)
                }
                .buttonStyle(SubtleScaleButtonStyle())
                .agyGlassCircle(interactive: true, tint: AgyTheme.glassSurfaceTint)
                .padding(.bottom, bottomContentPadding + 10)
                .transition(.scale.combined(with: .opacity))
            }
        }
    }

    // MARK: - 历史分页锚点加载辅助

    private func scheduleInitialBottomSettle(proxy: ScrollViewProxy, shouldScroll: Bool) {
        hasInitialBottomSettled = false
        if shouldScroll {
            var tx = Transaction()
            tx.disablesAnimations = true
            withTransaction(tx) {
                proxy.scrollTo("__timeline_bottom__", anchor: .bottom)
            }
        }
        let targetCascade = controller.activeCascadeId
        Task {
            try? await Task.sleep(for: .milliseconds(380))
            guard controller.activeCascadeId == targetCascade else { return }
            hasInitialBottomSettled = true
        }
    }

    private func triggerLoadOlderMessages(proxy: ScrollViewProxy, groupedItems: [TimelineDisplayItem]) async {
        guard controller.pageStartIndex > 0, !controller.isLoadingOlder, !autoLoadCooldown else { return }
        let anchorId = groupedItems.first?.id
        let beforeCount = groupedItems.count
        autoLoadCooldown = true
        await controller.loadOlderSteps()
        try? await Task.sleep(for: .milliseconds(16))
        if let anchorId, TimelineGrouper.groupSteps(controller.steps).count > beforeCount {
            var tx = Transaction()
            tx.disablesAnimations = true
            withTransaction(tx) {
                proxy.scrollTo(anchorId, anchor: .top)
            }
        }
        try? await Task.sleep(for: .milliseconds(450))
        autoLoadCooldown = false
    }

    private func findItemId(forStepIndex stepIndex: Int, in items: [TimelineDisplayItem]) -> String? {
        for item in items {
            switch item {
            case .approvalCard(let s, _), .askQuestionCard(let s, _), .userMessage(let s), .assistantReply(let s):
                if s.stepIndex == stepIndex { return item.id }
            case .taskBoundaryCard(let s, _), .subagentCard(let s, _):
                if s.stepIndex == stepIndex { return item.id }
            case .processGroup(let grp):
                if grp.steps.contains(where: { $0.stepIndex == stepIndex }) { return item.id }
            }
        }
        return nil
    }
}
