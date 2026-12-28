import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Visible x-range model (zoom / pan / range selection)

struct AKDChartXRange: Equatable {
    var lower: Double
    var upper: Double

    init(lower: Double, upper: Double) {
        if lower <= upper {
            self.lower = lower
            self.upper = upper
        } else {
            self.lower = upper
            self.upper = lower
        }
    }

    var span: Double { upper - lower }

    static func fullRange(of x: [Double]) -> AKDChartXRange {
        var lo = Double.infinity
        var hi = -Double.infinity
        for v in x where v.isFinite {
            if v < lo { lo = v }
            if v > hi { hi = v }
        }
        if !lo.isFinite || !hi.isFinite {
            return AKDChartXRange(lower: 0, upper: 1)
        }
        if hi <= lo { hi = lo + 1 }
        return AKDChartXRange(lower: lo, upper: hi)
    }

    func clamped(to full: AKDChartXRange, minimumSpan: Double? = nil) -> AKDChartXRange {
        let fullSpan = full.span
        guard fullSpan.isFinite, fullSpan > 0 else { return full }
        let minSpan = min(fullSpan, max(minimumSpan ?? 0, fullSpan / 10000.0))
        var lo = lower.isFinite ? lower : full.lower
        var hi = upper.isFinite ? upper : full.upper
        if hi < lo { swap(&lo, &hi) }
        if hi - lo < minSpan {
            let mid = (lo + hi) / 2
            lo = mid - minSpan / 2
            hi = mid + minSpan / 2
        }
        if hi - lo >= fullSpan { return full }
        if lo < full.lower {
            hi += full.lower - lo
            lo = full.lower
        }
        if hi > full.upper {
            lo -= hi - full.upper
            hi = full.upper
        }
        lo = max(lo, full.lower)
        hi = min(hi, full.upper)
        if hi <= lo { return full }
        return AKDChartXRange(lower: lo, upper: hi)
    }

    func zoomed(by factor: Double, around anchor: Double, within full: AKDChartXRange) -> AKDChartXRange {
        guard factor.isFinite, factor > 0 else { return clamped(to: full) }
        let fullSpan = full.span
        guard fullSpan.isFinite, fullSpan > 0 else { return full }
        let minSpan = max(fullSpan / 10000.0, Double.ulpOfOne)
        let targetSpan = min(fullSpan, max(minSpan, span / factor))
        let safeAnchor = anchor.isFinite ? anchor : (lower + upper) / 2
        let clampedAnchor = min(max(safeAnchor, lower), upper)
        let fraction = span > 0 ? (clampedAnchor - lower) / span : 0.5
        let newLower = clampedAnchor - fraction * targetSpan
        return AKDChartXRange(lower: newLower, upper: newLower + targetSpan)
            .clamped(to: full, minimumSpan: minSpan)
    }

    func panned(by delta: Double, within full: AKDChartXRange) -> AKDChartXRange {
        guard delta.isFinite else { return clamped(to: full) }
        let currentSpan = span
        guard currentSpan < full.span else { return full }
        var lo = lower + delta
        var hi = upper + delta
        if lo < full.lower {
            hi += full.lower - lo
            lo = full.lower
        }
        if hi > full.upper {
            lo -= hi - full.upper
            hi = full.upper
        }
        return AKDChartXRange(lower: lo, upper: hi)
    }

    static func selection(from a: Double, to b: Double, within full: AKDChartXRange) -> AKDChartXRange? {
        guard a.isFinite, b.isFinite else { return nil }
        let fullSpan = full.span
        guard fullSpan.isFinite, fullSpan > 0 else { return nil }
        let minSpan = max(fullSpan / 10000.0, Double.ulpOfOne)
        let clippedLower = max(min(a, b), full.lower)
        let clippedUpper = min(max(a, b), full.upper)
        guard clippedUpper - clippedLower >= minSpan else { return nil }
        return AKDChartXRange(lower: clippedLower, upper: clippedUpper)
            .clamped(to: full, minimumSpan: minSpan)
    }
}

// MARK: - Plot layout shared by the interactive chart views

struct AKDChartLayout {
    let size: CGSize
    let plotRect: CGRect
    let fullXMin: Double
    let fullXMax: Double
    let xMin: Double
    let xMax: Double
    let leftMin: Double
    let leftMax: Double
    let rightMin: Double
    let rightMax: Double
    let hasRight: Bool
    let hiddenSeries: Set<Int>

    init(spec: AKDChartSpec, size: CGSize, xRange: AKDChartXRange? = nil, hiddenSeries: Set<Int> = []) {
        self.size = size
        self.hiddenSeries = hiddenSeries
        let hasRightSeries = spec.series.enumerated().contains { pair in
            !hiddenSeries.contains(pair.offset) && pair.element.axis == .right
        }
        self.hasRight = hasRightSeries
        let leftPad: CGFloat = 56
        let rightPad: CGFloat = hasRightSeries ? 56 : 14
        let topPad: CGFloat = 20
        let bottomPad: CGFloat = 34
        let w = max(10, size.width - leftPad - rightPad)
        let h = max(10, size.height - topPad - bottomPad)
        self.plotRect = CGRect(x: leftPad, y: topPad, width: w, height: h)

        let full = AKDChartXRange.fullRange(of: spec.x)
        self.fullXMin = full.lower
        self.fullXMax = full.upper
        let visible = (xRange ?? full).clamped(to: full)
        self.xMin = visible.lower
        self.xMax = visible.upper

        var lMin = Double.infinity
        var lMax = -Double.infinity
        var anyLeft = false
        var includeZero = false
        for (index, s) in spec.series.enumerated() where !hiddenSeries.contains(index) && s.axis == .left {
            if s.fill { includeZero = true }
            let n = min(s.values.count, spec.x.count)
            for i in 0..<n {
                let xv = spec.x[i]
                guard xv.isFinite, xv >= visible.lower, xv <= visible.upper else { continue }
                let v = s.values[i]
                if v.isFinite {
                    if v < lMin { lMin = v }
                    if v > lMax { lMax = v }
                    anyLeft = true
                }
            }
        }
        if let fixed = spec.fixedLeftRange {
            self.leftMin = fixed.lowerBound
            self.leftMax = fixed.upperBound
        } else if anyLeft {
            if includeZero {
                lMin = min(lMin, 0)
                lMax = max(lMax, 0)
            }
            if lMax == lMin { lMax = lMin + 1 }
            let pad = (lMax - lMin) * 0.05
            self.leftMin = lMin - pad
            self.leftMax = lMax + pad
        } else {
            self.leftMin = 0
            self.leftMax = 1
        }

        var rMin = Double.infinity
        var rMax = -Double.infinity
        var anyRight = false
        for (index, s) in spec.series.enumerated() where !hiddenSeries.contains(index) && s.axis == .right {
            let n = min(s.values.count, spec.x.count)
            for i in 0..<n {
                let xv = spec.x[i]
                guard xv.isFinite, xv >= visible.lower, xv <= visible.upper else { continue }
                let v = s.values[i]
                if v.isFinite {
                    if v < rMin { rMin = v }
                    if v > rMax { rMax = v }
                    anyRight = true
                }
            }
        }
        if anyRight {
            if rMax == rMin { rMax = rMin + 1 }
            let pad = (rMax - rMin) * 0.05
            self.rightMin = rMin - pad
            self.rightMax = rMax + pad
        } else {
            self.rightMin = 0
            self.rightMax = 1
        }
    }

    func xToPixel(_ xv: Double) -> CGFloat {
        let t = (xv - xMin) / (xMax - xMin)
        return plotRect.minX + CGFloat(t) * plotRect.width
    }

    func valueToPixel(_ value: Double, min lo: Double, max hi: Double) -> CGFloat {
        let t = (hi == lo) ? 0.5 : (value - lo) / (hi - lo)
        return plotRect.maxY - CGFloat(t) * plotRect.height
    }

    func pixelToX(_ px: CGFloat) -> Double {
        let t = Double((px - plotRect.minX) / max(1, plotRect.width))
        return xMin + t * (xMax - xMin)
    }

    func valueRange(forSeriesAt index: Int, in spec: AKDChartSpec) -> (min: Double, max: Double)? {
        guard index >= 0, index < spec.series.count else { return nil }
        let s = spec.series[index]
        switch s.axis {
        case .left:
            return (leftMin, leftMax)
        case .right:
            return (rightMin, rightMax)
        case .own:
            var mn = Double.infinity
            var mx = -Double.infinity
            let n = min(s.values.count, spec.x.count)
            for i in 0..<n {
                let xv = spec.x[i]
                guard xv.isFinite, xv >= xMin, xv <= xMax else { continue }
                let v = s.values[i]
                if v.isFinite {
                    if v < mn { mn = v }
                    if v > mx { mx = v }
                }
            }
            if !mn.isFinite || !mx.isFinite { return nil }
            if mx == mn { mx = mn + 1 }
            return (mn, mx)
        }
    }

    func nearestIndex(spec: AKDChartSpec, targetX: Double) -> Int? {
        let n = spec.x.count
        if n == 0 { return nil }
        // Restrict the search to points inside the visible x-range.
        var lo = 0
        var hi = n
        while lo < hi {
            let mid = (lo + hi) / 2
            if spec.x[mid] < xMin { lo = mid + 1 } else { hi = mid }
        }
        let first = lo
        lo = 0
        hi = n
        while lo < hi {
            let mid = (lo + hi) / 2
            if spec.x[mid] <= xMax { lo = mid + 1 } else { hi = mid }
        }
        let last = lo - 1
        if first > last || first >= n || last < 0 { return nil }
        let target = min(max(targetX, spec.x[first]), spec.x[last])
        var a = first
        var b = last
        while a < b {
            let mid = (a + b) / 2
            if spec.x[mid] < target { a = mid + 1 } else { b = mid }
        }
        if a > first && abs(spec.x[a - 1] - target) < abs(spec.x[a] - target) {
            return a - 1
        }
        return a
    }
}

// MARK: - Interactive multi-axis line chart (Canvas + hover/drag readout)

enum AKDChartInteractionMode: String, CaseIterable {
    case readout
    case rangeSelect
    case pan

    var title: String {
        switch self {
        case .readout: return "Odczyt"
        case .rangeSelect: return "Zakres"
        case .pan: return "Pan"
        }
    }

    var icon: String {
        switch self {
        case .readout: return "cursorarrow"
        case .rangeSelect: return "square.dashed"
        case .pan: return "hand.draw"
        }
    }

    var help: String {
        switch self {
        case .readout: return "Najedź lub przeciągnij, aby odczytać wartości"
        case .rangeSelect: return "Przeciągnij, aby zaznaczyć zakres osi X i powiększyć"
        case .pan: return "Przeciągnij, aby przesunąć widok (po powiększeniu)"
        }
    }
}

// MARK: - Chart view state (ObservableObject to avoid SwiftUIMacros.StateMacro)
final class AKDChartViewState: ObservableObject {
    @Published var selectedIndex: Int? = nil
    @Published var mode: AKDChartInteractionMode = .readout
    @Published var xRange: AKDChartXRange? = nil
    @Published var hiddenSeries: Set<Int> = []
    @Published var selectionStart: Double? = nil
    @Published var selectionEnd: Double? = nil
    @Published var panStartRange: AKDChartXRange? = nil
    @Published var panStartX: CGFloat? = nil
    @Published var magnifyStartRange: AKDChartXRange? = nil
    @Published var exportStatus: String? = nil
    @Published var exportFailed: Bool = false
}

struct AKDLineChartView: View {
    @StateObject private var state = AKDChartViewState()
    let spec: AKDChartSpec
    var height: CGFloat = 300

    init(spec: AKDChartSpec, height: CGFloat = 300) {
        self.spec = spec
        self.height = height
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !spec.title.isEmpty {
                Text(spec.title)
                    .font(.headline)
                    .foregroundStyle(AKDColors.textPrimary)
            }
            if spec.x.isEmpty || spec.series.isEmpty {
                Text("Brak danych do wykresu.")
                    .font(.callout)
                    .foregroundStyle(AKDColors.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: height / 2)
            } else {
                toolbar
                if let status = state.exportStatus {
                    Text(status)
                        .font(.caption2)
                        .foregroundStyle(state.exportFailed ? AKDColors.bad : AKDColors.good)
                }
                GeometryReader { geo in
                    let layout = AKDChartLayout(spec: spec, size: geo.size, xRange: state.xRange, hiddenSeries: state.hiddenSeries)
                    ZStack(alignment: .topLeading) {
                        Canvas { context, size in
                            AKDChartDrawing.draw(
                                context: &context,
                                size: size,
                                spec: spec,
                                layout: layout,
                                selectedIndex: state.selectedIndex,
                                selectionRange: activeSelectionRange()
                            )
                        }
                        if let idx = state.selectedIndex, idx >= 0, idx < spec.x.count {
                            tooltipView(index: idx, layout: layout, size: geo.size)
                        }
                    }
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let location):
                            if state.mode == .readout {
                                updateSelection(location: location, layout: layout)
                            }
                        case .ended:
                            state.selectedIndex = nil
                        }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                handleDragChanged(value, layout: layout)
                            }
                            .onEnded { value in
                                handleDragEnded(value, layout: layout)
                            }
                    )
                    .simultaneousGesture(
                        MagnificationGesture()
                            .onChanged { value in
                                handleMagnify(value, layout: layout)
                            }
                            .onEnded { _ in
                                state.magnifyStartRange = nil
                            }
                    )
                }
                .frame(height: height)
            }
            legendRow
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AKDColors.panel)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(AKDColors.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private var fullRange: AKDChartXRange {
        AKDChartXRange.fullRange(of: spec.x)
    }

    private var visibleRange: AKDChartXRange {
        let full = fullRange
        return (state.xRange ?? full).clamped(to: full)
    }

    private var isZoomed: Bool {
        let full = fullRange
        return (state.xRange ?? full).clamped(to: full) != full
    }

    private var interactionHint: String {
        switch state.mode {
        case .readout:
            return "Najedź / przeciągnij, aby odczytać wartości"
        case .rangeSelect:
            return "Przeciągnij, aby zaznaczyć zakres osi X"
        case .pan:
            return isZoomed ? "Przeciągnij, aby przesunąć widok" : "Powiększ wykres, aby przesuwać widok"
        }
    }

    private var toolbar: some View {
        HStack(spacing: 6) {
            ForEach(AKDChartInteractionMode.allCases, id: \.rawValue) { item in
                modeButton(item)
            }
            Divider().frame(height: 14)
            toolbarIconButton(systemName: "minus.magnifyingglass", help: "Pomniejsz wykres") {
                zoom(by: 1.0 / 1.4)
            }
            toolbarIconButton(systemName: "plus.magnifyingglass", help: "Powiększ wykres") {
                zoom(by: 1.4)
            }
            toolbarIconButton(
                systemName: "arrow.counterclockwise",
                help: "Resetuj zoom do pełnego zakresu",
                disabled: !isZoomed
            ) {
                resetZoom()
            }
            Spacer(minLength: 4)
            if isZoomed {
                Text("\(formatX(visibleRange.lower)) - \(formatX(visibleRange.upper))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(AKDColors.textSecondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            Button(action: { exportPNG() }) {
                Label("PNG", systemImage: "square.and.arrow.down")
                    .font(.caption2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 5).fill(AKDColors.accent.opacity(0.15)))
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(AKDColors.accent.opacity(0.6), lineWidth: 1))
                    .foregroundStyle(AKDColors.accent)
            }
            .buttonStyle(.plain)
            .help(Text("Zapisz wykres jako plik PNG"))
            .accessibilityLabel(Text("Zapisz wykres jako PNG"))
        }
    }

    private func modeButton(_ item: AKDChartInteractionMode) -> some View {
        let selected = state.mode == item
        return Button(action: {
            state.mode = item
            state.selectedIndex = nil
            state.selectionStart = nil
            state.selectionEnd = nil
            state.panStartRange = nil
            state.panStartX = nil
        }) {
            Label(item.title, systemImage: item.icon)
                .font(.caption2)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .fill(selected ? AKDColors.accent.opacity(0.22) : Color.clear)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .stroke(selected ? AKDColors.accent : AKDColors.border, lineWidth: 1)
                )
                .foregroundStyle(selected ? AKDColors.textPrimary : AKDColors.textSecondary)
        }
        .buttonStyle(.plain)
        .help(Text(item.help))
        .accessibilityLabel(Text(item.title))
        .accessibilityValue(Text(selected ? "wybrany" : "niewybrany"))
    }

    private func toolbarIconButton(
        systemName: String,
        help: String,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.caption)
                .padding(4)
                .foregroundStyle(disabled ? AKDColors.textSecondary.opacity(0.4) : AKDColors.textSecondary)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(Text(help))
        .accessibilityLabel(Text(help))
    }

    private var legendRow: some View {
        HStack(spacing: 14) {
            ForEach(Array(spec.series.enumerated()), id: \.offset) { pair in
                let index = pair.offset
                let s = pair.element
                let hidden = state.hiddenSeries.contains(index)
                Button(action: { toggleSeries(index) }) {
                    HStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(Color(akdHex: s.colorHex).opacity(hidden ? 0.3 : 1.0))
                            .frame(width: 16, height: 3)
                        Text(s.name)
                            .font(.caption)
                            .strikethrough(hidden)
                            .foregroundStyle(AKDColors.textSecondary.opacity(hidden ? 0.6 : 1.0))
                    }
                }
                .buttonStyle(.plain)
                .help(Text(hidden ? "Pokaż serię \(s.name)" : "Ukryj serię \(s.name)"))
                .accessibilityLabel(Text(hidden ? "Pokaż serię \(s.name)" : "Ukryj serię \(s.name)"))
                .accessibilityValue(Text(hidden ? "ukryta" : "widoczna"))
            }
            Spacer(minLength: 4)
            Text(interactionHint)
                .font(.caption2)
                .foregroundStyle(AKDColors.textSecondary.opacity(0.8))
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }

    private func toggleSeries(_ index: Int) {
        if state.hiddenSeries.contains(index) {
            state.hiddenSeries.remove(index)
        } else {
            state.hiddenSeries.insert(index)
        }
        state.selectedIndex = nil
    }

    private func activeSelectionRange() -> AKDChartXRange? {
        guard let a = state.selectionStart, let b = state.selectionEnd, a.isFinite, b.isFinite else { return nil }
        let lo = min(a, b)
        let hi = max(a, b)
        guard hi > lo else { return nil }
        return AKDChartXRange(lower: lo, upper: hi)
    }

    private func handleDragChanged(_ value: DragGesture.Value, layout: AKDChartLayout) {
        switch state.mode {
        case .readout:
            updateSelection(location: value.location, layout: layout)
        case .rangeSelect:
            updateRangeSelection(location: value.location, layout: layout)
        case .pan:
            updatePan(location: value.location, layout: layout)
        }
    }

    private func handleDragEnded(_ value: DragGesture.Value, layout: AKDChartLayout) {
        switch state.mode {
        case .readout:
            state.selectedIndex = nil
        case .rangeSelect:
            finishRangeSelection(layout: layout)
        case .pan:
            state.panStartRange = nil
            state.panStartX = nil
        }
    }

    private func updateRangeSelection(location: CGPoint, layout: AKDChartLayout) {
        let rect = layout.plotRect
        let px = min(max(location.x, rect.minX), rect.maxX)
        let xv = min(max(layout.pixelToX(px), layout.xMin), layout.xMax)
        if state.selectionStart == nil {
            state.selectionStart = xv
            state.selectedIndex = nil
        }
        state.selectionEnd = xv
    }

    private func finishRangeSelection(layout: AKDChartLayout) {
        defer {
            state.selectionStart = nil
            state.selectionEnd = nil
            state.selectedIndex = nil
        }
        guard let a = state.selectionStart, let b = state.selectionEnd else { return }
        let full = AKDChartXRange(lower: layout.fullXMin, upper: layout.fullXMax)
        let pixelSpan = abs(layout.xToPixel(a) - layout.xToPixel(b))
        guard pixelSpan >= 4,
              let selected = AKDChartXRange.selection(from: a, to: b, within: full) else { return }
        let clamped = selected.clamped(to: full)
        state.xRange = clamped == full ? nil : clamped
        state.mode = .readout
    }

    private func updatePan(location: CGPoint, layout: AKDChartLayout) {
        let full = AKDChartXRange(lower: layout.fullXMin, upper: layout.fullXMax)
        if state.panStartRange == nil || state.panStartX == nil {
            state.panStartRange = AKDChartXRange(lower: layout.xMin, upper: layout.xMax)
            state.panStartX = location.x
            state.selectedIndex = nil
        }
        guard let startRange = state.panStartRange, let startX = state.panStartX else { return }
        let width = max(1, layout.plotRect.width)
        let deltaX = location.x - startX
        let delta = -Double(deltaX / width) * startRange.span
        let next = startRange.panned(by: delta, within: full)
        state.xRange = next == full ? nil : next
    }

    private func handleMagnify(_ value: CGFloat, layout: AKDChartLayout) {
        guard value.isFinite, value > 0 else { return }
        let full = AKDChartXRange(lower: layout.fullXMin, upper: layout.fullXMax)
        let start = state.magnifyStartRange ?? AKDChartXRange(lower: layout.xMin, upper: layout.xMax)
        if state.magnifyStartRange == nil {
            state.magnifyStartRange = start
        }
        let anchor = (start.lower + start.upper) / 2
        let next = start.zoomed(by: Double(value), around: anchor, within: full)
        state.xRange = next == full ? nil : next
        state.selectedIndex = nil
    }

    private func zoom(by factor: Double) {
        let full = fullRange
        let current = visibleRange
        let center = (current.lower + current.upper) / 2
        let next = current.zoomed(by: factor, around: center, within: full)
        state.xRange = next == full ? nil : next
        state.selectedIndex = nil
        clearDragState()
    }

    private func resetZoom() {
        state.xRange = nil
        state.selectedIndex = nil
        clearDragState()
    }

    private func clearDragState() {
        state.selectionStart = nil
        state.selectionEnd = nil
        state.panStartRange = nil
        state.panStartX = nil
        state.magnifyStartRange = nil
    }

    private func formatX(_ value: Double) -> String {
        AKDChartDrawing.formatX(value, spec: spec)
    }

    private func defaultPNGName() -> String {
        let parts = spec.title
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        let base = parts.isEmpty ? "wykres" : parts.joined(separator: "_")
        return base + ".png"
    }

    private func exportPNG() {
        MainActor.assumeIsolated {
            performExportPNG()
        }
    }

    @MainActor
    private func performExportPNG() {
        guard let png = AKDChartPNGExporter.pngData(
            spec: spec,
            chartHeight: height,
            xRange: isZoomed ? visibleRange : nil,
            hiddenSeries: state.hiddenSeries
        ) else {
            state.exportStatus = "Nie udało się wygenerować pliku PNG."
            state.exportFailed = true
            return
        }
        let panel = NSSavePanel()
        panel.title = "Zapisz wykres jako PNG"
        panel.nameFieldStringValue = defaultPNGName()
        panel.allowedContentTypes = [.png]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else {
            state.exportStatus = nil
            state.exportFailed = false
            return
        }
        do {
            try png.write(to: url, options: .atomic)
            state.exportStatus = "Zapisano PNG: \(url.lastPathComponent)"
            state.exportFailed = false
        } catch {
            state.exportStatus = "Błąd zapisu PNG: \(error.localizedDescription)"
            state.exportFailed = true
        }
    }

    private func updateSelection(location: CGPoint, layout: AKDChartLayout) {
        let rect = layout.plotRect
        if location.x < rect.minX - 12 || location.x > rect.maxX + 12 || location.y < rect.minY - 12 || location.y > rect.maxY + 12 {
            state.selectedIndex = nil
            return
        }
        let xv = layout.pixelToX(location.x)
        state.selectedIndex = layout.nearestIndex(spec: spec, targetX: xv)
    }

    private func tooltipView(index: Int, layout: AKDChartLayout, size: CGSize) -> some View {
        let px = layout.xToPixel(spec.x[index])
        let tooltipWidth: CGFloat = 170
        let clampedX = min(max(px - tooltipWidth / 2, 4), max(4, size.width - tooltipWidth - 4))
        let timeText: String = spec.xLabel.contains("[s]")
            ? "Czas: \(AKDMath.formatFixed(spec.x[index], 0)) s"
            : "Czas: \(AKDMath.formatFixed(spec.x[index], 1)) min"
        return VStack(alignment: .leading, spacing: 3) {
            Text(timeText)
                .font(.caption.bold())
                .foregroundStyle(AKDColors.textPrimary)
            ForEach(Array(spec.series.enumerated()), id: \.offset) { pair in
                if !state.hiddenSeries.contains(pair.offset) {
                    let s = pair.element
                    let val = index < s.values.count ? s.values[index] : Double.nan
                    HStack(spacing: 5) {
                        Circle().fill(Color(akdHex: s.colorHex)).frame(width: 7, height: 7)
                        Text(s.name)
                            .font(.caption2)
                            .foregroundStyle(AKDColors.textSecondary)
                        Spacer(minLength: 4)
                        Text(AKDChartDrawing.formatValue(seriesName: s.name, value: val))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(AKDColors.textPrimary)
                    }
                }
            }
        }
        .padding(8)
        .frame(width: tooltipWidth, alignment: .leading)
        .background(AKDColors.panelAlt)
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(AKDColors.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .offset(x: clampedX, y: 6)
        .allowsHitTesting(false)
    }
}

enum AKDChartDrawing {
    static func formatValue(seriesName: String, value: Double) -> String {
        if value.isNaN { return "--" }
        let lower = seriesName.lowercased()
        if lower.contains("moc") { return "\(AKDMath.formatFixed(value, 0)) W" }
        if lower == "hr" || lower.hasPrefix("hr ") { return "\(AKDMath.formatFixed(value, 0)) bpm" }
        if lower.contains("smo2") { return "\(AKDMath.formatFixed(value, 1))%" }
        if lower.contains("ve") { return "\(AKDMath.formatFixed(value, 1)) L/min" }
        if lower.contains("rr") || lower.contains("br") { return "\(AKDMath.formatFixed(value, 1)) /min" }
        if lower.contains("thb") { return "\(AKDMath.formatFixed(value, 2)) g/dL" }
        return AKDMath.formatFixed(value, 1)
    }

    static func formatX(_ value: Double, spec: AKDChartSpec) -> String {
        if spec.xLabel.contains("[s]") {
            return "\(AKDMath.formatFixed(value, 0)) s"
        }
        return "\(AKDMath.formatFixed(value, 1)) min"
    }

    static func draw(
        context: inout GraphicsContext,
        size: CGSize,
        spec: AKDChartSpec,
        layout: AKDChartLayout,
        selectedIndex: Int?,
        selectionRange: AKDChartXRange? = nil
    ) {
        let rect = layout.plotRect
        let hiddenSeries = layout.hiddenSeries
        let gridColor = AKDColors.border.opacity(0.7)
        let axisText = AKDColors.textSecondary

        // Horizontal grid + y labels
        let ticks = 4
        for i in 0...ticks {
            let frac = CGFloat(i) / CGFloat(ticks)
            let y = rect.minY + frac * rect.height
            var grid = Path()
            grid.move(to: CGPoint(x: rect.minX, y: y))
            grid.addLine(to: CGPoint(x: rect.maxX, y: y))
            context.stroke(grid, with: .color(gridColor), lineWidth: 0.6)
            let leftVal = layout.leftMax - Double(frac) * (layout.leftMax - layout.leftMin)
            context.draw(
                Text(formatAxis(leftVal, range: layout.leftMax - layout.leftMin))
                    .font(.system(size: 9))
                    .foregroundColor(axisText),
                at: CGPoint(x: rect.minX - 5, y: y), anchor: .trailing
            )
            if layout.hasRight {
                let rightVal = layout.rightMax - Double(frac) * (layout.rightMax - layout.rightMin)
                context.draw(
                    Text(formatAxis(rightVal, range: layout.rightMax - layout.rightMin))
                        .font(.system(size: 9))
                        .foregroundColor(axisText),
                    at: CGPoint(x: rect.maxX + 5, y: y), anchor: .leading
                )
            }
        }

        // Vertical grid + x labels
        let xTicks = 5
        for i in 0...xTicks {
            let frac = CGFloat(i) / CGFloat(xTicks)
            let xv = layout.xMin + Double(frac) * (layout.xMax - layout.xMin)
            let px = rect.minX + frac * rect.width
            var grid = Path()
            grid.move(to: CGPoint(x: px, y: rect.minY))
            grid.addLine(to: CGPoint(x: px, y: rect.maxY))
            context.stroke(grid, with: .color(gridColor.opacity(0.6)), lineWidth: 0.5)
            context.draw(
                Text(formatAxis(xv, range: layout.xMax - layout.xMin))
                    .font(.system(size: 9))
                    .foregroundColor(axisText),
                at: CGPoint(x: px, y: rect.maxY + 4), anchor: .top
            )
        }

        // Axis titles
        if !spec.leftAxisTitle.isEmpty {
            context.draw(
                Text(spec.leftAxisTitle).font(.system(size: 9, weight: .semibold)).foregroundColor(axisText),
                at: CGPoint(x: 4, y: 4), anchor: .topLeading
            )
        }
        if let rt = spec.rightAxisTitle, !rt.isEmpty {
            context.draw(
                Text(rt).font(.system(size: 9, weight: .semibold)).foregroundColor(axisText),
                at: CGPoint(x: size.width - 4, y: 4), anchor: .topTrailing
            )
        }
        context.draw(
            Text(spec.xLabel).font(.system(size: 9)).foregroundColor(axisText),
            at: CGPoint(x: rect.midX, y: size.height - 3), anchor: .bottom
        )

        // Horizontal reference lines (VT1/VT2)
        for hl in spec.hLines {
            guard hl.value.isFinite else { continue }
            if hl.value >= layout.rightMin && hl.value <= layout.rightMax && layout.hasRight {
                let y = layout.valueToPixel(hl.value, min: layout.rightMin, max: layout.rightMax)
                var path = Path()
                path.move(to: CGPoint(x: rect.minX, y: y))
                path.addLine(to: CGPoint(x: rect.maxX, y: y))
                context.stroke(path, with: .color(Color(akdHex: hl.colorHex)), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                context.draw(
                    Text(hl.label).font(.system(size: 9, weight: .bold)).foregroundColor(Color(akdHex: hl.colorHex)),
                    at: CGPoint(x: rect.maxX - 3, y: y - 2), anchor: .bottomTrailing
                )
            } else if hl.value >= layout.leftMin && hl.value <= layout.leftMax {
                let y = layout.valueToPixel(hl.value, min: layout.leftMin, max: layout.leftMax)
                var path = Path()
                path.move(to: CGPoint(x: rect.minX, y: y))
                path.addLine(to: CGPoint(x: rect.maxX, y: y))
                context.stroke(path, with: .color(Color(akdHex: hl.colorHex)), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                context.draw(
                    Text(hl.label).font(.system(size: 9, weight: .bold)).foregroundColor(Color(akdHex: hl.colorHex)),
                    at: CGPoint(x: rect.maxX - 3, y: y - 2), anchor: .bottomTrailing
                )
            }
        }

        // Keep selection, series and crosshair inside the plot area.
        var clipped = context
        clipped.clip(to: Path(rect))

        // Selected range band
        if let selectionRange = selectionRange {
            let x0 = layout.xToPixel(selectionRange.lower)
            let x1 = layout.xToPixel(selectionRange.upper)
            let selRect = CGRect(x: min(x0, x1), y: rect.minY, width: abs(x1 - x0), height: rect.height)
            if selRect.width > 0 {
                clipped.fill(Path(selRect), with: .color(AKDColors.accent.opacity(0.16)))
                clipped.stroke(
                    Path(selRect),
                    with: .color(AKDColors.accent.opacity(0.7)),
                    style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                )
                if selRect.width >= 36 {
                    let label = "\(formatX(selectionRange.lower, spec: spec)) - \(formatX(selectionRange.upper, spec: spec))"
                    clipped.draw(
                        Text(label).font(.system(size: 9, weight: .semibold)).foregroundColor(AKDColors.textPrimary),
                        at: CGPoint(x: selRect.midX, y: rect.minY + 4), anchor: .top
                    )
                }
            }
        }

        // Data series
        for (seriesIndex, s) in spec.series.enumerated() {
            if hiddenSeries.contains(seriesIndex) { continue }
            let n = min(spec.x.count, s.values.count)
            if n == 0 { continue }
            guard let range = layout.valueRange(forSeriesAt: seriesIndex, in: spec) else { continue }
            let lo = range.min
            let hi = range.max
            let color = Color(akdHex: s.colorHex)
            var line = Path()
            var started = false
            var firstPoint: CGPoint? = nil
            var lastPoint: CGPoint? = nil
            for i in 0..<n {
                let xv = spec.x[i]
                let yv = s.values[i]
                if !xv.isFinite || !yv.isFinite {
                    started = false
                    continue
                }
                let p = CGPoint(x: layout.xToPixel(xv), y: layout.valueToPixel(yv, min: lo, max: hi))
                if started {
                    line.addLine(to: p)
                } else {
                    line.move(to: p)
                    if firstPoint == nil { firstPoint = p }
                    started = true
                }
                lastPoint = p
            }
            if s.fill, let fp = firstPoint, let lp = lastPoint {
                var fillPath = line
                fillPath.addLine(to: CGPoint(x: lp.x, y: rect.maxY))
                fillPath.addLine(to: CGPoint(x: fp.x, y: rect.maxY))
                fillPath.closeSubpath()
                clipped.fill(fillPath, with: .color(color.opacity(0.16)))
            }
            let style: StrokeStyle
            switch s.style {
            case .solid: style = StrokeStyle(lineWidth: 1.6)
            case .dashed: style = StrokeStyle(lineWidth: 1.5, dash: [6, 4])
            case .dotted: style = StrokeStyle(lineWidth: 1.6, dash: [2, 3])
            }
            clipped.stroke(line, with: .color(color), style: style)
        }

        // Selection crosshair
        if let idx = selectedIndex, idx >= 0, idx < spec.x.count {
            let xv = spec.x[idx]
            if xv.isFinite && xv >= layout.xMin && xv <= layout.xMax {
                let px = layout.xToPixel(xv)
                var vline = Path()
                vline.move(to: CGPoint(x: px, y: rect.minY))
                vline.addLine(to: CGPoint(x: px, y: rect.maxY))
                clipped.stroke(vline, with: .color(AKDColors.textPrimary.opacity(0.5)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                for (seriesIndex, s) in spec.series.enumerated() {
                    if hiddenSeries.contains(seriesIndex) { continue }
                    if idx >= s.values.count { continue }
                    let yv = s.values[idx]
                    if !yv.isFinite { continue }
                    guard let range = layout.valueRange(forSeriesAt: seriesIndex, in: spec) else { continue }
                    let py = layout.valueToPixel(yv, min: range.min, max: range.max)
                    let dot = Path(ellipseIn: CGRect(x: px - 3, y: py - 3, width: 6, height: 6))
                    clipped.fill(dot, with: .color(Color(akdHex: s.colorHex)))
                }
            }
        }
    }

    private static func formatAxis(_ value: Double, range: Double) -> String {
        if range >= 20 { return AKDMath.formatFixed(value, 0) }
        if range >= 2 { return AKDMath.formatFixed(value, 1) }
        return AKDMath.formatFixed(value, 2)
    }
}

// MARK: - PNG export

private struct AKDChartExportView: View {
    let spec: AKDChartSpec
    let chartHeight: CGFloat
    let width: CGFloat
    let xRange: AKDChartXRange?
    let hiddenSeries: Set<Int>

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !spec.title.isEmpty {
                Text(spec.title)
                    .font(.headline)
                    .foregroundStyle(AKDColors.textPrimary)
            }
            Canvas { context, size in
                let layout = AKDChartLayout(spec: spec, size: size, xRange: xRange, hiddenSeries: hiddenSeries)
                AKDChartDrawing.draw(
                    context: &context,
                    size: size,
                    spec: spec,
                    layout: layout,
                    selectedIndex: nil
                )
            }
            .frame(width: width, height: chartHeight)
            HStack(spacing: 14) {
                ForEach(Array(spec.series.enumerated()), id: \.offset) { pair in
                    if !hiddenSeries.contains(pair.offset) {
                        HStack(spacing: 5) {
                            RoundedRectangle(cornerRadius: 1.5)
                                .fill(Color(akdHex: pair.element.colorHex))
                                .frame(width: 16, height: 3)
                            Text(pair.element.name)
                                .font(.caption)
                                .foregroundStyle(AKDColors.textSecondary)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(height: 18)
        }
        .padding(14)
        .frame(width: width + 28, alignment: .leading)
        .background(AKDColors.panel)
    }
}

enum AKDChartPNGExporter {
    @MainActor
    static func pngData(
        spec: AKDChartSpec,
        chartHeight: CGFloat,
        xRange: AKDChartXRange?,
        hiddenSeries: Set<Int>,
        width: CGFloat = 1000
    ) -> Data? {
        let content = AKDChartExportView(
            spec: spec,
            chartHeight: max(160, chartHeight),
            width: max(320, width),
            xRange: xRange,
            hiddenSeries: hiddenSeries
        )
        let renderer = ImageRenderer(content: content)
        renderer.scale = 2.0
        guard let cgImage = renderer.cgImage else { return nil }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        return rep.representation(using: .png, properties: [:])
    }
}

// MARK: - Interactive HR histogram


// MARK: - Histogram view state
final class AKDHistogramViewState: ObservableObject {
    @Published var selectedBpm: Int? = nil
}

struct AKDHistogramView: View {
    @StateObject private var histogramState = AKDHistogramViewState()
    let bins: [AKDHRBin]
    var colorHex: String = "#ef553b"
    var height: CGFloat = 190

    init(bins: [AKDHRBin], colorHex: String = "#ef553b", height: CGFloat = 190) {
        self.bins = bins
        self.colorHex = colorHex
        self.height = height
    }

    var body: some View {
        if bins.isEmpty {
            Text("Brak danych tętna.")
                .font(.callout)
                .foregroundStyle(AKDColors.textSecondary)
                .frame(maxWidth: .infinity, minHeight: 120)
        } else {
            GeometryReader { geo in
                let size = geo.size
                let plot = CGRect(x: 10, y: 8, width: max(10, size.width - 20), height: max(10, size.height - 30))
                let minBpm = bins.map { $0.bpm }.min() ?? 0
                let maxBpm = bins.map { $0.bpm }.max() ?? 1
                let maxCount = max(1, bins.map { $0.seconds }.max() ?? 1)
                let slotCount = max(1, maxBpm - minBpm + 1)
                let barWidth = plot.width / CGFloat(slotCount)
                ZStack(alignment: .topLeading) {
                    Canvas { context, _ in
                        for b in bins {
                            let x = plot.minX + CGFloat(b.bpm - minBpm) * barWidth
                            let h = CGFloat(b.seconds) / CGFloat(maxCount) * plot.height
                            let r = CGRect(x: x, y: plot.maxY - h, width: max(1, barWidth - 1), height: h)
                            let col = Color(akdHex: colorHex)
                            context.fill(Path(r), with: .color(histogramState.selectedBpm == b.bpm ? col : col.opacity(0.8)))
                        }
                        context.draw(
                            Text("\(minBpm)").font(.system(size: 9)).foregroundColor(AKDColors.textSecondary),
                            at: CGPoint(x: plot.minX, y: plot.maxY + 4), anchor: .topLeading
                        )
                        context.draw(
                            Text("\(maxBpm) BPM").font(.system(size: 9)).foregroundColor(AKDColors.textSecondary),
                            at: CGPoint(x: plot.maxX, y: plot.maxY + 4), anchor: .topTrailing
                        )
                    }
                    if let bpm = histogramState.selectedBpm, let bin = bins.first(where: { $0.bpm == bpm }) {
                        Text("\(bin.bpm) BPM · \(bin.seconds) s")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(AKDColors.textPrimary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(AKDColors.panelAlt)
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(AKDColors.border, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .offset(x: min(max(plot.minX + CGFloat(bin.bpm - minBpm) * barWidth, 4), max(4, size.width - 120)), y: 4)
                            .allowsHitTesting(false)
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let loc):
                        updateSelection(loc: loc, plot: plot, minBpm: minBpm, maxBpm: maxBpm, barWidth: barWidth)
                    case .ended:
                        histogramState.selectedBpm = nil
                    }
                }
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            updateSelection(loc: value.location, plot: plot, minBpm: minBpm, maxBpm: maxBpm, barWidth: barWidth)
                        }
                        .onEnded { _ in histogramState.selectedBpm = nil }
                )
            }
            .frame(height: height)
        }
    }

    private func updateSelection(loc: CGPoint, plot: CGRect, minBpm: Int, maxBpm: Int, barWidth: CGFloat) {
        if loc.x < plot.minX - 4 || loc.x > plot.maxX + 4 {
            histogramState.selectedBpm = nil
            return
        }
        let idx = Int((loc.x - plot.minX) / max(1, barWidth))
        let bpm = minBpm + idx
        if bpm >= minBpm && bpm <= maxBpm {
            histogramState.selectedBpm = bins.first(where: { $0.bpm == bpm })?.bpm
        } else {
            histogramState.selectedBpm = nil
        }
    }
}

// MARK: - Zone distribution bars

struct AKDZoneBarsView: View {
    let zones: [AKDZoneShare]

    var body: some View {
        VStack(spacing: 6) {
            ForEach(zones) { z in
                HStack(spacing: 8) {
                    Text(z.label)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(AKDColors.textSecondary)
                        .frame(width: 24, alignment: .leading)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(AKDColors.panelAlt)
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color(akdHex: z.colorHex))
                                .frame(width: max(2, geo.size.width * CGFloat(min(100, max(0, z.pct)) / 100.0)))
                        }
                    }
                    .frame(height: 16)
                    Text("\(AKDMath.formatFixed(z.pct, 1))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(AKDColors.textPrimary)
                        .frame(width: 50, alignment: .trailing)
                }
            }
        }
    }
}
