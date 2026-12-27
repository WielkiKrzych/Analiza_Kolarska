import Foundation

struct HistoryPowerSeriesMeta {
    let field: String
    let label: String
    let colorHex: String
}

struct HistoryPowerTrendMetric: Identifiable {
    let id: String
    let field: String
    let label: String
    let colorHex: String
    let latest: Double?
    let best: Double?
}

struct HistoryTrendPoint: Identifiable {
    let id: String
    let date: Date
    let value: Double
    let series: String
}

struct HistoryPowerTrendsData {
    let metrics: [HistoryPowerTrendMetric]
    let points: [HistoryTrendPoint]
    var isEmpty: Bool {
        points.isEmpty
    }
}

struct HistoryWeeklyAggregate: Identifiable {
    let id: String
    let weekEnd: Date
    let tss: Double
    let avgNP: Double?
    let avgWatts: Double?
    let durationMin: Double
    let trendNP: Double?
}

struct HistoryHistoricalTrendsData {
    let weekly: [HistoryWeeklyAggregate]
    let trendSlope: Double?
    let mmp5m: [HistoryTrendPoint]
    let mmp20m: [HistoryTrendPoint]
    let hrv: [HistoryTrendPoint]
    let hasMmp5m: Bool
    let hasMmp20m: Bool
    let hasHrv: Bool
    let totalSessions: Int
    let totalTSS: Double
    let totalHours: Double
    let avgWeeklyTSS: Double
}

/// Port of `modules/ui/power_trends_ui.py` and the historical-trends
/// aggregation from `modules/ui/trends_history.py`.
enum HistoryTrends {
    static let mmpSeries: [HistoryPowerSeriesMeta] = [
        HistoryPowerSeriesMeta(field: "mmp_5s", label: "5 s (sprint)", colorHex: "#FF6B6B"),
        HistoryPowerSeriesMeta(field: "mmp_1m", label: "1 min (VO₂)", colorHex: "#FFC83D"),
        HistoryPowerSeriesMeta(field: "mmp_5m", label: "5 min (VO₂max)", colorHex: "#4ECDC4"),
        HistoryPowerSeriesMeta(field: "mmp_20m", label: "20 min (FTP)", colorHex: "#8A7DFF"),
    ]

    static func mmpValue(_ record: HistorySessionRecord, field: String) -> Double? {
        switch field {
        case "mmp_5s": return record.mmp5s
        case "mmp_1m": return record.mmp1m
        case "mmp_5m": return record.mmp5m
        case "mmp_20m": return record.mmp20m
        default: return nil
        }
    }

    private static func sortedDated(
        _ sessions: [HistorySessionRecord]
    ) -> [(date: Date, record: HistorySessionRecord, order: Int)] {
        var rows: [(date: Date, record: HistorySessionRecord, order: Int)] = []
        for (index, record) in sessions.enumerated() {
            guard let date = HistoryDates.parseDay(record.date) else { continue }
            rows.append((date, record, index))
        }
        rows.sort { lhs, rhs in
            if lhs.date == rhs.date { return lhs.order < rhs.order }
            return lhs.date < rhs.date
        }
        return rows
    }

    static func powerTrends(sessions: [HistorySessionRecord]) -> HistoryPowerTrendsData {
        let rows = sortedDated(sessions).filter { row in
            mmpSeries.contains { mmpValue(row.record, field: $0.field) != nil }
        }
        var metrics: [HistoryPowerTrendMetric] = []
        var points: [HistoryTrendPoint] = []

        for meta in mmpSeries {
            var seriesValues: [(Date, Double)] = []
            var pointIndex = 0
            for row in rows {
                if let value = mmpValue(row.record, field: meta.field), value.isFinite {
                    seriesValues.append((row.date, value))
                    points.append(HistoryTrendPoint(
                        id: "\(meta.field)-\(pointIndex)",
                        date: row.date,
                        value: value,
                        series: meta.label
                    ))
                    pointIndex += 1
                }
            }
            let latest = seriesValues.last?.1
            let best = seriesValues.map { $0.1 }.max()
            metrics.append(HistoryPowerTrendMetric(
                id: meta.field,
                field: meta.field,
                label: meta.label,
                colorHex: meta.colorHex,
                latest: latest,
                best: best
            ))
        }
        return HistoryPowerTrendsData(metrics: metrics, points: points)
    }

    static func historicalTrends(
        sessions: [HistorySessionRecord], days: Int
    ) -> HistoryHistoricalTrendsData {
        let rows = sortedDated(sessions)

        // Summary (over every session returned for the selected range, like Python len(sessions)).
        var totalTSS = 0.0
        var totalMinutes = 0.0
        for record in sessions {
            if !record.tss.isNaN { totalTSS += record.tss }
            totalMinutes += Double(record.durationSec) / 60.0
        }
        let totalHours = totalMinutes / 60.0
        let avgWeeklyTSS = totalTSS / max(1.0, Double(days) / 7.0)

        // Weekly aggregation (pandas resample("W") — weeks ending Sunday).
        var weekly: [HistoryWeeklyAggregate] = []
        var trendSlope: Double? = nil
        if let first = rows.first?.date, let last = rows.last?.date {
            let firstWeek = HistoryDates.weekEndingSunday(first)
            let lastWeek = HistoryDates.weekEndingSunday(last)
            var buckets: [(Date, [HistorySessionRecord])] = []
            var cursor = firstWeek
            var guardCount = 0
            while cursor <= lastWeek && guardCount < 10000 {
                buckets.append((cursor, []))
                guard let next = HistoryDates.addDays(cursor, 7) else { break }
                cursor = next
                guardCount += 1
            }
            for row in rows {
                let weekEnd = HistoryDates.weekEndingSunday(row.date)
                if let idx = buckets.firstIndex(where: { $0.0 == weekEnd }) {
                    buckets[idx].1.append(row.record)
                }
            }
            var tssValues: [Double] = []
            var npValues: [Double?] = []
            for (weekEnd, records) in buckets {
                var tssSum = 0.0
                var npValid: [Double] = []
                var wattsValid: [Double] = []
                var minutes = 0.0
                for record in records {
                    if !record.tss.isNaN { tssSum += record.tss }
                    if !record.np.isNaN { npValid.append(record.np) }
                    if !record.avgWatts.isNaN { wattsValid.append(record.avgWatts) }
                    minutes += Double(record.durationSec) / 60.0
                }
                tssValues.append(tssSum)
                let avgNP: Double? = npValid.isEmpty ? nil : npValid.reduce(0.0, +) / Double(npValid.count)
                let avgWatts: Double? = wattsValid.isEmpty ? nil : wattsValid.reduce(0.0, +) / Double(wattsValid.count)
                npValues.append(avgNP)
                weekly.append(HistoryWeeklyAggregate(
                    id: HistoryDates.formatDay(weekEnd),
                    weekEnd: weekEnd,
                    tss: tssSum,
                    avgNP: avgNP,
                    avgWatts: avgWatts,
                    durationMin: minutes,
                    trendNP: nil
                ))
            }
            if weekly.count > 2 {
                let x = (0..<weekly.count).map { Double($0) }
                let y = npValues.map { $0 ?? 0.0 }
                if let fit = HistoryMath.linearRegression(x, y) {
                    trendSlope = fit.slope
                    var updated: [HistoryWeeklyAggregate] = []
                    for (index, item) in weekly.enumerated() {
                        let trendValue = fit.intercept + fit.slope * Double(index)
                        updated.append(HistoryWeeklyAggregate(
                            id: item.id,
                            weekEnd: item.weekEnd,
                            tss: item.tss,
                            avgNP: item.avgNP,
                            avgWatts: item.avgWatts,
                            durationMin: item.durationMin,
                            trendNP: trendValue
                        ))
                    }
                    weekly = updated
                }
            }
        }

        // MMP evolution points.
        var mmp5mPoints: [HistoryTrendPoint] = []
        var mmp20mPoints: [HistoryTrendPoint] = []
        var mmp5mCount = 0
        var mmp20mCount = 0
        for (index, row) in rows.enumerated() {
            if let value = row.record.mmp5m, value.isFinite {
                mmp5mPoints.append(HistoryTrendPoint(
                    id: "mmp5m-\(index)", date: row.date, value: value, series: "5min Power"
                ))
                mmp5mCount += 1
            }
            if let value = row.record.mmp20m, value.isFinite {
                mmp20mPoints.append(HistoryTrendPoint(
                    id: "mmp20m-\(index)", date: row.date, value: value, series: "20min Power"
                ))
                mmp20mCount += 1
            }
        }

        // HRV trend + 7-session rolling mean.
        let rmssdColumn: [Double] = rows.map { row in
            if let value = row.record.avgRmssd, value.isFinite { return value }
            return Double.nan
        }
        let rolling = HistoryMath.rollingMean(rmssdColumn, window: 7, minPeriods: 1)
        var hrvPoints: [HistoryTrendPoint] = []
        var hrvCount = 0
        for (index, row) in rows.enumerated() {
            let raw = rmssdColumn[index]
            if raw.isFinite {
                hrvPoints.append(HistoryTrendPoint(
                    id: "rmssd-\(index)", date: row.date, value: raw, series: "RMSSD"
                ))
                hrvCount += 1
            }
            if index < rolling.count {
                let value = rolling[index]
                if value.isFinite {
                    hrvPoints.append(HistoryTrendPoint(
                        id: "rmssd7-\(index)", date: row.date, value: value, series: "7-day Avg"
                    ))
                }
            }
        }

        return HistoryHistoricalTrendsData(
            weekly: weekly,
            trendSlope: trendSlope,
            mmp5m: mmp5mPoints,
            mmp20m: mmp20mPoints,
            hrv: hrvPoints,
            hasMmp5m: mmp5mCount > 2,
            hasMmp20m: mmp20mCount > 2,
            hasHrv: hrvCount > 2,
            totalSessions: sessions.count,
            totalTSS: totalTSS,
            totalHours: totalHours,
            avgWeeklyTSS: avgWeeklyTSS
        )
    }
}
