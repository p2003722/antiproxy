import SwiftUI

// MARK: - 紧凑模型徽标格式化（支持 Orchestrator 3 级 / 思考深度 / 上下文窗口）

nonisolated func formatCompactModelBadge(
    selectedSelection: ModelSelection?,
    selectedModel: RemoteModelOption?,
    families: [ModelFamilyItem],
    fallbackName: String
) -> String {
    if let sel = selectedSelection, !sel.compactBadge.isEmpty {
        return sel.compactBadge
    }
    let activeLabel = (selectedModel?.label.isEmpty == false ? selectedModel?.label : nil) ?? fallbackName
    guard !activeLabel.isEmpty else { return "模型" }
    for fam in families where fam.variants.count >= 2 {
        if let matched = fam.variants.first(where: { $0.option.label == activeLabel }),
           !matched.effortLabel.isEmpty {
            return "\(fam.displayName) · \(matched.effortLabel)"
        }
    }
    return activeLabel
}

// MARK: - 多级模型与配额选择器

struct ModelPickerSheetView: View {
    let roots: [ModelMenuNode]
    let fallbackModels: [RemoteModelOption]
    let activeSelection: ModelSelection?
    let activeModelLabel: String
    var quotaGroups: [QuotaSummaryGroupInfo] = []
    let onSelectSelection: (ModelSelection) -> Void
    let onRefreshModels: () -> Void
    let onDismiss: () -> Void

    @State private var navStack: [ModelMenuNode.BranchData] = []
    @State private var expandedChipBranches: Set<String> = []
    @State private var showUsageSummary: Bool = false

    private var effectiveRoots: [ModelMenuNode] {
        if !roots.isEmpty { return roots }
        return fallbackModels.map { opt in
            let hasValidQuota = opt.hasQuotaInfo && (opt.remainingFraction > 0 || opt.quotaResetTimeSec > 0)
            return .leaf(
                ModelMenuNode.LeafData(
                    nodeKey: "fb_\(opt.modelId.isEmpty ? opt.label : opt.modelId)",
                    title: opt.label,
                    subtitle: opt.description,
                    badgeText: opt.tagTitle,
                    badgeDescription: opt.tagDescription,
                    quotaFraction: hasValidQuota ? min(1, max(0, opt.remainingFraction)) : nil,
                    quotaResetTimeSec: hasValidQuota ? opt.quotaResetTimeSec : 0,
                    groupName: "可用模型",
                    selection: ModelSelection(
                        primaryModel: opt,
                        displayPath: [opt.label],
                        compactBadge: opt.label
                    )
                )
            )
        }
    }

    private var currentBranch: ModelMenuNode.BranchData? { navStack.last }
    private var displayedNodes: [ModelMenuNode] { currentBranch?.children ?? effectiveRoots }
    private var activeKey: String { activeSelection?.selectionKey ?? "" }

    private var groupedSections: [(title: String, nodes: [ModelMenuNode])] {
        var map: [String: [ModelMenuNode]] = [:]
        var orderedKeys: [String] = []
        let fallbackGroup = currentBranch.map { $0.childSectionTitle.isEmpty ? $0.title : $0.childSectionTitle } ?? "推荐模型"
        for node in displayedNodes {
            let grp = currentBranch != nil ? fallbackGroup : (node.groupName.isEmpty ? "推荐模型" : node.groupName)
            if map[grp] == nil {
                orderedKeys.append(grp)
                map[grp] = []
            }
            map[grp]?.append(node)
        }
        return orderedKeys.compactMap { k in
            map[k].map { (k, $0) }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider().overlay(AgyTheme.divider)

            if effectiveRoots.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    AgentLoadingIndicator(size: 22, color: AgyTheme.primaryText)
                    Text("正在同步远程模型目录...")
                        .font(.subheadline)
                        .foregroundStyle(AgyTheme.secondaryText)
                    Spacer()
                }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        if showUsageSummary && navStack.isEmpty && !quotaGroups.isEmpty {
                            CompactQuotaOverviewBanner(quotaGroups: quotaGroups)
                        }

                        ForEach(groupedSections, id: \.title) { section in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(formatSectionHeaderTitle(section.title))
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(AgyTheme.secondaryText)
                                    .padding(.horizontal, 4)

                                VStack(spacing: 0) {
                                    ForEach(Array(section.nodes.enumerated()), id: \.element.id) { idx, node in
                                        switch node {
                                        case .leaf(let leaf):
                                            let isSelected = !activeKey.isEmpty
                                                ? leaf.selection.selectionKey == activeKey
                                                : (leaf.selection.compactBadge == activeModelLabel || leaf.selection.primaryModel.label == activeModelLabel)
                                            LeafModelRow(
                                                node: leaf,
                                                isSelected: isSelected,
                                                onSelect: {
                                                    onSelectSelection(leaf.selection)
                                                    onDismiss()
                                                }
                                            )

                                        case .branch(let branch):
                                            let containsActive = !activeKey.isEmpty && ModelMenuNode.branch(branch).containsSelection(activeKey)
                                            let canInlineChips = branch.childLayout == .chips &&
                                                !branch.children.isEmpty &&
                                                branch.children.allSatisfy { if case .leaf = $0 { return true }; return false }

                                            if canInlineChips {
                                                let expanded = expandedChipBranches.contains(branch.nodeKey) || containsActive
                                                InlineEffortBranchRow(
                                                    branch: branch,
                                                    containsActive: containsActive,
                                                    activeKey: activeKey,
                                                    expanded: expanded,
                                                    onToggleExpand: {
                                                        if expandedChipBranches.contains(branch.nodeKey) {
                                                            expandedChipBranches.remove(branch.nodeKey)
                                                        } else {
                                                            expandedChipBranches.insert(branch.nodeKey)
                                                        }
                                                    },
                                                    onSelectLeaf: { leaf in
                                                        onSelectSelection(leaf.selection)
                                                        onDismiss()
                                                    }
                                                )
                                            } else {
                                                let activeChildLeaf = !activeKey.isEmpty ? ModelMenuNode.branch(branch).findActiveLeaf(activeKey) : nil
                                                let levelDepth = navStack.count
                                                let subpath = activeChildLeaf?.selection.displayPath.dropFirst(levelDepth + 1).joined(separator: " · ")
                                                    ?? branch.defaultSelection?.displayPath.dropFirst(levelDepth + 1).joined(separator: " · ")
                                                    ?? ""
                                                DrilldownBranchRow(
                                                    branch: branch,
                                                    containsActive: containsActive,
                                                    activeSubpath: subpath,
                                                    onDrillDown: {
                                                        withAnimation(.easeInOut(duration: 0.2)) {
                                                            navStack.append(branch)
                                                        }
                                                    }
                                                )
                                            }
                                        }

                                        if idx + 1 < section.nodes.count {
                                            Divider().overlay(AgyTheme.divider).padding(.leading, 56)
                                        }
                                    }
                                }
                                .background(AgyTheme.glassSheetCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            if currentBranch != nil {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        _ = navStack.popLast()
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AgyTheme.primaryText)
                        .frame(width: 32, height: 32)
                        .background(AgyTheme.glassInnerControl, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("返回上一级")
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(currentBranch?.title ?? "选择模型")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(AgyTheme.primaryText)
                    .lineLimit(1)

                let activePath = activeSelection.flatMap { $0.displayPath.isEmpty ? nil : $0.displayPath.joined(separator: " › ") }
                    ?? activeModelLabel
                let subLine: String = if let branch = currentBranch {
                    branch.subtitle.isEmpty ? "选择下方规划引擎与思考档位" : branch.subtitle
                } else {
                    !activePath.isEmpty ? "当前：\(activePath)" : "\(effectiveRoots.count) 个可用模型"
                }
                Text(subLine)
                    .font(.caption2)
                    .foregroundStyle(AgyTheme.tertiaryText)
                    .lineLimit(1)
            }

            Spacer()

            if navStack.isEmpty && !quotaGroups.isEmpty {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showUsageSummary.toggle()
                    }
                } label: {
                    Image(systemName: "chart.bar.fill")
                        .font(.subheadline)
                        .foregroundStyle(showUsageSummary ? AgyTheme.brandAccent : AgyTheme.secondaryText)
                        .frame(width: 34, height: 34)
                        .background(showUsageSummary ? AgyTheme.brandAccentSoft : AgyTheme.glassInnerControl, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("查看用量明细")
            }

            Button {
                onRefreshModels()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.subheadline)
                    .foregroundStyle(AgyTheme.secondaryText)
                    .frame(width: 34, height: 34)
                    .background(AgyTheme.glassInnerControl, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("同步模型列表")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func formatSectionHeaderTitle(_ raw: String) -> String {
        if raw.caseInsensitiveCompare("Recommended") == .orderedSame { return "推荐模型" }
        if raw.caseInsensitiveCompare("Other") == .orderedSame || raw.caseInsensitiveCompare("Others") == .orderedSame {
            return "更多模型"
        }
        return raw
    }
}

// MARK: - 节点行组件与配额徽章

private struct LeafModelRow: View {
    let node: ModelMenuNode.LeafData
    let isSelected: Bool
    let onSelect: () -> Void

    var body: some View {
        let family = ModelBrandFamily.classify(name: node.title, isOrchestrator: node.selection.isOrchestrator)
        Button(action: onSelect) {
            HStack(spacing: 12) {
                ModelFamilyGlyph(family: family, highlighted: isSelected)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(node.title)
                            .font(.subheadline.weight(isSelected ? .semibold : .medium))
                            .foregroundStyle(AgyTheme.primaryText)
                            .lineLimit(1)
                        if !node.badgeText.isEmpty {
                            ModelBadgePill(text: node.badgeText)
                        }
                    }
                    let hint = node.quotaResetTimeSec > 0 ? formatQuotaResetHint(node.quotaResetTimeSec) : node.subtitle
                    if !hint.isEmpty {
                        Text(hint)
                            .font(.caption2)
                            .foregroundStyle(AgyTheme.tertiaryText)
                            .lineLimit(1)
                    }
                }

                Spacer()

                if let frac = node.quotaFraction {
                    QuotaMiniBadge(fraction: frac)
                }

                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(AgyTheme.brandAccent)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

private struct InlineEffortBranchRow: View {
    let branch: ModelMenuNode.BranchData
    let containsActive: Bool
    let activeKey: String
    let expanded: Bool
    let onToggleExpand: () -> Void
    let onSelectLeaf: (ModelMenuNode.LeafData) -> Void

    var body: some View {
        let family = ModelBrandFamily.classify(name: branch.title)
        let leaves: [ModelMenuNode.LeafData] = branch.children.compactMap {
            if case .leaf(let l) = $0 { return l }
            return nil
        }

        VStack(alignment: .leading, spacing: 8) {
            Button(action: onToggleExpand) {
                HStack(spacing: 12) {
                    ModelFamilyGlyph(family: family, highlighted: containsActive)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(branch.title)
                                .font(.subheadline.weight(containsActive ? .semibold : .medium))
                                .foregroundStyle(AgyTheme.primaryText)
                                .lineLimit(1)
                            if !branch.badgeText.isEmpty {
                                ModelBadgePill(text: branch.badgeText)
                            }
                        }
                        if !branch.subtitle.isEmpty {
                            Text(branch.subtitle)
                                .font(.caption2)
                                .foregroundStyle(AgyTheme.tertiaryText)
                                .lineLimit(1)
                        }
                    }

                    Spacer()

                    if let frac = branch.quotaFraction {
                        QuotaMiniBadge(fraction: frac)
                    }

                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(AgyTheme.tertiaryText)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            if expanded {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(leaves, id: \.nodeKey) { leaf in
                            let selected = !activeKey.isEmpty && leaf.selection.selectionKey == activeKey
                            Button {
                                onSelectLeaf(leaf)
                            } label: {
                                Text(leaf.title)
                                    .font(.caption.weight(selected ? .semibold : .medium))
                                    .foregroundStyle(selected ? AgyTheme.onAccentText : AgyTheme.primaryText)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(selected ? AgyTheme.accentFill : AgyTheme.pillBackground, in: Capsule())
                            }
                            .buttonStyle(SubtleScaleButtonStyle())
                        }
                    }
                    .padding(.leading, 44)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}

private struct DrilldownBranchRow: View {
    let branch: ModelMenuNode.BranchData
    let containsActive: Bool
    let activeSubpath: String
    let onDrillDown: () -> Void

    var body: some View {
        let family = ModelBrandFamily.classify(
            name: branch.title,
            isOrchestrator: branch.nodeKey.lowercased().contains("orch")
        )
        Button(action: onDrillDown) {
            HStack(spacing: 12) {
                ModelFamilyGlyph(family: family, highlighted: containsActive)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(branch.title)
                            .font(.subheadline.weight(containsActive ? .semibold : .medium))
                            .foregroundStyle(AgyTheme.primaryText)
                            .lineLimit(1)
                        if !branch.badgeText.isEmpty {
                            ModelBadgePill(text: branch.badgeText)
                        }
                    }
                    let sub = !activeSubpath.isEmpty ? activeSubpath : branch.subtitle
                    if !sub.isEmpty {
                        Text(sub)
                            .font(.caption2)
                            .foregroundStyle(containsActive ? AgyTheme.brandAccent : AgyTheme.tertiaryText)
                            .lineLimit(1)
                    }
                }

                Spacer()

                if let frac = branch.quotaFraction {
                    QuotaMiniBadge(fraction: frac)
                }

                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(AgyTheme.tertiaryText)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

private struct CompactQuotaOverviewBanner: View {
    let quotaGroups: [QuotaSummaryGroupInfo]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(quotaGroups) { grp in
                VStack(alignment: .leading, spacing: 6) {
                    Text(formatQuotaGroupTitle(grp.displayName))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AgyTheme.primaryText)

                    ForEach(grp.buckets.filter { !$0.disabled }) { bucket in
                        let pct = bucket.remainingFraction.map { min(100, max(0, Int(($0 * 100.0).rounded()))) }
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(formatQuotaBucketTitle(bucket.displayName.isEmpty ? bucket.bucketId : bucket.displayName))
                                    .font(.caption2)
                                    .foregroundStyle(AgyTheme.secondaryText)
                                Spacer()
                                if let pct {
                                    Text("\(pct)%")
                                        .font(.caption2.monospaced().weight(.medium))
                                        .foregroundStyle(quotaRingColor(pct: pct, mutedWhenHealthy: false))
                                } else if let amt = bucket.remainingAmount {
                                    Text("剩余 \(amt)")
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(AgyTheme.secondaryText)
                                }
                            }
                            if let frac = bucket.remainingFraction, let pct {
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(AgyTheme.divider)
                                        Capsule()
                                            .fill(quotaRingColor(pct: pct, mutedWhenHealthy: false))
                                            .frame(width: geo.size.width * CGFloat(min(1, max(0, frac))))
                                    }
                                }
                                .frame(height: 3)
                            }
                            if bucket.resetTimeSec > 0 {
                                Text(formatQuotaResetHint(bucket.resetTimeSec))
                                    .font(.system(size: 10))
                                    .foregroundStyle(AgyTheme.tertiaryText)
                            }
                        }
                    }
                }
            }
        }
        .padding(14)
        .background(AgyTheme.surfaceGroup, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func formatQuotaGroupTitle(_ raw: String) -> String {
        if raw.caseInsensitiveCompare("Gemini Models") == .orderedSame { return "Gemini 系列模型" }
        if raw.caseInsensitiveCompare("Claude and GPT models") == .orderedSame { return "Claude 与 GPT 模型" }
        return raw
    }

    private func formatQuotaBucketTitle(_ raw: String) -> String {
        if raw.localizedCaseInsensitiveContains("Weekly Limit") { return "本周剩余额度" }
        if raw.localizedCaseInsensitiveContains("Five Hour Limit") || raw.caseInsensitiveCompare("5h") == .orderedSame { return "5 小时剩余额度" }
        if raw.localizedCaseInsensitiveContains("Daily Limit") { return "每日剩余额度" }
        return raw
    }
}

private struct ModelBadgePill: View {
    let text: String

    var body: some View {
        let label = text.caseInsensitiveCompare("New") == .orderedSame ? "新" : text
        Text(label)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(AgyTheme.statusGreen)
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .background(AgyTheme.statusGreen.opacity(0.13), in: Capsule())
    }
}

private struct QuotaMiniBadge: View {
    let fraction: Float

    var body: some View {
        let clamped = min(1.0, max(0.0, fraction))
        let pct = Int((clamped * 100.0).rounded())
        let color = quotaRingColor(pct: pct, mutedWhenHealthy: false)
        HStack(spacing: 5) {
            ZStack {
                Circle()
                    .stroke(AgyTheme.divider, lineWidth: 2)
                Circle()
                    .trim(from: 0, to: CGFloat(clamped))
                    .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 13, height: 13)

            Text("\(pct)%")
                .font(.caption2.monospaced().weight(.medium))
                .foregroundStyle(quotaRingColor(pct: pct, mutedWhenHealthy: true))
        }
    }
}

private func quotaRingColor(pct: Int, mutedWhenHealthy: Bool) -> Color {
    if pct <= 10 { return AgyTheme.statusRed }
    if pct <= 25 { return AgyTheme.statusOrange }
    return mutedWhenHealthy ? AgyTheme.tertiaryText : AgyTheme.statusGreen
}

private func formatQuotaResetHint(_ resetTimeSec: Int64) -> String {
    guard resetTimeSec > 0 else { return "" }
    let nowSec = Int64(Date.now.timeIntervalSince1970)
    let diff = resetTimeSec - nowSec
    guard diff > 0 else { return "即将重置" }
    let mins = max(1, diff / 60)
    if mins < 60 { return "约 \(mins) 分钟后重置" }
    if mins < 1440 {
        let h = mins / 60
        let m = mins % 60
        return m > 0 ? "约 \(h) 小时 \(m) 分钟后重置" : "约 \(h) 小时后重置"
    }
    return "约 \(mins / 1440) 天后重置"
}
