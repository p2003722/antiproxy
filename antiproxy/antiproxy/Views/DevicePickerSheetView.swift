import SwiftUI

/// 选择远程 Antigravity 电脑主机弹窗
struct DevicePickerSheetView: View {
    let controller: RemoteWorkspaceController
    let onDismiss: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if controller.instances.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "desktopcomputer")
                                .font(.largeTitle)
                                .foregroundStyle(AgyTheme.tertiaryText)
                            Text("暂未检测到可用的 Antigravity 电脑主机")
                                .font(.subheadline)
                                .foregroundStyle(AgyTheme.secondaryText)
                            Button("刷新主机列表") {
                                Task { await controller.startOrRefresh() }
                            }
                            .buttonStyle(.bordered)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 32)
                        .background(AgyTheme.glassSheetCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(controller.instances.enumerated()), id: \.element.id) { idx, inst in
                                let isSelected = inst.uuid == controller.selectedInstanceUuid
                                let online = controller.isInstanceAvailable(inst.status)
                                let isCloud = inst.name.localizedCaseInsensitiveContains("cloud") || inst.name.contains("云")

                                Button {
                                    AgyHaptics.selection()
                                    controller.selectInstance(inst.uuid)
                                    onDismiss()
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: isCloud ? "cloud" : "desktopcomputer")
                                            .font(.title3)
                                            .foregroundStyle(online ? AgyTheme.primaryText : AgyTheme.tertiaryText)
                                            .frame(width: 28)

                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(inst.name)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(AgyTheme.primaryText)
                                                .lineLimit(1)

                                            HStack(spacing: 6) {
                                                Circle()
                                                    .fill(online ? AgyTheme.statusGreen : AgyTheme.tertiaryText)
                                                    .frame(width: 6, height: 6)
                                                Text(online ? "在线" : "离线")
                                                    .font(.caption2)
                                                    .foregroundStyle(online ? AgyTheme.statusGreen : AgyTheme.tertiaryText)
                                                if !inst.version.isEmpty {
                                                    Text("· v\(inst.version)")
                                                        .font(.caption2)
                                                        .foregroundStyle(AgyTheme.tertiaryText)
                                                }
                                            }
                                        }

                                        Spacer()

                                        if isSelected {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.body)
                                                .foregroundStyle(AgyTheme.brandAccent)
                                        }
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 14)
                                    .contentShape(.rect)
                                }
                                .buttonStyle(.plain)

                                if idx + 1 < controller.instances.count {
                                    Divider().overlay(AgyTheme.divider).padding(.horizontal, 16)
                                }
                            }
                        }
                        .background(AgyTheme.glassSheetCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
                .padding(16)
            }
            .navigationTitle("选择设备")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        Task { await controller.startOrRefresh() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("刷新设备")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { onDismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
