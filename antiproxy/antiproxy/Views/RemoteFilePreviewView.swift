import SwiftUI

/// 远端代码、Markdown、图片与目录内置预览弹窗（支持面包屑历史回退、行号锚点高亮与软换行切换）
struct RemoteFilePreviewView: View {
    let controller: RemoteWorkspaceController

    @State private var showRawMarkdown: Bool = false
    @State private var softWrap: Bool = false
    @State private var savingImage: Bool = false

    var body: some View {
        let state = controller.filePreviewState
        let link = state.link

        VStack(spacing: 0) {
            headerBar(state: state, link: link)
            Divider().overlay(AgyTheme.divider)
            contentArea(state: state, link: link)
        }
        .background(AgyTheme.pageBackground)
        .onChange(of: state.link?.cleanUri) { _, _ in
            showRawMarkdown = false
        }
    }

    private func headerBar(state: RemoteFilePreviewState, link: ParsedFileLink?) -> some View {
        HStack(spacing: 10) {
            if !state.historyStack.isEmpty {
                Button {
                    controller.navigateBackFilePreview()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.body.weight(.medium))
                        .foregroundStyle(AgyTheme.primaryText)
                        .frame(width: 32, height: 32)
                        .background(AgyTheme.surfaceElevated, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("返回上一文件")
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(link?.fileName ?? "文件预览")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AgyTheme.primaryText)
                        .lineLimit(1)
                    if let sLine = link?.startLine {
                        let rangeText = if let eLine = link?.endLine, eLine != sLine {
                            "#L\(sLine)-\(eLine)"
                        } else {
                            "#L\(sLine)"
                        }
                        Text(rangeText)
                            .font(.caption2.monospaced().weight(.medium))
                            .foregroundStyle(AgyTheme.brandAccent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(AgyTheme.brandAccentSoft, in: Capsule())
                    }
                }
                HStack(spacing: 6) {
                    Text(link?.displayPath ?? "")
                        .font(.caption2)
                        .foregroundStyle(AgyTheme.tertiaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if state.sizeBytes > 0 {
                        Text("· \(formatReadableFileSize(state.sizeBytes))")
                            .font(.caption2)
                            .foregroundStyle(AgyTheme.tertiaryText)
                    }
                }
            }

            Spacer()

            HStack(spacing: 6) {
                if !state.isLoading && state.errorMessage == nil && state.kind == .markdown {
                    Button {
                        showRawMarkdown.toggle()
                    } label: {
                        Image(systemName: showRawMarkdown ? "doc.richtext" : "chevron.left.forwardslash.chevron.right")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(showRawMarkdown ? AgyTheme.brandAccent : AgyTheme.secondaryText)
                            .frame(width: 30, height: 30)
                            .background(showRawMarkdown ? AgyTheme.brandAccentSoft : AgyTheme.surfaceElevated, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(showRawMarkdown ? "查看渲染效果" : "查看 Markdown 源码")
                }

                if !state.isLoading && state.errorMessage == nil &&
                    (state.kind == .text || (state.kind == .markdown && showRawMarkdown)) {
                    Button {
                        softWrap.toggle()
                    } label: {
                        Image(systemName: "text.alignleft")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(softWrap ? AgyTheme.brandAccent : AgyTheme.secondaryText)
                            .frame(width: 30, height: 30)
                            .background(softWrap ? AgyTheme.brandAccentSoft : AgyTheme.surfaceElevated, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(softWrap ? "关闭自动换行" : "开启自动换行")
                }

                if !state.isLoading && state.errorMessage == nil && state.kind == .image, let rawBytes = state.rawBytes {
                    Button {
                        guard !savingImage else { return }
                        savingImage = true
                        Task {
                            let ok = await AgyMediaSaver.saveImage(rawBytes, fileName: link?.fileName ?? "image.png")
                            savingImage = false
                            controller.appState.showToast(ok ? "已保存图片" : "保存失败")
                        }
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(AgyTheme.secondaryText)
                            .frame(width: 30, height: 30)
                            .background(AgyTheme.surfaceElevated, in: Circle())
                    }
                    .buttonStyle(.plain)
                }

                if let path = link?.displayPath, !path.isEmpty {
                    Button {
                        if AgyClipboard.copy(path) {
                            AgyHaptics.light()
                            controller.appState.showToast("已复制路径")
                        }
                    } label: {
                        Image(systemName: "link")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(AgyTheme.secondaryText)
                            .frame(width: 30, height: 30)
                            .background(AgyTheme.surfaceElevated, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("复制文件路径")
                }

                if !state.isLoading && state.errorMessage == nil && !state.textContent.isEmpty {
                    Button {
                        if AgyClipboard.copy(state.textContent) {
                            AgyHaptics.light()
                            controller.appState.showToast("已复制文件内容")
                        }
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(AgyTheme.secondaryText)
                            .frame(width: 30, height: 30)
                            .background(AgyTheme.surfaceElevated, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("复制文件内容")
                }

                Button {
                    controller.closeFilePreview()
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AgyTheme.primaryText)
                        .frame(width: 30, height: 30)
                        .background(AgyTheme.surfaceElevated, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭预览")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private func contentArea(state: RemoteFilePreviewState, link: ParsedFileLink?) -> some View {
        if state.isLoading {
            VStack(spacing: 12) {
                AgentLoadingIndicator(size: 24, color: AgyTheme.primaryText)
                Text("正在从远程主机读取文件...")
                    .font(.subheadline)
                    .foregroundStyle(AgyTheme.secondaryText)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let err = state.errorMessage {
            ContentUnavailableView {
                Label("无法读取文件", systemImage: "exclamationmark.triangle")
            } description: {
                Text(err)
            } actions: {
                Button("重新尝试") {
                    controller.retryFilePreview()
                }
                .buttonStyle(.borderedProminent)
            }
        } else {
            switch state.kind {
            case .directory:
                ContentUnavailableView {
                    Label("这是一个文件夹", systemImage: "folder")
                } description: {
                    Text(link?.displayPath ?? "")
                }

            case .binary:
                ContentUnavailableView {
                    Label("二进制文件暂不支持文本预览", systemImage: "doc.zipper")
                } description: {
                    Text("\(state.mimeType) · \(formatReadableFileSize(state.sizeBytes))")
                }

            case .image:
                if let rawBytes = state.rawBytes,
                   let img = AgyImageDecoder.decodeImage(from: rawBytes, maxPixelSize: 2048) {
                    ScrollView([.horizontal, .vertical]) {
                        img
                            .resizable()
                            .scaledToFit()
                            .padding(16)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ContentUnavailableView("无法解码图像内容", systemImage: "photo")
                }

            case .markdown where !showRawMarkdown:
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if state.truncated {
                            truncatedBanner
                        }
                        MarkdownContentView(
                            markdown: state.textContent,
                            onOpenFile: { nextUrl in
                                controller.openFilePreview(rawUrl: nextUrl, pushHistory: true)
                            }
                        )
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                }

            case .markdown, .text:
                CodePreviewPaneView(
                    code: state.textContent,
                    language: inferCodeLanguageFromFileName(link?.fileName ?? ""),
                    startLine: link?.startLine,
                    endLine: link?.endLine,
                    truncated: state.truncated,
                    softWrap: softWrap,
                    scrollKey: link?.rawUrl ?? ""
                )
            }
        }
    }

    private var truncatedBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle")
                .foregroundStyle(AgyTheme.statusOrange)
            Text("文件较大，仅加载前段内容供快速浏览")
                .font(.caption)
                .foregroundStyle(AgyTheme.secondaryText)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AgyTheme.statusOrange.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct CodePreviewPaneView: View {
    let code: String
    let language: String
    let startLine: Int?
    let endLine: Int?
    let truncated: Bool
    let softWrap: Bool
    let scrollKey: String

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let lines: [String] = code.isEmpty
            ? [""]
            : code.split(separator: "\n", omittingEmptySubsequences: false)
                .map { String($0).trimmingCharacters(in: CharacterSet(charactersIn: "\r")) }
        let digits = min(5, max(2, String(max(1, lines.count)).count))
        let gutterWidth = CGFloat(18 + digits * 8)
        let hlStart = startLine.map { min(lines.count, max(1, $0)) }
        let hlEnd = endLine.map { min(lines.count, max(hlStart ?? 1, $0)) } ?? hlStart
        let isDark = colorScheme == .dark

        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if truncated {
                        Text("注意：文件内容已截断（仅展示前 1.5MB）")
                            .font(.caption)
                            .foregroundStyle(AgyTheme.statusOrange)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                    }

                    if softWrap {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(lines.indices, id: \.self) { idx in
                                codeLineRow(
                                    lineNo: idx + 1,
                                    rawLine: lines[idx],
                                    gutterWidth: gutterWidth,
                                    hlStart: hlStart,
                                    hlEnd: hlEnd,
                                    isDark: isDark
                                )
                                .id(idx + 1)
                            }
                        }
                    } else {
                        ScrollView(.horizontal) {
                            LazyVStack(alignment: .leading, spacing: 0) {
                                ForEach(lines.indices, id: \.self) { idx in
                                    codeLineRow(
                                        lineNo: idx + 1,
                                        rawLine: lines[idx],
                                        gutterWidth: gutterWidth,
                                        hlStart: hlStart,
                                        hlEnd: hlEnd,
                                        isDark: isDark
                                    )
                                    .id(idx + 1)
                                }
                            }
                            .frame(minWidth: 320, alignment: .leading)
                        }
                    }
                }
                .textSelection(.enabled)
                .padding(.vertical, 8)
            }
            .onAppear {
                if let hlStart, hlStart > 1 {
                    let target = max(1, hlStart - 4)
                    DispatchQueue.main.async {
                        proxy.scrollTo(target, anchor: .top)
                    }
                }
            }
            .onChange(of: scrollKey) { _, _ in
                if let hlStart, hlStart > 1 {
                    proxy.scrollTo(max(1, hlStart - 4), anchor: .top)
                }
            }
        }
    }

    private func codeLineRow(
        lineNo: Int,
        rawLine: String,
        gutterWidth: CGFloat,
        hlStart: Int?,
        hlEnd: Int?,
        isDark: Bool
    ) -> some View {
        let inRange = if let hlStart, let hlEnd {
            (hlStart...hlEnd).contains(lineNo)
        } else {
            false
        }
        let highlighted = MarkdownCodeHighlighter.highlight(code: rawLine, lang: language, isDark: isDark)

        return HStack(alignment: .top, spacing: 0) {
            HStack(spacing: 4) {
                Rectangle()
                    .fill(inRange ? AgyTheme.brandAccent : .clear)
                    .frame(width: 2.5, height: 20)
                Spacer(minLength: 0)
                Text("\(lineNo)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(inRange ? AgyTheme.brandAccent : AgyTheme.tertiaryText)
                    .padding(.trailing, 8)
            }
            .frame(width: gutterWidth)
            .background(inRange ? AgyTheme.brandAccentSoft : AgyTheme.sheetBackground)

            Text(highlighted)
                .font(.system(size: 12.5, design: .monospaced))
                .foregroundStyle(AgyTheme.primaryText)
                .lineLimit(softWrap ? nil : 1)
                .fixedSize(horizontal: !softWrap, vertical: true)
                .padding(.horizontal, 10)
                .padding(.vertical, 2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(inRange ? AgyTheme.brandAccentSoft : .clear)
    }
}
