import Foundation

/// Number formatting matching Python's `f"{value:.Nf}"` (dot decimal separator).
enum CoreFormatting {
    static func fixed(_ value: Double, _ digits: Int) -> String {
        String(format: "%.\(digits)f", locale: Locale(identifier: "en_US_POSIX"), value)
    }
}
