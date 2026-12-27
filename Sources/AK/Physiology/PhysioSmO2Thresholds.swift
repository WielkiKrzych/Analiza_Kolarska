import Foundation

public struct PhysioMultiMuscleResult {
    public var consistent: Bool
    public var mot2WattsByMuscle: [String: Double]
    public var mot2MeanWatts: Double?
    public var mot2CvPct: Double?
    public var iccEstimate: String
    public var notes: [String]
}

public enum PhysioSmO2Thresholds {

    public static func detectSmo2ThresholdsMoxy(
        _ frame: PhysioFrame,
        stepDurationSec: Int = 180,
        smo2Col: String = "smo2",
        powerCol: String = "watts",
        hrCol: String? = "hr",
        timeCol: String = "time",
        cpWatts: Int? = nil,
        hrMax: Int? = nil,
        vt1Watts: Int? = nil,
        rcpOnsetWatts: Int? = nil,
        rcpSteadyWatts: Int? = nil,
        attMm: Double? = nil,
        smoothingMethod: String = "median"
    ) -> PhysioSmO2ThresholdResult {
        var result = PhysioSmO2ThresholdResult()
        _ = cpWatts
        _ = rcpSteadyWatts
        let vt1W: Int? = (vt1Watts != nil && vt1Watts != 0) ? vt1Watts : nil
        let rcpW: Int? = (rcpOnsetWatts != nil && rcpOnsetWatts != 0) ? rcpOnsetWatts : nil

        if let att = attMm {
            result.attMm = att
            if att > 15 {
                result.attUnreliable = true
                result.attWarning = true
                result.analysisNotes.append("CRITICAL: ATT=\(att)mm > 15mm - SmO2 readings UNRELIABLE")
            } else if att > 10 {
                result.attWarning = true
                result.analysisNotes.append("WARNING: ATT=\(att)mm > 10mm - reduced signal quality")
            }
        }

        guard let smo2 = frame.col(smo2Col) else {
            result.analysisNotes.append("❌ Brak kolumny SmO2")
            return result
        }
        guard let power = frame.col(powerCol) else {
            result.analysisNotes.append("❌ Brak kolumny mocy")
            return result
        }
        let timeOpt = frame.col(timeCol)
        let hasHRCol = hrCol != nil && frame.col(hrCol!) != nil
        let hrRaw = hasHRCol ? frame.colOrEmpty(hrCol!) : []
        let n = frame.rowCount
        let time: [Double]
        if let t = timeOpt, t.count >= n {
            time = Array(t.prefix(n))
        } else {
            time = (0..<n).map { Double($0) }
        }
        func safe(_ arr: [Double], _ i: Int) -> Double {
            return i < arr.count ? arr[i] : Double.nan
        }

        // 1. Preprocessing: smoothing
        var sampleRate = 1.0
        let tMin = PhysioMath.minValue(time)
        let tMax = PhysioMath.maxValue(time)
        if !tMin.isNaN && !tMax.isNaN && tMax > tMin {
            sampleRate = Double(n) / (tMax - tMin)
        }
        let targetWindowSec = 30.0
        var window = max(5, Int(targetWindowSec * sampleRate))
        window = min(45, window)
        if window % 2 == 0 { window += 1 }

        let smo2Smooth: [Double]
        if smoothingMethod == "savgol" {
            let polyorder = min(3, window - 1)
            smo2Smooth = PhysioMath.savgolFilter(smo2, windowLength: window, polyorder: polyorder)
        } else if smoothingMethod == "butterworth" {
            let fs = sampleRate
            let cutoff = 0.2
            let nyquist = fs / 2.0
            if cutoff < nyquist {
                let ba = PhysioMath.butter2Lowpass(wn: cutoff / nyquist)
                let padlen = min(3 * max(ba.b.count, ba.a.count), max(n - 1, 0))
                smo2Smooth = PhysioMath.filtfilt(ba.b, ba.a, smo2, padlen: padlen)
            } else {
                smo2Smooth = PhysioMath.rollingMedian(smo2, window: window, minPeriods: 1, center: true)
            }
        } else {
            smo2Smooth = PhysioMath.rollingMedian(smo2, window: window, minPeriods: 1, center: true)
        }

        // ΔSmO2 Baseline Correction
        var baselineVals: [Double] = []
        var baselineCount = 0
        for i in 0..<min(n, time.count) where time[i] <= Double(stepDurationSec) {
            baselineCount += 1
            baselineVals.append(safe(smo2Smooth, i))
        }
        let smo2Baseline: Double
        if baselineCount > 5 {
            smo2Baseline = PhysioMath.mean(baselineVals)
        } else {
            let prefix = Array(smo2Smooth.prefix(min(10, smo2Smooth.count)))
            smo2Baseline = PhysioMath.mean(prefix)
        }
        let dsmo2Full = smo2Smooth.map { $0 - smo2Baseline }

        // First 60s exclusion
        let analysisStart = 60.0
        var keptIdx: [Int] = []
        for i in 0..<n where safe(time, i) >= analysisStart {
            keptIdx.append(i)
        }
        let m = keptIdx.count
        if m == 0 {
            result.analysisNotes.append("⚠️ Za mało danych w stopniach")
            return result
        }
        let wTime = keptIdx.map { safe(time, $0) }
        let wPower = keptIdx.map { safe(power, $0) }
        let wSmooth = keptIdx.map { safe(smo2Smooth, $0) }
        let wDsmo2 = keptIdx.map { safe(dsmo2Full, $0) }
        let wHR = keptIdx.map { safe(hrRaw, $0) }
        var wStep = [Int](repeating: 0, count: m)
        for i in 0..<m {
            if timeOpt != nil {
                wStep[i] = Int(floor(wTime[i] / Double(stepDurationSec)))
            } else {
                wStep[i] = i / stepDurationSec
            }
        }

        let maxPower = PhysioMath.maxValue(wPower)
        var effectiveHRMax = hrMax
        if effectiveHRMax == nil && hasHRCol {
            let hrm = PhysioMath.maxValue(wHR)
            if !hrm.isNaN { effectiveHRMax = Int(hrm) }
        }
        _ = effectiveHRMax

        // 2. Aggregate by step
        let allSteps = Array(Set(wStep)).sorted()
        let lastStep: Int? = allSteps.count > 1 ? allSteps.last : nil
        var stepCounts: [Int: Int] = [:]
        for s in wStep { stepCounts[s, default: 0] += 1 }
        let validSteps = allSteps.filter { (stepCounts[$0] ?? 0) >= 30 }
        if validSteps.isEmpty {
            result.analysisNotes.append("⚠️ Za mało danych w stopniach")
            return result
        }

        func aggregateStep(_ stepNum: Int) -> PhysioSmO2StepRow {
            var idx: [Int] = []
            for i in 0..<m where wStep[i] == stepNum { idx.append(i) }
            let last90 = Array(idx.suffix(min(90, idx.count)))
            let last60 = Array(idx.suffix(min(60, idx.count)))
            let avgPower = PhysioMath.mean(last60.map { wPower[$0] })
            let avgSmo2 = PhysioMath.mean(last60.map { wSmooth[$0] })
            let avgHR: Double? = hasHRCol ? PhysioMath.mean(last60.map { wHR[$0] }) : nil
            let endTime: Double? = (timeOpt != nil && !last60.isEmpty) ? wTime[last60[last60.count - 1]] : nil
            let sdSmo2 = PhysioMath.sampleStd(last90.map { wSmooth[$0] })
            let cvSmo2 = avgSmo2 > 0 ? (sdSmo2 / avgSmo2 * 100.0) : 0.0
            let last60Smooth = last60.map { wSmooth[$0] }
            let oscAmp = (PhysioMath.maxValue(last60Smooth)) - (PhysioMath.minValue(last60Smooth))
            var trend = 0.0
            if last90.count >= 60 && timeOpt != nil {
                let timeRange = wTime[last90[last90.count - 1]] - wTime[last90[0]]
                if timeRange > 0 {
                    let smo2Change = wSmooth[last90[last90.count - 1]] - wSmooth[last90[0]]
                    trend = smo2Change / (timeRange / 60.0)
                }
            }
            var hrSlope: Double? = nil
            if hasHRCol && last90.count >= 30 {
                let hrVals = last90.map { wHR[$0] }
                if hrVals.count > 2 {
                    let timeVals = (0..<hrVals.count).map { Double($0) }
                    // numpy.polyfit returns NaN when the HR window contains NaN.
                    if hrVals.contains(where: { !$0.isFinite }) {
                        hrSlope = Double.nan
                    } else {
                        hrSlope = PhysioMath.polyfit1(timeVals, hrVals)[0]
                    }
                }
            }
            return PhysioSmO2StepRow(
                step: stepNum,
                power: avgPower,
                smo2: avgSmo2,
                hr: avgHR,
                endTime: endTime,
                sd: sdSmo2,
                cv: cvSmo2,
                oscAmp: oscAmp,
                trend: trend,
                hrSlope: hrSlope,
                isLastStep: lastStep != nil && stepNum == lastStep!
            )
        }

        var stepData = validSteps.map { aggregateStep($0) }
        if stepData.count < 4 {
            result.analysisNotes.append("⚠️ Za mało stopni (\(stepData.count))")
            return result
        }

        // 3. Derivatives
        let smo2Vals = stepData.map { $0.smo2 }
        let powerVals = stepData.map { $0.power }
        let grad = PhysioMath.fastGradient(smo2Vals, powerVals)
        let curv = PhysioMath.fastCurvature(smo2Vals, powerVals)
        for i in 0..<stepData.count {
            stepData[i].gradient = grad[i]
            stepData[i].curvature = curv[i]
        }

        // 4. T1 detection
        var t1Idx: Int? = nil
        var t1IsSystemic = false
        var t1Confidence = 0
        let t1PowerMin: Double = vt1W != nil ? Double(vt1W!) * 0.85 : 0
        let t1PowerMax: Double = vt1W != nil ? Double(vt1W!) * 1.15 : maxPower

        if stepData.count > 3 {
            for i in 1..<(stepData.count - 2) {
                let row = stepData[i]
                let nextRow = stepData[i + 1]
                let nextNextRow = stepData[i + 2]
                if row.isLastStep || nextRow.isLastStep || nextNextRow.isLastStep { continue }
                if row.cv > 6.0 {
                    result.analysisNotes.append(String(format: "❌ Step %d rejected: CV=%.1f%% > 6%%", row.step, row.cv))
                    continue
                }
                if vt1W != nil {
                    if !(t1PowerMin <= row.power && row.power <= t1PowerMax) { continue }
                }
                let trendOK = row.trend < -0.4 && nextRow.trend < -0.4 && nextNextRow.trend < -0.4
                let cvOK = row.cv < 4.0
                var hrLinear = true
                if let slope = row.hrSlope {
                    hrLinear = slope > 0
                }
                if trendOK && cvOK && hrLinear {
                    t1Idx = i
                    if let vt1 = vt1W {
                        let pctDiff = abs(row.power - Double(vt1)) / Double(vt1) * 100.0
                        if pctDiff <= 10 {
                            t1IsSystemic = true
                            t1Confidence += 30
                            result.analysisNotes.append(String(format: "✓ T1 zgodny z VT1 ±%.0f%%", pctDiff))
                        } else if pctDiff <= 15 {
                            t1Confidence += 15
                            result.analysisNotes.append(String(format: "⚠️ T1 w zakresie VT1 ±%.0f%%", pctDiff))
                        }
                    } else {
                        t1Confidence += 20
                    }
                    if row.cv < 2.0 { t1Confidence += 10 }
                    if abs(row.trend) > 0.6 { t1Confidence += 10 }
                    break
                }
            }
        }

        if t1Idx == nil {
            result.analysisNotes.append("⚠️ T1 nie wykryto")
        } else if let ti = t1Idx {
            let row = stepData[ti]
            result.t1Watts = row.power.isFinite ? Int(row.power) : nil
            result.t1Smo2 = PhysioMath.pyRound(row.smo2, 1)
            result.t1HR = (row.hr != nil && !row.hr!.isNaN) ? Int(row.hr!) : nil
            result.t1Gradient = PhysioMath.pyRound(row.gradient, 4)
            result.t1Trend = PhysioMath.pyRound(row.trend, 2)
            result.t1SD = PhysioMath.pyRound(row.sd, 2)
            result.t1Step = row.step
            if let t1StepVal = result.t1Step {
                var dsVals: [Double] = []
                for i in 0..<m where wStep[i] == t1StepVal { dsVals.append(wDsmo2[i]) }
                result.dsmo2T1 = PhysioMath.mean(dsVals)
            }
            let flag = t1IsSystemic ? "🟢 Systemic" : "🟡 Local (orientacyjny)"
            let wattsStr = result.t1Watts.map { "\($0)" } ?? "nil"
            let smo2Str = result.t1Smo2.map { "\($0)" } ?? "nil"
            let trendStr = result.t1Trend.map { "\($0)" } ?? "nil"
            result.analysisNotes.append(
                "SmO₂ T1: \(wattsStr)W @ \(smo2Str)% (slope=\(trendStr)%/min, CV=\(String(format: "%.1f", row.cv))%) [\(flag)]"
            )
            result.analysisNotes.append("⚠️ T1 (MOT1) has LOW RELIABILITY (ICC = 0.53) - use as orientation only")

            if let t1W = result.t1Watts, let vt1 = vt1W {
                let divergenceW = abs(t1W - vt1)
                let divergencePct = vt1 > 0 ? Double(divergenceW) / Double(vt1) * 100.0 : 0.0
                if divergencePct > 15 {
                    result.analysisNotes.append(String(
                        format: "⚠️ CRITICAL: SmO₂ T1 (%dW) diverges from VT1 (%dW) by %.0f%% (>15%%). T1 unreliable — use ventilatory VT1 for training zones. SmO₂ T1 for orientation only. (Yogev et al. 2023)",
                        t1W, vt1, divergencePct
                    ))
                    t1Confidence = max(0, t1Confidence - 30)
                } else if divergencePct > 10 {
                    result.analysisNotes.append(String(
                        format: "ℹ️ SmO₂ T1 (%dW) vs VT1 (%dW): divergence %.0f%%. Tentative agreement.",
                        t1W, vt1, divergencePct
                    ))
                    t1Confidence = max(0, t1Confidence - 10)
                } else {
                    result.analysisNotes.append(String(
                        format: "✅ SmO₂ T1 (%dW) confirmed by VT1 (%dW): divergence %.0f%% — good systemic agreement.",
                        t1W, vt1, divergencePct
                    ))
                    t1Confidence = min(100, t1Confidence + 15)
                }
            }
        }

        // 5. T2_onset detection
        var t2OnsetIdx: Int? = nil
        var t2OnsetIsSystemic = false
        var t2Confidence = 0
        let minT2Power: Double
        if let t1W = result.t1Watts, t1W != 0 {
            minT2Power = Double(t1W) * 1.20
        } else if let vt1 = vt1W {
            minT2Power = Double(vt1) * 1.20
        } else {
            minT2Power = 0
        }
        let t2PowerMin = rcpW != nil ? Double(rcpW!) * 0.85 : minT2Power
        let t2PowerMax = rcpW != nil ? Double(rcpW!) * 1.15 : maxPower
        let searchStart = t1Idx != nil ? (t1Idx! + 1) : 2
        let t1Osc: Double
        if let ti = t1Idx {
            t1Osc = stepData[ti].oscAmp
        } else {
            t1Osc = PhysioMath.median(stepData.map { $0.oscAmp })
        }

        var validRows: [(idx: Int, row: PhysioSmO2StepRow)] = []
        if searchStart < stepData.count {
            for i in searchStart..<stepData.count {
                let row = stepData[i]
                if row.isLastStep { continue }
                if row.power < minT2Power { continue }
                if rcpW != nil {
                    if !(t2PowerMin <= row.power && row.power <= t2PowerMax) { continue }
                }
                if row.cv > 6.0 {
                    result.analysisNotes.append(String(format: "❌ Step %d rejected: CV=%.1f%% > 6%%", row.step, row.cv))
                    continue
                }
                validRows.append((i, row))
            }
        }

        if !validRows.isEmpty {
            var bestItem = validRows[0]
            var bestAbs = abs(validRows[0].row.curvature)
            for item in validRows.dropFirst() {
                let a = abs(item.row.curvature)
                if a > bestAbs {
                    bestAbs = a
                    bestItem = item
                }
            }
            let bestRow = bestItem.row
            let bestIdx = bestItem.idx
            let trendSevere = bestRow.trend < -1.5
            let oscIncreasing = bestRow.oscAmp > t1Osc * 1.3
            if trendSevere || abs(bestRow.curvature) > 0.0003 {
                t2OnsetIdx = bestIdx
                if trendSevere { t2Confidence += 20 }
                if oscIncreasing { t2Confidence += 15 }
                if abs(bestRow.curvature) > 0.0005 {
                    t2Confidence += 15
                } else if abs(bestRow.curvature) > 0.0003 {
                    t2Confidence += 10
                }
                if let rcp = rcpW {
                    let pctDiff = abs(bestRow.power - Double(rcp)) / Double(rcp) * 100.0
                    if pctDiff <= 10 {
                        t2OnsetIsSystemic = true
                        t2Confidence += 30
                        result.analysisNotes.append(String(format: "✓ T2_onset zgodny z VT2/RCP ±%.0f%%", pctDiff))
                    } else if pctDiff <= 15 {
                        t2Confidence += 15
                        result.analysisNotes.append(String(format: "⚠️ T2_onset w zakresie VT2/RCP ±%.0f%%", pctDiff))
                    } else {
                        result.analysisNotes.append("❌ T2_onset poza VT2/RCP ±15%: Local Perfusion Limitation")
                    }
                } else {
                    t2Confidence += 20
                }
            }
        }

        if t2OnsetIdx == nil {
            result.analysisNotes.append("⚠️ T2_onset nie wykryto")
        } else if let ti = t2OnsetIdx {
            let row = stepData[ti]
            result.t2OnsetWatts = row.power.isFinite ? Int(row.power) : nil
            result.t2OnsetSmO2 = PhysioMath.pyRound(row.smo2, 1)
            result.t2OnsetHR = (row.hr != nil && !row.hr!.isNaN) ? Int(row.hr!) : nil
            result.t2OnsetGradient = PhysioMath.pyRound(row.gradient, 4)
            result.t2OnsetCurvature = PhysioMath.pyRound(row.curvature, 5)
            result.t2OnsetSD = PhysioMath.pyRound(row.sd, 2)
            result.t2OnsetStep = row.step
            result.t2Watts = result.t2OnsetWatts
            result.t2HR = result.t2OnsetHR
            result.t2SmO2 = result.t2OnsetSmO2
            result.t2Gradient = result.t2OnsetGradient
            result.t2Step = result.t2OnsetStep
            if let t2StepVal = result.t2OnsetStep {
                var dsVals: [Double] = []
                for i in 0..<m where wStep[i] == t2StepVal { dsVals.append(wDsmo2[i]) }
                result.dsmo2T2Onset = PhysioMath.mean(dsVals)
            }
            let flag = t2OnsetIsSystemic ? "🟢 Systemic" : "🟡 Local"
            let wattsStr = result.t2OnsetWatts.map { "\($0)" } ?? "nil"
            let smo2Str = result.t2OnsetSmO2.map { "\($0)" } ?? "nil"
            result.analysisNotes.append(
                String(
                    format: "SmO₂ T2_onset: %@W @ %@%% (slope=%.1f%%/min, curv=%.5f) [%@]",
                    wattsStr, smo2Str, row.trend, row.curvature, flag
                )
            )
        }

        // BP2 inflection type
        var t2InflectionType: String? = nil
        if let t2StepVal = result.t2OnsetStep {
            var postVals: [Double] = []
            for row in stepData where row.step > t2StepVal {
                postVals.append(row.smo2)
            }
            if !postVals.isEmpty, let t2Row = stepData.first(where: { $0.step == t2StepVal }) {
                let t2Smo2 = t2Row.smo2
                let postMean = PhysioMath.mean(postVals)
                if postMean > t2Smo2 + 1.0 {
                    t2InflectionType = "positive"
                } else if postMean < t2Smo2 - 1.0 {
                    t2InflectionType = "negative"
                } else {
                    t2InflectionType = "neutral"
                }
                result.analysisNotes.append(String(
                    format: "ℹ BP2 inflection: %@ (T2=%.1f%% → post=%.1f%%)",
                    t2InflectionType ?? "", t2Smo2, postMean
                ))
            }
        }
        result.t2InflectionType = t2InflectionType

        // Exp-Dmax T2 (inverted ΔSmO2)
        var t2ExpDmaxWatts: Double? = nil
        var t2ExpDmaxSmo2: Double? = nil
        let workFrame = PhysioFrame(columns: [
            "time": wTime,
            powerCol: wPower,
            "smo2_smooth": wSmooth,
            "dsmo2": wDsmo2
        ], rowCount: m)
        let minP: Double
        if let t1W = result.t1Watts, t1W != 0 {
            minP = max(Double(t1W) * 1.2, 100)
        } else {
            minP = 100
        }
        let expResult = PhysioSmO2Breakpoints.detectExpDmax(
            workFrame, smo2Col: "smo2_smooth", powerCol: powerCol,
            minPower: minP, baseline: smo2Baseline
        )
        if expResult.isValid, let bp = expResult.breakpointPower {
            t2ExpDmaxWatts = bp
            t2ExpDmaxSmo2 = expResult.breakpointSmO2
            result.analysisNotes.append(String(
                format: "ℹ Exp-Dmax T2: %.0fW (confidence=%.2f)",
                bp, expResult.confidence
            ))
        }

        // 4-Knot segmented regression cross-validation
        var segBp1Watts: Double? = nil
        var segBp2Watts: Double? = nil
        let segResult = PhysioSmO2Breakpoints.detectSmo2Breakpoints(
            workFrame, smo2Col: "smo2_smooth", powerCol: powerCol, method: "3-segment"
        )
        if segResult.isValid {
            segBp1Watts = segResult.bp1Power
            segBp2Watts = segResult.bp2Power
            if let b1 = segBp1Watts {
                result.analysisNotes.append(String(
                    format: "ℹ 4-Knot BP1: %.0fW (R²=%.3f)",
                    b1, segResult.rSquared ?? 0
                ))
            }
            if let b2 = segBp2Watts {
                result.analysisNotes.append(String(
                    format: "ℹ 4-Knot BP2: %.0fW (R²=%.3f)",
                    b2, segResult.rSquared ?? 0
                ))
            }
        }

        result.analysisNotes.append("ℹ️ T2_steady N/A w teście rampowym (brak plateau do detekcji MLSS_local)")

        // 7. Hierarchical validation + confidence score
        if let t1W = result.t1Watts, let t2W = result.t2OnsetWatts, t1W != 0 && t2W != 0 {
            if t1W >= t2W {
                result.analysisNotes.append("⚠️ Hierarchy violated: T1 >= T2_onset")
                result.t1Watts = nil
                t1Confidence = 0
            }
        }
        if let vt1 = vt1W, let t1W = result.t1Watts {
            result.vt1CorrelationWatts = abs(t1W - vt1)
        }
        if let rcp = rcpW, let t2W = result.t2OnsetWatts {
            result.rcpOnsetCorrelationWatts = abs(t2W - rcp)
        }
        if let expW = t2ExpDmaxWatts, let t2W = result.t2OnsetWatts {
            let dmaxDivergence = abs(expW - Double(t2W)) / Double(max(t2W, 1)) * 100.0
            if dmaxDivergence <= 10 {
                t2Confidence += 15
                result.analysisNotes.append(String(format: "✅ Exp-Dmax agrees with step T2 (Δ%.1f%%)", dmaxDivergence))
            } else if dmaxDivergence <= 20 {
                result.analysisNotes.append(String(format: "ℹ Exp-Dmax vs step T2: Δ%.1f%%", dmaxDivergence))
            } else {
                result.analysisNotes.append(String(format: "⚠ Exp-Dmax vs step T2 divergent (Δ%.1f%%)", dmaxDivergence))
            }
        }
        if let b1 = segBp1Watts, let t1W = result.t1Watts {
            let segT1Div = abs(b1 - Double(t1W)) / Double(max(t1W, 1)) * 100.0
            if segT1Div <= 15 {
                t1Confidence += 10
                result.analysisNotes.append(String(format: "✅ 4-Knot BP1 agrees with step T1 (Δ%.1f%%)", segT1Div))
            } else {
                result.analysisNotes.append(String(format: "ℹ 4-Knot BP1 vs step T1: Δ%.1f%%", segT1Div))
            }
        }
        if let b2 = segBp2Watts, let t2W = result.t2OnsetWatts {
            let segT2Div = abs(b2 - Double(t2W)) / Double(max(t2W, 1)) * 100.0
            if segT2Div <= 15 {
                t2Confidence += 10
                result.analysisNotes.append(String(format: "✅ 4-Knot BP2 agrees with step T2 (Δ%.1f%%)", segT2Div))
            } else {
                result.analysisNotes.append(String(format: "ℹ 4-Knot BP2 vs step T2: Δ%.1f%%", segT2Div))
            }
        }

        var totalConfidence = t1Confidence + t2Confidence
        if let t1W = result.t1Watts, let t2W = result.t2OnsetWatts, t1W != 0 && t2W != 0 {
            totalConfidence += 20
        }
        totalConfidence = min(100, totalConfidence)
        let systemicCount = (t1IsSystemic ? 1 : 0) + (t2OnsetIsSystemic ? 1 : 0)
        if systemicCount >= 2 {
            result.physiologicalAgreement = "high"
            result.analysisNotes.append("🟢 High systemic agreement (confidence: \(totalConfidence)%)")
        } else if systemicCount == 1 {
            result.physiologicalAgreement = "moderate"
            result.analysisNotes.append("🟡 Moderate agreement (confidence: \(totalConfidence)%)")
        } else {
            result.physiologicalAgreement = "low"
            result.analysisNotes.append("🔴 Low agreement - Local Perfusion Limitation (confidence: \(totalConfidence)%)")
        }

        // 8. 4-domain zones
        let maxPowerInt = maxPower.isFinite ? Int(maxPower) : 0
        var zones: [PhysioSmO2Zone] = []
        if let t1W = result.t1Watts, t1W != 0 {
            zones.append(PhysioSmO2Zone(
                zone: 1, name: "Stable Aerobic",
                powerMin: 0, powerMax: Double(t1W),
                description: "<T1 - stable O₂ extraction",
                training: "Endurance / Recovery"
            ))
        }
        if let t1W = result.t1Watts, t1W != 0, let t2W = result.t2OnsetWatts, t2W != 0 {
            zones.append(PhysioSmO2Zone(
                zone: 2, name: "Progressive Extraction",
                powerMin: Double(t1W), powerMax: Double(t2W),
                description: "T1→T2 - progressive O₂ extraction",
                training: "Tempo / Threshold"
            ))
        }
        if let t2W = result.t2OnsetWatts, t2W != 0 {
            zones.append(PhysioSmO2Zone(
                zone: 3, name: "Non-Steady Severe",
                powerMin: Double(t2W), powerMax: Double(maxPowerInt),
                description: "T2→end - compensatory desaturation",
                training: "VO₂max intervals"
            ))
        }
        zones.append(PhysioSmO2Zone(
            zone: 4, name: "Ischemic Collapse",
            powerMin: Double(maxPowerInt), powerMax: Double(maxPowerInt),
            description: "Post-failure artefact",
            training: "N/A"
        ))
        result.zones = zones
        result.stepData = stepData
        result.smo2Baseline = smo2Baseline
        result.t2ExpDmaxWatts = t2ExpDmaxWatts
        result.t2ExpDmaxSmO2 = t2ExpDmaxSmo2
        result.segBP1Watts = segBp1Watts
        result.segBP2Watts = segBp2Watts
        result.analysisNotes.append("Ramp Test Pipeline: T1+T2_onset only, no T2_steady. Confidence: \(totalConfidence)%.")
        return result
    }

    public static func checkMultiMuscleMot2Consistency(
        results: [String: PhysioSmO2ThresholdResult]
    ) -> PhysioMultiMuscleResult {
        var mot2Values: [(String, Double)] = []
        for muscle in results.keys.sorted() {
            let res = results[muscle]!
            let t2Opt: Double?
            if let w = res.t2OnsetWatts, w != 0 {
                t2Opt = Double(w)
            } else {
                t2Opt = res.t2ExpDmaxWatts
            }
            if let t2 = t2Opt {
                mot2Values.append((muscle, t2))
            }
        }
        var byMuscle: [String: Double] = [:]
        for (m, w) in mot2Values { byMuscle[m] = w }
        if mot2Values.count < 2 {
            return PhysioMultiMuscleResult(
                consistent: true,
                mot2WattsByMuscle: byMuscle,
                mot2MeanWatts: nil,
                mot2CvPct: nil,
                iccEstimate: "insufficient_data",
                notes: ["ℹ Need MOT2 from at least 2 muscles for consistency check"]
            )
        }
        let wattsArr = mot2Values.map { $0.1 }
        let mot2Mean = PhysioMath.npMean(wattsArr)
        let mot2Std = PhysioMath.npStd(wattsArr)
        let mot2Cv = mot2Mean > 0 ? mot2Std / mot2Mean * 100.0 : 0.0
        let iccLabel: String
        if mot2Cv <= 5 {
            iccLabel = "good"
        } else if mot2Cv <= 10 {
            iccLabel = "moderate"
        } else {
            iccLabel = "poor"
        }
        let consistent = mot2Cv <= 20
        var notes: [String] = []
        for (muscle, watts) in mot2Values {
            let div = mot2Mean != 0 ? abs(watts - mot2Mean) / mot2Mean * 100.0 : 0
            notes.append(String(format: "  %@: %.0fW (Δ%+.1f%% from mean)", muscle, watts, div))
        }
        notes.append(String(format: "ℹ MOT2 CV=%.1f%%, mean=%.0fW, ICC≈%@", mot2Cv, mot2Mean, iccLabel))
        if consistent {
            notes.append(String(format: "✅ Multi-muscle MOT2 consistent (CV=%.1f%% ≤ 20%%)", mot2Cv))
        } else {
            notes.append(String(format: "⚠ Multi-muscle MOT2 inconsistent (CV=%.1f%% > 20%%) — may indicate local perfusion limitation", mot2Cv))
        }
        return PhysioMultiMuscleResult(
            consistent: consistent,
            mot2WattsByMuscle: byMuscle,
            mot2MeanWatts: PhysioMath.pyRound(mot2Mean, 1),
            mot2CvPct: PhysioMath.pyRound(mot2Cv, 1),
            iccEstimate: iccLabel,
            notes: notes
        )
    }
}
