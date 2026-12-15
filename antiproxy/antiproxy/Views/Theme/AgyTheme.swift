import Foundation
import ImageIO
import SwiftUI
#if canImport(UIKit)
import Photos
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - 动态色板与轻量交互样式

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

    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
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

// MARK: - 语义设计系统色板

enum AgyTheme {
    static let pageBackground = Color(light: Color(hex: 0xFFFFFF), dark: Color(hex: 0x111113))
    static let sheetBackground = Color(light: Color(hex: 0xF5F6F8), dark: Color(hex: 0x17171A))
    static let surfaceGroup = Color(light: Color(hex: 0xFFFFFF), dark: Color(hex: 0x202024))
    static let surfaceMaterial = Color(light: Color(hex: 0xF3F4F6), dark: Color(hex: 0x1C1C1F))
    static let surfaceElevated = Color(light: Color(hex: 0xF3F4F6), dark: Color(hex: 0x232327))
    static let pillBackground = Color(light: Color(hex: 0xF1F2F5), dark: Color(hex: 0x222226))
    static let primaryText = Color(light: Color(hex: 0x111318), dark: Color(hex: 0xF2F2F4))
    static let secondaryText = Color(light: Color(hex: 0x59606E), dark: Color(hex: 0x98989F))
    static let tertiaryText = Color(light: Color(hex: 0x8C93A1), dark: Color(hex: 0x68686F))
    static let accentFill = Color(light: Color(hex: 0x111318), dark: Color(hex: 0xF2F2F4))
    static let onAccentText = Color(light: Color(hex: 0xFFFFFF), dark: Color(hex: 0x111113))
    static let brandAccent = Color(light: Color(hex: 0x2563EB), dark: Color(hex: 0x4F8BFF))
    static let brandAccentSoft = Color(light: Color(hex: 0x2563EB, alpha: 0.10), dark: Color(hex: 0x4F8BFF, alpha: 0.16))
    /// 列表/侧边栏当前选中行柔和品牌高亮底色
    static let selectedRowBackground = Color(light: Color(hex: 0x2563EB, alpha: 0.11), dark: Color(hex: 0x4F8BFF, alpha: 0.20))
    /// 列表/侧边栏当前选中行柔和描边
    static let selectedRowBorder = Color(light: Color(hex: 0x2563EB, alpha: 0.24), dark: Color(hex: 0x4F8BFF, alpha: 0.34))
    static let userBubbleBg = Color(light: Color(hex: 0xF0F2F5), dark: Color(hex: 0x2B2B2F))
    static let userBubbleText = Color(light: Color(hex: 0x111318), dark: Color(hex: 0xF2F2F4))
    static let divider = Color(light: Color(hex: 0x111318, alpha: 0.08), dark: Color(hex: 0x27272B))
    static let border = Color(light: Color(hex: 0x111318, alpha: 0.11), dark: Color(hex: 0x323237))
    static let statusGreen = Color(light: Color(hex: 0x16A34A), dark: Color(hex: 0x22C55E))
    static let statusOrange = Color(light: Color(hex: 0xD97706), dark: Color(hex: 0xF59E0B))
    static let statusRed = Color(light: Color(hex: 0xDC2626), dark: Color(hex: 0xEF4444))
    static let codeBackground = Color(light: Color(hex: 0xF6F8FA), dark: Color(hex: 0x18181C))
    static let inlineCodeBackground = Color(light: Color(hex: 0x111318, alpha: 0.055), dark: Color(hex: 0xFFFFFF, alpha: 0.10))
    static let diffAddBackground = Color(light: Color(hex: 0x16A34A, alpha: 0.12), dark: Color(hex: 0x22C55E, alpha: 0.15))
    static let diffDelBackground = Color(light: Color(hex: 0xDC2626, alpha: 0.12), dark: Color(hex: 0xEF4444, alpha: 0.15))

    // MARK: - iOS 27 Liquid Glass 表面与通透弹窗语义色

    /// 悬浮玻璃顶栏/输入舱柔和磨砂微调色（既保留物理折射，又保证底层文字滚动时锐利可读）
    static let glassSurfaceTint = Color(light: Color(hex: 0xFAFBFD, alpha: 0.72), dark: Color(hex: 0x1D1F26, alpha: 0.74))
    /// 输入舱主体微磨砂色（浅色偏洁白柔光，深色偏深炭微透）
    static let composerGlassTint = Color(light: Color(hex: 0xFFFFFF, alpha: 0.74), dark: Color(hex: 0x1F2128, alpha: 0.78))
    /// 液态玻璃容器内部二级微按钮填充（绝不叠加实心灰底）
    static let glassInnerControl = Color(light: Color(hex: 0x111318, alpha: 0.055), dark: Color(hex: 0xFFFFFF, alpha: 0.10))
    /// 系统原生 Liquid Glass Sheet 内部轻通透分组卡片填充
    static let glassSheetCard = Color(light: Color(hex: 0xFFFFFF, alpha: 0.56), dark: Color(hex: 0xFFFFFF, alpha: 0.075))
    /// 玻璃边缘高光发丝描边
    static let glassHighlightEdge = Color(light: Color(hex: 0xFFFFFF, alpha: 0.75), dark: Color(hex: 0xFFFFFF, alpha: 0.18))
    /// 液态玻璃柔光漫反射投影
    static let glassShadow = Color(light: Color(hex: 0x000000, alpha: 0.085), dark: Color(hex: 0x000000, alpha: 0.42))
}

// MARK: - 跨平台剪贴板工具

@MainActor
enum AgyClipboard {
    @discardableResult
    static func copy(_ text: String) -> Bool {
        guard !text.isEmpty else { return false }
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        return true
        #elseif canImport(AppKit)
        NSPasteboard.general.clearContents()
        return NSPasteboard.general.setString(text, forType: .string)
        #else
        return false
        #endif
    }

    static func readString() -> String? {
        #if canImport(UIKit)
        return UIPasteboard.general.string
        #elseif canImport(AppKit)
        return NSPasteboard.general.string(forType: .string)
        #else
        return nil
        #endif
    }
}

// MARK: - 防 OOM 图片下采样解码器

nonisolated enum AgyImageDecoder {
    static func decodeCGImage(from data: Data, maxPixelSize: Int = 1280) -> CGImage? {
        guard !data.isEmpty else { return nil }
        let options: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, options as CFDictionary) else {
            return nil
        }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(64, maxPixelSize)
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary)
    }

    static func decodeDataURLBytes(_ dataURL: String) -> Data? {
        guard dataURL.lowercased().hasPrefix("data:image/"),
              let commaIdx = dataURL.firstIndex(of: ",") else {
            return nil
        }
        let bodyStart = dataURL.index(after: commaIdx)
        guard bodyStart < dataURL.endIndex else { return nil }
        return Data(base64Encoded: String(dataURL[bodyStart...]), options: .ignoreUnknownCharacters)
    }

    static func decodeImage(from data: Data, maxPixelSize: Int = 1280) -> Image? {
        guard let cg = decodeCGImage(from: data, maxPixelSize: maxPixelSize) else { return nil }
        return Image(decorative: cg, scale: 1.0)
    }

    static func decodeImage(fromDataURL dataURL: String, maxPixelSize: Int = 720) -> Image? {
        guard let bytes = decodeDataURLBytes(dataURL) else { return nil }
        return decodeImage(from: bytes, maxPixelSize: maxPixelSize)
    }
}

// MARK: - 跨平台图片保存器

enum AgyMediaSaver {
    @MainActor
    static func saveImage(_ data: Data, fileName: String) async -> Bool {
        guard !data.isEmpty else { return false }
        #if os(iOS)
        let currentStatus = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        let granted: Bool
        if currentStatus == .authorized || currentStatus == .limited {
            granted = true
        } else if currentStatus == .notDetermined {
            let newStatus = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            granted = newStatus == .authorized || newStatus == .limited
        } else {
            granted = false
        }
        guard granted else { return false }

        return await withCheckedContinuation { continuation in
            PHPhotoLibrary.shared().performChanges({
                let request = PHAssetCreationRequest.forAsset()
                let options = PHAssetResourceCreationOptions()
                options.originalFilename = fileName.isEmpty ? "antigravity.png" : fileName
                request.addResource(with: .photo, data: data, options: options)
            }) { success, _ in
                continuation.resume(returning: success)
            }
        }
        #elseif os(macOS)
        do {
            let dir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            let cleanName = fileName.trimmingCharacters(in: .whitespacesAndNewlines)
            let baseName = cleanName.isEmpty ? "antigravity_\(Int(Date.now.timeIntervalSince1970)).png" : cleanName
            let target = dir.appendingPathComponent(baseName)
            try data.write(to: target, options: .atomic)
            return true
        } catch {
            return false
        }
        #else
        return false
        #endif
    }
}
