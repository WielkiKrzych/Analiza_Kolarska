import Foundation

enum HistoryNPZError: Error, LocalizedError {
    case invalid(String)

    var errorDescription: String? {
        switch self {
        case .invalid(let reason): return "Nieprawidłowy plik NPZ/NPY: \(reason)"
        }
    }
}

struct HistoryNumpyArray {
    var shape: [Int]
    var values: [Float]
}

/// Minimal numpy `.npy` / `.npz` reader and writer for float weights.
/// Reads stored or deflated ZIP entries and little-endian numeric dtypes
/// (float32/float64/int8..int64/uint8..uint64); writes float32 `<f4`.
enum HistoryNPZ {
    static func load(url: URL) throws -> [String: HistoryNumpyArray] {
        let data = try Data(contentsOf: url)
        return try load(data: data)
    }

    static func load(data: Data) throws -> [String: HistoryNumpyArray] {
        let entries = try HistoryZIP.read(data)
        var result: [String: HistoryNumpyArray] = [:]
        for entry in entries where entry.name.hasSuffix(".npy") {
            let key = String(entry.name.dropLast(4))
            if key == "__metadata__" { continue }
            result[key] = try parseNpy(entry.data)
        }
        return result
    }

    static func write(_ arrays: [String: HistoryNumpyArray], to url: URL) throws {
        let data = try encode(arrays)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try data.write(to: url, options: .atomic)
    }

    static func encode(_ arrays: [String: HistoryNumpyArray]) throws -> Data {
        var entries: [HistoryZipEntry] = []
        for key in arrays.keys.sorted() {
            guard let array = arrays[key] else { continue }
            entries.append(HistoryZipEntry(name: "\(key).npy", data: try encodeNpy(array)))
        }
        return try HistoryZIP.write(entries: entries)
    }

    // MARK: - NPY decoding

    private static func parseNpy(_ data: Data) throws -> HistoryNumpyArray {
        let bytes = [UInt8](data)
        guard bytes.count >= 10 else { throw HistoryNPZError.invalid("za krótki nagłówek") }
        guard bytes[0] == 0x93, bytes[1] == 0x4E, bytes[2] == 0x55,
              bytes[3] == 0x4D, bytes[4] == 0x50, bytes[5] == 0x59 else {
            throw HistoryNPZError.invalid("zła sygnatura NPY")
        }
        let major = bytes[6]
        let headerLength: Int
        let headerStart: Int
        if major == 1 {
            headerLength = Int(bytes[8]) | (Int(bytes[9]) << 8)
            headerStart = 10
        } else if major == 2 || major == 3 {
            guard bytes.count >= 12 else { throw HistoryNPZError.invalid("za krótki nagłówek v2") }
            headerLength = Int(bytes[8])
                | (Int(bytes[9]) << 8)
                | (Int(bytes[10]) << 16)
                | (Int(bytes[11]) << 24)
            headerStart = 12
        } else {
            throw HistoryNPZError.invalid("nieobsługiwana wersja NPY \(major)")
        }
        let headerEnd = headerStart + headerLength
        guard headerEnd <= bytes.count else { throw HistoryNPZError.invalid("ucięty nagłówek") }
        let header = String(decoding: bytes[headerStart..<headerEnd], as: UTF8.self)

        guard let descr = extractQuoted(header, key: "descr") else {
            throw HistoryNPZError.invalid("brak descr")
        }
        let fortran = extractBool(header, key: "fortran_order")
        guard let shape = extractShape(header, key: "shape") else {
            throw HistoryNPZError.invalid("brak shape")
        }

        var descrBody = descr
        var endian: Character = "<"
        if let first = descrBody.first, first == "<" || first == ">" || first == "=" || first == "|" {
            endian = first
            descrBody.removeFirst()
        }
        guard let typeChar = descrBody.first else {
            throw HistoryNPZError.invalid("pusty descr")
        }
        let sizeText = String(descrBody.dropFirst())
        guard let itemSize = Int(sizeText), itemSize > 0 else {
            throw HistoryNPZError.invalid("zły rozmiar typu \(descr)")
        }
        let little = endian != ">"

        var elementCount = 1
        for dim in shape {
            if dim < 0 { throw HistoryNPZError.invalid("ujemny wymiar") }
            elementCount *= dim
        }
        if shape.isEmpty { elementCount = 1 }
        let dataStart = headerEnd
        let byteCount = elementCount * itemSize
        guard dataStart + byteCount <= bytes.count else {
            throw HistoryNPZError.invalid("ucięte dane tablicy")
        }

        var values = [Float](repeating: 0, count: elementCount)
        for index in 0..<elementCount {
            let offset = dataStart + index * itemSize
            let value: Float
            switch typeChar {
            case "f":
                if itemSize == 4 {
                    let raw = readUInt(bytes, offset, 4, little: little)
                    value = Float(bitPattern: UInt32(raw))
                } else if itemSize == 8 {
                    let raw = readUInt(bytes, offset, 8, little: little)
                    value = Float(Double(bitPattern: UInt64(raw)))
                } else {
                    throw HistoryNPZError.invalid("nieobsługiwany float \(itemSize) B")
                }
            case "i":
                if itemSize == 4 {
                    let raw = readUInt(bytes, offset, 4, little: little)
                    value = Float(Int32(bitPattern: UInt32(raw)))
                } else if itemSize == 8 {
                    let raw = readUInt(bytes, offset, 8, little: little)
                    value = Float(Int64(bitPattern: raw))
                } else if itemSize == 1 {
                    let raw = readUInt(bytes, offset, 1, little: little)
                    value = Float(Int8(bitPattern: UInt8(raw)))
                } else if itemSize == 2 {
                    let raw = readUInt(bytes, offset, 2, little: little)
                    value = Float(Int16(bitPattern: UInt16(raw)))
                } else {
                    throw HistoryNPZError.invalid("nieobsługiwany int \(itemSize) B")
                }
            case "u":
                let raw = readUInt(bytes, offset, itemSize, little: little)
                value = Float(raw)
            default:
                throw HistoryNPZError.invalid("nieobsługiwany typ \(descr)")
            }
            values[index] = value
        }

        if fortran && shape.count > 1 {
            guard shape.count == 2 else {
                throw HistoryNPZError.invalid("fortran_order tylko dla 2D")
            }
            let rows = shape[0]
            let cols = shape[1]
            var reordered = [Float](repeating: 0, count: values.count)
            for column in 0..<cols {
                for row in 0..<rows {
                    let source = column * rows + row
                    let destination = row * cols + column
                    if source < values.count && destination < reordered.count {
                        reordered[destination] = values[source]
                    }
                }
            }
            values = reordered
        }

        return HistoryNumpyArray(shape: shape, values: values)
    }

    private static func extractQuoted(_ header: String, key: String) -> String? {
        guard let keyRange = header.range(of: "'\(key)'") ?? header.range(of: "\"\(key)\"") else {
            return nil
        }
        let chars = Array(header)
        var position = header.distance(from: header.startIndex, to: keyRange.upperBound)
        while position < chars.count && (chars[position] == " " || chars[position] == ":" || chars[position] == "\t") {
            position += 1
        }
        guard position < chars.count else { return nil }
        let quote = chars[position]
        guard quote == "'" || quote == "\"" else { return nil }
        position += 1
        var value = ""
        while position < chars.count {
            let ch = chars[position]
            if ch == "\\" && position + 1 < chars.count {
                value.append(chars[position + 1])
                position += 2
                continue
            }
            if ch == quote { return value }
            value.append(ch)
            position += 1
        }
        return nil
    }

    private static func extractBool(_ header: String, key: String) -> Bool {
        guard let keyRange = header.range(of: "'\(key)'") ?? header.range(of: "\"\(key)\"") else {
            return false
        }
        var position = header.distance(from: header.startIndex, to: keyRange.upperBound)
        let chars = Array(header)
        while position < chars.count && (chars[position] == " " || chars[position] == ":" || chars[position] == "\t") {
            position += 1
        }
        let rest = String(chars[min(position, chars.count)...])
        return rest.hasPrefix("True")
    }

    private static func extractShape(_ header: String, key: String) -> [Int]? {
        guard let keyRange = header.range(of: "'\(key)'") ?? header.range(of: "\"\(key)\"") else {
            return nil
        }
        let chars = Array(header)
        var position = header.distance(from: header.startIndex, to: keyRange.upperBound)
        while position < chars.count && chars[position] != "(" { position += 1 }
        guard position < chars.count else { return nil }
        position += 1
        var body = ""
        while position < chars.count && chars[position] != ")" {
            body.append(chars[position])
            position += 1
        }
        if body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return [] }
        var shape: [Int] = []
        for part in body.split(separator: ",") {
            let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            guard let dim = Int(trimmed) else { return nil }
            shape.append(dim)
        }
        return shape
    }

    private static func readUInt(_ bytes: [UInt8], _ offset: Int, _ size: Int, little: Bool) -> UInt64 {
        var result: UInt64 = 0
        if little {
            for i in 0..<size {
                result |= UInt64(bytes[offset + i]) << UInt64(8 * i)
            }
        } else {
            for i in 0..<size {
                result = (result << 8) | UInt64(bytes[offset + i])
            }
        }
        return result
    }

    // MARK: - NPY encoding

    static func encodeNpy(_ array: HistoryNumpyArray) throws -> Data {
        let expected = array.shape.reduce(1, *)
        guard array.shape.isEmpty || expected == array.values.count else {
            throw HistoryNPZError.invalid("kształt nie zgadza się z liczbą wartości")
        }
        let shapeText: String
        if array.shape.isEmpty {
            shapeText = "()"
        } else if array.shape.count == 1 {
            shapeText = "(\(array.shape[0]),)"
        } else {
            shapeText = "(" + array.shape.map(String.init).joined(separator: ", ") + ")"
        }
        let headerText = "{'descr': '<f4', 'fortran_order': False, 'shape': \(shapeText), }"
        var headerBytes = Array(headerText.utf8)
        let prefixLength = 10
        let total = prefixLength + headerBytes.count + 1
        let padding = (64 - (total % 64)) % 64
        headerBytes.append(contentsOf: [UInt8](repeating: 0x20, count: padding))
        headerBytes.append(0x0A)
        guard headerBytes.count <= 0xFFFF else {
            throw HistoryNPZError.invalid("nagłówek NPY za długi")
        }

        var data = Data()
        data.append(contentsOf: [0x93, 0x4E, 0x55, 0x4D, 0x50, 0x59, 0x01, 0x00])
        var length = UInt16(headerBytes.count).littleEndian
        withUnsafeBytes(of: &length) { data.append(contentsOf: $0) }
        data.append(contentsOf: headerBytes)
        for value in array.values {
            var bits = value.bitPattern.littleEndian
            withUnsafeBytes(of: &bits) { data.append(contentsOf: $0) }
        }
        return data
    }
}
