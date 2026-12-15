import SwiftUI

/// WorkBuddy 同款一体式液态玻璃圆角输入舱（内部集成：待发附件缩略图 + 输入/按住说话区 + 声波/模型/+附件/发送停止底部工具行）
struct VoiceInputBar: View {
    let appState: AppState
    let coordinator: WebCoordinator
    var remoteController: RemoteWorkspaceController? = nil
    let voiceController: VoiceInputController
    var onOpenModelPicker: () -> Void = {}
    var onOpenAttachmentPicker: () -> Void = {}
    var onAfterSend: () -> Void = {}

    @State private var draftText: String = ""
    @State private var isVoiceHoldMode: Bool = false
    @State private var isHoldBarRecording: Bool = false
    @State private var isDraftLongPressRecording: Bool = false
    @FocusState private var isTextFieldFocused: Bool

    private var isNativeActive: Bool {
        appState.useNativeWorkspace && remoteController != nil
    }

    private var hasTextDraft: Bool {
        !draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var attachmentCount: Int {
        if let rc = remoteController, isNativeActive {
            return rc.pendingAttachments.count
        }
        return appState.pendingAttachments.count
    }

    private var canSend: Bool {
        if isVoiceHoldMode { return false }
        if let rc = remoteController, isNativeActive, rc.isSending {
            return false
        }
        return hasTextDraft || attachmentCount > 0
    }

    private var modelBadgeText: String {
        if let rc = remoteController, isNativeActive {
            return formatCompactModelBadge(
                selectedSelection: rc.selectedModelSelection,
                selectedModel: rc.selectedModel,
                families: rc.modelFamilies,
                fallbackName: appState.activeModelName
            )
        }
        return appState.activeModelName.isEmpty ? "选择模型" : appState.activeModelName
    }

    private var speechRecognitionEnabled: Bool {
        appState.voiceRecognitionEngine != .audioClip
    }

    private var cardGlassTint: Color {
        if voiceController.isRecording && voiceController.isCancellingBySlideUp {
            return Color(light: Color(hex: 0xFEECEE, alpha: 0.86), dark: Color(hex: 0x3A1D22, alpha: 0.84))
        }
        if voiceController.isRecording {
            return Color(light: Color(hex: 0xEEF4FF, alpha: 0.86), dark: Color(hex: 0x1B2740, alpha: 0.84))
        }
        return AgyTheme.composerGlassTint
    }

    private var activeBorderColor: Color? {
        if voiceController.isRecording && voiceController.isCancellingBySlideUp {
            return AgyTheme.statusRed.copyAlpha(0.65)
        }
        if voiceController.isRecording {
            return AgyTheme.brandAccent.copyAlpha(0.65)
        }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            workBuddyComposerCard
        }
        .padding(.horizontal, 14)
        .padding(.top, 4)
        .padding(.bottom, 8)
        .background {
            if isTextFieldFocused {
                AgyTheme.pageBackground.ignoresSafeArea(edges: .bottom)
            }
        }
        .onChange(of: remoteController?.draftPrefillRequest?.nonce) { _, _ in
            guard let req = remoteController?.draftPrefillRequest else { return }
            isVoiceHoldMode = false
            draftText = req.text
            isTextFieldFocused = true
            remoteController?.consumeDraftPrefill(nonce: req.nonce)
        }
    }

    // MARK: - WorkBuddy 一体式液态玻璃输入舱

    private var workBuddyComposerCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            // 1. 卡片内置待发附件缩略图区（不再飘在卡片外部透字）
            if attachmentCount > 0 {
                pendingAttachmentsStrip
            }

            // 2. 中部输入区（键盘多行输入框 或 按住说话条）
            if !isVoiceHoldMode {
                draftInputArea
            } else {
                holdToTalkStrip
            }

            // 3. 底部统一工具行（左：声波/键盘 + 嵌入式模型选择；右：+ 附件 + 发送/停止）
            bottomToolbarRow
        }
        .padding(.leading, 14)
        .padding(.trailing, 10)
        .padding(.top, 11)
        .padding(.bottom, 9)
        .agyGlassCard(cornerRadius: 24, interactive: false, tint: cardGlassTint, shadowed: true)
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(
                    activeBorderColor ?? AgyTheme.glassHighlightEdge.opacity(0.55),
                    lineWidth: activeBorderColor != nil ? 1.0 : 0.6
                )
        }
    }

    // MARK: - 1. 内置待发附件缩略图条

    private var pendingAttachmentsStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if let rc = remoteController, isNativeActive {
                    ForEach(Array(rc.pendingAttachments.enumerated()), id: \.element.id) { idx, att in
                        nativeAttachmentChip(att: att) {
                            rc.removeNativeAttachment(at: idx)
                        }
                    }
                } else {
                    ForEach(Array(appState.pendingAttachments.enumerated()), id: \.element.id) { idx, att in
                        webAttachmentChip(att: att) {
                            coordinator.removeAttachment(at: idx)
                        }
                    }
                }
            }
            .padding(.top, 3)
        }
    }

    private func nativeAttachmentChip(att: NativePendingAttachment, onRemove: @escaping () -> Void) -> some View {
        ZStack(alignment: .topTrailing) {
            if att.isImage, let img = AgyImageDecoder.decodeImage(from: att.data, maxPixelSize: 220) {
                img
                    .resizable()
                    .scaledToFill()
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(AgyTheme.border, lineWidth: 0.5)
                    )
            } else {
                VStack(spacing: 4) {
                    Image(systemName: att.mime.hasPrefix("audio/") ? "waveform" : "doc.text")
                        .font(.subheadline)
                        .foregroundStyle(AgyTheme.brandAccent)
                    Text(att.mime.hasPrefix("audio/") && att.durationSec > 0 ? "\(att.durationSec)秒语音" : att.name)
                        .font(.system(size: 10))
                        .foregroundStyle(AgyTheme.primaryText)
                        .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .frame(width: 72, height: 56)
                .background(AgyTheme.glassInnerControl, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(AgyTheme.border, lineWidth: 0.5)
                )
            }

            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.white, .black.opacity(0.65))
            }
            .buttonStyle(.plain)
            .offset(x: 4, y: -4)
        }
        .padding(.top, 3)
        .padding(.trailing, 4)
    }

    private func webAttachmentChip(att: RemoteAttachment, onRemove: @escaping () -> Void) -> some View {
        ZStack(alignment: .topTrailing) {
            if att.isImage,
               let url = att.thumbnailDataURL,
               let img = AgyImageDecoder.decodeImage(fromDataURL: url, maxPixelSize: 220) {
                img
                    .resizable()
                    .scaledToFill()
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                VStack(spacing: 4) {
                    Image(systemName: "doc")
                        .font(.subheadline)
                        .foregroundStyle(AgyTheme.secondaryText)
                    Text(att.name)
                        .font(.system(size: 10))
                        .foregroundStyle(AgyTheme.primaryText)
                        .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .frame(width: 68, height: 56)
                .background(AgyTheme.glassInnerControl, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.white, .black.opacity(0.65))
            }
            .buttonStyle(.plain)
            .offset(x: 4, y: -4)
        }
        .padding(.top, 3)
        .padding(.trailing, 4)
    }

    // MARK: - 2. 中部打字区与按住说话区

    private var draftInputArea: some View {
        TextField(
            speechRecognitionEnabled ? "发消息或长按说话..." : "发消息...",
            text: $draftText,
            axis: .vertical
        )
        .textFieldStyle(.plain)
        .font(.system(size: 15.5))
        .foregroundStyle(AgyTheme.primaryText)
        .lineLimit(1...5)
        .focused($isTextFieldFocused)
        .padding(.trailing, 4)
        .padding(.vertical, 2)
        .onSubmit {
            if canSend {
                submitDraft()
            }
        }
        // 长按 320ms 自动关闭键盘激活快速语音填词，上滑取消，松手仅填入草稿
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.32)
                .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .local))
                .onChanged { value in
                    guard speechRecognitionEnabled else { return }
                    guard case .second(true, let dragOpt) = value else { return }
                    if !isDraftLongPressRecording {
                        isDraftLongPressRecording = true
                        isTextFieldFocused = false
                        AgyHaptics.medium()
                        Task {
                            await voiceController.startHoldToTalk(forceTextOnly: true)
                        }
                    } else if let drag = dragOpt {
                        let shouldCancel = drag.translation.height < AppConstants.cancelSlideThreshold
                        voiceController.updateCancellingBySlideUp(shouldCancel)
                    }
                }
                .onEnded { value in
                    guard isDraftLongPressRecording else { return }
                    isDraftLongPressRecording = false
                    var cancelled = voiceController.isCancellingBySlideUp
                    if case .second(true, let dragOpt) = value, let drag = dragOpt {
                        if drag.translation.height < AppConstants.cancelSlideThreshold {
                            cancelled = true
                        }
                    }
                    Task {
                        if let captured = await voiceController.finishHoldToTalk(cancelled: cancelled) {
                            if case .transcript(let text) = captured {
                                draftText = VoiceInputController.appendTranscriptToDraft(draftText, recognizedText: text)
                                AgyHaptics.success()
                            }
                        } else if let err = voiceController.errorMessage, !cancelled {
                            appState.showToast(err)
                        }
                    }
                }
        )
    }

    private var holdToTalkStrip: some View {
        let active = voiceController.isRecording || isHoldBarRecording
        let transcribing = voiceController.isTranscribing
        let cancelling = voiceController.isCancellingBySlideUp

        let surfaceBg: Color = {
            if active && cancelling { return AgyTheme.statusRed.opacity(0.16) }
            if active || transcribing { return AgyTheme.brandAccentSoft }
            return AgyTheme.glassInnerControl
        }()

        let title: String = {
            if transcribing { return "正在离线转写..." }
            if active && cancelling { return "松开取消发送" }
            if active { return "松开发送 · 上滑取消" }
            return "按住 说话"
        }()

        return HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 14.5, weight: .medium))
                .foregroundStyle(active && cancelling ? AgyTheme.statusRed : AgyTheme.primaryText)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 40)
        .background(surfaceBg, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [AgyTheme.glassHighlightEdge, AgyTheme.border],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.65
                )
        }
        .padding(.trailing, 4)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if !isHoldBarRecording {
                        isHoldBarRecording = true
                        AgyHaptics.medium()
                        Task {
                            await voiceController.startHoldToTalk(forceTextOnly: false)
                        }
                    } else {
                        let shouldCancel = value.translation.height < AppConstants.cancelSlideThreshold
                        voiceController.updateCancellingBySlideUp(shouldCancel)
                    }
                }
                .onEnded { value in
                    isHoldBarRecording = false
                    let cancelled = value.translation.height < AppConstants.cancelSlideThreshold || voiceController.isCancellingBySlideUp
                    Task {
                        guard let captured = await voiceController.finishHoldToTalk(cancelled: cancelled) else {
                            if let err = voiceController.errorMessage, !cancelled {
                                appState.showToast(err)
                            }
                            return
                        }
                        switch captured {
                        case .transcript(let text):
                            if appState.autoSendOnVoiceRelease {
                                submitText(text)
                            } else {
                                isVoiceHoldMode = false
                                draftText = VoiceInputController.appendTranscriptToDraft(draftText, recognizedText: text)
                                isTextFieldFocused = true
                            }
                        case .audioClip(let wavBytes, let durationSec, let fileName):
                            if let rc = remoteController, isNativeActive {
                                await rc.handleRecordedVoiceAudio(
                                    wavBytes: wavBytes,
                                    durationSec: durationSec,
                                    fileName: fileName
                                )
                                onAfterSend()
                            } else {
                                appState.showToast("网页工作台暂不支持直发语音文件，请切换原生工作台")
                            }
                        }
                    }
                }
        )
    }

    // MARK: - 3. WorkBuddy 底部统一工具行（左：声波/键盘 + 模型选择；右：+ 附件 + 发送/停止）

    private var bottomToolbarRow: some View {
        HStack(spacing: 6) {
            // 左 1：声波 / 键盘模式切换（轻通透圆钮，无实心灰底）
            Button {
                AgyHaptics.light()
                withAnimation(.spring(response: 0.25, dampingFraction: 0.86)) {
                    isVoiceHoldMode.toggle()
                    isTextFieldFocused = !isVoiceHoldMode
                }
            } label: {
                Image(systemName: isVoiceHoldMode ? "keyboard" : "waveform")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(AgyTheme.secondaryText)
                    .frame(width: 34, height: 34)
                    .background(AgyTheme.glassInnerControl, in: Circle())
                    .overlay {
                        Circle().strokeBorder(AgyTheme.glassHighlightEdge.opacity(0.4), lineWidth: 0.5)
                    }
            }
            .buttonStyle(SubtleScaleButtonStyle())
            .accessibilityLabel(isVoiceHoldMode ? "切换为键盘输入" : "切换为按住说话")

            // 左 2：嵌入式模型选择微胶囊
            Button {
                AgyHaptics.light()
                isTextFieldFocused = false
                if !isNativeActive {
                    coordinator.refreshModelOptions()
                }
                onOpenModelPicker()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(AgyTheme.brandAccent)
                    Text(modelBadgeText)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(AgyTheme.secondaryText)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(AgyTheme.tertiaryText)
                }
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(AgyTheme.glassInnerControl, in: Capsule())
                .overlay {
                    Capsule().strokeBorder(AgyTheme.border.opacity(0.6), lineWidth: 0.55)
                }
            }
            .buttonStyle(SubtleScaleButtonStyle())

            Spacer(minLength: 4)

            // 右 2：「+」添加附件入口
            Button {
                AgyHaptics.light()
                isTextFieldFocused = false
                if isNativeActive {
                    onOpenAttachmentPicker()
                } else {
                    coordinator.triggerAttachmentPicker()
                }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(AgyTheme.secondaryText)
                    .frame(width: 34, height: 34)
                    .background(AgyTheme.glassInnerControl, in: Circle())
                    .overlay {
                        Circle().strokeBorder(AgyTheme.glassHighlightEdge.opacity(0.4), lineWidth: 0.5)
                    }
            }
            .buttonStyle(SubtleScaleButtonStyle())
            .accessibilityLabel("添加图片或文件")

            // 右 1：强调光泽主行动按钮（停止生成 / 发送）
            trailingActionButton
        }
    }

    @ViewBuilder
    private var trailingActionButton: some View {
        if !canSend, let rc = remoteController, isNativeActive, rc.isRunning {
            Button {
                AgyHaptics.medium()
                Task { await rc.cancelGeneration() }
            } label: {
                Image(systemName: "stop.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(AgyTheme.statusRed.gradient, in: Circle())
                    .overlay {
                        Circle().strokeBorder(.white.opacity(0.32), lineWidth: 0.6)
                    }
                    .shadow(color: AgyTheme.statusRed.opacity(0.28), radius: 7, y: 3)
            }
            .buttonStyle(SubtleScaleButtonStyle())
            .accessibilityLabel("停止生成")
        } else {
            let sending = (remoteController?.isSending ?? false) && isNativeActive
            let enabled = canSend && !sending
            Button {
                submitDraft()
            } label: {
                Group {
                    if sending {
                        AgentLoadingIndicator(size: 14, color: AgyTheme.onAccentText)
                    } else {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(enabled ? AgyTheme.onAccentText : AgyTheme.tertiaryText)
                    }
                }
                .frame(width: 36, height: 36)
                .background(
                    enabled ? AgyTheme.accentFill : AgyTheme.glassInnerControl,
                    in: Circle()
                )
                .overlay {
                    Circle().strokeBorder(
                        enabled ? .white.opacity(0.24) : AgyTheme.glassHighlightEdge.opacity(0.35),
                        lineWidth: 0.6
                    )
                }
                .shadow(color: enabled ? AgyTheme.glassShadow : .clear, radius: 6, y: 3)
            }
            .buttonStyle(SubtleScaleButtonStyle())
            .disabled(!enabled)
            .accessibilityLabel("发送消息")
        }
    }

    // MARK: - 提交消息

    private func submitDraft() {
        let text = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || attachmentCount > 0 else { return }
        draftText = ""
        submitText(text)
    }

    private func submitText(_ text: String) {
        AgyHaptics.success()
        if let rc = remoteController, isNativeActive {
            Task {
                let ok = await rc.sendMessage(text)
                if ok {
                    onAfterSend()
                }
            }
        } else {
            coordinator.sendMessageToRemote(text, autoSubmit: true)
            onAfterSend()
        }
    }
}

private extension Color {
    func copyAlpha(_ alpha: Double) -> Color {
        self.opacity(alpha)
    }
}
