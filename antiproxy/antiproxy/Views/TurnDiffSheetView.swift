import SwiftUI

// MARK: - 独立可测行级 LCS Diff 引擎

nonisolated enum DiffLineKind: Equatable, Sendable {
    case same
    case add
    case del
    case info
}

nonisolated struct DiffRenderLine: Equatable, Sendable {
    let prefix: String
    let text: String
    let kind: DiffLineKind
}

nonisolated enum LineDiffEngine {
    static let maxDiffCellBudget: Int = 60_000

    static func computeDiffLines(
        originalContents: String,
        modifiedContents: String,
        contextLines: Int = 2
    ) -> [DiffRenderLine] {
        let oldLines = splitLines(originalContents)
        let newLines = splitLines(modifiedContents)

        if oldLines.count * newLines.count > maxDiffCellBudget {
            var fallback: [DiffRenderLine] = [
                DiffRenderLine(
                    prefix: "!",
                    text: "文件较大（原 \(oldLines.count) 行 -> 新 \(newLines.count) 行），展示修改后前 80 行预览：",
                    kind: .info
                )
            ]
            for line in newLines.prefix(80) {
                fallback.append(DiffRenderLine(prefix: "+", text: line, kind: .add))
            }
            return fallback
        }

        let m = oldLines.count
        let n = newLines.count
        let cols = n + 1
        var dp = [Int](repeating: 0, count: (m + 1) * cols)

        if m > 0 && n > 0 {
            for i in stride(from: m - 1, through: 0, by: -1) {
                for j in stride(from: n - 1, through: 0, by: -1) {
                    if oldLines[i] == newLines[j] {
                        dp[i * cols + j] = dp[(i + 1) * cols + (j + 1)] + 1
                    } else {
                        dp[i * cols + j] = max(dp[(i + 1) * cols + j], dp[i * cols + (j + 1)])
                    }
                }
            }
        }

        var raw: [DiffRenderLine] = []
        raw.reserveCapacity(m + n)
        var i = 0
        var j = 0
        while i < m && j < n {
            if oldLines[i] == newLines[j] {
                raw.append(DiffRenderLine(prefix: " ", text: oldLines[i], kind: .same))
                i += 1
                j += 1
            } else if dp[(i + 1) * cols + j] >= dp[i * cols + (j + 1)] {
                raw.append(DiffRenderLine(prefix: "-", text: oldLines[i], kind: .del))
                i += 1
            } else {
                raw.append(DiffRenderLine(prefix: "+", text: newLines[j], kind: .add))
                j += 1
            }
        }
        while i < m {
            raw.append(DiffRenderLine(prefix: "-", text: oldLines[i], kind: .del))
            i += 1
        }
        while j < n {
            raw.append(DiffRenderLine(prefix: "+", text: newLines[j], kind: .add))
            j += 1
        }

        guard !raw.isEmpty else { return [] }
        var keep = [Bool](repeating: false, count: raw.count)
        for k in raw.indices where raw[k].kind == .add || raw[k].kind == .del {
            let s = max(0, k - contextLines)
            let e = min(raw.count - 1, k + contextLines)
            for p in s...e {
                keep[p] = true
            }
        }

        // 若完全没有改动行，返回紧凑前几行提示
        if !keep.contains(true) {
            return Array(raw.prefix(20))
        }

        var compact: [DiffRenderLine] = []
        var skipping = false
        for k in raw.indices {
            if keep[k] {
                skipping = false
                compact.append(raw[k])
            } else if !skipping {
                skipping = true
                compact.append(DiffRenderLine(prefix: "...", text: "（省略未变更行）", kind: .info))
            }
        }
        return compact
    }

    private static func splitLines(_ text: String) -> [String] {
        guard !text.isEmpty else { return [] }
        return text
            .replacing("\r\n", with: "\n")
            .replacing("\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
    }
}

// MARK: - TurnDiff Sheet 视图

struct TurnDiffSheetView: View {
    let controller: RemoteWorkspaceController
    let onDismiss: () -> Void
    @State private var expandedFileKeys: Set<String> = []
    @State private var hasInitializedDefaultExpand: Bool = false

    var body: some View {
        NavigationStack {
            Group {
                if controller.isLoadingDiff {
                    VStack(spacing: 12) {
                        AgentLoadingIndicator(size: 24, color: AgyTheme.primaryText)
                        Text("正在从远程计算机拉取代码变更...")
                            .font(.subheadline)
                            .foregroundStyle(AgyTheme.secondaryText)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let diffData = controller.activeDiffData, !diffData.files.isEmpty {
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            statsSummaryBanner(diffData)
                            ForEach(Array(diffData.files.enumerated()), id: \.offset) { index, file in
                                TurnDiffFileCard(
                                    file: file,
                                    isExpanded: isExpanded(file, index: index),
                                    onToggle: { toggleExpand(file, index: index) },
                                    onOpenFile: {
                                        onDismiss()
                                        controller.openFilePreview(rawUrl: file.fileUri)
                                    }
                                )
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }
                    .onAppear {
                        if !hasInitializedDefaultExpand, let first = diffData.files.first {
                            hasInitializedDefaultExpand = true
                            expandedFileKeys.insert(first.id)
                        }
                    }
                } else {
                    ContentUnavailableView {
                        Label("暂无文件变更", systemImage: "doc.text")
                    } description: {
                        Text("当前步骤未包含可展示的文件修改差异")
                    }
                }
            }
            .navigationTitle("代码变更详情")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { onDismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func statsSummaryBanner(_ diff: TurnDiffData) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "doc.on.doc")
                .foregroundStyle(AgyTheme.secondaryText)
            Text("\(diff.files.count) 个文件")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(AgyTheme.primaryText)
            Spacer()
            Text("+\(diff.totalAdditions)")
                .font(.caption.monospaced().weight(.semibold))
                .foregroundStyle(AgyTheme.statusGreen)
            Text("-\(diff.totalDeletions)")
                .font(.caption.monospaced().weight(.semibold))
                .foregroundStyle(AgyTheme.statusRed)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(AgyTheme.surfaceGroup, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(AgyTheme.border, lineWidth: 0.5)
        )
    }

    private func isExpanded(_ file: TurnFileDiff, index: Int) -> Bool {
        if hasInitializedDefaultExpand {
            return expandedFileKeys.contains(file.id)
        }
        return index == 0
    }

    private func toggleExpand(_ file: TurnFileDiff, index: Int) {
        if !hasInitializedDefaultExpand {
            hasInitializedDefaultExpand = true
            if index != 0 {
                expandedFileKeys.insert(file.id)
                return
            }
        }
        if expandedFileKeys.contains(file.id) {
            expandedFileKeys.remove(file.id)
        } else {
            expandedFileKeys.insert(file.id)
        }
    }
}

private struct TurnDiffFileCard: View {
    let file: TurnFileDiff
    let isExpanded: Bool
    let onToggle: () -> Void
    let onOpenFile: () -> Void

    var body: some View {
        let lines = LineDiffEngine.computeDiffLines(
            originalContents: file.originalContents,
            modifiedContents: file.modifiedContents
        )

        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button(action: onToggle) {
                    HStack(spacing: 8) {
                        Image(systemName: "doc.text")
                            .font(.subheadline)
                            .foregroundStyle(AgyTheme.secondaryText)
                        Text(file.displayPath)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(AgyTheme.primaryText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Text("+\(file.additions)")
                            .font(.caption.monospaced().weight(.semibold))
                            .foregroundStyle(AgyTheme.statusGreen)
                        Text("-\(file.deletions)")
                            .font(.caption.monospaced().weight(.semibold))
                            .foregroundStyle(AgyTheme.statusRed)
                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(AgyTheme.tertiaryText)
                            .rotationEffect(.degrees(isExpanded ? 180 : 0))
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)

                if !file.fileUri.isEmpty {
                    Button(action: onOpenFile) {
                        Image(systemName: "arrow.up.right.square")
                            .font(.caption)
                            .foregroundStyle(AgyTheme.brandAccent)
                            .padding(6)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("预览完整文件")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            if isExpanded {
                Divider().overlay(AgyTheme.divider)
                ScrollView(.horizontal) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                            Text("\(line.prefix) \(line.text)")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(lineColor(line.kind))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 2.5)
                                .background(lineBg(line.kind))
                        }
                    }
                    .textSelection(.enabled)
                    .padding(.vertical, 6)
                }
            }
        }
        .background(AgyTheme.surfaceGroup, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(AgyTheme.border, lineWidth: 0.5)
        )
    }

    private func lineColor(_ kind: DiffLineKind) -> Color {
        switch kind {
        case .add: AgyTheme.statusGreen
        case .del: AgyTheme.statusRed
        case .info: AgyTheme.tertiaryText
        case .same: AgyTheme.primaryText
        }
    }

    private func lineBg(_ kind: DiffLineKind) -> Color {
        switch kind {
        case .add: AgyTheme.diffAddBackground
        case .del: AgyTheme.diffDelBackground
        case .info, .same: .clear
        }
    }
}
