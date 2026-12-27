import SwiftUI

/// History module contract.
///
/// Only `ai_coach` is part of the Python tab registry baseline
/// (`modules/ui/tab_layout.py` Intelligence group). The remaining views
/// (`history`, `notes`, `intervals_icu`, `social`) are kept callable for
/// compatibility with earlier History tests, but are not exposed in the
/// sidebar because those features were removed from the Python app.
///
/// The season MMP `power_trends` tab is owned by the Performance module; its
/// History-side trend computation lives in `HistoryTrends`.
///
/// Available with an empty `Ride` (all tabs render an informative empty state).
enum History {
    static let tabs: [String] = [
        "ai_coach",
    ]

    static func view(
        _ tab: String,
        ride: Ride,
        settings: Settings,
        onLoad: @escaping (Ride) -> Void
    ) -> AnyView {
        switch tab {
        case "history":
            return AnyView(HistorySessionsView(ride: ride, settings: settings, onLoad: onLoad))
        case "power_trends":
            return AnyView(HistoryPowerTrendsView())
        case "notes":
            return AnyView(HistoryNotesView(rideName: ride.name))
        case "intervals_icu":
            return AnyView(HistoryIntervalsICUView())
        case "social":
            return AnyView(HistorySocialView(settings: settings))
        case "ai_coach":
            return AnyView(HistoryAICoachView(ride: ride, settings: settings))
        default:
            return AnyView(Text("Nieznana zakładka historii: \(tab)"))
        }
    }
}
