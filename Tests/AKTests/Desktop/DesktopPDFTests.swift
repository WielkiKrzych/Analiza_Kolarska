import XCTest
import Foundation
import CoreGraphics
import PDFKit
@testable import AK

final class DesktopPDFTests: XCTestCase {

    private func settings() -> Settings {
        var s = Settings()
        s.cp = 280.0
        s.wPrime = 20000.0
        s.weight = 75.0
        s.maxHR = 185.0
        s.extra["vt1_watts"] = 220.0
        s.extra["vt2_watts"] = 290.0
        s.extra["vt1_vent"] = 50.0
        s.extra["vt2_vent"] = 80.0
        return s
    }

    private func rampRide() -> Ride {
        let n = 1800
        var time = [Double](repeating: 0, count: n)
        var power = [Double](repeating: 0, count: n)
        var hr = [Double](repeating: 0, count: n)
        var smo2 = [Double](repeating: 0, count: n)
        var ve = [Double](repeating: 0, count: n)
        var br = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let t = Double(i)
            let w = 100.0 + 30.0 * floor(t / 180.0)
            let intensity = (w - 100.0) / 270.0
            time[i] = t
            power[i] = w
            hr[i] = 95.0 + 85.0 * intensity
            smo2[i] = 72.0 - 45.0 * pow(intensity, 1.6)
            let excess = max(intensity - 0.55, 0.0)
            ve[i] = 25.0 + 20.0 * intensity + 90.0 * pow(excess, 1.5)
            br[i] = 20.0 + 25.0 * intensity
        }
        return Ride(columns: [
            "time": time, "power": power, "hr": hr,
            "cadence": Array(repeating: 90.0, count: n),
            "smo2": smo2, "thb": Array(repeating: 12.5, count: n),
            "ve": ve, "tymebreathrate": br
        ], name: "ramp.csv")
    }

    private func constantRide() -> Ride {
        let n = 600
        return Ride(columns: [
            "time": (0..<n).map { Double($0) },
            "power": Array(repeating: 200.0, count: n),
            "hr": Array(repeating: 140.0, count: n),
            "cadence": Array(repeating: 90.0, count: n),
            "smo2": Array(repeating: 60.0, count: n),
            "thb": Array(repeating: 12.0, count: n),
            "ve": Array(repeating: 50.0, count: n),
            "tymebreathrate": Array(repeating: 25.0, count: n)
        ], name: "const.csv")
    }

    private func pageCount(_ data: Data) -> Int? {
        guard let provider = CGDataProvider(data: data as CFData),
              let doc = CGPDFDocument(provider) else { return nil }
        return doc.numberOfPages
    }

    private func pdfText(_ data: Data) -> String? {
        guard let doc = PDFDocument(data: data) else { return nil }
        return doc.string
    }

    func testSummaryPDFRampHasEightPagesAndThresholdTable() {
        let s = settings()
        let ride = rampRide()
        let pipeline = AKDPipeline.run(ride: ride, hasRide: true, settings: s)
        let summary = AKDSummaryBuilder.build(pipeline: pipeline, settings: s)
        let data = AKDPDF.buildSummaryPDF(pipeline: pipeline, summary: summary, settings: s, fileName: "ramp.csv")

        XCTAssertGreaterThan(data.count, 1000)
        XCTAssertEqual(String(data: data.prefix(5), encoding: .ascii), "%PDF-")
        XCTAssertEqual(pageCount(data), 8)

        guard let text = pdfText(data) else {
            XCTFail("PDFKit could not read generated PDF")
            return
        }
        XCTAssertTrue(text.contains("Podsumowanie Treningu"), "missing title page text")
        XCTAssertTrue(text.contains("Plik: ramp.csv"))
        XCTAssertTrue(text.contains("CP: 280 W | W': 20000 J"))
        XCTAssertTrue(text.contains("Waga: 75.0 kg"))
        XCTAssertTrue(text.contains("Przebieg Treningu"))
        XCTAssertTrue(text.contains("Model Matematyczny CP"))
        XCTAssertTrue(text.contains("SmO2 vs THb w czasie"))
        XCTAssertTrue(text.contains("Progi Wentylacyjne (VT1/VT2)"))
        XCTAssertTrue(text.contains("Progi SmO2 (LT1/LT2)"))
        XCTAssertTrue(text.contains("Estymacja VO2max"))

        // Same VT1 row as tests/test_summary_pdf_thresholds.py: power 220 W,
        // HR/VE from the detected thresholds (169 bpm / 72.2 L/min), BR 45 /min, TV 1604 mL.
        XCTAssertTrue(text.contains("VT1 (Próg Tlenowy)"))
        XCTAssertTrue(text.contains("220 W"))
        XCTAssertTrue(text.contains("169 bpm"))
        XCTAssertTrue(text.contains("72.2 L/min"))
        XCTAssertTrue(text.contains("45 /min"))
        XCTAssertTrue(text.contains("1604 mL"))
        XCTAssertTrue(text.contains("VT2 (Próg Beztlenowy)"))
        XCTAssertTrue(text.contains("290 W"))
        XCTAssertTrue(text.contains("VT1: ~79% CP | VT2: ~104% CP"))
    }

    func testSummaryPDFConstantRideHasAllPagesAndLTNotDetected() {
        let s = settings()
        let ride = constantRide()
        let pipeline = AKDPipeline.run(ride: ride, hasRide: true, settings: s)
        let summary = AKDSummaryBuilder.build(pipeline: pipeline, settings: s)
        let data = AKDPDF.buildSummaryPDF(pipeline: pipeline, summary: summary, settings: s, fileName: "const.csv")

        XCTAssertGreaterThan(data.count, 1000)
        XCTAssertEqual(String(data: data.prefix(5), encoding: .ascii), "%PDF-")
        XCTAssertEqual(pageCount(data), 8)
        guard let text = pdfText(data) else {
            XCTFail("PDFKit could not read generated PDF")
            return
        }
        XCTAssertTrue(text.contains("LT1 (SteadyState)"))
        XCTAssertTrue(text.contains("Nie wykryto"))
        XCTAssertTrue(text.contains("LT2 (RCP)"))
        XCTAssertTrue(text.contains("Estymowane VO2max: 40.3 ml/kg/min"))
        XCTAssertTrue(text.contains("MMP5: 200 W"))
    }

    func testSummaryPDFUsesAdvancedMoxyThresholds() {
        let s = settings()
        let ride = makeAdvancedMoxyRampRide(oscillation: false)
        let pipeline = AKDPipeline.run(ride: ride, hasRide: true, settings: s)
        let summary = AKDSummaryBuilder.build(pipeline: pipeline, settings: s)
        XCTAssertEqual(summary.smo2?.t1Watts ?? -1, 220.0, accuracy: 1e-9)
        XCTAssertEqual(summary.smo2?.t2OnsetWatts ?? -1, 280.0, accuracy: 1e-9)
        let data = AKDPDF.buildSummaryPDF(pipeline: pipeline, summary: summary, settings: s, fileName: "moxy_ramp.csv")
        guard let doc = PDFDocument(data: data), let page = doc.page(at: 6), let pageText = page.string else {
            XCTFail("PDFKit could not read page 6 of generated PDF")
            return
        }
        XCTAssertTrue(pageText.contains("Progi SmO2 (LT1/LT2)"))
        XCTAssertTrue(pageText.contains("220 W"))
        XCTAssertTrue(pageText.contains("146 bpm"))
        XCTAssertTrue(pageText.contains("66.2%"))
        XCTAssertTrue(pageText.contains("280 W"))
        XCTAssertTrue(pageText.contains("166 bpm"))
        XCTAssertTrue(pageText.contains("59.5%"))
        XCTAssertTrue(pageText.contains("LT1: ~79% CP"))
    }
}
