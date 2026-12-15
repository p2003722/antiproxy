import SwiftUI

/// 全屏图片附件预览器（支持缩放、多图切换、自动拉取原图字节与保存相册）
struct ImageAttachmentsViewerView: View {
    let attachments: [StepAttachmentInfo]
    let initialIndex: Int
    let controller: RemoteWorkspaceController
    let onDismiss: () -> Void

    @State private var currentIndex: Int
    @State private var saving: Bool = false

    init(
        attachments: [StepAttachmentInfo],
        initialIndex: Int,
        controller: RemoteWorkspaceController,
        onDismiss: @escaping () -> Void
    ) {
        self.attachments = attachments
        self.initialIndex = initialIndex
        self.controller = controller
        self.onDismiss = onDismiss
        let safeIdx = min(max(0, initialIndex), max(0, attachments.count - 1))
        _currentIndex = State(initialValue: safeIdx)
    }

    var body: some View {
        let imageItems = attachments.filter { $0.isImage }
        let safeCount = imageItems.count
        let clampedIndex = min(max(0, currentIndex), max(0, safeCount - 1))
        let activeAtt = clampedIndex < safeCount ? imageItems[clampedIndex] : nil

        ZStack {
            Color.black.ignoresSafeArea()

            if safeCount > 0 {
                #if os(iOS)
                TabView(selection: $currentIndex) {
                    ForEach(Array(imageItems.enumerated()), id: \.offset) { idx, att in
                        ZoomableAttachmentPage(att: att, controller: controller)
                            .tag(idx)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: safeCount > 1 ? .automatic : .never))
                #else
                if let activeAtt {
                    ZoomableAttachmentPage(att: activeAtt, controller: controller)
                }
                #endif
            } else {
                Text("暂无可预览的图片")
                    .foregroundStyle(.white.opacity(0.75))
            }

            VStack {
                HStack(spacing: 12) {
                    Button {
                        onDismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(.white.opacity(0.16), in: Circle())
                    }
                    .buttonStyle(.plain)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(activeAtt?.displayName ?? "图片预览")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        if safeCount > 1 {
                            Text("\(clampedIndex + 1) / \(safeCount)")
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.7))
                        }
                    }

                    Spacer()

                    #if os(macOS)
                    if safeCount > 1 {
                        HStack(spacing: 6) {
                            Button {
                                currentIndex = max(0, clampedIndex - 1)
                            } label: {
                                Image(systemName: "chevron.left")
                                    .foregroundStyle(.white)
                                    .frame(width: 32, height: 32)
                                    .background(.white.opacity(0.14), in: Circle())
                            }
                            .buttonStyle(.plain)
                            .disabled(clampedIndex <= 0)

                            Button {
                                currentIndex = min(safeCount - 1, clampedIndex + 1)
                            } label: {
                                Image(systemName: "chevron.right")
                                    .foregroundStyle(.white)
                                    .frame(width: 32, height: 32)
                                    .background(.white.opacity(0.14), in: Circle())
                            }
                            .buttonStyle(.plain)
                            .disabled(clampedIndex >= safeCount - 1)
                        }
                    }
                    #endif

                    if let activeAtt, let bytes = resolveBytes(for: activeAtt) {
                        Button {
                            guard !saving else { return }
                            saving = true
                            Task {
                                let ok = await AgyMediaSaver.saveImage(bytes, fileName: activeAtt.displayName)
                                saving = false
                                #if os(macOS)
                                controller.appState.showToast(ok ? "已保存至下载目录" : "保存图片失败")
                                #else
                                controller.appState.showToast(ok ? "已保存到系统相册" : "保存失败，请检查相册写入权限")
                                #endif
                            }
                        } label: {
                            Group {
                                if saving {
                                    ProgressView().tint(.white)
                                } else {
                                    Image(systemName: "square.and.arrow.down")
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(.white)
                                }
                            }
                            .frame(width: 36, height: 36)
                            .background(.white.opacity(0.16), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("保存图片")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 10)
                .background(
                    LinearGradient(
                        colors: [.black.opacity(0.72), .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .ignoresSafeArea(edges: .top)
                )

                Spacer()
            }
        }
    }

    private func resolveBytes(for att: StepAttachmentInfo) -> Data? {
        if !att.uri.isEmpty, let cached = controller.getCachedAttachmentBytes(att.uri) {
            return cached
        }
        return AgyImageDecoder.decodeDataURLBytes(att.thumbnailDataURL)
    }
}

private struct ZoomableAttachmentPage: View {
    let att: StepAttachmentInfo
    let controller: RemoteWorkspaceController

    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    @State private var loadingOriginal: Bool = false

    var body: some View {
        let _ = controller.attachmentCacheVersion
        let rawBytes = (!att.uri.isEmpty ? controller.getCachedAttachmentBytes(att.uri) : nil)
            ?? AgyImageDecoder.decodeDataURLBytes(att.thumbnailDataURL)

        ZStack {
            if let rawBytes, let decoded = AgyImageDecoder.decodeImage(from: rawBytes, maxPixelSize: 2048) {
                decoded
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(scale)
                    .offset(offset)
                    .gesture(
                        MagnifyGesture()
                            .onChanged { value in
                                scale = min(4.0, max(1.0, lastScale * value.magnification))
                            }
                            .onEnded { _ in
                                lastScale = scale
                                if scale <= 1.02 {
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                                        scale = 1.0
                                        lastScale = 1.0
                                        offset = .zero
                                        lastOffset = .zero
                                    }
                                }
                            }
                    )
                    .simultaneousGesture(
                        DragGesture(minimumDistance: scale > 1.05 ? 4 : 9999)
                            .onChanged { value in
                                offset = CGSize(
                                    width: lastOffset.width + value.translation.width,
                                    height: lastOffset.height + value.translation.height
                                )
                            }
                            .onEnded { _ in
                                lastOffset = offset
                            }
                    )
                    .onTapGesture(count: 2) {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                            if scale > 1.05 {
                                scale = 1.0
                                lastScale = 1.0
                                offset = .zero
                                lastOffset = .zero
                            } else {
                                scale = 2.0
                                lastScale = 2.0
                            }
                        }
                    }
            } else {
                VStack(spacing: 12) {
                    if loadingOriginal {
                        AgentLoadingIndicator(size: 24, color: .white)
                        Text("正在加载原图...")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.75))
                    } else {
                        Image(systemName: "photo")
                            .font(.largeTitle)
                            .foregroundStyle(.white.opacity(0.5))
                        Text("图片暂未缓存")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.75))
                        if !att.uri.isEmpty {
                            Button("重新加载") {
                                Task {
                                    loadingOriginal = true
                                    _ = await controller.loadRemoteAttachmentBytes(uri: att.uri, userInitiated: true)
                                    loadingOriginal = false
                                }
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: att.uri) {
            guard !att.uri.isEmpty, controller.getCachedAttachmentBytes(att.uri) == nil else { return }
            loadingOriginal = true
            _ = await controller.loadRemoteAttachmentBytes(uri: att.uri, userInitiated: true)
            loadingOriginal = false
        }
    }
}
