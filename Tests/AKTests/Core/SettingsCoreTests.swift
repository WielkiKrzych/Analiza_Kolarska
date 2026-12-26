import SwiftUI
import XCTest
@testable import AK

final class SettingsCoreTests: XCTestCase {
    func testDefaultsMatchPythonSettingsAndExplicitDefaults() {
        let settings = Settings()
        XCTAssertEqual(settings.ftp, 275.0)
        XCTAssertEqual(settings.weight, 97.0)
        XCTAssertEqual(settings.cp, 380.0)
        XCTAssertEqual(settings.wPrime, 15600.0)
        XCTAssertEqual(settings.maxHR, 185.0)
        XCTAssertEqual(settings.extra[CoreSettingKey.riderHeight], 180.0)
        XCTAssertEqual(settings.extra[CoreSettingKey.riderAge], 30.0)
        XCTAssertEqual(settings.extra[CoreSettingKey.isMale], 1.0)
        XCTAssertEqual(settings.extra[CoreSettingKey.vt1Watts], 310.0)
        XCTAssertEqual(settings.extra[CoreSettingKey.vt2Watts], 360.0)
        XCTAssertEqual(settings.extra[CoreSettingKey.vt1Vent], 73.0)
        XCTAssertEqual(settings.extra[CoreSettingKey.vt2Vent], 105.0)
        XCTAssertEqual(settings.extra[CoreSettingKey.crankLength], 165.0)

        XCTAssertEqual(settings.riderHeight, 180.0)
        XCTAssertEqual(settings.riderAge, 30.0)
        XCTAssertTrue(settings.isMale)
        XCTAssertEqual(settings.vt1Watts, 310.0)
        XCTAssertEqual(settings.vt2Watts, 360.0)
        XCTAssertEqual(settings.vt1Vent, 73.0)
        XCTAssertEqual(settings.vt2Vent, 105.0)
        XCTAssertEqual(settings.crankLength, 165.0)
    }

    func testExtraSettersAndFreshDefaultsAfterSecondInit() {
        var settings = Settings()
        settings.weight = 80.0
        settings.isMale = false
        settings.riderAge = 35.0
        settings.vt1Watts = 250.0

        XCTAssertEqual(settings.weight, 80.0)
        XCTAssertEqual(settings.extra[CoreSettingKey.isMale], 0.0)
        XCTAssertFalse(settings.isMale)
        XCTAssertEqual(settings.extra[CoreSettingKey.riderAge], 35.0)
        XCTAssertEqual(settings.extra[CoreSettingKey.vt1Watts], 250.0)

        // A new session starts from the same defaults; values do not leak.
        let fresh = Settings()
        XCTAssertEqual(fresh.weight, 97.0)
        XCTAssertTrue(fresh.isMale)
        XCTAssertEqual(fresh.riderAge, 30.0)
        XCTAssertEqual(fresh.vt1Watts, 310.0)
    }

    func testSettingsViewCanBeConstructedWithBinding() {
        _ = SettingsView(settings: .constant(Settings()))
    }
}
