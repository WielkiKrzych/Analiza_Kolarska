import Foundation

/// Numeric helpers matching the pandas/numpy behaviour used by the Python
/// pipeline (skip-NaN means, centred and trailing rolling means, limited
/// linear interpolation, forward/backward fills).
enum CoreNumericSeries {
    static func mean(_ values: [Double]) -> Double {
        var sum = 0.0
        var count = 0
        for value in values where value.isFinite {
            sum += value
            count += 1
        }
        guard count > 0 else { return Double.nan }
        if sum.isFinite {
            return sum / Double(count)
        }
        return stableMean(values)
    }

    /// pandas `rolling(window, min_periods:).mean()` (trailing window, skips NaN).
    static func rollingMean(_ values: [Double], window: Int, minPeriods: Int) -> [Double] {
        guard !values.isEmpty else { return [] }
        guard window > 0 else {
            return Array(repeating: Double.nan, count: values.count)
        }
        var result = Array(repeating: Double.nan, count: values.count)
        var sum = 0.0
        var finiteCount = 0
        var queue: [Double] = []
        queue.reserveCapacity(min(window, values.count))
        for index in values.indices {
            let value = values[index]
            if value.isFinite {
                sum += value
                finiteCount += 1
            }
            queue.append(value)
            if queue.count > window {
                let removed = queue.removeFirst()
                if removed.isFinite {
                    sum -= removed
                    finiteCount -= 1
                }
            }
            if finiteCount >= minPeriods && finiteCount > 0 {
                if sum.isFinite {
                    result[index] = sum / Double(finiteCount)
                } else {
                    result[index] = stableMean(queue)
                }
            }
        }
        return result
    }

    /// pandas `rolling(window, center=True).mean().bfill().ffill()` with the
    /// default `min_periods == window`. Every NaN is filled by the next/previous
    /// valid value, so an all-NaN input stays all-NaN.
    static func centeredRollingMean(_ values: [Double], window: Int) -> [Double] {
        guard !values.isEmpty else { return [] }
        let count = values.count
        var result = Array(repeating: Double.nan, count: count)
        guard window > 0 else { return result }
        let left = window / 2
        let right = window - 1 - left
        for index in 0..<count {
            let start = index - left
            let end = index + right
            guard start >= 0, end < count else { continue }
            var sum = 0.0
            var valid = 0
            var hasNaN = false
            for j in start...end {
                let value = values[j]
                if !value.isFinite {
                    hasNaN = true
                    break
                }
                sum += value
                valid += 1
            }
            if !hasNaN && valid == window {
                if sum.isFinite {
                    result[index] = sum / Double(window)
                } else {
                    result[index] = stableMean(values[start...end])
                }
            }
        }
        return ffillAll(bfillAll(result))
    }

    /// pandas `Series.interpolate(method: "linear", limit: limit)` (default
    /// forward limit direction). Leading NaNs stay NaN; interior gaps fill the
    /// first `limit` points linearly between the surrounding valid points;
    /// trailing gaps fill the first `limit` points with the last valid value.
    static func linearInterpolateForwardLimited(_ values: [Double], limit: Int) -> [Double] {
        guard !values.isEmpty else { return [] }
        var result = Array(repeating: Double.nan, count: values.count)
        let validIndices = values.indices.filter { values[$0].isFinite }
        guard !validIndices.isEmpty else { return result }

        if let first = validIndices.first {
            for i in 0..<first { result[i] = Double.nan }
        }

        for pairIndex in 0..<(validIndices.count - 1) {
            let left = validIndices[pairIndex]
            let right = validIndices[pairIndex + 1]
            result[left] = values[left]
            let gap = right - left - 1
            guard gap > 0 else { continue }
            let fillCount = min(gap, limit)
            if fillCount > 0 {
                let yLeft = values[left]
                let yRight = values[right]
                let span = Double(right - left)
                for step in 1...fillCount {
                    result[left + step] = interpolate(
                        yLeft, yRight, fraction: Double(step) / span
                    )
                }
            }
        }

        if let last = validIndices.last {
            result[last] = values[last]
            let trailing = values.count - last - 1
            if trailing > 0 {
                let fillCount = min(trailing, limit)
                if fillCount > 0 {
                    for step in 1...fillCount {
                        result[last + step] = values[last]
                    }
                }
            }
        }

        return result
    }

    static func linearInterpolateUnlimited(_ values: [Double]) -> [Double] {
        linearInterpolateForwardLimited(values, limit: Int.max)
    }

    static func ffillAll(_ values: [Double]) -> [Double] {
        var result = values
        var last: Double?
        for i in result.indices {
            if !result[i].isFinite {
                result[i] = last ?? Double.nan
            } else {
                last = result[i]
            }
        }
        return result
    }

    static func bfillAll(_ values: [Double]) -> [Double] {
        var result = values
        var next: Double?
        for i in result.indices.reversed() {
            if !result[i].isFinite {
                result[i] = next ?? Double.nan
            } else {
                next = result[i]
            }
        }
        return result
    }

    /// pandas `ffill(limit:)`: fill at most `limit` consecutive NaNs after a
    /// valid observation.
    static func ffillLimited(_ values: [Double], limit: Int) -> [Double] {
        var result = values
        var last: Double?
        var filled = 0
        for i in result.indices {
            let value = result[i]
            if !value.isFinite {
                if let last, filled < limit {
                    result[i] = last
                    filled += 1
                } else {
                    result[i] = Double.nan
                }
            } else {
                last = value
                filled = 0
            }
        }
        return result
    }

    /// pandas `bfill(limit:)`: fill at most `limit` consecutive NaNs before a
    /// valid observation.
    static func bfillLimited(_ values: [Double], limit: Int) -> [Double] {
        var result = values
        var next: Double?
        var filled = 0
        for i in result.indices.reversed() {
            let value = result[i]
            if !value.isFinite {
                if let next, filled < limit {
                    result[i] = next
                    filled += 1
                } else {
                    result[i] = Double.nan
                }
            } else {
                next = value
                filled = 0
            }
        }
        return result
    }

    /// Python `round(value, digits)` for the positive scores used in this module.
    static func round(_ value: Double, digits: Int) -> Double {
        guard value.isFinite else { return value }
        let factor = pow(10.0, Double(digits))
        return (value * factor).rounded() / factor
    }

    /// Overflow-safe mean over finite values. Used only as a fallback when a
    /// plain sum overflows to infinity; normal inputs keep the exact sum/count
    /// path above.
    private static func stableMean<S: Sequence>(_ values: S) -> Double where S.Element == Double {
        var mean = 0.0
        var count = 0
        for value in values where value.isFinite {
            count += 1
            if count == 1 {
                mean = value
            } else {
                let previous = Double(count - 1)
                let total = Double(count)
                let candidate = mean * (previous / total) + value / total
                if candidate.isFinite {
                    mean = candidate
                } else {
                    let half = mean / 2.0 + value / 2.0
                    mean = half.isFinite ? half : mean
                }
            }
        }
        return count == 0 ? Double.nan : mean
    }

    private static func interpolate(_ yLeft: Double, _ yRight: Double, fraction: Double) -> Double {
        let delta = yRight - yLeft
        if delta.isFinite {
            let value = yLeft + delta * fraction
            if value.isFinite { return value }
        }
        let weighted = yLeft * (1.0 - fraction) + yRight * fraction
        if weighted.isFinite { return weighted }
        return fraction < 0.5 ? yLeft : yRight
    }
}
