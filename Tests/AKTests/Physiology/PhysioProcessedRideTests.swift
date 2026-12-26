import XCTest
import Foundation
@testable import AK

final class PhysioProcessedRideTests: XCTestCase {

    func testProcessedRideKeepsGapMaskingWithoutReprocessing() {
        // 1 s ride with a 60 s recording pause (>30 s): 0...59 then 120...179.
        var time: [Double] = []
        var power: [Double] = []
        var hr: [Double] = []
        var smo2: [Double] = []
        for t in 0..<60 {
            time.append(Double(t))
            power.append(150.0 + Double(t))
            hr.append(130.0 + Double(t) * 0.1)
            smo2.append(70.0 - Double(t) * 0.05)
        }
        for t in 120..<180 {
            time.append(Double(t))
            power.append(150.0 + Double(t))
            hr.append(130.0 + Double(t) * 0.1)
            smo2.append(70.0 - Double(t) * 0.05)
        }
        let ride = Ride(columns: [
            "time": time,
            "power": power,
            "hr": hr,
            "smo2": smo2
        ], name: "gap.csv")
        let pipeline = AKDPipeline.run(
            ride: ride,
            hasRide: true,
            settings: Settings(),
            modelURL: URL(fileURLWithPath: "/nonexistent/model.npz")
        )
        let prepared = pipeline.physiologyRide
        XCTAssertTrue(prepared.isProcessed)
        XCTAssertEqual(prepared.rowCount, 180)

        let frame = PhysioFrame.processed(ride: prepared)
        // Legacy Physiology aliases must resolve on the already processed ride.
        XCTAssertEqual(frame.colOrEmpty("watts").count, 180)
        XCTAssertEqual(frame.colOrEmpty("hr").count, 180)
        XCTAssertNotNil(frame.columns["watts_smooth"])
        XCTAssertNotNil(frame.columns["watts_smooth_5s"])
        XCTAssertNotNil(frame.columns["smo2_smooth_ultra"])

        // Processed ride must be replayed as-is, not interpolated/smoothed again.
        let watts = frame.colOrEmpty("watts")
        let processedWatts = pipeline.processed.col("watts") ?? []
        XCTAssertEqual(watts.count, processedWatts.count)
        for i in 0..<min(watts.count, processedWatts.count) {
            if processedWatts[i].isNaN {
                XCTAssertTrue(watts[i].isNaN, "gap sample \(i) must stay masked")
            } else {
                XCTAssertEqual(watts[i], processedWatts[i], accuracy: 1e-9)
            }
        }

        // The pause (59, 120) stays NaN for every signal; a second process_data
        // pass would bridge it with interpolated values.
        for i in 60..<120 {
            XCTAssertTrue(watts[i].isNaN, "power gap sample \(i) was interpolated")
            XCTAssertTrue(frame.colOrEmpty("hr")[i].isNaN, "hr gap sample \(i) was interpolated")
            XCTAssertTrue(frame.colOrEmpty("smo2")[i].isNaN, "smo2 gap sample \(i) was interpolated")
        }
        XCTAssertFalse(watts[59].isNaN)
        XCTAssertFalse(watts[120].isNaN)

        let smooth = frame.columns["watts_smooth"] ?? []
        let processedSmooth = pipeline.processed.col("watts_smooth") ?? []
        XCTAssertEqual(smooth.count, processedSmooth.count)
        for i in 0..<min(smooth.count, processedSmooth.count) {
            if processedSmooth[i].isNaN {
                XCTAssertTrue(smooth[i].isNaN, "smoothed gap sample \(i) must stay masked")
            } else {
                XCTAssertEqual(smooth[i], processedSmooth[i], accuracy: 1e-9)
            }
        }
    }
}
