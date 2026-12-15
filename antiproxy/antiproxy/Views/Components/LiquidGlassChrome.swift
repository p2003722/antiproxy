import SwiftUI

// MARK: - 原生 Liquid Glass 容器修饰符

extension View {
    @ViewBuilder
    func agyGlassCapsule(interactive: Bool = true, tint: Color? = nil, shadowed: Bool = true) -> some View {
        let baseGlass: Glass = {
            let g: Glass = tint.map { Glass.regular.tint($0) } ?? .regular
            return interactive ? g.interactive() : g
        }()
        if shadowed {
            self
                .glassEffect(baseGlass, in: .capsule)
                .shadow(color: AgyTheme.glassShadow, radius: 10, x: 0, y: 4)
        } else {
            self.glassEffect(baseGlass, in: .capsule)
        }
    }

    @ViewBuilder
    func agyGlassCard(cornerRadius: CGFloat = 20, interactive: Bool = false, tint: Color? = nil, shadowed: Bool = true) -> some View {
        let baseGlass: Glass = {
            let g: Glass = tint.map { Glass.regular.tint($0) } ?? .regular
            return interactive ? g.interactive() : g
        }()
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if shadowed {
            self
                .glassEffect(baseGlass, in: shape)
                .shadow(color: AgyTheme.glassShadow, radius: 16, x: 0, y: 6)
        } else {
            self.glassEffect(baseGlass, in: shape)
        }
    }

    @ViewBuilder
    func agyGlassCircle(interactive: Bool = true, tint: Color? = nil, shadowed: Bool = true) -> some View {
        let baseGlass: Glass = {
            let g: Glass = tint.map { Glass.regular.tint($0) } ?? .regular
            return interactive ? g.interactive() : g
        }()
        if shadowed {
            self
                .glassEffect(baseGlass, in: .circle)
                .shadow(color: AgyTheme.glassShadow, radius: 10, x: 0, y: 4)
        } else {
            self.glassEffect(baseGlass, in: .circle)
        }
    }
}

// MARK: - 滚动边缘渐隐雾幕（对齐安卓 ProgressiveScrollEdgeMist 曲线，防玻璃空隙透脏字）

enum EdgeMistDirection {
    case top
    case bottom
}

struct ProgressiveScrollEdgeMist: View {
    let direction: EdgeMistDirection
    var height: CGFloat = 26

    var body: some View {
        let bg = AgyTheme.pageBackground
        LinearGradient(
            stops: direction == .top
                ? [
                    .init(color: bg, location: 0.0),
                    .init(color: bg.opacity(0.96), location: 0.54),
                    .init(color: bg.opacity(0.78), location: 0.80),
                    .init(color: .clear, location: 1.0)
                ]
                : [
                    .init(color: .clear, location: 0.0),
                    .init(color: bg.opacity(0.72), location: 0.38),
                    .init(color: bg.opacity(0.97), location: 1.0)
                ],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: height)
        .allowsHitTesting(false)
    }
}

// MARK: - WorkBuddy 定制几何矢量图标

struct WorkBuddyMenuGlyph: View {
    var color: Color = AgyTheme.primaryText
    var size: CGFloat = 16

    var body: some View {
        Canvas { context, canvasSize in
            let stroke = max(1.6, size * 0.125)
            let y1 = canvasSize.height * 0.34
            let y2 = canvasSize.height * 0.68
            let xStart = canvasSize.width * 0.08

            var p1 = Path()
            p1.move(to: CGPoint(x: xStart, y: y1))
            p1.addLine(to: CGPoint(x: canvasSize.width * 0.94, y: y1))
            context.stroke(p1, with: .color(color), style: StrokeStyle(lineWidth: stroke, lineCap: .round))

            var p2 = Path()
            p2.move(to: CGPoint(x: xStart, y: y2))
            p2.addLine(to: CGPoint(x: canvasSize.width * 0.62, y: y2))
            context.stroke(p2, with: .color(color), style: StrokeStyle(lineWidth: stroke, lineCap: .round))
        }
        .frame(width: size, height: size)
    }
}

struct WorkBuddyMonitorBadgeIcon: View {
    var iconColor: Color = AgyTheme.primaryText
    var dotColor: Color = AgyTheme.statusGreen
    var badgeRingColor: Color = AgyTheme.pageBackground
    var size: CGFloat = 16

    var body: some View {
        Canvas { context, canvasSize in
            let w = canvasSize.width
            let h = canvasSize.height
            let stroke = max(1.3, size * 0.105)

            let screenRect = CGRect(x: w * 0.08, y: h * 0.16, width: w * 0.78, height: h * 0.56)
            let screenPath = RoundedRectangle(cornerRadius: w * 0.16, style: .continuous).path(in: screenRect)
            context.stroke(screenPath, with: .color(iconColor), style: StrokeStyle(lineWidth: stroke))

            var stand = Path()
            stand.move(to: CGPoint(x: w * 0.47, y: h * 0.72))
            stand.addLine(to: CGPoint(x: w * 0.47, y: h * 0.87))
            stand.move(to: CGPoint(x: w * 0.28, y: h * 0.87))
            stand.addLine(to: CGPoint(x: w * 0.66, y: h * 0.87))
            context.stroke(stand, with: .color(iconColor), style: StrokeStyle(lineWidth: stroke, lineCap: .round))

            let dotCenter = CGPoint(x: w * 0.82, y: h * 0.22)
            let dotRadius = w * 0.17
            let ringRadius = dotRadius + stroke * 0.75
            context.fill(
                Path(ellipseIn: CGRect(
                    x: dotCenter.x - ringRadius,
                    y: dotCenter.y - ringRadius,
                    width: ringRadius * 2,
                    height: ringRadius * 2
                )),
                with: .color(badgeRingColor)
            )
            context.fill(
                Path(ellipseIn: CGRect(
                    x: dotCenter.x - dotRadius,
                    y: dotCenter.y - dotRadius,
                    width: dotRadius * 2,
                    height: dotRadius * 2
                )),
                with: .color(dotColor)
            )
        }
        .frame(width: size, height: size)
    }
}

struct WorkBuddyChatPlusGlyph: View {
    var color: Color = AgyTheme.primaryText
    var size: CGFloat = 18

    var body: some View {
        Canvas { context, canvasSize in
            let w = canvasSize.width
            let h = canvasSize.height
            let stroke = max(1.4, size * 0.095)

            let bubbleRect = CGRect(x: w * 0.11, y: h * 0.13, width: w * 0.78, height: h * 0.68)
            let bubblePath = RoundedRectangle(cornerRadius: w * 0.26, style: .continuous).path(in: bubbleRect)
            context.stroke(bubblePath, with: .color(color), style: StrokeStyle(lineWidth: stroke))

            var tail = Path()
            tail.move(to: CGPoint(x: w * 0.28, y: h * 0.80))
            tail.addLine(to: CGPoint(x: w * 0.22, y: h * 0.90))
            context.stroke(tail, with: .color(color), style: StrokeStyle(lineWidth: stroke, lineCap: .round))

            let cx = w * 0.50
            let cy = h * 0.47
            let arm = w * 0.15
            var plus = Path()
            plus.move(to: CGPoint(x: cx - arm, y: cy))
            plus.addLine(to: CGPoint(x: cx + arm, y: cy))
            plus.move(to: CGPoint(x: cx, y: cy - arm))
            plus.addLine(to: CGPoint(x: cx, y: cy + arm))
            context.stroke(plus, with: .color(color), style: StrokeStyle(lineWidth: stroke, lineCap: .round))
        }
        .frame(width: size, height: size)
    }
}

// MARK: - 模型家族品牌矢量徽章

nonisolated enum ModelBrandFamily: Sendable {
    case orchestrator
    case gemini
    case claude
    case other

    static func classify(name: String, isOrchestrator: Bool = false) -> ModelBrandFamily {
        if isOrchestrator { return .orchestrator }
        let lower = name.lowercased()
        if lower.contains("orchestrator") || lower.contains("coordinator") {
            return .orchestrator
        }
        if lower.contains("gemini") {
            return .gemini
        }
        if lower.contains("claude") || lower.contains("anthropic") {
            return .claude
        }
        return .other
    }
}

struct ModelFamilyGlyph: View {
    let family: ModelBrandFamily
    var highlighted: Bool = false

    private var colors: (bg: Color, fg: Color) {
        switch family {
        case .orchestrator:
            let fg = Color(light: Color(hex: 0x4F46E5), dark: Color(hex: 0x818CF8))
            return (fg.opacity(highlighted ? 0.18 : 0.11), fg)
        case .gemini:
            let fg = AgyTheme.brandAccent
            return (fg.opacity(highlighted ? 0.18 : 0.11), fg)
        case .claude:
            let fg = Color(light: Color(hex: 0xC25E28), dark: Color(hex: 0xF59E6C))
            return (fg.opacity(highlighted ? 0.20 : 0.12), fg)
        case .other:
            return (AgyTheme.surfaceElevated, AgyTheme.secondaryText)
        }
    }

    var body: some View {
        let palette = colors
        ZStack {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(palette.bg)
            Canvas { context, canvasSize in
                let w = canvasSize.width
                let h = canvasSize.height
                let cx = w / 2.0
                let cy = h / 2.0

                switch family {
                case .gemini:
                    let rOuter = w * 0.44
                    let rInner = w * 0.14
                    var p = Path()
                    p.move(to: CGPoint(x: cx, y: cy - rOuter))
                    p.addQuadCurve(to: CGPoint(x: cx + rOuter, y: cy), control: CGPoint(x: cx, y: cy))
                    p.addQuadCurve(to: CGPoint(x: cx, y: cy + rOuter), control: CGPoint(x: cx, y: cy))
                    p.addQuadCurve(to: CGPoint(x: cx - rOuter, y: cy), control: CGPoint(x: cx, y: cy))
                    p.addQuadCurve(to: CGPoint(x: cx, y: cy - rOuter), control: CGPoint(x: cx, y: cy))
                    p.closeSubpath()
                    context.fill(p, with: .color(palette.fg))
                    let dotR = rInner * 0.35
                    context.fill(
                        Path(ellipseIn: CGRect(x: cx - dotR, y: cy - dotR, width: dotR * 2, height: dotR * 2)),
                        with: .color(palette.fg)
                    )

                case .orchestrator:
                    let rMain = w * 0.36
                    let mainCx = w * 0.42
                    let mainCy = h * 0.56
                    var pMain = Path()
                    pMain.move(to: CGPoint(x: mainCx, y: mainCy - rMain))
                    pMain.addQuadCurve(to: CGPoint(x: mainCx + rMain, y: mainCy), control: CGPoint(x: mainCx, y: mainCy))
                    pMain.addQuadCurve(to: CGPoint(x: mainCx, y: mainCy + rMain), control: CGPoint(x: mainCx, y: mainCy))
                    pMain.addQuadCurve(to: CGPoint(x: mainCx - rMain, y: mainCy), control: CGPoint(x: mainCx, y: mainCy))
                    pMain.addQuadCurve(to: CGPoint(x: mainCx, y: mainCy - rMain), control: CGPoint(x: mainCx, y: mainCy))
                    pMain.closeSubpath()
                    context.fill(pMain, with: .color(palette.fg))

                    let rSub = w * 0.18
                    let subCx = w * 0.78
                    let subCy = h * 0.24
                    var pSub = Path()
                    pSub.move(to: CGPoint(x: subCx, y: subCy - rSub))
                    pSub.addQuadCurve(to: CGPoint(x: subCx + rSub, y: subCy), control: CGPoint(x: subCx, y: subCy))
                    pSub.addQuadCurve(to: CGPoint(x: subCx, y: subCy + rSub), control: CGPoint(x: subCx, y: subCy))
                    pSub.addQuadCurve(to: CGPoint(x: subCx - rSub, y: subCy), control: CGPoint(x: subCx, y: subCy))
                    pSub.addQuadCurve(to: CGPoint(x: subCx, y: subCy - rSub), control: CGPoint(x: subCx, y: subCy))
                    pSub.closeSubpath()
                    context.fill(pSub, with: .color(palette.fg.opacity(0.8)))

                case .claude:
                    let outerR = w * 0.43
                    let innerR = w * 0.10
                    let rays = 8
                    for idx in 0..<rays {
                        let angle = (Double(idx) * (360.0 / Double(rays))) * (.pi / 180.0)
                        let sx = cx + innerR * cos(angle)
                        let sy = cy + innerR * sin(angle)
                        let ex = cx + outerR * cos(angle)
                        let ey = cy + outerR * sin(angle)
                        var ray = Path()
                        ray.move(to: CGPoint(x: sx, y: sy))
                        ray.addLine(to: CGPoint(x: ex, y: ey))
                        context.stroke(ray, with: .color(palette.fg), style: StrokeStyle(lineWidth: w * 0.115, lineCap: .round))
                    }

                case .other:
                    let outer = Path(ellipseIn: CGRect(
                        x: cx - w * 0.34,
                        y: cy - w * 0.34,
                        width: w * 0.68,
                        height: w * 0.68
                    ))
                    context.stroke(outer, with: .color(palette.fg), style: StrokeStyle(lineWidth: w * 0.12))
                    let inner = Path(ellipseIn: CGRect(
                        x: cx - w * 0.13,
                        y: cy - w * 0.13,
                        width: w * 0.26,
                        height: w * 0.26
                    ))
                    context.fill(inner, with: .color(palette.fg))
                }
            }
            .frame(width: 17, height: 17)
        }
        .frame(width: 32, height: 32)
    }
}
