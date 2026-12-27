import Foundation
import AppKit
import CoreGraphics
import CoreText
import UniformTypeIdentifiers

/// Summary PDF report (modules/reporting/pdf/summary_pdf.py): 8 A4 pages.
enum AKDPDF {

    struct PageGeometry {
        let pageWidth: CGFloat = 595.28     // A4 width in points
        let pageHeight: CGFloat = 841.89    // A4 height in points
        let margin: CGFloat = 56.7          // 2 cm
        var contentWidth: CGFloat { pageWidth - margin * 2 }
    }

    // MARK: - Public API

    static func buildSummaryPDF(
        pipeline: AKDPipelineResult,
        summary: AKDSummaryData,
        settings: Settings,
        fileName: String
    ) -> Data {
        let geo = PageGeometry()
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: geo.pageWidth, height: geo.pageHeight)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &box, nil) else {
            return Data()
        }

        let processed = pipeline.processed
        let cp = settings.cp
        let wPrime = settings.wPrime
        let weight = settings.weight
        let vt1Arg = settings.extra["vt1_watts"] ?? 0
        let vt2Arg = settings.extra["vt2_watts"] ?? 0
        let threshold = summary.threshold
        let smo2Result = summary.smo2

        func beginPage() {
            ctx.beginPDFPage(nil)
            ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: geo.pageWidth, height: geo.pageHeight))
        }
        func endPage() {
            ctx.endPDFPage()
        }

        // Page 0: title
        beginPage()
        var top = geo.margin + 3 * 28.35
        drawText(ctx, "📊 Podsumowanie Treningu", x: geo.pageWidth / 2, topFromTop: top,
                 pageHeight: geo.pageHeight, size: 24, bold: true, color: hex("1f77b4"), centered: true)
        top += 24 + 1.5 * 28.35
        top = drawParagraph(ctx, "Plik: \(fileName)", x: geo.margin, topFromTop: top, pageHeight: geo.pageHeight, size: 12, bold: false, color: black)
        top += 0.5 * 28.35
        top = drawParagraph(ctx, "CP: \(AKDMath.formatFixed(cp, 0)) W | W': \(AKDMath.formatFixed(wPrime, 0)) J",
                            x: geo.margin, topFromTop: top, pageHeight: geo.pageHeight, size: 12, bold: false, color: black)
        top += 0.5 * 28.35
        _ = drawParagraph(ctx, "Waga: \(weight) kg", x: geo.margin, topFromTop: top, pageHeight: geo.pageHeight, size: 12, bold: false, color: black)
        endPage()

        // Page 1: training overview
        beginPage()
        var cursor = drawSectionTitle(ctx, "1️⃣ Przebieg Treningu", geo: geo)
        cursor += 14
        if let watts = processed.col("watts") {
            let x = processed.col("time") ?? (0..<processed.n).map { Double($0) }
            var series: [PDFChartSeries] = [PDFChartSeries(values: watts, color: hex("1f77b4"), lineWidth: 1.5, axis: .left)]
            if let hr = processed.col("heartrate") {
                series.append(PDFChartSeries(values: hr, color: hex("d62728"), lineWidth: 1.5, axis: .right))
            }
            drawChart(ctx, top: cursor, geo: geo, x: x, series: series, title: "Przebieg Treningu",
                      xLabel: "Czas (s)", leftLabel: "Moc (W)", rightLabel: "HR (bpm)", hasRight: processed.has("heartrate"))
            cursor += 16 * 28.35 + 14
        }
        let metrics = pipeline.metrics
        if let watts = processed.col("watts") {
            let maxPower = AKDMath.maxValid(watts)
            let hrVals = processed.col("heartrate")
            let maxHR = hrVals != nil ? AKDMath.maxValid(hrVals!) : Double.nan
            let rows: [[String]] = [
                ["Parametr", "Wartość"],
                ["Średnia moc", "\(AKDMath.formatFixed(metrics.avgWatts, 0)) W"],
                ["Maksymalna moc", "\(AKDMath.formatFixed(maxPower, 0)) W"],
                ["Średnie HR", "\(AKDMath.formatFixed(metrics.avgHR, 0)) bpm"],
                ["Maksymalne HR", "\(AKDMath.formatFixed(maxHR, 0)) bpm"],
                ["Średnie VE", "\(AKDMath.formatFixed(metrics.avgVent, 1)) L/min"],
                ["Średnie BR", "\(AKDMath.formatFixed(metrics.avgRR, 0)) /min"]
            ]
            drawTable(ctx, top: cursor, geo: geo, rows: rows, colWidths: [geo.contentWidth / 2, geo.contentWidth / 2],
                      headerColor: hex("1f77b4"), rowColors: [hex("f5f5dc")], fontSize: 10)
        }
        endPage()

        // Page 2: VE and BR
        beginPage()
        cursor = drawSectionTitle(ctx, "2️⃣ Wentylacja (VE) i Oddechy (BR)", geo: geo)
        cursor += 14
        let veStats = summary.veStats
        let brStats = summary.brStats
        if let ve = processed.col("tymeventilation"), let veStats = veStats {
            let x = processed.col("time") ?? (0..<processed.n).map { Double($0) }
            let veSmooth = AKDMath.rollingMean(ve, window: 10, minPeriods: 10, centered: true)
            var series: [PDFChartSeries] = [PDFChartSeries(values: veSmooth, color: hex("ffa15a"), lineWidth: 2, axis: .left)]
            if let br = processed.col("tymebreathrate") {
                let brSmooth = AKDMath.rollingMean(br, window: 10, minPeriods: 10, centered: true)
                series.append(PDFChartSeries(values: brSmooth, color: hex("00cc96"), lineWidth: 2, axis: .right))
            }
            drawChart(ctx, top: cursor, geo: geo, x: x, series: series, title: "Wentylacja (VE) i Oddechy (BR)",
                      xLabel: "Czas (s)", leftLabel: "VE (L/min)", rightLabel: "BR (/min)", hasRight: brStats != nil)
            cursor += 16 * 28.35 + 14
            cursor = drawParagraph(ctx, "🫁 Statystyki VE (Wentylacja):", x: geo.margin, topFromTop: cursor, pageHeight: geo.pageHeight, size: 12, bold: true, color: black)
            cursor += 4
            cursor = drawParagraph(ctx,
                "Min: \(AKDMath.formatFixed(veStats.min, 1)) L/min | Max: \(AKDMath.formatFixed(veStats.max, 1)) L/min | Śr: \(AKDMath.formatFixed(veStats.avg, 1)) L/min",
                x: geo.margin, topFromTop: cursor, pageHeight: geo.pageHeight, size: 12, bold: false, color: black)
            cursor += 8
            if let br = processed.col("tymebreathrate"), let brStats = brStats {
                _ = br // stats from summary
                cursor = drawParagraph(ctx, "🌬️ Statystyki BR (Oddechy):", x: geo.margin, topFromTop: cursor, pageHeight: geo.pageHeight, size: 12, bold: true, color: black)
                cursor += 4
                _ = drawParagraph(ctx,
                    "Min: \(AKDMath.formatFixed(brStats.min, 0)) /min | Max: \(AKDMath.formatFixed(brStats.max, 0)) /min | Śr: \(AKDMath.formatFixed(brStats.avg, 0)) /min",
                    x: geo.margin, topFromTop: cursor, pageHeight: geo.pageHeight, size: 12, bold: false, color: black)
            }
        }
        endPage()

        // Page 3: CP model
        beginPage()
        cursor = drawSectionTitle(ctx, "3️⃣ Model Matematyczny CP", geo: geo)
        cursor += 14
        var cpRows: [[String]] = [
            ["Parametr", "Wartość"],
            ["CP (Critical Power)", "\(AKDMath.formatFixed(cp, 0)) W"],
            ["W' (W Prime)", "\(AKDMath.formatFixed(wPrime, 0)) J"],
            ["W' (kJ)", "\(AKDMath.formatFixed(wPrime / 1000.0, 1)) kJ"]
        ]
        if let watts = processed.col("watts") {
            let maxPower = AKDMath.maxValid(watts)
            cpRows.append(["Maksymalna moc", "\(AKDMath.formatFixed(maxPower, 0)) W"])
            cpRows.append(["% CP", cp > 0 ? "\(AKDMath.formatFixed(maxPower / cp * 100.0, 1))%" : "N/A"])
        }
        drawTable(ctx, top: cursor, geo: geo, rows: cpRows, colWidths: [geo.contentWidth / 2, geo.contentWidth / 2],
                  headerColor: hex("9467bd"), rowColors: [hex("f5f5dc")], fontSize: 12)
        endPage()

        // Page 4: SmO2 vs THb
        beginPage()
        cursor = drawSectionTitle(ctx, "4️⃣ SmO2 vs THb w czasie", geo: geo)
        cursor += 14
        if let smo2 = processed.col("smo2"), let smo2Stats = summary.smo2Stats {
            let x = processed.col("time") ?? (0..<processed.n).map { Double($0) }
            let smo2Smooth = AKDMath.rollingMean(smo2, window: 5, minPeriods: 5, centered: true)
            var series: [PDFChartSeries] = [PDFChartSeries(values: smo2Smooth, color: hex("2ca02c"), lineWidth: 2, axis: .left)]
            if let thb = processed.col("thb") {
                let thbSmooth = AKDMath.rollingMean(thb, window: 5, minPeriods: 5, centered: true)
                series.append(PDFChartSeries(values: thbSmooth, color: hex("9467bd"), lineWidth: 2, axis: .right))
            }
            drawChart(ctx, top: cursor, geo: geo, x: x, series: series, title: "SmO2 vs THb w czasie",
                      xLabel: "Czas (s)", leftLabel: "SmO2 (%)", rightLabel: "THb (g/dL)", hasRight: summary.hasTHB)
            cursor += 16 * 28.35 + 14
            cursor = drawParagraph(ctx, "🩸 SmO2 Statystyki:", x: geo.margin, topFromTop: cursor, pageHeight: geo.pageHeight, size: 12, bold: true, color: black)
            cursor += 4
            cursor = drawParagraph(ctx,
                "Min: \(AKDMath.formatFixed(smo2Stats.min, 1))% | Max: \(AKDMath.formatFixed(smo2Stats.max, 1))% | Śr: \(AKDMath.formatFixed(smo2Stats.avg, 1))%",
                x: geo.margin, topFromTop: cursor, pageHeight: geo.pageHeight, size: 12, bold: false, color: black)
            cursor += 8
            if let thb = processed.col("thb"), !thb.isEmpty {
                let thbMin = AKDMath.minValid(thb)
                let thbMax = AKDMath.maxValid(thb)
                let thbMean = AKDMath.meanValid(thb)
                cursor = drawParagraph(ctx, "💉 THb Statystyki:", x: geo.margin, topFromTop: cursor, pageHeight: geo.pageHeight, size: 12, bold: true, color: black)
                cursor += 4
                _ = drawParagraph(ctx,
                    "Min: \(AKDMath.formatFixed(thbMin, 2)) g/dL | Max: \(AKDMath.formatFixed(thbMax, 2)) g/dL | Śr: \(AKDMath.formatFixed(thbMean, 2)) g/dL",
                    x: geo.margin, topFromTop: cursor, pageHeight: geo.pageHeight, size: 12, bold: false, color: black)
            }
        }
        endPage()

        // Page 5: VT1/VT2 thresholds
        beginPage()
        cursor = drawSectionTitle(ctx, "5️⃣ Progi Wentylacyjne (VT1/VT2)", geo: geo)
        cursor += 14
        let vt1HR = threshold.vt1HR ?? 0
        let vt1VE = threshold.vt1VE ?? 0
        let vt1BR = threshold.vt1BR ?? 0
        let vt1TV = vt1BR > 0 ? vt1VE / vt1BR * 1000.0 : 0
        let vt2HR = threshold.vt2HR ?? 0
        let vt2VE = threshold.vt2VE ?? 0
        let vt2BR = threshold.vt2BR ?? 0
        let vt2TV = vt2BR > 0 ? vt2VE / vt2BR * 1000.0 : 0
        let vtRows: [[String]] = [
            ["Próg", "Moc", "HR", "VE", "BR", "TV"],
            [
                "VT1 (Próg Tlenowy)",
                "\(AKDMath.formatFixed(vt1Arg, 0)) W",
                vt1HR != 0 ? "\(AKDMath.formatFixed(vt1HR, 0)) bpm" : "-",
                vt1VE != 0 ? "\(AKDMath.formatFixed(vt1VE, 1)) L/min" : "-",
                vt1BR != 0 ? "\(AKDMath.formatFixed(vt1BR, 0)) /min" : "-",
                vt1TV != 0 ? "\(AKDMath.formatFixed(vt1TV, 0)) mL" : "-"
            ],
            [
                "VT2 (Próg Beztlenowy)",
                "\(AKDMath.formatFixed(vt2Arg, 0)) W",
                vt2HR != 0 ? "\(AKDMath.formatFixed(vt2HR, 0)) bpm" : "-",
                vt2VE != 0 ? "\(AKDMath.formatFixed(vt2VE, 1)) L/min" : "-",
                vt2BR != 0 ? "\(AKDMath.formatFixed(vt2BR, 0)) /min" : "-",
                vt2TV != 0 ? "\(AKDMath.formatFixed(vt2TV, 0)) mL" : "-"
            ]
        ]
        let vtWidths: [CGFloat] = [4 * 28.35, 3 * 28.35, 3 * 28.35, 3 * 28.35, 3 * 28.35, 3 * 28.35]
        cursor = drawTable(ctx, top: cursor, geo: geo, rows: vtRows, colWidths: vtWidths,
                           headerColor: hex("ffa15a"), rowColors: [hex("ffe4cc"), hex("ffcccc")], fontSize: 10)
        if cp > 0 {
            cursor += 14
            _ = drawParagraph(ctx,
                "VT1: ~\(AKDMath.formatFixed(vt1Arg / cp * 100.0, 0))% CP | VT2: ~\(AKDMath.formatFixed(vt2Arg / cp * 100.0, 0))% CP",
                x: geo.margin, topFromTop: cursor, pageHeight: geo.pageHeight, size: 12, bold: false, color: black)
        }
        endPage()

        // Page 6: SmO2 LT1/LT2
        beginPage()
        cursor = drawSectionTitle(ctx, "6️⃣ Progi SmO2 (LT1/LT2)", geo: geo)
        cursor += 14
        let lt1W = (smo2Result?.t1Watts ?? 0) > 0 ? (smo2Result?.t1Watts ?? 0) : 0
        let lt2W = (smo2Result?.t2OnsetWatts ?? 0) > 0 ? (smo2Result?.t2OnsetWatts ?? 0) : 0
        let lt1HR = smo2Result?.t1HR ?? 0
        let lt1Smo2 = smo2Result?.t1Smo2 ?? 0
        let lt2HR = smo2Result?.t2OnsetHR ?? 0
        let lt2Smo2 = smo2Result?.t2OnsetSmo2 ?? 0
        let ltRows: [[String]] = [
            ["Próg", "Moc", "HR", "SmO2"],
            [
                "LT1 (SteadyState)",
                lt1W > 0 ? "\(AKDMath.formatFixed(lt1W, 0)) W" : "Nie wykryto",
                lt1HR != 0 ? "\(AKDMath.formatFixed(lt1HR, 0)) bpm" : "-",
                lt1Smo2 != 0 ? "\(AKDMath.formatFixed(lt1Smo2, 1))%" : "-"
            ],
            [
                "LT2 (RCP)",
                lt2W > 0 ? "\(AKDMath.formatFixed(lt2W, 0)) W" : "Nie wykryto",
                lt2HR != 0 ? "\(AKDMath.formatFixed(lt2HR, 0)) bpm" : "-",
                lt2Smo2 != 0 ? "\(AKDMath.formatFixed(lt2Smo2, 1))%" : "-"
            ]
        ]
        let ltWidths: [CGFloat] = [5 * 28.35, 5 * 28.35, 5 * 28.35, 5 * 28.35]
        cursor = drawTable(ctx, top: cursor, geo: geo, rows: ltRows, colWidths: ltWidths,
                           headerColor: hex("2ca02c"), rowColors: [hex("ccffcc"), hex("ffcccc")], fontSize: 11)
        if cp > 0 && lt1W > 0 {
            cursor += 14
            _ = drawParagraph(ctx, "LT1: ~\(AKDMath.formatFixed(lt1W / cp * 100.0, 0))% CP",
                              x: geo.margin, topFromTop: cursor, pageHeight: geo.pageHeight, size: 12, bold: false, color: black)
        }
        endPage()

        // Page 7: VO2max estimation
        beginPage()
        cursor = drawSectionTitle(ctx, "7️⃣ Estymacja VO2max", geo: geo)
        cursor += 14
        if let watts = processed.col("watts"), weight > 0 {
            let x = processed.col("time") ?? (0..<processed.n).map { Double($0) }
            let rolling = AKDMath.rollingMean(watts, window: 300, minPeriods: 1, centered: false)
            let mmp = AKDMath.maxValid(rolling)
            let mmpValid = mmp.isNaN ? 0 : mmp
            let vo2max = 16.61 + 8.87 * (mmpValid / weight)
            var maxIdx = -1
            var best = -Double.infinity
            for (i, v) in rolling.enumerated() where !v.isNaN {
                if v > best {
                    best = v
                    maxIdx = i
                }
            }
            let marker: (Double, Double)? = maxIdx >= 0 ? (x[maxIdx], best) : nil
            let series: [PDFChartSeries] = [
                PDFChartSeries(values: watts, color: hex("1f77b4"), lineWidth: 1.0, axis: .left, alpha: 0.5),
                PDFChartSeries(values: rolling, color: hex("ff7f0e"), lineWidth: 2.0, axis: .right)
            ]
            drawChart(ctx, top: cursor, geo: geo, x: x, series: series, title: "Moc i MMP5 dla estymacji VO2max",
                      xLabel: "Czas (s)", leftLabel: "Moc (W)", rightLabel: "Moc 5-min (W)", hasRight: true,
                      markerRight: marker)
            cursor += 16 * 28.35 + 14
            cursor = drawParagraph(ctx, "Estymowane VO2max: \(AKDMath.formatFixed(vo2max, 1)) ml/kg/min",
                                   x: geo.margin, topFromTop: cursor, pageHeight: geo.pageHeight, size: 12, bold: true, color: black)
            cursor += 8
            cursor = drawParagraph(ctx, "MMP5: \(AKDMath.formatFixed(mmpValid, 0)) W",
                                   x: geo.margin, topFromTop: cursor, pageHeight: geo.pageHeight, size: 12, bold: false, color: black)
            cursor += 8
            cursor = drawParagraph(ctx, "Waga: \(AKDMath.formatFixed(weight, 1)) kg",
                                   x: geo.margin, topFromTop: cursor, pageHeight: geo.pageHeight, size: 12, bold: false, color: black)
            cursor += 8
            _ = drawParagraph(ctx, "Wzór: VO2max = 16.61 + 8.87 × (MMP5 / Waga)",
                              x: geo.margin, topFromTop: cursor, pageHeight: geo.pageHeight, size: 12, bold: false, italic: true, color: black)
        }
        endPage()

        ctx.closePDF()
        return data as Data
    }

    // MARK: - Save panel

    static func save(data: Data, defaultName: String) -> Bool {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = defaultName
        panel.allowedContentTypes = defaultName.lowercased().hasSuffix(".pdf") ? [.pdf] : [.commaSeparatedText, .plainText]
        panel.canCreateDirectories = true
        let response = panel.runModal()
        guard response == .OK, let url = panel.url else { return false }
        do {
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    // MARK: - Drawing helpers

    private static func hex(_ value: String) -> CGColor {
        return AKDColorHex.cgColor(value)
    }
    private static let black = CGColor(red: 0, green: 0, blue: 0, alpha: 1)
    private static let white = CGColor(red: 1, green: 1, blue: 1, alpha: 1)
    private static let gridGray = CGColor(red: 0.85, green: 0.85, blue: 0.85, alpha: 1)

    private static func font(size: CGFloat, bold: Bool, italic: Bool = false) -> CTFont {
        let name: String
        if bold {
            name = "HelveticaNeue-Bold"
        } else if italic {
            name = "HelveticaNeue-Italic"
        } else {
            name = "HelveticaNeue"
        }
        return CTFontCreateWithName(name as CFString, size, nil)
    }

    private static func makeLine(_ text: String, size: CGFloat, bold: Bool, italic: Bool, color: CGColor) -> CTLine {
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font(size: size, bold: bold, italic: italic),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color
        ]
        let attr = NSAttributedString(string: text, attributes: attrs)
        return CTLineCreateWithAttributedString(attr)
    }

    /// Draws text with its top edge at `top` measured from the top of the page.
    private static func drawText(
        _ ctx: CGContext,
        _ text: String,
        x: CGFloat,
        topFromTop: CGFloat,
        pageHeight: CGFloat,
        size: CGFloat,
        bold: Bool,
        italic: Bool = false,
        color: CGColor,
        centered: Bool = false
    ) {
        let line = makeLine(text, size: size, bold: bold, italic: italic, color: color)
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
        var drawX = x
        if centered {
            drawX = x - width / 2.0
        }
        let baselineY = pageHeight - topFromTop - ascent
        ctx.textMatrix = .identity
        ctx.textPosition = CGPoint(x: drawX, y: baselineY)
        CTLineDraw(line, ctx)
    }

    /// Draws a paragraph and returns the new top position (from top) after the line.
    @discardableResult
    private static func drawParagraph(
        _ ctx: CGContext,
        _ text: String,
        x: CGFloat,
        topFromTop: CGFloat,
        pageHeight: CGFloat,
        size: CGFloat,
        bold: Bool,
        italic: Bool = false,
        color: CGColor
    ) -> CGFloat {
        drawText(ctx, text, x: x, topFromTop: topFromTop, pageHeight: pageHeight, size: size,
                 bold: bold, italic: italic, color: color)
        return topFromTop + size * 1.35
    }

    private static func drawSectionTitle(_ ctx: CGContext, _ text: String, geo: PageGeometry) -> CGFloat {
        let top = geo.margin
        drawText(ctx, text, x: geo.margin, topFromTop: top, pageHeight: geo.pageHeight,
                 size: 18, bold: true, color: hex("2ca02c"))
        return top + 34
    }

    private static func drawTable(
        _ ctx: CGContext,
        top: CGFloat,
        geo: PageGeometry,
        rows: [[String]],
        colWidths: [CGFloat],
        headerColor: CGColor,
        rowColors: [CGColor],
        fontSize: CGFloat
    ) -> CGFloat {
        let rowHeight: CGFloat = 22
        var y = top
        for (r, row) in rows.enumerated() {
            let fillColor: CGColor
            if r == 0 {
                fillColor = headerColor
            } else {
                let idx = min(r - 1, rowColors.count - 1)
                fillColor = rowColors[max(0, idx)]
            }
            let yPdf = geo.pageHeight - y - rowHeight
            ctx.setFillColor(fillColor)
            ctx.fill(CGRect(x: geo.margin, y: yPdf, width: colWidths.reduce(0, +), height: rowHeight))
            // Grid
            ctx.setStrokeColor(black)
            ctx.setLineWidth(0.8)
            ctx.stroke(CGRect(x: geo.margin, y: yPdf, width: colWidths.reduce(0, +), height: rowHeight))
            var x = geo.margin
            for (c, cell) in row.enumerated() where c < colWidths.count {
                let w = colWidths[c]
                ctx.stroke(CGRect(x: x, y: yPdf, width: w, height: rowHeight))
                let textColor = r == 0 ? white : black
                let isBold = r == 0
                let line = makeLine(cell, size: fontSize, bold: isBold, italic: false, color: textColor)
                var ascent: CGFloat = 0
                var descent: CGFloat = 0
                var leading: CGFloat = 0
                let textWidth = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
                let textX = x + max(2, (w - textWidth) / 2)
                let baseline = yPdf + (rowHeight - (ascent + descent)) / 2 + descent
                ctx.textMatrix = .identity
                ctx.textPosition = CGPoint(x: textX, y: baseline)
                CTLineDraw(line, ctx)
                x += w
            }
            y += rowHeight
        }
        return y
    }

    // MARK: - Charts

    struct PDFChartSeries {
        var values: [Double]
        var color: CGColor
        var lineWidth: CGFloat
        var axis: AKDChartAxisKind
        var alpha: CGFloat = 1.0
    }

    private static func drawChart(
        _ ctx: CGContext,
        top: CGFloat,
        geo: PageGeometry,
        x: [Double],
        series: [PDFChartSeries],
        title: String,
        xLabel: String,
        leftLabel: String,
        rightLabel: String,
        hasRight: Bool,
        markerRight: (Double, Double)? = nil
    ) {
        let chartWidth = geo.contentWidth
        let titleHeight: CGFloat = 18
        let plotLeft = geo.margin + 46
        let plotRight = geo.margin + chartWidth - (hasRight ? 46 : 8)
        let plotTop = top + titleHeight + 6
        let plotHeight: CGFloat = 16 * 28.35 - titleHeight - 36
        let plotBottom = plotTop + plotHeight

        // Title
        drawText(ctx, title, x: geo.margin + chartWidth / 2, topFromTop: top, pageHeight: geo.pageHeight,
                 size: 10, bold: false, color: black, centered: true)

        let plotRectTopDown = CGRect(x: plotLeft, y: plotTop, width: max(10, plotRight - plotLeft), height: plotHeight)
        let plotRectPDF = CGRect(x: plotRectTopDown.minX, y: geo.pageHeight - plotRectTopDown.maxY,
                                 width: plotRectTopDown.width, height: plotRectTopDown.height)

        // Plot white background + border
        ctx.setFillColor(white)
        ctx.fill(plotRectPDF)
        ctx.setStrokeColor(black)
        ctx.setLineWidth(0.6)
        ctx.stroke(plotRectPDF)

        // Ranges
        let xVals = x.filter { $0.isFinite }
        guard let xMin = xVals.min(), let xMax = xVals.max(), xMax > xMin else { return }
        func range(_ axis: AKDChartAxisKind) -> (Double, Double)? {
            var lo = Double.infinity
            var hi = -Double.infinity
            var any = false
            for s in series where s.axis == axis {
                for v in s.values where v.isFinite {
                    if v < lo { lo = v }
                    if v > hi { hi = v }
                    any = true
                }
            }
            if !any { return nil }
            if hi == lo { hi = lo + 1.0 }
            let pad = (hi - lo) * 0.05
            return (lo - pad, hi + pad)
        }
        let leftRange = range(.left) ?? (0, 1)
        let rightRange = range(.right) ?? (0, 1)

        func mapX(_ xv: Double) -> CGFloat {
            return plotRectPDF.minX + CGFloat((xv - xMin) / (xMax - xMin)) * plotRectPDF.width
        }
        func mapY(_ yv: Double, _ r: (Double, Double)) -> CGFloat {
            let t = (yv - r.0) / (r.1 - r.0)
            return plotRectPDF.minY + CGFloat(t) * plotRectPDF.height
        }

        // Grid + y labels
        ctx.setStrokeColor(gridGray)
        ctx.setLineWidth(0.5)
        let ticks = 4
        for i in 0...ticks {
            let frac = CGFloat(i) / CGFloat(ticks)
            let y = plotRectPDF.minY + frac * plotRectPDF.height
            ctx.move(to: CGPoint(x: plotRectPDF.minX, y: y))
            ctx.addLine(to: CGPoint(x: plotRectPDF.maxX, y: y))
            ctx.strokePath()
            let lv = leftRange.0 + Double(frac) * (leftRange.1 - leftRange.0)
            drawText(ctx, String(format: "%.0f", lv), x: plotLeft - 4, topFromTop: geo.pageHeight - y - 5,
                     pageHeight: geo.pageHeight, size: 7, bold: false, color: black, centered: false)
            if hasRight {
                let rv = rightRange.0 + Double(frac) * (rightRange.1 - rightRange.0)
                drawText(ctx, String(format: "%.0f", rv), x: plotRight + 4, topFromTop: geo.pageHeight - y - 5,
                         pageHeight: geo.pageHeight, size: 7, bold: false, color: black, centered: false)
            }
        }
        // x ticks
        for i in 0...ticks {
            let frac = CGFloat(i) / CGFloat(ticks)
            let xv = xMin + Double(frac) * (xMax - xMin)
            let px = mapX(xv)
            ctx.setStrokeColor(gridGray)
            ctx.move(to: CGPoint(x: px, y: plotRectPDF.minY))
            ctx.addLine(to: CGPoint(x: px, y: plotRectPDF.maxY))
            ctx.strokePath()
            drawText(ctx, String(format: "%.0f", xv), x: px, topFromTop: plotBottom + 4,
                     pageHeight: geo.pageHeight, size: 7, bold: false, color: black, centered: true)
        }

        // Series lines
        for s in series {
            let r: (Double, Double)
            switch s.axis {
            case .left: r = leftRange
            case .right: r = rightRange
            case .own:
                var lo = Double.infinity
                var hi = -Double.infinity
                for v in s.values where v.isFinite {
                    if v < lo { lo = v }
                    if v > hi { hi = v }
                }
                if !lo.isFinite || !hi.isFinite { continue }
                if hi == lo { hi = lo + 1.0 }
                r = (lo, hi)
            }
            ctx.saveGState()
            ctx.setStrokeColor(s.color.copy(alpha: s.alpha) ?? s.color)
            ctx.setLineWidth(s.lineWidth)
            let n = min(x.count, s.values.count)
            var started = false
            ctx.beginPath()
            for i in 0..<n {
                let xv = x[i]
                let yv = s.values[i]
                if !xv.isFinite || !yv.isFinite {
                    started = false
                    continue
                }
                let px = mapX(xv)
                let py = mapY(yv, r)
                if started {
                    ctx.addLine(to: CGPoint(x: px, y: py))
                } else {
                    ctx.move(to: CGPoint(x: px, y: py))
                    started = true
                }
            }
            ctx.strokePath()
            ctx.restoreGState()
        }

        // Marker on right axis
        if let marker = markerRight, marker.0.isFinite, marker.1.isFinite {
            let px = mapX(marker.0)
            let py = mapY(marker.1, rightRange)
            ctx.setFillColor(hex("d62728"))
            ctx.fillEllipse(in: CGRect(x: px - 3, y: py - 3, width: 6, height: 6))
        }

        // Axis labels
        drawText(ctx, xLabel, x: plotRectPDF.midX, topFromTop: plotBottom + 15, pageHeight: geo.pageHeight,
                 size: 8, bold: false, color: black, centered: true)
        drawText(ctx, leftLabel, x: plotLeft - 8, topFromTop: plotTop - 12, pageHeight: geo.pageHeight,
                 size: 8, bold: false, color: black, centered: true)
        if hasRight {
            drawText(ctx, rightLabel, x: plotRight + 8, topFromTop: plotTop - 12, pageHeight: geo.pageHeight,
                     size: 8, bold: false, color: black, centered: true)
        }
    }
}

// MARK: - Color helpers

enum AKDColorHex {
    static func components(_ hex: String) -> (r: CGFloat, g: CGFloat, b: CGFloat) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        if s.count != 6 {
            return (1, 1, 1)
        }
        var value: UInt64 = 0
        Scanner(string: s).scanHexInt64(&value)
        let r = CGFloat((value >> 16) & 0xFF) / 255.0
        let g = CGFloat((value >> 8) & 0xFF) / 255.0
        let b = CGFloat(value & 0xFF) / 255.0
        return (r, g, b)
    }

    static func cgColor(_ hex: String, alpha: CGFloat = 1.0) -> CGColor {
        let c = components(hex)
        return CGColor(red: c.r, green: c.g, blue: c.b, alpha: alpha)
    }
}
