import SwiftUI

/// 撤回 / 编辑消息确认弹窗（展示代码变更影响文件预览与保留工作区改动选项）
struct RevertConfirmSheetView: View {
    let controller: RemoteWorkspaceController

    var body: some View {
        let state = controller.revertConfirmState
        let titleText = state.isEditMode ? "撤回并编辑消息" : "确认撤回对话"
        let confirmLabel = state.isEditMode ? "撤回并编辑" : "确认撤回"

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("将回退此消息及之后的全部交互步骤，请确认受影响的工作区文件：")
                        .font(.subheadline)
                        .foregroundStyle(AgyTheme.secondaryText)

                    affectedFilesSection(state: state)

                    Toggle(isOn: Binding(
                        get: { state.conversationOnly },
                        set: { controller.toggleRevertConversationOnly($0) }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("仅撤回对话记录")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(AgyTheme.primaryText)
                            Text("勾选后将保留远程计算机上的文件改动，仅移除对话步骤")
                                .font(.caption2)
                                .foregroundStyle(AgyTheme.secondaryText)
                        }
                    }
                    .padding(14)
                    .background(AgyTheme.glassSheetCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(AgyTheme.border, lineWidth: 0.5)
                    )

                    if let err = state.errorMessage, !err.isEmpty {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(AgyTheme.statusRed)
                            Text(err)
                                .font(.caption)
                                .foregroundStyle(AgyTheme.statusRed)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AgyTheme.statusRed.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
                .padding(16)
            }
            .navigationTitle(titleText)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        controller.dismissRevertConfirm()
                    }
                    .disabled(state.isSubmitting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .destructive) {
                        Task { await controller.confirmRevertOrEdit() }
                    } label: {
                        if state.isSubmitting {
                            ProgressView()
                        } else {
                            Text(confirmLabel)
                        }
                    }
                    .disabled(state.isSubmitting)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    @ViewBuilder
    private func affectedFilesSection(state: RevertConfirmDialogState) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("受影响的代码文件")
                .font(.caption.weight(.medium))
                .foregroundStyle(AgyTheme.secondaryText)

            if state.isLoadingPreview {
                HStack(spacing: 10) {
                    AgentLoadingIndicator(size: 16, color: AgyTheme.primaryText)
                    Text("正在分析文件回退清单...")
                        .font(.caption)
                        .foregroundStyle(AgyTheme.secondaryText)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(AgyTheme.surfaceGroup, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else if state.affectedFiles.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle")
                        .foregroundStyle(AgyTheme.statusGreen)
                    Text("此消息之后未产生工作区文件修改")
                        .font(.caption)
                        .foregroundStyle(AgyTheme.secondaryText)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(AgyTheme.surfaceGroup, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(state.affectedFiles.enumerated()), id: \.offset) { idx, item in
                        HStack(spacing: 10) {
                            Image(systemName: iconForAction(item.actionType))
                                .font(.caption)
                                .foregroundStyle(colorForAction(item.actionType))
                            Text(item.displayPath)
                                .font(.caption.monospaced())
                                .foregroundStyle(AgyTheme.primaryText)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Text(labelForAction(item.actionType))
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(colorForAction(item.actionType))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)

                        if idx + 1 < state.affectedFiles.count {
                            Divider().overlay(AgyTheme.divider)
                        }
                    }
                }
                .background(AgyTheme.surfaceGroup, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(AgyTheme.border, lineWidth: 0.5)
                )
            }
        }
    }

    private func iconForAction(_ type: Int) -> String {
        switch type {
        case 1: "plus.circle"
        case 3: "minus.circle"
        default: "pencil.circle"
        }
    }

    private func labelForAction(_ type: Int) -> String {
        switch type {
        case 1: "删除新建"
        case 3: "恢复删除"
        default: "恢复改动"
        }
    }

    private func colorForAction(_ type: Int) -> Color {
        switch type {
        case 1: AgyTheme.statusRed
        case 3: AgyTheme.statusGreen
        default: AgyTheme.statusOrange
        }
    }
}
