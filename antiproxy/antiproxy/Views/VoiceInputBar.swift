import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// 悬浮收敛式双模输入岛（支持附件缩略图预览与删除、远端模型切换、快捷指令与微信手感对讲输入）
struct VoiceInputBar: View {
    @Bindable var appState: AppState
    let voiceController: VoiceInputController
    let coordinator: WebCoordinator

    @State private var isKeyboardMode: Bool = false
    @State private var draftText: String = ""
    @State private var pressStartFeedbackTrigger: Int = 0
    @State private var releaseSendFeedbackTrigger: Int = 0
    @FocusState private var isTextFieldFocused: Bool

    private let cancelSlideThreshold: CGFloat = -56

    #if os(macOS)
    private let controlHeight: CGFloat = 36
    private let outerRadius: CGFloat = 22
    private let containerPadding: CGFloat = 5
    #else
    private let controlHeight: CGFloat = 44
    private let outerRadius: CGFloat = 26
    private let containerPadding: CGFloat = 5
    #endif

    private var innerRadius: CGFloat { outerRadius - containerPadding }

    var body: some View {
        VStack(spacing: 8) {
            // 0. 附件缩略图预览条（当检测到网页已选图片/文件时自动浮现，支持点击右上角 × 删除）
            if !appState.pendingAttachments.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(Array(appState.pendingAttachments.enumerated()), id: \.element.id) { index, item in
                            attachmentThumbnailView(item: item, index: index)
                        }
                    }
                }
                .contentMargins(.horizontal, 14, for: .scrollContent)
                .scrollIndicators(.hidden)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            // 1. 极简快捷指令 + 远端模型切换微标签
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    modelSwitcherCapsule

                    ForEach(QuickSlashCommand.presets) { cmd in
                        Button {
                            handleQuickCommand(cmd)
                        } label: {
                            Text(cmd.label)
                                .font(.system(size: 12, weight: .medium, design: cmd.label.hasPrefix("/") ? .monospaced : .default))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5.5)
                                .background(.regularMaterial, in: .capsule)
                                .overlay {
                                    Capsule()
                                        .strokeBorder(.primary.opacity(0.09), lineWidth: 0.5)
                                }
                        }
                        .buttonStyle(SubtleScaleButtonStyle())
                    }

                    Button {
                        pasteFromClipboard()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "doc.on.clipboard")
                                .font(.system(size: 10.5, weight: .medium))
                            Text("粘贴")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5.5)
                        .background(.regularMaterial, in: .capsule)
                        .overlay {
                            Capsule()
                                .strokeBorder(.primary.opacity(0.09), lineWidth: 0.5)
                        }
                    }
                    .buttonStyle(SubtleScaleButtonStyle())
                }
            }
            .contentMargins(.horizontal, 14, for: .scrollContent)
            .scrollIndicators(.hidden)

            // 2. 核心一体式悬浮输入岛
            HStack(alignment: .bottom, spacing: 6) {
                Button {
                    coordinator.triggerAttachmentPicker()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: controlHeight, height: controlHeight)
                        .background(.primary.opacity(0.06), in: .rect(cornerRadius: innerRadius))
                }
                .buttonStyle(SubtleScaleButtonStyle())
                .accessibilityLabel("选择图片或文件")

                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                        isKeyboardMode.toggle()
                        isTextFieldFocused = isKeyboardMode
                    }
                } label: {
                    Image(systemName: isKeyboardMode ? "waveform" : "keyboard")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: controlHeight, height: controlHeight)
                        .background(.primary.opacity(0.06), in: .rect(cornerRadius: innerRadius))
                }
                .buttonStyle(SubtleScaleButtonStyle())
                .accessibilityLabel(isKeyboardMode ? "切换为按住说话" : "切换为键盘输入")

                if isKeyboardMode {
                    TextField("输入指令...", text: $draftText, axis: .vertical)
                        .textFieldStyle(.plain)
                        .lineLimit(1...5)
                        .focused($isTextFieldFocused)
                        .font(.system(size: 15))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 10)
                        .frame(minHeight: controlHeight)
                        .onSubmit {
                            submitDraftText()
                        }
                        #if os(macOS)
                        .onKeyPress(.return, phases: .down) { keyPress in
                            if keyPress.modifiers.contains(.shift) {
                                return .ignored
                            }
                            submitDraftText()
                            return .handled
                        }
                        #endif

                    let canSend = !draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    Button {
                        submitDraftText()
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(canSend ? Color(light: .white, dark: .black) : .secondary.opacity(0.45))
                            .frame(width: controlHeight, height: controlHeight)
                            .background(
                                canSend ? Color.primary : Color.primary.opacity(0.06),
                                in: .rect(cornerRadius: innerRadius)
                            )
                    }
                    .buttonStyle(SubtleScaleButtonStyle())
                    .disabled(!canSend)
                    .accessibilityLabel("发送消息")
                } else {
                    holdToTalkSurface
                }
            }
            .padding(containerPadding)
            .background(.ultraThickMaterial, in: .rect(cornerRadius: outerRadius))
            .overlay {
                RoundedRectangle(cornerRadius: outerRadius, style: .continuous)
                    .strokeBorder(
                        voiceController.isRecording
                            ? (voiceController.isCancellingBySlideUp ? Color.red.opacity(0.45) : Color.primary.opacity(0.28))
                            : Color.primary.opacity(0.12),
                        lineWidth: 0.75
                    )
            }
            .shadow(color: .black.opacity(0.08), radius: 18, x: 0, y: 6)
            .padding(.horizontal, 12)
        }
        .frame(maxWidth: 660)
        .padding(.bottom, 6)
        .animation(.spring(response: 0.25, dampingFraction: 0.84), value: appState.pendingAttachments)
        .sensoryFeedback(.impact(weight: .medium), trigger: pressStartFeedbackTrigger)
        .sensoryFeedback(.warning, trigger: voiceController.isCancellingBySlideUp) { _, isCancelling in
            isCancelling
        }
        .sensoryFeedback(.success, trigger: releaseSendFeedbackTrigger)
        .onChange(of: voiceController.errorMessage) {
            if let err = voiceController.errorMessage {
                appState.showToast(err)
            }
        }
    }

    // MARK: - 附件缩略图预览与删除卡片

    private func attachmentThumbnailView(item: RemoteAttachment, index: Int) -> some View {
        ZStack(alignment: .topTrailing) {
            Group {
                if let dataURL = item.thumbnailDataURL, let img = decodeDataURLImage(dataURL) {
                    img
                        .resizable()
                        .scaledToFill()
                } else {
                    VStack(spacing: 4) {
                        Image(systemName: item.isImage ? "photo" : "doc")
                            .font(.system(size: 16))
                            .foregroundStyle(.secondary)
                        Text(item.name)
                            .font(.system(size: 9))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.regularMaterial)
                }
            }
            .frame(width: 56, height: 56)
            .clipShape(.rect(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(.primary.opacity(0.14), lineWidth: 0.6)
            }

            Button {
                coordinator.removeAttachment(at: index)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 18, height: 18)
                    .background(Color.black.opacity(0.75), in: .circle)
                    .overlay {
                        Circle().strokeBorder(.white.opacity(0.3), lineWidth: 0.5)
                    }
            }
            .offset(x: 5, y: -5)
            .accessibilityLabel("移除附件")
        }
        .padding(.top, 6)
        .padding(.trailing, 5)
    }

    // MARK: - 模型切换胶囊菜单

    private var modelSwitcherCapsule: some View {
        let modelOptions = appState.availableModels.isEmpty ? defaultFallbackModels : appState.availableModels
        let displayModel = appState.activeModelName.isEmpty ? "模型" : shortenModelName(appState.activeModelName)

        return Menu {
            Section("选择远端对话模型") {
                ForEach(modelOptions, id: \.self) { option in
                    Button {
                        appState.activeModelName = option
                        coordinator.selectModel(option)
                    } label: {
                        if option == appState.activeModelName {
                            Label(option, systemImage: "checkmark")
                        } else {
                            Text(option)
                        }
                    }
                }
            }

            Section {
                Button {
                    coordinator.refreshModelOptions()
                } label: {
                    Label("刷新网页可用模型列表", systemImage: "arrow.clockwise")
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "sparkles")
                    .font(.system(size: 10.5, weight: .medium))
                Text(displayModel)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(.tertiary)
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 11)
            .padding(.vertical, 5.5)
            .background(.regularMaterial, in: .capsule)
            .overlay {
                Capsule()
                    .strokeBorder(.primary.opacity(0.14), lineWidth: 0.6)
            }
        }
    }

    private var defaultFallbackModels: [String] {
        [
            "Gemini 4 Hydrogen Medium",
            "Gemini 4 Carbon High",
            "Gemini 4 Flash",
            "Gemini 4 Pro"
        ]
    }

    private func shortenModelName(_ raw: String) -> String {
        raw.replacingOccurrences(of: "Gemini 4 ", with: "")
    }

    private func decodeDataURLImage(_ dataURL: String) -> Image? {
        guard let comma = dataURL.firstIndex(of: ",") else { return nil }
        let base64 = String(dataURL[dataURL.index(after: comma)...])
        guard let data = Data(base64Encoded: base64) else { return nil }
        #if canImport(UIKit)
        guard let uiImage = UIImage(data: data) else { return nil }
        return Image(uiImage: uiImage)
        #elseif canImport(AppKit)
        guard let nsImage = NSImage(data: data) else { return nil }
        return Image(nsImage: nsImage)
        #else
        return nil
        #endif
    }

    // MARK: - 微信级按住说话触控条

    private var holdToTalkSurface: some View {
        let recording = voiceController.isRecording
        let cancelling = voiceController.isCancellingBySlideUp

        return HStack(spacing: 8) {
            Spacer(minLength: 0)

            Image(systemName: recording ? (cancelling ? "arrow.uturn.backward" : "waveform") : "mic.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(recording ? Color(light: .white, dark: .black) : .primary)

            Text(holdButtonTitle)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(recording ? Color(light: .white, dark: .black) : .primary)
                .lineLimit(1)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        .frame(height: controlHeight)
        .background(
            holdSurfaceFill(recording: recording, cancelling: cancelling),
            in: .rect(cornerRadius: innerRadius)
        )
        .contentShape(.rect(cornerRadius: innerRadius))
        .scaleEffect(recording ? 0.985 : 1.0)
        .animation(.spring(response: 0.2, dampingFraction: 0.8), value: recording)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if !voiceController.isRecording {
                        pressStartFeedbackTrigger += 1
                        Task {
                            await voiceController.startHoldToTalk()
                        }
                    } else {
                        let shouldCancel = value.translation.height < cancelSlideThreshold
                        if voiceController.isCancellingBySlideUp != shouldCancel {
                            voiceController.isCancellingBySlideUp = shouldCancel
                        }
                    }
                }
                .onEnded { value in
                    let cancelled = value.translation.height < cancelSlideThreshold
                    if let recognized = voiceController.finishHoldToTalk(cancelled: cancelled) {
                        releaseSendFeedbackTrigger += 1
                        if appState.autoSendOnVoiceRelease {
                            coordinator.sendMessageToRemote(recognized, autoSubmit: true)
                        } else {
                            draftText = recognized
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                                isKeyboardMode = true
                                isTextFieldFocused = true
                            }
                        }
                    } else if cancelled {
                        appState.showToast("已取消语音发送")
                    }
                }
        )
    }

    private func holdSurfaceFill(recording: Bool, cancelling: Bool) -> Color {
        if !recording {
            return Color.primary.opacity(0.05)
        }
        return cancelling ? Color.red : Color.primary
    }

    private var holdButtonTitle: String {
        if !voiceController.isRecording {
            return "按住 说话"
        }
        return voiceController.isCancellingBySlideUp ? "松开取消发送" : "松开 立即发送"
    }

    private func submitDraftText() {
        let trimmed = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        coordinator.sendMessageToRemote(trimmed, autoSubmit: true)
        draftText = ""
        releaseSendFeedbackTrigger += 1
    }

    private func handleQuickCommand(_ cmd: QuickSlashCommand) {
        if cmd.autoSubmit {
            coordinator.sendMessageToRemote(cmd.commandText, autoSubmit: true)
            releaseSendFeedbackTrigger += 1
        } else {
            draftText = cmd.commandText
            withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                isKeyboardMode = true
                isTextFieldFocused = true
            }
        }
    }

    private func pasteFromClipboard() {
        #if canImport(UIKit)
        let clipboardText = UIPasteboard.general.string
        #elseif canImport(AppKit)
        let clipboardText = NSPasteboard.general.string(forType: .string)
        #else
        let clipboardText: String? = nil
        #endif

        guard let str = clipboardText, !str.isEmpty else {
            appState.showToast("剪贴板为空")
            return
        }
        draftText = draftText.isEmpty ? str : "\(draftText)\n\(str)"
        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
            isKeyboardMode = true
            isTextFieldFocused = true
        }
    }
}

extension Color {
    init(light: Color, dark: Color) {
        #if canImport(UIKit)
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light)
        })
        #elseif canImport(AppKit)
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return isDark ? NSColor(dark) : NSColor(light)
        })
        #endif
    }
}

struct SubtleScaleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1.0)
            .opacity(configuration.isPressed ? 0.86 : 1.0)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}
