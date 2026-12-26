import Foundation

/// Port of `modules/calculations/biomech_occlusion.py` (occlusion analysis).
/// Not rendered by the current Streamlit Biomech tab; exposed for reports/other callers.
struct AKPerfOcclusionProfile {
    var occlusionIndex: Double = 0
    var regressionSlope: Double = 0
    var regressionR2: Double = 0
    var smo2Baseline: Double = 0
    var torqueAtBaseline: Double = 0
    var torqueAtMinus10: Double = 0
    var torqueAtMinus20: Double = 0
    var classification: String = "unknown"
    var classificationColor: String = "#808080"
    var mechanismDescription: String = ""
    var ridingStyleImpact: String = ""
    var trainingRecommendations: [String] = []
    var dataPoints: Int = 0
    var confidence: Double = 0
}

enum AKPerfBiomechOcclusion {

    static func analyze(torque: [Double], smo2: [Double], cadence: [Double]? = nil) -> AKPerfOcclusionProfile {
        _ = cadence
        var profile = AKPerfOcclusionProfile()
        let n = min(torque.count, smo2.count)
        var torqueValid: [Double] = []
        var smo2Valid: [Double] = []
        for i in 0..<n where torque[i].isFinite && smo2[i].isFinite && torque[i] > 0 && smo2[i] > 10 {
            torqueValid.append(torque[i])
            smo2Valid.append(smo2[i])
        }
        if torqueValid.count < 30 {
            profile.mechanismDescription = "Niewystarczające dane do analizy okluzji."
            return profile
        }
        profile.dataPoints = torqueValid.count

        let p25 = AKPerfMath.percentile(torqueValid, 25)
        var lowSmo2: [Double] = []
        var lowTorque: [Double] = []
        for i in 0..<torqueValid.count where torqueValid[i] < p25 {
            lowSmo2.append(smo2Valid[i])
            lowTorque.append(torqueValid[i])
        }
        if lowTorque.count > 5 {
            profile.smo2Baseline = AKPerfMath.nanMean(lowSmo2)
            profile.torqueAtBaseline = AKPerfMath.nanMean(lowTorque)
        } else {
            profile.smo2Baseline = AKPerfMath.percentile(smo2Valid, 75)
            profile.torqueAtBaseline = AKPerfMath.nanMin(torqueValid)
        }

        let reg = AKPerfMath.linearRegression(torqueValid, smo2Valid)
        profile.regressionSlope = reg.slope
        profile.regressionR2 = reg.r * reg.r

        let target10 = profile.smo2Baseline - 10
        let target20 = profile.smo2Baseline - 20
        if reg.slope != 0 {
            profile.torqueAtMinus10 = (target10 - reg.intercept) / reg.slope
            profile.torqueAtMinus20 = (target20 - reg.intercept) / reg.slope
        }

        let deltaSmo2 = (smo2Valid.max() ?? 0) - (smo2Valid.min() ?? 0)
        let deltaTorque = (torqueValid.max() ?? 0) - (torqueValid.min() ?? 0)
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
        return profile
    }

    static func mechanismDescription(_ profile: AKPerfOcclusionProfile) -> String {
        if profile.classification == "high" {
            let torqueText = profile.torqueAtMinus20 > 0
                ? String(Int(profile.torqueAtMinus20)) : "---"
            let smo2Text = profile.smo2Baseline > 20
                ? String(Int(profile.smo2Baseline - (profile.smo2Baseline - 20))) : "---"
            return "Wysoka okluzja mechaniczna. Przy wysokich momentach obrotowych (>\(torqueText)Nm) obserwujemy znaczny spadek SmO₂ o \(smo2Text)%. Mechanizm: wzrost napięcia izometrycznego powoduje kompresję naczyń wewnątrzmięśniowych, ograniczając perfuzję mimo dostępnego VO₂ systemowego. Przepływ krwi jest mechanicznie utrudniony, co prowadzi do przedwczesnej desaturacji i akumulacji metabolitów."
        } else if profile.classification == "moderate" {
            return String(
                format: "Umiarkowana okluzja mechaniczna. Spadek SmO₂ jest proporcjonalny do wzrostu momentu obrotowego (nachylenie: %.3f %%/Nm). Mięśnie wykazują tolerancję na wyższe siły bez pełnego ograniczenia perfuzji, jednak istnieje wyraźna granica powyżej której desaturacja przyspiesza.",
                profile.regressionSlope
            )
        }
        return "Niska okluzja mechaniczna. Układ mikrokrążenia skutecznie dostarcza tlen nawet przy wysokich momentach obrotowych. Kapilaryzacja mięśniowa jest wystarczająca, aby utrzymać perfuzję podczas wysiłków siłowych. Profil wskazuje na dobrą adaptację do treningu siłowego."
    }

    static func ridingStyleImpact(_ profile: AKPerfOcclusionProfile) -> String {
        if profile.classification == "high" {
            return "STYL SIŁOWY (niska kadencja) jest niekorzystny. Przy każdym naciśnięciu na pedały zachodzi kompresja naczyń, co wymusza pracę w warunkach hipoksji lokalnej. Preferowany styl: KADENCYJNY (90-100 rpm), który rozkłada obciążenie w czasie i pozwala na ciągłą reperfuzję między skurczami."
        } else if profile.classification == "moderate" {
            return "Styl jazdy powinien być zróżnicowany. Na płaskim terenie preferuj wyższą kadencję (85-95 rpm), natomiast podczas wspinaczek krótkotrwałe momenty siłowe są akceptowalne. Unikaj długich odcinków w niskiej kadencji (<70 rpm) przy wysokich mocach."
        }
        return "Styl jazdy może być siłowy lub kadencyjny w zależności od preferencji. Niska okluzja oznacza, że możesz efektywnie generować moc zarówno przy wysokich momentach obrotowych (wspinaczki), jak i przy wysokiej kadencji (sprint). Wykorzystuj tę elastyczność taktycznie."
    }

    static func trainingRecommendations(_ profile: AKPerfOcclusionProfile) -> [String] {
        if profile.classification == "high" {
            return [
                "Priorytet: PRACA NAD KADENCJĄ - interwały 3x5min @ 95-100rpm w Z3-Z4",
                "Treningi submaksymalne z monitoringiem SmO₂ - utrzymuj SmO₂ >55%",
                "Single Leg Drills - poprawa efektywności pedalowania",
                "Unikaj: ciężkich przełożeń przy mocach >85% CP",
            ]
        } else if profile.classification == "moderate" {
            let torqueText = profile.torqueAtMinus10 > 0
                ? String(Int(profile.torqueAtMinus10)) : "max"
            return [
                "Zróżnicowany trening: 60% kadencja / 40% siła",
                "Interwały FRC z rotacją kadencji (80-90-100 rpm)",
                "Wspinaczki siedzące z kontrolowanym momentem (<\(torqueText)Nm)",
                "Ćwiczenia core - redukcja kompensacyjnych ruchów miednicy",
            ]
        }
        return [
            "Możliwość dalszej pracy siłowej - interwały Big Gear",
            "Treningi Strength Endurance: 4x10min @ 50-60rpm, Z3",
            "Wspinaczki stojące z wysokim momentem obrotowym",
            "Rozważ trening kolarski na bieżni z oporem (hill repeats)",
        ]
    }

    static func formatForReport(_ profile: AKPerfOcclusionProfile) -> AKPerfJSONValue {
        let t10: AKPerfJSONValue = profile.torqueAtMinus10 > 0
            ? .number(AKPerfMath.pyRound(profile.torqueAtMinus10, 1)) : .null
        let t20: AKPerfJSONValue = profile.torqueAtMinus20 > 0
            ? .number(AKPerfMath.pyRound(profile.torqueAtMinus20, 1)) : .null
        return .object([
            ("metrics", .object([
                ("occlusion_index", .number(AKPerfMath.pyRound(profile.occlusionIndex, 3))),
                ("regression_slope", .number(AKPerfMath.pyRound(profile.regressionSlope, 4))),
                ("regression_r2", .number(AKPerfMath.pyRound(profile.regressionR2, 3))),
                ("smo2_baseline", .number(AKPerfMath.pyRound(profile.smo2Baseline, 1))),
                ("torque_at_baseline", .number(AKPerfMath.pyRound(profile.torqueAtBaseline, 1))),
                ("torque_at_minus_10", t10),
                ("torque_at_minus_20", t20),
            ])),
            ("classification", .object([
                ("level", .string(profile.classification)),
                ("color", .string(profile.classificationColor)),
                ("thresholds", .object([
                    ("low", .string("<0.15")),
                    ("moderate", .string("0.15-0.30")),
                    ("high", .string(">0.30")),
                ])),
            ])),
            ("interpretation", .object([
                ("mechanism", .string(profile.mechanismDescription)),
                ("riding_style", .string(profile.ridingStyleImpact)),
                ("recommendations", .array(profile.trainingRecommendations.map { .string($0) })),
            ])),
            ("quality", .object([
                ("data_points", .int(profile.dataPoints)),
                ("confidence", .number(AKPerfMath.pyRound(profile.confidence, 2))),
            ])),
        ])
    }

    static func minimalSafeCadence(power: Double, torqueThreshold: Double) -> Double {
        if torqueThreshold <= 0 || power <= 0 { return 0.0 }
        let cadenceRps = power / (2.0 * Double.pi * torqueThreshold)
        return max(0.0, cadenceRps * 60.0)
    }

    struct ZoneCadence {
        var zone: String
        var powerRange: String
        var powerMid: Double
        var cadenceSafe: Double
        var cadenceCritical: Double
    }

    static func calculatePowerZoneCadences(
        powerZones: [(String, Double, Double)], torqueAtMinus10: Double, torqueAtMinus20: Double
    ) -> [ZoneCadence] {
        var results: [ZoneCadence] = []
        for (zoneName, powerMin, powerMax) in powerZones {
            let mid = (powerMin + powerMax) / 2.0
            let safe = torqueAtMinus10 > 0 ? minimalSafeCadence(power: mid, torqueThreshold: torqueAtMinus10) : 0
            let critical = torqueAtMinus20 > 0 ? minimalSafeCadence(power: mid, torqueThreshold: torqueAtMinus20) : 0
            results.append(ZoneCadence(
                zone: zoneName,
                powerRange: "\(AKPerfMath.formatFixed(powerMin, 0))-\(AKPerfMath.formatFixed(powerMax, 0)) W",
                powerMid: mid,
                cadenceSafe: safe,
                cadenceCritical: critical
            ))
        }
        return results
    }
}
