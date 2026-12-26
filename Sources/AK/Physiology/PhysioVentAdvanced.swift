import Foundation

public enum PhysioVentAdvanced {

    public static func calculateVeMetrics(
        _ frame: PhysioFrame,
        veCol: String = "ve",
        powerCol: String = "watts"
    ) -> (veAvg: Double, veMax: Double, veSlopePer100w: Double) {
        let veCols = ["ve", "tymeventilation", "ventilation", "ve_lmin"]
        var veData: [Double]? = nil
        for col in veCols {
            if frame.has(col) {
                veData = frame.columns[col]
                break
            }
            if let v = frame.col(col) {
                veData = v
                break
            }
        }
        guard let ve = veData, let power = frame.col(powerCol) else {
            return (0.0, 0.0, 0.0)
        }
        var filteredVE: [Double] = []
        var filteredPower: [Double] = []
        let n = min(ve.count, power.count)
        for i in 0..<n where power[i] > 100 {
            filteredVE.append(ve[i])
            filteredPower.append(power[i])
        }
        if filteredVE.count < 20 { return (0.0, 0.0, 0.0) }
        let veAvg = PhysioMath.mean(filteredVE)
        let veMax = PhysioMath.maxValue(filteredVE)
        let uniquePower = Set(filteredPower.filter { !$0.isNaN })
        var veSlope = 0.0
        if uniquePower.count > 1, let lr = try? PhysioMath.linregress(filteredPower, filteredVE) {
            veSlope = lr.slope * 100.0
        }
        return (veAvg.isNaN ? 0 : veAvg, veMax.isNaN ? 0 : veMax, veSlope)
    }

    public static func calculateRrMetrics(
        _ frame: PhysioFrame,
        rrCol: String = "rr",
        powerCol: String = "watts"
    ) -> (rrAvg: Double, rrMax: Double) {
        let rrCols = [
            "rr", "resprate", "respiratory_rate", "breaths", "respiration_rate",
            "breathing_rate", "bf", "tymerespirationrate", "respirationrate",
            "tymebreathrate", "breathrate", "enhancedresprate", "enhanced_resp_rate"
        ]
        var rrData: [Double]? = nil
        for col in rrCols {
            let target = col.lowercased().replacingOccurrences(of: "_", with: "")
            if let match = frame.columns.keys.sorted().first(where: {
                $0.lowercased().replacingOccurrences(of: "_", with: "") == target
            }) {
                rrData = frame.columns[match]
                break
            }
        }
        guard let rr = rrData else { return (0.0, 0.0) }
        let powerOpt = frame.col(powerCol)
        var filteredRR: [Double] = []
        let n = rr.count
        if let power = powerOpt, power.count >= n {
            for i in 0..<n where power[i] > 100 {
                filteredRR.append(rr[i])
            }
        } else {
            filteredRR = rr
        }
        if filteredRR.count < 10 { return (0.0, 0.0) }
        return (PhysioMath.mean(filteredRR), PhysioMath.maxValue(filteredRR))
    }

    public static func calculateVeRrRatio(veAvg: Double, rrAvg: Double) -> Double {
        if rrAvg > 0 { return veAvg / rrAvg }
        return 0.0
    }

    static func resolveVeColumn(_ frame: PhysioFrame, _ veCol: String) -> [Double]? {
        if let v = frame.col(veCol) { return v }
        for col in ["ve", "tymeventilation", "ventilation"] {
            if let v = frame.col(col) { return v }
        }
        return nil
    }

    static func computeSegmentSlopes(power: [Double], veSmooth: [Double], segmentLen: Int = 20, step: Int = 10) -> [(Double, Double)] {
        let n = veSmooth.count
        var slopes: [(Double, Double)] = []
        if n <= segmentLen { return slopes }
        var i = 0
        while i < n - segmentLen {
            let end = min(i + segmentLen, min(power.count, veSmooth.count))
            let segPower = Array(power[i..<end])
            let segVE = Array(veSmooth[i..<end])
            if segPower.count > 5 && Set(segPower.filter { !$0.isNaN }).count > 1 {
                if let lr = try? PhysioMath.linregress(segPower, segVE) {
                    let pIdx = i + segmentLen / 2
                    if pIdx < power.count {
                        slopes.append((power[pIdx], lr.slope))
                    }
                }
            }
            i += step
        }
        return slopes
    }

    static func findSlopeBreakpoint(_ slopes: [(Double, Double)]) -> Double? {
        if slopes.count < 3 { return nil }
        let first3 = slopes.prefix(3).map { $0.1 }
        let baseline = PhysioMath.npMean(Array(first3))
        for (powerVal, slope) in slopes {
            if slope > baseline * 1.5 {
                return powerVal
            }
        }
        return nil
    }

    public static func findVeBreakpoint(
        _ frame: PhysioFrame,
        veCol: String = "ve",
        powerCol: String = "watts",
        window: Int = 30
    ) -> Double? {
        guard let veData = resolveVeColumn(frame, veCol), let powerAll = frame.col(powerCol) else {
            return nil
        }
        var power: [Double] = []
        var ve: [Double] = []
        let n = min(veData.count, powerAll.count)
        for i in 0..<n where powerAll[i] > 100 {
            power.append(powerAll[i])
            ve.append(veData[i])
        }
        if power.count < 50 { return nil }
        let veSmooth = PhysioMath.rollingMean(ve, window: window, minPeriods: 1)
        let slopes = computeSegmentSlopes(power: power, veSmooth: veSmooth)
        return findSlopeBreakpoint(slopes)
    }

    public static func classifyBreathingPattern(
        rrAvg: Double, rrMax: Double, veRrRatio: Double, veSlope: Double
    ) -> (pattern: String, description: String) {
        if rrMax > 50 && veRrRatio < 1.5 {
            return ("shallow", "Shallow/Panic Breathing – płytkie oddechy, niska objętość oddechowa")
        }
        if veSlope > 0.5 {
            return ("hyperventilation", "Hyperventilation – nadmierna kompensacja wentylacyjna")
        }
        if rrAvg < 35 && veRrRatio > 2.0 {
            return ("efficient", "Efficient Breathing – zrównoważony wzorzec oddechowy")
        }
        return ("mixed", "Mixed Pattern – profil oddechowy do optymalizacji")
    }

    static func generateVentInterpretation(status: String, metrics: PhysioVentilationMetrics) -> String {
        let veSlope = metrics.veSlope
        let rrMax = metrics.rrMax
        let veRr = metrics.veRrRatio
        let bp = metrics.veBreakpointWatts
        if status == "controlled" {
            let base = "CONTROLLED – Efektywna kontrola wentylacji"
            var detail = String(
                format: "Niski VE slope (%.2f L/min/100W) i umiarkowane RR max (%.0f/min) wskazują na dobrą tolerancję CO₂ i ekonomię oddechową. ",
                veSlope, rrMax
            )
            if let b = bp, b != 0 {
                detail += String(format: "Punkt załamania VE przy %.0fW potwierdza wysoką sprawność metaboliczną.", b)
            }
            return "\(base)\n\(detail)"
        } else if status == "compensatory" {
            let base = "COMPENSATORY – Oddech kompensuje stres metaboliczny"
            var detail = String(
                format: "Umiarkowany VE slope (%.2f) i RR max %.0f/min sugerują, że układ oddechowy działa blisko granicy efektywności. ",
                veSlope, rrMax
            )
            if veRr < 2.0 {
                detail += "Niska objętość oddechowa wymaga uwagi – może ograniczać saturację. "
            }
            return "\(base)\n\(detail)"
        } else {
            let base = "UNSTABLE – Dekompensacja wentylacyjna"
            let detail = String(
                format: "Wysoki VE slope (%.2f) i/lub RR max (%.0f) wskazują na niekontrolowany wzorzec oddechowy. Priorytet: trening tolerancji CO₂.",
                veSlope, rrMax
            )
            return "\(base)\n\(detail)"
        }
    }

    public static func classifyVentilatoryControl(_ metrics: PhysioVentilationMetrics) -> (status: String, confidence: Double, interpretation: String) {
        var controlled = 0.0
        var compensatory = 0.0
        var unstable = 0.0
        let veSlope = metrics.veSlope
        let rrAvg = metrics.rrAvg
        let rrMax = metrics.rrMax
        let veRr = metrics.veRrRatio
        let pattern = metrics.breathingPattern

        if veSlope < 0.25 {
            controlled += 2.0
        } else if veSlope < 0.4 {
            compensatory += 1.5
        } else {
            unstable += 2.0
        }
        if rrMax < 45 {
            controlled += 1.5
        } else if rrMax < 55 {
            compensatory += 1.0
        } else {
            unstable += 2.0
        }
        if veRr > 2.5 {
            controlled += 2.0
        } else if veRr > 1.5 {
            compensatory += 1.0
        } else {
            unstable += 1.5
        }
        if pattern == "efficient" {
            controlled += 1.0
        } else if pattern == "shallow" {
            unstable += 1.5
        } else if pattern == "hyperventilation" {
            compensatory += 1.5
        }
        let sum = controlled + compensatory + unstable
        let total = sum == 0 ? 1.0 : sum
        var status = "controlled"
        var maxScore = controlled
        if compensatory > maxScore { status = "compensatory"; maxScore = compensatory }
        if unstable > maxScore { status = "unstable"; maxScore = unstable }
        let confidence = maxScore / total
        let interpretation = generateVentInterpretation(status: status, metrics: metrics)
        return (status, confidence, interpretation)
    }

    public static func generateVentRecommendations(status: String, metrics: PhysioVentilationMetrics) -> [[String: String]] {
        if status == "controlled" {
            return [
                ["type": "PERFORMANCE", "action": "Utrzymanie obecnego treningu polaryzowanego", "expected": "Stabilny VE/RR ratio, brak zmian", "risk": "low"],
                ["type": "INTENSYWNOŚĆ", "action": "Można zwiększyć objętość interwałów VO₂max", "expected": "Poprawa VE peak o 5-10%", "risk": "low"]
            ]
        } else if status == "compensatory" {
            return [
                ["type": "TRENINGOWA", "action": "Tempo 2×20min z kontrolowanym oddechem", "expected": "Wzrost VE/RR o 0.3-0.5", "risk": "low"],
                ["type": "TECHNICZNA", "action": "Praca nad tolerancją CO₂ (box breathing)", "expected": "Spadek RR o 5-10/min przy tej samej mocy", "risk": "low"],
                ["type": "DIAGNOSTYKA", "action": "Kontrola spirometryczna (FEV1, FVC)", "expected": "Wykluczenie ograniczeń mechanicznych", "risk": "low"]
            ]
        } else {
            return [
                ["type": "PILNA", "action": "Redukcja intensywności o 15-20%", "expected": "Spadek RR max poniżej 50/min", "risk": "medium"],
                ["type": "TECHNICZNA", "action": "Nauka oddychania przeponowego pod wysiłkiem", "expected": "Wzrost TV, spadek RR", "risk": "low"],
                ["type": "MEDYCZNA", "action": "Konsultacja pulmonologiczna", "expected": "Wykluczenie EIB/astmy wysiłkowej", "risk": "high"]
            ]
        }
    }

    public static func analyzeVentilation(
        _ frame: PhysioFrame,
        veCol: String = "ve",
        rrCol: String = "rr",
        powerCol: String = "watts"
    ) -> PhysioVentilationMetrics {
        var metrics = PhysioVentilationMetrics()
        let veRes = calculateVeMetrics(frame, veCol: veCol, powerCol: powerCol)
        metrics.veAvg = veRes.veAvg
        metrics.veMax = veRes.veMax
        metrics.veSlope = veRes.veSlopePer100w
        let rrRes = calculateRrMetrics(frame, rrCol: rrCol, powerCol: powerCol)
        metrics.rrAvg = rrRes.rrAvg
        metrics.rrMax = rrRes.rrMax
        metrics.veRrRatio = calculateVeRrRatio(veAvg: metrics.veAvg, rrAvg: metrics.rrAvg)
        metrics.veBreakpointWatts = findVeBreakpoint(frame, veCol: veCol, powerCol: powerCol)
        let pattern = classifyBreathingPattern(
            rrAvg: metrics.rrAvg, rrMax: metrics.rrMax,
            veRrRatio: metrics.veRrRatio, veSlope: metrics.veSlope
        )
        metrics.breathingPattern = pattern.pattern
        let control = classifyVentilatoryControl(metrics)
        metrics.controlStatus = control.status
        metrics.controlConfidence = control.confidence
        metrics.interpretation = control.interpretation
        metrics.recommendations = generateVentRecommendations(status: control.status, metrics: metrics)

        let veCols = ["ve", "tymeventilation", "ventilation"]
        var chosenCol: String? = nil
        var veVals: [Double]? = nil
        for col in veCols {
            if frame.has(col) { chosenCol = col; veVals = frame.columns[col]; break }
            if let v = frame.col(col) { chosenCol = col; veVals = v; break }
        }
        if let col = chosenCol, let values = veVals {
            let powerOpt = frame.col(powerCol)
            var trueIndices: [Int] = []
            for i in 0..<frame.rowCount {
                if let p = powerOpt, i < p.count {
                    if p[i] > 50 { trueIndices.append(i) }
                } else {
                    trueIndices.append(i)
                }
            }
            var i = 0
            while i < trueIndices.count {
                let idx = trueIndices[i]
                var entry: [String: Double] = [:]
                if let p = powerOpt, idx < p.count {
                    entry["power"] = p[idx]
                } else {
                    entry["power"] = Double(i)
                }
                entry["ve"] = idx < values.count ? values[idx] : Double.nan
                metrics.veProfile.append(entry)
                i += 20
            }
            _ = col
        }
        return metrics
    }

    public static func formatVentMetricsForReport(_ metrics: PhysioVentilationMetrics) -> [String: Any] {
        var out: [String: Any] = [:]
        out["ve_avg"] = PhysioMath.pyRound(metrics.veAvg, 1)
        out["ve_max"] = PhysioMath.pyRound(metrics.veMax, 1)
        out["rr_avg"] = PhysioMath.pyRound(metrics.rrAvg, 1)
        out["rr_max"] = PhysioMath.pyRound(metrics.rrMax, 1)
        out["ve_rr_ratio"] = PhysioMath.pyRound(metrics.veRrRatio, 2)
        out["ve_slope"] = PhysioMath.pyRound(metrics.veSlope, 3)
        if let bp = metrics.veBreakpointWatts, bp != 0 {
            out["ve_breakpoint_watts"] = PhysioMath.pyRound(bp, 0)
        } else {
            out["ve_breakpoint_watts"] = NSNull()
        }
        out["breathing_pattern"] = metrics.breathingPattern
        out["control_status"] = metrics.controlStatus
        out["control_confidence"] = PhysioMath.pyRound(metrics.controlConfidence, 2)
        out["interpretation"] = metrics.interpretation
        out["recommendations"] = metrics.recommendations
        out["ve_profile"] = Array(metrics.veProfile.prefix(15))
        return out
    }
}
