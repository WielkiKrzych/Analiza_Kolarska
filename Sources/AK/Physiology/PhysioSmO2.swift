import Foundation

public struct PhysioSmO2MinResult {
    public var smo2Min: Double?
    public var smo2MinPower: Double?
    public var smo2MinTime: Double?
    public var vo2maxEstMlkg: Double?
    public var confidence: String?
}

public struct PhysioSmO2ContextInterpretation {
    public var interpretation: String
    public var status: String
    public var avgSmo2: Double
    public var intervalType: String
    public var recoveryNote: String
}

public enum PhysioSmO2 {

    // MARK: - NumPy / SciPy NaN semantics

    /// numpy.argmax: returns the first NaN index when the array contains NaN,
    /// otherwise the first index of the maximum value.
    private static func numpyArgMax(_ a: [Double]) -> Int {
        guard !a.isEmpty else { return 0 }
        for i in 0..<a.count where a[i].isNaN { return i }
        var best = 0
        for i in 1..<a.count where a[i] > a[best] { best = i }
        return best
    }

    /// numpy.min on a slice: NaN propagates (any NaN yields NaN).
    private static func numpyMin(_ a: [Double]) -> Double {
        var result = Double.nan
        var seen = false
        for v in a {
            if v.isNaN { return Double.nan }
            if !seen || v < result {
                result = v
                seen = true
            }
        }
        return result
    }

    /// scipy.ndimage.uniform_filter1d (default mode='reflect', symmetric edge
    /// reflection and origin 0). SciPy's running sum propagates NaN to every
    /// output from the first window that touches a NaN onward.
    private static func scipyUniformFilter1D(_ input: [Double], size: Int) -> [Double] {
        let n = input.count
        if n == 0 || size <= 1 { return input }
        let half = size / 2
        var firstNaN: Int? = nil
        for i in 0..<n where input[i].isNaN {
            firstNaN = i
            break
        }
        var nanStart = n
        if let p = firstNaN {
            nanStart = max(0, p - (size - 1 - half))
        }
        func reflected(_ idx: Int) -> Double {
            var k = idx
            if n == 1 { return input[0] }
            while k < 0 || k >= n {
                if k < 0 { k = -k - 1 } else { k = 2 * n - 1 - k }
            }
            return input[k]
        }
        var out = [Double](repeating: Double.nan, count: n)
        for i in 0..<n {
            if i >= nanStart { continue }
            var s = 0.0
            let start = i - half
            for k in start..<(start + size) { s += reflected(k) }
            out[i] = s / Double(size)
        }
        return out
    }

    // MARK: - Metrics

    public static func detectFeldmannPhaseTransition(
        _ frame: PhysioFrame,
        smo2Col: String = "SmO2",
        powerCol: String = "watts",
        window: Int = 10
    ) -> (power: Double?, smo2: Double?) {
        guard let smo2 = frame.col(smo2Col), let power = frame.col(powerCol) else {
            return (nil, nil)
        }
        if smo2.count < window * 3 { return (nil, nil) }
        let smo2Smooth = scipyUniformFilter1D(smo2, size: window)
        let earlyCutoff = max(window * 2, smo2.count / 4)
        let earlySmo2 = Array(smo2Smooth.prefix(earlyCutoff))
        if earlySmo2.isEmpty { return (nil, nil) }
        let peakIdx = numpyArgMax(earlySmo2)
        if peakIdx >= smo2.count - window { return (nil, nil) }
        let postEnd = min(peakIdx + window * 2, smo2Smooth.count)
        let postPeak = Array(smo2Smooth[peakIdx..<postEnd])
        if postPeak.count < window { return (nil, nil) }
        let xs = (0..<postPeak.count).map { Double($0) }
        // numpy.polyfit returns NaN coefficients when the window contains NaN.
        let slopeAfterPeak: Double
        if postPeak.contains(where: { !$0.isFinite }) {
            slopeAfterPeak = Double.nan
        } else {
            slopeAfterPeak = PhysioMath.polyfit1(xs, postPeak)[0]
        }
        if slopeAfterPeak >= 0 { return (nil, nil) }
        let transitionPower = peakIdx < power.count ? power[peakIdx] : 0
        let transitionSmO2 = peakIdx < smo2.count ? smo2[peakIdx] : 0
        return (transitionPower, transitionSmO2)
    }

    public static func calculateSmo2Slope(
        _ frame: PhysioFrame,
        smo2Col: String = "SmO2",
        powerCol: String = "watts",
        minPower: Double = 100.0
    ) -> (slopePer100w: Double, rSquared: Double) {
        guard let smo2 = frame.col(smo2Col), let power = frame.col(powerCol) else {
            return (0.0, 0.0)
        }
        var xs: [Double] = []
        var ys: [Double] = []
        let n = min(smo2.count, power.count)
        for i in 0..<n where power[i] >= minPower {
            if !smo2[i].isNaN && !power[i].isNaN {
                xs.append(power[i])
                ys.append(smo2[i])
            }
        }
        if xs.count < 10 { return (0.0, 0.0) }
        guard let lr = try? PhysioMath.linregress(xs, ys) else { return (0.0, 0.0) }
        return (lr.slope * 100.0, lr.r * lr.r)
    }

    public static func calculateHalftimeReoxygenation(
        _ frame: PhysioFrame,
        smo2Col: String = "SmO2",
        timeCol: String = "seconds",
        powerCol: String = "watts",
        powerThreshold: Double = 50.0
    ) -> Double? {
        guard let smo2 = frame.col(smo2Col), let power = frame.col(powerCol) else {
            return nil
        }
        let n = frame.rowCount
        if n == 0 || power.isEmpty || smo2.isEmpty { return nil }
        let time: [Double]
        if let t = frame.col(timeCol), t.count >= n {
            time = Array(t.prefix(n))
        } else if let t = frame.col("time"), t.count >= n {
            time = Array(t.prefix(n))
        } else {
            time = (0..<n).map { Double($0) }
        }
        let peakIdx = numpyArgMax(Array(power.prefix(n)))
        if peakIdx >= n - 30 { return nil }
        if peakIdx == 0 { return nil }
        let rampValues = Array(smo2.prefix(peakIdx))
        let smo2MinDuringRamp = numpyMin(rampValues)
        if smo2MinDuringRamp.isNaN { return nil }
        let recoverySmo2 = Array(smo2[peakIdx..<min(n, smo2.count)])
        let recoveryTime = Array(time[peakIdx..<min(n, time.count)])
        if recoverySmo2.count < 30 { return nil }
        let drop = smo2[0] - smo2MinDuringRamp
        if drop <= 0 { return nil }
        let halfTarget = smo2MinDuringRamp + drop * 0.5
        for i in 0..<recoverySmo2.count {
            if recoverySmo2[i] >= halfTarget {
                return recoveryTime[i] - recoveryTime[0]
            }
        }
        return nil
    }

    public static func calculateHrCouplingIndex(
        _ frame: PhysioFrame,
        smo2Col: String = "SmO2",
        hrCol: String = "hr",
        window: Int = 30
    ) -> Double {
        guard let smo2 = frame.col(smo2Col), let hr = frame.col(hrCol) else {
            return 0.0
        }
        let smo2Smooth = PhysioMath.rollingMean(smo2, window: window, minPeriods: 1)
        let hrSmooth = PhysioMath.rollingMean(hr, window: window, minPeriods: 1)
        var xs: [Double] = []
        var ys: [Double] = []
        let n = min(smo2Smooth.count, hrSmooth.count)
        for i in 0..<n where !smo2Smooth[i].isNaN && !hrSmooth[i].isNaN {
            xs.append(smo2Smooth[i])
            ys.append(hrSmooth[i])
        }
        if xs.count < 30 { return 0.0 }
        return PhysioMath.pearson(xs, ys)
    }

    public static func calculateSmo2Drift(
        _ frame: PhysioFrame,
        smo2Col: String = "SmO2",
        powerCol: String = "watts",
        minPower: Double = 100.0
    ) -> Double {
        guard let smo2 = frame.col(smo2Col), let power = frame.col(powerCol) else {
            return 0.0
        }
        var filtered: [Double] = []
        let n = min(smo2.count, power.count)
        for i in 0..<n where power[i] > minPower {
            if !smo2[i].isNaN { filtered.append(smo2[i]) }
        }
        if filtered.count < 20 { return 0.0 }
        let mid = filtered.count / 2
        let firstHalf = PhysioMath.npMean(Array(filtered[0..<mid]))
        let secondHalf = PhysioMath.npMean(Array(filtered[mid...]))
        if firstHalf == 0 { return 0.0 }
        return (secondHalf - firstHalf) / firstHalf * 100.0
    }

    public static func calculateSmo2Min(
        _ frame: PhysioFrame,
        smo2Col: String,
        powerCol: String,
        timeCol: String
    ) -> PhysioSmO2MinResult? {
        if frame.rowCount == 0 || frame.col(smo2Col) == nil { return nil }
        let smo2Vals = frame.colOrEmpty(smo2Col)
        var validIndices: [Int] = []
        for i in 0..<min(smo2Vals.count, frame.rowCount) where !smo2Vals[i].isNaN {
            validIndices.append(i)
        }
        if validIndices.count < 10 { return nil }
        let minVal = validIndices.map { smo2Vals[$0] }.min()!
        let minIdx = validIndices.first { smo2Vals[$0] == minVal }!
        var result = PhysioSmO2MinResult()
        result.smo2Min = minVal
        if let power = frame.col(powerCol), minIdx < power.count {
            let pv = power[minIdx]
            result.smo2MinPower = pv.isNaN ? nil : pv
        }
        if let time = frame.col(timeCol), minIdx < time.count {
            let tv = time[minIdx]
            result.smo2MinTime = tv.isNaN ? nil : tv
        }
        if minVal >= 10 && minVal <= 80 {
            let est = 88.2 - 0.62 * minVal
            result.vo2maxEstMlkg = PhysioMath.pyRound(est, 1)
            if minVal >= 15 && minVal <= 55 {
                result.confidence = "medium"
            } else {
                result.confidence = "low"
            }
        }
        return result
    }

    // MARK: - Limiter classification

    public static let limiterThresholds: [String: Double] = [
        "slope_severe": -8.0,
        "slope_moderate": -4.0,
        "halftime_fast": 30.0,
        "halftime_slow": 90.0,
        "coupling_strong": -0.7,
        "coupling_weak": -0.3
    ]

    static func generateLimiterInterpretation(
        limiterType: String,
        slope: Double,
        halftime: Double?,
        coupling: Double
    ) -> String {
        let hi = (halftime != nil && halftime! != 0) ? halftime! : nil
        if limiterType == "local" {
            let base = "Ograniczenie obwodowe – kapilaryzacja mięśniowa"
            var detail = String(format: "SmO₂ spada o %.1f%%/100W – mięsień szybko wyczerpuje tlen lokalnie. ", abs(slope))
            if let h = hi, h > 60 {
                detail += String(format: "Powolna reoksygenacja (%.0fs) potwierdza słabą kapilaryzację. ", h)
            }
            if coupling > -0.5 {
                detail += "Niska korelacja z HR wskazuje na niezależność od układu centralnego. "
            }
            return "\(base)\n\(detail)"
        } else if limiterType == "central" {
            let base = "Ograniczenie centralne – rzut serca"
            var detail = String(format: "Silna korelacja SmO₂-HR (r=%.2f) wskazuje, że serce dyktuje dostawę tlenu. ", coupling)
            if abs(slope) < 4 {
                detail += String(format: "Umiarkowany spadek SmO₂ (%.1f%%/100W) potwierdza wystarczającą kapilaryzację. ", abs(slope))
            }
            if let h = hi, h < 45 {
                detail += String(format: "Szybka reoksygenacja (%.0fs) – mięśnie sprawnie odbierają tlen. ", h)
            }
            return "\(base)\n\(detail)"
        } else {
            let base = "Ograniczenie metaboliczne – dominacja glikolizy"
            var detail = String(format: "Profil mieszany: spadek SmO₂ %.1f%%/100W przy umiarkowanej korelacji z HR. Sugeruje wysoką produkcję mleczanu (VLaMax) jako główny czynnik.", abs(slope))
            if let h = hi, h > 45 && h < 90 {
                detail += String(format: " Umiarkowana reoksygenacja (%.0fs) potwierdza stres metaboliczny. ", h)
            }
            return "\(base)\n\(detail)"
        }
    }

    public static func classifySmo2Limiter(_ metrics: PhysioSmO2AdvancedMetrics) -> (limiterType: String, confidence: Double, interpretation: String) {
        var local = 0.0
        var central = 0.0
        var metabolic = 0.0
        let slope = metrics.slopePer100w
        let halftime = metrics.halftimeReoxySec
        let coupling = metrics.hrCouplingR
        let t = limiterThresholds

        if slope < t["slope_severe"]! {
            local += 3.0
            metabolic += 1.0
        } else if slope < t["slope_moderate"]! {
            local += 1.5
        } else {
            central += 1.0
        }

        if let h = halftime {
            if h > t["halftime_slow"]! {
                local += 2.0
            } else if h < t["halftime_fast"]! {
                central += 1.5
            } else {
                metabolic += 1.0
            }
        }

        if coupling < t["coupling_strong"]! {
            central += 2.5
        } else if coupling > t["coupling_weak"]! {
            local += 2.0
        } else {
            metabolic += 1.5
        }

        let sum = local + central + metabolic
        let total = sum == 0 ? 1.0 : sum
        var limiterType = "local"
        var maxScore = local
        if central > maxScore { limiterType = "central"; maxScore = central }
        if metabolic > maxScore { limiterType = "metabolic"; maxScore = metabolic }
        let confidence = maxScore / total
        let interpretation = generateLimiterInterpretation(limiterType: limiterType, slope: slope, halftime: halftime, coupling: coupling)
        return (limiterType, confidence, interpretation)
    }

    public static func getRecommendationsForLimiter(_ limiterType: String) -> [String] {
        let recommendations: [String: [String]] = [
            "local": [
                "SWEET SPOT: 2×20min @ 88-94% FTP, kadencja 85-95rpm — kapilaryzacja mięśniowa",
                "SIŁOWY POD LT1: 4×8min @ 50-60rpm, Z3 — poprawa perfuzji przy wysokim momencie",
                "Z2 CIĄGŁE: 3-4h @ 55-75% FTP — rozbudowa sieci kapilarnej i gęstości mitochondriów",
                "SmO₂ INTERWAŁY: 5×3min @ Z4 z monitoringiem SmO₂ — utrzymuj >50% w przerwie",
                "KADENCJA WYSOKA Z3: 3×10min @ 85-90% FTP, 95-105rpm — redukcja okluzji mechanicznej"
            ],
            "central": [
                "VO₂max INTERWAŁY: 5×4min @ 106-120% FTP, przerwa 3min, kadencja 90-100rpm",
                "TEMPO CIĄGŁE: 60-90min @ 80-90% FTP — podniesienie pojemności minutowej serca",
                "Z2 DŁUGIE: 4-5h @ 55-70% FTP — budowa objętości wyrzutowej (SV)",
                "TABATA ZMODYFIKOWANE: 8×40s @ 130% FTP / 20s recovery × 3 serie — stymulacja VO₂max",
                "PROGRESYWNE: start Z2 → finish Z4, 90min z ostatnimi 20min @ 90-95% FTP — adaptacja centralna"
            ],
            "metabolic": [
                "Z2 BARDZO DŁUGIE: 4-5h @ 60-70% FTP — przesunięcie fat/carb crossover w prawo",
                "FASTED RIDE: 1.5-2h @ 55-65% FTP na czczo (rano) — stymulacja oksydacji lipidów",
                "TEMPO POD LT1: 2×30min @ 75-85% FTP — poprawa clearance laktatanu",
                "Z2 Z FAT ADAPT: 3h @ 60-70% FTP z niskim carb intake (<30g/h) — trening metaboliczny",
                "DOUBLE DAY: rano 90min Z2 fasted + wieczór 60min Z2 normalnie — podwójny bodziec mitochondrialny"
            ]
        ]
        if let rec = recommendations[limiterType] { return rec }
        return [
            "TRENING ZRÓWNOWAŻONY: 2×Z2 (2-3h) + 1×tempo (2×15min @ Z3) + 1×interwały (4×4min @ Z4)/tydz.",
            "DIAGNOSTYKA LIMITERA: powtórz test rampowy z pełnym monitoringiem SmO₂/HR/VE",
            "Z2 BAZOWE: 3×2h @ 55-70% FTP — budowa fundamentu aerobowego",
            "MICRO-INTERWAŁY: 10×1min @ 100% FTP / 2min recovery — uniwersalny bodziec",
            "CROSS-TRENING: pływanie/bieg 2×/tydz. — rozwój ogólnej wydolności bez specyficznego obciążenia"
        ]
    }

    // MARK: - Main analysis

    public static func analyzeSmo2Advanced(
        _ frame: PhysioFrame,
        smo2Col: String = "SmO2",
        powerCol: String = "watts",
        hrCol: String = "hr",
        timeCol: String = "seconds"
    ) -> PhysioSmO2AdvancedMetrics {
        var metrics = PhysioSmO2AdvancedMetrics()
        if frame.col(smo2Col) == nil {
            metrics.dataQuality = "no_smo2"
            metrics.interpretation = "Brak danych SmO₂."
            return metrics
        }
        if frame.col(powerCol) == nil {
            metrics.dataQuality = "no_power"
            metrics.interpretation = "Brak danych mocy."
            return metrics
        }
        let slopeRes = calculateSmo2Slope(frame, smo2Col: smo2Col, powerCol: powerCol)
        metrics.slopePer100w = slopeRes.slopePer100w
        metrics.slopeR2 = slopeRes.rSquared
        metrics.halftimeReoxySec = calculateHalftimeReoxygenation(frame, smo2Col: smo2Col, timeCol: timeCol, powerCol: powerCol)
        metrics.hrCouplingR = calculateHrCouplingIndex(frame, smo2Col: smo2Col, hrCol: hrCol)
        let phase = detectFeldmannPhaseTransition(frame, smo2Col: smo2Col, powerCol: powerCol)
        metrics.phase1ToPhase2Power = phase.power
        metrics.phase1ToPhase2SmO2 = phase.smo2
        let cls = classifySmo2Limiter(metrics)
        metrics.limiterType = cls.limiterType
        metrics.limiterConfidence = cls.confidence
        metrics.interpretation = cls.interpretation
        metrics.recommendations = getRecommendationsForLimiter(cls.limiterType)
        metrics.dataQuality = metrics.slopeR2 > 0.3 ? "good" : "low"
        metrics.driftPct = calculateSmo2Drift(frame, smo2Col: smo2Col, powerCol: powerCol)
        if let minuteRes = calculateSmo2Min(frame, smo2Col: smo2Col, powerCol: powerCol, timeCol: timeCol) {
            metrics.smo2Min = minuteRes.smo2Min
            metrics.smo2MinPower = minuteRes.smo2MinPower
            metrics.smo2MinTime = minuteRes.smo2MinTime
            metrics.vo2maxEstMlkg = minuteRes.vo2maxEstMlkg
            metrics.smo2minConfidence = minuteRes.confidence ?? ""
        }
        return metrics
    }

    public static func formatSmo2MetricsForReport(_ metrics: PhysioSmO2AdvancedMetrics) -> [String: Any] {
        var out: [String: Any] = [:]
        out["slope_per_100w"] = PhysioMath.pyRound(metrics.slopePer100w, 2)
        if let h = metrics.halftimeReoxySec, h != 0 {
            out["halftime_reoxy_sec"] = PhysioMath.pyRound(h, 1)
        } else {
            out["halftime_reoxy_sec"] = NSNull()
        }
        out["hr_coupling_r"] = PhysioMath.pyRound(metrics.hrCouplingR, 3)
        out["drift_pct"] = PhysioMath.pyRound(metrics.driftPct, 2)
        out["limiter_type"] = metrics.limiterType
        out["limiter_confidence"] = PhysioMath.pyRound(metrics.limiterConfidence, 2)
        out["interpretation"] = metrics.interpretation
        out["recommendations"] = metrics.recommendations
        out["data_quality"] = metrics.dataQuality
        if let m = metrics.smo2Min {
            out["smo2_min"] = PhysioMath.pyRound(m, 1)
        } else {
            out["smo2_min"] = NSNull()
        }
        if let p = metrics.smo2MinPower { out["smo2_min_power"] = p } else { out["smo2_min_power"] = NSNull() }
        if let t = metrics.smo2MinTime { out["smo2_min_time"] = t } else { out["smo2_min_time"] = NSNull() }
        if let v = metrics.vo2maxEstMlkg { out["vo2max_est_mlkg"] = v } else { out["vo2max_est_mlkg"] = NSNull() }
        out["smo2min_confidence"] = metrics.smo2minConfidence
        return out
    }

    public static func interpretSmo2InContext(
        avgSmo2: Double,
        intervalType: String,
        durationSec: Double = 0,
        recoveryHalfTime: Double = 0
    ) -> PhysioSmO2ContextInterpretation {
        var interpretation = "Brak kontekstu"
        var status = "neutral"
        let intervalLower = intervalType.lowercased()

        if intervalLower.contains("sprint") {
            if avgSmo2 < 25 {
                interpretation = "Normalna rekrutacja anaerobowa — pełna desaturacja w sprincie"
                status = "normal"
            } else if avgSmo2 < 40 {
                interpretation = "Umiarkowana desaturacja — sprint submaksymalny"
                status = "info"
            } else {
                interpretation = "Niska desaturacja w sprincie — sprawdź kalibrację sensora lub pozycję"
                status = "warning"
            }
        } else if intervalLower.contains("vo2max") || intervalLower.contains("vo2") {
            if avgSmo2 >= 25 && avgSmo2 <= 45 {
                interpretation = "Optymalna desaturacja VO₂max — pełne obciążenie systemu tlenowego"
                status = "good"
            } else if avgSmo2 < 25 {
                interpretation = "Bardzo głęboka desaturacja — możliwe ograniczenie lokalne (kapilary/mitochondria)"
                status = "warning"
            } else {
                interpretation = "Płytka desaturacja VO₂max — intensywność może być za niska lub sensor niepoprawny"
                status = "info"
            }
        } else if intervalLower.contains("threshold") || intervalLower.contains("sweet") {
            if avgSmo2 >= 40 && avgSmo2 <= 60 {
                interpretation = "Optymalna strefa progowa — zbalansowane dostarczanie/wykorzystanie O₂"
                status = "good"
            } else if avgSmo2 < 40 {
                interpretation = "Głęboka desaturacja na progu — akumulacja mleczanu, ograniczenie peryferyjne"
                status = "warning"
            } else {
                interpretation = "Wysoka saturacja na progu — możliwy subprogowy wysiłek"
                status = "info"
            }
        } else if intervalLower.contains("endurance") || intervalLower.contains("tempo") || intervalLower.contains("z2") {
            if avgSmo2 >= 65 {
                interpretation = "Optymalna strefa Z2 — dobra efektywność tlenowa"
                status = "good"
            } else if avgSmo2 >= 50 {
                interpretation = "Umiarkowana desaturacja w Z2 — intensywność przy górnej granicy Z2"
                status = "info"
            } else {
                interpretation = "Niska saturacja w Z2 — intensywność zbyt wysoka lub ograniczenie peryferyjne"
                status = "warning"
            }
        } else {
            if avgSmo2 < 30 {
                interpretation = "Głęboka desaturacja — wysoka intensywność"
                status = "info"
            } else if avgSmo2 > 70 {
                interpretation = "Wysoka saturacja — niska intensywność lub odpoczynek"
                status = "normal"
            } else {
                interpretation = "Umiarkowana saturacja"
                status = "neutral"
            }
        }

        var recoveryNote = ""
        if recoveryHalfTime > 0 {
            if recoveryHalfTime < 15 {
                recoveryNote = "Szybka reoxygenacja (<15s) — dobra kapilaryzacja"
            } else if recoveryHalfTime < 30 {
                recoveryNote = "Normalna reoxygenacja (15-30s)"
            } else {
                recoveryNote = "Wolna reoxygenacja (>30s) — rozważ pracę nad bazą aerobową"
            }
        }
        return PhysioSmO2ContextInterpretation(
            interpretation: interpretation,
            status: status,
            avgSmo2: PhysioMath.pyRound(avgSmo2, 1),
            intervalType: intervalType,
            recoveryNote: recoveryNote
        )
    }
}
