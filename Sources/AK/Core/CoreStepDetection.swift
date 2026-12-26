import Foundation

public struct CoreDetectedStep: Equatable, Sendable {
    public var stepNumber: Int
    public var startTime: Double
    public var endTime: Double
    public var durationSec: Double
    public var avgPower: Double
    public var powerDiffFromPrev: Double

    public init(
        stepNumber: Int,
        startTime: Double,
        endTime: Double,
        durationSec: Double,
        avgPower: Double,
        powerDiffFromPrev: Double = 0.0
    ) {
        self.stepNumber = stepNumber
        self.startTime = startTime
        self.endTime = endTime
        self.durationSec = durationSec
        self.avgPower = avgPower
        self.powerDiffFromPrev = powerDiffFromPrev
    }
}

public struct CoreStepTestRange: Equatable, Sendable {
    public var startTime: Double
    public var endTime: Double
    public var steps: [CoreDetectedStep]
    public var minPower: Double
    public var maxPower: Double
    public var isValid: Bool
    public var notes: [String]

    public init(
        startTime: Double,
        endTime: Double,
        steps: [CoreDetectedStep],
        minPower: Double,
        maxPower: Double,
        isValid: Bool = true,
        notes: [String] = []
    ) {
        self.startTime = startTime
        self.endTime = endTime
        self.steps = steps
        self.minPower = minPower
        self.maxPower = maxPower
        self.isValid = isValid
        self.notes = notes
    }
}

/// Step-test boundary detection ported from
/// `modules/calculations/step_detection.py:detect_step_test_range`.
public enum CoreStepDetection {
    private struct StepDraft {
        var start: Double
        var end: Double
        var duration: Double
        var avgPower: Double
    }

    public static func detectStepTestRange(
        _ ride: Ride,
        powerColumn: String = "power",
        timeColumn: String = "time",
        minStepDuration: Int = 120,
        maxStepDuration: Int = 240,
        minPowerIncrement: Int = 15,
        maxPowerIncrement: Int = 40,
        minSteps: Int = 4,
        powerVariationThreshold: Double = 0.15,
        endPowerDropThreshold: Double = 0.5
    ) -> CoreStepTestRange? {
        guard ride.rowCount > 0,
              ride.hasColumn(powerColumn),
              ride.hasColumn(timeColumn) else {
            return nil
        }

        let times = ride[timeColumn]
        let powers = ride[powerColumn]
        guard !times.isEmpty, times.count == powers.count else {
            // Row counts are kept aligned by Ride; an alias extra could differ
            // only if the caller mutated `columns` directly.
            return nil
        }

        // Stable sort by time, NaN timestamps last (pandas sort_values).
        let order = times.indices.sorted { lhs, rhs in
            let lt = times[lhs]
            let rt = times[rhs]
            if lt.isNaN && rt.isNaN { return lhs < rhs }
            if lt.isNaN { return false }
            if rt.isNaN { return true }
            if lt == rt { return lhs < rhs }
            return lt < rt
        }
        let sortedTime = order.map { times[$0] }
        let sortedPower = order.map { powers[$0] }

        let finiteTimes = sortedTime.filter { $0.isFinite }
        guard let minTime = finiteTimes.first, let maxTime = finiteTimes.last else {
            return nil
        }
        let totalDuration = maxTime - minTime
        guard totalDuration.isFinite else {
            return CoreStepTestRange(
                startTime: minTime,
                endTime: maxTime,
                steps: [],
                minPower: 0,
                maxPower: 0,
                isValid: false,
                notes: ["Invalid time range"]
            )
        }

        if totalDuration < Double(minStepDuration) * Double(minSteps) {
            return CoreStepTestRange(
                startTime: minTime,
                endTime: maxTime,
                steps: [],
                minPower: 0,
                maxPower: 0,
                isValid: false,
                notes: ["Data too short (\(CoreFormatting.fixed(totalDuration, 0))s)"]
            )
        }

        let segmentDuration = 30
        struct Segment {
            var start: Double
            var end: Double
            var avgPower: Double
        }
        var segments: [Segment] = []
        guard let startT = safeTruncatedInt(minTime),
              let maxT = safeTruncatedInt(maxTime) else {
            return CoreStepTestRange(
                startTime: minTime,
                endTime: maxTime,
                steps: [],
                minPower: 0,
                maxPower: 0,
                isValid: false,
                notes: ["Invalid time range"]
            )
        }
        let (stopT, stopOverflow) = maxT.subtractingReportingOverflow(segmentDuration - 1)
        let windowSpan = Double(stopT) - Double(startT)
        let maxWindowSpan = Double(maxStepWindows) * Double(segmentDuration)
        if stopOverflow || !windowSpan.isFinite || windowSpan > maxWindowSpan {
            return CoreStepTestRange(
                startTime: minTime,
                endTime: maxTime,
                steps: [],
                minPower: 0,
                maxPower: 0,
                isValid: false,
                notes: ["Time span too large"]
            )
        }
        var lowerBound = 0
        var upperBound = 0
        if startT < stopT {
            var t = startT
            let maxSegments = maxStepWindows
            var segmentsScanned = 0
            while t < stopT && segmentsScanned < maxSegments {
                let tLow = Double(t)
                let tHigh = Double(t + segmentDuration)
                while lowerBound < sortedTime.count && !(sortedTime[lowerBound] >= tLow) {
                    lowerBound += 1
                }
                while upperBound < sortedTime.count && sortedTime[upperBound] < tHigh {
                    upperBound += 1
                }
                let count = upperBound - lowerBound
                if count >= 5 {
                    let segmentPowers = sortedPower[lowerBound..<upperBound].map { $0 }
                    segments.append(
                        Segment(
                            start: tLow,
                            end: tHigh,
                            avgPower: CoreNumericSeries.mean(segmentPowers)
                        )
                    )
                }
                t += segmentDuration
                segmentsScanned += 1
            }
        }

        if segments.isEmpty || segments.count / 4 < minSteps {
            return CoreStepTestRange(
                startTime: minTime,
                endTime: maxTime,
                steps: [],
                minPower: 0,
                maxPower: 0,
                isValid: false,
                notes: ["Not enough segments"]
            )
        }

        let powerTolerance = 10.0
        var stepsRaw: [StepDraft] = []
        var currentPowers: [Double] = [segments[0].avgPower]
        var currentStart = segments[0].start
        var currentEnd = segments[0].end

        func closeCurrentStep() {
            stepsRaw.append(
                StepDraft(
                    start: currentStart,
                    end: currentEnd,
                    duration: currentEnd - currentStart,
                    avgPower: numpyMean(currentPowers)
                )
            )
        }

        for index in 1..<segments.count {
            let segment = segments[index]
            let currentMean = numpyMean(currentPowers)
            if abs(segment.avgPower - currentMean) <= powerTolerance {
                currentPowers.append(segment.avgPower)
                currentEnd = segment.end
            } else {
                closeCurrentStep()
                currentPowers = [segment.avgPower]
                currentStart = segment.start
                currentEnd = segment.end
            }
        }
        closeCurrentStep()

        let validSteps = stepsRaw.filter {
            $0.duration >= Double(minStepDuration) && $0.duration <= Double(maxStepDuration) + 60
        }
        if validSteps.count < minSteps {
            return CoreStepTestRange(
                startTime: minTime,
                endTime: maxTime,
                steps: [],
                minPower: 0,
                maxPower: 0,
                isValid: false,
                notes: ["Only \(validSteps.count) valid duration steps"]
            )
        }

        let bestSequence = findLongestStepSequence(
            validSteps,
            minPowerIncrement: Double(minPowerIncrement),
            maxPowerIncrement: Double(maxPowerIncrement)
        )
        if bestSequence.isEmpty || bestSequence.count < minSteps {
            return CoreStepTestRange(
                startTime: minTime,
                endTime: maxTime,
                steps: [],
                minPower: 0,
                maxPower: 0,
                isValid: false,
                notes: ["Best sequence too small (\(bestSequence.count))"]
            )
        }

        let lastStep = bestSequence[bestSequence.count - 1]
        let lastEnd = lastStep.end
        let maxPower = lastStep.avgPower
        var testEnd = maxTime

        let afterIndices = sortedTime.indices.filter { sortedTime[$0] > lastEnd }
        if !afterIndices.isEmpty {
            let afterTimes = afterIndices.map { sortedTime[$0] }
            let afterPower = afterIndices.map { sortedPower[$0] }
            let rolling = CoreNumericSeries.rollingMean(afterPower, window: 10, minPeriods: 3)
            for index in rolling.indices {
                let meanPower = rolling[index]
                if meanPower.isNaN { continue }
                if meanPower < maxPower * endPowerDropThreshold {
                    testEnd = afterTimes[index]
                    break
                }
            }
        }

        var detected: [CoreDetectedStep] = []
        for (index, step) in bestSequence.enumerated() {
            let diff = index == 0 ? 0.0 : step.avgPower - bestSequence[index - 1].avgPower
            detected.append(
                CoreDetectedStep(
                    stepNumber: index + 1,
                    startTime: step.start,
                    endTime: step.end,
                    durationSec: step.duration,
                    avgPower: step.avgPower,
                    powerDiffFromPrev: diff
                )
            )
        }

        return CoreStepTestRange(
            startTime: bestSequence[0].start,
            endTime: testEnd,
            steps: detected,
            minPower: bestSequence[0].avgPower,
            maxPower: maxPower,
            isValid: true,
            notes: ["Detected \(detected.count) steps"]
        )
    }

    /// Upper bound on 30 s windows scanned by `detectStepTestRange`; protects
    /// against pathological spans without affecting normal sessions.
    private static let maxStepWindows = 1_000_000

    /// Truncating Double -> Int conversion that returns nil instead of trapping
    /// for NaN, infinities, or values outside the Int range.
    private static func safeTruncatedInt(_ value: Double) -> Int? {
        guard value.isFinite else { return nil }
        let truncated = value.rounded(.towardZero)
        guard truncated >= Double(Int.min), truncated < Double(Int.max) else {
            return nil
        }
        return Int(truncated)
    }

    /// numpy mean used by step grouping: propagates NaN and returns NaN for
    /// an empty list.
    private static func numpyMean(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return Double.nan }
        var sum = 0.0
        for value in values {
            if value.isNaN { return Double.nan }
            sum += value
        }
        return sum / Double(values.count)
    }

    /// `_find_longest_step_sequence` — O(n²) DP with the same tie-breaking as
    /// the Python implementation (strict `>` keeps the earliest predecessor).
    private static func findLongestStepSequence(
        _ validSteps: [StepDraft],
        minPowerIncrement: Double,
        maxPowerIncrement: Double
    ) -> [StepDraft] {
        guard !validSteps.isEmpty else { return [] }
        if validSteps.count <= 1 { return validSteps }

        let n = validSteps.count
        var dp = Array(repeating: 1, count: n)
        var parent = Array(repeating: -1, count: n)
        var bestLength = 1
        var bestEndIndex = 0

        for i in 1..<n {
            var bestPrev = -1
            var bestPrevLength = 0
            for j in 0..<i {
                let diff = validSteps[i].avgPower - validSteps[j].avgPower
                if diff >= minPowerIncrement && diff <= maxPowerIncrement {
                    if dp[j] > bestPrevLength {
                        bestPrevLength = dp[j]
                        bestPrev = j
                    }
                }
            }
            if bestPrev >= 0 {
                dp[i] = bestPrevLength + 1
                parent[i] = bestPrev
                if dp[i] > bestLength {
                    bestLength = dp[i]
                    bestEndIndex = i
                }
            }
        }

        var sequence: [StepDraft] = []
        var index = bestEndIndex
        while index >= 0 {
            sequence.append(validSteps[index])
            index = parent[index]
        }
        return Array(sequence.reversed())
    }
}
