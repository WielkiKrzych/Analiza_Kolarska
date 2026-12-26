import Foundation

// MARK: - Chart specification (shared by SwiftUI charts and the PDF renderer)

enum AKDLineStyle {
    case solid
    case dashed
    case dotted
}

enum AKDChartAxisKind {
    case left
    case right
    case own
}

struct AKDChartSeries: Identifiable {
    let id = UUID()
    var name: String
    var values: [Double]
    var colorHex: String
    var style: AKDLineStyle = .solid
    var fill: Bool = false
    var axis: AKDChartAxisKind = .left
}

struct AKDChartHLine {
    var value: Double
    var label: String
    var colorHex: String
    var style: AKDLineStyle = .dotted
}

struct AKDChartSpec {
    var x: [Double]
    var series: [AKDChartSeries]
    var title: String
    var xLabel: String = "Czas [min]"
    var leftAxisTitle: String = ""
    var rightAxisTitle: String? = nil
    var hLines: [AKDChartHLine] = []
    var fixedLeftRange: ClosedRange<Double>? = nil
}

struct AKDZoneShare: Identifiable {
    let id = UUID()
    var label: String
    var pct: Double
    var colorHex: String
}

struct AKDHRBin: Identifiable {
    let id = UUID()
    var bpm: Int
    var seconds: Int
}

struct AKDMMPItem: Identifiable {
    let id = UUID()
    var label: String
    var watts: Double?
    var wPerKg: Double?
}

struct AKDReportData {
    var avgWatts: Double = 0.0
    var avgHR: Double = 0.0
    var avgSmo2: Double = 0.0
    var avgCadence: Double = 0.0
    var vo2maxEstimate: Double = 0.0
    var powerHR: Double = 0.0
    var efFactor: Double = 0.0
    var workAboveCP: Double = 0.0
    var avgVent: Double = 0.0
    var decoupling: Double = 0.0
    var driftZ2: Double = 0.0
    var maxHSI: Double? = nil
    var avgRR: Double = 0.0
    var hasWatts: Bool = false
    var hasHeartrate: Bool = false
    var hasSmo2: Bool = false
    var hasVE: Bool = false
    var zones: [AKDZoneShare] = []
    var hrHistogram: [AKDHRBin] = []
    var mmp: [AKDMMPItem] = []
    var zoneZ2: (Int, Int) = (0, 0)
    var zoneZ3: (Int, Int) = (0, 0)
    var zoneZ4: (Int, Int) = (0, 0)
    var mainChart: AKDChartSpec? = nil
    var driftChart: AKDChartSpec? = nil
    var smo2Chart: AKDChartSpec? = nil
    var hrChart: AKDChartSpec? = nil
    var veChart: AKDChartSpec? = nil
}

enum AKDReportBuilder {
    static let zoneLabels = ["Z1", "Z2", "Z3", "Z4", "Z5", "Z6"]
    static let zoneColors = ["#808080", "#32CD32", "#FFD700", "#FF8C00", "#FF4500", "#8B0000"]
    static let mmpWindows: [(String, Int)] = [("5s", 5), ("1m", 60), ("5m", 300), ("20m", 1200), ("60m", 3600)]

    static func zoneDistribution(watts: [Double], cp: Double) -> [AKDZoneShare] {
        let edges: [Double] = [0.0, 0.55 * cp, 0.75 * cp, 0.90 * cp, 1.05 * cp, 1.20 * cp]
        var counts = [Int](repeating: 0, count: 6)
        var total = 0
        for w in watts where w.isFinite && w >= 0 {
            var zone = 5
            if w < edges[1] { zone = 0 }
            else if w < edges[2] { zone = 1 }
            else if w < edges[3] { zone = 2 }
            else if w < edges[4] { zone = 3 }
            else if w < edges[5] { zone = 4 }
            counts[zone] += 1
            total += 1
        }
        return (0..<6).map { i in
            let pct = total > 0 ? AKDMath.pyRound(Double(counts[i]) / Double(total) * 100.0, 1) : 0.0
            return AKDZoneShare(label: zoneLabels[i], pct: pct, colorHex: zoneColors[i])
        }
    }

    static func hrHistogram(heartrate: [Double]) -> [AKDHRBin] {
        let valid = heartrate.filter { !$0.isNaN }
        if valid.isEmpty { return [] }
        let rounded = valid.map { Int($0.rounded(.toNearestOrEven)) }
        guard let minV = rounded.min(), let maxV = rounded.max() else { return [] }
        var counts = [Int](repeating: 0, count: maxV - minV + 1)
        for v in rounded {
            let idx = v - minV
            if idx >= 0 && idx < counts.count { counts[idx] += 1 }
        }
        var bins: [AKDHRBin] = []
        for (i, c) in counts.enumerated() where c > 0 {
            bins.append(AKDHRBin(bpm: minV + i, seconds: c))
        }
        return bins
    }

    static func build(pipeline: AKDPipelineResult, settings: Settings) -> AKDReportData {
        var data = AKDReportData()
        let processed = pipeline.processed
        let resampled = pipeline.resampled
        let metrics = pipeline.metrics
        let cp = settings.cp
        let weight = settings.weight

        data.avgWatts = metrics.avgWatts
        data.avgHR = metrics.avgHR
        data.avgSmo2 = AKDCalculations.meanOrZero(processed.col("smo2"))
        data.avgCadence = metrics.avgCadence
        data.powerHR = metrics.powerHR
        data.efFactor = metrics.efFactor
        data.workAboveCP = metrics.workAboveCPKj
        data.avgVent = metrics.avgVent
        data.decoupling = pipeline.decoupling
        data.driftZ2 = pipeline.driftZ2
        data.maxHSI = pipeline.heatStrain?.peakHSI
        data.avgRR = metrics.avgRR
        data.hasWatts = processed.has("watts")
        data.hasHeartrate = processed.has("heartrate")
        data.hasSmo2 = processed.has("smo2")
        data.hasVE = processed.has("tymeventilation")

        if let watts = processed.col("watts") {
            let mmp5 = AKDMath.maxRollingMean(watts, window: 300, minPeriods: 300)
            data.vo2maxEstimate = AKDCalculations.vo2maxSitko(mmp5min: mmp5, weight: weight)
            data.zones = zoneDistribution(watts: watts, cp: cp)
            data.mmp = mmpWindows.map { (label, window) in
                var value: Double? = nil
                if watts.count >= window {
                    value = AKDMath.maxRollingMean(watts, window: window, minPeriods: window)
                }
                let wkg: Double? = value.map { weight > 0 ? $0 / weight : 0.0 }
                return AKDMMPItem(label: label, watts: value, wPerKg: wkg)
            }
        }
        if let hr = processed.col("heartrate") {
            data.hrHistogram = hrHistogram(heartrate: hr)
        }
        data.zoneZ2 = (AKDMath.pyInt(0.56 * cp), AKDMath.pyInt(0.75 * cp))
        data.zoneZ3 = (AKDMath.pyInt(0.76 * cp), AKDMath.pyInt(0.90 * cp))
        data.zoneZ4 = (AKDMath.pyInt(0.91 * cp), AKDMath.pyInt(1.05 * cp))

        // Main training timeline (df_plot columns).
        let mainX = processed.col("time_min") ?? []
        var mainSeries: [AKDChartSeries] = []
        if let w = processed.col("watts_smooth") {
            mainSeries.append(AKDChartSeries(name: "Moc", values: w, colorHex: "#00cc96", style: .solid, fill: true, axis: .left))
        }
        if let h = processed.col("heartrate_smooth") {
            mainSeries.append(AKDChartSeries(name: "HR", values: h, colorHex: "#ef553b", style: .solid, fill: false, axis: .right))
        }
        if let s = processed.col("smo2_smooth") {
            mainSeries.append(AKDChartSeries(name: "SmO2", values: s, colorHex: "#ab63fa", style: .dotted, fill: false, axis: .own))
        }
        if let ve = processed.col("tymeventilation_smooth") {
            mainSeries.append(AKDChartSeries(name: "VE", values: ve, colorHex: "#ffa15a", style: .dashed, fill: false, axis: .own))
        }
        if !mainX.isEmpty && !mainSeries.isEmpty {
            data.mainChart = AKDChartSpec(
                x: mainX, series: mainSeries,
                title: "Przebieg Treningu",
                leftAxisTitle: "Moc [W]", rightAxisTitle: "HR"
            )
        }

        // Drift chart (resampled).
        if processed.has("watts_smooth") {
            let driftX = resampled.col("time_min") ?? []
            var series: [AKDChartSeries] = []
            if let w = resampled.col("watts_smooth") {
                series.append(AKDChartSeries(name: "Moc", values: w, colorHex: "#00cc96", style: .solid, fill: false, axis: .left))
            }
            if processed.has("heartrate_smooth"), let h = resampled.col("heartrate_smooth") {
                series.append(AKDChartSeries(name: "HR", values: h, colorHex: "#ef553b", style: .solid, fill: false, axis: .right))
            }
            if processed.has("smo2_smooth"), let s = resampled.col("smo2_smooth") {
                series.append(AKDChartSeries(name: "SmO2", values: s, colorHex: "#ab63fa", style: .dotted, fill: false, axis: .own))
            }
            if !driftX.isEmpty && !series.isEmpty {
                data.driftChart = AKDChartSpec(
                    x: driftX, series: series,
                    title: "Dryf Mocy, Tętna i SmO2 w Czasie",
                    leftAxisTitle: "Moc [W]", rightAxisTitle: "HR [bpm]"
                )
            }
        }

        // SmO2 + trend.
        let smo2ColName: String? = processed.has("smo2_smooth_ultra")
            ? "smo2_smooth_ultra"
            : (processed.has("smo2_smooth") ? "smo2_smooth" : nil)
        if let colName = smo2ColName, let y = resampled.col(colName) {
            let x = resampled.col("time_min") ?? []
            var series = [AKDChartSeries(name: "SmO2", values: y, colorHex: "#ab63fa", style: .solid, fill: false, axis: .left)]
            if let trend = AKDCalculations.trendLine(x: x, y: y) {
                series.append(AKDChartSeries(name: "Trend", values: trend, colorHex: "#ffffff", style: .dashed, fill: false, axis: .left))
            }
            data.smo2Chart = AKDChartSpec(
                x: x, series: series,
                title: "Lokalna Oksydacja (SmO2)",
                leftAxisTitle: "SmO2 [%]", rightAxisTitle: nil,
                fixedLeftRange: 0...100
            )
        }

        // HR chart.
        if let hrS = resampled.col("heartrate_smooth") {
            let x = resampled.col("time_min") ?? []
            data.hrChart = AKDChartSpec(
                x: x,
                series: [AKDChartSeries(name: "HR", values: hrS, colorHex: "#ef553b", style: .solid, fill: true, axis: .left)],
                title: "Odpowiedź Sercowa (HR)",
                leftAxisTitle: "HR [bpm]", rightAxisTitle: nil
            )
        }

        // VE & RR chart.
        let veX = resampled.col("time_min") ?? []
        var veSeries: [AKDChartSeries] = []
        if processed.has("tymeventilation_smooth"), let ve = resampled.col("tymeventilation_smooth") {
            veSeries.append(AKDChartSeries(name: "VE", values: ve, colorHex: "#ffa15a", style: .solid, fill: false, axis: .left))
            if let trend = AKDCalculations.trendLine(x: veX, y: ve) {
                veSeries.append(AKDChartSeries(name: "Trend VE", values: trend, colorHex: "#ffa15a", style: .dashed, fill: false, axis: .left))
            }
        }
        if let rr = resampled.col("tymebreathrate_smooth") {
            veSeries.append(AKDChartSeries(name: "RR", values: rr, colorHex: "#19d3f3", style: .dotted, fill: false, axis: .right))
        }
        let vt1Vent = settings.extra["vt1_vent"] ?? 0
        let vt2Vent = settings.extra["vt2_vent"] ?? 0
        if !veX.isEmpty {
            data.veChart = AKDChartSpec(
                x: veX, series: veSeries,
                title: "Mechanika Oddechu (Wydajność vs Częstość)",
                leftAxisTitle: "Wentylacja [L/min]", rightAxisTitle: "Kadencja Oddechu [RR]",
                hLines: [
                    AKDChartHLine(value: vt1Vent, label: "VT1", colorHex: "#00cc96"),
                    AKDChartHLine(value: vt2Vent, label: "VT2", colorHex: "#ef553b")
                ]
            )
        }
        return data
    }
}

// MARK: - Summary data (modules/ui/summary.py)

struct AKDTDIData {
    var tdi: Double
    var delta: Double
    var classification: String
    var colorHex: String
    var interpretation: String
    var recommendation: String
    var vt1: Double
    var lt1: Double
}

enum AKDTDIState {
    case missingVT1
    case missingLT1
    case computed(AKDTDIData)
}

struct AKDVO2Uncertainty {
    var vo2max: Double
    var ci95Total: Double
    var lower: Double
    var upper: Double
    var confidencePct: Double
    var confColorHex: String
    var confLabel: String
    var mmp5: Double
    var powerSD: Double
    var powerCV: Double
    var hasHR: Bool
    var hrMean: Double
    var hrSD: Double
    var hrCV: Double
    var sePower: Double
    var seVO2: Double
    var ci95VO2: Double
    var hrPenalty: Double
}

enum AKDVO2State {
    case missingPower
    case invalidWeight
    case tooShort
    case computed(AKDVO2Uncertainty)
}

struct AKDStatTriple {
    var avg: Double
    var min: Double
    var max: Double
}

struct AKDSummaryData {
    var threshold: AKDStepTestResult
    var smo2: AKDSmo2ThresholdResult?
    var effVT1: Double = 0.0
    var effVT2: Double = 0.0
    var effLT1: Double = 0.0
    var effLT2: Double = 0.0

    var durationMin: Double = 0.0
    var avgPower: Double = 0.0
    var npPower: Double = 0.0
    var workKj: Double = 0.0
    var hrStats: AKDStatTriple? = nil
    var smo2Stats: AKDStatTriple? = nil
    var veStats: AKDStatTriple? = nil
    var brStats: AKDStatTriple? = nil
    var estVO2Max: Double = 0.0
    var estVLamax: Double? = nil
    var estCP: Double = 0.0
    var estWPrime: Double = 0.0

    var hasVE: Bool = false
    var hasSmo2: Bool = false
    var hasTHB: Bool = false
    var timelineChart: AKDChartSpec? = nil
    var veChart: AKDChartSpec? = nil
    var smo2Chart: AKDChartSpec? = nil
    var tdi: AKDTDIState = .missingVT1
    var vo2: AKDVO2State = .missingPower
}

enum AKDSummaryBuilder {

    static func statTriple(_ values: [Double]?) -> AKDStatTriple? {
        guard let v = values, !v.isEmpty else { return nil }
        let avg = AKDMath.meanValid(v)
        let mn = AKDMath.minValid(v)
        let mx = AKDMath.maxValid(v)
        if avg.isNaN { return nil }
        return AKDStatTriple(avg: avg, min: mn.isNaN ? 0 : mn, max: mx.isNaN ? 0 : mx)
    }

    static func summaryNP(_ watts: [Double]) -> Double {
        if watts.isEmpty { return 0.0 }
        if watts.count < 30 {
            return AKDMath.meanValid(watts)
        }
        let rolling = AKDMath.rollingMean(watts, window: 30, minPeriods: 1, centered: false)
        let pow4 = rolling.map { $0.isNaN ? Double.nan : pow($0, 4.0) }
        let meanPow4 = AKDMath.meanValid(pow4)
        if meanPow4.isNaN { return Double.nan }
        return pow(meanPow4, 0.25)
    }

    static func estimateCPWPrime(_ df: AKDProcessed) -> (cp: Double, wPrime: Double) {
        guard let watts = df.col("watts"), df.n >= 1200 else { return (0, 0) }
        let durations = [180, 300, 600, 900, 1200].filter { $0 < df.n }
        if durations.count < 3 { return (0, 0) }
        var workValues: [Double] = []
        for d in durations {
            guard let p = AKDMath.maxRollingMean(watts, window: d, minPeriods: d) else {
                return (0, 0)
            }
            workValues.append(p * Double(d))
        }
        let xs = durations.map { Double($0) }
        guard let reg = AKDMath.linregress(xs, workValues) else { return (0, 0) }
        return (reg.slope, reg.intercept)
    }

    static func tdiState(vt1Watts: Double, lt1Watts: Double) -> AKDTDIState {
        if vt1Watts <= 0 { return .missingVT1 }
        if lt1Watts <= 0 { return .missingLT1 }
        let tdi = abs(vt1Watts - lt1Watts) / vt1Watts * 100.0
        let delta = lt1Watts - vt1Watts
        let classification: String
        let color: String
        let interpretation: String
        let recommendation: String
        if tdi < 5 {
            classification = "ZGODNY"
            color = "#00cc96"
            interpretation = "System tlenowy i obwodowy są zsynchronizowane. Optymalna koordynacja między wentylacją a perfuzją mięśniową."
            recommendation = "✅ Trening: Możesz trenować w pełnym zakresie intensywności. System transportu tlenu działa harmonijnie."
        } else if tdi <= 10 {
            classification = "HETEROGENICZNY"
            color = "#ffa15a"
            interpretation = "Wykryto niewielką rozbieżność między progiem wentylacyjnym a progiem SmO2. Może wskazywać na różne tempo adaptacji systemów centralnego i obwodowego."
            if delta > 0 {
                recommendation = "⚡ Trening: Skup się na treningach tempo (Sweet Spot) aby wyrównać adaptację obwodową. SmO2 wskazuje wyższy próg niż VE — mięśnie adaptują się szybciej niż układ oddechowy."
            } else {
                recommendation = "🫁 Trening: Zwiększ udział treningów Z2 i długich wyjazdów. VE wskazuje wyższy próg niż SmO2 — układ oddechowy wyprzedza adaptację mięśniową."
            }
        } else {
            classification = "KONFLIKT"
            color = "#ef553b"
            interpretation = "Znacząca rozbieżność między systemem centralnym (wentylacja) a obwodowym (perfuzja mięśniowa). Możliwe przyczyny: okluzja naczyniowa, zaburzenia mikrokrążenia, lub błąd pomiaru sensora NIRS."
            if delta > 0 {
                recommendation = "🔴 Uwaga: SmO2 znacząco wyżej niż VE. Sprawdź: (1) pozycję sensora NIRS, (2) grubość tkanki tłuszczowej, (3) okluzję podczas pedałowania. Rozważ konsultację z fizjologiem."
            } else {
                recommendation = "🔴 Uwaga: VE znacząco wyżej niż SmO2. Sprawdź: (1) kalibrację sensora wentylacyjnego, (2) możliwą hiperperfuzję centralną, (3) ograniczenia mikrokrążenia obwodowego."
            }
        }
        return .computed(AKDTDIData(
            tdi: tdi, delta: delta, classification: classification, colorHex: color,
            interpretation: interpretation, recommendation: recommendation,
            vt1: vt1Watts, lt1: lt1Watts
        ))
    }

    static func vo2State(df: AKDProcessed, weight: Double) -> AKDVO2State {
        guard let watts = df.col("watts") else { return .missingPower }
        if weight <= 0 { return .invalidWeight }
        if watts.count < 300 { return .tooShort }
        let rolled = AKDMath.rollingMean(watts, window: 300, minPeriods: 300, centered: false)
        var bestIdx = -1
        var bestVal = -Double.infinity
        for (i, v) in rolled.enumerated() where !v.isNaN {
            if v > bestVal {
                bestVal = v
                bestIdx = i
            }
        }
        if bestIdx < 0 { return .tooShort }
        let mmp5 = bestVal
        let start = max(0, bestIdx - 299)
        let best5 = Array(watts[start...bestIdx])
        let powerMean = mmp5
        let powerSD = AKDMath.stdValid(best5, ddof: 1)
        let powerCV = powerMean > 0 ? powerSD / powerMean * 100.0 : 0.0
        let nBest = best5.count
        let vo2max = 16.61 + 8.87 * (powerMean / weight)
        let sePower = powerSD / Double(nBest).squareRoot()
        let seVO2 = 8.87 * sePower / weight
        let ci95VO2 = 1.96 * seVO2

        var hrPenalty = 0.0
        var hrMean = 0.0
        var hrSD = 0.0
        var hrCV = 0.0
        var hasHR = false
        if let hrColName = ["hr", "heartrate", "heart_rate", "bpm"].first(where: { df.has($0) }),
           let hr = df.col(hrColName), hr.count >= bestIdx + 1 {
            hasHR = true
            let hrSlice = Array(hr[start...bestIdx])
            hrMean = AKDMath.meanValid(hrSlice)
            hrSD = AKDMath.stdValid(hrSlice, ddof: 1)
            hrCV = hrMean > 0 ? hrSD / hrMean * 100.0 : 0.0
            if hrCV > 5 { hrPenalty = ci95VO2 * 0.2 }
        }
        let ci95Total = ci95VO2 + hrPenalty
        let confidenceWeight = vo2max > 0 ? 1.0 / (1.0 + ci95Total / vo2max) : 0.0
        let confidencePct = confidenceWeight * 100.0
        let confColor: String
        let confLabel: String
        if confidencePct >= 80 {
            confColor = "#00cc96"
            confLabel = "WYSOKA"
        } else if confidencePct >= 60 {
            confColor = "#ffa15a"
            confLabel = "UMIARKOWANA"
        } else {
            confColor = "#ef553b"
            confLabel = "NISKA"
        }
        return .computed(AKDVO2Uncertainty(
            vo2max: vo2max, ci95Total: ci95Total,
            lower: vo2max - ci95Total, upper: vo2max + ci95Total,
            confidencePct: confidencePct, confColorHex: confColor, confLabel: confLabel,
            mmp5: mmp5, powerSD: powerSD, powerCV: powerCV,
            hasHR: hasHR, hrMean: hrMean, hrSD: hrSD, hrCV: hrCV,
            sePower: sePower, seVO2: seVO2, ci95VO2: ci95VO2, hrPenalty: hrPenalty
        ))
    }

    static func build(pipeline: AKDPipelineResult, settings: Settings) -> AKDSummaryData {
        let processed = pipeline.processed
        let resampled = pipeline.resampled
        let metrics = pipeline.metrics
        let cp = settings.cp
        let weight = settings.weight
        var data = AKDSummaryData(threshold: AKDStepTestResult(), smo2: nil)

        let (threshold, smo2) = AKDVentilatory.detectSessionThresholds(processed, cpInput: cp)
        data.threshold = threshold
        data.smo2 = smo2

        let vt1Param = settings.extra["vt1_watts"] ?? 0
        let vt2Param = settings.extra["vt2_watts"] ?? 0
        let tv1 = threshold.vt1Watts ?? 0
        let tv2 = threshold.vt2Watts ?? 0
        data.effVT1 = vt1Param > 0 ? vt1Param : (tv1 != 0 ? tv1 : 0)
        data.effVT2 = vt2Param > 0 ? vt2Param : (tv2 != 0 ? tv2 : 0)
        let s1 = smo2?.t1Watts ?? 0
        let s2 = smo2?.t2OnsetWatts ?? 0
        data.effLT1 = s1 != 0 ? s1 : 0
        data.effLT2 = s2 != 0 ? s2 : 0

        // Metrics panel
        data.durationMin = Double(processed.n) / 60.0
        if let watts = processed.col("watts") {
            data.avgPower = AKDMath.meanValid(watts)
            data.npPower = summaryNP(watts)
            data.workKj = AKDMath.sumValid(watts) / 1000.0
        }
        if let hr = processed.col("heartrate") {
            data.hrStats = statTriple(hr)
        }
        if data.hrStats == nil, let hrLegacy = processed.col("hr") {
            data.hrStats = statTriple(hrLegacy)
        }
        data.smo2Stats = statTriple(processed.col("smo2"))
        data.veStats = statTriple(processed.col("tymeventilation"))
        data.brStats = statTriple(processed.col("tymebreathrate"))
        data.estVO2Max = metrics.vo2MaxEst
        data.estVLamax = metrics.vlamaxEst
        let est = estimateCPWPrime(processed)
        data.estCP = est.cp
        data.estWPrime = est.wPrime

        data.hasVE = processed.has("tymeventilation")
        data.hasSmo2 = processed.has("smo2")
        data.hasTHB = processed.has("thb")

        // 1. Timeline chart
        var timelineX: [Double]? = processed.col("time_min")
        if timelineX == nil, let t = processed.col("time") {
            timelineX = t.map { $0 / 60.0 }
        }
        if let x = timelineX {
            var series: [AKDChartSeries] = []
            if let w = processed.col("watts_smooth") {
                series.append(AKDChartSeries(name: "Moc", values: w, colorHex: "#00cc96", fill: true, axis: .left))
            } else if let w = processed.col("watts") {
                series.append(AKDChartSeries(
                    name: "Moc",
                    values: AKDMath.rollingMean(w, window: 5, minPeriods: 5, centered: true),
                    colorHex: "#00cc96", fill: true, axis: .left
                ))
            }
            if let h = processed.col("heartrate_smooth") {
                series.append(AKDChartSeries(name: "HR", values: h, colorHex: "#ef553b", axis: .right))
            } else if let h = processed.col("heartrate") {
                series.append(AKDChartSeries(name: "HR", values: h, colorHex: "#ef553b", axis: .right))
            }
            if let s = processed.col("smo2_smooth") {
                series.append(AKDChartSeries(name: "SmO2", values: s, colorHex: "#ab63fa", style: .dotted, axis: .own))
            } else if let s = processed.col("smo2") {
                series.append(AKDChartSeries(
                    name: "SmO2",
                    values: AKDMath.rollingMean(s, window: 5, minPeriods: 5, centered: true),
                    colorHex: "#ab63fa", style: .dotted, axis: .own
                ))
            }
            if let ve = processed.col("tymeventilation_smooth") {
                series.append(AKDChartSeries(name: "VE", values: ve, colorHex: "#ffa15a", style: .dashed, axis: .own))
            } else if let ve = processed.col("tymeventilation") {
                series.append(AKDChartSeries(
                    name: "VE",
                    values: AKDMath.rollingMean(ve, window: 10, minPeriods: 10, centered: true),
                    colorHex: "#ffa15a", style: .dashed, axis: .own
                ))
            }
            if !series.isEmpty {
                data.timelineChart = AKDChartSpec(
                    x: x, series: series,
                    title: "Przebieg Treningu (Moc, HR, SmO2, VE)",
                    leftAxisTitle: "Moc [W]", rightAxisTitle: "HR [bpm]"
                )
            }
        }

        // 2. VE / BR chart
        if processed.has("tymeventilation") {
            let x = processed.col("time") ?? (0..<processed.n).map { Double($0) }
            let ve = processed.col("tymeventilation") ?? []
            var series: [AKDChartSeries] = [
                AKDChartSeries(
                    name: "VE (L/min)",
                    values: AKDMath.rollingMean(ve, window: 10, minPeriods: 10, centered: true),
                    colorHex: "#ffa15a", axis: .left
                )
            ]
            if let br = processed.col("tymebreathrate") {
                series.append(AKDChartSeries(
                    name: "BR (oddech/min)",
                    values: AKDMath.rollingMean(br, window: 10, minPeriods: 10, centered: true),
                    colorHex: "#00cc96", axis: .right
                ))
            }
            data.veChart = AKDChartSpec(
                x: x, series: series,
                title: "",
                xLabel: "Czas [s]",
                leftAxisTitle: "VE (L/min)", rightAxisTitle: "BR (/min)"
            )
        }

        // 3. SmO2 vs THb chart
        if let smo2Raw = processed.col("smo2") {
            let x = processed.col("time") ?? (0..<processed.n).map { Double($0) }
            var series: [AKDChartSeries] = [
                AKDChartSeries(
                    name: "SmO2 (%)",
                    values: AKDMath.rollingMean(smo2Raw, window: 5, minPeriods: 5, centered: true),
                    colorHex: "#2ca02c", axis: .left
                )
            ]
            if let thb = processed.col("thb") {
                series.append(AKDChartSeries(
                    name: "THb (g/dL)",
                    values: AKDMath.rollingMean(thb, window: 5, minPeriods: 5, centered: true),
                    colorHex: "#9467bd", axis: .right
                ))
            }
            data.smo2Chart = AKDChartSpec(
                x: x, series: series,
                title: "",
                xLabel: "Czas [s]",
                leftAxisTitle: "SmO2 (%)", rightAxisTitle: "THb (g/dL)"
            )
        }

        // 4. TDI
        data.tdi = tdiState(vt1Watts: data.effVT1, lt1Watts: data.effLT1)

        // 5. VO2max uncertainty
        data.vo2 = vo2State(df: processed, weight: weight)

        return data
    }
}
