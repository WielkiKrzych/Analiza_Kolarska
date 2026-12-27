import XCTest
import Foundation
@testable import AK

func physioMakeFrame(_ cols: [String: [Double]]) -> PhysioFrame {
    return PhysioFrame(columns: cols)
}

func physioRampFrame(n: Int = 600, cp: Double = 280) -> PhysioFrame {
    var time: [Double] = []
    var watts: [Double] = []
    var hr: [Double] = []
    var cadence: [Double] = []
    for i in 0..<n {
        time.append(Double(i))
        watts.append(200.0 + 30.0 * sin(Double(i) / 30.0))
        hr.append(140.0 + 8.0 * sin(Double(i) / 50.0))
        cadence.append(90.0)
    }
    return PhysioFrame(columns: ["time": time, "watts": watts, "heartrate": hr, "cadence": cadence])
}

func physioStepTestFrame(stepSec: Int = 180, nSteps: Int = 10) -> PhysioFrame {
    let n = stepSec * nSteps
    var time: [Double] = []
    var watts: [Double] = []
    var hr: [Double] = []
    var smo2: [Double] = []
    var ve: [Double] = []
    var br: [Double] = []
    var core: [Double] = []
    var thb: [Double] = []
    for i in 0..<n {
        let t = Double(i)
        let step = floor(t / Double(stepSec))
        let w = 100.0 + 30.0 * step
        let intensity = (w - 100.0) / 270.0
        time.append(t)
        watts.append(w + 2.0 * sin(t / 7.0))
        hr.append(95.0 + 85.0 * intensity + 1.2 * sin(t / 9.0))
        smo2.append(72.0 - 45.0 * pow(intensity, 1.6) + 0.8 * sin(t / 11.0))
        ve.append(25.0 + 20.0 * intensity + 90.0 * pow(max(intensity - 0.55, 0.0), 1.5) + 1.0 * sin(t / 13.0))
        br.append(20.0 + 25.0 * intensity + 0.8 * sin(t / 17.0))
        core.append(37.1 + 1.4 * t / Double(n) + 0.01 * sin(t / 19.0))
        thb.append(12.5 + 0.04 * sin(t / 23.0))
    }
    return PhysioFrame(columns: [
        "time": time, "watts": watts, "heartrate": hr, "cadence": [Double](repeating: 90.0, count: n),
        "smo2": smo2, "thb": thb, "tymeventilation": ve, "tymebreathrate": br,
        "core_temperature": core, "skin_temperature": core.map { $0 - 4.0 }
    ])
}

func physioAssertClose(_ a: Double?, _ b: Double, accuracy: Double = 1e-6, message: String = "") {
    guard let a = a else {
        XCTFail("nil value. \(message)")
        return
    }
    XCTAssertEqual(a, b, accuracy: accuracy, message)
}

struct PhysioTestLCG {
    var state: UInt64
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        let v = Double((state >> 11) & 0x001FFFFFFFFFFFFF) / Double(1 << 53)
        return v
    }
}

func physioDeterministicNormal(_ n: Int, sd: Double, seed: UInt64 = 42) -> [Double] {
    var gen = PhysioTestLCG(state: seed)
    var out: [Double] = []
    while out.count < n {
        let u1 = max(gen.next(), 1e-12)
        let u2 = gen.next()
        let r = sqrt(-2.0 * log(u1))
        out.append(r * cos(2.0 * Double.pi * u2) * sd)
        if out.count < n {
            out.append(r * sin(2.0 * Double.pi * u2) * sd)
        }
    }
    return out
}
