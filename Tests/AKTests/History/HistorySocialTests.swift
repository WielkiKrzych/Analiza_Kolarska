import XCTest
@testable import AK

final class HistorySocialTests: XCTestCase {
    func testFTPPercentileInterpolationAndCategory() {
        let service = HistoryComparisonService()
        let ranking = service.getFtpPercentile(ftpWkg: 3.2, gender: "M")
        XCTAssertEqual(ranking.metric, "FTP/kg")
        XCTAssertEqual(ranking.value, 3.2)
        let expected = 40.0 + (55.0 - 40.0) * (3.2 / 3.5)
        XCTAssertEqual(ranking.percentile, expected, accuracy: 1e-9)
        XCTAssertEqual(ranking.category, "Cat 5")
        XCTAssertEqual(ranking.sampleSize, 10000)

        let aboveMax = service.getFtpPercentile(ftpWkg: 7.5, gender: "M")
        XCTAssertEqual(aboveMax.percentile, 99.0)
        XCTAssertEqual(aboveMax.category, "World Tour Pro")

        let female = service.getFtpPercentile(ftpWkg: 2.0, gender: "F")
        XCTAssertEqual(female.percentile, 25.0 + (40.0 - 25.0) * (2.0 / 2.5), accuracy: 1e-9)
    }

    func testVO2maxPercentileInterpolationAndFitnessLevel() {
        let service = HistoryComparisonService()
        let ranking = service.getVo2maxPercentile(vo2max: 40, age: 35, gender: "M")
        XCTAssertEqual(ranking.metric, "VO2max")
        XCTAssertEqual(ranking.percentile, 50.0 + (75.0 - 50.0) * (40.0 / 45.0), accuracy: 1e-9)
        XCTAssertEqual(ranking.category, "Excellent")
        XCTAssertEqual(ranking.sampleSize, 5000)

        let elite = service.getVo2maxPercentile(vo2max: 60, age: 35, gender: "M")
        XCTAssertEqual(elite.percentile, 95.0)
        XCTAssertEqual(elite.category, "Elite")

        let low = service.getVo2maxPercentile(vo2max: 20, age: 25, gender: "F")
        XCTAssertEqual(low.percentile, 10.0 + (25.0 - 10.0) * (20.0 / 28.0), accuracy: 1e-9)
        XCTAssertEqual(low.category, "Average")
    }

    func testSummaryRankingsHonourZeros() {
        let service = HistoryComparisonService()
        let both = service.getSummaryRankings(ftp: 250, weight: 75, vo2max: 50, age: 30, gender: "M")
        XCTAssertEqual(both.map(\.metric), ["FTP/kg", "VO2max"])
        let noVo2 = service.getSummaryRankings(ftp: 250, weight: 75, vo2max: 0, age: 30, gender: "M")
        XCTAssertEqual(noVo2.map(\.metric), ["FTP/kg"])
        let noWeight = service.getSummaryRankings(ftp: 250, weight: 0, vo2max: 50, age: 30, gender: "M")
        XCTAssertEqual(noWeight.map(\.metric), ["VO2max"])
    }

    func testDataAnonymizerBracketsAndHash() {
        let anonymizer = HistoryDataAnonymizer()
        XCTAssertEqual(anonymizer.getBracket(32, HistoryDataAnonymizer.ageBrackets), "30-35")
        XCTAssertEqual(anonymizer.getBracket(35, HistoryDataAnonymizer.ageBrackets), "35-40")
        XCTAssertEqual(anonymizer.getBracket(20, HistoryDataAnonymizer.ageBrackets), "18-25")
        XCTAssertEqual(anonymizer.getBracket(10, HistoryDataAnonymizer.ageBrackets), "unknown")
        XCTAssertEqual(anonymizer.getBracket(70.2, HistoryDataAnonymizer.weightBrackets), "70-75")
        XCTAssertEqual(anonymizer.getBracket(100, HistoryDataAnonymizer.weightBrackets), "unknown")

        let id1 = anonymizer.createAnonymousId("user@example.com")
        let id2 = anonymizer.createAnonymousId("user@example.com")
        let id3 = anonymizer.createAnonymousId("other@example.com")
        XCTAssertEqual(id1.count, 16)
        XCTAssertEqual(id1, id2)
        XCTAssertNotEqual(id1, id3)
        XCTAssertTrue(id1.allSatisfy { $0.isHexDigit })
    }

    func testAnonymizeSessionAndProfile() throws {
        let anonymizer = HistoryDataAnonymizer()
        let n = 1200
        let zones: [Double] = Array(repeating: 1.0, count: 600) + Array(repeating: 2.0, count: 600)
        let table = HistoryTable(columns: [
            "watts": Array(repeating: 200.0, count: n),
            "Zone": zones,
        ], count: 600)
        let result = anonymizer.anonymizeSession(
            table: table,
            metrics: ["avg_watts": 200.0, "np": 250.0, "tss": 80.0],
            age: 35,
            weight: 75.0,
            gender: "M"
        )
        XCTAssertEqual(result["age_bracket"] as? String, "35-40")
        XCTAssertEqual(result["weight_bracket"] as? String, "75-80")
        XCTAssertEqual(result["gender"] as? String, "M")
        XCTAssertEqual(result["ftp_wkg"] as? Double ?? 0, 250.0 / 75.0, accuracy: 1e-9)
        XCTAssertEqual(result["duration_min"] as? Double ?? 0, 10.0)
        XCTAssertEqual(result["tss"] as? Double ?? 0, 80.0)
        XCTAssertEqual(result["mmp_5s_wkg"] as? Double ?? 0, 200.0 / 75.0, accuracy: 1e-9)
        XCTAssertEqual(result["mmp_1m_wkg"] as? Double ?? 0, 200.0 / 75.0, accuracy: 1e-9)
        XCTAssertEqual(result["mmp_5m_wkg"] as? Double ?? 0, 200.0 / 75.0, accuracy: 1e-9)
        XCTAssertEqual(result["mmp_20m_wkg"] as? Double ?? 0, 200.0 / 75.0, accuracy: 1e-9)
        let zoneDist = try XCTUnwrap(result["zone_distribution"] as? [String: Double])
        XCTAssertEqual(zoneDist["1"] ?? 0, 0.5, accuracy: 1e-9)
        XCTAssertEqual(zoneDist["2"] ?? 0, 0.5, accuracy: 1e-9)

        let noWeight = anonymizer.anonymizeSession(
            table: table,
            metrics: ["avg_watts": 200.0, "np": 250.0],
            age: 35,
            weight: 0,
            gender: "F"
        )
        XCTAssertEqual(noWeight["weight_bracket"] as? String, "70-75")
        XCTAssertEqual(noWeight["ftp_wkg"] as? Double ?? 0, 250.0 / 70.0, accuracy: 1e-9)

        let profile = anonymizer.anonymizeProfile(
            userId: "user@example.com",
            age: 30,
            weight: 80,
            gender: "F",
            ftp: 200,
            mmpData: ["5s": 1000, "1m": 500, "5m": 350, "20m": 300, "vo2max": 55]
        )
        XCTAssertEqual(profile.anonymousId.count, 16)
        XCTAssertEqual(profile.ageBracket, "30-35")
        XCTAssertEqual(profile.weightBracket, "80-85")
        XCTAssertEqual(profile.ftpWkg, 2.5, accuracy: 1e-9)
        XCTAssertEqual(profile.vo2maxEstimate, 55)
        XCTAssertEqual(profile.mmp5sWkg, 12.5, accuracy: 1e-9)
        XCTAssertEqual(profile.mmp1mWkg, 6.25, accuracy: 1e-9)
        XCTAssertEqual(profile.mmp5mWkg, 4.375, accuracy: 1e-9)
        XCTAssertEqual(profile.mmp20mWkg, 3.75, accuracy: 1e-9)
    }

    func testReferenceDataHelpers() {
        XCTAssertEqual(HistoryReferenceData.getAgeBracket(age: 17), "20-29")
        XCTAssertEqual(HistoryReferenceData.getAgeBracket(age: 30), "30-39")
        XCTAssertEqual(HistoryReferenceData.getAgeBracket(age: 60), "50-59")
        let table = HistoryReferenceData.getReferenceTable(metric: "cp_wkg", gender: "M", age: 35)
        XCTAssertFalse(table.isEmpty)
        XCTAssertTrue(HistoryReferenceData.getReferenceTable(metric: "bad", gender: "M", age: 35).isEmpty)
        // Reference table tuples are (percentile, value).
        let ref: [(Double, Double)] = [(10, 3.0), (50, 4.0), (90, 5.0)]
        XCTAssertEqual(HistoryReferenceData.interpolatePercentile(value: 2.0, refTable: ref), 10.0)
        XCTAssertEqual(HistoryReferenceData.interpolatePercentile(value: 6.0, refTable: ref), 90.0)
        XCTAssertEqual(HistoryReferenceData.interpolatePercentile(value: 4.5, refTable: ref), 70.0, accuracy: 1e-9)
        XCTAssertEqual(HistoryReferenceData.interpolatePercentile(value: 4.0, refTable: []), 50.0)
        XCTAssertEqual(HistoryReferenceData.classifyPercentile(96), "Elita")
        XCTAssertEqual(HistoryReferenceData.classifyPercentile(90), "Wybitny")
        XCTAssertEqual(HistoryReferenceData.classifyPercentile(75), "Bardzo dobry")
        XCTAssertEqual(HistoryReferenceData.classifyPercentile(50), "Powyżej średniej")
        XCTAssertEqual(HistoryReferenceData.classifyPercentile(25), "Poniżej średniej")
        XCTAssertEqual(HistoryReferenceData.classifyPercentile(10), "Wymaga poprawy")
    }
}
