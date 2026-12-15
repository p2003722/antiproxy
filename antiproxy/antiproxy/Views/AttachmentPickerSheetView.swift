import SwiftUI

/// 原生三格媒体与文件附件选择弹窗（通透承接系统 Liquid Glass Sheet，无多余灰白实底）
struct AttachmentPickerSheetView: View {
    let currentCount: Int
    var maxCount: Int = AppConstants.maxAttachmentCount
    let onPickCamera: () -> Void
    let onPickGallery: () -> Void
    let onPickFiles: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                #if os(iOS)
                actionCard(
                    icon: "camera",
                    title: "拍照",
                    subtitle: "拍摄照片",
                    action: {
                        onDismiss()
                        onPickCamera()
                    }
                )
                #endif

                actionCard(
                    icon: "photo.on.rectangle.angled",
                    title: "图库",
                    subtitle: "支持多选",
                    action: {
                        onDismiss()
                        onPickGallery()
                    }
                )

                actionCard(
                    icon: "folder",
                    title: "文件",
                    subtitle: "支持多选",
                    action: {
                        onDismiss()
                        onPickFiles()
                    }
                )
            }

            let hintText = currentCount > 0
                ? "已添加 \(currentCount) / \(maxCount) 个附件 · 支持继续多选追加"
                : "支持一次多选图库照片或任意文件 · 最多 \(maxCount) 个（单文件 ≤ 15MB）"
            Text(hintText)
                .font(.caption2)
                .foregroundStyle(AgyTheme.tertiaryText)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 18)
        .padding(.top, 24)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .presentationDetents([.height(196)])
        .presentationDragIndicator(.visible)
    }

    private func actionCard(
        icon: String,
        title: String,
        subtitle: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.title2.weight(.regular))
                    .foregroundStyle(AgyTheme.primaryText)
                    .frame(width: 44, height: 44)
                    .background(AgyTheme.glassInnerControl, in: Circle())

                VStack(spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AgyTheme.primaryText)
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(AgyTheme.tertiaryText)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background(AgyTheme.glassSheetCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(AgyTheme.glassHighlightEdge.opacity(0.45), lineWidth: 0.5)
            }
        }
        .buttonStyle(SubtleScaleButtonStyle())
    }
}
