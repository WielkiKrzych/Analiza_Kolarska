import Foundation

public struct PhysioPoincare {
    public var sd1: Double
    public var sd2: Double
    public var ratio: Double
    public var rrN: [Double]
    public var rrN1: [Double]
}

public enum PhysioHRV {

    static func calcAlpha1(_ rrValues: [Double]) -> Double {
        if rrValues.count < 20 { return Double.nan }
        let scales: [Double] = [4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16]
        let rrMean = PhysioMath.npMean(rrValues)
        let y = PhysioMath.cumsum(rrValues.map { $0 - rrMean })
        var fluctuations = [Double](repeating: 0, count: scales.count)
        for (idxN, n) in scales.enumerated() {
            let nInt = Int(n)
            let numWindows = y.count / nInt
            if numWindows == 0 { continue }
            var rmsSum = 0.0
            let xIndices = (0..<nInt).map { Double($0) }
            let xMean = Double(nInt - 1) / 2.0
            var xVar = 0.0
            for xi in xIndices { let d = xi - xMean; xVar += d * d }
            for i in 0..<numWindows {
                let start = i * nInt
                let seg = Array(y[start..<(start + nInt)])
                let segMean = PhysioMath.npMean(seg)
                var num = 0.0
                for k in 0..<nInt {
                    num += (xIndices[k] - xMean) * (seg[k] - segMean)
                }
                let slope = num / xVar
                let intercept = segMean - slope * xMean
                var sumSq = 0.0
                for k in 0..<nInt {
                    let fit = slope * xIndices[k] + intercept
                    let d = seg[k] - fit
                    sumSq += d * d
                }
                rmsSum += sumSq
            }
            fluctuations[idxN] = sqrt(rmsSum / Double(numWindows * nInt))
        }
        let logScales = scales.map { log($0) }
        let logFlucts = fluctuations.map { log($0) }
        var ls: [Double] = []
        var lf: [Double] = []
        for i in 0..<logScales.count {
            if !logFlucts[i].isNaN && !logFlucts[i].isInfinite {
                ls.append(logScales[i])
                lf.append(logFlucts[i])
            }
        }
        if ls.count < 4 { return Double.nan }
        let lsMean = PhysioMath.npMean(ls)
        let lfMean = PhysioMath.npMean(lf)
        var num = 0.0
        var den = 0.0
        for i in 0..<ls.count {
            num += (ls[i] - lsMean) * (lf[i] - lfMean)
            let d = ls[i] - lsMean
            den += d * d
        }
        return num / den
    }

    public static func cleanRRValue(_ val: Double) -> Double {
        if val.isNaN { return Double.nan }
        if val >= 300 && val <= 2000 { return val }
        if val >= 0.3 && val <= 2.0 { return val * 1000.0 }
        if val >= 300000 && val <= 2000000 { return val / 1000.0 }
        return Double.nan
    }

    static func fastDFALoop(timeValues: [Double], rrValues: [Double], windowSec: Double, stepSec: Double) -> PhysioDFAResult {
        var result = PhysioDFAResult()
        let n = min(timeValues.count, rrValues.count)
        if n == 0 { return result }
        let startT = timeValues[0]
        let endT = timeValues[n - 1]
        var currT = startT + windowSec
        var leftIdx = 0
        var rightIdx = 0
        while currT < endT {
            while rightIdx < n && timeValues[rightIdx] <= currT {
                rightIdx += 1
            }
            let winStart = currT - windowSec
            while leftIdx < rightIdx && timeValues[leftIdx] < winStart {
                leftIdx += 1
            }
            let windowLen = rightIdx - leftIdx
            if windowLen >= 30 {
                let windowRR = Array(rrValues[leftIdx..<rightIdx])
                let q25 = PhysioMath.quantile(windowRR, 0.25)
                let q75 = PhysioMath.quantile(windowRR, 0.75)
                let iqr = q75 - q25
                let lower = q25 - 1.5 * iqr
                let upper = q75 + 1.5 * iqr
                let cleanRR = windowRR.filter { $0 > lower && $0 < upper }
                if cleanRR.count >= 20 {
                    var diffsSqSum = 0.0
                    for k in 0..<(cleanRR.count - 1) {
                        let d = cleanRR[k + 1] - cleanRR[k]
                        diffsSqSum += d * d
                    }
                    let rmssd = sqrt(diffsSqSum / Double(cleanRR.count - 1))
                    let sdnn = PhysioMath.npStd(cleanRR)
                    let meanRR = PhysioMath.npMean(cleanRR)
                    var alpha1 = calcAlpha1(cleanRR)
                    if !alpha1.isNaN {
                        alpha1 = max(0.2, min(1.8, alpha1))
                        result.time.append(currT)
                        result.alpha1.append(alpha1)
                        result.rmssd.append(rmssd)
                        result.sdnn.append(sdnn)
                        result.meanRR.append(meanRR)
                    }
                }
            }
            currT += stepSec
        }
        return result
    }

    public static func validateDFAQuality(
        windowSec: Int,
        dataQuality: Double,
        meanAlpha1: Double?,
        windowsAnalyzed: Int,
        minWindowSec: Int = 120
    ) -> PhysioHRVQuality {
        var isUncertain = false
        var reasons: [String] = []
        var qualityGrade = "A"
        if windowSec < minWindowSec {
            isUncertain = true
            reasons.append("Okno \(windowSec)s < minimum \(minWindowSec)s")
            qualityGrade = "D"
        }
        if dataQuality < 0.9 {
            isUncertain = true
            reasons.append(String(format: "Jakość danych %.0f%% < 90%% (za dużo artefaktów)", dataQuality * 100))
            qualityGrade = qualityGrade != "D" ? "D" : "F"
        } else if dataQuality < 0.95 {
            reasons.append(String(format: "Jakość danych %.0f%% - umiarkowana ilość artefaktów", dataQuality * 100))
            if qualityGrade == "A" {
                qualityGrade = "C"
            }
        }
        if let ma = meanAlpha1 {
            if ma < 0.5 || ma > 1.5 {
                isUncertain = true
                reasons.append(String(format: "Alpha1 = %.2f poza typowym zakresem [0.5-1.5]", ma))
                qualityGrade = "D"
            }
        }
        if windowsAnalyzed < 3 {
            isUncertain = true
            reasons.append("Za mało okien (\(windowsAnalyzed) < 3)")
            qualityGrade = "F"
        }
        if !isUncertain && qualityGrade == "A" {
            if dataQuality >= 0.98 && windowsAnalyzed >= 10 {
                qualityGrade = "A"
            } else if dataQuality >= 0.95 {
                qualityGrade = "B"
            } else {
                qualityGrade = "C"
            }
        }
        return PhysioHRVQuality(isUncertain: isUncertain, reasons: reasons, qualityGrade: qualityGrade)
    }

    public static func findRRColumn(_ frame: PhysioFrame) -> String? {
        let searchTerms = ["rr", "rr_interval", "hrv", "ibi", "r-r", "rr_ms"]
        let keys = Array(frame.columns.keys)
        for c in keys {
            let lc = c.lowercased().trimmingCharacters(in: .whitespaces)
            if searchTerms.contains(lc) { return c }
        }
        for c in keys {
            let lc = c.lowercased()
            if searchTerms.contains(where: { lc.contains($0) }) { return c }
        }
        return nil
    }

    public static func calculateDynamicDFAV2(
        _ frame: PhysioFrame,
        windowSec: Int = 300,
        stepSec: Int = 30,
        minSamplesHRV: Int = 100,
        alpha1ClipRange: (Double, Double) = (0.2, 1.8)
    ) -> (result: PhysioDFAResult?, error: String?) {
        _ = alpha1ClipRange
        guard let rrCol = findRRColumn(frame) else {
            return (nil, "Missing R-R/HRV data column. Available: \(Array(frame.columns.keys))")
        }
        guard frame.has("time") else {
            return (nil, "Missing time column")
        }
        let timeCol = frame.colOrEmpty("time")
        let rrRaw = frame.columns[rrCol] ?? []
        var timeVals: [Double] = []
        var rrVals: [Double] = []
        let n = min(timeCol.count, rrRaw.count)
        for i in 0..<n {
            if timeCol[i].isNaN || rrRaw[i].isNaN { continue }
            let cleaned = cleanRRValue(rrRaw[i])
            if cleaned.isNaN { continue }
            if cleaned > 0 {
                timeVals.append(timeCol[i])
                rrVals.append(cleaned)
            }
        }
        if rrVals.count < minSamplesHRV {
            return (nil, "Za mało danych R-R (\(rrVals.count) < \(minSamplesHRV))")
        }
        let q1 = PhysioMath.quantile(rrVals, 0.25)
        let q3 = PhysioMath.quantile(rrVals, 0.75)
        let iqr = q3 - q1
        let lowerBound = q1 - 1.5 * iqr
        let upperBound = q3 + 1.5 * iqr
        let lowLimit = max(300.0, lowerBound)
        let highLimit = min(2000.0, upperBound)
        var filteredTime: [Double] = []
        var filteredRR: [Double] = []
        for i in 0..<rrVals.count {
            if rrVals[i] >= lowLimit && rrVals[i] <= highLimit {
                filteredTime.append(timeVals[i])
                filteredRR.append(rrVals[i])
            }
        }
        if filteredRR.count < minSamplesHRV {
            return (nil, "Za mało danych R-R po usunięciu artefaktów (\(filteredRR.count) < \(minSamplesHRV))")
        }
        let meanVal = PhysioMath.npMean(filteredRR)
        if meanVal < 2.0 {
            filteredRR = filteredRR.map { $0 * 1000.0 }
        } else if meanVal > 2000.0 {
            filteredRR = filteredRR.map { $0 / 1000.0 }
        }
        let result = fastDFALoop(timeValues: filteredTime, rrValues: filteredRR, windowSec: Double(windowSec), stepSec: Double(stepSec))
        if result.time.isEmpty {
            return (nil, "Brak wyników (zbyt mało danych w oknach?)")
        }
        return (result, nil)
    }

    /// Poincaré SD1/SD2 computed from the raw RR column (hrv UI).
    public static func poincare(_ frame: PhysioFrame) -> PhysioPoincare? {
        let keys = Array(frame.columns.keys)
        guard let rrCol = keys.first(where: {
            let lc = $0.lowercased()
            return lc.contains("rr") || lc.contains("hrv") || lc.contains("ibi") || lc.contains("r-r")
        }), let raw = frame.columns[rrCol] else { return nil }
        var series = raw.filter { !$0.isNaN }
        if series.isEmpty { return nil }
        let m = PhysioMath.npMean(series)
        if m < 2.0 {
            series = series.map { $0 * 1000.0 }
        }
        series = series.filter { $0 > 300 && $0 < 2000 }
        if series.count <= 10 { return nil }
        let rrN = Array(series.dropLast())
        let rrN1 = Array(series.dropFirst())
        let diffRR = zip(rrN1, rrN).map { pair in pair.0 - pair.1 }
        let sd1 = PhysioMath.npStd(diffRR) / sqrt(2.0)
        let sdRR = PhysioMath.npStd(series)
        let sdDiff = PhysioMath.npStd(diffRR)
        let sd2 = sqrt(max(0, 2.0 * sdRR * sdRR - 0.5 * sdDiff * sdDiff))
        let ratio = sd1 > 0 ? sd2 / sd1 : 0.0
        return PhysioPoincare(sd1: sd1, sd2: sd2, ratio: ratio, rrN: rrN, rrN1: rrN1)
    }
}

public enum PhysioAerobicEfficiency {

    public static func calculateSessionEfficiency(
        power: [Double],
        hr: [Double],
        time: [Double],
        cp: Double
    ) -> PhysioSessionEfficiency {
        let n = min(power.count, hr.count)
        var ef = [Double](repeating: Double.nan, count: n)
        var validIdx: [Int] = []
        for i in 0..<n {
            if hr[i] > 50 && !hr[i].isNaN {
                ef[i] = power[i] / hr[i]
            }
            if ef[i].isFinite && power[i].isFinite && power[i] > 0 && hr[i] > 50 {
                validIdx.append(i)
            }
        }
        _ = time
        if validIdx.count < 10 {
            return PhysioSessionEfficiency()
        }
        let validEF = validIdx.map { ef[$0] }
        let overallEf = PhysioMath.npMean(validEF)
        let zoneBounds: [(String, Double, Double)] = [
            ("zone1", 0.0, 0.55),
            ("zone2", 0.55, 0.75),
            ("zone3", 0.75, 0.90),
            ("zone4", 0.90, 1.05),
            ("zone5", 1.05, 999.0)
        ]
        var zoneValues: [String: Double] = [:]
        for (name, lo, hi) in zoneBounds {
            let loVal = cp * lo
            let hiVal = cp * hi
            var vals: [Double] = []
            for i in validIdx {
                if power[i] >= loVal && power[i] < hiVal {
                    vals.append(ef[i])
                }
            }
            zoneValues[name] = vals.count > 5 ? PhysioMath.npMean(vals) : 0.0
        }
        let nValid = validIdx.count
        let quarter = max(nValid / 4, 1)
        let efStart = PhysioMath.npMean(Array(validEF.prefix(quarter)))
        let efEnd = PhysioMath.npMean(Array(validEF.suffix(quarter)))
        let efDeltaPct = efStart > 0 ? ((efEnd - efStart) / max(efStart, 0.01)) * 100.0 : 0.0
        return PhysioSessionEfficiency(
            date: "",
            overallEf: overallEf,
            zone1Ef: zoneValues["zone1"] ?? 0.0,
            zone2Ef: zoneValues["zone2"] ?? 0.0,
            zone3Ef: zoneValues["zone3"] ?? 0.0,
            zone4Ef: zoneValues["zone4"] ?? 0.0,
            zone5Ef: zoneValues["zone5"] ?? 0.0,
            efStart: efStart,
            efEnd: efEnd,
            efDeltaPct: efDeltaPct
        )
    }

    public static func calculateEfficiencyTrend(_ sessions: [PhysioSessionEfficiency]) -> PhysioEfficiencyTrend {
        if sessions.count < 2 {
            return PhysioEfficiencyTrend(
                sessions: sessions,
                overallTrendSlope: 0.0,
                overallTrendR: 0.0,
                direction: "insufficient_data",
                zoneTrends: [:]
            )
        }
        let efVals = sessions.map { $0.overallEf }
        let n = Double(efVals.count)
        var sx = 0.0
        var sy = 0.0
        var sxx = 0.0
        var sxy = 0.0
        for (i, v) in efVals.enumerated() {
            let x = Double(i)
            sx += x
            sy += v
            sxx += x * x
            sxy += x * v
        }
        let denom = n * sxx - sx * sx
        var slope = 0.0
        var r = 0.0
        if abs(denom) >= 1e-12 {
            slope = (n * sxy - sx * sy) / denom
            let meanY = sy / n
            let intercept = (sy - slope * sx) / n
            var ssRes = 0.0
            var ssTot = 0.0
            for (i, v) in efVals.enumerated() {
                let x = Double(i)
                let res = v - (slope * x + intercept)
                ssRes += res * res
                let t = v - meanY
                ssTot += t * t
            }
            r = sqrt(max(0, 1.0 - ssRes / max(ssTot, 1e-12)))
        }
        let direction: String
        if slope > 0.001 {
            direction = "improving"
        } else if slope < -0.001 {
            direction = "declining"
        } else {
            direction = "stable"
        }
        var zoneTrends: [String: Double] = [:]
        let zoneNames = ["zone1", "zone2", "zone3", "zone4", "zone5"]
        for zoneName in zoneNames {
            let vals: [Double] = sessions.map { s in
                switch zoneName {
                case "zone1": return s.zone1Ef
                case "zone2": return s.zone2Ef
                case "zone3": return s.zone3Ef
                case "zone4": return s.zone4Ef
                default: return s.zone5Ef
                }
            }
            if vals.contains(where: { $0 > 0 }) {
                zoneTrends[zoneName] = vals.last! - vals.first!
            }
        }
        return PhysioEfficiencyTrend(
            sessions: sessions,
            overallTrendSlope: slope,
            overallTrendR: r,
            direction: direction,
            zoneTrends: zoneTrends
        )
    }

    public static func interpretTrend(_ direction: String) -> String {
        switch direction {
        case "improving":
            return "📈 Poprawa — EF rośnie, organizm staje się bardziej wydajny"
        case "declining":
            return "📉 Spadek — EF maleje, możliwe zmęczenie lub przeładowanie"
        case "stable":
            return "➡️ Stabilny — EF utrzymuje się na stałym poziomie"
        case "insufficient_data":
            return "❓ Za mało danych do oceny trendu"
        default:
            return "❓ Nieznany"
        }
    }
}
