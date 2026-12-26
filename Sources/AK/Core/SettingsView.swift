import SwiftUI

/// Athlete settings form ported from the Streamlit sidebar
/// (`modules/frontend/layout.py:render_sidebar` + `modules/settings.py`).
///
/// Edits the contract `Settings` fields and the extra sidebar parameters
/// (height, age, sex, VT1/VT2 watts & ventilation, crank length).
public struct SettingsView: View {
    @Binding private var settings: Settings

    public init(settings: Binding<Settings>) {
        self._settings = settings
    }

    public var body: some View {
        Form {
            Section("Parametry Fizyczne") {
                CoreSettingRow(
                    title: "Waga Zawodnika [kg]",
                    value: $settings.weight,
                    range: 30.0...200.0,
                    step: 0.5,
                    fractionDigits: 1
                )
                CoreSettingRow(
                    title: "Wzrost [cm]",
                    value: $settings.riderHeight,
                    range: 100.0...250.0,
                    step: 1.0,
                    fractionDigits: 0,
                    integer: true
                )
                CoreSettingRow(
                    title: "Wiek [lata]",
                    value: $settings.riderAge,
                    range: 10.0...100.0,
                    step: 1.0,
                    fractionDigits: 0,
                    integer: true
                )
                Toggle("Mężczyzna?", isOn: $settings.isMale)
                CoreSettingRow(
                    title: "VT1 (Próg Tlenowy) [W]",
                    value: $settings.vt1Watts,
                    range: 0.0...2000.0,
                    step: 1.0,
                    fractionDigits: 0,
                    integer: true
                )
                CoreSettingRow(
                    title: "VT2 (Próg Beztlenowy/FTP) [W]",
                    value: $settings.vt2Watts,
                    range: 0.0...2000.0,
                    step: 1.0,
                    fractionDigits: 0,
                    integer: true
                )
            }

            Section("Wentylacja [L/min]") {
                CoreSettingRow(
                    title: "VT1 (Próg Tlenowy) [L/min]",
                    value: $settings.vt1Vent,
                    range: 0.0...300.0,
                    step: 1.0,
                    fractionDigits: 1
                )
                CoreSettingRow(
                    title: "VT2 (Próg Beztlenowy) [L/min]",
                    value: $settings.vt2Vent,
                    range: 0.0...300.0,
                    step: 1.0,
                    fractionDigits: 1
                )
            }

            Section("Moc i Progi") {
                CoreSettingRow(
                    title: "Moc Krytyczna (CP) [W]",
                    value: $settings.cp,
                    range: 1.0...2000.0,
                    step: 1.0,
                    fractionDigits: 0,
                    integer: true
                )
                CoreSettingRow(
                    title: "W' (W Prime) [J]",
                    value: $settings.wPrime,
                    range: 0.0...100_000.0,
                    step: 100.0,
                    fractionDigits: 0,
                    integer: true
                )
                CoreSettingRow(
                    title: "FTP [W]",
                    value: $settings.ftp,
                    range: 0.0...2000.0,
                    step: 5.0,
                    fractionDigits: 0,
                    integer: true
                )
                CoreSettingRow(
                    title: "Tętno maksymalne (HRmax) [bpm]",
                    value: $settings.maxHR,
                    range: 0.0...250.0,
                    step: 1.0,
                    fractionDigits: 0,
                    integer: true
                )
            }

            Section("Mechanika") {
                CoreSettingRow(
                    title: "Długość korby [mm]",
                    value: $settings.crankLength,
                    range: 50.0...300.0,
                    step: 0.5,
                    fractionDigits: 1
                )
            }
        }
        .formStyle(.grouped)
    }
}

/// Numeric row mirroring Streamlit's `st.number_input` bounds/step.
private struct CoreSettingRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let fractionDigits: Int
    var integer: Bool = false

    private var clampedValue: Binding<Double> {
        Binding(
            get: { value },
            set: { newValue in
                guard newValue.isFinite else { return }
                var clamped = min(max(newValue, range.lowerBound), range.upperBound)
                if integer {
                    clamped = clamped.rounded()
                }
                value = clamped
            }
        )
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
            Spacer(minLength: 8)
            TextField(
                "",
                value: clampedValue,
                format: .number
                    .grouping(.never)
                    .precision(.fractionLength(fractionDigits))
            )
            .multilineTextAlignment(.trailing)
            .textFieldStyle(.roundedBorder)
            .frame(minWidth: 60, idealWidth: 76, maxWidth: 96)
            Stepper("", value: clampedValue, in: range, step: step)
                .labelsHidden()
        }
    }
}
