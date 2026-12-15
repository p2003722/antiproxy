import SwiftUI

private struct WorkspaceTaskGroup: Identifiable {
    var id: String { key }
    let key: String
    let name: String
    let uri: String
    let items: [ConversationSummary]
}

/// 避免同一个 cascadeId 同时出现在「任务」与「空间」分节导致 LazyVStack 冲突渲染空白行
private struct DrawerTaskEntry: Identifiable {
    let id: String
    let summary: ConversationSummary
}

/// WorkBuddy 同款左侧真实侧滑抽屉（顶部主机切换 + 玻璃刷新 + 通栏玻璃「新建任务」+「任务/最近」+「空间 (N)」）
struct ConversationDrawerView: View {
    let controller: RemoteWorkspaceController
    let onDismissDrawer: () -> Void

    @State private var tasksExpanded: Bool = true
    @State private var showAllRecentTasks: Bool = false
    @State private var spacesSectionExpanded: Bool = true
    @State private var spaceItemExpanded: [String: Bool] = [:]

    private var workspaceGroups: [WorkspaceTaskGroup] {
        var grouped: [String: [ConversationSummary]] = [:]
        var uriByKey: [String: String] = [:]
        var nameByKey: [String: String] = [:]
        var orderedKeys: [String] = []

        for s in controller.summaries {
            let rawUri = s.workspaceUri.trimmingCharacters(in: .whitespacesAndNewlines)
            let rawName = s.workspaceName.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = !rawUri.isEmpty ? rawUri : rawName
            guard !key.isEmpty else { continue }
            if grouped[key] == nil {
                orderedKeys.append(key)
                grouped[key] = []
                uriByKey[key] = rawUri.isEmpty ? key : rawUri
                let fallback = rawUri.isEmpty ? "默认工作区" : AgentCodec.extractBasename(rawUri)
                nameByKey[key] = !rawName.isEmpty ? rawName : fallback
            }
            grouped[key]?.append(s)
        }

        return orderedKeys
            .compactMap { key -> WorkspaceTaskGroup? in
                guard let items = grouped[key] else { return nil }
                return WorkspaceTaskGroup(
                    key: key,
                    name: nameByKey[key] ?? "工作区",
                    uri: uriByKey[key] ?? "",
                    items: items
                )
            }
            .sorted { lhs, rhs in
                let lt = lhs.items.first?.lastModifiedSec ?? 0
                let rt = rhs.items.first?.lastModifiedSec ?? 0
                return lt > rt
            }
    }

    var body: some View {
        let groups = workspaceGroups
        let recentTitle = groups.isEmpty ? "最近" : "任务"
        let recentSlice = showAllRecentTasks ? controller.summaries : Array(controller.summaries.prefix(5))
        let recentEntries = recentSlice.map { DrawerTaskEntry(id: "recent_\($0.cascadeId)", summary: $0) }
        let hasMoreRecentTasks = controller.summaries.count > 5

        let deviceName = controller.selectedInstanceName.isEmpty ? "选择远程主机" : controller.selectedInstanceName
        let dotColor: Color = controller.selectedInstanceOnline ? AgyTheme.statusGreen : AgyTheme.tertiaryText

        VStack(spacing: 0) {
            // 1. 顶部设备切换头 + 右侧玻璃刷新圆钮（对齐安卓 WorkBuddyDrawerContent）
            HStack(spacing: 8) {
                Button {
                    AgyHaptics.light()
                    onDismissDrawer()
                    controller.showDevicePicker = true
                } label: {
                    HStack(spacing: 9) {
                        WorkBuddyMonitorBadgeIcon(
                            iconColor: AgyTheme.primaryText,
                            dotColor: dotColor,
                            badgeRingColor: AgyTheme.pageBackground,
                            size: 20
                        )
                        Text(deviceName)
                            .font(.system(size: 16.5, weight: .semibold))
                            .foregroundStyle(AgyTheme.primaryText)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AgyTheme.secondaryText)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 6)
                    .padding(.horizontal, 4)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)

                Button {
                    AgyHaptics.light()
                    controller.refreshSummaries()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AgyTheme.secondaryText)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(SubtleScaleButtonStyle())
                .agyGlassCircle(interactive: true, tint: AgyTheme.glassSurfaceTint, shadowed: false)
                .accessibilityLabel("刷新会话列表")
            }
            .padding(.leading, 18)
            .padding(.trailing, 16)
            .padding(.top, 12)
            .padding(.bottom, 10)

            // 2. 通栏液态玻璃胶囊「新建任务」按钮
            Button {
                AgyHaptics.light()
                controller.startDraftConversation()
                onDismissDrawer()
            } label: {
                HStack(spacing: 8) {
                    WorkBuddyChatPlusGlyph(color: AgyTheme.primaryText, size: 17)
                    Text("新建任务")
                        .font(.system(size: 14.5, weight: .medium))
                        .foregroundStyle(AgyTheme.primaryText)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 44)
            }
            .buttonStyle(SubtleScaleButtonStyle())
            .agyGlassCapsule(interactive: true, tint: AgyTheme.glassSurfaceTint, shadowed: false)
            .padding(.horizontal, 16)
            .padding(.bottom, 10)

            // 3. 可滚动主体：任务 / 最近列表 + 空间 (N) 按目录分组
            if controller.summaries.isEmpty {
                emptyStateView
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        // 3.1 「任务 / 最近」分节
                        DrawerSectionHeaderView(
                            title: recentTitle,
                            expanded: tasksExpanded,
                            onToggle: {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    tasksExpanded.toggle()
                                }
                            }
                        )

                        if tasksExpanded {
                            ForEach(recentEntries) { entry in
                                DrawerTaskLineView(
                                    item: entry.summary,
                                    isCurrent: entry.summary.cascadeId == controller.activeCascadeId,
                                    indented: false,
                                    runningSubagentCount: controller.runningSubagentCount(for: entry.summary.cascadeId),
                                    isUnread: controller.isSummaryUnread(entry.summary),
                                    onTap: {
                                        controller.selectConversation(entry.summary.cascadeId)
                                        onDismissDrawer()
                                    }
                                )
                            }

                            if hasMoreRecentTasks {
                                Button {
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        showAllRecentTasks.toggle()
                                    }
                                } label: {
                                    Text(showAllRecentTasks ? "收起部分任务" : "展开更多")
                                        .font(.system(size: 13.5))
                                        .foregroundStyle(AgyTheme.secondaryText)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 9)
                                        .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        // 3.2 「空间 (N)」工作区目录分组（每个空间唯一前缀 ID + 默认展开前 4 个且显示前 3 条任务）
                        if !groups.isEmpty {
                            Spacer().frame(height: 10)

                            DrawerSectionHeaderView(
                                title: "空间 (\(groups.count))",
                                expanded: spacesSectionExpanded,
                                onToggle: {
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        spacesSectionExpanded.toggle()
                                    }
                                }
                            )

                            if spacesSectionExpanded {
                                ForEach(Array(groups.enumerated()), id: \.element.id) { idx, group in
                                    let isOpen = spaceItemExpanded[group.key] ?? (idx < 4)
                                    let spaceEntries = group.items.prefix(3).map {
                                        DrawerTaskEntry(id: "sp_\(group.key)_\($0.cascadeId)", summary: $0)
                                    }

                                    HStack(spacing: 4) {
                                        Button {
                                            withAnimation(.easeInOut(duration: 0.2)) {
                                                spaceItemExpanded[group.key] = !isOpen
                                            }
                                        } label: {
                                            HStack(spacing: 9) {
                                                Image(systemName: "folder")
                                                    .font(.subheadline)
                                                    .foregroundStyle(AgyTheme.secondaryText)
                                                Text(group.name)
                                                    .font(.system(size: 15, weight: .medium))
                                                    .foregroundStyle(AgyTheme.primaryText)
                                                    .lineLimit(1)
                                                Spacer(minLength: 4)
                                                Image(systemName: "chevron.down")
                                                    .font(.system(size: 11, weight: .semibold))
                                                    .foregroundStyle(AgyTheme.tertiaryText)
                                                    .rotationEffect(.degrees(isOpen ? 0 : -90))
                                            }
                                            .padding(.leading, 8)
                                            .padding(.trailing, 4)
                                            .padding(.vertical, 9)
                                            .contentShape(.rect)
                                        }
                                        .buttonStyle(.plain)

                                        Button {
                                            AgyHaptics.light()
                                            controller.startDraftConversation(workspaceUri: group.uri)
                                            onDismissDrawer()
                                        } label: {
                                            Image(systemName: "plus")
                                                .font(.subheadline.weight(.medium))
                                                .foregroundStyle(AgyTheme.secondaryText)
                                                .frame(width: 28, height: 28)
                                                .contentShape(Circle())
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("在 \(group.name) 中新建任务")
                                    }

                                    if isOpen {
                                        ForEach(spaceEntries) { entry in
                                            DrawerTaskLineView(
                                                item: entry.summary,
                                                isCurrent: entry.summary.cascadeId == controller.activeCascadeId,
                                                indented: true,
                                                runningSubagentCount: controller.runningSubagentCount(for: entry.summary.cascadeId),
                                                isUnread: controller.isSummaryUnread(entry.summary),
                                                onTap: {
                                                    controller.selectConversation(entry.summary.cascadeId)
                                                    onDismissDrawer()
                                                }
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 4)
                    .padding(.bottom, 20)
                }
            }
        }
        .frame(width: 308)
        .frame(maxHeight: .infinity)
        .background {
            AgyTheme.pageBackground
                .ignoresSafeArea()
        }
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(AgyTheme.border.opacity(0.6))
                .frame(width: 0.5)
                .ignoresSafeArea()
        }
    }

    private var emptyStateView: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !controller.hasReceivedSummariesSnapshot && !controller.selectedInstanceUuid.isEmpty {
                HStack(spacing: 8) {
                    AgentLoadingIndicator(size: 16, color: AgyTheme.primaryText)
                    Text("正在同步历史会话...")
                        .font(.subheadline)
                        .foregroundStyle(AgyTheme.secondaryText)
                }
                Button {
                    controller.refreshSummaries()
                } label: {
                    Text("重新拉取")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(AgyTheme.brandAccent)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(AgyTheme.brandAccentSoft, in: Capsule())
                }
                .buttonStyle(.plain)
            } else {
                Text("暂无历史任务")
                    .font(.subheadline)
                    .foregroundStyle(AgyTheme.secondaryText)
                Text("点击上方「新建任务」或在主界面输入指令开始协作")
                    .font(.caption)
                    .foregroundStyle(AgyTheme.tertiaryText)
                    .lineSpacing(3)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 22)
        .padding(.top, 28)
    }
}

private struct DrawerSectionHeaderView: View {
    let title: String
    let expanded: Bool
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 5) {
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(AgyTheme.secondaryText)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(AgyTheme.tertiaryText)
                    .rotationEffect(.degrees(expanded ? 0 : -90))
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

private struct DrawerTaskLineView: View {
    let item: ConversationSummary
    let isCurrent: Bool
    let indented: Bool
    let runningSubagentCount: Int
    let isUnread: Bool
    let onTap: () -> Void

    var body: some View {
        let working = item.isWorking
        let hasWaiting = item.waitingCount > 0
        let title = item.effectiveTitle.isEmpty ? "新任务" : item.effectiveTitle

        Button(action: onTap) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 14.5, weight: isCurrent ? .semibold : .regular))
                    .foregroundStyle(
                        isCurrent
                            ? AgyTheme.brandAccent
                            : (hasWaiting ? AgyTheme.secondaryText : AgyTheme.primaryText.opacity(0.92))
                    )
                    .lineLimit(1)

                Spacer(minLength: 4)

                if runningSubagentCount > 0 {
                    Text("\(runningSubagentCount) 子智能体")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(AgyTheme.brandAccent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(AgyTheme.brandAccentSoft, in: Capsule())
                }

                if working {
                    AgentLoadingIndicator(size: 14, color: isCurrent ? AgyTheme.brandAccent : AgyTheme.primaryText)
                } else if hasWaiting {
                    Image(systemName: "exclamationmark.circle")
                        .font(.subheadline)
                        .foregroundStyle(AgyTheme.statusOrange)
                } else if isUnread {
                    Circle()
                        .fill(AgyTheme.statusGreen)
                        .frame(width: 7, height: 7)
                }
            }
            .padding(.leading, indented ? 34 : 12)
            .padding(.trailing, 10)
            .padding(.vertical, 9.5)
            .background(
                isCurrent ? AgyTheme.selectedRowBackground : .clear,
                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
            )
            .overlay {
                if isCurrent {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(AgyTheme.selectedRowBorder, lineWidth: 0.8)
                }
            }
            .overlay(alignment: .leading) {
                if isCurrent {
                    Capsule()
                        .fill(AgyTheme.brandAccent)
                        .frame(width: 3, height: 18)
                        .padding(.leading, indented ? 24 : 3)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
