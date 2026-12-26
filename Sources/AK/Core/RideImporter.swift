import Foundation

public enum CoreImportError: Error, LocalizedError, Equatable {
    case unreadableFile(String)
    case unsupportedEncoding
    case emptyFile

    public var errorDescription: String? {
        switch self {
        case .unreadableFile(let detail):
            return "Nie udało się odczytać pliku: \(detail)"
        case .unsupportedEncoding:
            return "Nieobsługiwane kodowanie pliku."
        case .emptyFile:
            return "Plik jest pusty lub nie zawiera nagłówka."
        }
    }
}

/// CSV/TXT importer ported from `modules/utils.py:load_data`.
///
/// Pipeline: sniff delimiter from the header line, decode, parse quoted CSV,
/// normalize column names/aliases (canonical contract keys), clean and
/// interpolate the HRV column, synthesize `time` (0..n-1 seconds) when absent,
/// and coerce every value to `Double` with `Double.nan` for missing data.
public enum RideImporter {
    private static let rrSearchTerms = ["rr", "rr_interval", "hrv", "ibi", "r-r", "rr_ms"]

    /// Port of `clean_rr_value` from `modules/calculations/hrv.py`.
    ///
    /// Handles numeric strings (ms, seconds, microseconds), plain numbers in
    /// the same ranges, and Excel `HH:MM:SS` artifacts such as `681:07:00`
    /// (rejected as out-of-range like Python, returning NaN).
    static func cleanRRValue(_ raw: String) -> Double {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty { return .nan }
        if let number = Double(value) {
            return cleanRRNumeric(number)
        }
        if value.contains(":") {
            let parts = value.split(separator: ":", omittingEmptySubsequences: false).map {
                String($0).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if parts.count == 3,
               let hours = Double(parts[0]),
               let minutes = Double(parts[1]),
               let seconds = Double(parts[2]) {
                let totalMs = (hours * 3600.0 + minutes * 60.0 + seconds) * 1000.0
                if totalMs.isFinite && totalMs >= 300.0 && totalMs <= 2000.0 {
                    return totalMs
                }
            }
        }
        return .nan
    }

    private static func cleanRRNumeric(_ value: Double) -> Double {
        if !value.isFinite { return .nan }
        if value >= 300.0 && value <= 2000.0 { return value }
        if value >= 0.3 && value <= 2.0 { return value * 1000.0 }
        if value >= 300000.0 && value <= 2000000.0 { return value / 1000.0 }
        return .nan
    }

    public static func load(_ url: URL) throws -> Ride {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw CoreImportError.unreadableFile(error.localizedDescription)
        }
        return try load(data: data, name: url.lastPathComponent)
    }

    static func load(data: Data, name: String) throws -> Ride {
        let text = try decode(data)
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw CoreImportError.emptyFile
        }
        let delimiter = sniffDelimiter(text)
        let parsed = try parseCSV(text: text, delimiter: delimiter)
        if parsed.columns.isEmpty {
            throw CoreImportError.emptyFile
        }

        var rawColumns = parsed.columns
        let rowCount = parsed.rowCount

        if var hrv = rawColumns["hrv"] {
            hrv = CoreNumericSeries.linearInterpolateUnlimited(hrv)
            hrv = CoreNumericSeries.bfillAll(CoreNumericSeries.ffillAll(hrv))
            rawColumns["hrv"] = hrv
        }

        if rawColumns["time"] == nil {
            rawColumns["time"] = (0..<rowCount).map { Double($0) }
        }

        return Ride(columns: rawColumns, name: name)
    }

    private static func decode(_ data: Data) throws -> String {
        let candidates: [String.Encoding] = [.utf8, .windowsCP1250, .isoLatin1]
        for encoding in candidates {
            if var text = String(data: data, encoding: encoding) {
                if text.unicodeScalars.first?.value == 0xFEFF {
                    text.removeFirst()
                }
                return text
            }
        }
        throw CoreImportError.unsupportedEncoding
    }

    /// Port of `_sniff_separator`: count delimiters in the first line; ties
    /// resolve by the order comma, semicolon, tab (same as Python `max`).
    static func sniffDelimiter(_ text: String) -> Character {
        let header: Substring
        if let newline = text.firstIndex(where: { $0 == "\n" || $0 == "\r" }) {
            header = text[..<newline]
        } else {
            header = text[...]
        }
        let comma = header.filter { $0 == "," }.count
        let semicolon = header.filter { $0 == ";" }.count
        let tab = header.filter { $0 == "\t" }.count
        var best: Character = ","
        var bestCount = comma
        if semicolon > bestCount {
            best = ";"
            bestCount = semicolon
        }
        if tab > bestCount {
            best = "\t"
        }
        return best
    }

    private struct ParsedTable {
        var columns: [String: [Double]]
        var rowCount: Int
    }

    private static func parseCSV(text: String, delimiter: Character) throws -> ParsedTable {
        let bytes = Array(text.utf8)
        let delimiterByte = Array(String(delimiter).utf8).first ?? 44
        let quote: UInt8 = 34
        let newline: UInt8 = 10
        let carriageReturn: UInt8 = 13

        var headerKeys: [String?]? = nil
        var rrValueKeys = Set<String>()
        var columns: [String: [Double]] = [:]
        var rowCount = 0

        func emitRow(_ rowFields: [[UInt8]]) {
            // Skip blank lines (pandas skip_blank_lines defaults to True).
            if rowFields.count == 1,
               String(decoding: rowFields[0], as: UTF8.self)
                   .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return
            }

            if headerKeys == nil {
                let fields = rowFields.map { String(decoding: $0, as: UTF8.self) }
                var keys: [String?] = []
                var seen = Set<String>()
                for (index, rawHeader) in fields.enumerated() {
                    let lowered = CoreColumnAliases.normalizedHeader(rawHeader)
                    let key = lowered.isEmpty ? "column_\(index + 1)" : lowered
                    if seen.contains(key) {
                        keys.append(nil)
                    } else {
                        seen.insert(key)
                        keys.append(key)
                        columns[key] = []
                    }
                }
                headerKeys = keys
                let presentKeys = keys.compactMap { $0 }
                let exactMatches = presentKeys.filter { rrSearchTerms.contains($0) }
                if !exactMatches.isEmpty {
                    rrValueKeys = Set(exactMatches.filter { !$0.contains("hrv") })
                } else if let partial = presentKeys.first(where: { key in
                    !key.contains("hrv") && rrSearchTerms.contains(where: { key.contains($0) })
                }) {
                    rrValueKeys = [partial]
                }
                return
            }

            let keys = headerKeys!
            rowCount += 1
            for (index, key) in keys.enumerated() {
                guard let key else { continue }
                let field: String
                if index < rowFields.count {
                    field = String(decoding: rowFields[index], as: UTF8.self)
                } else {
                    field = ""
                }
                let value: Double
                if key == "hrv" {
                    value = CoreColumnAliases.cleanHRVValue(field)
                } else if rrValueKeys.contains(key) {
                    value = cleanRRValue(field)
                } else {
                    value = CoreColumnAliases.parseFiniteDouble(field)
                }
                columns[key]!.append(value)
            }
        }

        var rowFields: [[UInt8]] = []
        var field: [UInt8] = []
        var inQuotes = false
        var rowHasContent = false
        var index = 0

        while index < bytes.count {
            let byte = bytes[index]
            if inQuotes {
                if byte == quote {
                    if index + 1 < bytes.count && bytes[index + 1] == quote {
                        field.append(quote)
                        index += 2
                        continue
                    }
                    inQuotes = false
                    index += 1
                    continue
                }
                field.append(byte)
                index += 1
                continue
            }

            if byte == quote && field.isEmpty {
                inQuotes = true
                rowHasContent = true
                index += 1
                continue
            }
            if byte == delimiterByte {
                rowFields.append(field)
                field = []
                rowHasContent = true
                index += 1
                continue
            }
            if byte == newline || byte == carriageReturn {
                if byte == carriageReturn && index + 1 < bytes.count && bytes[index + 1] == newline {
                    index += 2
                } else {
                    index += 1
                }
                if rowHasContent || !field.isEmpty || !rowFields.isEmpty {
                    rowFields.append(field)
                    field = []
                    emitRow(rowFields)
                    rowFields = []
                    rowHasContent = false
                } else {
                    field = []
                }
                continue
            }
            field.append(byte)
            rowHasContent = true
            index += 1
        }

        if rowHasContent || !field.isEmpty || !rowFields.isEmpty {
            rowFields.append(field)
            emitRow(rowFields)
        }

        guard headerKeys != nil else {
            throw CoreImportError.emptyFile
        }
        return ParsedTable(columns: columns, rowCount: rowCount)
    }
}
