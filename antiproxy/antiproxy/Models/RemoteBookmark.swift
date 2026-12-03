import Foundation

/// 自动捕获并记忆的用户远程主机设备模型（面向大众通用，不含任何硬编码个人设备）
nonisolated struct RememberedDevice: Codable, Identifiable, Equatable, Hashable, Sendable {
    /// 远程主机路由标识（对应 /r/<slug> 中的唯一机器标识）
    var id: String { deviceSlug }
    var deviceSlug: String
    /// 自动识别或用户自定义的设备名称
    var displayName: String
    /// 最近一次停留的项目名称（可选）
    var lastProjectName: String = ""
    /// 最近一次访问的完整 URL（含会话参数，便于无缝恢复）
    var lastURLString: String
    var lastVisitedAt: Date = Date()

    /// 官方通用远程设备大厅入口
    static let officialPortalURL = "https://antigravity.google.com"

    /// 设备根工作台地址（不带单次对话查询参数）
    var rootDeviceURL: String {
        "https://antigravity.google.com/r/\(deviceSlug)"
    }

    var subtitleText: String {
        if !lastProjectName.isEmpty {
            return "最近项目：\(lastProjectName)"
        }
        return "设备标识：\(String(deviceSlug.prefix(12)))"
    }
}

/// 网页输入区已选中的待发送附件（图片缩略图或文件）
nonisolated struct RemoteAttachment: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let name: String
    let isImage: Bool
    /// 图片 DataURL（如 data:image/png;base64,...）用于在原生界面渲染缩略图
    let thumbnailDataURL: String?
}

/// 底部快捷操作指令微标签定义
nonisolated struct QuickSlashCommand: Identifiable, Hashable, Sendable {
    let id: String
    let label: String
    let commandText: String
    let systemImage: String
    let autoSubmit: Bool

    static let presets: [QuickSlashCommand] = [
        QuickSlashCommand(id: "plan", label: "/plan", commandText: "/plan ", systemImage: "sparkles", autoSubmit: false),
        QuickSlashCommand(id: "boost", label: "/boost", commandText: "/boost ", systemImage: "bolt", autoSubmit: false),
        QuickSlashCommand(id: "compact", label: "/compact", commandText: "/compact", systemImage: "arrow.down.right.and.arrow.up.left", autoSubmit: true),
        QuickSlashCommand(id: "continue", label: "继续", commandText: "继续", systemImage: "play", autoSubmit: true),
        QuickSlashCommand(id: "status", label: "查看进度", commandText: "汇报一下当前任务进度和遇到的问题", systemImage: "text.line.first.and.arrowtriangle.forward", autoSubmit: true)
    ]
}
