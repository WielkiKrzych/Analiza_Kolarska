import SwiftUI

extension Color {
    init(akdHex hex: String) {
        let c = AKDColorHex.components(hex)
        self.init(.sRGB, red: Double(c.r), green: Double(c.g), blue: Double(c.b), opacity: 1.0)
    }
}

enum AKDColors {
    static let background = Color(akdHex: "#0e1116")
    static let sidebar = Color(akdHex: "#12161c")
    static let panel = Color(akdHex: "#161b22")
    static let panelAlt = Color(akdHex: "#1c232d")
    static let border = Color(akdHex: "#2a323d")
    static let textPrimary = Color(akdHex: "#e6edf3")
    static let textSecondary = Color(akdHex: "#9aa7b4")
    static let accent = Color(akdHex: "#2f81f7")
    static let good = Color(akdHex: "#00cc96")
    static let warn = Color(akdHex: "#ffa15a")
    static let bad = Color(akdHex: "#ef553b")
    static let purple = Color(akdHex: "#ab63fa")
}

enum AKDFmt {
    static func f0(_ v: Double) -> String { AKDMath.formatFixed(v, 0) }
    static func f1(_ v: Double) -> String { AKDMath.formatFixed(v, 1) }
    static func f2(_ v: Double) -> String { AKDMath.formatFixed(v, 2) }

    static func signed(_ v: Double, _ digits: Int = 0) -> String {
        if v.isNaN { return "nan" }
        let body = AKDMath.formatFixed(v, digits)
        return v >= 0 ? "+" + body : body
    }

    static func metric(_ value: Double, _ digits: Int, _ unit: String) -> String {
        guard value.isFinite else { return "Brak danych" }
        return AKDMath.formatFixed(value, digits) + (unit.isEmpty ? "" : " " + unit)
    }
}

struct AKDStatCard: View {
    var title: String
    var value: String
    var caption: String? = nil
    var valueColor: Color = AKDColors.textPrimary
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(AKDColors.textSecondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Text(value)
                .font(.system(size: 19, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(valueColor)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if let c = caption {
                Text(c)
                    .font(.caption2)
                    .foregroundStyle(AKDColors.textSecondary)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(AKDColors.panelAlt)
        .overlay(
            RoundedRectangle(cornerRadius: 10).stroke(AKDColors.border, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

struct AKDInfoBox: View {
    var text: String
    var color: Color = AKDColors.accent
    var icon: String? = nil
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if let icon = icon {
                Text(icon)
            }
            Text(text)
                .font(.callout)
                .foregroundStyle(AKDColors.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(color.opacity(0.13))
        .overlay(
            RoundedRectangle(cornerRadius: 8).stroke(color.opacity(0.45), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

struct AKDSectionHeader: View {
    var title: String
    var subtitle: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.title2.bold())
                .foregroundStyle(AKDColors.textPrimary)
            if let s = subtitle {
                Text(s)
                    .font(.callout)
                    .foregroundStyle(AKDColors.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct AKDSubHeader: View {
    var title: String
    var body: some View {
        Text(title)
            .font(.headline)
            .foregroundStyle(AKDColors.textPrimary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct AKDDivider: View {
    var body: some View {
        Rectangle()
            .fill(AKDColors.border)
            .frame(height: 1)
            .padding(.vertical, 4)
    }
}

struct AKDPanel<Content: View>: View {
    @ViewBuilder var content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        content()
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AKDColors.panel)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(AKDColors.border, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}


// MARK: - AKDDisclosure view state
final class AKDDisclosureState: ObservableObject {
    @Published var expanded: Bool = false
}

struct AKDDisclosure<Content: View>: View {
    @StateObject private var state = AKDDisclosureState()
    var title: String
    @ViewBuilder var content: () -> Content

    init(title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                state.expanded.toggle()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: state.expanded ? "chevron.down" : "chevron.right")
                        .font(.caption.bold())
                    Text(title).font(.callout.weight(.medium))
                }
                .foregroundStyle(AKDColors.accent)
            }
            .buttonStyle(.plain)
            if state.expanded {
                content()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(AKDColors.panelAlt.opacity(0.6))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(AKDColors.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}
