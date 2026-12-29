import Foundation
import SwiftUI


// MARK: - AKPerfHeartRateTabView view state
final class AKPerfHeartRateTabViewState: ObservableObject {
    @Published var startText: String = ""
    @Published var endText: String = ""
}

struct AKPerfHeartRateTabView: View {
    let settings: Settings
    private let frame: AKPerfFrame
    @StateObject private var state: AKPerfHeartRateTabViewState

    init(ride: Ride, settings: Settings) {
        self.settings = settings
        let session = AKPerfSessionData(ride: ride, settings: settings)
        self.frame = session.plot
        let time = session.plot.values("time")
        let minTime = AKPerfMath.nanMin(time)
        let maxTime = AKPerfMath.nanMax(time)
        let startDefault = minTime.isFinite ? AKPerfMath.formatHMS(minTime) : "00:00:00"
        let endDefault = maxTime.isFinite ? AKPerfMath.formatHMS(maxTime) : "00:00:00"
        let initial = AKPerfHeartRateTabViewState()
        initial.startText = startDefault
        initial.endText = endDefault
        _state = StateObject(wrappedValue: initial)
    }

    private var hrAvailable: Bool {
        return frame.count > 0 && frame.has("heartrate")
    }

    var body: some View {
        AKPerfPage {
            AKPerfMarkdownText(text: "### ❤️ Analiza Tętna")
            if frame.count == 0 {
                AKPerfCallout(kind: .error, text: "Brak danych.")
            } else if !frame.has("heartrate") {
                AKPerfCallout(kind: .warning, text: "⚠️ Brak danych tętna (HR) w wczytanym pliku.")
                AKPerfExpander(title: "Pokaż dostępne kolumny") {
                    Text(frame.keys.joined(separator: ", "))
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundColor(AKPerfTheme.text)
                        .textSelection(.enabled)
                }
            } else {
                heartRateContent
            }
        }
    }

    @ViewBuilder
    private var heartRateContent: some View {
        AKPerfMarkdownText(text: "#### Wybierz zakres analizy")
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Start (hh:mm:ss/mm:ss)")
                    .font(.system(size: 11))
                    .foregroundColor(AKPerfTheme.mutedText)
                TextField("Start", text: Binding(get: { state.startText }, set: { state.startText = $0 }))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 180)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Koniec (hh:mm:ss/mm:ss)")
                    .font(.system(size: 11))
                    .foregroundColor(AKPerfTheme.mutedText)
                TextField("Koniec", text: Binding(get: { state.endText }, set: { state.endText = $0 }))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 180)
            }
        }

        if let startS = AKPerfMath.parseTimeToSeconds(state.startText),
           let endS = AKPerfMath.parseTimeToSeconds(state.endText) {
            if startS >= endS {
                AKPerfCallout(kind: .error, text: "Czas końcowy musi być większy niż startowy.")
            } else {
                segmentContent(startS: startS, endS: endS)
            }
        } else {
            AKPerfCallout(kind: .error, text: "Nieprawidłowy format czasu. Użyj formatu HH:MM:SS lub MM:SS")
        }
    }

    private func segmentArrays(startS: Int, endS: Int) -> (time: [Double], hr: [Double]) {
        let times = frame.values("time")
        let hr = frame.values("heartrate")
        let n = min(times.count, hr.count)
        var segTime: [Double] = []
        var segHr: [Double] = []
        for i in 0..<n where times[i].isFinite && times[i] >= Double(startS) && times[i] <= Double(endS) {
            segTime.append(times[i])
            segHr.append(hr[i])
        }
        return (segTime, segHr)
    }

    private func hrChartSeries(time: [Double], hr: [Double]) -> [AKPerfChartSeries] {
        let smoothed = AKPerfMath.centeredRollingMean(hr, window: 10, minPeriods: 1)
        var pts: [AKPerfChartPoint] = []
        for i in 0..<min(time.count, smoothed.count) {
            let timeStr = AKPerfMath.formatHMS(time[i].truncatingRemainder(dividingBy: 86400))
            let y = smoothed[i]
            pts.append(AKPerfChartPoint(
                x: time[i], y: y,
                label: "\(timeStr) (\(AKPerfMath.formatFixed(time[i], 0))s) HR: \(AKPerfMath.formatFixed(y, 1)) bpm"
            ))
        }
        return [AKPerfChartSeries(
            name: "HR (10s avg)", color: Color(akHex: "#d62728"),
            points: pts, width: 2
        )]
    }

    @ViewBuilder
    private func segmentContent(startS: Int, endS: Int) -> some View {
        let seg = segmentArrays(startS: startS, endS: endS)
        if seg.time.isEmpty {
            AKPerfCallout(kind: .info, text: "Brak danych w wybranym zakresie.")
        } else {
            let duration = endS - startS
            let minutes = duration / 60
            let seconds = duration % 60
            Text("Analizowany fragment: \(minutes) min \(seconds) s")
                .font(.system(size: 11))
                .foregroundColor(AKPerfTheme.mutedText)
            let avgHr = AKPerfMath.nanMean(seg.hr)
            let minHr = AKPerfMath.nanMin(seg.hr)
            let maxHr = AKPerfMath.nanMax(seg.hr)
            HStack(alignment: .top, spacing: 10) {
                AKPerfMetricCard(label: "Średnie HR", value: "\(AKPerfMath.formatFixed(avgHr, 0)) bpm")
                AKPerfMetricCard(label: "Min HR", value: "\(AKPerfMath.formatFixed(minHr, 0)) bpm")
                AKPerfMetricCard(label: "Max HR", value: "\(AKPerfMath.formatFixed(maxHr, 0)) bpm")
            }
            AKPerfDivider()
            AKPerfLineChart(
                series: hrChartSeries(time: seg.time, hr: seg.hr),
                hlines: [AKPerfChartHLine(y: avgHr, color: .white.opacity(0.5), dashed: true, label: "Avg")],
                title: "Wykres Tętna (HR) - Średnia Krocząca 10s",
                xLabel: "Czas (s)",
                yLabel: "Tętno (bpm)",
                height: 500,
                showLegend: false
            )
        }
    }
}
