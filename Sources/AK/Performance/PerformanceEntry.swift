import SwiftUI

/// Entry point of the Performance tab group (contract: `Performance.tabs` / `Performance.view`).
enum Performance {

    static let tabs: [String] = [
        "power",
        "biomech",
        "model",
        "heart_rate",
        "hemo",
        "drift_maps",
        "tte",
        "power_trends",
        "training_distribution",
        "intervals",
        "aerobic_efficiency",
        "hrv",
    ]

    static func title(_ tab: String) -> String {
        switch normalize(tab) {
        case "power": return "🔋 Power"
        case "biomech": return "🦵 Biomech"
        case "model": return "📐 Model"
        case "heart_rate": return "❤️ HR"
        case "hemo": return "🧬 Hematology"
        case "drift_maps": return "📈 Drift Maps"
        case "tte": return "⏱️ TTE"
        case "power_trends": return "📈 Moc w czasie"
        case "training_distribution": return "📊 Training Distribution"
        case "intervals": return "🔁 Intervals"
        case "aerobic_efficiency": return "♻️ Aerobic Efficiency"
        case "hrv": return "💓 HRV"
        default: return tab
        }
    }

    static func normalize(_ tab: String) -> String {
        let cleaned = tab
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if tabs.contains(cleaned) { return cleaned }
        let stripped = String(cleaned.filter { $0.isLetter || $0.isNumber || $0 == " " || $0 == "_" })
            .trimmingCharacters(in: .whitespaces)
        if tabs.contains(stripped) { return stripped }
        let aliases: [String: String] = [
            "power": "power",
            "moc": "power",
            "biomech": "biomech",
            "biomechanika": "biomech",
            "model": "model",
            "model cp": "model",
            "heart rate": "heart_rate",
            "hr": "heart_rate",
            "tętno": "heart_rate",
            "hemo": "hemo",
            "hematology": "hemo",
            "drift maps": "drift_maps",
            "drift maps powerhrsmo2": "drift_maps",
            "tte": "tte",
            "time to exhaustion": "tte",
            "power trends": "power_trends",
            "moc w czasie": "power_trends",
            "training distribution": "training_distribution",
            "intervals": "intervals",
            "interwały": "intervals",
            "aerobic efficiency": "aerobic_efficiency",
            "hrv": "hrv",
        ]
        return aliases[stripped] ?? stripped
    }

    static func view(
        _ tab: String, ride: Ride, settings: Settings, onLoad: @escaping (Ride) -> Void
    ) -> AnyView {
        switch normalize(tab) {
        case "power":
            return AnyView(AKPerfPowerTabView(ride: ride, settings: settings))
        case "biomech":
            return AnyView(AKPerfBiomechTabView(ride: ride, settings: settings))
        case "model":
            return AnyView(AKPerfModelTabView(ride: ride, settings: settings))
        case "heart_rate":
            return AnyView(AKPerfHeartRateTabView(ride: ride, settings: settings))
        case "hemo":
            return AnyView(AKPerfHemoTabView(ride: ride, settings: settings))
        case "drift_maps":
            return AnyView(AKPerfDriftMapsTabView(ride: ride, settings: settings))
        case "tte":
            return AnyView(AKPerfTTETabView(ride: ride, settings: settings))
        case "power_trends":
            return AnyView(AKPerfPowerTrendsTabView(ride: ride, settings: settings, onLoad: onLoad))
        case "training_distribution":
            return AnyView(AKPerfTrainingDistributionTabView(ride: ride, settings: settings))
        case "intervals":
            return AnyView(AKPerfIntervalsTabView(ride: ride, settings: settings))
        case "aerobic_efficiency":
            return AnyView(AKPerfAerobicEfficiencyTabView(ride: ride, settings: settings))
        case "hrv":
            return AnyView(AKPerfHRVTabView(ride: ride, settings: settings))
        default:
            return AnyView(
                Text("Nieznana zakładka Performance: \(tab)")
                    .foregroundColor(AKPerfTheme.text)
                    .padding()
            )
        }
    }
}

/// Accessors for Settings fields plus optional rider parameters stored in `extra`.
enum AKPerfSettingsAccess {
    static func weight(_ settings: Settings) -> Double { settings.weight }
    static func cp(_ settings: Settings) -> Double { settings.cp }
    static func wPrime(_ settings: Settings) -> Double { settings.wPrime }
    static func ftp(_ settings: Settings) -> Double { settings.ftp }
    static func maxHR(_ settings: Settings) -> Double { settings.maxHR }

    static func riderAge(_ settings: Settings) -> Double {
        return settings.extra["rider_age"] ?? settings.extra["age"] ?? 30.0
    }

    static func isMale(_ settings: Settings) -> Bool {
        if let value = settings.extra["is_male"] { return value != 0 }
        if let value = settings.extra["gender_m"] { return value != 0 }
        return true
    }

    static func hrMax(_ settings: Settings) -> Double? {
        if settings.maxHR > 0 { return settings.maxHR }
        for key in ["hr_max", "max_hr", "hr_max_bpm", "maxHR"] {
            if let value = settings.extra[key], value > 0 { return value }
        }
        return nil
    }

    static func hrRest(_ settings: Settings) -> Double? {
        for key in ["hr_rest", "resting_hr", "hr_resting"] {
            if let value = settings.extra[key], value > 0 { return value }
        }
        return nil
    }

    static func tteFTP(_ settings: Settings) -> Double {
        return settings.cp > 0 ? settings.cp : settings.ftp
    }
}

struct AKPerfSessionData {
    let plot: AKPerfFrame
    let resampled: AKPerfFrame
    let metrics: AKPerfSessionMetrics

    init(ride: Ride, settings: Settings) {
        let processed = AKPerfProcessor.process(ride)
        let derived = AKPerfProcessor.addDerivedColumns(plot: processed, settings: settings)
        self.plot = derived.plot
        self.resampled = derived.resampled
        self.metrics = AKPerfSessionMetrics(frame: derived.plot, weight: settings.weight)
    }
}

/// Shared page chrome.
struct AKPerfPage<Content: View>: View {
    let content: () -> Content
    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                content()
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(AKPerfTheme.pageBackground)
        .foregroundColor(AKPerfTheme.text)
    }
}
