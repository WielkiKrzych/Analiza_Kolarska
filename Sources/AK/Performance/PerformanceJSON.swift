import Foundation

/// Small ordered JSON writer mirroring `json.dumps(..., indent=2)` output
/// (Python allows NaN/Infinity literals by default).
indirect enum AKPerfJSONValue {
    case object([(String, AKPerfJSONValue)])
    case array([AKPerfJSONValue])
    case string(String)
    case number(Double)
    case int(Int)
    case bool(Bool)
    case null
}

enum AKPerfJSON {

    static func pretty(_ value: AKPerfJSONValue, indent: Int = 2) -> String {
        return render(value, level: 0, indent: indent)
    }

    private static func escape(_ text: String) -> String {
        var out = ""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if scalar.value < 0x20 {
                    out += String(format: "\\u%04x", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return "\"\(out)\""
    }

    private static func numberString(_ value: Double) -> String {
        if value.isNaN { return "NaN" }
        if value.isInfinite { return value > 0 ? "Infinity" : "-Infinity" }
        if value == value.rounded() && abs(value) < 1e15 {
            return String(format: "%.1f", value)
        }
        return String(value)
    }

    private static func render(_ value: AKPerfJSONValue, level: Int, indent: Int) -> String {
        let pad = String(repeating: " ", count: level * indent)
        let childPad = String(repeating: " ", count: (level + 1) * indent)
        switch value {
        case .null:
            return "null"
        case .bool(let b):
            return b ? "true" : "false"
        case .int(let i):
            return String(i)
        case .number(let d):
            return numberString(d)
        case .string(let s):
            return escape(s)
        case .array(let items):
            if items.isEmpty { return "[]" }
            let rendered = items.map { childPad + render($0, level: level + 1, indent: indent) }
            return "[\n" + rendered.joined(separator: ",\n") + "\n" + pad + "]"
        case .object(let pairs):
            if pairs.isEmpty { return "{}" }
            let rendered = pairs.map { pair in
                childPad + escape(pair.0) + ": " + render(pair.1, level: level + 1, indent: indent)
            }
            return "{\n" + rendered.joined(separator: ",\n") + "\n" + pad + "}"
        }
    }
}
