import Foundation
import Compression

enum HistoryZipError: Error, LocalizedError {
    case invalidArchive(String)
    case unsupportedCompression(Int)
    case tooLarge

    var errorDescription: String? {
        switch self {
        case .invalidArchive(let reason): return "Nieprawidłowy archiwum ZIP: \(reason)"
        case .unsupportedCompression(let method): return "Nieobsługiwana kompresja ZIP: \(method)"
        case .tooLarge: return "Archiwum przekracza limit formatu ZIP"
        }
    }
}

struct HistoryZipEntry {
    let name: String
    let data: Data
}

/// Minimal ZIP reader/writer (stored entries written; stored + deflate read).
/// Shared by `.npz` weight files and local data backups.
enum HistoryZIP {
    private static let crcTable: [UInt32] = {
        var table = [UInt32](repeating: 0, count: 256)
        for i in 0..<256 {
            var c = UInt32(i)
            for _ in 0..<8 {
                if c & 1 != 0 {
                    c = 0xEDB88320 ^ (c >> 1)
                } else {
                    c = c >> 1
                }
            }
            table[i] = c
        }
        return table
    }()

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            let index = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = crcTable[index] ^ (crc >> 8)
        }
        return crc ^ 0xFFFFFFFF
    }

    private static func appendUInt16(_ value: UInt16, to data: inout Data) {
        var v = value.littleEndian
        withUnsafeBytes(of: &v) { data.append(contentsOf: $0) }
    }

    private static func appendUInt32(_ value: UInt32, to data: inout Data) {
        var v = value.littleEndian
        withUnsafeBytes(of: &v) { data.append(contentsOf: $0) }
    }

    private static func readUInt16(_ bytes: [UInt8], _ offset: Int) -> UInt16 {
        UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    private static func readUInt32(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }

    private static func dosDateTime(_ date: Date) -> (time: UInt16, date: UInt16) {
        let comps = Calendar(identifier: .gregorian).dateComponents(
            [.year, .month, .day, .hour, .minute, .second], from: date
        )
        let year = max((comps.year ?? 1980) - 1980, 0)
        let time = UInt16(((comps.hour ?? 0) << 11) | ((comps.minute ?? 0) << 5) | ((comps.second ?? 0) / 2))
        let day = UInt16((year << 9) | ((comps.month ?? 1) << 5) | (comps.day ?? 1))
        return (time, day)
    }

    static func write(entries: [HistoryZipEntry]) throws -> Data {
        guard entries.count <= 0xFFFF else { throw HistoryZipError.tooLarge }
        let (dosTime, dosDate) = dosDateTime(Date())
        var archive = Data()
        var central = Data()
        var offsets: [UInt32] = []
        var crcs: [UInt32] = []
        var sizes: [Int] = []
        var names: [Data] = []

        for entry in entries {
            let nameData = Data(entry.name.utf8)
            guard nameData.count <= 0xFFFF, entry.data.count <= Int(UInt32.max) else {
                throw HistoryZipError.tooLarge
            }
            let offset = archive.count
            guard offset <= Int(UInt32.max) else { throw HistoryZipError.tooLarge }
            offsets.append(UInt32(offset))
            let crc = crc32(entry.data)
            crcs.append(crc)
            sizes.append(entry.data.count)
            names.append(nameData)

            appendUInt32(0x04034b50, to: &archive) // local file header signature
            appendUInt16(20, to: &archive)        // version needed
            appendUInt16(0x0800, to: &archive)    // UTF-8 file names
            appendUInt16(0, to: &archive)         // compression: stored
            appendUInt16(dosTime, to: &archive)
            appendUInt16(dosDate, to: &archive)
            appendUInt32(crc, to: &archive)
            appendUInt32(UInt32(entry.data.count), to: &archive)
            appendUInt32(UInt32(entry.data.count), to: &archive)
            appendUInt16(UInt16(nameData.count), to: &archive)
            appendUInt16(0, to: &archive)         // extra length
            archive.append(nameData)
            archive.append(entry.data)
        }

        let centralOffset = archive.count
        for (index, entry) in entries.enumerated() {
            let nameData = names[index]
            appendUInt32(0x02014b50, to: &central) // central directory signature
            appendUInt16(20, to: &central)         // version made by
            appendUInt16(20, to: &central)         // version needed
            appendUInt16(0x0800, to: &central)
            appendUInt16(0, to: &central)
            appendUInt16(dosTime, to: &central)
            appendUInt16(dosDate, to: &central)
            appendUInt32(crcs[index], to: &central)
            appendUInt32(UInt32(entry.data.count), to: &central)
            appendUInt32(UInt32(entry.data.count), to: &central)
            appendUInt16(UInt16(nameData.count), to: &central)
            appendUInt16(0, to: &central)          // extra length
            appendUInt16(0, to: &central)          // comment length
            appendUInt16(0, to: &central)          // disk number start
            appendUInt16(0, to: &central)          // internal attributes
            appendUInt32(0, to: &central)          // external attributes
            appendUInt32(offsets[index], to: &central)
            central.append(nameData)
        }

        let centralSize = central.count
        archive.append(central)
        guard centralOffset <= Int(UInt32.max), centralSize <= Int(UInt32.max) else {
            throw HistoryZipError.tooLarge
        }
        appendUInt32(0x06054b50, to: &archive) // end of central directory
        appendUInt16(0, to: &archive)
        appendUInt16(0, to: &archive)
        appendUInt16(UInt16(entries.count), to: &archive)
        appendUInt16(UInt16(entries.count), to: &archive)
        appendUInt32(UInt32(centralSize), to: &archive)
        appendUInt32(UInt32(centralOffset), to: &archive)
        appendUInt16(0, to: &archive)
        return archive
    }

    static func read(_ archive: Data) throws -> [HistoryZipEntry] {
        let bytes = [UInt8](archive)
        guard bytes.count >= 22 else { throw HistoryZipError.invalidArchive("plik za krótki") }
        let maxComment = 0xFFFF
        let searchStart = max(0, bytes.count - 22 - maxComment)
        var eocdOffset: Int?
        if bytes.count >= 22 {
            var i = bytes.count - 22
            while i >= searchStart {
                if bytes[i] == 0x50, bytes[i + 1] == 0x4B, bytes[i + 2] == 0x05, bytes[i + 3] == 0x06 {
                    let commentLength = Int(readUInt16(bytes, i + 20))
                    if i + 22 + commentLength == bytes.count {
                        eocdOffset = i
                        break
                    }
                }
                i -= 1
            }
        }
        guard let end = eocdOffset else {
            throw HistoryZipError.invalidArchive("brak nagłówka końca katalogu")
        }
        let entryCount = Int(readUInt16(bytes, end + 10))
        let centralOffset = Int(readUInt32(bytes, end + 16))
        var position = centralOffset
        var entries: [HistoryZipEntry] = []
        entries.reserveCapacity(entryCount)

        for _ in 0..<entryCount {
            guard position + 46 <= bytes.count else {
                throw HistoryZipError.invalidArchive("ucięty katalog centralny")
            }
            guard readUInt32(bytes, position) == 0x02014b50 else {
                throw HistoryZipError.invalidArchive("zły wpis katalogu centralnego")
            }
            let method = Int(readUInt16(bytes, position + 10))
            let compressedSize = Int(readUInt32(bytes, position + 20))
            let uncompressedSize = Int(readUInt32(bytes, position + 24))
            let nameLength = Int(readUInt16(bytes, position + 28))
            let extraLength = Int(readUInt16(bytes, position + 30))
            let commentLength = Int(readUInt16(bytes, position + 32))
            let localOffset = Int(readUInt32(bytes, position + 42))
            let nameStart = position + 46
            guard nameStart + nameLength <= bytes.count else {
                throw HistoryZipError.invalidArchive("ucięta nazwa wpisu")
            }
            let name = String(decoding: bytes[nameStart..<(nameStart + nameLength)], as: UTF8.self)
            position = nameStart + nameLength + extraLength + commentLength

            guard localOffset + 30 <= bytes.count else {
                throw HistoryZipError.invalidArchive("ucięty nagłówek lokalny")
            }
            guard readUInt32(bytes, localOffset) == 0x04034b50 else {
                throw HistoryZipError.invalidArchive("zły nagłówek lokalny")
            }
            let localNameLength = Int(readUInt16(bytes, localOffset + 26))
            let localExtraLength = Int(readUInt16(bytes, localOffset + 28))
            let dataStart = localOffset + 30 + localNameLength + localExtraLength
            guard dataStart + compressedSize <= bytes.count else {
                throw HistoryZipError.invalidArchive("ucięte dane wpisu")
            }
            let raw = Array(bytes[dataStart..<(dataStart + compressedSize)])
            let data: Data
            if method == 0 {
                data = Data(raw)
            } else if method == 8 {
                data = try inflateRaw(raw, expectedSize: uncompressedSize)
            } else {
                throw HistoryZipError.unsupportedCompression(method)
            }
            entries.append(HistoryZipEntry(name: name, data: data))
        }
        return entries
    }

    private static func inflateRaw(_ input: [UInt8], expectedSize: Int) throws -> Data {
        if expectedSize <= 0 { return Data() }
        var output = [UInt8](repeating: 0, count: expectedSize)
        let decoded = input.withUnsafeBufferPointer { src -> Int in
            output.withUnsafeMutableBufferPointer { dst -> Int in
                guard let srcBase = src.baseAddress, let dstBase = dst.baseAddress else { return 0 }
                return compression_decode_buffer(
                    dstBase, expectedSize, srcBase, input.count, nil, COMPRESSION_ZLIB
                )
            }
        }
        guard decoded > 0 else {
            throw HistoryZipError.invalidArchive("dekompresja deflate nie powiodła się")
        }
        if decoded <= output.count {
            return Data(output.prefix(decoded))
        }
        return Data(output)
    }
}
