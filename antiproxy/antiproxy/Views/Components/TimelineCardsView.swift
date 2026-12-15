import AVFoundation
import Observation
import SwiftUI

// MARK: - 轻量自适配流式换行布局

struct AgyFlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX + size.width > maxWidth && currentX > 0 {
                currentX = 0
                currentY += rowHeight + lineSpacing
                rowHeight = 0
            }
            currentX += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: proposal.width ?? currentX, height: currentY + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var currentX = bounds.minX
        var currentY = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX + size.width > bounds.maxX && currentX > bounds.minX {
                currentX = bounds.minX
                currentY += rowHeight + lineSpacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: currentX, y: currentY), proposal: ProposedViewSize(size))
            currentX += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

// MARK: - 语音消息极简播放器

@Observable
@MainActor
final class VoiceClipAudioPlayer {
    var playingAttachmentId: String? = nil
    @ObservationIgnored private var player: AVAudioPlayer?

    func togglePlay(attachmentId: String, data: Data) {
        if playingAttachmentId == attachmentId {
            stop()
            return
        }
        stop()
        do {
            #if os(iOS)
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try? AVAudioSession.sharedInstance().setActive(true)
            #endif
            let audioPlayer = try AVAudioPlayer(data: data)
            audioPlayer.prepareToPlay()
            audioPlayer.play()
            player = audioPlayer
            playingAttachmentId = attachmentId
            let duration = audioPlayer.duration
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(max(0.5, duration + 0.15)))
                if self?.playingAttachmentId == attachmentId {
                    self?.stop()
                }
            }
        } catch {
            stop()
        }
    }

    func stop() {
        player?.stop()
        player = nil
        playingAttachmentId = nil
    }
}

// MARK: - 统一时间轴条目标分发器

struct TimelineDisplayRowView: View {
    let item: TimelineDisplayItem
    let controller: RemoteWorkspaceController
    let audioPlayer: VoiceClipAudioPlayer
    let onOpenFile: (String) -> Void
    let onPreviewImages: ([StepAttachmentInfo], Int) -> Void
    let onLongPressUserStep: (ConversationStep) -> Void
    let onOpenTurnDiff: (Int) -> Void
    let onOpenSubagent: (SubagentInvocationItem) -> Void
    let onRespondInteraction: (PendingInteractionInfo, Bool, String) -> Void
    let onRespondAskQuestion: (Int, [AskQuestionEntryInfo], [AskQuestionAnswer], Bool) -> Void

    var body: some View {
        switch item {
        case .userMessage(let step):
            UserMessageBubbleView(
                step: step,
                controller: controller,
                audioPlayer: audioPlayer,
                onOpenFile: onOpenFile,
                onPreviewImages: onPreviewImages,
                onLongPress: { onLongPressUserStep(step) }
            )

        case .assistantReply(let step):
            AssistantReplyCardView(
                step: step,
                onOpenFile: onOpenFile,
                onOpenTurnDiff: { onOpenTurnDiff(step.stepIndex) }
            )

        case .processGroup(let group):
            ProcessGroupCardView(
                group: group,
                onOpenFile: onOpenFile,
                onOpenTurnDiff: onOpenTurnDiff
            )

        case .taskBoundaryCard(_, let info):
            TaskBoundaryStepCardView(info: info)

        case .subagentCard(let step, let calls):
            SubagentCallCardView(
                step: step,
                calls: calls,
                subagentsByParent: controller.subagentsByParent,
                activeCascadeId: controller.activeCascadeId,
                onOpenSubagent: onOpenSubagent
            )

        case .askQuestionCard(let step, let questions):
            AskQuestionInteractiveCardView(
                step: step,
                questions: questions,
                onSubmit: { answers, cancelled in
                    onRespondAskQuestion(step.stepIndex, questions, answers, cancelled)
                }
            )

        case .approvalCard(_, let interaction):
            PendingApprovalCardView(
                interaction: interaction,
                onRespond: { allow, editedCmd in
                    onRespondInteraction(interaction, allow, editedCmd)
                }
            )
        }
    }
}

// MARK: - 1. 用户消息气泡

private struct UserMessageBubbleView: View {
    let step: ConversationStep
    let controller: RemoteWorkspaceController
    let audioPlayer: VoiceClipAudioPlayer
    let onOpenFile: (String) -> Void
    let onPreviewImages: ([StepAttachmentInfo], Int) -> Void
    let onLongPress: () -> Void

    private var imageAttachments: [StepAttachmentInfo] {
        step.attachments.filter(\.isImage)
    }

    private var nonImageAttachments: [StepAttachmentInfo] {
        step.attachments.filter { !$0.isImage }
    }

    private var displayUserText: String {
        let trimmed = step.userText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !step.attachments.isEmpty && trimmed.hasPrefix("[发送了 ") && trimmed.hasSuffix(" 个附件]") {
            return ""
        }
        return trimmed
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 5) {
            HStack {
                Spacer(minLength: 44)

                VStack(alignment: .leading, spacing: 8) {
                    if !imageAttachments.isEmpty {
                        let isSingleImg = imageAttachments.count == 1
                        AgyFlowLayout(spacing: 6, lineSpacing: 6) {
                            ForEach(Array(imageAttachments.enumerated()), id: \.offset) { idx, att in
                                UserImageAttachmentThumb(
                                    att: att,
                                    isSingleImage: isSingleImg,
                                    controller: controller,
                                    onTap: { onPreviewImages(imageAttachments, idx) }
                                )
                            }
                        }
                    }

                    ForEach(nonImageAttachments) { att in
                        if att.isAudio {
                            UserAudioAttachmentChip(att: att, controller: controller, audioPlayer: audioPlayer)
                        } else {
                            let canOpen = !att.uri.isEmpty
                            Button {
                                if canOpen { onOpenFile(att.uri) }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "doc.text")
                                        .font(.caption)
                                        .foregroundStyle(AgyTheme.brandAccent)
                                    Text(att.displayName.isEmpty ? "文件附件" : att.displayName)
                                        .font(.caption)
                                        .foregroundStyle(AgyTheme.primaryText)
                                        .lineLimit(1)
                                    if canOpen {
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 10))
                                            .foregroundStyle(AgyTheme.tertiaryText)
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(AgyTheme.pageBackground.opacity(0.75), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .disabled(!canOpen)
                        }
                    }

                    if step.attachments.isEmpty && step.attachmentCount > 0 {
                        Text("已附加 \(step.attachmentCount) 个文件")
                            .font(.caption2)
                            .foregroundStyle(AgyTheme.secondaryText)
                    }

                    if !displayUserText.isEmpty {
                        Text(displayUserText)
                            .font(.system(size: 15.5))
                            .lineSpacing(3.5)
                            .foregroundStyle(AgyTheme.userBubbleText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10.5)
                .background(AgyTheme.userBubbleBg, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(AgyTheme.border.opacity(0.45), lineWidth: 0.5)
                }
                .contentShape(.rect)
                .onTapGesture {
                    AgyHaptics.light()
                    onLongPress()
                }
                .onLongPressGesture {
                    AgyHaptics.medium()
                    onLongPress()
                }
            }

            if step.isOptimistic && step.status == CortexStepStatus.pending {
                HStack(spacing: 4) {
                    AgentLoadingIndicator(size: 11, color: AgyTheme.secondaryText)
                    Text("发送中...")
                        .font(.system(size: 10.5))
                        .foregroundStyle(AgyTheme.tertiaryText)
                }
            } else if step.status == CortexStepStatus.queued {
                Text("排队中 · 长按可取消")
                    .font(.system(size: 10.5))
                    .foregroundStyle(AgyTheme.statusOrange)
            }
        }
    }
}

private struct UserImageAttachmentThumb: View {
    let att: StepAttachmentInfo
    let isSingleImage: Bool
    let controller: RemoteWorkspaceController
    let onTap: () -> Void

    var body: some View {
        let _ = controller.attachmentCacheVersion
        let cachedBytes = !att.uri.isEmpty ? controller.getCachedAttachmentBytes(att.uri) : nil
        let decodedImg: Image? = {
            if let bytes = cachedBytes {
                return AgyImageDecoder.decodeImage(from: bytes, maxPixelSize: isSingleImage ? 640 : 420)
            }
            if !att.thumbnailDataURL.isEmpty {
                return AgyImageDecoder.decodeImage(fromDataURL: att.thumbnailDataURL, maxPixelSize: isSingleImage ? 640 : 420)
            }
            return nil
        }()

        Button(action: onTap) {
            ZStack {
                if let decodedImg {
                    decodedImg
                        .resizable()
                        .scaledToFill()
                        .frame(
                            minWidth: isSingleImage ? 124 : 86,
                            maxWidth: isSingleImage ? 224 : 86,
                            minHeight: isSingleImage ? 96 : 86,
                            maxHeight: isSingleImage ? 176 : 86
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                } else {
                    VStack(spacing: 4) {
                        Image(systemName: "photo")
                            .font(.body)
                            .foregroundStyle(AgyTheme.tertiaryText)
                        Text(att.displayName.isEmpty ? "图片" : att.displayName)
                            .font(.system(size: 9))
                            .foregroundStyle(AgyTheme.tertiaryText)
                            .lineLimit(1)
                    }
                    .frame(width: isSingleImage ? 140 : 86, height: isSingleImage ? 104 : 86)
                    .background(AgyTheme.pageBackground.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(AgyTheme.border, lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
        .task(id: att.uri) {
            guard !att.uri.isEmpty,
                  att.thumbnailDataURL.isEmpty,
                  controller.getCachedAttachmentBytes(att.uri) == nil else { return }
            _ = await controller.loadRemoteAttachmentBytes(uri: att.uri, userInitiated: false)
        }
    }
}

private struct UserAudioAttachmentChip: View {
    let att: StepAttachmentInfo
    let controller: RemoteWorkspaceController
    let audioPlayer: VoiceClipAudioPlayer

    @State private var loadingAudio: Bool = false

    var body: some View {
        let isPlaying = audioPlayer.playingAttachmentId == att.id
        Button {
            Task {
                if isPlaying {
                    audioPlayer.stop()
                    return
                }
                if !att.uri.isEmpty, let cached = controller.getCachedAttachmentBytes(att.uri) {
                    audioPlayer.togglePlay(attachmentId: att.id, data: cached)
                    return
                }
                guard !att.uri.isEmpty else { return }
                loadingAudio = true
                if let loaded = await controller.loadRemoteAttachmentBytes(uri: att.uri, userInitiated: true) {
                    audioPlayer.togglePlay(attachmentId: att.id, data: loaded)
                } else {
                    controller.appState.showToast("音频加载失败")
                }
                loadingAudio = false
            }
        } label: {
            HStack(spacing: 7) {
                if loadingAudio {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: isPlaying ? "stop.circle.fill" : "play.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(AgyTheme.brandAccent)
                }
                Text(att.durationSec > 0 ? "语音消息 \(att.durationSec)s" : (att.displayName.isEmpty ? "语音消息" : att.displayName))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(AgyTheme.primaryText)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(AgyTheme.pageBackground.opacity(0.75), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 2. AI 回复卡片

private struct AssistantReplyCardView: View {
    let step: ConversationStep
    let onOpenFile: (String) -> Void
    let onOpenTurnDiff: () -> Void

    @State private var showThinking: Bool = false
    @State private var copied: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !step.thinkingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            showThinking.toggle()
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "brain")
                                .font(.caption2)
                            Text(step.thinkingDurationSec > 0 ? "已思考 \(step.thinkingDurationSec) 秒" : "思考过程")
                                .font(.caption.weight(.medium))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                                .rotationEffect(.degrees(showThinking ? 180 : 0))
                        }
                        .foregroundStyle(AgyTheme.secondaryText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(AgyTheme.surfaceMaterial.opacity(0.65), in: Capsule())
                    }
                    .buttonStyle(.plain)

                    if showThinking {
                        Text(step.thinkingText)
                            .font(.caption)
                            .foregroundStyle(AgyTheme.secondaryText)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(AgyTheme.surfaceMaterial.opacity(0.7), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .textSelection(.enabled)
                    }
                }
            }

            if !step.responseText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                MarkdownContentView(
                    markdown: step.responseText,
                    baseTextColor: AgyTheme.primaryText,
                    fontSize: 15.5,
                    onOpenFile: onOpenFile
                )

                HStack(spacing: 8) {
                    Button {
                        if AgyClipboard.copy(step.responseText) {
                            AgyHaptics.light()
                            copied = true
                            Task {
                                try? await Task.sleep(for: .seconds(1.5))
                                copied = false
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            Text(copied ? "已复制" : "复制回复")
                        }
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(copied ? AgyTheme.statusGreen : AgyTheme.secondaryText)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4.5)
                        .background(
                            copied ? AgyTheme.statusGreen.opacity(0.12) : AgyTheme.surfaceMaterial.opacity(0.6),
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)

                    if !step.reviewFiles.isEmpty {
                        Button(action: onOpenTurnDiff) {
                            HStack(spacing: 4) {
                                Image(systemName: "doc.badge.gearshape")
                                Text("查看本轮 Diff")
                            }
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(AgyTheme.brandAccent)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4.5)
                            .background(AgyTheme.brandAccentSoft, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else if step.status == CortexStepStatus.generating || step.status == CortexStepStatus.running {
                HStack(spacing: 8) {
                    AgentLoadingIndicator(size: 16, color: AgyTheme.primaryText)
                    Text("正在生成回复...")
                        .font(.subheadline)
                        .foregroundStyle(AgyTheme.secondaryText)
                }
                .padding(.vertical, 4)
            }

            if !step.reviewFiles.isEmpty {
                AgyFlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(Array(step.reviewFiles.enumerated()), id: \.offset) { idx, file in
                        let uri = idx < step.reviewFileUris.count && !step.reviewFileUris[idx].isEmpty ? step.reviewFileUris[idx] : file
                        Button {
                            onOpenFile(uri)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "doc.text")
                                    .font(.system(size: 11))
                                Text(file)
                                    .font(.caption2.monospaced())
                            }
                            .foregroundStyle(AgyTheme.brandAccent)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4.5)
                            .background(AgyTheme.brandAccentSoft, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if !step.errorMessage.isEmpty {
                Text("异常：\(step.errorMessage)")
                    .font(.caption)
                    .foregroundStyle(AgyTheme.statusRed)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AgyTheme.statusRed.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 2)
    }
}

// MARK: - 3. 过程折叠组卡片

private struct ProcessGroupCardView: View {
    let group: TimelineDisplayItem.ProcessGroupData
    let onOpenFile: (String) -> Void
    let onOpenTurnDiff: (Int) -> Void

    @State private var expanded: Bool = false

    var body: some View {
        let shouldExpand = expanded || group.hasError
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    expanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    if group.isRunning {
                        AgentLoadingIndicator(size: 13, color: AgyTheme.brandAccent)
                    } else if group.hasError {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(AgyTheme.statusRed)
                    } else {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(AgyTheme.statusGreen)
                    }

                    Text(group.summaryTitle)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(AgyTheme.primaryText)
                        .lineLimit(1)

                    if !group.statsText.isEmpty {
                        Text(group.statsText)
                            .font(.caption2.monospaced())
                            .foregroundStyle(AgyTheme.secondaryText)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(AgyTheme.tertiaryText)
                        .rotationEffect(.degrees(shouldExpand ? 180 : 0))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            if shouldExpand {
                Divider().overlay(AgyTheme.divider)
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(group.steps) { step in
                        processStepRow(step)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
            }
        }
        .background(
            AgyTheme.surfaceMaterial.opacity(shouldExpand ? 0.72 : 0.55),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay {
            if shouldExpand || group.hasError {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(group.hasError ? AgyTheme.statusRed.opacity(0.35) : AgyTheme.border.opacity(0.65), lineWidth: 0.5)
            }
        }
    }

    private func processStepRow(_ step: ConversationStep) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if step.status == CortexStepStatus.running || step.status == CortexStepStatus.pending {
                    AgentLoadingIndicator(size: 10, color: AgyTheme.brandAccent)
                } else if step.status == CortexStepStatus.error {
                    Image(systemName: "xmark.circle.fill")
                        .font(.caption2)
                        .foregroundStyle(AgyTheme.statusRed)
                } else {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(AgyTheme.statusGreen)
                }

                Text(TimelineGrouper.describeCompactStep(step))
                    .font(.caption)
                    .foregroundStyle(AgyTheme.primaryText)
                    .lineLimit(1)

                Spacer()

                if step.kind == .codeAction && !step.editTargetUri.isEmpty {
                    Button {
                        onOpenFile(step.editTargetUri)
                    } label: {
                        Text("文件")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(AgyTheme.brandAccent)
                    }
                    .buttonStyle(.plain)

                    Button {
                        onOpenTurnDiff(step.stepIndex)
                    } label: {
                        Text("Diff")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(AgyTheme.brandAccent)
                    }
                    .buttonStyle(.plain)
                }
            }

            if !step.commandLine.isEmpty {
                Text("$ \(step.commandLine)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(AgyTheme.secondaryText)
                    .lineLimit(2)
            }
            if !step.errorMessage.isEmpty {
                Text(step.errorMessage)
                    .font(.caption2)
                    .foregroundStyle(AgyTheme.statusRed)
            }
        }
    }
}

// MARK: - 4. 任务阶段卡片

private struct TaskBoundaryStepCardView: View {
    let info: TaskBoundaryInfo

    private var modeLabel: String {
        switch info.mode {
        case TaskBoundaryMode.planning: "规划阶段"
        case TaskBoundaryMode.execution: "执行阶段"
        case TaskBoundaryMode.verification: "验证阶段"
        default: "任务节点"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(modeLabel)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(AgyTheme.brandAccent)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(AgyTheme.brandAccentSoft, in: Capsule())

                Text(info.taskName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AgyTheme.primaryText)
                    .lineLimit(1)
            }

            if !info.taskStatus.isEmpty {
                Text(info.taskStatus)
                    .font(.caption2)
                    .foregroundStyle(AgyTheme.secondaryText)
            }
            if !info.taskSummary.isEmpty {
                Text(info.taskSummary)
                    .font(.caption2)
                    .foregroundStyle(AgyTheme.tertiaryText)
                    .lineLimit(3)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AgyTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(AgyTheme.border, lineWidth: 0.5)
        )
    }
}

// MARK: - 5. 子智能体调用卡 & 活跃子智能体汇总尾卡

private struct SubagentCallCardView: View {
    let step: ConversationStep
    let calls: [SubagentInvocationItem]
    let subagentsByParent: [String: [ConversationSummary]]
    let activeCascadeId: String
    let onOpenSubagent: (SubagentInvocationItem) -> Void

    var body: some View {
        let linkedSummaries = subagentsByParent[activeCascadeId] ?? []
        VStack(alignment: .leading, spacing: 8) {
            ForEach(calls) { call in
                let matchedSum = linkedSummaries.first { $0.cascadeId == call.conversationId }
                let working = matchedSum?.isWorking ?? (step.status == CortexStepStatus.running)
                Button {
                    onOpenSubagent(call)
                } label: {
                    HStack(spacing: 10) {
                        if working {
                            AgentLoadingIndicator(size: 14, color: AgyTheme.brandAccent)
                        } else {
                            Image(systemName: "person.2.wave.2")
                                .font(.caption)
                                .foregroundStyle(AgyTheme.brandAccent)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(call.role.isEmpty ? (call.typeName.isEmpty ? "子智能体" : call.typeName) : call.role)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AgyTheme.primaryText)
                                .lineLimit(1)
                            if !call.taskName.isEmpty || !call.prompt.isEmpty {
                                Text(call.taskName.isEmpty ? call.prompt : call.taskName)
                                    .font(.caption2)
                                    .foregroundStyle(AgyTheme.secondaryText)
                                    .lineLimit(1)
                            }
                        }

                        Spacer()

                        if let stepCnt = matchedSum?.stepCount, stepCnt > 0 {
                            Text("\(stepCnt) 步")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(AgyTheme.tertiaryText)
                        }
                        Image(systemName: "chevron.right")
                            .font(.caption2)
                            .foregroundStyle(AgyTheme.tertiaryText)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(AgyTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(AgyTheme.brandAccent.opacity(0.28), lineWidth: 0.6)
                    )
                }
                .buttonStyle(SubtleScaleButtonStyle())
            }
        }
    }
}

struct ActiveSubagentsLiveCardView: View {
    let subagents: [ConversationSummary]
    let onOpenSubagent: (ConversationSummary) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                AgentLoadingIndicator(size: 12, color: AgyTheme.brandAccent)
                Text("后台活跃子智能体 (\(subagents.count))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AgyTheme.brandAccent)
            }
            ForEach(subagents) { sub in
                Button {
                    onOpenSubagent(sub)
                } label: {
                    HStack(spacing: 8) {
                        Text(sub.subagentDisplayName)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(AgyTheme.primaryText)
                            .lineLimit(1)
                        Spacer()
                        Text("\(sub.stepCount) 步")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(AgyTheme.secondaryText)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10))
                            .foregroundStyle(AgyTheme.tertiaryText)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(AgyTheme.pageBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .background(AgyTheme.brandAccentSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

// MARK: - 6. AskQuestion 交互问答卡

private struct AskQuestionInteractiveCardView: View {
    let step: ConversationStep
    let questions: [AskQuestionEntryInfo]
    let onSubmit: ([AskQuestionAnswer], Bool) -> Void

    @State private var selectedByIndex: [Int: Set<String>] = [:]
    @State private var writeInByIndex: [Int: String] = [:]

    private var isWaiting: Bool { step.status == CortexStepStatus.waiting }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Circle()
                    .fill(AgyTheme.brandAccent)
                    .frame(width: 7, height: 7)
                Text(isWaiting ? "等待您的选择确认" : "已提交的选择确认")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AgyTheme.brandAccent)
            }

            ForEach(Array(questions.enumerated()), id: \.offset) { qIdx, q in
                let curSel = selectedByIndex[qIdx] ?? Set(q.selectedOptionIds)
                let curWriteIn = writeInByIndex[qIdx] ?? q.writeInResponse

                VStack(alignment: .leading, spacing: 8) {
                    Text(q.question)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AgyTheme.primaryText)

                    if !q.options.isEmpty {
                        AgyFlowLayout(spacing: 8, lineSpacing: 8) {
                            ForEach(q.options) { opt in
                                let picked = curSel.contains(opt.id)
                                Button {
                                    guard isWaiting else { return }
                                    var next = curSel
                                    if q.isMultiSelect {
                                        if picked { next.remove(opt.id) } else { next.insert(opt.id) }
                                    } else {
                                        next = [opt.id]
                                    }
                                    selectedByIndex[qIdx] = next
                                } label: {
                                    HStack(spacing: 5) {
                                        if picked {
                                            Image(systemName: "checkmark")
                                                .font(.caption2.weight(.bold))
                                        }
                                        Text(opt.text)
                                            .font(.caption.weight(picked ? .semibold : .regular))
                                    }
                                    .foregroundStyle(picked ? .white : AgyTheme.primaryText)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 7)
                                    .background(
                                        picked ? AgyTheme.brandAccent : AgyTheme.pageBackground,
                                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .stroke(picked ? AgyTheme.brandAccent : AgyTheme.border, lineWidth: 0.6)
                                    )
                                }
                                .buttonStyle(.plain)
                                .disabled(!isWaiting)
                            }
                        }
                    }

                    if isWaiting {
                        TextField(
                            "或输入补充说明（可选）",
                            text: Binding(
                                get: { curWriteIn },
                                set: { writeInByIndex[qIdx] = $0 }
                            )
                        )
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)
                    } else if !curWriteIn.isEmpty {
                        Text("补充：\(curWriteIn)")
                            .font(.caption)
                            .foregroundStyle(AgyTheme.secondaryText)
                    }
                }
            }

            if isWaiting {
                HStack(spacing: 10) {
                    Button {
                        let empty = questions.map { _ in AskQuestionAnswer(skipped: true) }
                        onSubmit(empty, true)
                    } label: {
                        Text("跳过")
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.glass)

                    Button {
                        let answers = questions.indices.map { idx -> AskQuestionAnswer in
                            let sel = selectedByIndex[idx] ?? Set(questions[idx].selectedOptionIds)
                            let text = (writeInByIndex[idx] ?? questions[idx].writeInResponse).trimmingCharacters(in: .whitespacesAndNewlines)
                            return AskQuestionAnswer(
                                selectedOptionIds: Array(sel),
                                writeInResponse: text,
                                skipped: sel.isEmpty && text.isEmpty
                            )
                        }
                        onSubmit(answers, false)
                    } label: {
                        Text("提交确认")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.glassProminent)
                }
            }
        }
        .padding(14)
        .background(AgyTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(AgyTheme.brandAccent.opacity(0.35), lineWidth: 0.8)
        )
    }
}

// MARK: - 7. 权限与命令审批卡

private struct PendingApprovalCardView: View {
    let interaction: PendingInteractionInfo
    let onRespond: (Bool, String) -> Void

    @State private var editedCommand: String = ""
    @State private var isEditingCommand: Bool = false

    var body: some View {
        let isMono = !interaction.proposedCommand.isEmpty || !interaction.targetPath.isEmpty

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle()
                    .fill(AgyTheme.statusOrange)
                    .frame(width: 7, height: 7)
                Text(interaction.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AgyTheme.statusOrange)
                Spacer()
                if interaction.kind == .runCommand && !interaction.proposedCommand.isEmpty {
                    Button(isEditingCommand ? "完成编辑" : "修改命令") {
                        if !isEditingCommand && editedCommand.isEmpty {
                            editedCommand = interaction.proposedCommand
                        }
                        isEditingCommand.toggle()
                    }
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(AgyTheme.brandAccent)
                }
            }

            if isEditingCommand {
                TextEditor(text: $editedCommand)
                    .font(.system(size: 12.5, design: .monospaced))
                    .frame(minHeight: 68, maxHeight: 130)
                    .padding(6)
                    .background(AgyTheme.pageBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(AgyTheme.brandAccent.opacity(0.5), lineWidth: 0.7)
                    )
            } else if !interaction.detail.isEmpty {
                Text(interaction.detail)
                    .font(isMono ? .system(size: 12.5, design: .monospaced) : .caption)
                    .foregroundStyle(AgyTheme.primaryText)
                    .textSelection(.enabled)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AgyTheme.pageBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(AgyTheme.border, lineWidth: 0.5)
                    )
            }

            if interaction.kind == .other {
                Text("提示：若需要选择特殊参数，可点右上角更多菜单切换网页工作台确认")
                    .font(.caption2)
                    .foregroundStyle(AgyTheme.secondaryText)
            }

            HStack(spacing: 10) {
                Button {
                    onRespond(false, "")
                } label: {
                    Text("拒绝")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.glass)

                Button {
                    let finalCmd = isEditingCommand ? editedCommand : ""
                    onRespond(true, finalCmd)
                } label: {
                    Text("允许执行")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.glassProminent)
            }
        }
        .padding(14)
        .background(AgyTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(AgyTheme.statusOrange.opacity(0.48), lineWidth: 0.8)
        )
    }
}
