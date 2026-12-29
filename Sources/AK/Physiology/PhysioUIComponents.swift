import SwiftUI
import Charts
import Foundation

struct PhysioChartPoint: Identifiable {
    let id = UUID()
    let x: Double
    let y: Double
}

struct PhysioChartSeries: Identifiable {
    let id = UUID()
    let name: String
    let color: Color
    let points: [PhysioChartPoint]
}

struct PhysioRefLine {
    let value: Double
    let color: Color
}

struct PhysioChartHoverItem {
    let name: String
    let color: Color
    let value: Double
}

private struct PhysioChartTooltip: View {
    let title: String
    let items: [PhysioChartHoverItem]

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption2.bold())
            ForEach(Array(items.enumerated()), id: \.offset) { pair in
                HStack(spacing: 4) {
                    Circle().fill(items[pair.offset].color).frame(width: 6, height: 6)
                    Text(items[pair.offset].name).font(.caption2).foregroundStyle(.secondary)
                    Spacer(minLength: 6)
                    Text(physioChartNumber(items[pair.offset].value)).font(.caption2.monospacedDigit())
                }
            }
        }
        .padding(6)
        .frame(width: 190, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.gray.opacity(0.15)))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.gray.opacity(0.3), lineWidth: 1))
    }
}

private func physioChartNumber(_ value: Double) -> String {
    if !value.isFinite { return "—" }
    let magnitude = abs(value)
    if magnitude >= 100 { return String(format: "%.0f", value) }
    if magnitude >= 10 { return String(format: "%.1f", value) }
    return String(format: "%.2f", value)
}

private func physioClampValue(_ x: Double, _ lo: Double, _ hi: Double) -> Double {
    return Swift.min(Swift.max(x, lo), hi)
}

private func physioPlotRect(_ proxy: ChartProxy, _ geometry: GeometryProxy) -> CGRect {
    if let anchor = proxy.plotFrame {
        return geometry[anchor]
    }
    return CGRect(origin: .zero, size: geometry.size)
}

private func physioTooltipOffset(pixelX: CGFloat, totalWidth: CGFloat) -> CGFloat {
    let tooltipWidth: CGFloat = 190
    return Swift.min(Swift.max(pixelX + 12, 4), Swift.max(4, totalWidth - tooltipWidth - 4))
}

private func physioPointsXDomain(_ points: [PhysioChartPoint]) -> (Double, Double) {
    var lo = Double.infinity
    var hi = -Double.infinity
    for p in points where p.x.isFinite {
        if p.x < lo { lo = p.x }
        if p.x > hi { hi = p.x }
    }
    if !lo.isFinite || !hi.isFinite { return (0, 1) }
    if hi <= lo { return (lo, lo + 1) }
    return (lo, hi)
}

private func physioPointsYDomain(_ points: [PhysioChartPoint]) -> (Double, Double) {
    var lo = Double.infinity
    var hi = -Double.infinity
    for p in points where p.y.isFinite {
        if p.y < lo { lo = p.y }
        if p.y > hi { hi = p.y }
    }
    if !lo.isFinite || !hi.isFinite { return (0, 1) }
    if hi <= lo { return (lo, lo + 1) }
    return (lo, hi)
}

private func physioSeriesXDomain(_ series: [PhysioChartSeries]) -> (Double, Double) {
    var lo = Double.infinity
    var hi = -Double.infinity
    for s in series {
        for p in s.points where p.x.isFinite {
            if p.x < lo { lo = p.x }
            if p.x > hi { hi = p.x }
        }
    }
    if !lo.isFinite || !hi.isFinite { return (0, 1) }
    if hi <= lo { return (lo, lo + 1) }
    return (lo, hi)
}

private func physioPaddedDomain(_ lo: Double, _ hi: Double) -> (Double, Double) {
    if hi <= lo { return (lo - 1, hi + 1) }
    let pad = (hi - lo) * 0.05
    return (lo - pad, hi + pad)
}

private func physioVisibleDomain(lo: Double, hi: Double, zoom: Double, center: Double) -> ClosedRange<Double> {
    let fullSpan = hi - lo
    let span = fullSpan / Swift.max(1.0, zoom)
    let rawStart = lo + center * fullSpan - span / 2.0
    let start = Swift.min(Swift.max(rawStart, lo), hi - span)
    return start...(start + span)
}

private func physioNearestPoint(_ points: [PhysioChartPoint], x: Double) -> PhysioChartPoint? {
    var best: PhysioChartPoint? = nil
    var bestDist = Double.infinity
    for p in points where p.x.isFinite && p.y.isFinite {
        let d = abs(p.x - x)
        if d < bestDist {
            bestDist = d
            best = p
        }
    }
    return best
}


// MARK: - PhysioLineChart view state
final class PhysioLineChartState: ObservableObject {
    @Published var zoomScale: Double = 1.0
    @Published var centerFraction: Double = 0.5
    @Published var zoomGestureBase: Double = 1.0
    @Published var panBaseCenter: Double? = nil
    @Published var hoverX: Double? = nil
    @Published var hoverItems: [PhysioChartHoverItem] = []
    @Published var hoverPixelX: CGFloat = 0
    @Published var dragStartX: Double? = nil
    @Published var dragCurrentX: Double? = nil
    @Published var dragStartPixel: CGFloat? = nil
    @Published var dragCurrentPixel: CGFloat? = nil
}

struct PhysioLineChart: View {
    @StateObject private var state = PhysioLineChartState()
    let title: String
    var xLabel: String = ""
    var yLabel: String = ""
    let series: [PhysioChartSeries]
    var hLines: [PhysioRefLine] = []
    var vLines: [Double] = []
    var height: CGFloat = 250
    var onRangeSelect: ((Double, Double) -> Void)? = nil


    var showsLegend: Bool {
        return series.count > 1
    }

    private var fullXRange: (Double, Double) {
        return physioSeriesXDomain(series)
    }

    private var visibleDomain: ClosedRange<Double> {
        let range = fullXRange
        return physioVisibleDomain(lo: range.0, hi: range.1, zoom: state.zoomScale, center: state.centerFraction)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if !title.isEmpty {
                    Text(title).font(.headline)
                }
                Spacer()
                if state.zoomScale > 1.001 {
                    Button("Reset") { resetZoom() }
                        .buttonStyle(.borderless)
                        .font(.caption)
                }
                Button("−") { zoom(by: 1.0 / 1.5) }
                    .buttonStyle(.borderless)
                    .font(.caption)
                Button("+") { zoom(by: 1.5) }
                    .buttonStyle(.borderless)
                    .font(.caption)
            }
            if showsLegend {
                HStack(spacing: 10) {
                    ForEach(Array(series.enumerated()), id: \.offset) { sPair in
                        HStack(spacing: 4) {
                            Circle()
                                .fill(sPair.element.color)
                                .frame(width: 6, height: 6)
                            Text(sPair.element.name)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            }
            Chart {
                ForEach(Array(series.enumerated()), id: \.offset) { sPair in
                    ForEach(Array(series[sPair.offset].points.enumerated()), id: \.offset) { pPair in
                        LineMark(
                            x: .value("X", pPair.element.x),
                            y: .value("Y", pPair.element.y),
                            series: .value("Seria", sPair.offset)
                        )
                        .foregroundStyle(series[sPair.offset].color)
                    }
                }
                ForEach(Array(hLines.enumerated()), id: \.offset) { pair in
                    RuleMark(y: .value("Ref", hLines[pair.offset].value))
                        .foregroundStyle(hLines[pair.offset].color.opacity(0.7))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
                ForEach(Array(vLines.enumerated()), id: \.offset) { pair in
                    RuleMark(x: .value("RefX", vLines[pair.offset]))
                        .foregroundStyle(Color.orange.opacity(0.5))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }
                if let hx = state.hoverX, visibleDomain.contains(hx) {
                    RuleMark(x: .value("HoverX", hx))
                        .foregroundStyle(Color.gray.opacity(0.6))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 2]))
                }
                if let ds = state.dragStartX, visibleDomain.contains(ds) {
                    RuleMark(x: .value("SelStart", ds))
                        .foregroundStyle(Color.orange)
                        .lineStyle(StrokeStyle(lineWidth: 1))
                }
                if let dc = state.dragCurrentX, visibleDomain.contains(dc) {
                    RuleMark(x: .value("SelCurrent", dc))
                        .foregroundStyle(Color.orange)
                        .lineStyle(StrokeStyle(lineWidth: 1))
                }
            }
            .chartXScale(domain: visibleDomain)
            .chartYScale(domain: .automatic(includesZero: false))
            .frame(height: height)
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    let plotRect = physioPlotRect(proxy, geometry)
                    ZStack(alignment: .topLeading) {
                        Rectangle()
                            .fill(Color.clear)
                            .contentShape(Rectangle())
                            .onContinuousHover { phase in
                                switch phase {
                                case .active(let location):
                                    updateHover(location: location, plotRect: plotRect)
                                case .ended:
                                    state.hoverX = nil
                                    state.hoverItems = []
                                }
                            }
                            .gesture(
                                DragGesture(minimumDistance: 5)
                                    .onChanged { value in
                                        let width = Swift.max(plotRect.width, 1)
                                        let domain = visibleDomain
                                        let span = domain.upperBound - domain.lowerBound
                                        let startRel = Double((value.startLocation.x - plotRect.minX) / width)
                                        let currentRel = Double((value.location.x - plotRect.minX) / width)
                                        let startX = domain.lowerBound + physioClampValue(startRel, 0.0, 1.0) * span
                                        let currentX = domain.lowerBound + physioClampValue(currentRel, 0.0, 1.0) * span
                                        if onRangeSelect != nil {
                                            state.dragStartX = startX
                                            state.dragCurrentX = currentX
                                            state.dragStartPixel = value.startLocation.x
                                            state.dragCurrentPixel = value.location.x
                                        } else if state.zoomScale > 1.001 {
                                            if state.panBaseCenter == nil { state.panBaseCenter = state.centerFraction }
                                            let base = state.panBaseCenter ?? state.centerFraction
                                            let delta = -Double(value.translation.width / width) / state.zoomScale
                                            state.centerFraction = physioClampValue(base + delta, 0.0, 1.0)
                                        }
                                    }
                                    .onEnded { _ in
                                        if onRangeSelect != nil,
                                           let sx = state.dragStartX, let ex = state.dragCurrentX {
                                            let lo = Swift.min(sx, ex)
                                            let hi = Swift.max(sx, ex)
                                            let domain = visibleDomain
                                            let domSpan = domain.upperBound - domain.lowerBound
                                            if hi > lo && (hi - lo) > domSpan * 0.0001 {
                                                onRangeSelect?(lo, hi)
                                            }
                                        }
                                        state.dragStartX = nil
                                        state.dragCurrentX = nil
                                        state.dragStartPixel = nil
                                        state.dragCurrentPixel = nil
                                        state.panBaseCenter = nil
                                    }
                            )
                            .simultaneousGesture(
                                MagnificationGesture()
                                    .onChanged { value in
                                        let target = physioClampValue(state.zoomGestureBase * Double(value), 1.0, 50.0)
                                        state.zoomScale = target
                                        if target <= 1.001 { state.centerFraction = 0.5 }
                                    }
                                    .onEnded { _ in
                                        state.zoomGestureBase = state.zoomScale
                                    }
                            )
                        if let startPixel = state.dragStartPixel, let currentPixel = state.dragCurrentPixel, onRangeSelect != nil {
                            let x0 = Swift.min(startPixel, currentPixel)
                            let w = abs(currentPixel - startPixel)
                            Rectangle()
                                .fill(Color.orange.opacity(0.15))
                                .frame(width: w, height: plotRect.height)
                                .offset(x: x0, y: plotRect.minY)
                                .allowsHitTesting(false)
                        }
                        if let hx = state.hoverX, !state.hoverItems.isEmpty {
                            PhysioChartTooltip(
                                title: xLabel.isEmpty ? String(format: "X: %.1f", hx) : String(format: "%@: %.1f", xLabel, hx),
                                items: state.hoverItems
                            )
                            .offset(x: physioTooltipOffset(pixelX: state.hoverPixelX, totalWidth: geometry.size.width), y: 4)
                            .allowsHitTesting(false)
                        }
                    }
                }
            }
            if !xLabel.isEmpty || !yLabel.isEmpty {
                HStack {
                    if !yLabel.isEmpty { Text(yLabel).font(.caption2).foregroundStyle(.secondary) }
                    Spacer()
                    if !xLabel.isEmpty { Text(xLabel).font(.caption2).foregroundStyle(.secondary) }
                }
            }
            Text(onRangeSelect != nil
                 ? "Najedź: odczyt • ± / pinch: zoom • przeciągnij: zaznacz zakres"
                 : "Najedź: odczyt • ± / pinch: zoom • przeciągnij: przesuń")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private func updateHover(location: CGPoint, plotRect: CGRect) {
        let width = Swift.max(plotRect.width, 1)
        let rel = (location.x - plotRect.minX) / width
        if rel < 0 || rel > 1 || location.y < plotRect.minY || location.y > plotRect.maxY {
            state.hoverX = nil
            state.hoverItems = []
            return
        }
        let domain = visibleDomain
        let x = domain.lowerBound + Double(rel) * (domain.upperBound - domain.lowerBound)
        state.hoverX = x
        state.hoverPixelX = location.x
        var items: [PhysioChartHoverItem] = []
        for s in series {
            if let p = physioNearestPoint(s.points, x: x) {
                items.append(PhysioChartHoverItem(name: s.name, color: s.color, value: p.y))
            }
        }
        state.hoverItems = items
    }

    private func zoom(by factor: Double) {
        let newZoom = physioClampValue(state.zoomScale * factor, 1.0, 50.0)
        guard newZoom != state.zoomScale else { return }
        let range = fullXRange
        let fullSpan = range.1 - range.0
        let oldDomain = visibleDomain
        let oldSpan = oldDomain.upperBound - oldDomain.lowerBound
        let anchorX = state.hoverX.map { physioClampValue($0, oldDomain.lowerBound, oldDomain.upperBound) }
            ?? (oldDomain.lowerBound + oldSpan / 2.0)
        let fraction = oldSpan > 0 ? (anchorX - oldDomain.lowerBound) / oldSpan : 0.5
        let newSpan = fullSpan / newZoom
        let newStart = anchorX - fraction * newSpan
        state.zoomScale = newZoom
        state.zoomGestureBase = newZoom
        if newZoom <= 1.001 {
            state.centerFraction = 0.5
        } else if fullSpan > 0 {
            state.centerFraction = physioClampValue((newStart - range.0 + newSpan / 2.0) / fullSpan, 0.0, 1.0)
        }
    }

    private func resetZoom() {
        state.zoomScale = 1.0
        state.centerFraction = 0.5
        state.zoomGestureBase = 1.0
    }
}


// MARK: - PhysioScatterChart view state
final class PhysioScatterChartState: ObservableObject {
    @Published var zoomScale: Double = 1.0
    @Published var centerX: Double = 0.5
    @Published var centerY: Double = 0.5
    @Published var zoomGestureBase: Double = 1.0
    @Published var panBaseX: Double? = nil
    @Published var panBaseY: Double? = nil
    @Published var hoveredIndex: Int? = nil
    @Published var hoverPixelX: CGFloat = 0
}

struct PhysioScatterChart: View {
    @StateObject private var state = PhysioScatterChartState()
    let title: String
    var xLabel: String = ""
    var yLabel: String = ""
    let points: [PhysioChartPoint]
    var pointColor: Color = .blue
    var hLines: [PhysioRefLine] = []
    var height: CGFloat = 260


    private var fullXRange: (Double, Double) {
        return physioPaddedDomain(physioPointsXDomain(points).0, physioPointsXDomain(points).1)
    }

    private var fullYRange: (Double, Double) {
        return physioPaddedDomain(physioPointsYDomain(points).0, physioPointsYDomain(points).1)
    }

    private var visibleXDomain: ClosedRange<Double> {
        return physioVisibleDomain(lo: fullXRange.0, hi: fullXRange.1, zoom: state.zoomScale, center: state.centerX)
    }

    private var visibleYDomain: ClosedRange<Double> {
        return physioVisibleDomain(lo: fullYRange.0, hi: fullYRange.1, zoom: state.zoomScale, center: state.centerY)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if !title.isEmpty { Text(title).font(.headline) }
                Spacer()
                if state.zoomScale > 1.001 {
                    Button("Reset") { resetZoom() }
                        .buttonStyle(.borderless)
                        .font(.caption)
                }
                Button("−") { zoom(by: 1.0 / 1.5) }
                    .buttonStyle(.borderless)
                    .font(.caption)
                Button("+") { zoom(by: 1.5) }
                    .buttonStyle(.borderless)
                    .font(.caption)
            }
            Chart {
                ForEach(Array(points.enumerated()), id: \.offset) { pPair in
                    PointMark(
                        x: .value("X", pPair.element.x),
                        y: .value("Y", pPair.element.y)
                    )
                    .foregroundStyle(pointColor.opacity(state.hoveredIndex == pPair.offset ? 1.0 : 0.65))
                }
                ForEach(Array(hLines.enumerated()), id: \.offset) { pair in
                    RuleMark(y: .value("Ref", hLines[pair.offset].value))
                        .foregroundStyle(hLines[pair.offset].color.opacity(0.7))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
            }
            .chartXScale(domain: visibleXDomain)
            .chartYScale(domain: visibleYDomain)
            .frame(height: height)
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    let plotRect = physioPlotRect(proxy, geometry)
                    ZStack(alignment: .topLeading) {
                        Rectangle()
                            .fill(Color.clear)
                            .contentShape(Rectangle())
                            .onContinuousHover { phase in
                                switch phase {
                                case .active(let location):
                                    updateHover(location: location, plotRect: plotRect)
                                case .ended:
                                    state.hoveredIndex = nil
                                }
                            }
                            .gesture(
                                DragGesture(minimumDistance: 5)
                                    .onChanged { value in
                                        guard state.zoomScale > 1.001 else { return }
                                        let width = Swift.max(plotRect.width, 1)
                                        let heightPx = Swift.max(plotRect.height, 1)
                                        if state.panBaseX == nil { state.panBaseX = state.centerX }
                                        if state.panBaseY == nil { state.panBaseY = state.centerY }
                                        let dx = -Double(value.translation.width / width) / state.zoomScale
                                        let dy = Double(value.translation.height / heightPx) / state.zoomScale
                                        state.centerX = physioClampValue((state.panBaseX ?? state.centerX) + dx, 0.0, 1.0)
                                        state.centerY = physioClampValue((state.panBaseY ?? state.centerY) + dy, 0.0, 1.0)
                                    }
                                    .onEnded { _ in
                                        state.panBaseX = nil
                                        state.panBaseY = nil
                                    }
                            )
                            .simultaneousGesture(
                                MagnificationGesture()
                                    .onChanged { value in
                                        let target = physioClampValue(state.zoomGestureBase * Double(value), 1.0, 50.0)
                                        state.zoomScale = target
                                        if target <= 1.001 {
                                            state.centerX = 0.5
                                            state.centerY = 0.5
                                        }
                                    }
                                    .onEnded { _ in
                                        state.zoomGestureBase = state.zoomScale
                                    }
                            )
                        if let idx = state.hoveredIndex, idx >= 0, idx < points.count {
                            let p = points[idx]
                            VStack(alignment: .leading, spacing: 2) {
                                Text(xLabel.isEmpty ? "X: \(physioChartNumber(p.x))" : "\(xLabel): \(physioChartNumber(p.x))")
                                    .font(.caption2)
                                Text(yLabel.isEmpty ? "Y: \(physioChartNumber(p.y))" : "\(yLabel): \(physioChartNumber(p.y))")
                                    .font(.caption2)
                            }
                            .padding(6)
                            .frame(width: 190, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color.gray.opacity(0.15)))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.gray.opacity(0.3), lineWidth: 1))
                            .offset(x: physioTooltipOffset(pixelX: state.hoverPixelX, totalWidth: geometry.size.width), y: 4)
                            .allowsHitTesting(false)
                        }
                    }
                }
            }
            if !xLabel.isEmpty || !yLabel.isEmpty {
                HStack {
                    if !yLabel.isEmpty { Text(yLabel).font(.caption2).foregroundStyle(.secondary) }
                    Spacer()
                    if !xLabel.isEmpty { Text(xLabel).font(.caption2).foregroundStyle(.secondary) }
                }
            }
            Text("Najedź: odczyt • ± / pinch: zoom • przeciągnij: przesuń")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private func updateHover(location: CGPoint, plotRect: CGRect) {
        if location.x < plotRect.minX || location.x > plotRect.maxX
            || location.y < plotRect.minY || location.y > plotRect.maxY || points.isEmpty {
            state.hoveredIndex = nil
            return
        }
        let domainX = visibleXDomain
        let domainY = visibleYDomain
        let spanX = domainX.upperBound - domainX.lowerBound
        let spanY = domainY.upperBound - domainY.lowerBound
        var bestIdx: Int? = nil
        var bestDist = CGFloat.infinity
        for (i, p) in points.enumerated() where p.x.isFinite && p.y.isFinite {
            let px = plotRect.minX + CGFloat((p.x - domainX.lowerBound) / spanX) * plotRect.width
            let py = plotRect.maxY - CGFloat((p.y - domainY.lowerBound) / spanY) * plotRect.height
            let dx = px - location.x
            let dy = py - location.y
            let dist = dx * dx + dy * dy
            if dist < bestDist {
                bestDist = dist
                bestIdx = i
            }
        }
        state.hoveredIndex = bestIdx
        state.hoverPixelX = location.x
    }

    private func zoom(by factor: Double) {
        let newZoom = physioClampValue(state.zoomScale * factor, 1.0, 50.0)
        guard newZoom != state.zoomScale else { return }
        state.zoomScale = newZoom
        state.zoomGestureBase = newZoom
        if newZoom <= 1.001 {
            state.centerX = 0.5
            state.centerY = 0.5
        }
    }

    private func resetZoom() {
        state.zoomScale = 1.0
        state.centerX = 0.5
        state.centerY = 0.5
        state.zoomGestureBase = 1.0
    }
}

struct PhysioBarItem: Identifiable {
    let id = UUID()
    let label: String
    let value: Double
    let color: Color
}


// MARK: - PhysioBarChart view state
final class PhysioBarChartState: ObservableObject {
    @Published var hoveredIndex: Int? = nil
    @Published var hoverPixelX: CGFloat = 0
}

struct PhysioBarChart: View {
    @StateObject private var state = PhysioBarChartState()
    let title: String
    var xLabel: String = ""
    var yLabel: String = ""
    let items: [PhysioBarItem]
    var hLines: [PhysioRefLine] = []
    var height: CGFloat = 240


    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !title.isEmpty { Text(title).font(.headline) }
            Chart {
                ForEach(Array(items.enumerated()), id: \.offset) { pair in
                    BarMark(
                        x: .value("Label", items[pair.offset].label),
                        y: .value("Value", items[pair.offset].value)
                    )
                    .foregroundStyle(items[pair.offset].color)
                }
                ForEach(Array(hLines.enumerated()), id: \.offset) { pair in
                    RuleMark(y: .value("Ref", hLines[pair.offset].value))
                        .foregroundStyle(hLines[pair.offset].color.opacity(0.7))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
            }
            .frame(height: height)
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    let plotRect = physioPlotRect(proxy, geometry)
                    ZStack(alignment: .topLeading) {
                        Rectangle()
                            .fill(Color.clear)
                            .contentShape(Rectangle())
                            .onContinuousHover { phase in
                                switch phase {
                                case .active(let location):
                                    let width = Swift.max(plotRect.width, 1)
                                    let rel = (location.x - plotRect.minX) / width
                                    if items.isEmpty || rel < 0 || rel > 1
                                        || location.y < plotRect.minY || location.y > plotRect.maxY {
                                        state.hoveredIndex = nil
                                    } else {
                                        let idx = Int(rel * CGFloat(items.count))
                                        state.hoveredIndex = Swift.min(items.count - 1, Swift.max(0, idx))
                                        state.hoverPixelX = location.x
                                    }
                                case .ended:
                                    state.hoveredIndex = nil
                                }
                            }
                        if let idx = state.hoveredIndex, idx >= 0, idx < items.count {
                            let item = items[idx]
                            PhysioChartTooltip(
                                title: xLabel.isEmpty ? item.label : "\(xLabel): \(item.label)",
                                items: [PhysioChartHoverItem(
                                    name: yLabel.isEmpty ? item.label : yLabel,
                                    color: item.color,
                                    value: item.value
                                )]
                            )
                            .offset(x: physioTooltipOffset(pixelX: state.hoverPixelX, totalWidth: geometry.size.width), y: 4)
                            .allowsHitTesting(false)
                        }
                    }
                }
            }
            if !xLabel.isEmpty || !yLabel.isEmpty {
                HStack {
                    if !yLabel.isEmpty { Text(yLabel).font(.caption2).foregroundStyle(.secondary) }
                    Spacer()
                    if !xLabel.isEmpty { Text(xLabel).font(.caption2).foregroundStyle(.secondary) }
                }
            }
        }
        .padding(.vertical, 4)
    }
}

struct PhysioMetricCard: View {
    let label: String
    let value: String
    var detail: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3).bold()
            if let d = detail {
                Text(d).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .frame(minWidth: 130, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.gray.opacity(0.12)))
    }
}

struct PhysioMetricRow: View {
    let cards: [PhysioMetricCard]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], alignment: .leading, spacing: 8) {
            ForEach(Array(cards.enumerated()), id: \.offset) { pair in
                cards[pair.offset]
            }
        }
    }
}

struct PhysioSectionTitle: View {
    let text: String
    var body: some View {
        Text(text).font(.title2).bold().padding(.top, 8)
    }
}

struct PhysioInfoText: View {
    let text: String
    var body: some View {
        Text(text).font(.callout).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.blue.opacity(0.08)))
    }
}

struct PhysioWarningText: View {
    let text: String
    var color: Color
    var body: some View {
        Text(text).font(.callout).foregroundStyle(color)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 6).fill(color.opacity(0.1)))
    }
}

struct PhysioTheoryBox: View {
    let title: String
    let text: String
    var body: some View {
        DisclosureGroup(title) {
            Text(text).font(.callout).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).stroke(Color.gray.opacity(0.25)))
    }
}

struct PhysioRangeInput: View {
    let label: String
    @Binding var value: Double
    var body: some View {
        HStack(spacing: 4) {
            Text(label).font(.caption)
            TextField("", value: $value, format: .number)
                .textFieldStyle(.roundedBorder)
                .frame(width: 80)
        }
    }
}

struct PhysioNumberInput: View {
    let label: String
    @Binding var value: Double
    var width: CGFloat = 80
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            TextField("", value: $value, format: .number)
                .textFieldStyle(.roundedBorder)
                .frame(width: width)
        }
    }
}


// MARK: - PhysioNotesSection view state
final class PhysioNotesSectionState: ObservableObject {
    @Published var noteText: String = ""
    @Published var message: String? = nil
    @Published var noteTime: Double = 0.0
    @Published var notes: [[String: Any]] = []
}

struct PhysioNotesSection: View {
    let trainingFile: String
    let metric: String
    let maxTimeMinutes: Double
    let notesTitle: String
    let placeholder: String

    @StateObject private var state: PhysioNotesSectionState
    private let store: HistoryTrainingNotes

    init(trainingFile: String, metric: String, maxTimeMinutes: Double, notesTitle: String, placeholder: String) {
        self.trainingFile = trainingFile
        self.metric = metric
        let maxMinutes = maxTimeMinutes > 0 ? maxTimeMinutes : 60.0
        let initialMinutes = maxTimeMinutes > 0 ? maxTimeMinutes / 2.0 : 15.0
        self.maxTimeMinutes = maxMinutes
        self.notesTitle = notesTitle
        self.placeholder = placeholder
        self.store = HistoryTrainingNotes()
        let initial = PhysioNotesSectionState()
        initial.noteTime = initialMinutes
        _state = StateObject(wrappedValue: initial)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            DisclosureGroup("📝 Dodaj Notatkę do tej Analizy") {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .bottom, spacing: 8) {
                        PhysioNumberInput(label: "Czas (min)", value: Binding(get: { state.noteTime }, set: { state.noteTime = $0 }), width: 90)
                        TextField(placeholder, text: Binding(get: { state.noteText }, set: { state.noteText = $0 }))
                            .textFieldStyle(.roundedBorder)
                    }
                    HStack(spacing: 8) {
                        Button("➕ Dodaj Notatkę") { addNote() }
                        if let message = state.message {
                            Text(message).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.top, 4)
            }
            .padding(6)
            if !state.notes.isEmpty {
                Text(notesTitle).font(.headline)
                ForEach(Array(state.notes.enumerated()), id: \.offset) { pair in
                    let note = state.notes[pair.offset]
                    HStack(alignment: .top, spacing: 8) {
                        Text(physioNoteLine(note))
                            .font(.callout)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(6)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color.blue.opacity(0.08)))
                        Button("🗑️", role: .destructive) { deleteNote(at: pair.offset) }
                            .buttonStyle(.borderless)
                    }
                }
            }
        }
        .onAppear { reload() }
        .onChange(of: trainingFile) { _, _ in reload() }
    }

    private func reload() {
        guard !trainingFile.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            state.notes = []
            return
        }
        state.notes = store.getNotesForMetric(trainingFile, metric: metric)
    }

    private func addNote() {
        let text = state.noteText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            state.message = "Wpisz tekst notatki!"
            return
        }
        guard !trainingFile.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            state.message = "Brak nazwy pliku treningowego."
            return
        }
        let clampedTime = Swift.min(Swift.max(state.noteTime, 0.0), maxTimeMinutes)
        _ = store.addNote(trainingFile, timeMinute: clampedTime, metric: metric, text: text)
        state.noteText = ""
        state.message = String(format: "✅ Notatka: %@ @ %.1f min", text, clampedTime)
        reload()
    }

    private func deleteNote(at index: Int) {
        guard index >= 0, index < state.notes.count else { return }
        let target = state.notes[index]
        let allNotes = store.notesList(trainingFile)
        var globalIndex: Int? = nil
        for (i, candidate) in allNotes.enumerated() where physioNotesMatch(candidate, target) {
            globalIndex = i
            break
        }
        if let gi = globalIndex {
            _ = store.deleteNote(trainingFile, noteIndex: gi)
            reload()
        }
    }
}

private func physioNoteLine(_ note: [String: Any]) -> String {
    let minute = physioNoteNumber(note["time_minute"])
    let text = (note["text"] as? String) ?? ""
    return String(format: "⏱️ %.1f min | %@", minute, text)
}

private func physioNoteNumber(_ value: Any?) -> Double {
    if let d = value as? Double { return d }
    if let i = value as? Int { return Double(i) }
    if let n = value as? NSNumber { return n.doubleValue }
    return 0.0
}

private func physioNotesMatch(_ a: [String: Any], _ b: [String: Any]) -> Bool {
    let sameMetric = (a["metric"] as? String) == (b["metric"] as? String)
    let sameText = (a["text"] as? String) == (b["text"] as? String)
    let sameTimestamp = (a["timestamp"] as? String) == (b["timestamp"] as? String)
    let sameTime = abs(physioNoteNumber(a["time_minute"]) - physioNoteNumber(b["time_minute"])) < 1e-9
    return sameMetric && sameText && sameTimestamp && sameTime
}

struct PhysioScreen<Content: View>: View {
    let title: String
    let content: Content

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(title).font(.largeTitle).bold()
                content
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

enum PhysioFormat {
    static func num(_ value: Double?, digits: Int = 1, fallback: String = "—") -> String {
        guard let v = value, v.isFinite else { return fallback }
        return String(format: "%.\(digits)f", v)
    }

    static func int(_ value: Double?, fallback: String = "—") -> String {
        guard let v = value, v.isFinite else { return fallback }
        return String(format: "%.0f", v)
    }

    static func pct(_ value: Double?, digits: Int = 1) -> String {
        guard let v = value, v.isFinite else { return "—" }
        return String(format: "%.\(digits)f%%", v)
    }
}

func physioLinePoints(x: [Double], y: [Double], maxPoints: Int = 1500) -> [PhysioChartPoint] {
    let n = min(x.count, y.count)
    if n == 0 { return [] }
    let step = max(1, n / maxPoints)
    var out: [PhysioChartPoint] = []
    var i = 0
    while i < n {
        let xv = x[i]
        let yv = y[i]
        if xv.isFinite && yv.isFinite {
            out.append(PhysioChartPoint(x: xv, y: yv))
        }
        i += step
    }
    return out
}

func physioScatterPoints(x: [Double], y: [Double], maxPoints: Int = 2000) -> [PhysioChartPoint] {
    return physioLinePoints(x: x, y: y, maxPoints: maxPoints)
}

func physioIndicesInRange(time: [Double], limit: Int, start: Double, end: Double) -> [Int] {
    var out: [Int] = []
    let n = min(time.count, limit)
    for i in 0..<n where time[i] >= start && time[i] <= end {
        out.append(i)
    }
    return out
}

func physioTidalArray(ve: [Double], rr: [Double]) -> [Double] {
    let n = min(ve.count, rr.count)
    var tidal = [Double](repeating: Double.nan, count: n)
    for i in 0..<n {
        if rr[i] == 0 || rr[i].isNaN {
            tidal[i] = Double.nan
        } else {
            tidal[i] = ve[i] / rr[i]
        }
    }
    return tidal
}

func physioEfficiencySeries(watts: [Double], hr: [Double]) -> [Double] {
    let n = min(watts.count, hr.count)
    var efArray = [Double](repeating: Double.nan, count: n)
    for i in 0..<n where hr[i] > 50 && !hr[i].isNaN {
        efArray[i] = watts[i] / hr[i]
    }
    return efArray
}

func physioDriftScatterData(temp: [Double], hr: [Double], power: [Double]) -> (xs: [Double], ys: [Double]) {
    var xs: [Double] = []
    var ys: [Double] = []
    let n = min(temp.count, min(hr.count, power.count))
    for i in 0..<n where power[i] > 10 && hr[i] > 60 {
        let eff = power[i] / hr[i]
        if eff.isFinite && eff < 6.0 {
            xs.append(temp[i])
            ys.append(eff)
        }
    }
    return (xs, ys)
}

func physioThermalTempGrid() -> [Double] {
    var temps: [Double] = []
    var t = 37.0
    while t <= 41.0 + 1e-9 {
        temps.append(t)
        t += 0.2
    }
    return temps
}

func physioInterp(_ x: Double, xs: [Double], ys: [Double]) -> Double {
    var pairs: [(Double, Double)] = []
    let n = min(xs.count, ys.count)
    for i in 0..<n where xs[i].isFinite && ys[i].isFinite {
        pairs.append((xs[i], ys[i]))
    }
    if pairs.isEmpty { return 0.0 }
    pairs.sort { $0.0 < $1.0 }
    if x <= pairs[0].0 { return pairs[0].1 }
    if x >= pairs[pairs.count - 1].0 { return pairs[pairs.count - 1].1 }
    var lo = 0
    var hi = pairs.count - 1
    while hi - lo > 1 {
        let mid = (lo + hi) / 2
        if pairs[mid].0 <= x { lo = mid } else { hi = mid }
    }
    let x0 = pairs[lo].0
    let x1 = pairs[hi].0
    if x1 == x0 { return pairs[lo].1 }
    let frac = (x - x0) / (x1 - x0)
    return pairs[lo].1 + frac * (pairs[hi].1 - pairs[lo].1)
}
