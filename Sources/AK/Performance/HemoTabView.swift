import Foundation
import SwiftUI

struct AKPerfHemoTabView: View {
    private let frame: AKPerfFrame
    private let hasData: Bool
    private let scatterData: AKPerfScatterData?
    private let trendSeries: [AKPerfChartSeries]

    init(ride: Ride, settings: Settings) {
        _ = settings
        let session = AKPerfSessionData(ride: ride, settings: settings)
        let frame = session.plot
        self.frame = frame
        let colThb = ["thb", "total_hemoglobin", "total_hgb"].first(where: { frame.has($0) })
        let colSmo2: String?
        if frame.has("smo2_smooth") {
            colSmo2 = "smo2_smooth"
        } else if frame.has("smo2") {
            colSmo2 = "smo2"
        } else {
            colSmo2 = nil
        }
        guard let thbCol = colThb, let smo2Col = colSmo2 else {
            self.hasData = false
            self.scatterData = nil
            self.trendSeries = []
            return
        }
        self.hasData = true

        let thbSmooth: [Double]
        if frame.has("\(thbCol)_smooth") {
            thbSmooth = frame.values("\(thbCol)_smooth")
        } else {
            thbSmooth = AKPerfMath.centeredRollingMean(frame.values(thbCol), window: 10, minPeriods: 10)
        }
        let smo2TrendSeries: [Double]
        if frame.has("smo2") {
            smo2TrendSeries = AKPerfMath.centeredRollingMean(frame.values("smo2"), window: 10, minPeriods: 10)
        } else {
            smo2TrendSeries = frame.values(smo2Col)
        }

        // Scatter: pandas df.sample(min(len, 5000)) without replacement.
        let n = frame.count
        let wattsValues = frame.values("watts")
        var indices = Array(0..<n)
        if n > 5000 {
            indices = Array(indices.shuffled().prefix(5000))
        }
        let xSmo2 = frame.values(smo2Col)
        var points: [AKPerfScatterPoint] = []
        for i in indices {
            guard i < xSmo2.count, i < thbSmooth.count else { continue }
            let x = xSmo2[i]
            let y = thbSmooth[i]
            if !x.isFinite || !y.isFinite { continue }
            let colorValue: Double
            if frame.has("watts") {
                colorValue = i < wattsValues.count ? wattsValues[i] : Double.nan
                if !colorValue.isFinite { continue }
            } else {
                colorValue = 0.0
            }
            points.append(AKPerfScatterPoint(x: x, y: y, colorValue: colorValue))
        }
        self.scatterData = AKPerfScatterData(
            baseTitle: "Hemo-Scatter: SmO2 (Oś X) vs THb (Oś Y)",
            title: "Hemo-Scatter: SmO2 (Oś X) vs THb (Oś Y)",
            xLabel: "SmO2 (Saturacja) [%]",
            yLabel: "THb (Objętość Krwi) [a.u.]",
            points: points,
            correlation: Double.nan,
            slope: Double.nan,
            intercept: Double.nan,
            trendX: (Double.nan, Double.nan),
            colorScale: "Turbo",
            reverseX: true
        )

        let timeMin = frame.values("time_min")
        let timeRaw = frame.values("time")
        func timeLabel(_ i: Int) -> String {
            if i < timeRaw.count && timeRaw[i].isFinite {
                let wrapped = timeRaw[i].truncatingRemainder(dividingBy: 86400)
                return AKPerfMath.formatHMS(wrapped)
            }
            if i < timeMin.count && timeMin[i].isFinite {
                return AKPerfMath.formatHMS(timeMin[i] * 60.0)
            }
            return ""
        }
        var smo2Points: [AKPerfChartPoint] = []
        for i in 0..<min(timeMin.count, smo2TrendSeries.count) {
            let tStr = timeLabel(i)
            smo2Points.append(AKPerfChartPoint(
                x: timeMin[i], y: smo2TrendSeries[i],
                label: "\(tStr) SmO2: \(AKPerfMath.formatFixed(smo2TrendSeries[i], 1))%"
            ))
        }
        var thbPoints: [AKPerfChartPoint] = []
        for i in 0..<min(timeMin.count, thbSmooth.count) {
            let tStr = timeLabel(i)
            thbPoints.append(AKPerfChartPoint(
                x: timeMin[i], y: thbSmooth[i],
                label: "\(tStr) THb: \(AKPerfMath.formatFixed(thbSmooth[i], 2)) g/dL"
            ))
        }
        var series: [AKPerfChartSeries] = []
        series.append(AKPerfChartSeries(
            name: "SmO2", color: Color(akHex: "#ab63fa"), points: smo2Points, width: 2
        ))
        series.append(AKPerfChartSeries(
            name: "THb", color: Color(akHex: "#ffa15a"), points: thbPoints, width: 2, axis: 1
        ))
        // NOTE: watts_smooth_30s background trace needs a third hidden axis; not emitted by process_data.
        self.trendSeries = series
    }

    var body: some View {
        AKPerfPage {
            AKPerfHeader(text: "Profil Hemodynamiczny (Mechanika vs Metabolizm)")
            Text("Analiza relacji objętości krwi (THb) do saturacji (SmO2). Pozwala wykryć okluzję (ucisk) i limitery przepływu.")
                .font(.system(size: 12))
                .foregroundColor(AKPerfTheme.text)
            if frame.count == 0 {
                AKPerfCallout(kind: .error, text: "Brak danych. Najpierw wgraj plik.")
            } else if hasData, let scatter = scatterData {
                AKPerfScatterChart(
                    data: scatter,
                    annotations: [
                        AKPerfScatterAnnotation(
                            text: "Stres Metaboliczny\n(Wazodylatacja)",
                            color: Color(akHex: "#00cc96"), corner: .topLeft
                        ),
                        AKPerfScatterAnnotation(
                            text: "OKLUZJA / UCISK\n(Limit Przepływu)",
                            color: Color(akHex: "#ef553b"), corner: .bottomLeft
                        ),
                        AKPerfScatterAnnotation(
                            text: "Regeneracja\n(Napływ)",
                            color: Color(akHex: "#ffa15a"), corner: .topRight
                        ),
                    ],
                    height: 600,
                    xFormat: { AKPerfMath.formatFixed($0, 1) },
                    yFormat: { AKPerfMath.formatFixed($0, 1) },
                    colorFormat: { AKPerfMath.formatFixed($0, 0) },
                    colorLabel: "Moc [W]"
                )
                AKPerfSectionTitle(text: "Trendy w Czasie (Szukanie Rozjazdu)")
                AKPerfLineChart(
                    series: trendSeries,
                    title: "SmO2 vs THb w Czasie",
                    xLabel: "Czas [min]",
                    yLabel: "SmO2 [%]",
                    y2Label: "THb [g/dL]",
                    height: 450
                )
                AKPerfCallout(kind: .info, text: AKPerfCopy.hemoInterpretation)
            } else {
                AKPerfCallout(
                    kind: .warning,
                    text: "⚠️ Brak danych THb (Total Hemoglobin). Sensor Moxy/Train.Red powinien dostarczać tę kolumnę (często jako 'thb' lub 'total_hemoglobin'). Bez tego analiza hemodynamiczna jest niemożliwa."
                )
                Text("Dostępne kolumny w pliku: " + frame.keys.joined(separator: ", "))
                    .font(.system(size: 12))
                    .foregroundColor(AKPerfTheme.mutedText)
            }
        }
    }
}
