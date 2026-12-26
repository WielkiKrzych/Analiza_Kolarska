import Foundation
import XCTest
@testable import AK

enum CoreTestSupport {
    static func writeTempFile(_ content: String, name: String = "ride.csv") throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("core-\(UUID().uuidString)-\(name)")
        try content.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    static func loadCSV(_ content: String, name: String = "ride.csv") throws -> Ride {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("core-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent(name)
        try content.write(to: url, atomically: true, encoding: .utf8)
        return try RideImporter.load(url)
    }

    /// Deterministic synthetic step/ramp session used by validator tests.
    static func syntheticRamp(durationSec: Int, steps: Int, noise: Double = 2.0) -> Ride {
        let stepDuration = durationSec / steps
        var power: [Double] = []
        power.reserveCapacity(durationSec)
        let pattern: [Double] = [0, 1, -1, 0.5, -0.5]
        for step in 0..<steps {
            let base = 100.0 + Double(step) * 50.0
            for k in 0..<stepDuration {
                power.append(base + noise * pattern[k % pattern.count])
            }
        }
        if power.count < durationSec, let last = power.last {
            while power.count < durationSec { power.append(last) }
        } else if power.count > durationSec {
            power = Array(power.prefix(durationSec))
        }
        let time = (0..<power.count).map { Double($0) }
        let cadence = Array(repeating: 85.0, count: power.count)
        return Ride(
            columns: ["time": time, "power": power, "cadence": cadence],
            name: "synthetic_ramp.csv"
        )
    }
}
