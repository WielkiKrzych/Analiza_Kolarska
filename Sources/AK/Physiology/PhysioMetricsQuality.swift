import Foundation

public struct PhysioConflictAnalysis {
    public var hasConflicts: Bool
    public var conflicts: [String]
    public var agreementScore: Double
    public init(hasConflicts: Bool = false, conflicts: [String] = [], agreementScore: Double = 1.0) {
        self.hasConflicts = hasConflicts
        self.conflicts = conflicts
        self.agreementScore = agreementScore
    }
}

public struct PhysioDFAInterpretationInput {
    public var meanAlpha1: Double?
    public var isUncertain: Bool
    public var uncertaintyReasons: [String]
    public var artifactSensitivityNote: String?
    public init(meanAlpha1: Double? = nil, isUncertain: Bool = false, uncertaintyReasons: [String] = [], artifactSensitivityNote: String? = nil) {
        self.meanAlpha1 = meanAlpha1
        self.isUncertain = isUncertain
        self.uncertaintyReasons = uncertaintyReasons
        self.artifactSensitivityNote = artifactSensitivityNote
    }
}

public struct PhysioTrainingAdvice {
    public var diagnostics: [String]
    public var prescriptions: [String]
    public var warnings: [String]
    public var isValid: Bool
}

public enum PhysioMetricsCalc {

    public static func calculateMetrics(_ frame: PhysioFrame, cpVal: Double) -> PhysioMetrics {
        var metrics = PhysioMetrics()
        let isEmpty = frame.rowCount == 0
        func meanOr0(_ name: String) -> Double {
            guard !isEmpty, let col = frame.col(name) else { return 0.0 }
            let m = PhysioMath.mean(col)
            return m.isNaN ? 0.0 : m
        }
        metrics.avgWatts = meanOr0("watts")
        metrics.avgHR = meanOr0("heartrate")
        metrics.avgCadence = meanOr0("cadence")
        metrics.avgVent = meanOr0("tymeventilation")
        metrics.avgRR = meanOr0("tymebreathrate")
        metrics.powerHR = metrics.avgHR > 0 ? metrics.avgWatts / metrics.avgHR : 0.0
        let npEst = metrics.avgWatts * 1.05
        metrics.efFactor = metrics.avgHR > 0 ? npEst / metrics.avgHR : 0.0
        if let watts = frame.col("watts"), let time = frame.col("time") {
            let n = min(watts.count, time.count)
            if n > 0 {
                var dt = [Double](repeating: 0, count: n)
                if n > 1 {
                    dt[0] = 0
                    for i in 1..<n { dt[i] = time[i] - time[i - 1] }
                    dt[0] = dt[1] > 0 ? dt[1] : (n > 2 ? PhysioMath.median(Array(dt[1...])) : 1.0)
                } else {
                    dt[0] = 1.0
                }
                var energy = 0.0
                for i in 0..<n {
                    let excess = max(watts[i] - cpVal, 0.0)
                    energy += excess * dt[i]
                }
                metrics.workAboveCPkJ = energy / 1000.0
            }
        } else if let watts = frame.col("watts") {
            let sumAbove = watts.filter { $0 > cpVal }.reduce(0, +)
            metrics.workAboveCPkJ = sumAbove / 1000.0
        }
        return metrics
    }

    public static func calculateAdvancedKPI(_ frame: PhysioFrame) -> (decouplingPct: Double, ef: Double) {
        guard let wattsSmooth = frame.col("watts_smooth"), let hrSmooth = frame.col("heartrate_smooth") else {
            return (0.0, 0.0)
        }
        let n = min(wattsSmooth.count, hrSmooth.count)
        var wActive: [Double] = []
        var hActive: [Double] = []
        for i in 0..<n where wattsSmooth[i] > PhysioConstants.minWattsDecoupling && hrSmooth[i] > PhysioConstants.minHRDecoupling {
            wActive.append(wattsSmooth[i])
            hActive.append(hrSmooth[i])
        }
        if wActive.count < PhysioConstants.minSamplesActive { return (0.0, 0.0) }
        let mid = wActive.count / 2
        let hr1 = PhysioMath.npMean(Array(hActive[0..<mid]))
        let hr2 = PhysioMath.npMean(Array(hActive[mid...]))
        if hr1 == 0 || hr2 == 0 { return (0.0, 0.0) }
        let ef1 = PhysioMath.npMean(Array(wActive[0..<mid])) / hr1
        let ef2 = PhysioMath.npMean(Array(wActive[mid...])) / hr2
        if ef1 == 0 { return (0.0, 0.0) }
        let decoupling = ((ef1 - ef2) / ef1) * 100.0
        let ratios = (0..<wActive.count).map { wActive[$0] / hActive[$0] }
        return (decoupling, PhysioMath.npMean(ratios))
    }

    public static func calculateZ2Drift(_ frame: PhysioFrame, cp: Double) -> Double {
        guard let wattsSmooth = frame.col("watts_smooth"), let hrSmooth = frame.col("heartrate_smooth") else {
            return 0.0
        }
        let n = min(wattsSmooth.count, hrSmooth.count)
        var wZ2: [Double] = []
        var hZ2: [Double] = []
        for i in 0..<n where wattsSmooth[i] >= 0.55 * cp && wattsSmooth[i] <= 0.75 * cp && hrSmooth[i] > 60 {
            wZ2.append(wattsSmooth[i])
            hZ2.append(hrSmooth[i])
        }
        if wZ2.count < PhysioConstants.minSamplesZ2Drift { return 0.0 }
        let mid = wZ2.count / 2
        let hr1 = PhysioMath.npMean(Array(hZ2[0..<mid]))
        let hr2 = PhysioMath.npMean(Array(hZ2[mid...]))
        if hr1 == 0 || hr2 == 0 { return 0.0 }
        let ef1 = PhysioMath.npMean(Array(wZ2[0..<mid])) / hr1
        let ef2 = PhysioMath.npMean(Array(wZ2[mid...])) / hr2
        return ef1 != 0 ? ((ef1 - ef2) / ef1) * 100.0 : 0.0
    }

    public static func calculateVo2max(mmp5m: Double, riderWeight: Double) -> Double {
        if mmp5m.isNaN || riderWeight <= 0 { return 0.0 }
        let powerPerKg = mmp5m / riderWeight
        return 16.61 + 8.87 * powerPerKg
    }

    public static func calculateTrend(x: [Double], y: [Double]) -> [Double]? {
        var xs: [Double] = []
        var ys: [Double] = []
        let n = min(x.count, y.count)
        for i in 0..<n where x[i].isFinite && y[i].isFinite {
            xs.append(x[i]); ys.append(y[i])
        }
        if xs.count < 2 { return nil }
        guard let lr = try? PhysioMath.linregress(xs, ys) else { return nil }
        return x.map { lr.slope * $0 + lr.intercept }
    }

    public static func calculateNormalizedPower(_ frame: PhysioFrame, rollingWindowSec: Int = 30) -> Double {
        guard let col = frame.col("watts") ?? frame.col("watts_smooth") else { return 0.0 }
        if col.isEmpty { return 0.0 }
        let rollingAvg = PhysioMath.rollingMean(col, window: rollingWindowSec, minPeriods: 1)
        let pow4 = rollingAvg.map { $0 * $0 * $0 * $0 }
        let avgPow4 = PhysioMath.mean(pow4)
        if avgPow4.isNaN {
            let m = PhysioMath.mean(col)
            return m.isNaN ? 0.0 : m
        }
        return pow(avgPow4, 0.25)
    }
}

public enum PhysioQuality {

    public static func checkSignalQuality(
        _ series: [Double]?,
        metricName: String = "Metric",
        validRange: (Double, Double) = (0, 1000)
    ) -> PhysioQualityResult {
        guard let series = series, !series.isEmpty else {
            return PhysioQualityResult(score: 0.0, isValid: false, issues: ["\(metricName): No data"])
        }
        var issues: [String] = []
        var score = 1.0
        let nTotal = series.count
        let nNaNs = series.filter { $0.isNaN }.count
        let pctNan = Double(nNaNs) / Double(nTotal) * 100.0
        if pctNan > 20 {
            score -= 0.5
            issues.append(String(format: "%@: High dropout rate (%.1f%% missing)", metricName, pctNan))
        } else if pctNan > 5 {
            score -= 0.1
            issues.append(String(format: "%@: Moderate dropouts (%.1f%%)", metricName, pctNan))
        }
        let validData = series.filter { !$0.isNaN }
        if validData.isEmpty {
            return PhysioQualityResult(score: 0.0, isValid: false, issues: ["\(metricName): All Empty"])
        }
        let nOutRange = validData.filter { $0 < validRange.0 || $0 > validRange.1 }.count
        let pctOut = Double(nOutRange) / Double(validData.count) * 100.0
        if pctOut > 10 {
            score -= 0.3
            issues.append(String(format: "%@: Values out of range (%.1f%%)", metricName, pctOut))
        }
        let diffs = PhysioMath.diff(validData).map { abs($0) }
        let meanDiff = PhysioMath.npMean(diffs)
        let dataRange = PhysioMath.maxValue(validData) - PhysioMath.minValue(validData)
        if dataRange > 0 {
            let noiseRatio = meanDiff / dataRange
            if noiseRatio > 0.05 {
                score -= 0.3
                issues.append("\(metricName): High Signal Noise")
            }
        }
        score = max(0.0, min(1.0, score))
        return PhysioQualityResult(score: PhysioMath.pyRound(score, 2), isValid: score > 0.5, issues: issues)
    }

    public static func checkStepTestProtocol(_ frame: PhysioFrame, minStepDurationSec: Int = 120) -> PhysioProtocolResult {
        guard frame.col("time") != nil, frame.col("watts") != nil else {
            return PhysioProtocolResult(isValid: false, issues: ["Missing time or watts columns"])
        }
        let stepRange = PhysioStepDetection.detectStepTestRange(
            frame, powerColumn: "watts", timeColumn: "time",
            minStepDuration: minStepDurationSec, maxStepDuration: 300,
            minPowerIncrement: 15, maxPowerIncrement: 40, minSteps: 4
        )
        if let sr = stepRange, sr.isValid {
            return PhysioProtocolResult(
                isValid: true, issues: [], protocolType: "staircase",
                stepsDetected: sr.steps.count,
                powerRange: (sr.minPower, sr.maxPower),
                notes: sr.notes
            )
        }
        let time = frame.colOrEmpty("time")
        let watts = frame.colOrEmpty("watts")
        let lr = try? PhysioMath.linregress(time, watts)
        let slope = lr?.slope ?? 0.0
        let rValue = lr?.r ?? 0.0
        let rSquared = rValue.isNaN ? Double.nan : rValue * rValue
        if slope >= 0.05 && rSquared >= 0.5 {
            return PhysioProtocolResult(
                isValid: true, issues: [], protocolType: "continuous_ramp",
                slope: PhysioMath.pyRound(slope, 3),
                rSquared: PhysioMath.pyRound(rSquared, 2)
            )
        }
        var issues: [String] = []
        issues.append(String(format: "Power slope too low (%.3f W/s). Not a Ramp Test.", slope))
        if let sr = stepRange {
            issues.append(contentsOf: sr.notes)
        }
        if rSquared < 0.5 {
            issues.append(String(format: "Power profile is not linear (R²=%.2f). Irregular load.", rSquared))
        }
        let pMax = PhysioMath.maxValue(watts)
        let pMin = PhysioMath.minValue(watts)
        if (pMax - pMin) < 50 {
            issues.append("Power range too small (<50W) for threshold detection.")
        }
        return PhysioProtocolResult(
            isValid: false, issues: issues,
            slope: PhysioMath.pyRound(slope, 2),
            rSquared: PhysioMath.pyRound(rSquared, 2)
        )
    }

    public static func checkDataSuitability(_ frame: PhysioFrame) -> PhysioProtocolResult {
        var issues: [String] = []
        if frame.rowCount < 300 {
            issues.append("Duration too short (< 5 min)")
        }
        return PhysioProtocolResult(isValid: issues.isEmpty, issues: issues)
    }
}

public enum PhysioInterpretation {

    static func getThresholdValue(_ thresholds: PhysioStepTestResult?, _ attrName: String, _ metrics: [String: Double]?) -> Double? {
        if let t = thresholds {
            if attrName == "vt1_watts" {
                if let z = t.vt1Zone { return z.midpointWatts }
                return t.vt1Watts
            } else {
                if let z = t.vt2Zone { return z.midpointWatts }
                return t.vt2Watts
            }
        }
        if let m = metrics { return m[attrName] }
        return nil
    }

    static func getConfidenceQualifier(_ level: String) -> String {
        if level == "low" { return "❓ [NIEPEWNE] " }
        if level == "medium" { return "⚠️ [MOŻLIWE] " }
        return ""
    }

    public static func interpretResults(
        thresholds: PhysioStepTestResult? = nil,
        dfaResult: PhysioDFAInterpretationInput? = nil,
        smo2Result: PhysioStepSmO2Result? = nil,
        conflicts: PhysioConflictAnalysis? = nil,
        metrics: [String: Double]? = nil
    ) -> PhysioInterpretationResult {
        var result = PhysioInterpretationResult()
        var overallQuality = 1.0
        var qualityIssues: [String] = []

        if let c = conflicts, c.hasConflicts {
            result.conflicts.append("⚠️ Wykryto konflikty między sygnałami:")
            for item in c.conflicts {
                result.conflicts.append("  • \(item)")
            }
            overallQuality *= c.agreementScore
            qualityIssues.append(String(format: "Zgoda sygnałów: %.0f%%", c.agreementScore * 100))
        }

        if let dfa = dfaResult {
            if dfa.isUncertain {
                result.uncertainties.append("❓ DFA-a1 niepewny: \(dfa.uncertaintyReasons.joined(separator: "; "))")
                overallQuality *= 0.7
                qualityIssues.append("DFA niepewny")
            }
            if let note = dfa.artifactSensitivityNote {
                result.warnings.append(note)
            }
        }

        if let smo2 = smo2Result {
            if smo2.isSupportingOnly {
                result.uncertainties.append("⚠️ SmO₂ = sygnał LOKALNY, używany tylko jako potwierdzenie")
            }
            let note = smo2.getInterpretationNote()
            if !note.isEmpty {
                result.warnings.append(note)
            }
        }

        if let t = thresholds {
            if let vt1Zone = t.vt1Zone, vt1Zone.confidence < 0.7 {
                result.uncertainties.append(String(format: "❓ VT1 niska pewność (%.0f%%)", vt1Zone.confidence * 100))
                overallQuality *= vt1Zone.confidence
            }
            if let vt2Zone = t.vt2Zone, vt2Zone.confidence < 0.7 {
                result.uncertainties.append(String(format: "❓ VT2 niska pewność (%.0f%%)", vt2Zone.confidence * 100))
                overallQuality *= vt2Zone.confidence
            }
        }

        if overallQuality < 0.5 {
            result.confidenceLevel = "low"
            result.dataQualityNote = "⛔ NISKA JAKOŚĆ DANYCH - unikam jednoznacznych zaleceń. Problemy: \(qualityIssues.joined(separator: ", "))"
        } else if overallQuality < 0.8 {
            result.confidenceLevel = "medium"
            result.dataQualityNote = "⚠️ Średnia jakość danych. \(qualityIssues.joined(separator: ", "))"
        } else {
            result.confidenceLevel = "high"
            result.dataQualityNote = "✅ Dane wysokiej jakości"
        }

        let vt1Watts = getThresholdValue(thresholds, "vt1_watts", metrics)
        let vt2Watts = getThresholdValue(thresholds, "vt2_watts", metrics)
        if let v1 = vt1Watts, let v2 = vt2Watts, v1 != 0, v2 != 0, v2 > 0 {
            let ratio = v1 / v2
            let qualifier = getConfidenceQualifier(result.confidenceLevel)
            if ratio < 0.65 {
                result.diagnostics.append("\(qualifier)Deficyt aerobowy: VT1 jest niski względem VT2 (<65%).")
                if result.confidenceLevel != "low" {
                    result.prescriptions.append("Sugestia: Budowanie bazy - duża objętość Strefy 2 (LSD).")
                } else {
                    result.prescriptions.append("⚠️ Zalecenie niepewne z powodu niskiej jakości danych.")
                }
            } else if ratio > 0.85 {
                result.diagnostics.append("\(qualifier)Wysoka baza aerobowa: VT1 blisko VT2 (>85%). Profil 'Diesel'.")
                if result.confidenceLevel != "low" {
                    result.prescriptions.append("Sugestia: Trening spolaryzowany - interwały VO2max.")
                } else {
                    result.prescriptions.append("⚠️ Zalecenie niepewne z powodu niskiej jakości danych.")
                }
            } else {
                result.diagnostics.append("\(qualifier)Zrównoważony profil aerobowy (VT1 = 65-85% VT2).")
            }
        }

        if let dfa = dfaResult, let meanAlpha = dfa.meanAlpha1 {
            let marker = dfa.isUncertain ? " ❓" : ""
            if meanAlpha > 1.0 {
                result.diagnostics.append(String(format: "DFA-a1 = %.2f%@ - strefa aerobowa/regeneracja", meanAlpha, marker))
            } else if meanAlpha > 0.75 {
                result.diagnostics.append(String(format: "DFA-a1 = %.2f%@ - strefa progowa", meanAlpha, marker))
            } else {
                result.diagnostics.append(String(format: "DFA-a1 = %.2f%@ - strefa VO2max", meanAlpha, marker))
            }
        }
        if result.diagnostics.isEmpty {
            result.diagnostics.append("Profil normalny. Brak zidentyfikowanych limitów.")
        }
        return result
    }

    public static func generateTrainingAdvice(
        metrics: [String: Double],
        qualityReport: (isValid: Bool, issues: [String]) = (true, [])
    ) -> PhysioTrainingAdvice {
        if !qualityReport.isValid {
            return PhysioTrainingAdvice(
                diagnostics: [],
                prescriptions: [],
                warnings: ["Data Unreliable: " + qualityReport.issues.joined(separator: "; ")],
                isValid: false
            )
        }
        let result = interpretResults(thresholds: nil, dfaResult: nil, smo2Result: nil, conflicts: nil, metrics: metrics)
        return PhysioTrainingAdvice(
            diagnostics: result.diagnostics,
            prescriptions: result.prescriptions,
            warnings: result.warnings + result.uncertainties + result.conflicts,
            isValid: result.isValid
        )
    }

    public static func getFeedbackStyle(_ severity: String) -> String {
        if severity == "high" { return "🔴" }
        if severity == "medium" { return "🟠" }
        return "🟢"
    }
}

public enum PhysioStamina {

    public static func calculateStaminaScore(vo2max: Double, fri: Double, wPrime: Double, cp: Double, weight: Double) -> Double {
        if vo2max < 0 || fri < 0 || wPrime < 0 || cp <= 0 || weight <= 0 { return 0.0 }
        let vo2Normalized = min(100, max(0, (vo2max - 30.0) / (90.0 - 30.0) * 100.0))
        let friNormalized = min(100, max(0, (fri - 0.70) / (1.00 - 0.70) * 100.0))
        let cpKg = cp / weight
        let cpNormalized = min(100, max(0, (cpKg - 2.0) / (7.0 - 2.0) * 100.0))
        let score = (vo2Normalized * 0.4) + (friNormalized * 0.3) + (cpNormalized * 0.3)
        return PhysioMath.pyRound(score, 1)
    }

    public static func estimateVlamaxFromPDC(_ pdc: [Int: Double], weight: Double) -> Double? {
        guard let p30 = pdc[30], let p300 = pdc[300], weight > 0, p30 > 0, p300 > 0 else { return nil }
        let p30kg = p30 / weight
        let p300kg = p300 / weight
        let dropRatio = (p30kg - p300kg) / p30kg
        var estimate = 0.3 + (dropRatio - 0.20) * 2.5
        estimate = max(0.2, min(1.2, estimate))
        return PhysioMath.pyRound(estimate, 2)
    }

    public static func getStaminaInterpretation(_ score: Double) -> String {
        if score >= 80 { return "🏆 Poziom World Tour" }
        if score >= 65 { return "🥇 Elitarny amator / Continental" }
        if score >= 50 { return "🥈 Wytrenowany kolarz klubowy" }
        if score >= 35 { return "🥉 Średni poziom amatorski" }
        return "🔰 Początkujący / rozwojowy"
    }

    public static func getVlamaxInterpretation(_ vlamax: Double) -> String {
        let disclaimer = " (±30% niepewność - testy lab. wymagane)"
        if vlamax >= 0.9 { return "⚡ Sprinter - wysoka glikoliza (pracuj nad wytrzymałością)" + disclaimer }
        if vlamax >= 0.7 { return "🔥 Puncheur - zbalansowany profil" + disclaimer }
        if vlamax >= 0.5 { return "🚴 All-rounder - dobra baza tlenowa" + disclaimer }
        if vlamax >= 0.35 { return "⛰️ Climber/TT - niska glikoliza (pracuj nad sprintami)" + disclaimer }
        return "🐢 Diesel - bardzo niska glikoliza" + disclaimer
    }

    public static func calculateAerobicContribution(pdc: [Int: Double], vo2max: Double, weight: Double) -> [Int: Double] {
        if pdc.isEmpty || vo2max <= 0 || weight <= 0 { return [:] }
        let pAeroMax = (vo2max - 7.0) * weight / 10.8
        var results: [Int: Double] = [:]
        for (duration, power) in pdc {
            if power <= 0 || power.isNaN { continue }
            let timeFactor: Double
            if duration <= 10 { timeFactor = 0.3 }
            else if duration <= 60 { timeFactor = 0.5 }
            else if duration <= 300 { timeFactor = 0.7 }
            else if duration <= 1200 { timeFactor = 0.85 }
            else { timeFactor = 0.95 }
            let powerFactor = min(1.0, pAeroMax / power)
            let aerobicPct = timeFactor * powerFactor * 100.0
            results[duration] = PhysioMath.pyRound(min(100, max(0, aerobicPct)), 1)
        }
        return results
    }

    public static func calculateDurabilityIndex(
        _ frame: PhysioFrame,
        minDurationMin: Int = 20,
        method: String = "half"
    ) -> (di: Double?, early: Double?, late: Double?) {
        guard let watts = frame.col("watts"), frame.rowCount >= minDurationMin * 60 else {
            return (nil, nil, nil)
        }
        let count = frame.rowCount
        var early: [Double] = []
        var late: [Double] = []
        if method == "thirds" {
            let third = count / 3
            early = Array(watts.prefix(third))
            late = third > 0 ? Array(watts.suffix(third)) : []
        } else if method == "quarter" {
            let quarter = count / 4
            early = Array(watts.prefix(quarter))
            late = quarter > 0 ? Array(watts.suffix(quarter)) : []
        } else {
            let midpoint = count / 2
            early = Array(watts.prefix(midpoint))
            late = Array(watts.dropFirst(midpoint))
        }
        let earlyAvg = PhysioMath.mean(early)
        let lateAvg = PhysioMath.mean(late)
        if earlyAvg <= 0 || earlyAvg.isNaN || lateAvg.isNaN { return (nil, nil, nil) }
        let durability = (lateAvg / earlyAvg) * 100.0
        return (PhysioMath.pyRound(durability, 1), PhysioMath.pyRound(earlyAvg, 0), PhysioMath.pyRound(lateAvg, 0))
    }

    public static func getDurabilityInterpretation(_ di: Double?) -> String {
        guard let di = di else { return "❓ Brak danych do analizy wytrzymałościowej" }
        if di >= 98 {
            return "🟢 Fenomenalna wytrzymałość - poziom elity światowej klasy. Utrzymujesz moc praktycznie bez spadku mimo zmęczenia. To rzadka cecha występuje u <1% wytrenowanych zawodników."
        } else if di >= 95 {
            return "🟢 Wyjątkowa wytrzymałość - charakterystyczna dla zawodowców WTour/Ironman pros. Minimalny spadek mocy wskazuje na doskonałą gospodarkę energetyczną i wysoki udział metabolizmu tlenowego nawet w stanie zmęczenia."
        } else if di >= 92 {
            return "🟢 Bardzo dobra wytrzymałość - poziom elity krajowej/continental. Utrzymujesz >92% mocy w drugiej połowie, co wskazuje na dobrą adaptację do długotrwałego wysiłku i niski koszt termiczny."
        } else if di >= 90 {
            return "🟡 Dobra wytrzymałość - poziom wytrenowanego amatora zaawansowanego. Utrzymujesz 90-95% mocy, co jest dobrym wynikiem, ale jest przestrzeń do poprawy w zakresie opóźnienia zmęczenia periferyjnego."
        } else if di >= 87 {
            return "🟠 Średnia wytrzymałość - typowa dla dobrze wytrenowanych amatorów. Spadek 87-90% sugeruje umiarkowane gromadzenie się metabolitów i/lub wzrost kosztu termicznego podczas długiego wysiłku."
        } else if di >= 83 {
            return "🟠 Umiarkowana wytrzymałość - wymaga pracy nad wytrzymałościową podstawą. Spadek 83-87% wskazuje na potrzebę zwiększenia objętości treningowej w strefie Z2 oraz pracy nad efektywnością ekonomiczną jazdy."
        } else if di >= 80 {
            return "🟠 Niska wytrzymałość - priorytet treningowy. Spadek poniżej 80% wymaga interwencji: więcej długich wyjazdów w Z2, praca nad techniką jazdy oraz strategią nawadniania i chłodzenia."
        }
        return "🔴 Bardzo słaba wytrzymałość - wymaga kompleksowej pracy podstawowej. Spadek poniżej 80% sugeruje znaczne gromadzenie się zmęczenia periferyjnego, niską ujemność tlenową lub problemy z regulacją temperatury ciała. Zalecany blok podstawowy 8-12 tygodni z naciskiem na Z2 i technikę."
    }
}

public enum PhysioBiomechOcclusion {

    static func mechanismDescription(_ profile: PhysioOcclusionProfile) -> String {
        if profile.classification == "high" {
            let torqueStr = profile.torqueAtMinus20 > 0 ? "\(Int(profile.torqueAtMinus20))" : "---"
            let smo2DropStr = profile.smo2Baseline > 20 ? "\(Int(profile.smo2Baseline - (profile.smo2Baseline - 20.0)))" : "---"
            return "Wysoka okluzja mechaniczna. Przy wysokich momentach obrotowych (>\(torqueStr)Nm) obserwujemy znaczny spadek SmO₂ o \(smo2DropStr)%. Mechanizm: wzrost napięcia izometrycznego powoduje kompresję naczyń wewnątrzmięśniowych, ograniczając perfuzję mimo dostępnego VO₂ systemowego. Przepływ krwi jest mechanicznie utrudniony, co prowadzi do przedwczesnej desaturacji i akumulacji metabolitów."
        } else if profile.classification == "moderate" {
            return String(format: "Umiarkowana okluzja mechaniczna. Spadek SmO₂ jest proporcjonalny do wzrostu momentu obrotowego (nachylenie: %.3f %%/Nm). Mięśnie wykazują tolerancję na wyższe siły bez pełnego ograniczenia perfuzji, jednak istnieje wyraźna granica powyżej której desaturacja przyspiesza.", profile.regressionSlope)
        } else {
            return "Niska okluzja mechaniczna. Układ mikrokrążenia skutecznie dostarcza tlen nawet przy wysokich momentach obrotowych. Kapilaryzacja mięśniowa jest wystarczająca, aby utrzymać perfuzję podczas wysiłków siłowych. Profil wskazuje na dobrą adaptację do treningu siłowego."
        }
    }

    static func ridingStyleImpact(_ profile: PhysioOcclusionProfile) -> String {
        if profile.classification == "high" {
            return "STYL SIŁOWY (niska kadencja) jest niekorzystny. Przy każdym naciśnięciu na pedały zachodzi kompresja naczyń, co wymusza pracę w warunkach hipoksji lokalnej. Preferowany styl: KADENCYJNY (90-100 rpm), który rozkłada obciążenie w czasie i pozwala na ciągłą reperfuzję między skurczami."
        } else if profile.classification == "moderate" {
            return "Styl jazdy powinien być zróżnicowany. Na płaskim terenie preferuj wyższą kadencję (85-95 rpm), natomiast podczas wspinaczek krótkotrwałe momenty siłowe są akceptowalne. Unikaj długich odcinków w niskiej kadencji (<70 rpm) przy wysokich mocach."
        } else {
            return "Styl jazdy może być siłowy lub kadencyjny w zależności od preferencji. Niska okluzja oznacza, że możesz efektywnie generować moc zarówno przy wysokich momentach obrotowych (wspinaczki), jak i przy wysokiej kadencji (sprint). Wykorzystuj tę elastyczność taktycznie."
        }
    }

    static func trainingRecommendations(_ profile: PhysioOcclusionProfile) -> [String] {
        if profile.classification == "high" {
            return [
                "Priorytet: PRACA NAD KADENCJĄ - interwały 3x5min @ 95-100rpm w Z3-Z4",
                "Treningi submaksymalne z monitoringiem SmO₂ - utrzymuj SmO₂ >55%",
                "Single Leg Drills - poprawa efektywności pedalowania",
                "Unikaj: ciężkich przełożeń przy mocach >85% CP"
            ]
        } else if profile.classification == "moderate" {
            let torqueStr = profile.torqueAtMinus10 > 0 ? "\(Int(profile.torqueAtMinus10))" : "max"
            return [
                "Zróżnicowany trening: 60% kadencja / 40% siła",
                "Interwały FRC z rotacją kadencji (80-90-100 rpm)",
                "Wspinaczki siedzące z kontrolowanym momentem (<\(torqueStr)Nm)",
                "Ćwiczenia core - redukcja kompensacyjnych ruchów miednicy"
            ]
        } else {
            return [
                "Możliwość dalszej pracy siłowej - interwały Big Gear",
                "Treningi Strength Endurance: 4x10min @ 50-60rpm, Z3",
                "Wspinaczki stojące z wysokim momentem obrotowym",
                "Rozważ trening kolarski na bieżni z oporem (hill repeats)"
            ]
        }
    }

    public static func analyzeBiomechOcclusion(torque: [Double], smo2: [Double], cadence: [Double]? = nil) -> PhysioOcclusionProfile {
        var profile = PhysioOcclusionProfile()
        let n = min(torque.count, smo2.count)
        var torqueValid: [Double] = []
        var smo2Valid: [Double] = []
        for i in 0..<n {
            if torque[i] > 0 && smo2[i] > 10 && !torque[i].isNaN && !smo2[i].isNaN {
                torqueValid.append(torque[i])
                smo2Valid.append(smo2[i])
            }
        }
        if torqueValid.count < 30 {
            profile.mechanismDescription = "Niewystarczające dane do analizy okluzji."
            return profile
        }
        profile.dataPoints = torqueValid.count
        let q25Torque = PhysioMath.percentile(torqueValid, 25)
        var lowTorqueIdx: [Int] = []
        for i in 0..<torqueValid.count where torqueValid[i] < q25Torque {
            lowTorqueIdx.append(i)
        }
        if lowTorqueIdx.count > 5 {
            profile.smo2Baseline = PhysioMath.npMean(lowTorqueIdx.map { smo2Valid[$0] })
            profile.torqueAtBaseline = PhysioMath.npMean(lowTorqueIdx.map { torqueValid[$0] })
        } else {
            profile.smo2Baseline = PhysioMath.percentile(smo2Valid, 75)
            profile.torqueAtBaseline = PhysioMath.minValue(torqueValid)
        }
        if let lr = try? PhysioMath.linregress(torqueValid, smo2Valid) {
            profile.regressionSlope = lr.slope
            profile.regressionR2 = lr.r * lr.r
            let target10 = profile.smo2Baseline - 10
            let target20 = profile.smo2Baseline - 20
            if lr.slope != 0 {
                profile.torqueAtMinus10 = (target10 - lr.intercept) / lr.slope
                profile.torqueAtMinus20 = (target20 - lr.intercept) / lr.slope
            }
        }
        let deltaSmo2 = PhysioMath.maxValue(smo2Valid) - PhysioMath.minValue(smo2Valid)
        let deltaTorque = PhysioMath.maxValue(torqueValid) - PhysioMath.minValue(torqueValid)
        if deltaTorque > 0 {
            profile.occlusionIndex = abs(deltaSmo2) / deltaTorque
        }
        if profile.occlusionIndex < 0.15 {
            profile.classification = "low"
            profile.classificationColor = "#27AE60"
        } else if profile.occlusionIndex < 0.30 {
            profile.classification = "moderate"
            profile.classificationColor = "#F39C12"
        } else {
            profile.classification = "high"
            profile.classificationColor = "#E74C3C"
        }
        profile.mechanismDescription = mechanismDescription(profile)
        profile.ridingStyleImpact = ridingStyleImpact(profile)
        profile.trainingRecommendations = trainingRecommendations(profile)
        profile.confidence = min(1.0, profile.regressionR2 * (Double(profile.dataPoints) / 100.0))
        _ = cadence
        return profile
    }

    public static func minimalSafeCadence(power: Double, torqueThreshold: Double) -> Double {
        if torqueThreshold <= 0 || power <= 0 { return 0.0 }
        let cadenceRps = power / (2.0 * Double.pi * torqueThreshold)
        let cadenceRpm = cadenceRps * 60.0
        return max(0.0, cadenceRpm)
    }

    public static func calculatePowerZoneCadences(
        powerZones: [String: (Double, Double)],
        torqueAtMinus10: Double,
        torqueAtMinus20: Double
    ) -> [[String: Any]] {
        var results: [[String: Any]] = []
        for (zoneName, range) in powerZones {
            let powerMid = (range.0 + range.1) / 2.0
            let cadModerate = torqueAtMinus10 > 0 ? minimalSafeCadence(power: powerMid, torqueThreshold: torqueAtMinus10) : 0
            let cadCritical = torqueAtMinus20 > 0 ? minimalSafeCadence(power: powerMid, torqueThreshold: torqueAtMinus20) : 0
            let rangeStr: String
            if range.0 == floor(range.0) && range.1 == floor(range.1) {
                rangeStr = "\(Int(range.0))-\(Int(range.1)) W"
            } else {
                rangeStr = "\(range.0)-\(range.1) W"
            }
            results.append([
                "zone": zoneName,
                "power_range": rangeStr,
                "power_mid": powerMid,
                "cadence_safe": cadModerate > 0 ? "\(Int(PhysioMath.pyRound(cadModerate, 0)))" : "---",
                "cadence_critical": cadCritical > 0 ? "\(Int(PhysioMath.pyRound(cadCritical, 0)))" : "---"
            ])
        }
        return results
    }

    public static func formatOcclusionForReport(_ profile: PhysioOcclusionProfile) -> [String: Any] {
        var out: [String: Any] = [:]
        var m: [String: Any] = [:]
        m["occlusion_index"] = PhysioMath.pyRound(profile.occlusionIndex, 3)
        m["regression_slope"] = PhysioMath.pyRound(profile.regressionSlope, 4)
        m["regression_r2"] = PhysioMath.pyRound(profile.regressionR2, 3)
        m["smo2_baseline"] = PhysioMath.pyRound(profile.smo2Baseline, 1)
        m["torque_at_baseline"] = PhysioMath.pyRound(profile.torqueAtBaseline, 1)
        if profile.torqueAtMinus10 > 0 {
            m["torque_at_minus_10"] = PhysioMath.pyRound(profile.torqueAtMinus10, 1)
        } else {
            m["torque_at_minus_10"] = NSNull()
        }
        if profile.torqueAtMinus20 > 0 {
            m["torque_at_minus_20"] = PhysioMath.pyRound(profile.torqueAtMinus20, 1)
        } else {
            m["torque_at_minus_20"] = NSNull()
        }
        out["metrics"] = m
        let classification: [String: Any] = [
            "level": profile.classification,
            "color": profile.classificationColor,
            "thresholds": ["low": "<0.15", "moderate": "0.15-0.30", "high": ">0.30"]
        ]
        out["classification"] = classification
        let interpretation: [String: Any] = [
            "mechanism": profile.mechanismDescription,
            "riding_style": profile.ridingStyleImpact,
            "recommendations": profile.trainingRecommendations
        ]
        out["interpretation"] = interpretation
        let quality: [String: Any] = [
            "data_points": profile.dataPoints,
            "confidence": PhysioMath.pyRound(profile.confidence, 2)
        ]
        out["quality"] = quality
        return out
    }
}

public enum PhysioPlateau {

    static func parseDate(_ s: String) -> Date {
        let prefix = String(s.prefix(10))
        let fmt = DateFormatter()
        fmt.calendar = Calendar(identifier: .gregorian)
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = TimeZone(secondsFromGMT: 0)!
        fmt.dateFormat = "yyyy-MM-dd"
        if let d = fmt.date(from: prefix) { return d }
        return Date()
    }

    public static func detectPlateau(
        values: [Double],
        dates: [String],
        metricName: String = "",
        minDataPoints: Int = 4,
        significanceLevel: Double = 0.05,
        minPlateauWeeks: Double = 4.0
    ) -> PhysioPlateauResult {
        let n = values.count
        if n < minDataPoints {
            return PhysioPlateauResult(
                metricName: metricName,
                isPlateaued: false,
                plateauStartDate: nil,
                confidence: 0.0,
                weeksSinceChange: 0.0,
                rateCiLower: 0.0,
                rateCiUpper: 0.0,
                description: "Za mało danych do analizy"
            )
        }
        let dateObjs = dates.map { parseDate($0) }
        let firstDate = dateObjs[0]
        let days = dateObjs.map { Int(round($0.timeIntervalSince(firstDate) / 86400.0)) }
        let arrValues = values
        let arrDays = days.map { Double($0) }
        let lr = try? PhysioMath.linregress(arrDays, arrValues)
        let slope = lr?.slope ?? 0.0
        let pValue = lr?.p ?? 1.0
        let stdErr = lr?.stderr ?? 0.0
        let meanVal = PhysioMath.npMean(arrValues)
        let ratePctWeek = meanVal != 0 ? slope * 7.0 / meanVal * 100.0 : 0.0
        let nPts = arrDays.count
        let tCrit = nPts > 2 ? PhysioMath.tQuantile(0.975, df: Double(nPts - 2)) : 1.96
        let ciLower = meanVal != 0 ? (slope - tCrit * stdErr) * 7.0 / meanVal * 100.0 : 0.0
        let ciUpper = meanVal != 0 ? (slope + tCrit * stdErr) * 7.0 / meanVal * 100.0 : 0.0
        var isPlateau = ciLower <= 0 && 0 <= ciUpper && pValue > significanceLevel
        var plateauStart: String? = nil
        var weeksSince = 0.0
        if isPlateau && n >= 3 {
            for i in 0..<(n - 2) {
                let windowLR = try? PhysioMath.linregress(Array(arrDays[i..<(i + 3)]), Array(arrValues[i..<(i + 3)]))
                let windowSlope = windowLR?.slope ?? 0.0
                if windowSlope <= 0 {
                    let fmt = DateFormatter()
                    fmt.calendar = Calendar(identifier: .gregorian)
                    fmt.locale = Locale(identifier: "en_US_POSIX")
                    fmt.timeZone = TimeZone(secondsFromGMT: 0)!
                    fmt.dateFormat = "yyyy-MM-dd"
                    plateauStart = fmt.string(from: dateObjs[i])
                    let totalDays = dateObjs[n - 1].timeIntervalSince(dateObjs[i]) / 86400.0
                    weeksSince = totalDays / 7.0
                    break
                }
            }
        }
        if isPlateau && weeksSince < minPlateauWeeks {
            isPlateau = false
        }
        let confidence: Double
        if isPlateau && stdErr == 0 {
            // Zero variance (e.g. identical values): the slope is certainly flat.
            confidence = 1.0
        } else {
            confidence = max(0.0, 1.0 - pValue)
        }
        let desc: String
        if isPlateau {
            desc = String(format: "Plateau od %.0f tygodni (p=%.2f, CI: %.1f..%.1f%%/tydz)", weeksSince, pValue, ciLower, ciUpper)
        } else if ciLower > 0 {
            desc = String(format: "Trend wzrostowy (+%.1f%%/tydz, p=%.3f)", ratePctWeek, pValue)
        } else {
            desc = String(format: "Trend stabilny (%+.1f%%/tydz, p=%.3f)", ratePctWeek, pValue)
        }
        return PhysioPlateauResult(
            metricName: metricName,
            isPlateaued: isPlateau,
            plateauStartDate: plateauStart,
            confidence: confidence,
            weeksSinceChange: weeksSince,
            rateCiLower: ciLower,
            rateCiUpper: ciUpper,
            description: desc
        )
    }
}
