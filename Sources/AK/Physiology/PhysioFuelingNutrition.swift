import Foundation

public struct PhysioCadenceGlycogenComparison {
    public var power: Double
    public var lowCadence: Double
    public var torqueLow: Double
    public var lowCho: Double
    public var lowOcclusion: Double
    public var highCadence: Double
    public var torqueHigh: Double
    public var highCho: Double
    public var highOcclusion: Double
    public var deltaCho: Double
    public var deltaPct: Double
    public var metabolicCostOcclusion: String
}

public struct PhysioNutritionSimulation {
    public var timeMin: [Double] = []
    public var glycogenBalance: [Double] = []
    public var cumulativeBurn: [Double] = []
    public var cumulativeIntake: [Double] = []
    public var burnRateGH: [Double] = []
    public var burnRateSmooth: [Double] = []
}

public enum PhysioFueling {

    public static func estimateCarbBurnRate(powerW: Double, weightKg: Double, intensityPctFTP: Double) -> Double {
        _ = weightKg
        let energyKcalH = powerW * 3.6
        let choFraction: Double
        if intensityPctFTP < 0.55 {
            choFraction = 0.15
        } else if intensityPctFTP < 0.75 {
            choFraction = 0.30 + (intensityPctFTP - 0.55) * 1.5
        } else if intensityPctFTP < 1.00 {
            choFraction = 0.60 + (intensityPctFTP - 0.75) * 1.2
        } else {
            choFraction = min(0.90 + (intensityPctFTP - 1.0) * 0.5, 1.0)
        }
        return energyKcalH * choFraction / 4.0
    }

    public static func estimateSweatRate(intensityPct: Double, weightKg: Double, tempC: Double? = nil, humidity: Double? = nil) -> Double {
        _ = weightKg
        let baseRate = 0.5 + intensityPct * 0.8
        var heatFactor = 1.0
        if let t = tempC, t > 20 {
            heatFactor += (t - 20.0) * 0.03
        }
        if let h = humidity, h > 60 {
            heatFactor += (h - 60.0) * 0.005
        }
        return min(baseRate * heatFactor, 2.5)
    }

    public static func calculateFuelingPlan(
        durationHours: Double,
        targetPowerW: Double,
        weightKg: Double,
        intensityPctFTP: Double,
        heat: Bool = false,
        altitude: Bool = false
    ) -> PhysioFuelingPlan {
        let carbBurn = estimateCarbBurnRate(powerW: targetPowerW, weightKg: weightKg, intensityPctFTP: intensityPctFTP)
        let tempC: Double? = heat ? 35.0 : nil
        let sweatRate = estimateSweatRate(intensityPct: intensityPctFTP, weightKg: weightKg, tempC: tempC)
        let fluidMlH = sweatRate * 1000.0 * 0.8
        let sodiumMgH = sweatRate * 800.0
        let glycogen = 450.0
        var glycogenBalance = glycogen
        let recommendedCarb = min(carbBurn, 90.0)
        let altitudeCarbBonus = altitude ? 10.0 : 0.0
        let carbIntake = min(recommendedCarb + altitudeCarbBonus, 120.0)

        var steps: [PhysioFuelingStep] = []
        let numSteps = max(1, Int(durationHours * 2.0))
        let stepDurationMin = (durationHours * 60.0) / Double(numSteps)
        for i in 0..<numSteps {
            let tMin = Double(i + 1) * stepDurationMin
            let consumed = carbIntake * stepDurationMin / 60.0
            let burned = carbBurn * stepDurationMin / 60.0
            glycogenBalance = glycogenBalance - burned + consumed
            glycogenBalance = max(glycogenBalance, 0.0)
            let fluidStep = fluidMlH * stepDurationMin / 60.0
            let sodiumStep = sodiumMgH * stepDurationMin / 60.0
            let action: String
            let notes: String
            if glycogenBalance < 100 {
                action = "🚨 URGENT: Zwiększ spożycie CHO!"
                notes = String(format: "Zapas glikogenu krytyczny: %.0fg", glycogenBalance)
            } else if glycogenBalance < 200 {
                action = "⚠️ Żel + izotonik"
                notes = String(format: "Glikogen spada: %.0fg", glycogenBalance)
            } else {
                action = "✅ Pij i jedz wg planu"
                notes = String(format: "Glikogen OK: %.0fg", glycogenBalance)
            }
            steps.append(PhysioFuelingStep(
                timeMin: tMin,
                action: action,
                carbG: consumed,
                fluidMl: fluidStep,
                sodiumMg: sodiumStep,
                glycogenBalance: glycogenBalance,
                notes: notes
            ))
        }
        return PhysioFuelingPlan(
            durationHours: durationHours,
            targetPower: targetPowerW,
            weight: weightKg,
            carbIntakeGH: carbIntake,
            sodiumMgH: sodiumMgH,
            fluidMlH: fluidMlH,
            glycogenStoresG: glycogen,
            planSteps: steps
        )
    }
}

public enum PhysioNutrition {

    public static func estimateCarbsBurned(_ frame: PhysioFrame, vt1Watts: Double, vt2Watts: Double) -> Double {
        guard let watts = frame.col("watts") else { return 0.0 }
        var total = 0.0
        for w in watts {
            // pandas Series.sum() skips NaN recording gaps.
            if w.isNaN { continue }
            let energyKcalSec = (w / PhysioConstants.efficiencyFactor) * PhysioConstants.kcalPerJoule
            let carbFraction: Double
            if w < vt1Watts {
                carbFraction = PhysioConstants.carbFractionBelowVT1
            } else if w >= vt1Watts && w < vt2Watts {
                carbFraction = PhysioConstants.carbFractionVT1VT2
            } else if w >= vt2Watts {
                carbFraction = PhysioConstants.carbFractionAboveVT2
            } else {
                carbFraction = 1.0
            }
            let carbsBurnedSec = (energyKcalSec * carbFraction) / PhysioConstants.kcalPerGramCarb
            total += carbsBurnedSec
        }
        return total
    }

    public static func calculateGlycogenConsumption(
        power: Double,
        cp: Double,
        coreTemp: Double = 37.5,
        vlamax: Double = 0.5,
        occlusionIndex: Double = 0.15,
        smo2Slope: Double = -0.02,
        cadence: Double = 90.0
    ) -> PhysioGlycogenResult {
        if power <= 0 || cp <= 0 {
            return PhysioGlycogenResult(choGPerHour: 0, choBase: 0, totalModifier: 0, intensityPct: 0, breakdown: [:], warnings: [])
        }
        let intensityPct = power / cp * 100.0
        let choBase: Double
        if intensityPct < 60 {
            choBase = 20.0 + (intensityPct / 60.0) * 30.0
        } else if intensityPct < 100 {
            choBase = 50.0 + ((intensityPct - 60.0) / 40.0) * 40.0
        } else {
            choBase = 90.0 + (intensityPct - 100.0) * 1.5
        }
        var modifiers: [String: Double] = [:]
        var warnings: [String] = []

        let tempDelta = max(0, coreTemp - 37.5)
        let tempModifier = 1.0 + tempDelta * 0.10
        modifiers["temperature"] = tempModifier
        if tempDelta > 1.0 {
            warnings.append(String(format: "⚠️ Wysoka temperatura rdzenia (%.1f°C) zwiększa zużycie CHO o %.0f%%", coreTemp, (tempModifier - 1.0) * 100.0))
        }
        let vlamaxModifier = 1.0 + (vlamax - 0.5) * 0.5
        modifiers["vlamax"] = vlamaxModifier
        let occlusionModifier = 1.0 + occlusionIndex * 0.8
        modifiers["occlusion"] = occlusionModifier
        if occlusionIndex > 0.25 {
            warnings.append(String(format: "🔴 Wysoka okluzja mechaniczna (+%.0f%% CHO)", (occlusionModifier - 1.0) * 100.0))
        }
        let smo2Modifier = 1.0 + abs(smo2Slope) * 5.0
        modifiers["smo2_slope"] = smo2Modifier
        let cadenceModifier: Double
        if cadence < 70 {
            cadenceModifier = 1.0 + (70.0 - cadence) * 0.01
        } else if cadence > 100 {
            cadenceModifier = 1.0 - (cadence - 100.0) * 0.005
        } else {
            cadenceModifier = 1.0
        }
        modifiers["cadence"] = cadenceModifier
        let mechanicalModifier = (cadenceModifier + occlusionModifier) / 2.0
        let metabolicModifier = tempModifier * vlamaxModifier * smo2Modifier
        let totalModifier = mechanicalModifier * metabolicModifier
        let choFinal = choBase * totalModifier
        return PhysioGlycogenResult(
            choGPerHour: PhysioMath.pyRound(choFinal, 1),
            choBase: PhysioMath.pyRound(choBase, 1),
            totalModifier: PhysioMath.pyRound(totalModifier, 3),
            intensityPct: PhysioMath.pyRound(intensityPct, 1),
            breakdown: modifiers,
            warnings: warnings
        )
    }

    public static func compareCadenceGlycogen(
        power: Double,
        cp: Double,
        cadenceLow: Double = 60.0,
        cadenceHigh: Double = 95.0,
        coreTemp: Double = 37.5,
        vlamax: Double = 0.5,
        occlusionIndexLow: Double = 0.35,
        occlusionIndexHigh: Double = 0.12,
        smo2Slope: Double = -0.02
    ) -> PhysioCadenceGlycogenComparison {
        let resultLow = calculateGlycogenConsumption(
            power: power, cp: cp, coreTemp: coreTemp, vlamax: vlamax,
            occlusionIndex: occlusionIndexLow, smo2Slope: smo2Slope, cadence: cadenceLow
        )
        let resultHigh = calculateGlycogenConsumption(
            power: power, cp: cp, coreTemp: coreTemp, vlamax: vlamax,
            occlusionIndex: occlusionIndexHigh, smo2Slope: smo2Slope, cadence: cadenceHigh
        )
        let deltaCho = resultLow.choGPerHour - resultHigh.choGPerHour
        let deltaPct = resultHigh.choGPerHour > 0 ? deltaCho / resultHigh.choGPerHour * 100.0 : 0.0
        let torqueLow = power / (2.0 * Double.pi * (cadenceLow / 60.0))
        let torqueHigh = power / (2.0 * Double.pi * (cadenceHigh / 60.0))
        let costString = String(
            format: "+%.1f g/h (%.1f%%) at %.0f RPM vs %.0f RPM",
            deltaCho, deltaPct, cadenceLow, cadenceHigh
        )
        return PhysioCadenceGlycogenComparison(
            power: power,
            lowCadence: cadenceLow,
            torqueLow: PhysioMath.pyRound(torqueLow, 1),
            lowCho: resultLow.choGPerHour,
            lowOcclusion: occlusionIndexLow,
            highCadence: cadenceHigh,
            torqueHigh: PhysioMath.pyRound(torqueHigh, 1),
            highCho: resultHigh.choGPerHour,
            highOcclusion: occlusionIndexHigh,
            deltaCho: PhysioMath.pyRound(deltaCho, 1),
            deltaPct: PhysioMath.pyRound(deltaPct, 1),
            metabolicCostOcclusion: costString
        )
    }

    /// Physics-based glycogen simulation used by the Nutrition tab (modules/ui/nutrition.py).
    public static func simulateNutrition(
        _ frame: PhysioFrame,
        cp: Double,
        carbIntakeGPH: Double,
        initialGlycogen: Double
    ) -> PhysioNutritionSimulation {
        var out = PhysioNutritionSimulation()
        guard let watts = frame.col("watts") else { return out }
        let time = frame.colOrEmpty("time_min").isEmpty
            ? (0..<watts.count).map { Double($0) / 60.0 }
            : (frame.col("time_min") ?? [])
        let n = min(watts.count, time.count)
        var cumulativeBurn = [Double](repeating: 0, count: n)
        var cumulativeIntake = [Double](repeating: 0, count: n)
        var balance = [Double](repeating: 0, count: n)
        var burnRate = [Double](repeating: 0, count: n)
        var cumBurn = 0.0
        var cumIntake = 0.0
        let intakePerSec = carbIntakeGPH / 3600.0
        for i in 0..<n {
            let w = watts[i]
            let energyKcalPerHour = w * 3.6
            let intensity = cp > 0 ? w / cp : w / 280.0
            let choFraction: Double
            if intensity < 0.55 {
                choFraction = 0.30
            } else if intensity < 0.75 {
                choFraction = 0.30 + (intensity - 0.55) * 1.5
            } else if intensity < 1.00 {
                choFraction = 0.60 + (intensity - 0.75) * 1.2
            } else {
                choFraction = max(0.90, min(1.0, 0.90 + (intensity - 1.0) * 0.5))
            }
            let choKcalPerHour = energyKcalPerHour * choFraction
            let carbRatePerSec = choKcalPerHour / 4.0 / 3600.0
            cumBurn += carbRatePerSec
            cumIntake += intakePerSec
            cumulativeBurn[i] = cumBurn
            cumulativeIntake[i] = cumIntake
            burnRate[i] = carbRatePerSec * 3600.0
            balance[i] = initialGlycogen - cumBurn + cumIntake
        }
        let smooth = PhysioMath.rollingMean(burnRate, window: 60, minPeriods: 1, center: true)
        out.timeMin = Array(time.prefix(n))
        out.glycogenBalance = balance
        out.cumulativeBurn = cumulativeBurn
        out.cumulativeIntake = cumulativeIntake
        out.burnRateGH = burnRate
        out.burnRateSmooth = smooth
        return out
    }
}
