import Foundation

public enum PhysioMetabolic {

    // MARK: - Step SmO2 thresholds (metabolic.py)

    public static func detectSmO2FromSteps(
        _ frame: PhysioFrame,
        stepRange: PhysioStepTestRange?,
        smo2Column: String = "smo2",
        powerColumn: String = "watts",
        hrColumn: String = "hr",
        timeColumn: String = "time",
        smo2T1SlopeThreshold: Double = -0.01,
        smo2T2SlopeThreshold: Double = -0.02
    ) -> PhysioStepSmO2Result {
        var result = PhysioStepSmO2Result()
        result.notes.append("⚠️ SmO₂ = sygnał LOKALNY - potwierdzaj z VT z wentylacji")

        guard let sr = stepRange, sr.isValid, sr.steps.count >= 3 else {
            result.notes.append("Insufficient steps for SmO2 detection (need > 2)")
            return result
        }
        guard let smo2 = frame.col(smo2Column) else {
            result.notes.append("Missing SmO2 column: \(smo2Column)")
            return result
        }
        let time = frame.colOrEmpty(timeColumn)
        let power = frame.colOrEmpty(powerColumn)
        let hr = frame.col(hrColumn)
        let hasHR = hr != nil

        var allSteps: [PhysioStepSmO2AnalysisRow] = []
        for step in sr.steps.dropFirst() {
            var idx: [Int] = []
            for i in 0..<frame.rowCount {
                let tv = i < time.count ? time[i] : Double.nan
                if tv >= step.startTime && tv < step.endTime { idx.append(i) }
            }
            if idx.count < 10 { continue }
            let tVals = idx.map { $0 < time.count ? time[$0] : Double.nan }
            let sVals = idx.map { $0 < smo2.count ? smo2[$0] : Double.nan }
            let pVals = idx.map { $0 < power.count ? power[$0] : Double.nan }
            let hVals = hr.map { arr in idx.map { $0 < arr.count ? arr[$0] : Double.nan } }
            let slope = PhysioVentilatory.safeCalculateSlope(tVals, sVals).slope
            allSteps.append(PhysioStepSmO2AnalysisRow(
                stepNumber: step.stepNumber,
                startTime: PhysioMath.minValue(tVals),
                endTime: PhysioMath.maxValue(tVals),
                avgPower: PhysioMath.pyRound(PhysioMath.mean(pVals), 0),
                avgHR: hasHR ? PhysioMath.pyRound(PhysioMath.mean(hVals ?? []), 0) : nil,
                avgSmO2: PhysioMath.pyRound(PhysioMath.mean(sVals), 1),
                slope: PhysioMath.pyRound(slope, 5),
                isT1: false,
                isT2: false,
                isSkipped: false
            ))
        }

        if allSteps.count < 5 {
            result.notes.append("Too few steps for curvature-based detection (need >= 5)")
            result.stepAnalysis = allSteps
            return result
        }

        let powers = allSteps.map { $0.avgPower }
        let smo2s = allSteps.map { $0.avgSmO2 }

        let len = smo2s.count
        let windowLength = min(5, len % 2 == 1 ? len : len - 1)
        let smo2sSmooth: [Double]
        if windowLength >= 3 {
            smo2sSmooth = PhysioMath.savgolFilter(smo2s, windowLength: windowLength, polyorder: 2)
        } else {
            smo2sSmooth = smo2s
        }

        let dSmo2 = PhysioMath.gradient(smo2sSmooth, powers)
        let ddSmo2 = PhysioMath.gradient(dSmo2, powers)

        var lt1Idx = -1
        var lt2Idx = -1
        let curvatureThresholdLT1 = -0.0005
        let curvatureThresholdLT2 = -0.001

        struct Candidate {
            var idx: Int
            var curvature: Double
            var power: Double
        }
        var candidatesLT1: [Candidate] = []
        var candidatesLT2: [Candidate] = []

        if allSteps.count > 4 {
            for i in 2..<(allSteps.count - 2) {
                if ddSmo2[i] < ddSmo2[i - 1] && ddSmo2[i] < ddSmo2[i + 1] {
                    if ddSmo2[i] < curvatureThresholdLT1 && dSmo2[i] < -0.005 {
                        candidatesLT1.append(Candidate(idx: i, curvature: ddSmo2[i], power: powers[i]))
                    }
                }
            }
        }
        candidatesLT1.sort { $0.curvature < $1.curvature }

        if !candidatesLT1.isEmpty {
            lt1Idx = candidatesLT1[0].idx
            allSteps[lt1Idx].isT1 = true
            let lowerStepIdx = max(0, lt1Idx - 1)
            let lowerPower = allSteps[lowerStepIdx].avgPower
            let upperPower = allSteps[lt1Idx].avgPower
            let centralPower = lowerPower * 0.3 + upperPower * 0.7
            let curvatureStrength = abs(ddSmo2[lt1Idx])
            let slopeConfidence = min(0.3, curvatureStrength * 100)
            let rangeWidth = upperPower - lowerPower
            let stabilityConfidence = max(0.0, 0.2 - rangeWidth / 100.0)
            let totalConfidence = min(0.6, 0.1 + slopeConfidence + stabilityConfidence)
            let lowerHR = allSteps[lowerStepIdx].avgHR
            let upperHR = allSteps[lt1Idx].avgHR
            let centralHR: Double?
            if PhysioStepDetection.truthy(lowerHR) && PhysioStepDetection.truthy(upperHR) {
                centralHR = (lowerHR ?? 0) * 0.3 + (upperHR ?? 0) * 0.7
            } else {
                centralHR = upperHR
            }
            let lowerSmO2 = allSteps[lowerStepIdx].avgSmO2
            let upperSmO2 = allSteps[lt1Idx].avgSmO2
            let centralSmO2 = lowerSmO2 * 0.3 + upperSmO2 * 0.7
            result.smo2_1Zone = PhysioTransitionZone(
                rangeWatts: (lowerPower, upperPower),
                rangeHR: (PhysioStepDetection.truthy(lowerHR) && PhysioStepDetection.truthy(upperHR)) ? (lowerHR!, upperHR!) : nil,
                confidence: totalConfidence,
                stabilityScore: stabilityConfidence > 0 ? stabilityConfidence / 0.2 : 0.5,
                method: "smo2_curvature_v2",
                description: "SmO₂ LT1 zone Steps \(allSteps[lowerStepIdx].stepNumber)-\(allSteps[lt1Idx].stepNumber) (LOCAL, curvature-based)",
                detectionSources: ["SmO2"],
                variabilityWatts: rangeWidth
            )
            result.smo2_1Watts = PhysioMath.pyRound(centralPower, 0)
            result.smo2_1HR = (centralHR != nil && centralHR != 0) ? PhysioMath.pyRound(centralHR!, 0) : nil
            result.smo2_1StepNumber = allSteps[lt1Idx].stepNumber
            result.smo2_1Slope = dSmo2[lt1Idx]
            result.smo2_1Value = PhysioMath.pyRound(centralSmO2, 1)
            let note = String(
                format: "LT1 (SmO2) zone: %.0f–%.0f W (central: %.0f W, curvature: %.6f, confidence: %.2f)",
                lowerPower, upperPower, centralPower, ddSmo2[lt1Idx], totalConfidence
            )
            result.notes.append(note)
        }

        if lt1Idx != -1 && allSteps.count > lt1Idx + 4 {
            for i in (lt1Idx + 2)..<(allSteps.count - 2) {
                if ddSmo2[i] < ddSmo2[i - 1] && ddSmo2[i] < ddSmo2[i + 1] {
                    if ddSmo2[i] < curvatureThresholdLT2 && dSmo2[i] < -0.01 {
                        if powers[i] > powers[lt1Idx] + 20 {
                            candidatesLT2.append(Candidate(idx: i, curvature: ddSmo2[i], power: powers[i]))
                        }
                    }
                }
            }
            candidatesLT2.sort { $0.curvature < $1.curvature }
            if !candidatesLT2.isEmpty {
                lt2Idx = candidatesLT2[0].idx
                allSteps[lt2Idx].isT2 = true
                let lowerStepIdx = max(0, lt2Idx - 1)
                let lowerPower = allSteps[lowerStepIdx].avgPower
                let upperPower = allSteps[lt2Idx].avgPower
                let centralPower = lowerPower * 0.3 + upperPower * 0.7
                let curvatureStrength = abs(ddSmo2[lt2Idx])
                let slopeConfidence = min(0.3, curvatureStrength * 100)
                let rangeWidth = upperPower - lowerPower
                let stabilityConfidence = max(0.0, 0.2 - rangeWidth / 100.0)
                let totalConfidence = min(0.6, 0.1 + slopeConfidence + stabilityConfidence)
                let lowerHR = allSteps[lowerStepIdx].avgHR
                let upperHR = allSteps[lt2Idx].avgHR
                let centralHR: Double?
                if PhysioStepDetection.truthy(lowerHR) && PhysioStepDetection.truthy(upperHR) {
                    centralHR = (lowerHR ?? 0) * 0.3 + (upperHR ?? 0) * 0.7
                } else {
                    centralHR = upperHR
                }
                let lowerSmO2 = allSteps[lowerStepIdx].avgSmO2
                let upperSmO2 = allSteps[lt2Idx].avgSmO2
                let centralSmO2 = lowerSmO2 * 0.3 + upperSmO2 * 0.7
                result.smo2_2Zone = PhysioTransitionZone(
                    rangeWatts: (lowerPower, upperPower),
                    rangeHR: (PhysioStepDetection.truthy(lowerHR) && PhysioStepDetection.truthy(upperHR)) ? (lowerHR!, upperHR!) : nil,
                    confidence: totalConfidence,
                    stabilityScore: stabilityConfidence > 0 ? stabilityConfidence / 0.2 : 0.5,
                    method: "smo2_curvature_v2",
                    description: "SmO₂ LT2 zone Steps \(allSteps[lowerStepIdx].stepNumber)-\(allSteps[lt2Idx].stepNumber) (LOCAL, curvature-based)",
                    detectionSources: ["SmO2"],
                    variabilityWatts: rangeWidth
                )
                result.smo2_2Watts = PhysioMath.pyRound(centralPower, 0)
                result.smo2_2HR = (centralHR != nil && centralHR != 0) ? PhysioMath.pyRound(centralHR!, 0) : nil
                result.smo2_2StepNumber = allSteps[lt2Idx].stepNumber
                result.smo2_2Slope = dSmo2[lt2Idx]
                result.smo2_2Value = PhysioMath.pyRound(centralSmO2, 1)
                let note = String(
                    format: "LT2 (SmO2) zone: %.0f–%.0f W (central: %.0f W, curvature: %.6f, confidence: %.2f)",
                    lowerPower, upperPower, centralPower, ddSmo2[lt2Idx], totalConfidence
                )
                result.notes.append(note)
            }
        }
        result.stepAnalysis = allSteps
        return result
    }

    // MARK: - Metabolic engine (metabolic_engine.py)

    public static func estimateVlamax(cpWatts: Double, wPrimeKj: Double, pmaxWatts: Double, weightKg: Double = 75.0) -> Double {
        if pmaxWatts <= 0 || cpWatts <= 0 { return 0.0 }
        let anaerobicReserve = pmaxWatts - cpWatts
        let wPrimeFactor = wPrimeKj / 20.0
        let vlamax = 0.3 + (anaerobicReserve / pmaxWatts) * 0.5 + (wPrimeFactor - 1.0) * 0.1
        return max(0.2, min(1.0, vlamax))
    }

    public static func calculateVo2maxVlamaxRatio(vo2max: Double, vlamax: Double) -> Double {
        if vlamax <= 0 || vo2max <= 0 { return 0.0 }
        return vo2max / vlamax
    }

    public static func classifyPhenotype(vo2max: Double, vlamax: Double, anaerobicReservePct: Double) -> String {
        if vo2max <= 0 { return "unknown" }
        if vo2max >= 65 && vlamax < 0.4 { return "diesel" }
        if vo2max >= 60 && vlamax >= 0.4 && vlamax < 0.6 { return "allrounder" }
        if anaerobicReservePct > 0.5 && vlamax >= 0.6 { return "sprinter" }
        if vo2max >= 50 && vo2max < 65 && vlamax >= 0.5 { return "puncher" }
        return "allrounder"
    }

    public static func diagnoseLimiter(
        vo2max: Double,
        vlamax: Double,
        cpWatts: Double,
        weightKg: Double
    ) -> (limiter: String, confidence: Double, interpretation: String) {
        if vo2max <= 0 {
            return ("unknown", 0.0, "Brak danych VO₂max – nie można określić limitera.")
        }
        let ratio = vlamax > 0 ? vo2max / vlamax : 0.0
        let cpPerKg = weightKg > 0 ? cpWatts / weightKg : 0.0
        var scoresAerobic = 0.0
        var scoresGlycolytic = 0.0
        var scoresMixed = 0.0

        if vo2max < 50 {
            scoresAerobic += 3.0
        } else if vo2max < 60 {
            scoresAerobic += 1.5
            scoresMixed += 1.0
        } else {
            scoresGlycolytic += 1.0
        }

        if vlamax > 0.6 {
            scoresGlycolytic += 2.5
            scoresAerobic += 0.5
        } else if vlamax > 0.45 {
            scoresMixed += 2.0
        } else {
            scoresAerobic += 1.0
        }

        if ratio < 100 {
            scoresGlycolytic += 1.5
        } else if ratio > 150 {
            scoresAerobic += 1.5
        } else {
            scoresMixed += 1.5
        }
        _ = cpPerKg

        let total = max(scoresAerobic + scoresGlycolytic + scoresMixed, 1.0)
        var limiter = "aerobic"
        var maxScore = scoresAerobic
        if scoresGlycolytic > maxScore {
            limiter = "glycolytic"
            maxScore = scoresGlycolytic
        }
        if scoresMixed > maxScore {
            limiter = "mixed"
            maxScore = scoresMixed
        }
        let confidence = maxScore / total

        let interp: String
        if limiter == "aerobic" {
            interp = String(
                format: "Niska pojemność tlenowa (VO₂max: %.0f) ogranicza wydolność. Priorytet: budowa bazy aerobowej i interwały VO₂max.",
                vo2max
            )
        } else if limiter == "glycolytic" {
            interp = String(
                format: "Wysoka glikoliza (VLaMax: %.2f) obniża efektywność tlenową. Priorytet: długie jazdy Z2 na obniżenie VLaMax.",
                vlamax
            )
        } else {
            interp = "Zbalansowany profil metaboliczny. Priorytet: utrzymanie proporcji przy podnoszeniu obu parametrów."
        }
        return (limiter, confidence, interp)
    }

    public static func determineAdaptationTarget(limiter: String, phenotype: String) -> (target: String, strategyDescription: String) {
        if limiter == "aerobic" {
            return ("increase_vo2max", "ZWIĘKSZ VO₂max\nGłówny cel: podniesienie pułapu tlenowego przez interwały VO₂max i budowę bazy aerobowej. Spodziewany wzrost CP o 3-5%.")
        } else if limiter == "glycolytic" {
            return ("lower_vlamax", "OBNIŻ VLaMax\nGłówny cel: redukcja produkcji mleczanu przez długie sesje Z2 i treningi na czczo. Spodziewany wzrost FatMax o 15-25W.")
        } else {
            return ("maintain_balance", "UTRZYMAJ BALANS\nGłówny cel: proporcjonalna poprawa obu systemów. Polaryzacja 80/20 z akcentem na jakość interwałów.")
        }
    }

    public static func generateTrainingBlock(profile: PhysioMetabolicProfile, weeks: Int = 6) -> PhysioTrainingBlock {
        var block = PhysioTrainingBlock()
        block.durationWeeks = weeks
        let target = profile.adaptationTarget
        let cp = profile.cpWatts
        func r(_ x: Double) -> String { "\(Int(x))" }

        if target == "increase_vo2max" {
            block.name = "VO₂max Development Block"
            block.primaryFocus = "Podniesienie pułapu tlenowego"
            var s1 = PhysioTrainingSession()
            s1.name = "VO₂max Intervals"
            s1.powerRange = "\(r(cp * 1.06))-\(r(cp * 1.20))W"
            s1.duration = "4-6 × 4min @ 4min rest"
            s1.adaptationGoal = "Wzrost rzutu serca i pojemności minutowej"
            s1.expectedSmo2 = "Spadek do 30-40% w interwale, recovery >60%"
            s1.expectedHR = "92-100% HRmax"
            s1.expectedVE = "Blisko VE max (>120 L/min)"
            s1.failureCriteria = "Niemożność utrzymania mocy w 3+ interwałach"
            s1.frequency = "2×/tydzień"
            var s2 = PhysioTrainingSession()
            s2.name = "Tempo Long"
            s2.powerRange = "\(r(cp * 0.80))-\(r(cp * 0.88))W"
            s2.duration = "60-90min ciągłe"
            s2.adaptationGoal = "Gęstość mitochondriów, kapilaryzacja"
            s2.expectedSmo2 = "Stabilne 55-65%"
            s2.expectedHR = "78-85% HRmax"
            s2.expectedVE = "60-80 L/min, stabilne"
            s2.failureCriteria = "HR Drift >8% lub spadek mocy"
            s2.frequency = "1×/tydzień"
            var s3 = PhysioTrainingSession()
            s3.name = "Endurance Base"
            s3.powerRange = "\(r(cp * 0.55))-\(r(cp * 0.70))W"
            s3.duration = "3-4h"
            s3.adaptationGoal = "Objętość tlenowa, FatMax"
            s3.expectedSmo2 = ">65%, stabilne"
            s3.expectedHR = "65-75% HRmax"
            s3.expectedVE = "40-60 L/min"
            s3.failureCriteria = "Głód, spadek mocy >10%"
            s3.frequency = "1-2×/tydzień"
            block.sessions = [s1, s2, s3]
            block.kpiProgress = [
                "HR przy CP spada o 3-5 bpm",
                "SmO₂ baseline wzrasta o 2-3%",
                "VE/VO₂ spada (lepsza ekonomia)",
                "Ramp test: wyższy peak power"
            ]
            block.kpiRegress = [
                "HRV spada >15% przez 3+ dni",
                "HR spoczynkowe wzrasta >8 bpm",
                "Niemożność ukończenia interwałów",
                "Przewlekłe zmęczenie nóg"
            ]
        } else if target == "lower_vlamax" {
            block.name = "VLaMax Reduction Block"
            block.primaryFocus = "Optymalizacja metabolizmu tłuszczowego"
            var s1 = PhysioTrainingSession()
            s1.name = "Fasted Z2"
            s1.powerRange = "\(r(cp * 0.55))-\(r(cp * 0.68))W"
            s1.duration = "2-3h na czczo"
            s1.adaptationGoal = "Obniżenie VLaMax, wzrost FatMax"
            s1.expectedSmo2 = ">70%, stabilne"
            s1.expectedHR = "65-72% HRmax"
            s1.expectedVE = "35-50 L/min"
            s1.failureCriteria = "Hipoglikemia, drżenie rąk"
            s1.frequency = "2×/tydzień"
            var s2 = PhysioTrainingSession()
            s2.name = "Sub-LT1 Long"
            s2.powerRange = "\(r(cp * 0.60))-\(r(cp * 0.72))W"
            s2.duration = "4-5h"
            s2.adaptationGoal = "Maksymalna objętość bez aktywacji glikolizy"
            s2.expectedSmo2 = ">65%"
            s2.expectedHR = "68-76% HRmax"
            s2.expectedVE = "45-60 L/min"
            s2.failureCriteria = "Lactate >2.0 mmol/L"
            s2.frequency = "1×/tydzień (weekend)"
            var s3 = PhysioTrainingSession()
            s3.name = "Strength Endurance"
            s3.powerRange = "\(r(cp * 0.65))-\(r(cp * 0.75))W @ 50-60rpm"
            s3.duration = "4 × 10min"
            s3.adaptationGoal = "Rekrutacja włókien, adaptacja nerwowo-mięśniowa"
            s3.expectedSmo2 = "55-65%"
            s3.expectedHR = "75-82% HRmax"
            s3.expectedVE = "50-70 L/min"
            s3.failureCriteria = "Ból kolan, spadek kadencji"
            s3.frequency = "1×/tydzień"
            block.sessions = [s1, s2, s3]
            block.kpiProgress = [
                "FatMax przesuwa się w prawo o 10-20W",
                "RER przy Z2 spada <0.85",
                "SmO₂ przy LT1 wzrasta",
                "Lactate przy CP spada"
            ]
            block.kpiRegress = [
                "Utrata mocy w sprintach >10%",
                "Uczucie 'płaskich nóg' w interwałach",
                "Spadek masy ciała >2% (niezamierzony)",
                "Anemia (sprawdź ferrytynę)"
            ]
        } else {
            block.name = "Polarized Maintenance Block"
            block.primaryFocus = "Zbalansowany rozwój obu systemów"
            var s1 = PhysioTrainingSession()
            s1.name = "Threshold Intervals"
            s1.powerRange = "\(r(cp * 0.95))-\(r(cp * 1.02))W"
            s1.duration = "3-4 × 8-12min"
            s1.adaptationGoal = "Podniesienie progu, tolerancja mleczanu"
            s1.expectedSmo2 = "45-55%"
            s1.expectedHR = "88-94% HRmax"
            s1.expectedVE = "90-110 L/min"
            s1.failureCriteria = "Spadek mocy >5% w serii"
            s1.frequency = "1×/tydzień"
            var s2 = PhysioTrainingSession()
            s2.name = "VO₂max Touch"
            s2.powerRange = "\(r(cp * 1.10))-\(r(cp * 1.18))W"
            s2.duration = "5 × 3min"
            s2.adaptationGoal = "Utrzymanie pułapu tlenowego"
            s2.expectedSmo2 = "35-45%"
            s2.expectedHR = "93-98% HRmax"
            s2.expectedVE = ">110 L/min"
            s2.failureCriteria = "Niemożność recovery między seriami"
            s2.frequency = "1×/tydzień"
            var s3 = PhysioTrainingSession()
            s3.name = "Long Endurance"
            s3.powerRange = "\(r(cp * 0.55))-\(r(cp * 0.70))W"
            s3.duration = "3-4h"
            s3.adaptationGoal = "Utrzymanie bazy tlenowej"
            s3.expectedSmo2 = ">65%"
            s3.expectedHR = "65-75% HRmax"
            s3.expectedVE = "40-55 L/min"
            s3.failureCriteria = "Znaczący HR drift >7%"
            s3.frequency = "1-2×/tydzień"
            block.sessions = [s1, s2, s3]
            block.kpiProgress = [
                "CP wzrasta o 2-3%",
                "Peak power w rampie stabilny lub rosnący",
                "HRV stabilne lub rosnące",
                "SmO₂ recovery poprawia się"
            ]
            block.kpiRegress = [
                "Plateau CP przez 4+ tygodnie",
                "Spadek peak power w sprintach",
                "Rosnące zmęczenie subiektywne",
                "Zaburzenia snu"
            ]
        }
        return block
    }

    public static func analyzeMetabolicEngine(
        vo2max: Double = 0.0,
        vo2maxSource: String = "unknown",
        vo2maxConfidence: Double = 0.0,
        cpWatts: Double = 0.0,
        wPrimeKj: Double = 15.0,
        pmaxWatts: Double = 0.0,
        weightKg: Double = 75.0,
        ftpWatts: Double = 0.0
    ) -> PhysioMetabolicStrategy {
        var strategy = PhysioMetabolicStrategy()
        var profile = strategy.profile
        profile.vo2max = vo2max
        profile.vo2maxSource = vo2maxSource
        profile.vo2maxConfidence = vo2maxConfidence
        profile.cpWatts = cpWatts
        profile.ftpWatts = ftpWatts != 0 ? ftpWatts : cpWatts
        profile.wPrimeKj = wPrimeKj
        profile.vlamax = estimateVlamax(cpWatts: cpWatts, wPrimeKj: wPrimeKj, pmaxWatts: pmaxWatts, weightKg: weightKg)
        profile.vo2maxVlamaxRatio = calculateVo2maxVlamaxRatio(vo2max: vo2max, vlamax: profile.vlamax)
        profile.anaerobicReservePct = cpWatts > 0 ? (pmaxWatts - cpWatts) / cpWatts : 0
        profile.phenotype = classifyPhenotype(vo2max: vo2max, vlamax: profile.vlamax, anaerobicReservePct: profile.anaerobicReservePct)
        let lim = diagnoseLimiter(vo2max: vo2max, vlamax: profile.vlamax, cpWatts: cpWatts, weightKg: weightKg)
        profile.limiter = lim.limiter
        profile.limiterConfidence = lim.confidence
        let target = determineAdaptationTarget(limiter: lim.limiter, phenotype: profile.phenotype)
        profile.adaptationTarget = target.target
        profile.strategyInterpretation = target.strategyDescription
        strategy.profile = profile
        strategy.trainingBlock = generateTrainingBlock(profile: profile)
        return strategy
    }

    // MARK: - Canonical physiology (canonical_physio.py)

    public static func calculateVo2maxACSM(powerWatts: Double, weightKg: Double) -> Double {
        if powerWatts <= 0 || weightKg <= 0 { return 0.0 }
        return 16.61 + 8.87 * (powerWatts / weightKg)
    }

    public static func best5minPower(_ powerData: [Double]) -> Double {
        if powerData.count < 300 { return Double.nan }
        // pandas rolling(300).mean() requires 300 non-NaN values in the window
        var best = Double.nan
        var sum = 0.0
        var nanCount = 0
        for i in 0..<powerData.count {
            let v = powerData[i]
            if v.isNaN { nanCount += 1 } else { sum += v }
            if i >= 300 {
                let old = powerData[i - 300]
                if old.isNaN { nanCount -= 1 } else { sum -= old }
            }
            if i >= 299 && nanCount == 0 {
                let m = sum / 300.0
                if best.isNaN || m > best { best = m }
            }
        }
        return best
    }

    public static let vo2maxSourcePriority: [String: Double] = [
        "lab_measured": 1.0,
        "field_cpet": 0.95,
        "ramp_test_peak": 0.85,
        "intervals_api": 0.80,
        "acsm_5min": 0.70,
        "acsm_cp": 0.50,
        "user_input": 0.60,
        "estimated": 0.40,
        "none": 0.0
    ]

    public static func selectCanonicalVo2max(candidates: [(String, Double)], weightKg: Double = 75.0) -> PhysioCanonicalMetric {
        var metric = PhysioCanonicalMetric()
        var alternatives: [(String, Double)] = []
        func setAlt(_ key: String, _ value: Double) {
            if let idx = alternatives.firstIndex(where: { $0.0 == key }) {
                alternatives[idx].1 = value
            } else {
                alternatives.append((key, value))
            }
        }
        for (source, value) in candidates {
            if value <= 0 { continue }
            if source == "mmp_5min" {
                let vo2 = calculateVo2maxACSM(powerWatts: value, weightKg: weightKg)
                setAlt("acsm_5min", vo2)
            } else if source == "cp_watts" {
                let est5 = value * 1.05
                let vo2 = calculateVo2maxACSM(powerWatts: est5, weightKg: weightKg)
                setAlt("acsm_cp", vo2)
            } else {
                setAlt(source, value)
            }
        }
        if alternatives.isEmpty { return metric }
        var bestSource: String? = nil
        var bestPriority = -1.0
        for (source, _) in alternatives {
            let priority = vo2maxSourcePriority[source] ?? 0.3
            if priority > bestPriority {
                bestPriority = priority
                bestSource = source
            }
        }
        if let bs = bestSource, let val = alternatives.first(where: { $0.0 == bs })?.1 {
            metric.value = val
            metric.source = bs
            metric.confidence = bestPriority
            var alts: [String: Double] = [:]
            for (k, v) in alternatives where k != bs { alts[k] = v }
            metric.alternatives = alts
        }
        return metric
    }

    static func nestedDict(_ data: [String: Any], _ key: String) -> [String: Any] {
        return (data[key] as? [String: Any]) ?? [:]
    }

    static func number(_ dict: [String: Any], _ key: String, _ defaultValue: Double = 0.0) -> Double {
        if let d = dict[key] as? Double { return d }
        if let i = dict[key] as? Int { return Double(i) }
        if let n = dict[key] as? NSNumber { return n.doubleValue }
        return defaultValue
    }

    public static func buildCanonicalPhysiology(
        data: [String: Any],
        timeSeries: [String: [Double]]? = nil
    ) -> PhysioCanonicalPhysiology {
        var physio = PhysioCanonicalPhysiology()
        let metadata = nestedDict(data, "metadata")
        let athlete = nestedDict(data, "athlete")
        let cpModel = nestedDict(data, "cp_model")
        let thresholds = nestedDict(data, "thresholds")
        let metrics = nestedDict(data, "metrics")
        let userInput = nestedDict(data, "user_input")

        var weight = number(metadata, "athlete_weight_kg", 0)
        if weight == 0 {
            weight = number(athlete, "weight_kg", 75)
        }
        var weightMetric = PhysioCanonicalMetric()
        weightMetric.value = weight == 0 ? 75.0 : weight
        weightMetric.source = weight != 0 ? "metadata" : "default"
        weightMetric.confidence = weight != 0 ? 0.95 : 0.3
        physio.weightKg = weightMetric
        let weightKg = physio.weightKg.value

        let cp = number(cpModel, "cp_watts", 0)
        if cp != 0 {
            var m = PhysioCanonicalMetric()
            m.value = cp; m.source = "cp_model"; m.confidence = 0.85
            physio.cpWatts = m
        }
        let ftp = number(thresholds, "ftp_watts", 0)
        if ftp != 0 {
            var m = PhysioCanonicalMetric()
            m.value = ftp; m.source = "thresholds"; m.confidence = 0.80
            physio.ftpWatts = m
        } else if cp != 0 {
            var m = PhysioCanonicalMetric()
            m.value = cp; m.source = "derived_from_cp"; m.confidence = 0.70
            physio.ftpWatts = m
        }
        let wPrimeJ = number(cpModel, "w_prime_joules", 0)
        if wPrimeJ != 0 {
            var m = PhysioCanonicalMetric()
            m.value = wPrimeJ / 1000.0; m.source = "cp_model"; m.confidence = 0.80
            physio.wPrimeKj = m
        }
        var pmax = number(metadata, "pmax_watts", 0)
        if pmax == 0, let ts = timeSeries, let powerData = ts["power_watts"], !powerData.isEmpty {
            let maxVal = PhysioMath.maxValue(powerData)
            if !maxVal.isNaN { pmax = maxVal }
        }
        if pmax != 0 {
            var m = PhysioCanonicalMetric()
            m.value = pmax; m.source = "peak_power"; m.confidence = 0.90
            physio.pmaxWatts = m
        }

        var candidates: [(String, Double)] = []
        let directVo2 = number(metrics, "vo2max", 0)
        if directVo2 > 0 { candidates.append(("acsm_5min", directVo2)) }
        let apiVo2 = number(athlete, "vo2max", 0)
        if apiVo2 > 0 { candidates.append(("intervals_api", apiVo2)) }
        let userVo2 = number(userInput, "vo2max", 0)
        if userVo2 > 0 { candidates.append(("user_input", userVo2)) }
        if !candidates.contains(where: { $0.0 == "acsm_5min" }), let ts = timeSeries, weightKg > 0 {
            let powerData = ts["power_watts"] ?? []
            if powerData.count >= 300 {
                let mmp = best5minPower(powerData)
                if !mmp.isNaN && mmp > 0 {
                    candidates.append(("mmp_5min", mmp))
                }
            }
        }
        if cp > 0 { candidates.append(("cp_watts", cp)) }
        physio.vo2max = selectCanonicalVo2max(candidates: candidates, weightKg: weightKg)

        if physio.vo2max.isValid(), let ts = timeSeries, weightKg > 0 {
            let powerData = ts["power_watts"] ?? []
            if powerData.count >= 300 {
                let tsMMP5 = best5minPower(powerData)
                if !tsMMP5.isNaN && tsMMP5 > 0 {
                    let tsVo2max = calculateVo2maxACSM(powerWatts: tsMMP5, weightKg: weightKg)
                    let divergence = abs(physio.vo2max.value - tsVo2max)
                    if divergence > 5 {
                        physio.vo2max.alternatives["time_series_estimate"] = PhysioMath.pyRound(tsVo2max, 2)
                    }
                }
            }
        }

        if cp > 0 && pmax > 0 {
            let anaerobicReserve = pmax - cp
            let wPrimeKj = physio.wPrimeKj.value != 0 ? physio.wPrimeKj.value : 15.0
            let wPrimeFactor = wPrimeKj / 20.0
            var vlamax = 0.3 + (anaerobicReserve / pmax) * 0.5 + (wPrimeFactor - 1.0) * 0.1
            vlamax = max(0.2, min(1.0, vlamax))
            var m = PhysioCanonicalMetric()
            m.value = vlamax; m.source = "estimated_from_power"; m.confidence = 0.50
            physio.vlamax = m
        }
        return physio
    }

    /// canonical_physio.py:format_canonical_for_report
    public static func formatCanonicalForReport(_ physio: PhysioCanonicalPhysiology) -> [String: Any] {
        var canonical: [String: Any] = [:]
        canonical["vo2max"] = physio.vo2max.toDict()
        canonical["vlamax"] = physio.vlamax.toDict()
        canonical["cp_watts"] = physio.cpWatts.toDict()
        canonical["ftp_watts"] = physio.ftpWatts.toDict()
        canonical["weight_kg"] = physio.weightKg.toDict()
        canonical["pmax_watts"] = physio.pmaxWatts.toDict()
        canonical["w_prime_kj"] = physio.wPrimeKj.toDict()
        var summary: [String: Any] = [:]
        if physio.vo2max.isValid() { summary["vo2max"] = physio.vo2max.value } else { summary["vo2max"] = NSNull() }
        summary["vo2max_source"] = physio.vo2max.source
        if physio.vlamax.isValid() { summary["vlamax"] = physio.vlamax.value } else { summary["vlamax"] = NSNull() }
        if physio.cpWatts.isValid() { summary["cp_watts"] = physio.cpWatts.value } else { summary["cp_watts"] = NSNull() }
        summary["weight_kg"] = physio.weightKg.value
        return ["canonical_physiology": canonical, "summary": summary]
    }

    /// metabolic_engine.py:format_metabolic_strategy_for_report
    public static func formatMetabolicStrategyForReport(_ strategy: PhysioMetabolicStrategy) -> [String: Any] {
        let profile = strategy.profile
        let block = strategy.trainingBlock
        var profileOut: [String: Any] = [:]
        if profile.vo2max > 0 {
            profileOut["vo2max"] = PhysioMath.pyRound(profile.vo2max, 1)
        } else {
            profileOut["vo2max"] = NSNull()
        }
        profileOut["vo2max_source"] = profile.vo2maxSource
        profileOut["vo2max_confidence"] = PhysioMath.pyRound(profile.vo2maxConfidence, 2)
        profileOut["vlamax"] = PhysioMath.pyRound(profile.vlamax, 3)
        profileOut["cp_watts"] = PhysioMath.pyRound(profile.cpWatts, 0)
        profileOut["ftp_watts"] = PhysioMath.pyRound(profile.ftpWatts, 0)
        profileOut["w_prime_kj"] = PhysioMath.pyRound(profile.wPrimeKj, 1)
        if profile.vo2max > 0 {
            profileOut["vo2max_vlamax_ratio"] = PhysioMath.pyRound(profile.vo2maxVlamaxRatio, 1)
        } else {
            profileOut["vo2max_vlamax_ratio"] = NSNull()
        }
        profileOut["anaerobic_reserve_pct"] = PhysioMath.pyRound(profile.anaerobicReservePct * 100.0, 1)
        profileOut["phenotype"] = profile.phenotype
        profileOut["limiter"] = profile.limiter
        profileOut["limiter_confidence"] = PhysioMath.pyRound(profile.limiterConfidence, 2)
        profileOut["adaptation_target"] = profile.adaptationTarget
        profileOut["strategy_interpretation"] = profile.strategyInterpretation

        var sessions: [[String: Any]] = []
        for session in block.sessions {
            let sessionOut: [String: Any] = [
                "name": session.name,
                "power_range": session.powerRange,
                "duration": session.duration,
                "adaptation_goal": session.adaptationGoal,
                "expected_smo2": session.expectedSmo2,
                "expected_hr": session.expectedHR,
                "expected_ve": session.expectedVE,
                "failure_criteria": session.failureCriteria,
                "frequency": session.frequency
            ]
            sessions.append(sessionOut)
        }
        let blockOut: [String: Any] = [
            "name": block.name,
            "duration_weeks": block.durationWeeks,
            "primary_focus": block.primaryFocus,
            "sessions": sessions,
            "kpi_progress": block.kpiProgress,
            "kpi_regress": block.kpiRegress
        ]
        return ["profile": profileOut, "training_block": blockOut]
    }
}
