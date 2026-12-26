import Foundation

public enum PhysioStepDetection {

    internal struct StepSegment {
        var start: Double
        var end: Double
        var avgPower: Double
    }

    internal struct RawStep {
        var start: Double
        var end: Double
        var duration: Double
        var avgPower: Double
    }

    /// pandas truthiness guard for optional numeric values.
    static func truthy(_ v: Double?) -> Bool {
        guard let v = v else { return false }
        return v != 0
    }

    static func value(_ col: [Double], _ idx: Int) -> Double {
        return idx < col.count ? col[idx] : Double.nan
    }

    /// detect_step_test_range from modules/calculations/step_detection.py
    public static func detectStepTestRange(
        _ frame: PhysioFrame,
        powerColumn: String = "watts",
        timeColumn: String = "time",
        minStepDuration: Int = 120,
        maxStepDuration: Int = 240,
        minPowerIncrement: Int = 15,
        maxPowerIncrement: Int = 40,
        minSteps: Int = 4,
        powerVariationThreshold: Double = 0.15,
        endPowerDropThreshold: Double = 0.5
    ) -> PhysioStepTestRange? {
        if frame.rowCount == 0 || frame.col(powerColumn) == nil || frame.col(timeColumn) == nil {
            return nil
        }
        let timeRaw = frame.colOrEmpty(timeColumn)
        let powerRaw = frame.colOrEmpty(powerColumn)
        // sort_values(time_column).reset_index(drop=True)
        var order = Array(0..<frame.rowCount)
        order.sort { a, b in
            let ta = value(timeRaw, a)
            let tb = value(timeRaw, b)
            if ta.isNaN && tb.isNaN { return a < b }
            if ta.isNaN { return false }
            if tb.isNaN { return true }
            if ta == tb { return a < b }
            return ta < tb
        }
        let time = order.map { value(timeRaw, $0) }
        let power = order.map { value(powerRaw, $0) }

        let minTime = PhysioMath.minValue(time)
        let maxTime = PhysioMath.maxValue(time)
        let totalDuration = maxTime - minTime

        if totalDuration < Double(minStepDuration * minSteps) {
            return PhysioStepTestRange(
                startTime: minTime, endTime: maxTime, steps: [], minPower: 0, maxPower: 0,
                isValid: false, notes: [String(format: "Data too short (%.0fs)", totalDuration)]
            )
        }

        let segmentDuration = 30
        var segments: [StepSegment] = []
        var t = Int(minTime)
        let tStop = Int(maxTime) - segmentDuration
        while t <= tStop {
            var sumPower = 0.0
            var countPower = 0
            var rowCountSeg = 0
            for i in 0..<time.count {
                let tv = time[i]
                if tv >= Double(t) && tv < Double(t + segmentDuration) {
                    rowCountSeg += 1
                    if !power[i].isNaN {
                        sumPower += power[i]
                        countPower += 1
                    }
                }
            }
            if rowCountSeg >= 5 {
                let avg = countPower > 0 ? sumPower / Double(countPower) : Double.nan
                segments.append(StepSegment(start: Double(t), end: Double(t + segmentDuration), avgPower: avg))
            }
            t += segmentDuration
        }

        if segments.count < minSteps * 4 {
            return PhysioStepTestRange(
                startTime: minTime, endTime: maxTime, steps: [], minPower: 0, maxPower: 0,
                isValid: false, notes: ["Not enough segments"]
            )
        }

        let powerTol = 10.0
        var stepsRaw: [RawStep] = []
        var currSeg: [StepSegment] = [segments[0]]
        for i in 1..<segments.count {
            let currMean = PhysioMath.npMean(currSeg.map { $0.avgPower })
            if abs(segments[i].avgPower - currMean) <= powerTol {
                currSeg.append(segments[i])
            } else {
                let avg = PhysioMath.npMean(currSeg.map { $0.avgPower })
                stepsRaw.append(RawStep(
                    start: currSeg[0].start,
                    end: currSeg[currSeg.count - 1].end,
                    duration: currSeg[currSeg.count - 1].end - currSeg[0].start,
                    avgPower: avg
                ))
                currSeg = [segments[i]]
            }
        }
        if !currSeg.isEmpty {
            let avg = PhysioMath.npMean(currSeg.map { $0.avgPower })
            stepsRaw.append(RawStep(
                start: currSeg[0].start,
                end: currSeg[currSeg.count - 1].end,
                duration: currSeg[currSeg.count - 1].end - currSeg[0].start,
                avgPower: avg
            ))
        }

        let validSteps = stepsRaw.filter {
            $0.duration >= Double(minStepDuration) && $0.duration <= Double(maxStepDuration + 60)
        }
        if validSteps.count < minSteps {
            return PhysioStepTestRange(
                startTime: minTime, endTime: maxTime, steps: [], minPower: 0, maxPower: 0,
                isValid: false, notes: ["Only \(validSteps.count) valid duration steps"]
            )
        }

        let bestSeq = findLongestStepSequence(validSteps, minPowerIncrement: minPowerIncrement, maxPowerIncrement: maxPowerIncrement)
        if bestSeq.count < minSteps {
            return PhysioStepTestRange(
                startTime: minTime, endTime: maxTime, steps: [], minPower: 0, maxPower: 0,
                isValid: false, notes: ["Best sequence too small (\(bestSeq.count))"]
            )
        }

        let lastEnd = bestSeq[bestSeq.count - 1].end
        let maxP = bestSeq[bestSeq.count - 1].avgPower
        var testEnd = maxTime
        var afterPower: [Double] = []
        var afterTime: [Double] = []
        for i in 0..<time.count where time[i] > lastEnd {
            afterPower.append(power[i])
            afterTime.append(time[i])
        }
        if !afterPower.isEmpty {
            let powerAfter = PhysioMath.rollingMean(afterPower, window: 10, minPeriods: 3)
            for idx in 0..<powerAfter.count {
                if !powerAfter[idx].isNaN && powerAfter[idx] < maxP * endPowerDropThreshold {
                    testEnd = afterTime[idx]
                    break
                }
            }
        }

        var detected: [PhysioDetectedStep] = []
        for (i, p) in bestSeq.enumerated() {
            let diff = i == 0 ? 0.0 : p.avgPower - bestSeq[i - 1].avgPower
            detected.append(PhysioDetectedStep(
                stepNumber: i + 1,
                startTime: p.start,
                endTime: p.end,
                durationSec: p.duration,
                avgPower: p.avgPower,
                powerDiffFromPrev: diff
            ))
        }

        return PhysioStepTestRange(
            startTime: bestSeq[0].start,
            endTime: testEnd,
            steps: detected,
            minPower: bestSeq[0].avgPower,
            maxPower: maxP,
            isValid: true,
            notes: ["Detected \(detected.count) steps"]
        )
    }

    static func findLongestStepSequence(
        _ validSteps: [RawStep],
        minPowerIncrement: Int,
        maxPowerIncrement: Int
    ) -> [RawStep] {
        if validSteps.isEmpty { return [] }
        let n = validSteps.count
        if n <= 1 { return validSteps }
        var dp = [Int](repeating: 1, count: n)
        var parent = [Int](repeating: -1, count: n)
        var bestLength = 1
        var bestEndIdx = 0
        for i in 1..<n {
            var bestPrev = -1
            var bestPrevLen = 0
            for j in 0..<i {
                let diff = validSteps[i].avgPower - validSteps[j].avgPower
                if Double(minPowerIncrement) <= diff && diff <= Double(maxPowerIncrement) {
                    if dp[j] > bestPrevLen {
                        bestPrevLen = dp[j]
                        bestPrev = j
                    }
                }
            }
            if bestPrev >= 0 {
                dp[i] = bestPrevLen + 1
                parent[i] = bestPrev
                if dp[i] > bestLength {
                    bestLength = dp[i]
                    bestEndIdx = i
                }
            }
        }
        var seq: [RawStep] = []
        var idx = bestEndIdx
        while idx >= 0 {
            seq.append(validSteps[idx])
            idx = parent[idx]
        }
        return seq.reversed()
    }

    internal struct LoadPhaseSplit {
        var increasing: PhysioFrame
        var decreasing: PhysioFrame
    }

    static func subsetFrame(_ frame: PhysioFrame, indices: [Int]) -> PhysioFrame {
        var cols: [String: [Double]] = [:]
        for (key, values) in frame.columns {
            var out: [Double] = []
            out.reserveCapacity(indices.count)
            for i in indices {
                out.append(i < values.count ? values[i] : Double.nan)
            }
            cols[key] = out
        }
        return PhysioFrame(columns: cols, rowCount: indices.count)
    }

    /// segment_load_phases
    public static func segmentLoadPhases(
        _ frame: PhysioFrame,
        powerCol: String = "watts",
        timeCol: String = "time",
        minPhaseDuration: Int = 180
    ) -> (inc: PhysioFrame, dec: PhysioFrame) {
        let empty = PhysioFrame(columns: [:], rowCount: 0)
        if frame.rowCount == 0 || frame.col(powerCol) == nil {
            return (frame, empty)
        }
        let power = frame.colOrEmpty(powerCol)
        let time = frame.colOrEmpty(timeCol)
        let sWattsRaw = PhysioMath.rollingMean(power, window: 30, minPeriods: 30, center: true)
        var sWatts = sWattsRaw
        for i in 0..<sWatts.count where sWatts[i].isNaN {
            sWatts[i] = power[i]
        }
        let maxIdx = PhysioMath.argMax(sWatts)
        let peakTime = value(time, maxIdx)
        var incIdx: [Int] = []
        var decIdx: [Int] = []
        for i in 0..<frame.rowCount {
            let tv = value(time, i)
            if tv <= peakTime { incIdx.append(i) } else { decIdx.append(i) }
        }
        let incFrame = subsetFrame(frame, indices: incIdx)
        let decFrame = subsetFrame(frame, indices: decIdx)
        let incTime = incFrame.colOrEmpty(timeCol)
        let incDur: Double
        if incFrame.rowCount > 0 {
            incDur = (PhysioMath.maxValue(incTime)) - (PhysioMath.minValue(incTime))
        } else {
            incDur = 0
        }
        if incDur < Double(minPhaseDuration) {
            return (frame, empty)
        }
        return (incFrame, decFrame)
    }
}
