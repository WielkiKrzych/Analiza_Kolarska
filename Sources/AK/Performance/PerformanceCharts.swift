import Foundation
import SwiftUI
#if canImport(AppKit)
import AppKit
import UniformTypeIdentifiers
#endif

// MARK: - Shared visual components

enum AKPerfTheme {
    static let pageBackground = Color(akHex: "#0e1117")
    static let cardBackground = Color(akHex: "#161b22")
    static let chartBackground = Color(akHex: "#111827")
    static let axisColor = Color(akHex: "#8b949e")
    static let gridColor = Color.white.opacity(0.06)
    static let text = Color(akHex: "#e6edf3")
    static let mutedText = Color(akHex: "#9da7b3")
    static let infoBackground = Color(akHex: "#12263f")
    static let warningBackground = Color(akHex: "#3b2f0b")
    static let errorBackground = Color(akHex: "#3d1214")
    static let successBackground = Color(akHex: "#10331e")
    static let power = Color(akHex: "#00cc96")
    static let hr = Color(akHex: "#ef553b")
    static let smo2 = Color(akHex: "#ab63fa")
    static let ve = Color(akHex: "#ffa15a")
}

enum AKPerfCalloutKind {
    case info, warning, error, success
}

struct AKPerfCallout: View {
    let kind: AKPerfCalloutKind
    let text: String

    private var icon: String {
        switch kind {
        case .info: return "ℹ️"
        case .warning: return "⚠️"
        case .error: return "❌"
        case .success: return "✅"
        }
    }

    private var background: Color {
        switch kind {
        case .info: return AKPerfTheme.infoBackground
        case .warning: return AKPerfTheme.warningBackground
        case .error: return AKPerfTheme.errorBackground
        case .success: return AKPerfTheme.successBackground
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(icon)
            AKPerfMarkdownText(text: text)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(10)
        .background(background.opacity(0.7))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.12)))
        .cornerRadius(8)
    }
}

struct AKPerfMarkdownText: View {
    let text: String
    var body: some View {
        if let attributed = try? AttributedString(
            markdown: text,
            options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            Text(attributed)
                .font(.system(size: 12))
                .foregroundColor(AKPerfTheme.text)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        } else {
            Text(text)
                .font(.system(size: 12))
                .foregroundColor(AKPerfTheme.text)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }
}


// MARK: - AKPerfExpander view state
final class AKPerfExpanderState: ObservableObject {
    @Published var isExpanded: Bool = false
}

struct AKPerfExpander<Content: View>: View {
    @StateObject private var state: AKPerfExpanderState
    let title: String
    var initiallyExpanded: Bool = false
    let content: () -> Content

    init(title: String, initiallyExpanded: Bool = false, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.initiallyExpanded = initiallyExpanded
        self.content = content
        let initial = AKPerfExpanderState()
        initial.isExpanded = initiallyExpanded
        _state = StateObject(wrappedValue: initial)
    }

    var body: some View {
        DisclosureGroup(title, isExpanded: Binding(get: { state.isExpanded }, set: { state.isExpanded = $0 })) {
            content()
                .padding(.top, 6)
        }
        .font(.system(size: 13))
        .foregroundColor(AKPerfTheme.text)
        .padding(8)
        .background(AKPerfTheme.cardBackground.opacity(0.6))
        .cornerRadius(8)
    }
}

enum AKPerfDeltaColor {
    case normal, inverse, off
}

struct AKPerfMetricCard: View {
    let label: String
    let value: String
    var delta: String? = nil
    var deltaColor: AKPerfDeltaColor = .off
    var help: String? = nil
    var caption: String? = nil

    private var deltaTint: Color {
        guard let delta = delta, !delta.isEmpty else { return AKPerfTheme.mutedText }
        let positive = !delta.hasPrefix("-")
        switch deltaColor {
        case .off: return AKPerfTheme.mutedText
        case .normal: return positive ? Color(akHex: "#2ecc71") : Color(akHex: "#ef553b")
        case .inverse: return positive ? Color(akHex: "#ef553b") : Color(akHex: "#2ecc71")
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 11))
                .foregroundColor(AKPerfTheme.mutedText)
                .lineLimit(2)
            Text(value)
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(AKPerfTheme.text)
            if let delta = delta {
                Text(delta)
                    .font(.system(size: 11))
                    .foregroundColor(deltaTint)
            }
            if let caption = caption {
                Text(caption)
                    .font(.system(size: 10))
                    .foregroundColor(AKPerfTheme.mutedText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(AKPerfTheme.cardBackground)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.08)))
        .cornerRadius(8)
    }

    var body: some View {
        if let help = help {
            content.help(Text(help))
        } else {
            content
        }
    }
}

struct AKPerfColumns<Content: View>: View {
    let count: Int
    let content: () -> Content
    init(_ count: Int, @ViewBuilder content: @escaping () -> Content) {
        self.count = count
        self.content = content
    }
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            content()
        }
    }
}

struct AKPerfSectionTitle: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 17, weight: .semibold))
            .foregroundColor(AKPerfTheme.text)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct AKPerfHeader: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 22, weight: .bold))
            .foregroundColor(AKPerfTheme.text)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct AKPerfDivider: View {
    var body: some View {
        Divider().overlay(Color.white.opacity(0.12))
    }
}

enum AKPerfSavePanel {
    static func save(text: String, defaultName: String) {
        #if canImport(AppKit)
        let panel = NSSavePanel()
        panel.nameFieldStringValue = defaultName
        panel.allowedContentTypes = [.json]
        if panel.runModal() == .OK, let url = panel.url {
            try? text.data(using: .utf8)?.write(to: url)
        }
        #endif
    }

    static func copyToPasteboard(_ text: String) {
        #if canImport(AppKit)
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        #endif
    }
}

// MARK: - Line / bar / pie chart models and Canvas rendering

struct AKPerfChartPoint {
    var x: Double
    var y: Double
    var label: String? = nil
}

enum AKPerfSeriesMode {
    case line
    case lineMarkers
    case scatter
}

struct AKPerfChartSeries {
    var name: String
    var color: Color
    var points: [AKPerfChartPoint]
    var width: CGFloat = 1.5
    var fill: Bool = false
    var fillColor: Color? = nil
    var dashed: Bool = false
    var axis: Int = 0
    var mode: AKPerfSeriesMode = .line
    var interactive: Bool = true
}

struct AKPerfChartHLine {
    var y: Double
    var color: Color
    var dashed: Bool = true
    var label: String? = nil
    var axis: Int = 0
}

struct AKPerfChartBand {
    var y0: Double
    var y1: Double
    var color: Color
    var label: String? = nil
}

struct AKPerfChartBandSeries {
    var upper: [AKPerfChartPoint]
    var lower: [AKPerfChartPoint]
    var color: Color
    var name: String
}

struct AKPerfPlotGeometry {
    let rect: CGRect
    let xMin: Double
    let xMax: Double
    let yMin: Double
    let yMax: Double
    let y2Min: Double
    let y2Max: Double
    let hasRightAxis: Bool
    let reversedX: Bool

    func xPosition(_ x: Double) -> CGFloat {
        let span = xMax - xMin
        let t = span == 0 ? 0.5 : (x - xMin) / span
        let adjusted = reversedX ? 1.0 - t : t
        return rect.minX + CGFloat(adjusted) * rect.width
    }

    func yPosition(_ y: Double, axis: Int = 0) -> CGFloat {
        let minV = axis == 1 ? y2Min : yMin
        let maxV = axis == 1 ? y2Max : yMax
        let span = maxV - minV
        let t = span == 0 ? 0.5 : (y - minV) / span
        return rect.maxY - CGFloat(t) * rect.height
    }
}

enum AKPerfChartLayout {
    static let leftMargin: CGFloat = 58
    static let rightMarginWithAxis: CGFloat = 58
    static let rightMarginWithoutAxis: CGFloat = 18
    static let topMargin: CGFloat = 22
    static let bottomMargin: CGFloat = 44
    static let titleFontSize: CGFloat = 11
    static let tickFontSize: CGFloat = 10
    static let titleTopInset: CGFloat = 2
    static let titleBottomInset: CGFloat = 3
    static let titleLineHeight: CGFloat = 13
    static let tickLineHeight: CGFloat = 13
    static let xTickOffset: CGFloat = 8

    static func plotRect(size: CGSize, hasRightAxis: Bool) -> CGRect {
        let rightMargin = hasRightAxis ? rightMarginWithAxis : rightMarginWithoutAxis
        return CGRect(
            x: leftMargin,
            y: topMargin,
            width: max(10, size.width - leftMargin - rightMargin),
            height: max(10, size.height - topMargin - bottomMargin)
        )
    }

    static func poincarePlotRect(size: CGSize) -> CGRect {
        let topInset: CGFloat = 12
        let bottomInset: CGFloat = 26
        let side = max(10, min(
            size.width - leftMargin - rightMarginWithoutAxis,
            size.height - topInset - bottomInset
        ))
        return CGRect(x: leftMargin, y: topInset, width: side, height: side)
    }

    static func yTitlePoint() -> CGPoint {
        CGPoint(x: 2, y: titleTopInset)
    }

    static func y2TitlePoint(size: CGSize) -> CGPoint {
        CGPoint(x: size.width - 2, y: titleTopInset)
    }

    static func xTitlePoint(plot: CGRect, size: CGSize) -> CGPoint {
        CGPoint(x: plot.midX, y: size.height - titleBottomInset)
    }

    static func yTickAnchor(at y: CGFloat, plot: CGRect, leading: Bool) -> UnitPoint {
        if y <= plot.minY + 0.5 { return leading ? .topLeading : .topTrailing }
        if y >= plot.maxY - 0.5 { return leading ? .bottomLeading : .bottomTrailing }
        return leading ? .leading : .trailing
    }

    static func xTickAnchor(at x: CGFloat, plot: CGRect) -> UnitPoint {
        if x <= plot.minX + 0.5 { return .topLeading }
        if x >= plot.maxX - 0.5 { return .topTrailing }
        return .top
    }
}


// MARK: - AKPerfLineChart view state
final class AKPerfLineChartState: ObservableObject {
    @Published var hoverLocation: CGPoint? = nil
}

struct AKPerfLineChart: View {
    @StateObject private var state = AKPerfLineChartState()
    let series: [AKPerfChartSeries]
    var bands: [AKPerfChartBand] = []
    var bandSeries: [AKPerfChartBandSeries] = []
    var hlines: [AKPerfChartHLine] = []
    var title: String? = nil
    var xLabel: String = ""
    var yLabel: String = ""
    var y2Label: String? = nil
    var yRange: ClosedRange<Double>? = nil
    var y2Range: ClosedRange<Double>? = nil
    var xFormat: (Double) -> String = { AKPerfMath.formatFixed($0, 0) }
    var height: CGFloat = 450
    var showLegend: Bool = true
    var reversedX: Bool = false
    var xRange: ClosedRange<Double>? = nil


    private func computeGeometry(size: CGSize) -> AKPerfPlotGeometry {
        let hasRight = series.contains(where: { $0.axis == 1 }) || y2Label != nil
            || hlines.contains(where: { $0.axis == 1 })
        let plot = AKPerfChartLayout.plotRect(size: size, hasRightAxis: hasRight)
        var xs: [Double] = []
        var yLeft: [Double] = []
        var yRight: [Double] = []
        for s in series {
            for p in s.points where p.x.isFinite && p.y.isFinite {
                xs.append(p.x)
                if s.axis == 1 { yRight.append(p.y) } else { yLeft.append(p.y) }
            }
        }
        for b in bandSeries {
            for p in b.upper where p.x.isFinite && p.y.isFinite {
                xs.append(p.x)
                yLeft.append(p.y)
            }
            for p in b.lower where p.x.isFinite && p.y.isFinite {
                xs.append(p.x)
                yLeft.append(p.y)
            }
        }
        for h in hlines where h.y.isFinite {
            if h.axis == 1 { yRight.append(h.y) } else { yLeft.append(h.y) }
        }
        for b in bands {
            yLeft.append(b.y0)
            yLeft.append(b.y1)
        }
        if series.contains(where: { $0.fill && $0.axis == 0 }) {
            yLeft.append(0)
        }
        if series.contains(where: { $0.fill && $0.axis == 1 }) {
            yRight.append(0)
        }
        let allX = xs
        var xMin = xRange?.lowerBound ?? (allX.min() ?? 0)
        var xMax = xRange?.upperBound ?? (allX.max() ?? 1)
        if xMax == xMin {
            xMin -= 1
            xMax += 1
        }
        var yMin = yRange?.lowerBound ?? (yLeft.min() ?? 0)
        var yMax = yRange?.upperBound ?? (yLeft.max() ?? 1)
        if yMax == yMin {
            yMax += 1
            yMin -= 1
        }
        if yRange == nil {
            let pad = (yMax - yMin) * 0.06
            yMin -= pad
            yMax += pad
        }
        var y2Min = y2Range?.lowerBound ?? (yRight.min() ?? 0)
        var y2Max = y2Range?.upperBound ?? (yRight.max() ?? 1)
        if y2Max == y2Min {
            y2Max += 1
            y2Min -= 1
        }
        if y2Range == nil && !yRight.isEmpty {
            let pad = (y2Max - y2Min) * 0.06
            y2Min -= pad
            y2Max += pad
        }
        return AKPerfPlotGeometry(
            rect: plot, xMin: xMin, xMax: xMax, yMin: yMin, yMax: yMax,
            y2Min: y2Min, y2Max: y2Max, hasRightAxis: hasRight, reversedX: reversedX
        )
    }

    private func ticks(_ minV: Double, _ maxV: Double, count: Int = 5) -> [Double] {
        guard count > 1 else { return [minV] }
        return (0..<count).map { minV + (maxV - minV) * Double($0) / Double(count - 1) }
    }

    private func drawText(_ ctx: inout GraphicsContext, _ text: String, at point: CGPoint, anchor: UnitPoint = .center,
                          color: Color, size: CGFloat = 10) {
        ctx.draw(Text(text).font(.system(size: size)).foregroundColor(color), at: point, anchor: anchor)
    }

    private func render(context: GraphicsContext, size: CGSize) {
        let geo = computeGeometry(size: size)
        let plot = geo.rect
        var ctx = context
        // Grid and axes.
        let yTicks = ticks(geo.yMin, geo.yMax)
        for value in yTicks {
            let y = geo.yPosition(value)
            var p = Path()
            p.move(to: CGPoint(x: plot.minX, y: y))
            p.addLine(to: CGPoint(x: plot.maxX, y: y))
            ctx.stroke(p, with: .color(AKPerfTheme.gridColor), lineWidth: 1)
            drawText(&ctx, AKPerfMath.formatFixed(value, abs(geo.yMax - geo.yMin) < 10 ? 1 : 0),
                     at: CGPoint(x: plot.minX - 6, y: y),
                     anchor: AKPerfChartLayout.yTickAnchor(at: y, plot: plot, leading: false),
                     color: AKPerfTheme.axisColor, size: AKPerfChartLayout.tickFontSize)
        }
        if geo.hasRightAxis {
            let y2Ticks = ticks(geo.y2Min, geo.y2Max)
            for value in y2Ticks {
                let y = geo.yPosition(value, axis: 1)
                drawText(&ctx, AKPerfMath.formatFixed(value, abs(geo.y2Max - geo.y2Min) < 10 ? 1 : 0),
                         at: CGPoint(x: plot.maxX + 6, y: y),
                         anchor: AKPerfChartLayout.yTickAnchor(at: y, plot: plot, leading: true),
                         color: AKPerfTheme.axisColor, size: AKPerfChartLayout.tickFontSize)
            }
        }
        var xTickValues = ticks(geo.xMin, geo.xMax, count: 5)
        if geo.reversedX { xTickValues.reverse() }
        for value in xTickValues {
            let x = geo.xPosition(value)
            var p = Path()
            p.move(to: CGPoint(x: x, y: plot.maxY))
            p.addLine(to: CGPoint(x: x, y: plot.maxY + 4))
            ctx.stroke(p, with: .color(AKPerfTheme.axisColor), lineWidth: 1)
            drawText(&ctx, xFormat(value),
                     at: CGPoint(x: x, y: plot.maxY + AKPerfChartLayout.xTickOffset),
                     anchor: AKPerfChartLayout.xTickAnchor(at: x, plot: plot),
                     color: AKPerfTheme.axisColor, size: AKPerfChartLayout.tickFontSize)
        }
        // Axis border.
        var border = Path(plot)
        ctx.stroke(border, with: .color(AKPerfTheme.axisColor.opacity(0.5)), lineWidth: 1)
        border.closeSubpath()

        var clipped = ctx
        clipped.clip(to: Path(plot))

        // Constant bands.
        for band in bands {
            let y0 = geo.yPosition(band.y1)
            let y1 = geo.yPosition(band.y0)
            let rect = CGRect(x: plot.minX, y: min(y0, y1), width: plot.width, height: abs(y1 - y0))
            clipped.fill(Path(rect), with: .color(band.color))
            if let label = band.label {
                drawText(&ctx, label, at: CGPoint(x: plot.minX + 6, y: min(y0, y1) - 2),
                         anchor: .bottomLeading, color: Color(akHex: "#2ecc71"), size: 10)
            }
        }
        // Band series (mean ± SD shading).
        for band in bandSeries {
            let upperPoints = band.upper.filter { $0.x.isFinite && $0.y.isFinite }
            let lowerPoints = band.lower.filter { $0.x.isFinite && $0.y.isFinite }
            guard upperPoints.count > 1, lowerPoints.count > 1 else { continue }
            var path = Path()
            var started = false
            for p in upperPoints {
                let pt = CGPoint(x: geo.xPosition(p.x), y: geo.yPosition(p.y))
                if !started { path.move(to: pt); started = true } else { path.addLine(to: pt) }
            }
            for p in lowerPoints.reversed() {
                path.addLine(to: CGPoint(x: geo.xPosition(p.x), y: geo.yPosition(p.y)))
            }
            path.closeSubpath()
            clipped.fill(path, with: .color(band.color))
        }
        // Series fills first, then lines/scatter on top.
        for s in series where s.fill {
            let pts = s.points.filter { $0.x.isFinite && $0.y.isFinite }
            guard pts.count > 1 else { continue }
            var path = Path()
            let zeroY = geo.yPosition(0, axis: s.axis)
            path.move(to: CGPoint(x: geo.xPosition(pts[0].x), y: zeroY))
            for p in pts {
                path.addLine(to: CGPoint(x: geo.xPosition(p.x), y: geo.yPosition(p.y, axis: s.axis)))
            }
            path.addLine(to: CGPoint(x: geo.xPosition(pts[pts.count - 1].x), y: zeroY))
            path.closeSubpath()
            clipped.fill(path, with: .color(s.fillColor ?? s.color.opacity(0.25)))
        }
        for s in series {
            guard !s.points.isEmpty else { continue }
            switch s.mode {
            case .scatter:
                for p in s.points where p.x.isFinite && p.y.isFinite {
                    let pt = CGPoint(x: geo.xPosition(p.x), y: geo.yPosition(p.y, axis: s.axis))
                    let rect = CGRect(x: pt.x - 1.6, y: pt.y - 1.6, width: 3.2, height: 3.2)
                    clipped.fill(Path(ellipseIn: rect), with: .color(s.color))
                }
            case .line, .lineMarkers:
                var path = Path()
                var started = false
                for p in s.points {
                    if !p.x.isFinite || !p.y.isFinite {
                        started = false
                        continue
                    }
                    let pt = CGPoint(x: geo.xPosition(p.x), y: geo.yPosition(p.y, axis: s.axis))
                    if !started {
                        path.move(to: pt)
                        started = true
                    } else {
                        path.addLine(to: pt)
                    }
                }
                let style = StrokeStyle(lineWidth: s.width, dash: s.dashed ? [5, 4] : [])
                clipped.stroke(path, with: .color(s.color), style: style)
                if s.mode == .lineMarkers {
                    for p in s.points where p.x.isFinite && p.y.isFinite {
                        let pt = CGPoint(x: geo.xPosition(p.x), y: geo.yPosition(p.y, axis: s.axis))
                        let rect = CGRect(x: pt.x - 3, y: pt.y - 3, width: 6, height: 6)
                        clipped.fill(Path(ellipseIn: rect), with: .color(s.color))
                    }
                }
            }
        }
        // Horizontal reference lines.
        for h in hlines where h.y.isFinite {
            let y = geo.yPosition(h.y, axis: h.axis)
            var p = Path()
            p.move(to: CGPoint(x: plot.minX, y: y))
            p.addLine(to: CGPoint(x: plot.maxX, y: y))
            ctx.stroke(p, with: .color(h.color),
                       style: StrokeStyle(lineWidth: 1.5, dash: h.dashed ? [6, 4] : []))
            if let label = h.label {
                drawText(&ctx, label, at: CGPoint(x: plot.maxX - 4, y: y - 2), anchor: .bottomTrailing,
                         color: h.color, size: 10)
            }
        }
        // Axis titles in their own bands, separate from extreme tick labels.
        if !xLabel.isEmpty {
            drawText(&ctx, xLabel, at: AKPerfChartLayout.xTitlePoint(plot: plot, size: size), anchor: .bottom,
                     color: AKPerfTheme.mutedText, size: AKPerfChartLayout.titleFontSize)
        }
        if !yLabel.isEmpty {
            drawText(&ctx, yLabel, at: AKPerfChartLayout.yTitlePoint(), anchor: .topLeading,
                     color: AKPerfTheme.mutedText, size: AKPerfChartLayout.titleFontSize)
        }
        if let y2 = y2Label, geo.hasRightAxis {
            drawText(&ctx, y2, at: AKPerfChartLayout.y2TitlePoint(size: size), anchor: .topTrailing,
                     color: AKPerfTheme.mutedText, size: AKPerfChartLayout.titleFontSize)
        }
        // Hover crosshair and tooltip (drawn inside the plot context).
        if let hover = state.hoverLocation, plot.contains(hover) {
            let xValue = geo.xMin + Double((hover.x - plot.minX) / plot.width) * (geo.xMax - geo.xMin)
            let actualX = geo.reversedX ? (geo.xMin + geo.xMax - xValue) : xValue
            var lines: [(Color, String)] = []
            for s in series where s.interactive {
                var best: AKPerfChartPoint?
                var bestDistance = CGFloat.greatestFiniteMagnitude
                for p in s.points where p.x.isFinite && p.y.isFinite {
                    let px = geo.xPosition(p.x)
                    let d = abs(px - hover.x)
                    if d < bestDistance {
                        bestDistance = d
                        best = p
                    }
                }
                if let p = best, bestDistance <= 18 {
                    let valueText = p.label ?? AKPerfMath.formatFixed(p.y, 1)
                    lines.append((s.color, "\(s.name): \(valueText)"))
                }
            }
            let nearestX = series.flatMap { $0.points }
                .filter { $0.x.isFinite && $0.y.isFinite }
                .min { abs(geo.xPosition($0.x) - hover.x) < abs(geo.xPosition($1.x) - hover.x) }
            if let nearest = nearestX {
                let lineX = geo.xPosition(nearest.x)
                var cross = Path()
                cross.move(to: CGPoint(x: lineX, y: plot.minY))
                cross.addLine(to: CGPoint(x: lineX, y: plot.maxY))
                ctx.stroke(cross, with: .color(Color.white.opacity(0.35)), lineWidth: 1)
            }
            if !lines.isEmpty {
                let header = "x: \(xFormat(actualX))"
                let lineHeight: CGFloat = 15
                let boxWidth: CGFloat = 210
                let boxHeight = CGFloat(lines.count + 1) * lineHeight + 10
                var boxX = hover.x + 12
                if boxX + boxWidth > plot.maxX { boxX = hover.x - boxWidth - 12 }
                boxX = max(plot.minX + 2, boxX)
                let boxY = max(plot.minY + 2, min(plot.maxY - boxHeight - 2, hover.y + 12))
                let boxRect = CGRect(x: boxX, y: boxY, width: boxWidth, height: boxHeight)
                ctx.fill(Path(roundedRect: boxRect, cornerRadius: 6), with: .color(Color(akHex: "#1f2937").opacity(0.96)))
                ctx.stroke(Path(roundedRect: boxRect, cornerRadius: 6), with: .color(Color.white.opacity(0.15)), lineWidth: 1)
                drawText(&ctx, header, at: CGPoint(x: boxX + 8, y: boxY + 6), anchor: .topLeading,
                         color: AKPerfTheme.mutedText, size: 10)
                for (index, item) in lines.enumerated() {
                    let row = CGPoint(x: boxX + 8, y: boxY + 6 + lineHeight * CGFloat(index + 1))
                    drawText(&ctx, "● \(item.1)", at: row, anchor: .topLeading, color: item.0, size: 10)
                }
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title = title {
                Text(title).font(.system(size: 15, weight: .semibold)).foregroundColor(AKPerfTheme.text)
            }
            if showLegend && !series.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(series.indices, id: \.self) { idx in
                            let s = series[idx]
                            HStack(spacing: 4) {
                                Circle().fill(s.color).frame(width: 8, height: 8)
                                Text(s.name).font(.system(size: 11)).foregroundColor(AKPerfTheme.mutedText)
                            }
                        }
                    }
                }
            }
            GeometryReader { geo in
                Canvas { context, size in render(context: context, size: size) }
                    .background(AKPerfTheme.chartBackground)
                    .cornerRadius(8)
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let location): state.hoverLocation = location
                        case .ended: state.hoverLocation = nil
                        }
                    }
            }
            .frame(height: height)
        }
    }
}

// MARK: - Scatter chart with gradient colour scale

struct AKPerfScatterAnnotation {
    enum Corner {
        case topLeft, bottomLeft, topRight, bottomRight
    }
    var text: String
    var color: Color
    var corner: Corner
}


// MARK: - AKPerfScatterChart view state
final class AKPerfScatterChartState: ObservableObject {
    @Published var hoverLocation: CGPoint? = nil
}

struct AKPerfScatterChart: View {
    @StateObject private var state = AKPerfScatterChartState()
    let data: AKPerfScatterData
    var annotations: [AKPerfScatterAnnotation] = []
    var height: CGFloat = 450
    var trendColor: Color = Color(akHex: "#ef553b")
    var pointRadius: CGFloat = 2.2
    var xFormat: (Double) -> String = { AKPerfMath.formatFixed($0, 0) }
    var yFormat: (Double) -> String = { AKPerfMath.formatFixed($0, 1) }
    var colorFormat: (Double) -> String = { AKPerfMath.formatFixed($0, 0) }
    var colorLabel: String = "Czas [min]"


    private static let viridisStops: [Color] = [
        Color(akHex: "#440154"), Color(akHex: "#3b528b"), Color(akHex: "#21918c"),
        Color(akHex: "#5ec962"), Color(akHex: "#fde725"),
    ]
    private static let plasmaStops: [Color] = [
        Color(akHex: "#0d0887"), Color(akHex: "#7e03a8"), Color(akHex: "#cc4778"),
        Color(akHex: "#f89540"), Color(akHex: "#f0f921"),
    ]
    private static let turboStops: [Color] = [
        Color(akHex: "#30123b"), Color(akHex: "#466be3"), Color(akHex: "#28bbec"),
        Color(akHex: "#32f298"), Color(akHex: "#a4fc3c"), Color(akHex: "#fabb39"),
        Color(akHex: "#f05b12"), Color(akHex: "#b91202"), Color(akHex: "#7a0403"),
    ]

    private func gradientColor(_ t: Double) -> Color {
        let stops: [Color]
        switch data.colorScale {
        case "Plasma": stops = AKPerfScatterChart.plasmaStops
        case "Turbo": stops = AKPerfScatterChart.turboStops
        default: stops = AKPerfScatterChart.viridisStops
        }
        guard stops.count > 1 else { return stops.first ?? .blue }
        let clamped = min(1.0, max(0.0, t))
        let pos = clamped * Double(stops.count - 1)
        let low = Int(floor(pos))
        let high = min(stops.count - 1, low + 1)
        let frac = pos - Double(low)
        // Interpolate in sRGB approximations via UIColor components.
        #if canImport(AppKit)
        let black = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
        let c0 = NSColor(stops[low]).usingColorSpace(.sRGB) ?? black
        let c1 = NSColor(stops[high]).usingColorSpace(.sRGB) ?? black
        return Color(.sRGB,
                     red: Double(c0.redComponent) * (1 - frac) + Double(c1.redComponent) * frac,
                     green: Double(c0.greenComponent) * (1 - frac) + Double(c1.greenComponent) * frac,
                     blue: Double(c0.blueComponent) * (1 - frac) + Double(c1.blueComponent) * frac,
                     opacity: 1.0)
        #else
        return stops[low]
        #endif
    }

    private func drawText(_ ctx: inout GraphicsContext, _ text: String, at point: CGPoint,
                          anchor: UnitPoint = .center, color: Color, size: CGFloat = 10) {
        ctx.draw(Text(text).font(.system(size: size)).foregroundColor(color), at: point, anchor: anchor)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(data.title).font(.system(size: 14, weight: .semibold)).foregroundColor(AKPerfTheme.text)
            GeometryReader { geoSize in
                Canvas { context, size in
                    let plot = AKPerfChartLayout.plotRect(size: size, hasRightAxis: false)
                    var ctx = context
                    let xs = data.points.map { $0.x }.filter { $0.isFinite }
                    let ys = data.points.map { $0.y }.filter { $0.isFinite }
                    var xMin = xs.min() ?? 0
                    var xMax = xs.max() ?? 1
                    if xMax == xMin { xMin -= 1; xMax += 1 }
                    var yMin = ys.min() ?? 0
                    var yMax = ys.max() ?? 1
                    if yMax == yMin { yMin -= 1; yMax += 1 }
                    let yPad = (yMax - yMin) * 0.06
                    yMin -= yPad
                    yMax += yPad
                    let xPad = (xMax - xMin) * 0.04
                    xMin -= xPad
                    xMax += xPad
                    let colors = data.points.map { $0.colorValue }.filter { $0.isFinite }
                    let cMin = colors.min() ?? 0
                    let cMax = colors.max() ?? 1
                    func px(_ x: Double) -> CGFloat {
                        let t = (x - xMin) / (xMax - xMin)
                        let adjusted = data.reverseX ? 1.0 - t : t
                        return plot.minX + CGFloat(adjusted) * plot.width
                    }
                    func py(_ y: Double) -> CGFloat {
                        let t = (y - yMin) / (yMax - yMin)
                        return plot.maxY - CGFloat(t) * plot.height
                    }
                    for i in 0..<5 {
                        let value = yMin + (yMax - yMin) * Double(i) / 4.0
                        let y = py(value)
                        var line = Path()
                        line.move(to: CGPoint(x: plot.minX, y: y))
                        line.addLine(to: CGPoint(x: plot.maxX, y: y))
                        ctx.stroke(line, with: .color(AKPerfTheme.gridColor), lineWidth: 1)
                        drawText(&ctx, AKPerfMath.formatFixed(value, abs(yMax - yMin) < 10 ? 1 : 0),
                                 at: CGPoint(x: plot.minX - 6, y: y),
                                 anchor: AKPerfChartLayout.yTickAnchor(at: y, plot: plot, leading: false),
                                 color: AKPerfTheme.axisColor, size: AKPerfChartLayout.tickFontSize)
                    }
                    for i in 0..<5 {
                        let value = xMin + (xMax - xMin) * Double(i) / 4.0
                        let x = px(value)
                        var tick = Path()
                        tick.move(to: CGPoint(x: x, y: plot.maxY))
                        tick.addLine(to: CGPoint(x: x, y: plot.maxY + 4))
                        ctx.stroke(tick, with: .color(AKPerfTheme.axisColor), lineWidth: 1)
                        drawText(&ctx, xFormat(value),
                                 at: CGPoint(x: x, y: plot.maxY + AKPerfChartLayout.xTickOffset),
                                 anchor: AKPerfChartLayout.xTickAnchor(at: x, plot: plot),
                                 color: AKPerfTheme.axisColor, size: AKPerfChartLayout.tickFontSize)
                    }
                    var clipped = ctx
                    clipped.clip(to: Path(plot))
                    for p in data.points where p.x.isFinite && p.y.isFinite {
                        let t = cMax > cMin ? (p.colorValue - cMin) / (cMax - cMin) : 0.5
                        let color = gradientColor(t)
                        let pt = CGPoint(x: px(p.x), y: py(p.y))
                        let rect = CGRect(x: pt.x - pointRadius, y: pt.y - pointRadius,
                                          width: pointRadius * 2, height: pointRadius * 2)
                        clipped.fill(Path(ellipseIn: rect), with: .color(color.opacity(0.65)))
                    }
                    if data.trendX.0.isFinite && data.trendX.1.isFinite && data.slope.isFinite {
                        let y0 = data.slope * data.trendX.0 + data.intercept
                        let y1 = data.slope * data.trendX.1 + data.intercept
                        if y0.isFinite && y1.isFinite {
                            var path = Path()
                            path.move(to: CGPoint(x: px(data.trendX.0), y: py(y0)))
                            path.addLine(to: CGPoint(x: px(data.trendX.1), y: py(y1)))
                            clipped.stroke(path, with: .color(trendColor),
                                           style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                        }
                    }
                    var border = Path(plot)
                    ctx.stroke(border, with: .color(AKPerfTheme.axisColor.opacity(0.5)), lineWidth: 1)
                    for ann in annotations {
                        let point: CGPoint
                        let anchor: UnitPoint
                        switch ann.corner {
                        case .topLeft:
                            point = CGPoint(x: plot.minX + 8, y: plot.minY + 8); anchor = .topLeading
                        case .bottomLeft:
                            point = CGPoint(x: plot.minX + 8, y: plot.maxY - 8); anchor = .bottomLeading
                        case .topRight:
                            point = CGPoint(x: plot.maxX - 8, y: plot.minY + 8); anchor = .topTrailing
                        case .bottomRight:
                            point = CGPoint(x: plot.maxX - 8, y: plot.maxY - 8); anchor = .bottomTrailing
                        }
                        drawText(&ctx, ann.text, at: point, anchor: anchor, color: ann.color, size: 10)
                    }
                    drawText(&ctx, data.xLabel, at: AKPerfChartLayout.xTitlePoint(plot: plot, size: size),
                             anchor: .bottom, color: AKPerfTheme.mutedText, size: AKPerfChartLayout.titleFontSize)
                    drawText(&ctx, data.yLabel, at: AKPerfChartLayout.yTitlePoint(),
                             anchor: .topLeading, color: AKPerfTheme.mutedText, size: AKPerfChartLayout.titleFontSize)
                    drawText(&ctx, "kolor: \(colorLabel)", at: AKPerfChartLayout.y2TitlePoint(size: size),
                             anchor: .topTrailing, color: AKPerfTheme.mutedText, size: 10)

                    if let hover = state.hoverLocation, plot.contains(hover) {
                        var nearest: (AKPerfScatterPoint, CGFloat)?
                        for p in data.points where p.x.isFinite && p.y.isFinite {
                            let pt = CGPoint(x: px(p.x), y: py(p.y))
                            let d = hypot(pt.x - hover.x, pt.y - hover.y)
                            if nearest == nil || d < (nearest?.1 ?? .greatestFiniteMagnitude) {
                                nearest = (p, d)
                            }
                        }
                        if let found = nearest, found.1 < 18 {
                            let point = found.0
                            let distance = found.1
                            _ = distance
                            let header = "\(data.xLabel): \(xFormat(point.x))"
                            let second = "\(data.yLabel): \(yFormat(point.y))"
                            let third = "\(colorLabel): \(colorFormat(point.colorValue))"
                            let boxRect = CGRect(x: min(hover.x + 12, plot.maxX - 190),
                                                 y: max(plot.minY + 4, hover.y - 52),
                                                 width: 180, height: 58)
                            ctx.fill(Path(roundedRect: boxRect, cornerRadius: 6),
                                     with: .color(Color(akHex: "#1f2937").opacity(0.96)))
                            ctx.stroke(Path(roundedRect: boxRect, cornerRadius: 6),
                                       with: .color(Color.white.opacity(0.15)), lineWidth: 1)
                            drawText(&ctx, header, at: CGPoint(x: boxRect.minX + 8, y: boxRect.minY + 5),
                                     anchor: .topLeading, color: AKPerfTheme.text)
                            drawText(&ctx, second, at: CGPoint(x: boxRect.minX + 8, y: boxRect.minY + 22),
                                     anchor: .topLeading, color: AKPerfTheme.text)
                            drawText(&ctx, third, at: CGPoint(x: boxRect.minX + 8, y: boxRect.minY + 39),
                                     anchor: .topLeading, color: AKPerfTheme.mutedText)
                        }
                    }
                }
                .background(AKPerfTheme.chartBackground)
                .cornerRadius(8)
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let location): state.hoverLocation = location
                    case .ended: state.hoverLocation = nil
                    }
                }
            }
            .frame(height: height)
        }
    }
}

// MARK: - Bar charts and pie chart

struct AKPerfBarRow {
    var label: String
    var value: Double
    var color: Color
    var text: String
}

struct AKPerfHorizontalBarChart: View {
    var title: String? = nil
    let rows: [AKPerfBarRow]
    var height: CGFloat? = nil

    private func drawText(_ ctx: inout GraphicsContext, _ text: String, at point: CGPoint,
                          anchor: UnitPoint = .center, color: Color, size: CGFloat = 11) {
        ctx.draw(Text(text).font(.system(size: size)).foregroundColor(color), at: point, anchor: anchor)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title = title {
                Text(title).font(.system(size: 15, weight: .semibold)).foregroundColor(AKPerfTheme.text)
            }
            if rows.isEmpty {
                Text("Brak danych").font(.system(size: 12)).foregroundColor(AKPerfTheme.mutedText)
            } else {
                let computedHeight = height ?? CGFloat(rows.count) * 34 + 44
                GeometryReader { geo in
                    Canvas { context, size in
                        let left: CGFloat = 150
                        let right: CGFloat = 60
                        let top: CGFloat = 14
                        let bottom: CGFloat = 22
                        let plot = CGRect(x: left, y: top, width: max(10, size.width - left - right),
                                          height: max(10, size.height - top - bottom))
                        var ctx = context
                        let maxValue = max(1.0, rows.map { $0.value.isFinite ? $0.value : 0 }.max() ?? 100)
                        let rowHeight = plot.height / CGFloat(rows.count)
                        for (index, row) in rows.enumerated() {
                            let y = plot.minY + rowHeight * CGFloat(index)
                            let midY = y + rowHeight / 2
                            drawText(&ctx, row.label, at: CGPoint(x: left - 8, y: midY), anchor: .trailing,
                                     color: AKPerfTheme.text, size: 11)
                            let value = row.value.isFinite ? max(0, row.value) : 0
                            let width = CGFloat(value / maxValue) * plot.width
                            let bar = CGRect(x: plot.minX, y: y + 4, width: width,
                                             height: max(4, rowHeight - 8))
                            ctx.fill(Path(roundedRect: bar, cornerRadius: 3), with: .color(row.color))
                            drawText(&ctx, row.text, at: CGPoint(x: plot.minX + width + 5, y: midY),
                                     anchor: .leading, color: AKPerfTheme.mutedText, size: 10)
                        }
                    }
                    .background(AKPerfTheme.chartBackground)
                    .cornerRadius(8)
                }
                .frame(height: computedHeight)
            }
        }
    }
}

struct AKPerfVerticalBarChart: View {
    var title: String? = nil
    let labels: [String]
    let values: [Double]
    let colors: [Color]
    var yLabel: String = ""
    var yRange: ClosedRange<Double>? = nil
    var height: CGFloat = 320

    private func drawText(_ ctx: inout GraphicsContext, _ text: String, at point: CGPoint,
                          anchor: UnitPoint = .center, color: Color, size: CGFloat = 10) {
        ctx.draw(Text(text).font(.system(size: size)).foregroundColor(color), at: point, anchor: anchor)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let title = title {
                Text(title).font(.system(size: 14, weight: .semibold)).foregroundColor(AKPerfTheme.text)
            }
            GeometryReader { geo in
                Canvas { context, size in
                    let plot = AKPerfChartLayout.plotRect(size: size, hasRightAxis: false)
                    var ctx = context
                    let finiteValues = values.filter { $0.isFinite }
                    var yMin = yRange?.lowerBound ?? min(0, finiteValues.min() ?? 0)
                    var yMax = yRange?.upperBound ?? (finiteValues.max() ?? 1)
                    if yMax == yMin { yMax += 1 }
                    if yRange == nil && yMax > yMin {
                        let pad = (yMax - yMin) * 0.06
                        yMin -= pad
                        yMax += pad
                    }
                    for i in 0..<5 {
                        let val = yMin + (yMax - yMin) * Double(i) / 4.0
                        let y = plot.maxY - CGFloat((val - yMin) / (yMax - yMin)) * plot.height
                        var line = Path()
                        line.move(to: CGPoint(x: plot.minX, y: y))
                        line.addLine(to: CGPoint(x: plot.maxX, y: y))
                        ctx.stroke(line, with: .color(AKPerfTheme.gridColor), lineWidth: 1)
                        drawText(&ctx, AKPerfMath.formatFixed(val, abs(yMax - yMin) < 10 ? 1 : 0),
                                 at: CGPoint(x: plot.minX - 6, y: y),
                                 anchor: AKPerfChartLayout.yTickAnchor(at: y, plot: plot, leading: false),
                                 color: AKPerfTheme.axisColor, size: AKPerfChartLayout.tickFontSize)
                    }
                    let count = max(1, values.count)
                    let slot = plot.width / CGFloat(count)
                    let barWidth = slot * 0.6
                    for index in 0..<values.count {
                        let value = values[index].isFinite ? values[index] : yMin
                        let clamped = min(yMax, max(yMin, value))
                        let height = CGFloat((clamped - yMin) / (yMax - yMin)) * plot.height
                        let x = plot.minX + slot * CGFloat(index) + (slot - barWidth) / 2
                        let rect = CGRect(x: x, y: plot.maxY - height, width: barWidth, height: height)
                        let color = index < colors.count ? colors[index] : AKPerfTheme.power
                        ctx.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(color))
                        let label = index < labels.count ? labels[index] : ""
                        drawText(&ctx, label, at: CGPoint(x: x + barWidth / 2, y: plot.maxY + 8),
                                 anchor: .top, color: AKPerfTheme.axisColor, size: 9)
                        if values[index].isFinite {
                            let barTop = plot.maxY - height
                            let above = barTop - 4
                            let fitsAbove = above - AKPerfChartLayout.tickLineHeight >= plot.minY
                            drawText(&ctx, AKPerfMath.formatFixed(values[index], 1),
                                     at: CGPoint(x: x + barWidth / 2, y: fitsAbove ? above : barTop + 3),
                                     anchor: fitsAbove ? .bottom : .top,
                                     color: AKPerfTheme.mutedText, size: 9)
                        }
                    }
                    if !yLabel.isEmpty {
                        drawText(&ctx, yLabel, at: AKPerfChartLayout.yTitlePoint(), anchor: .topLeading,
                                 color: AKPerfTheme.mutedText, size: AKPerfChartLayout.titleFontSize)
                    }
                }
                .background(AKPerfTheme.chartBackground)
                .cornerRadius(8)
            }
            .frame(height: height)
        }
    }
}

struct AKPerfPieSlice {
    var label: String
    var value: Double
    var color: Color
}

struct AKPerfPieChart: View {
    var title: String? = nil
    let slices: [AKPerfPieSlice]
    var centerText: String = ""
    var height: CGFloat = 300

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title = title {
                Text(title).font(.system(size: 14, weight: .semibold)).foregroundColor(AKPerfTheme.text)
            }
            let total = slices.reduce(0.0) { $0 + ($1.value.isFinite ? max(0, $1.value) : 0) }
            if total <= 0 {
                Text("Brak danych w strefach").font(.system(size: 12)).foregroundColor(AKPerfTheme.mutedText)
            } else {
                HStack(alignment: .center, spacing: 12) {
                    Canvas { context, size in
                        let diameter = min(size.width, size.height) - 16
                        let rect = CGRect(x: (size.width - diameter) / 2, y: (size.height - diameter) / 2,
                                          width: diameter, height: diameter)
                        let center = CGPoint(x: rect.midX, y: rect.midY)
                        let radius = diameter / 2
                        var startDegrees = -90.0
                        for slice in slices where slice.value.isFinite && slice.value > 0 {
                            let fraction = slice.value / total
                            let endDegrees = startDegrees + fraction * 360.0
                            let startAngle = Angle(degrees: startDegrees)
                            let endAngle = Angle(degrees: endDegrees)
                            var path = Path()
                            path.move(to: center)
                            path.addArc(center: center, radius: radius,
                                        startAngle: startAngle, endAngle: endAngle, clockwise: false)
                            path.closeSubpath()
                            context.fill(path, with: .color(slice.color))
                            var stroke = Path()
                            stroke.move(to: center)
                            stroke.addArc(center: center, radius: radius,
                                          startAngle: startAngle, endAngle: endAngle, clockwise: false)
                            stroke.closeSubpath()
                            context.stroke(stroke, with: .color(AKPerfTheme.chartBackground), lineWidth: 1)
                            startDegrees = endDegrees
                        }
                        let holeRadius = radius * 0.4
                        let hole = Path(ellipseIn: CGRect(x: center.x - holeRadius, y: center.y - holeRadius,
                                                          width: holeRadius * 2, height: holeRadius * 2))
                        context.fill(hole, with: .color(AKPerfTheme.chartBackground))
                        context.draw(
                            Text(centerText).font(.system(size: 16, weight: .semibold)).foregroundColor(AKPerfTheme.text),
                            at: center
                        )
                    }
                    .background(AKPerfTheme.chartBackground)
                    .cornerRadius(8)
                    .frame(width: height, height: height)
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(slices.indices, id: \.self) { idx in
                            let slice = slices[idx]
                            HStack(spacing: 5) {
                                Circle().fill(slice.color).frame(width: 8, height: 8)
                                Text("\(slice.label): \(AKPerfMath.formatFixed(slice.value, 0)) s (\(AKPerfMath.formatFixed(total > 0 ? slice.value / total * 100 : 0, 1))%)")
                                    .font(.system(size: 11))
                                    .foregroundColor(AKPerfTheme.mutedText)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }
}

// MARK: - Poincaré plot

struct AKPerfPoincareChart: View {
    let data: AKPerfPoincareData
    var body: some View {
        GeometryReader { geo in
            Canvas { context, size in
                let plot = AKPerfChartLayout.poincarePlotRect(size: size)
                var ctx = context
                let minV = data.minRR
                let maxV = data.maxRR
                var span = maxV - minV
                if span <= 0 { span = 1 }
                let lo = minV - span * 0.04
                let hi = maxV + span * 0.04
                func pos(_ v: Double) -> CGPoint {
                    let t = (v - lo) / (hi - lo)
                    return CGPoint(x: plot.minX + CGFloat(t) * plot.width,
                                   y: plot.maxY - CGFloat(t) * plot.height)
                }
                var border = Path(plot)
                ctx.stroke(border, with: .color(AKPerfTheme.axisColor.opacity(0.5)), lineWidth: 1)
                for i in 0..<5 {
                    let val = lo + (hi - lo) * Double(i) / 4.0
                    let p1 = CGPoint(x: plot.minX, y: plot.maxY - CGFloat(Double(i) / 4.0) * plot.height)
                    var grid = Path()
                    grid.move(to: CGPoint(x: plot.minX, y: p1.y))
                    grid.addLine(to: CGPoint(x: plot.maxX, y: p1.y))
                    ctx.stroke(grid, with: .color(AKPerfTheme.gridColor), lineWidth: 1)
                    ctx.draw(Text(AKPerfMath.formatFixed(val, 0)).font(.system(size: 9)).foregroundColor(AKPerfTheme.axisColor),
                             at: CGPoint(x: plot.minX - 6, y: p1.y),
                             anchor: AKPerfChartLayout.yTickAnchor(at: p1.y, plot: plot, leading: false))
                    let x = plot.minX + CGFloat(Double(i) / 4.0) * plot.width
                    ctx.draw(Text(AKPerfMath.formatFixed(val, 0)).font(.system(size: 9)).foregroundColor(AKPerfTheme.axisColor),
                             at: CGPoint(x: x, y: plot.maxY + AKPerfChartLayout.xTickOffset),
                             anchor: AKPerfChartLayout.xTickAnchor(at: x, plot: plot))
                }
                var identity = Path()
                identity.move(to: pos(lo))
                identity.addLine(to: pos(hi))
                ctx.stroke(identity, with: .color(Color.white.opacity(0.8)),
                           style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                var clipped = ctx
                clipped.clip(to: Path(plot))
                for i in 0..<min(data.rrN.count, data.rrN1.count) {
                    let x = data.rrN[i]
                    let y = data.rrN1[i]
                    if !x.isFinite || !y.isFinite { continue }
                    let pt = pos(x)
                    let py = plot.maxY - CGFloat((y - lo) / (hi - lo)) * plot.height
                    let rect = CGRect(x: pt.x - 1.5, y: py - 1.5, width: 3, height: 3)
                    clipped.fill(Path(ellipseIn: rect), with: .color(AKPerfTheme.power.opacity(0.5)))
                }
            }
            .background(AKPerfTheme.chartBackground)
            .cornerRadius(8)
        }
        .frame(height: 360)
    }
}
