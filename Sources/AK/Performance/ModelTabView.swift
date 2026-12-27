import Foundation
import SwiftUI

struct AKPerfModelTabView: View {
    let settings: Settings
    private let model: AKPerfCPModel

    init(ride: Ride, settings: Settings) {
        self.settings = settings
        let session = AKPerfSessionData(ride: ride, settings: settings)
        self.model = AKPerfCPModel.fit(frame: session.plot, cp: settings.cp, wPrime: settings.wPrime)
    }

    private var chartSeries: [AKPerfChartSeries] {
        var actualPts: [AKPerfChartPoint] = []
        for point in model.actualPoints where point.x.isFinite && point.y.isFinite {
            actualPts.append(AKPerfChartPoint(
                x: point.x, y: point.y,
                label: "\(AKPerfMath.formatFixed(point.y, 0)) W"
            ))
        }
        var theoryPts: [AKPerfChartPoint] = []
        for point in model.theoryPoints where point.x.isFinite && point.y.isFinite {
            theoryPts.append(AKPerfChartPoint(
                x: point.x, y: point.y,
                label: "\(AKPerfMath.formatFixed(point.y, 0)) W"
            ))
        }
        return [
            AKPerfChartSeries(
                name: "MMP (Plik)", color: Color(akHex: "#00cc96"),
                points: actualPts, width: 1, axis: 0, mode: .scatter
            ),
            AKPerfChartSeries(
                name: "Model: \(AKPerfMath.formatFixed(model.modeledCP, 0))W",
                color: Color(akHex: "#ef553b"),
                points: theoryPts, width: 1.5, dashed: true, axis: 0, mode: .line
            ),
        ]
    }

    var body: some View {
        AKPerfPage {
            AKPerfHeader(text: "Matematyczny Model CP (Critical Power Estimation)")
            AKPerfMarkdownText(text: AKPerfCopy.modelIntro)

            switch model.status {
            case .tooLittleData:
                AKPerfCallout(kind: .warning, text: "Za mało danych (wymagane min. 20 minut jazdy z pomiarem mocy).")
            case .tooFewDurations:
                AKPerfCallout(
                    kind: .warning,
                    text: "Trening jest zbyt krótki lub brakuje mocnych odcinków, by zbudować wiarygodny model CP (wymagane wysiłki > 3 min i > 10 min)."
                )
            case .ok:
                HStack(alignment: .top, spacing: 10) {
                    AKPerfMetricCard(
                        label: "Estymowane CP (z pliku)",
                        value: "\(AKPerfMath.formatFixed(model.modeledCP, 0)) W",
                        delta: "\(AKPerfMath.formatFixed(model.modeledCP - settings.cp, 0)) W vs Ustawienia",
                        deltaColor: .normal,
                        help: "Moc Krytyczna wyliczona z Twoich najmocniejszych odcinków w tym pliku."
                    )
                    AKPerfMetricCard(
                        label: "Estymowane W'",
                        value: "\(AKPerfMath.formatFixed(model.modeledWPrime, 0)) J",
                        delta: "\(AKPerfMath.formatFixed(model.modeledWPrime - settings.wPrime, 0)) J vs Ustawienia",
                        deltaColor: .normal,
                        help: "Pojemność beztlenowa wyliczona z modelu."
                    )
                    AKPerfMetricCard(
                        label: "Jakość Dopasowania (R²)",
                        value: AKPerfMath.formatFixed(model.rSquared, 4),
                        deltaColor: model.rSquared > 0.98 ? .normal : .inverse,
                        help: "Jak bardzo Twoje wyniki pasują do teoretycznej krzywej. >0.98 = Bardzo wiarygodne."
                    )
                }
                AKPerfDivider()
                AKPerfLineChart(
                    series: chartSeries,
                    title: "Power Duration Curve: Rzeczywistość vs Model",
                    xLabel: "Czas trwania [min]",
                    yLabel: "Moc [W]",
                    height: 500
                )
                AKPerfCallout(
                    kind: .info,
                    text: """
                    **📊 Interpretacja Modelu:**

                    Ten algorytm próbuje dopasować Twoje wysiłki do fizjologicznego prawa mocy krytycznej.

                    * **Jeśli Estymowane CP > Ustawione CP:** Brawo! W tym treningu pokazałeś, że jesteś mocniejszy niż myślisz. Rozważ aktualizację ustawień w sidebarze.
                    * **Jeśli Estymowane CP < Ustawione CP:** To normalne, jeśli nie jechałeś "do odciny" (All-Out) na odcinkach 3-20 min. Model pokazuje tylko to, co *zademonstrowałeś*, a nie Twój absolutny potencjał.
                    * **R² (R-kwadrat):** Jeśli jest niskie (< 0.95), oznacza to, że Twoja jazda była nieregularna i model nie może znaleźć jednej linii, która pasuje do Twoich wyników.
                    """
                )
            }
        }
    }
}
