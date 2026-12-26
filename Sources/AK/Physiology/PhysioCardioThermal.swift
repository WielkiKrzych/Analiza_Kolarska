import Foundation

public enum PhysioThermoregulation {

    static func generateThermoMechanism(_ profile: PhysioThermoProfile, cardiacDriftPct: Double?, efDropPct: Double?) -> String {
        let driftText: String
        if let d = cardiacDriftPct, d != 0, abs(d) > 5 {
            driftText = String(format: "Dryf HR: %.1f%%. ", abs(d))
        } else {
            driftText = ""
        }
        let efText: String
        if let e = efDropPct, e != 0, abs(e) > 5 {
            efText = String(format: "Spadek EF: %.1f%%. ", abs(e))
        } else {
            efText = ""
        }
        if profile.heatTolerance == "poor" {
            return String(
                format: "SLABA tolerancja cieplna. %@%@Tempo narastania temperatury (%.2f C/10min) lub koszt fizjologiczny przekracza prog bezpieczny. Mechanizm: redystrybucja krwi do skory konkuruje z dostawa O2 do miesni. Efektywnosc spadla drastycznie, ryzyko przegrzania wysokie. Dlugie jednostki (>90 min) nie sa bezpieczne bez chlodzenia.",
                driftText, efText, profile.deltaPer10min
            )
        } else if profile.heatTolerance == "moderate" {
            return String(
                format: "Umiarkowana tolerancja cieplna. %@%@Temperatura rosla w tempie %.2f C/10min. Uklad chlodzenia radzi sobie, ale istnieje margines do poprawy. Adaptacja cieplna nie jest pelna - rozważ trening w cieple.",
                driftText, efText, profile.deltaPer10min
            )
        } else {
            return String(
                format: "Dobra tolerancja cieplna. Tempo narastania temperatury (%.2f C/10min) miesci sie w normie. Uklad termoregulacji skutecznie balansuje miedzy chlodzeniem a perfuzja.",
                profile.deltaPer10min
            )
        }
    }

    static func generateHREfConnection(_ profile: PhysioThermoProfile, cardiacDriftPct: Double?, efDropPct: Double?) -> String {
        if profile.heatTolerance == "poor" {
            let actualDrift: String
            if let d = cardiacDriftPct, d != 0 {
                actualDrift = String(format: " (rzeczywisty dryf: %.1f%%)", abs(d))
            } else {
                actualDrift = ""
            }
            let actualEf: String
            if let e = efDropPct, e != 0 {
                actualEf = String(format: " Spadek EF: %.1f%%.", abs(e))
            } else {
                actualEf = ""
            }
            return "KRYTYCZNE polaczenie z dryfem HR\(actualDrift):\(actualEf) Wysoka temperatura wymusza redystrybucje krwi do skory. Serce musi pompowac wieksza objetosc krwi. To jest kardynalny syndrom przegrzania - ryzyko metabolicznego 'ugotowania' po 90 min."
        } else if profile.heatTolerance == "moderate" {
            return "Umiarkowany wplyw na HR/EF. Dryf tetna moze wystepowac, ale nie jest gwaltowny. Chlodzenie zewnetrzne (woda, wiatr) znaczaco zmniejszy obciazenie ukladu krazenia."
        } else {
            return "Minimalny wplyw na HR/EF. Adaptacja cieplna pozwala na efektywne odprowadzanie ciepla bez znaczacego obciazania ukladu krazenia. EF pozostaje stabilny."
        }
    }

    static func generateThermoRecommendations(_ profile: PhysioThermoProfile) -> [String] {
        if profile.heatTolerance == "poor" {
            return [
                "PRIORYTET: Trening w cieple (heat acclimation) - 10-14 dni, 60-90min @ Z2",
                "Strategie chlodzenia: pre-cooling (kamizelka lodowa), chlodzenie przemienne",
                "Nawodnienie: 500-800ml/h + elektrolity, pij PRZED pragnieniem",
                "Unikaj zawodow w temperaturze >28C do czasu adaptacji",
                "Obniz intensywnosc o 5-10% w ciepłe dni"
            ]
        } else if profile.heatTolerance == "moderate" {
            return [
                "Rozważ 5-7 dni treningu w cieple przed ważnymi zawodami",
                "Chlodzenie zewnetrzne: woda na glowa i kark co 15-20 min",
                "Nawodnienie: kontroluj wage przed/po treningu (max -2%)",
                "W cieple preferuj poranne lub wieczorne starty"
            ]
        } else {
            return [
                "Adaptacja cieplna wystarczajaca - mozesz startowac w ciepłe dni",
                "Utrzymuj nawodnienie na poziomie 400-600ml/h",
                "Kontynuuj okresowy trening w cieple (1x/tydzien) dla utrzymania adaptacji"
            ]
        }
    }

    public static func analyzeThermoregulation(
        coreTemp: [Double],
        timeSeconds: [Double],
        hr: [Double]? = nil,
        power: [Double]? = nil,
        hsi: [Double]? = nil,
        cardiacDriftPct: Double? = nil,
        efDropPct: Double? = nil
    ) -> PhysioThermoProfile {
        var profile = PhysioThermoProfile()
        let n = min(coreTemp.count, timeSeconds.count)
        var tempValid: [Double] = []
        var timeValid: [Double] = []
        var maskIdx: [Int] = []
        for i in 0..<n {
            let t = coreTemp[i]
            if !t.isNaN && t > 35 && t < 42 {
                tempValid.append(t)
                timeValid.append(timeSeconds[i])
                maskIdx.append(i)
            }
        }
        if tempValid.count < 30 {
            profile.mechanismDescription = "Niewystarczajace dane temperatury do analizy."
            return profile
        }
        profile.dataPoints = tempValid.count
        profile.maxCoreTemp = tempValid.max()!
        let baselineCount = min(60, tempValid.count)
        profile.minCoreTemp = PhysioMath.minValue(Array(tempValid.prefix(baselineCount)))
        profile.deltaCoreTemp = profile.maxCoreTemp - profile.minCoreTemp
        let durationMin = (timeValid[timeValid.count - 1] - timeValid[0]) / 60.0
        if durationMin > 0 {
            profile.deltaPer10min = (profile.deltaCoreTemp / durationMin) * 10.0
        }
        let timeMin = timeValid.map { ($0 - timeValid[0]) / 60.0 }
        if let idx = tempValid.firstIndex(where: { $0 >= 38.0 }) {
            profile.timeTo38_0 = timeMin[idx]
        }
        if let idx = tempValid.firstIndex(where: { $0 >= 38.5 }) {
            profile.timeTo38_5 = timeMin[idx]
        }
        if let hsiArr = hsi {
            var hsiValid: [Double]
            if hsiArr.count == coreTemp.count {
                hsiValid = maskIdx.map { hsiArr[$0] }
            } else {
                hsiValid = hsiArr
            }
            hsiValid = hsiValid.filter { !$0.isNaN }
            if !hsiValid.isEmpty {
                profile.peakHSI = hsiValid.max()!
                profile.meanHSI = PhysioMath.npMean(hsiValid)
            }
        }
        var toleranceScore = 0
        if profile.deltaPer10min >= 0.5 {
            toleranceScore += 2
        } else if profile.deltaPer10min >= 0.3 {
            toleranceScore += 1
        }
        if profile.peakHSI >= 8 {
            toleranceScore += 2
        } else if profile.peakHSI >= 6 {
            toleranceScore += 1
        }
        if let drift = cardiacDriftPct {
            let absDrift = abs(drift)
            if absDrift >= 15 { toleranceScore += 3 }
            else if absDrift >= 10 { toleranceScore += 2 }
            else if absDrift >= 6 { toleranceScore += 1 }
        }
        if let efDrop = efDropPct {
            let absEf = abs(efDrop)
            if absEf >= 20 { toleranceScore += 3 }
            else if absEf >= 12 { toleranceScore += 2 }
            else if absEf >= 6 { toleranceScore += 1 }
        }
        if toleranceScore >= 4 {
            profile.heatTolerance = "poor"
            profile.classificationColor = "#E74C3C"
        } else if toleranceScore >= 2 {
            profile.heatTolerance = "moderate"
            profile.classificationColor = "#F39C12"
        } else {
            profile.heatTolerance = "good"
            profile.classificationColor = "#27AE60"
        }
        profile.mechanismDescription = generateThermoMechanism(profile, cardiacDriftPct: cardiacDriftPct, efDropPct: efDropPct)
        profile.hrEfConnection = generateHREfConnection(profile, cardiacDriftPct: cardiacDriftPct, efDropPct: efDropPct)
        profile.recommendations = generateThermoRecommendations(profile)
        profile.confidence = min(1.0, Double(profile.dataPoints) / 500.0)
        _ = hr
        _ = power
        return profile
    }

    public static func formatThermoForReport(_ profile: PhysioThermoProfile) -> [String: Any] {
        var out: [String: Any] = [:]
        var metrics: [String: Any] = [:]
        metrics["max_core_temp"] = PhysioMath.pyRound(profile.maxCoreTemp, 2)
        metrics["min_core_temp"] = PhysioMath.pyRound(profile.minCoreTemp, 2)
        metrics["delta_core_temp"] = PhysioMath.pyRound(profile.deltaCoreTemp, 2)
        metrics["delta_per_10min"] = PhysioMath.pyRound(profile.deltaPer10min, 3)
        if let t = profile.timeTo38_0, t != 0 {
            metrics["time_to_38_0_min"] = PhysioMath.pyRound(t, 1)
        } else {
            metrics["time_to_38_0_min"] = NSNull()
        }
        if let t = profile.timeTo38_5, t != 0 {
            metrics["time_to_38_5_min"] = PhysioMath.pyRound(t, 1)
        } else {
            metrics["time_to_38_5_min"] = NSNull()
        }
        metrics["peak_hsi"] = PhysioMath.pyRound(profile.peakHSI, 2)
        metrics["mean_hsi"] = PhysioMath.pyRound(profile.meanHSI, 2)
        out["metrics"] = metrics
        let classification: [String: Any] = [
            "heat_tolerance": profile.heatTolerance,
            "color": profile.classificationColor,
            "thresholds": ["good": "<0.3 C/10min", "moderate": "0.3-0.5 C/10min", "poor": ">0.5 C/10min"]
        ]
        out["classification"] = classification
        let interpretation: [String: Any] = [
            "mechanism": profile.mechanismDescription,
            "hr_ef_connection": profile.hrEfConnection,
            "recommendations": profile.recommendations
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

public enum PhysioCardiacDrift {

    public static func calculateEfficiencyFactor(power: [Double], hr: [Double]) -> [Double] {
        var ef = [Double](repeating: Double.nan, count: min(power.count, hr.count))
        for i in 0..<ef.count where hr[i] > 50 {
            ef[i] = power[i] / hr[i]
        }
        return ef
    }

    static func classifyDriftType(_ profile: PhysioCardiacDriftProfile, coreTemp: [Double]?) -> String {
        var hasTempData = false
        if let ct = coreTemp {
            let valid = ct.filter { !$0.isNaN }.count
            hasTempData = valid > 30
        }
        let significantHRDrift = abs(profile.hrDriftPct) > 8
        let significantSmo2Drop = profile.smo2DriftPct < -8
        let significantTempSlope = abs(profile.efVsTempSlope) > 0.1
        if significantSmo2Drop && !significantHRDrift {
            return "metabolic"
        } else if hasTempData && significantTempSlope {
            return "thermal"
        } else if significantHRDrift && !significantSmo2Drop {
            return "cardiac"
        } else {
            return "mixed"
        }
    }

    static func generateDriftMechanism(_ profile: PhysioCardiacDriftProfile) -> String {
        let driftPct = abs(profile.deltaEfPct)
        let base: String
        let detail: String
        if profile.driftClassification == "minimal" {
            base = String(format: "MINIMALNY DRYF (%.1f%%)", driftPct)
            detail = "Efficiency Factor pozostaje stabilny przez cały test. Układ krążenia efektywnie dostarcza tlen bez przeciążenia. To wskazuje na dobrą ekonomię wysiłkową i adaptację treningową."
        } else if profile.driftClassification == "moderate" {
            base = String(format: "UMIARKOWANY DRYF (%.1f%%)", driftPct)
            if profile.driftType == "thermal" {
                detail = "Spadek EF jest skorelowany ze wzrostem temperatury głębokiej. Serce pompuje dodatkową krew do skóry (chłodzenie), co zmniejsza ilość tlenu dostarczanego do mięśni. Rozważ strategie chłodzenia."
            } else if profile.driftType == "metabolic" {
                detail = "SmO2 spada znacząco, wskazując na lokalne zmęczenie mięśniowe. Perfuzja obwodowa jest ograniczona niezależnie od HR. Priorytet: praca nad wytrzymałością mięśniową."
            } else {
                detail = "Dryf o złożonej etiologii (mieszany). Obserwujemy wpływ zarówno zmęczenia centralnego jak i obwodowego."
            }
        } else {
            base = String(format: "WYSOKI DRYF (%.1f%%)", driftPct)
            if profile.driftType == "thermal" {
                detail = String(
                    format: "KRYTYCZNY: Temperatura głęboka powoduje masywną redystrybucję krwi. EF spada o %.2f W/bpm na każdy °C wzrostu temperatury. Ryzyko przegrzania i dekompensacji krążeniowej jest wysokie. PRIORYTET: adaptacja cieplna i strategie chłodzenia.",
                    abs(profile.efVsTempSlope)
                )
            } else if profile.driftType == "metabolic" {
                detail = String(
                    format: "Znaczny dryf obwodowy. SmO2 spada o %.1f%%, wskazując na krytyczne ograniczenie perfuzji mięśniowej. Układ krążenia nie nadąża z dostawą tlenu do pracujących mięśni.",
                    abs(profile.smo2DriftPct)
                )
            } else {
                detail = String(
                    format: "Dryf kardiologiczny wskazuje na przeciążenie układu krążenia. HR rośnie o %.1f%% przy stałej mocy. Wymagana konsultacja z fizjologiem/kardiologiem.",
                    profile.hrDriftPct
                )
            }
        }
        return "\(base)\n\n\(detail)"
    }

    static func generateKeySignalsSummary(_ profile: PhysioCardiacDriftProfile) -> String {
        var signals: [String] = []
        if profile.deltaEfPct < -5 {
            signals.append(String(format: "EF ↓ %.1f%%", abs(profile.deltaEfPct)))
        } else if profile.deltaEfPct > 5 {
            signals.append(String(format: "EF ↑ %.1f%%", profile.deltaEfPct))
        } else {
            signals.append("EF stabilny")
        }
        if profile.hrDriftPct > 5 {
            signals.append(String(format: "HR ↑ %.1f%%", profile.hrDriftPct))
        }
        if profile.smo2DriftPct < -5 {
            signals.append(String(format: "SmO2 ↓ %.1f%%", abs(profile.smo2DriftPct)))
        }
        if profile.hsiPeak > 7 {
            signals.append(String(format: "HSI peak: %.1f", profile.hsiPeak))
        }
        return signals.joined(separator: " | ")
    }

    static func generateTrainingImplications(_ profile: PhysioCardiacDriftProfile) -> [String] {
        if profile.driftClassification == "minimal" {
            return [
                "Możesz utrzymać obecny plan treningowy",
                "Interwały do 20min w strefie Z4 są bezpieczne",
                "Monitoruj utrzymanie stabilności EF w kolejnych testach"
            ]
        } else if profile.driftClassification == "moderate" {
            if profile.driftType == "thermal" {
                return [
                    "SKRÓĆ INTERWAŁY do 10-15min w cieple",
                    "Stosuj chłodzenie: woda na głowę co 10-15min",
                    "Rozważ 5-7 dni adaptacji cieplnej",
                    "Obniż intensywność o 5% w temperaturze >25°C"
                ]
            } else if profile.driftType == "metabolic" {
                return [
                    "PRIORYTET: Treningi tempo 2x20min Z3",
                    "Praca nad wytrzymałością mięśniową (strength endurance)",
                    "Zwiększ kadencję o 5-10 rpm dla lepszej perfuzji"
                ]
            } else {
                return [
                    "Zredukuj długość interwałów o 20%",
                    "Zwiększ przerwy między powtórzeniami",
                    "Monitoruj HR i SmO2 podczas treningów"
                ]
            }
        } else {
            if profile.driftType == "thermal" {
                return [
                    "PILNE: Obniż intensywność o 10-15% w cieple",
                    "LIMIT: Interwały max 8-10min",
                    "Heat acclimation: 10-14 dni, 60min @ Z2 w 30°C",
                    "Pre-cooling przed zawodami (kamizelka lodowa)",
                    "Monitoruj EF w czasie rzeczywistym podczas długich wysiłków >2h",
                    "Stosuj pre-cooling przed zawodami w gorącu (kamizelka lodowa, zimny napój)"
                ]
            } else if profile.driftType == "metabolic" {
                return [
                    "PILNE: Redukcja intensywności o 10%",
                    "Mikrocykle recovery po każdych 2 tygodniach intensywnych",
                    "Sprawdź poziom żelaza i hemoglobiny",
                    "Rozważ suplementację B12 i żelaza"
                ]
            } else {
                return [
                    "KONSULTACJA LEKARSKA: wysoki dryf kardiologiczny",
                    "Obniż intensywność do Z2-Z3",
                    "EKG wysiłkowe rekomendowane",
                    "Max Interval: 5-8min do stabilizacji"
                ]
            }
        }
    }

    public static func analyzeCardiacDrift(
        power: [Double],
        hr: [Double],
        timeSeconds: [Double],
        coreTemp: [Double]? = nil,
        smo2: [Double]? = nil,
        hsi: [Double]? = nil
    ) -> PhysioCardiacDriftProfile {
        var profile = PhysioCardiacDriftProfile()
        let n = min(power.count, hr.count)
        var maskIdx: [Int] = []
        for i in 0..<n {
            if !power[i].isNaN && !hr[i].isNaN && hr[i] > 50 && power[i] > 50 {
                maskIdx.append(i)
            }
        }
        if maskIdx.count < 60 {
            profile.mechanismDescription = "Niewystarczające dane do analizy dryfu."
            return profile
        }
        let powerValid = maskIdx.map { power[$0] }
        let hrValid = maskIdx.map { hr[$0] }
        _ = timeSeconds
        profile.dataPoints = powerValid.count
        let ef = calculateEfficiencyFactor(power: powerValid, hr: hrValid)
        let efValid = ef.filter { !$0.isNaN }
        if efValid.count < 30 {
            profile.mechanismDescription = "Za mało danych EF do analizy."
            return profile
        }
        let nPoints = efValid.count
        let startWindow = min(60, nPoints / 4)
        let endWindow = min(60, nPoints / 4)
        profile.efStart = PhysioMath.npMean(Array(efValid.prefix(startWindow)))
        profile.efEnd = PhysioMath.npMean(Array(efValid.suffix(endWindow)))
        profile.deltaEfAbs = profile.efEnd - profile.efStart
        if profile.efStart > 0 {
            profile.deltaEfPct = ((profile.efEnd - profile.efStart) / profile.efStart) * 100.0
        }
        if let ct = coreTemp, ct.count >= n {
            let tempValid = maskIdx.map { ct[$0] }
            var efForTemp: [Double] = []
            var tempForEf: [Double] = []
            for i in 0..<tempValid.count {
                let tv = tempValid[i]
                if !tv.isNaN && tv > 35 && tv < 42 {
                    efForTemp.append(ef[i])
                    tempForEf.append(tv)
                }
            }
            if efForTemp.count > 30 {
                var validEf: [Double] = []
                var validTemp: [Double] = []
                for i in 0..<efForTemp.count where !efForTemp[i].isNaN {
                    validEf.append(efForTemp[i])
                    validTemp.append(tempForEf[i])
                }
                let uniqueTemps = Set(validTemp)
                if validEf.count > 20 && uniqueTemps.count > 1 {
                    if let lr = try? PhysioMath.linregress(validTemp, validEf) {
                        profile.efVsTempSlope = lr.slope
                        if lr.slope < 0 && profile.efStart > 0 {
                            let targetEf = profile.efStart * 0.9
                            profile.tempAt10pctDrop = (targetEf - lr.intercept) / lr.slope
                        }
                    }
                }
            }
        }
        if let hsiArr = hsi {
            let hsiValid = hsiArr.filter { !$0.isNaN }
            if let mx = hsiValid.max() {
                profile.hsiPeak = mx
            }
        }
        if let smo2Arr = smo2, smo2Arr.count >= n {
            let smo2Valid = maskIdx.map { smo2Arr[$0] }.filter { !$0.isNaN }
            if smo2Valid.count > 30 {
                let sStart = PhysioMath.npMean(Array(smo2Valid.prefix(startWindow)))
                let sEnd = PhysioMath.npMean(Array(smo2Valid.suffix(endWindow)))
                if sStart > 0 {
                    profile.smo2DriftPct = ((sEnd - sStart) / sStart) * 100.0
                }
            }
        }
        let hrStart = PhysioMath.npMean(Array(hrValid.prefix(startWindow)))
        let hrEnd = PhysioMath.npMean(Array(hrValid.suffix(endWindow)))
        if hrStart > 0 {
            profile.hrDriftPct = ((hrEnd - hrStart) / hrStart) * 100.0
        }
        let absDelta = abs(profile.deltaEfPct)
        if absDelta < 5 {
            profile.driftClassification = "minimal"
            profile.classificationColor = "#27AE60"
        } else if absDelta < 10 {
            profile.driftClassification = "moderate"
            profile.classificationColor = "#F39C12"
        } else {
            profile.driftClassification = "high"
            profile.classificationColor = "#E74C3C"
        }
        profile.driftType = classifyDriftType(profile, coreTemp: coreTemp)
        profile.mechanismDescription = generateDriftMechanism(profile)
        profile.keySignalsSummary = generateKeySignalsSummary(profile)
        profile.trainingImplications = generateTrainingImplications(profile)
        profile.confidence = min(1.0, Double(profile.dataPoints) / 500.0)
        return profile
    }

    public static func formatDriftForReport(_ profile: PhysioCardiacDriftProfile) -> [String: Any] {
        var out: [String: Any] = [:]
        var metrics: [String: Any] = [:]
        metrics["ef_start"] = PhysioMath.pyRound(profile.efStart, 3)
        metrics["ef_end"] = PhysioMath.pyRound(profile.efEnd, 3)
        metrics["delta_ef_abs"] = PhysioMath.pyRound(profile.deltaEfAbs, 3)
        metrics["delta_ef_pct"] = PhysioMath.pyRound(profile.deltaEfPct, 1)
        if profile.efVsTempSlope != 0 {
            metrics["ef_vs_temp_slope"] = PhysioMath.pyRound(profile.efVsTempSlope, 4)
        } else {
            metrics["ef_vs_temp_slope"] = NSNull()
        }
        if let t = profile.tempAt10pctDrop, t != 0 {
            metrics["temp_at_10pct_drop"] = PhysioMath.pyRound(t, 1)
        } else {
            metrics["temp_at_10pct_drop"] = NSNull()
        }
        out["metrics"] = metrics
        let keySignals: [String: Any] = [
            "hsi_peak": PhysioMath.pyRound(profile.hsiPeak, 1),
            "smo2_drift_pct": PhysioMath.pyRound(profile.smo2DriftPct, 1),
            "hr_drift_pct": PhysioMath.pyRound(profile.hrDriftPct, 1)
        ]
        out["key_signals"] = keySignals
        let classification: [String: Any] = [
            "drift_level": profile.driftClassification,
            "drift_type": profile.driftType,
            "color": profile.classificationColor,
            "thresholds": ["minimal": "<5%", "moderate": "5-10%", "high": ">10%"]
        ]
        out["classification"] = classification
        let interpretation: [String: Any] = [
            "mechanism": profile.mechanismDescription,
            "key_signals_summary": profile.keySignalsSummary,
            "training_implications": profile.trainingImplications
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

public enum PhysioCardioAdvanced {

    public static func calculatePulsePower(_ frame: PhysioFrame, powerCol: String = "watts", hrCol: String = "hr") -> (avg: Double, series: [Double]) {
        guard let power = frame.col(powerCol), let hr = frame.col(hrCol) else { return (0.0, []) }
        var pp: [Double] = []
        let n = min(power.count, hr.count)
        for i in 0..<n where power[i] > 50 && hr[i] > 80 {
            pp.append(power[i] / hr[i])
        }
        if pp.count < 10 { return (0.0, []) }
        return (PhysioMath.npMean(pp), pp)
    }

    public static func calculateEfficiencyFactor(_ frame: PhysioFrame, powerCol: String = "watts", hrCol: String = "hr") -> Double {
        guard let power = frame.col(powerCol), let hr = frame.col(hrCol) else { return 0.0 }
        var pVals: [Double] = []
        var hVals: [Double] = []
        let n = min(power.count, hr.count)
        for i in 0..<n where power[i] > 50 && hr[i] > 80 {
            pVals.append(power[i]); hVals.append(hr[i])
        }
        if pVals.count < 10 { return 0.0 }
        let avgPower = PhysioMath.npMean(pVals)
        let avgHR = PhysioMath.npMean(hVals)
        if avgHR > 0 { return avgPower / avgHR }
        return 0.0
    }

    public static func calculateHRDrift(_ frame: PhysioFrame, powerCol: String = "watts", hrCol: String = "hr", windowPct: Double = 0.5) -> Double {
        guard let power = frame.col(powerCol), let hr = frame.col(hrCol) else { return 0.0 }
        var pVals: [Double] = []
        var hVals: [Double] = []
        let n = min(power.count, hr.count)
        for i in 0..<n where power[i] > 100 {
            pVals.append(power[i]); hVals.append(hr[i])
        }
        if pVals.count < 20 { return 0.0 }
        let count = pVals.count
        let mid = Int(Double(count) * windowPct)
        if mid <= 0 || mid >= count { return 0.0 }
        let firstRatio = PhysioMath.npMean(Array(hVals[0..<mid])) / PhysioMath.npMean(Array(pVals[0..<mid]))
        let secondRatio = PhysioMath.npMean(Array(hVals[mid..<count])) / PhysioMath.npMean(Array(pVals[mid..<count]))
        if firstRatio > 0 {
            return ((secondRatio - firstRatio) / firstRatio) * 100.0
        }
        return 0.0
    }

    public static func calculateHRRecovery(_ frame: PhysioFrame, hrCol: String = "hr", powerCol: String = "watts", recoveryWindowSec: Int = 60) -> Double? {
        guard let hr = frame.col(hrCol), let power = frame.col(powerCol) else { return nil }
        let peakIdx = PhysioMath.argMax(power)
        if peakIdx >= hr.count { return nil }
        let peakHR = hr[peakIdx]
        let endIdx = min(frame.rowCount, peakIdx + recoveryWindowSec)
        if endIdx - peakIdx < 30 { return nil }
        let endHR = hr[endIdx - 1]
        let recovery = peakHR - endHR
        return recovery > 0 ? recovery : nil
    }

    public static func calculateCCI(_ frame: PhysioFrame, powerCol: String = "watts", hrCol: String = "hr", window: Int = 30) -> (avg: Double, bpWatts: Double?, bpHR: Double?, profile: [[String: Double]]) {
        guard let power = frame.col(powerCol), let hr = frame.col(hrCol) else { return (0.0, nil, nil, []) }
        var pVals: [Double] = []
        var hVals: [Double] = []
        let n = min(power.count, hr.count)
        for i in 0..<n where power[i] > 100 {
            pVals.append(power[i]); hVals.append(hr[i])
        }
        if pVals.count < 50 { return (0.0, nil, nil, []) }
        let powerSmooth = PhysioMath.rollingMean(pVals, window: window, minPeriods: 1)
        let hrSmooth = PhysioMath.rollingMean(hVals, window: window, minPeriods: 1)
        var cciPositions: [Int] = []
        var cciValues: [Double] = []
        let count = pVals.count
        if count > 1 {
            for i in 1..<count {
                let dHR = hrSmooth[i] - hrSmooth[i - 1]
                let dPower = powerSmooth[i] - powerSmooth[i - 1]
                if dPower == 0 || dPower.isNaN || dHR.isNaN { continue }
                let val = dHR / dPower
                if val.isFinite {
                    cciPositions.append(i)
                    cciValues.append(val)
                }
            }
        }
        if cciValues.count < 20 { return (0.0, nil, nil, []) }
        let avgCci = PhysioMath.npMean(cciValues)
        var profile: [[String: Double]] = []
        var i = 0
        while i < count {
            if i < powerSmooth.count && i < cciValues.count {
                profile.append([
                    "power": powerSmooth[i],
                    "hr": hrSmooth[i],
                    "cci": cciValues[i]
                ])
            }
            i += 10
        }
        let cciRolling = PhysioMath.rollingMean(cciValues, window: 20, minPeriods: 1)
        let threshold = avgCci * 1.5
        var bpWatts: Double? = nil
        var bpHR: Double? = nil
        for (idx, val) in cciRolling.enumerated() {
            if val > threshold {
                let pos = cciPositions[idx]
                bpWatts = powerSmooth[pos]
                bpHR = hrSmooth[pos]
                break
            }
        }
        return (avgCci, bpWatts, bpHR, profile)
    }

    static func generateCardioInterpretation(status: String, metrics: PhysioCardiovascularMetrics) -> String {
        let pp = metrics.pulsePower
        let ef = metrics.efficiencyFactor
        let drift = metrics.hrDriftPct
        let breakpoint = metrics.cciBreakpointWatts
        if status == "efficient" {
            let base = "EFFICIENT – Układ krążenia pracuje optymalnie"
            var detail = String(
                format: "Pulse Power %.2f W/bpm i EF %.2f wskazują na efektywne wykorzystanie rzutu serca. Cardiac Drift %.1f%% w normie. ",
                pp, ef, drift
            )
            if let bp = breakpoint, bp != 0 {
                detail += String(format: "Punkt załamania CCI przy %.0fW – to Twój próg efektywności krążeniowej.", bp)
            }
            return "\(base)\n\(detail)"
        } else if status == "compensating" {
            let base = "COMPENSATING – Serce kompensuje ograniczenia"
            var detail = String(
                format: "Umiarkowany Pulse Power (%.2f W/bpm) i Drift %.1f%% sugerują, że serce musi pracować ciężej, by utrzymać moc. ",
                pp, drift
            )
            if drift > 5 {
                detail += "Rozważ strategię nawadniania i chłodzenia. "
            }
            return "\(base)\n\(detail)"
        } else {
            let base = "DECOMPENSATING – Nieefektywność krążeniowa"
            let detail = String(
                format: "Niski Pulse Power (%.2f W/bpm) i wysoki Drift (%.1f%%) wskazują na narastający koszt sercowy. Priorytet: budowa bazy aerobowej i/lub adaptacja termiczna.",
                pp, drift
            )
            return "\(base)\n\(detail)"
        }
    }

    public static func classifyCardiovascularEfficiency(_ metrics: PhysioCardiovascularMetrics) -> (status: String, confidence: Double, interpretation: String) {
        var efficient = 0.0
        var compensating = 0.0
        var decompensating = 0.0
        let pp = metrics.pulsePower
        let ef = metrics.efficiencyFactor
        let drift = metrics.hrDriftPct
        let cci = metrics.cciAvg

        if pp > 2.0 {
            efficient += 2.0
        } else if pp > 1.5 {
            efficient += 1.0
            compensating += 0.5
        } else if pp > 1.0 {
            compensating += 1.5
        } else {
            decompensating += 2.0
        }
        if ef > 1.8 {
            efficient += 2.0
        } else if ef > 1.4 {
            efficient += 1.0
        } else if ef > 1.0 {
            compensating += 1.5
        } else {
            decompensating += 1.5
        }
        if drift < 3 {
            efficient += 2.0
        } else if drift < 5 {
            compensating += 1.5
        } else if drift < 8 {
            decompensating += 1.0
        } else {
            decompensating += 2.5
        }
        if cci < 0.15 {
            efficient += 1.5
        } else if cci < 0.25 {
            compensating += 1.0
        } else {
            decompensating += 1.5
        }
        let sum = efficient + compensating + decompensating
        let total = sum == 0 ? 1.0 : sum
        var status = "efficient"
        var maxScore = efficient
        if compensating > maxScore { status = "compensating"; maxScore = compensating }
        if decompensating > maxScore { status = "decompensating"; maxScore = decompensating }
        let confidence = maxScore / total
        let interpretation = generateCardioInterpretation(status: status, metrics: metrics)
        return (status, confidence, interpretation)
    }

    public static func generateCardioRecommendations(status: String, metrics: PhysioCardiovascularMetrics) -> [[String: String]] {
        if status == "efficient" {
            return [
                ["type": "TRENINGOWA", "action": "Utrzymanie treningu spolaryzowanego 80/20", "expected": "Stabilizacja PP i EF na obecnym poziomie", "risk": "low"],
                ["type": "PERFORMANCE", "action": "Można zwiększyć intensywność interwałów", "expected": "Wzrost PP o 5-10% w 4-6 tygodni", "risk": "low"]
            ]
        } else if status == "compensating" {
            return [
                ["type": "TRENINGOWA", "action": "Więcej objętości Z2 (3-4h sesje)", "expected": "Poprawa PP o 0.1-0.2 W/bpm", "risk": "low"],
                ["type": "ŚRODOWISKOWA", "action": "Nawadnianie 500-750ml/h + elektrolity", "expected": "Redukcja Drift o 2-3%", "risk": "low"],
                ["type": "RECOVERY", "action": "Dłuższe przerwy między sesjami intensywnymi", "expected": "Lepsza adaptacja sercowa", "risk": "low"]
            ]
        } else {
            return [
                ["type": "TRENINGOWA", "action": "Redukcja TSS o 20-30%, focus na Z2", "expected": "Spadek Drift poniżej 5%", "risk": "medium"],
                ["type": "ŚRODOWISKOWA", "action": "Adaptacja termiczna (10-14 dni w cieple)", "expected": "Spadek HR o 10-15 bpm w cieple", "risk": "medium"],
                ["type": "DIAGNOSTYCZNA", "action": "Rozważ badanie kardiologiczne (EKG, echo)", "expected": "Wykluczenie patologii", "risk": "high"]
            ]
        }
    }

    public static func analyzeCardiovascular(_ frame: PhysioFrame, powerCol: String = "watts", hrCol: String = "hr") -> PhysioCardiovascularMetrics {
        var metrics = PhysioCardiovascularMetrics()
        guard frame.col(hrCol) != nil else {
            metrics.interpretation = "Brak danych HR."
            return metrics
        }
        guard frame.col(powerCol) != nil else {
            metrics.interpretation = "Brak danych mocy."
            return metrics
        }
        metrics.pulsePower = calculatePulsePower(frame, powerCol: powerCol, hrCol: hrCol).avg
        metrics.efficiencyFactor = calculateEfficiencyFactor(frame, powerCol: powerCol, hrCol: hrCol)
        metrics.hrDriftPct = calculateHRDrift(frame, powerCol: powerCol, hrCol: hrCol)
        metrics.hrRecovery1min = calculateHRRecovery(frame, hrCol: hrCol, powerCol: powerCol)
        let cci = calculateCCI(frame, powerCol: powerCol, hrCol: hrCol)
        metrics.cciAvg = cci.avg
        metrics.cciBreakpointWatts = cci.bpWatts
        metrics.cciBreakpointHR = cci.bpHR
        metrics.cciProfile = cci.profile
        let cls = classifyCardiovascularEfficiency(metrics)
        metrics.efficiencyStatus = cls.status
        metrics.efficiencyConfidence = cls.confidence
        metrics.interpretation = cls.interpretation
        metrics.recommendations = generateCardioRecommendations(status: cls.status, metrics: metrics)
        return metrics
    }

    public static func formatCardioMetricsForReport(_ metrics: PhysioCardiovascularMetrics) -> [String: Any] {
        var out: [String: Any] = [:]
        out["pulse_power"] = PhysioMath.pyRound(metrics.pulsePower, 3)
        out["efficiency_factor"] = PhysioMath.pyRound(metrics.efficiencyFactor, 3)
        out["hr_drift_pct"] = PhysioMath.pyRound(metrics.hrDriftPct, 2)
        if let hr = metrics.hrRecovery1min, hr != 0 {
            out["hr_recovery_1min"] = PhysioMath.pyRound(hr, 0)
        } else {
            out["hr_recovery_1min"] = NSNull()
        }
        out["cci_avg"] = PhysioMath.pyRound(metrics.cciAvg, 4)
        if let bp = metrics.cciBreakpointWatts, bp != 0 {
            out["cci_breakpoint_watts"] = PhysioMath.pyRound(bp, 0)
        } else {
            out["cci_breakpoint_watts"] = NSNull()
        }
        if let bp = metrics.cciBreakpointHR, bp != 0 {
            out["cci_breakpoint_hr"] = PhysioMath.pyRound(bp, 0)
        } else {
            out["cci_breakpoint_hr"] = NSNull()
        }
        out["efficiency_status"] = metrics.efficiencyStatus
        out["efficiency_confidence"] = PhysioMath.pyRound(metrics.efficiencyConfidence, 2)
        out["interpretation"] = metrics.interpretation
        out["recommendations"] = metrics.recommendations
        out["cci_profile"] = Array(metrics.cciProfile.prefix(20))
        return out
    }
}
