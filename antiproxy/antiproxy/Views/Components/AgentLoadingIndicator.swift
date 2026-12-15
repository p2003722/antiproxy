import Foundation
import SwiftUI

/// 2×2 四圆点顺时针脉冲数学核（对应官方 1.4s 周期与 32 帧动画曲线）
nonisolated enum AgentLoadingMath {
    static let periodMs: Int64 = 1400

    static let opacityTable: [Float] = [
        0.20, 0.24, 0.31, 0.42, 0.56, 0.70, 0.83, 0.92,
        0.98, 1.00, 1.00, 0.99, 0.97, 0.95, 0.92, 0.89,
        0.84, 0.79, 0.74, 0.68, 0.62, 0.56, 0.50, 0.44,
        0.39, 0.34, 0.30, 0.27, 0.24, 0.22, 0.21, 0.20
    ]

    static func computeProgress(uptimeMs: Int64) -> Float {
        let mod = ((uptimeMs % periodMs) + periodMs) % periodMs
        return Float(mod) / Float(periodMs)
    }

    static func sampleDotAlpha(phase: Float) -> Float {
        var normalized = phase.truncatingRemainder(dividingBy: 1.0)
        if normalized < 0 { normalized += 1.0 }
        let tableCount = opacityTable.count
        let scaled = normalized * Float(tableCount)
        let rawIdx = Int(scaled)
        let idx = ((rawIdx % tableCount) + tableCount) % tableCount
        let nextIdx = (idx + 1) % tableCount
        let frac = min(1.0, max(0.0, scaled - Float(rawIdx)))
        let a0 = opacityTable[idx]
        let a1 = opacityTable[nextIdx]
        return a0 + (a1 - a0) * frac
    }

    /// 计算同一全局进度下四个圆点透明度，顺序固定为 `[左上, 右上, 右下, 左下]`，呈现顺时针脉冲
    static func computeDotAlphas(progress: Float) -> [Float] {
        [
            sampleDotAlpha(phase: progress),
            sampleDotAlpha(phase: progress + 0.75),
            sampleDotAlpha(phase: progress + 0.50),
            sampleDotAlpha(phase: progress + 0.25)
        ]
    }
}

/// Antigravity 原生 2×2 四圆点顺时针加载指示器（使用 TimelineView 帧时钟保证实时流畅驱动且同屏相位一致）
struct AgentLoadingIndicator: View {
    var size: CGFloat = 16
    var color: Color = .primary
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: reduceMotion)) { timeline in
            let alphas = resolvedAlphas(for: timeline.date)
            let dotDiameter = min(size * 0.40, max(2.5, size * 0.28))
            let gap = min(max(0, size - dotDiameter * 2), max(1.8, size * 0.14))

            VStack(spacing: gap) {
                HStack(spacing: gap) {
                    pulseDot(alpha: alphas[0], diameter: dotDiameter) // 左上
                    pulseDot(alpha: alphas[1], diameter: dotDiameter) // 右上
                }
                HStack(spacing: gap) {
                    pulseDot(alpha: alphas[3], diameter: dotDiameter) // 左下
                    pulseDot(alpha: alphas[2], diameter: dotDiameter) // 右下
                }
            }
            .frame(width: size, height: size)
        }
        .accessibilityLabel("正在处理中")
    }

    private func resolvedAlphas(for date: Date) -> [Float] {
        if reduceMotion {
            return [0.80, 0.80, 0.80, 0.80]
        }
        let epochMs = Int64((date.timeIntervalSinceReferenceDate * 1000.0).rounded())
        let progress = AgentLoadingMath.computeProgress(uptimeMs: epochMs)
        return AgentLoadingMath.computeDotAlphas(progress: progress)
    }

    private func pulseDot(alpha: Float, diameter: CGFloat) -> some View {
        let opacity = Double(alpha)
        let scale = 0.80 + 0.20 * opacity
        return Circle()
            .fill(color)
            .opacity(opacity)
            .scaleEffect(scale)
            .frame(width: diameter, height: diameter)
    }
}
