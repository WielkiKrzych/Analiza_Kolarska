import Foundation

public enum PhysioHeatStrain {

    public static func findHSIColumn(_ frame: PhysioFrame?) -> String? {
        guard let frame = frame else { return nil }
        for name in PhysioConstants.coreHSIAliases {
            if frame.columns[name] != nil { return name }
        }
        let lower = Dictionary(frame.columns.keys.map { ($0.lowercased().trimmingCharacters(in: .whitespaces), $0) }, uniquingKeysWith: { a, _ in a })
        for name in PhysioConstants.coreHSIAliases {
            if let match = lower[name.lowercased()] { return match }
        }
        return nil
    }

    /// Recorded CORE HSI with everything outside 0-10 and NaN dropped.
    public static func validatedHSISeries(frame: PhysioFrame) -> [Double]? {
        guard let col = findHSIColumn(frame), let values = frame.columns[col] else { return nil }
        let validated = values.map { v -> Double in
            if v.isNaN { return Double.nan }
            if v >= 0.0 && v <= 10.0 { return v }
            return Double.nan
        }
        if validated.contains(where: { !$0.isNaN }) {
            return validated
        }
        return nil
    }

    public static func zoneIndex(for value: Double) -> Int? {
        if value.isNaN || value < 0.0 || value > 10.0 { return nil }
        if value < 1.0 { return 0 }
        if value < 3.0 { return 1 }
        if value < 7.0 { return 2 }
        return 3
    }

    static func sampleWeights(_ frame: PhysioFrame, validPositions: [Int]) -> (weights: [Double], interval: Double) {
        if !frame.has("time") {
            return ([Double](repeating: 1.0, count: validPositions.count), 1.0)
        }
        let times = frame.colOrEmpty("time")
        var deltas: [Double] = []
        if validPositions.count >= 2 {
            for k in 1..<validPositions.count {
                let a = validPositions[k - 1]
                let b = validPositions[k]
                let ta = a < times.count ? times[a] : Double.nan
                let tb = b < times.count ? times[b] : Double.nan
                var d = tb - ta
                if !d.isFinite { d = 0.0 }
                if !(d > 0 && d <= PhysioConstants.maxSampleGapSeconds) { d = 0.0 }
                deltas.append(d)
            }
        }
        let positive = deltas.filter { $0 > 0 }
        let interval = positive.isEmpty ? 1.0 : PhysioMath.median(positive)
        var weights = deltas
        weights.append(interval)
        return (weights, interval)
    }

    public static func calculateHeatStrainSummary(_ frame: PhysioFrame) -> PhysioHeatStrainSummary? {
        if frame.rowCount == 0 { return nil }
        guard let validated = validatedHSISeries(frame: frame) else { return nil }
        var hsi: [Double] = []
        var positions: [Int] = []
        for i in 0..<validated.count where !validated[i].isNaN {
            hsi.append(validated[i])
            positions.append(i)
        }
        if hsi.isEmpty { return nil }
        let sw = sampleWeights(frame, validPositions: positions)
        let weights = sw.weights
        let interval = sw.interval

        var zoneSeconds: [String: Double] = [:]
        for label in PhysioConstants.hsiZoneLabels { zoneSeconds[label] = 0.0 }
        for (i, value) in hsi.enumerated() {
            let w = i < weights.count ? weights[i] : 0.0
            if let zi = zoneIndex(for: value) {
                zoneSeconds[PhysioConstants.hsiZoneLabels[zi], default: 0.0] += w
            }
        }
        let totalSeconds = PhysioMath.sum(weights)
        if totalSeconds <= 0 { return nil }
        var timeAbove1 = 0.0
        var timeHigh = 0.0
        for (i, value) in hsi.enumerated() {
            let w = i < weights.count ? weights[i] : 0.0
            if value >= 1.0 { timeAbove1 += w }
            if value >= PhysioConstants.hsiZoneBounds[2] { timeHigh += w }
        }
        var zonePct: [String: Double] = [:]
        for label in PhysioConstants.hsiZoneLabels {
            zonePct[label] = PhysioMath.pyRound((zoneSeconds[label] ?? 0.0) / totalSeconds * 100.0, 1)
        }
        let peak = PhysioMath.pyRound(hsi.max()!, 1)
        let mean = PhysioMath.pyRound(PhysioMath.npMean(hsi), 1)
        return PhysioHeatStrainSummary(
            peakHSI: peak,
            meanHSI: mean,
            totalSeconds: totalSeconds,
            sampleIntervalSec: interval,
            zoneSeconds: zoneSeconds,
            zonePct: zonePct,
            timeAbove1Seconds: timeAbove1,
            timeAbove1Pct: PhysioMath.pyRound(timeAbove1 / totalSeconds * 100.0, 1),
            timeHighSeconds: timeHigh,
            timeHighPct: PhysioMath.pyRound(timeHigh / totalSeconds * 100.0, 1)
        )
    }

    public static func generateHeatStrainRecommendations(_ summary: PhysioHeatStrainSummary?) -> [String] {
        guard let summary = summary else {
            return ["Brak Heat Strain Index z CORE w pliku — nie można ocenić obciążenia cieplnego."]
        }
        var recommendations: [String] = []
        let aboveOnePct = summary.timeAbove1Pct
        let aboveOneMin = summary.timeAbove1Seconds / 60.0
        if aboveOnePct <= 0 {
            recommendations.append("HSI nie osiągnął 1 — sesja nie dostarczyła bodźca adaptacji cieplnej.")
        } else {
            recommendations.append(String(
                format: "HSI ≥ 1 przez %.1f%% sesji (%.0f min) — bodziec adaptacji cieplnej.",
                aboveOnePct, aboveOneMin
            ))
        }
        if summary.timeHighPct > 0 {
            recommendations.append(String(
                format: "%.1f%% czasu w strefie wysokiej (HSI ≥ 7). Sprawdź nawodnienie i harmonogram chłodzenia.",
                summary.timeHighPct
            ))
        }
        if summary.peakHSI >= 7 {
            recommendations.append("Szczyt HSI ≥ 7 — według skali CORE organizm pracował w strefie wysokiej.")
        }
        return recommendations
    }

    public static func getHeatStrainColorMapping() -> [String: String] {
        var out: [String: String] = [:]
        for (i, label) in PhysioConstants.hsiZoneLabels.enumerated() {
            out[label] = PhysioConstants.hsiZoneColors[i]
        }
        return out
    }
}

public enum PhysioThermal {

    public static func calculateHeatStrainIndex(_ frame: PhysioFrame) -> PhysioFrame {
        var copy = frame
        if let hsi = PhysioHeatStrain.validatedHSISeries(frame: frame) {
            copy.columns["hsi"] = hsi
        }
        return copy
    }

    public static func calculateThermalDecay(_ frameIn: PhysioFrame) -> PhysioThermalDecayResult {
        let pwrCol = ["watts_smooth", "watts", "power"].first { frameIn.col($0) != nil }
        let hrCol = ["heartrate_smooth", "heartrate", "hr"].first { frameIn.col($0) != nil }
        let tempCol: String? = frameIn.has("core_temperature_smooth") ? "core_temperature_smooth" : nil
        guard let pwr = pwrCol, let hr = hrCol, let temp = tempCol else {
            return PhysioThermalDecayResult(
                decayPctPerC: 0, rSquared: 0, isSignificant: false,
                message: "Brak wymaganych kolumn (Moc, HR, Temp)"
            )
        }
        let p = frameIn.colOrEmpty(pwr)
        let h = frameIn.colOrEmpty(hr)
        let t = frameIn.colOrEmpty(temp)
        var xs: [Double] = []
        var ys: [Double] = []
        let n = min(p.count, min(h.count, t.count))
        for i in 0..<n where p[i] > 50 && h[i] > 80 && t[i] > 37.0 {
            if p[i].isFinite && h[i].isFinite && t[i].isFinite && h[i] != 0 {
                xs.append(t[i])
                ys.append(p[i] / h[i])
            }
        }
        if xs.count < 300 {
            return PhysioThermalDecayResult(
                decayPctPerC: 0, rSquared: 0, isSignificant: false,
                message: "Zbyt mało danych aktywnych (>37°C)"
            )
        }
        let count = Double(xs.count)
        var sumX = 0.0
        var sumY = 0.0
        var sumXY = 0.0
        var sumX2 = 0.0
        for i in 0..<xs.count {
            sumX += xs[i]
            sumY += ys[i]
            sumXY += xs[i] * ys[i]
            sumX2 += xs[i] * xs[i]
        }
        let denom = count * sumX2 - sumX * sumX
        if denom == 0 {
            return PhysioThermalDecayResult(decayPctPerC: 0, rSquared: 0, isSignificant: false, message: "Stabilna termoregulacja")
        }
        let m = (count * sumXY - sumX * sumY) / denom
        let meanX = sumX / count
        let meanY = sumY / count
        let b = meanY - m * meanX
        var ssRes = 0.0
        var ssTot = 0.0
        for i in 0..<xs.count {
            let pred = m * xs[i] + b
            let d = ys[i] - pred
            ssRes += d * d
            let dy = ys[i] - meanY
            ssTot += dy * dy
        }
        let r2 = ssTot != 0 ? 1.0 - ssRes / ssTot : 0.0
        var refEf = m * 37.5 + b
        if refEf <= 0 { refEf = meanY }
        let decayPct = refEf != 0 ? (m / refEf) * 100.0 : 0.0
        let isSignificant = r2 > 0.3 && decayPct < 0
        let message: String
        if decayPct < 0 {
            message = String(format: "Spadek o %.1f%% na każdy +1°C", abs(decayPct))
        } else {
            message = "Stabilna termoregulacja"
        }
        return PhysioThermalDecayResult(
            decayPctPerC: PhysioMath.pyRound(decayPct, 2),
            rSquared: PhysioMath.pyRound(r2, 3),
            isSignificant: isSignificant,
            message: message
        )
    }

    public static func predictThermalPerformance(
        cp: Double,
        ftp: Double,
        wPrime: Double,
        baselineHR: Double,
        targetTemp: Double,
        decayPctPerC: Double = -3.0,
        hrIncreasePerC: Double = 3.0,
        baselineTemp: Double = 37.5
    ) -> PhysioThermalPrediction {
        let tempDelta = max(0, targetTemp - baselineTemp)
        var decayFactor = 1.0 + (decayPctPerC / 100.0) * tempDelta
        decayFactor = max(0.5, min(1.0, decayFactor))
        let cpDegraded = cp * decayFactor
        let ftpDegraded = ftp * decayFactor
        var wPrimeDecayFactor = 1.0 + (decayPctPerC * 1.5 / 100.0) * tempDelta
        wPrimeDecayFactor = max(0.3, min(1.0, wPrimeDecayFactor))
        let wPrimeDegraded = wPrime * wPrimeDecayFactor
        let hrCostIncrease = hrIncreasePerC * tempDelta
        let hrAtThreshold = baselineHR + hrCostIncrease
        let tteReductionPct = tempDelta * 5.0
        let baseTteMin = 60.0
        var tteDegradedMin = baseTteMin * (1.0 - tteReductionPct / 100.0)
        tteDegradedMin = max(20.0, tteDegradedMin)
        let hsiEstimated = min(10.0, max(0.0, (targetTemp - 37.0) / 2.5 * 5.0 + (hrAtThreshold - 100.0) / 100.0 * 5.0))
        let riskLevel: String
        let riskColor: String
        let riskLabel: String
        if tempDelta < 1.0 {
            riskLevel = "low"; riskColor = "#27AE60"; riskLabel = "Niskie"
        } else if tempDelta < 2.0 {
            riskLevel = "moderate"; riskColor = "#F39C12"; riskLabel = "Umiarkowane"
        } else {
            riskLevel = "high"; riskColor = "#E74C3C"; riskLabel = "Wysokie"
        }
        return PhysioThermalPrediction(
            targetTemp: targetTemp,
            tempDelta: PhysioMath.pyRound(tempDelta, 1),
            baselineTemp: baselineTemp,
            cpBaseline: cp,
            cpDegraded: PhysioMath.pyRound(cpDegraded, 0),
            cpLossPct: PhysioMath.pyRound((1.0 - decayFactor) * 100.0, 1),
            ftpBaseline: ftp,
            ftpDegraded: PhysioMath.pyRound(ftpDegraded, 0),
            ftpLossPct: PhysioMath.pyRound((1.0 - decayFactor) * 100.0, 1),
            wPrimeBaseline: wPrime,
            wPrimeDegraded: PhysioMath.pyRound(wPrimeDegraded, 1),
            wPrimeLossPct: PhysioMath.pyRound((1.0 - wPrimeDecayFactor) * 100.0, 1),
            hrBaseline: baselineHR,
            hrAtThreshold: PhysioMath.pyRound(hrAtThreshold, 0),
            hrCostIncrease: PhysioMath.pyRound(hrCostIncrease, 1),
            tteBaselineMin: baseTteMin,
            tteDegradedMin: PhysioMath.pyRound(tteDegradedMin, 0),
            tteReductionPct: PhysioMath.pyRound(tteReductionPct, 1),
            hsiEstimated: PhysioMath.pyRound(hsiEstimated, 1),
            riskLevel: riskLevel,
            riskColor: riskColor,
            riskLabel: riskLabel,
            decayPctPerC: decayPctPerC,
            hrIncreasePerC: hrIncreasePerC
        )
    }
}
