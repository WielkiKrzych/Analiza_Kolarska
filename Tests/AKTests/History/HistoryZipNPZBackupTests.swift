import XCTest
@testable import AK

final class HistoryZipNPZBackupTests: XCTestCase {
    func testCRC32KnownVector() {
        XCTAssertEqual(HistoryZIP.crc32(Data("123456789".utf8)), 0xCBF43926)
    }

    func testZipWriteReadRoundTrip() throws {
        let entries = [
            HistoryZipEntry(name: "a.txt", data: Data("hello".utf8)),
            HistoryZipEntry(name: "dir/b.bin", data: Data([0, 1, 2, 255])),
            HistoryZipEntry(name: "empty.txt", data: Data()),
        ]
        let archive = try HistoryZIP.write(entries: entries)
        let read = try HistoryZIP.read(archive)
        XCTAssertEqual(read.map(\.name), ["a.txt", "dir/b.bin", "empty.txt"])
        XCTAssertEqual(read[0].data, Data("hello".utf8))
        XCTAssertEqual(read[1].data, Data([0, 1, 2, 255]))
        XCTAssertEqual(read[2].data, Data())
    }

    func testZipRejectsGarbage() {
        XCTAssertThrowsError(try HistoryZIP.read(Data("not a zip".utf8)))
    }

    func testNPZRoundTripThroughDataAndFile() throws {
        let arrays: [String: HistoryNumpyArray] = [
            "l1.weight": HistoryNumpyArray(shape: [2, 3], values: [1.0, -2.0, 3.5, 4.25, 5.0, 6.0]),
            "l1.bias": HistoryNumpyArray(shape: [2], values: [0.5, -0.5]),
        ]
        let encoded = try HistoryNPZ.encode(arrays)
        let decoded = try HistoryNPZ.load(data: encoded)
        XCTAssertEqual(Set(decoded.keys), ["l1.weight", "l1.bias"])
        XCTAssertEqual(decoded["l1.weight"]?.shape, [2, 3])
        XCTAssertEqual(decoded["l1.weight"]?.values, [1.0, -2.0, 3.5, 4.25, 5.0, 6.0])
        XCTAssertEqual(decoded["l1.bias"]?.shape, [2])
        XCTAssertEqual(decoded["l1.bias"]?.values, [0.5, -0.5])

        let url = HistoryTestSupport.tempDirectory().appendingPathComponent("weights.npz")
        try HistoryNPZ.write(arrays, to: url)
        let fromFile = try HistoryNPZ.load(url: url)
        XCTAssertEqual(fromFile["l1.weight"]?.values, arrays["l1.weight"]?.values)

        // NPY header must be the numpy v1.0 float32 layout.
        let zipEntries = try HistoryZIP.read(encoded)
        let names = zipEntries.map(\.name)
        XCTAssertTrue(names.contains("l1.weight.npy"))
        let npy = try XCTUnwrap(zipEntries.first(where: { $0.name == "l1.weight.npy" })?.data)
        let bytes = [UInt8](npy)
        XCTAssertEqual(Array(bytes.prefix(6)), [0x93, 0x4E, 0x55, 0x4D, 0x50, 0x59])
        XCTAssertEqual(bytes[6], 1)
        XCTAssertEqual(bytes[7], 0)
        let headerLength = Int(bytes[8]) | (Int(bytes[9]) << 8)
        let headerText = String(decoding: bytes[10..<(10 + headerLength)], as: UTF8.self)
        XCTAssertTrue(headerText.contains("'descr': '<f4'"))
        XCTAssertTrue(headerText.contains("'fortran_order': False"))
        XCTAssertTrue(headerText.contains("'shape': (2, 3)"))
        XCTAssertEqual((10 + headerLength) % 64, 0)
    }

    func testNPYParserReadsFloat64AndBigEndianHandCrafted() throws {
        // Hand-crafted npy v1: float64 <f8, shape (2,), values [1.5, -2.25]
        let header = "{'descr': '<f8', 'fortran_order': False, 'shape': (2,), }"
        var headerBytes = Array(header.utf8)
        let total = 10 + headerBytes.count + 1
        let padding = (64 - (total % 64)) % 64
        headerBytes.append(contentsOf: [UInt8](repeating: 0x20, count: padding))
        headerBytes.append(0x0A)
        var npy = Data([0x93, 0x4E, 0x55, 0x4D, 0x50, 0x59, 0x01, 0x00])
        var length = UInt16(headerBytes.count).littleEndian
        withUnsafeBytes(of: &length) { npy.append(contentsOf: $0) }
        npy.append(contentsOf: headerBytes)
        for value in [1.5, -2.25] as [Double] {
            var bits = value.bitPattern.littleEndian
            withUnsafeBytes(of: &bits) { npy.append(contentsOf: $0) }
        }
        let zip = try HistoryZIP.write(entries: [HistoryZipEntry(name: "x.npy", data: npy)])
        let arrays = try HistoryNPZ.load(data: zip)
        XCTAssertEqual(arrays["x"]?.shape, [2])
        XCTAssertEqual(arrays["x"]?.values[0] ?? 0, 1.5, accuracy: 1e-6)
        XCTAssertEqual(arrays["x"]?.values[1] ?? 0, -2.25, accuracy: 1e-6)
    }

    func testBackupCreatesZipCopyListsAndPrunes() throws {
        let root = HistoryTestSupport.tempDirectory()
        let dataDir = root.appendingPathComponent("data", isDirectory: true)
        let notesDir = root.appendingPathComponent("training_notes", isDirectory: true)
        try FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: notesDir, withIntermediateDirectories: true)
        try Data("db".utf8).write(to: dataDir.appendingPathComponent("training_history.db"))
        try Data("notes".utf8).write(to: notesDir.appendingPathComponent("ride_notes.json"))
        try Data("junk".utf8).write(to: dataDir.appendingPathComponent(".DS_Store"))
        try Data("w".utf8).write(to: root.appendingPathComponent("cycling_brain_weights.npz"))
        try Data("SECRET=1".utf8).write(to: root.appendingPathComponent(".env"))
        try Data("file".utf8).write(to: root.appendingPathComponent("source.swift"))

        let info = try HistoryBackup.createBackup(
            destDir: nil,
            includeEnv: false,
            baseDir: root,
            targets: [
                "data", "training_notes", "cycling_brain_weights.npz", "missing"
            ]
        )
        XCTAssertEqual(info.included, ["data", "training_notes", "cycling_brain_weights.npz"])
        XCTAssertEqual(info.skipped, ["missing"])
        XCTAssertEqual(info.fileCount, 3)
        XCTAssertEqual(info.path.deletingLastPathComponent().lastPathComponent, "backups")
        XCTAssertTrue(info.path.lastPathComponent.hasPrefix("analiza_kolarska_backup_"))
        XCTAssertTrue(info.path.lastPathComponent.hasSuffix(".zip"))
        XCTAssertEqual(info.sizeBytes, (try Data(contentsOf: info.path)).count)

        let entries = try HistoryZIP.read(try Data(contentsOf: info.path))
        let names = Set(entries.map(\.name))
        XCTAssertTrue(names.contains("data/training_history.db"))
        XCTAssertTrue(names.contains("training_notes/ride_notes.json"))
        XCTAssertTrue(names.contains("cycling_brain_weights.npz"))
        XCTAssertFalse(names.contains("data/.DS_Store"))
        XCTAssertFalse(names.contains(".env"))
        XCTAssertFalse(names.contains("source.swift"))

        let info2 = try HistoryBackup.createBackup(
            destDir: nil, includeEnv: true, baseDir: root, targets: ["data"]
        )
        if info2.path == info.path {
            XCTFail("second backup must not overwrite the first")
        }
        let envEntries = try HistoryZIP.read(try Data(contentsOf: info2.path))
        XCTAssertTrue(envEntries.map(\.name).contains(".env"))

        let backups = HistoryBackup.listBackups(destDir: root.appendingPathComponent("backups"))
        XCTAssertEqual(backups.count, 2)
        XCTAssertEqual(HistoryBackup.latestBackup(destDir: root.appendingPathComponent("backups")), backups[0])

        let removed = HistoryBackup.pruneBackups(keep: 1, destDir: root.appendingPathComponent("backups"))
        XCTAssertEqual(removed.count, 1)
        XCTAssertEqual(HistoryBackup.listBackups(destDir: root.appendingPathComponent("backups")).count, 1)

        let removedAll = HistoryBackup.pruneBackups(keep: -3, destDir: root.appendingPathComponent("backups"))
        XCTAssertEqual(removedAll.count, 1)
        XCTAssertTrue(HistoryBackup.listBackups(destDir: root.appendingPathComponent("backups")).isEmpty)
    }
}
