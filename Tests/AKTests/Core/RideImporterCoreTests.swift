import XCTest
@testable import AK

final class RideImporterCoreTests: XCTestCase {
    func testFitExportSuffixedColumnsMapToCanonical() throws {
        let ride = try CoreTestSupport.loadCSV(
            """
            timestamp,distance_m,heart_rate_bpm,cadence_rpm,power_w
            2026-09-08T14:54:41Z,0,93,38,86
            """
        )

        XCTAssertEqual(ride["power"], [86])
        XCTAssertEqual(ride["hr"], [93])
        XCTAssertEqual(ride["cadence"], [38])
        XCTAssertEqual(ride["distance"], [0])
        XCTAssertEqual(ride["time"], [0])
        XCTAssertEqual(ride.name, "ride.csv")
        XCTAssertTrue(ride.columns["power_w"] == nil)
    }

    func testExistingCanonicalColumnWinsOverAlias() {
        let ride = Ride(columns: ["power": [200], "power_w": [999]], name: "x")
        XCTAssertEqual(ride["power"], [200])
        XCTAssertEqual(ride["power_w"], [999])

        let aliasOnly = Ride(columns: ["watts": [200], "power_w": [999]], name: "x")
        XCTAssertEqual(aliasOnly["power"], [200])
        XCTAssertEqual(aliasOnly["power_w"], [999])
    }

    func testSeparatorDetectionForCommaSemicolonTab() throws {
        for separator in [",", ";", "\t"] {
            let content = [
                ["timestamp", "heart_rate_bpm", "power_w"].joined(separator: separator),
                ["2026-08-05T15:13:44Z", "105", "206"].joined(separator: separator)
            ].joined(separator: "\n")
            let ride = try CoreTestSupport.loadCSV(content)
            XCTAssertEqual(ride["power"], [206], "separator \(separator)")
            XCTAssertEqual(ride["hr"], [105], "separator \(separator)")
            XCTAssertEqual(ride["time"], [0], "separator \(separator)")
        }
    }

    func testAliasNamesCoverHeartRatePowerAndPolish() throws {
        XCTAssertEqual(CoreColumnAliases.canonicalName(for: "heart_rate"), "hr")
        XCTAssertEqual(CoreColumnAliases.canonicalName(for: "Heart Rate"), "hr")
        XCTAssertEqual(CoreColumnAliases.canonicalName(for: "bpm"), "hr")
        XCTAssertEqual(CoreColumnAliases.canonicalName(for: "Tętno"), "hr")
        XCTAssertEqual(CoreColumnAliases.canonicalName(for: "power_w"), "power")
        XCTAssertEqual(CoreColumnAliases.canonicalName(for: "power_watts"), "power")
        XCTAssertEqual(CoreColumnAliases.canonicalName(for: "MOC"), "power")
        XCTAssertEqual(CoreColumnAliases.canonicalName(for: "heartrate_smooth"), "hr_smooth")
        XCTAssertEqual(CoreColumnAliases.canonicalName(for: "watts_smooth"), "power_smooth")
        XCTAssertEqual(
            CoreColumnAliases.canonicalName(for: "tymeventilation_smooth"), "ve_smooth"
        )

        let ride = try CoreTestSupport.loadCSV(
            """
            Time;Heart Rate;Power_Watts;Cadence_RPM;SmO2;VE;Temp;Total Hemoglobin;HeatStrainIndex
            0;93;86;38;60;70;30;14.5;1.5
            """
        )
        XCTAssertEqual(ride["time"], [0])
        XCTAssertEqual(ride["hr"], [93])
        XCTAssertEqual(ride["power"], [86])
        XCTAssertEqual(ride["cadence"], [38])
        XCTAssertEqual(ride["smo2"], [60])
        XCTAssertEqual(ride["ve"], [70])
        XCTAssertEqual(ride["temp"], [30])
        XCTAssertEqual(ride["thb"], [14.5])
        XCTAssertEqual(ride["heat_strain_index"], [1.5])
        XCTAssertFalse(ride.hasColumn("core_temperature"))
    }

    func testHeatStrainAliasPriorityAndAmbientTemp() throws {
        let ride = Ride(
            columns: [
                "time": [0, 1],
                "HeatStrainIndex": [1.0, 2.0],
                "hsi": [9.0, 9.0],
                "temp": [30.0, 31.0]
            ],
            name: "hsi.csv"
        )
        XCTAssertEqual(ride["heat_strain_index"], [1.0, 2.0])
        XCTAssertEqual(ride["hsi"], [9.0, 9.0])
        XCTAssertEqual(ride["temp"], [30.0, 31.0])
        XCTAssertFalse(ride.hasColumn("core_temperature"))

        let legacy = Ride(columns: ["time": [0], "HeatStrainIndex": [1.5]], name: "legacy.csv")
        XCTAssertEqual(legacy["heat_strain_index"], [1.5])
    }

    func testMissingTimeSynthesizedAndInvalidNumbersBecomeNaN() throws {
        let ride = try CoreTestSupport.loadCSV(
            """
            power_w,heart_rate
            100,abc
            ,nan
            """
        )
        XCTAssertEqual(ride["time"], [0, 1])
        XCTAssertEqual(ride["power"][0], 100)
        XCTAssertTrue(ride["power"][1].isNaN)
        XCTAssertTrue(ride["hr"][0].isNaN)
        XCTAssertTrue(ride["hr"][1].isNaN)
    }

    func testHRVColonValuesAreAveragedAndInterpolated() throws {
        let ride = try CoreTestSupport.loadCSV(
            """
            time,hrv
            0,50:60:55
            1,
            2,70
            """
        )
        XCTAssertEqual(ride["hrv"][0], 55, accuracy: 1e-9)
        XCTAssertEqual(ride["hrv"][1], 62.5, accuracy: 1e-9)
        XCTAssertEqual(ride["hrv"][2], 70, accuracy: 1e-9)
        XCTAssertTrue(CoreColumnAliases.cleanHRVValue("50:abc").isNaN)
    }

    func testEmptyFileThrows() throws {
        let url = try CoreTestSupport.writeTempFile("", name: "empty.csv")
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertThrowsError(try RideImporter.load(url))
    }

    func testTextRRColumnsCleanedPerCleanRRValue() throws {
        let ride = try CoreTestSupport.loadCSV(
            """
            time,rr_interval,power
            0,648,100
            1,0:00:00.8,110
            2,800000,120
            3,681:07:00,130
            4,0.75,140
            5,5,150
            6,12:34,160
            7, 900 ,170
            8,,180
            9,0:00:01.5,0:00:00.8
            10,50:abc,190
            11,1:2:3:4,200
            """
        )

        XCTAssertEqual(ride["time"], [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11])
        XCTAssertEqual(ride["power"][0], 100)
        XCTAssertEqual(ride["power"][11], 200)
        XCTAssertTrue(ride["power"][9].isNaN, "non-RR columns must not use RR time parsing")

        let rr = ride["rr_interval"]
        XCTAssertEqual(rr.count, 12)
        XCTAssertEqual(rr[0], 648, accuracy: 1e-9)
        XCTAssertEqual(rr[1], 800, accuracy: 1e-9)
        XCTAssertEqual(rr[2], 800, accuracy: 1e-9)
        XCTAssertTrue(rr[3].isNaN, "681:07:00 is out of the valid RR range like Python")
        XCTAssertEqual(rr[4], 750, accuracy: 1e-9)
        XCTAssertTrue(rr[5].isNaN)
        XCTAssertTrue(rr[6].isNaN)
        XCTAssertEqual(rr[7], 900, accuracy: 1e-9)
        XCTAssertTrue(rr[8].isNaN)
        XCTAssertEqual(rr[9], 1500, accuracy: 1e-9)
        XCTAssertTrue(rr[10].isNaN)
        XCTAssertTrue(rr[11].isNaN)
    }

    func testTextRRPartialColumnAndRRHeader() throws {
        let partial = try CoreTestSupport.loadCSV(
            """
            time,RR (ms)
            0,0:00:00.8
            1,681:07:00
            """
        )
        let partialRR = partial.columns["rr (ms)"] ?? []
        XCTAssertEqual(partialRR.count, 2)
        XCTAssertEqual(partialRR[0], 800, accuracy: 1e-9)
        XCTAssertTrue(partialRR[1].isNaN)

        let aliased = try CoreTestSupport.loadCSV(
            """
            time,rr
            0,0:00:00.8
            1,681:07:00
            """
        )
        let rr = aliased["rr"]
        XCTAssertEqual(rr[0], 800, accuracy: 1e-9)
        XCTAssertTrue(rr[1].isNaN)
    }

    func testRideSubscriptMissingIsEmptyAndAliasesResolve() {
        let ride = Ride(columns: ["time": [0, 1], "watts": [100, 200]], name: "named")
        XCTAssertEqual(ride.name, "named")
        XCTAssertEqual(ride["power"], [100, 200])
        XCTAssertEqual(ride["power_w"], [100, 200])
        XCTAssertEqual(ride["nonexistent"], [])
        XCTAssertEqual(ride.rowCount, 2)

        let unequal = Ride(columns: ["time": [0], "power": [10, 20]], name: "pad")
        XCTAssertEqual(unequal.rowCount, 2)
        XCTAssertEqual(unequal["time"][0], 0)
        XCTAssertTrue(unequal["time"][1].isNaN)
    }
}
