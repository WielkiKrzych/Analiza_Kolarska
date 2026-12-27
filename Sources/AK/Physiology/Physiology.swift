import SwiftUI
import Foundation

/// Physiology module entry point. Defines the tab list and builds the SwiftUI screen for a tab.
public enum Physiology {
    public static let tabs: [String] = [
        "🩸 SmO2",
        "🫁 Wentylacja",
        "🌡️ Termika",
        "🔥 Heat Strain",
        "💓 HRV",
        "♻️ Efektywność tlenowa",
        "🧬 Hematologia",
        "🍎 Odżywianie",
        "🍕 Fueling"
    ]

    public static func view(_ tab: String, ride: Ride, settings: Settings, onLoad: @escaping (Ride) -> Void) -> AnyView {
        _ = onLoad
        let key = tab.lowercased()
        if key.contains("smo2") {
            return AnyView(PhysioSmO2TabView(ride: ride, settings: settings))
        }
        if key.contains("wentyl") || key.contains("vent") {
            return AnyView(PhysioVentTabView(ride: ride, settings: settings))
        }
        if key.contains("heat") {
            return AnyView(PhysioHeatStrainTabView(ride: ride, settings: settings))
        }
        if key.contains("term") || key.contains("thermal") {
            return AnyView(PhysioThermalTabView(ride: ride, settings: settings))
        }
        if key.contains("hrv") {
            return AnyView(PhysioHRVTabView(ride: ride, settings: settings))
        }
        if key.contains("efektywn") || key.contains("aerobic") {
            return AnyView(PhysioAerobicEfficiencyTabView(ride: ride, settings: settings))
        }
        if key.contains("hemo") || key.contains("hemat") {
            return AnyView(PhysioHemoTabView(ride: ride, settings: settings))
        }
        if key.contains("odżyw") || key.contains("odzyw") || key.contains("nutrition") {
            return AnyView(PhysioNutritionTabView(ride: ride, settings: settings))
        }
        if key.contains("fueling") {
            return AnyView(PhysioFuelingTabView(ride: ride, settings: settings))
        }
        if key.contains("test") || key.contains("prog") || key.contains("próg") || key.contains("threshold") {
            return AnyView(PhysioThresholdsTabView(ride: ride, settings: settings))
        }
        return AnyView(PhysioSmO2TabView(ride: ride, settings: settings))
    }
}
