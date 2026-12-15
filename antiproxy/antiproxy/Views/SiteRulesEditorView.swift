import SwiftUI

/// 域名级浏览器读取与脚本执行权限规则编辑器（支持全局默认与单个项目覆写共用）
struct SiteRulesEditorView: View {
    let title: String
    let subtitle: String
    let grants: PermissionGrantsInfo
    let onUpdateGrants: (PermissionGrantsInfo) -> Void

    @State private var hostInput: String = ""
    @State private var newMode: SiteRuleMode = .allow

    private var rules: [BrowserSiteRule] {
        extractBrowserSiteRules(grants)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(AgyTheme.secondaryText)
                .padding(.horizontal, 4)

            VStack(spacing: 0) {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(AgyTheme.tertiaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)

                Divider().overlay(AgyTheme.divider)

                if rules.isEmpty {
                    Text("暂无站点规则，当前按上方全局策略执行")
                        .font(.footnote)
                        .foregroundStyle(AgyTheme.tertiaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                } else {
                    ForEach(Array(rules.enumerated()), id: \.element.id) { idx, rule in
                        ruleRow(rule)
                        if idx < rules.count - 1 {
                            Divider()
                                .overlay(AgyTheme.divider)
                                .padding(.leading, 16)
                        }
                    }
                }

                Divider().overlay(AgyTheme.divider)

                addRuleSection
            }
            .background(AgyTheme.surfaceGroup, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private func ruleRow(_ rule: BrowserSiteRule) -> some View {
        HStack(spacing: 10) {
            Text(rule.host)
                .font(.system(.footnote, design: .monospaced).weight(.medium))
                .foregroundStyle(AgyTheme.primaryText)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)

            Picker(
                "规则策略",
                selection: Binding(
                    get: { rule.mode },
                    set: { targetMode in
                        if targetMode != rule.mode {
                            onUpdateGrants(applyBrowserSiteRule(grants: grants, rawHost: rule.host, newMode: targetMode))
                        }
                    }
                )
            ) {
                ForEach(SiteRuleMode.allCases) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 148)

            Button {
                AgyHaptics.light()
                onUpdateGrants(applyBrowserSiteRule(grants: grants, rawHost: rule.host, newMode: nil))
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(AgyTheme.tertiaryText)
                    .frame(width: 26, height: 26)
                    .background(AgyTheme.pillBackground, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("删除规则")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var addRuleSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TextField("输入域名，例如 github.com", text: $hostInput)
                    .textFieldStyle(.plain)
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(AgyTheme.primaryText)
                    .autocorrectionDisabled()
                    #if !os(macOS)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    #endif
                    .onSubmit {
                        addRule()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(AgyTheme.pillBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                Button {
                    addRule()
                } label: {
                    Label("添加", systemImage: "plus")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(AgyTheme.brandAccent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(SubtleScaleButtonStyle())
                .disabled(hostInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .opacity(hostInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.5 : 1.0)
            }

            HStack(spacing: 10) {
                Text("新增策略")
                    .font(.caption)
                    .foregroundStyle(AgyTheme.secondaryText)

                Picker("新增策略", selection: $newMode) {
                    ForEach(SiteRuleMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 180)

                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func addRule() {
        let trimmed = hostInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let updated = applyBrowserSiteRule(grants: grants, rawHost: trimmed, newMode: newMode)
        if updated != grants {
            AgyHaptics.light()
            onUpdateGrants(updated)
            hostInput = ""
        }
    }
}
