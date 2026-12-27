import XCTest
import Foundation
import Darwin
import SwiftUI
@testable import AK

final class AKChartLayoutTests: XCTestCase {

    private func assertPoint(_ point: UnitPoint, _ expected: UnitPoint, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(point.x, expected.x, accuracy: 0.0001, file: file, line: line)
        XCTAssertEqual(point.y, expected.y, accuracy: 0.0001, file: file, line: line)
    }

    func testAxisTitleBandsAreSeparateFromTickLabels() {
        let size = CGSize(width: 600, height: 450)
        let plot = AKPerfChartLayout.plotRect(size: size, hasRightAxis: true)
        let leftPlot = AKPerfChartLayout.plotRect(size: size, hasRightAxis: false)

        XCTAssertGreaterThan(plot.width, 0)
        XCTAssertGreaterThan(plot.height, 0)
        XCTAssertGreaterThan(leftPlot.width, plot.width)

        // Y titles sit in the top band above the plot.
        let yTitleTop = AKPerfChartLayout.yTitlePoint()
        let yTitleBottom = yTitleTop.y + AKPerfChartLayout.titleLineHeight
        XCTAssertLessThan(yTitleBottom, plot.minY)

        let y2Title = AKPerfChartLayout.y2TitlePoint(size: size)
        XCTAssertEqual(y2Title.x, size.width - 2)
        XCTAssertLessThan(y2Title.y + AKPerfChartLayout.titleLineHeight, plot.minY)

        // X tick labels and the X title occupy separate bands below the plot.
        let xTickTop = plot.maxY + AKPerfChartLayout.xTickOffset
        let xTickBottom = xTickTop + AKPerfChartLayout.tickLineHeight
        let xTitle = AKPerfChartLayout.xTitlePoint(plot: plot, size: size)
        let xTitleTop = xTitle.y - AKPerfChartLayout.titleLineHeight
        XCTAssertEqual(xTitle.x, plot.midX)
        XCTAssertLessThanOrEqual(xTickBottom, xTitleTop)
        XCTAssertLessThan(xTitle.y, size.height)
    }

    func testExtremeTickAnchorsStayInsidePlotBounds() {
        let plot = CGRect(x: 58, y: 22, width: 500, height: 380)

        assertPoint(AKPerfChartLayout.xTickAnchor(at: plot.minX, plot: plot), .topLeading)
        assertPoint(AKPerfChartLayout.xTickAnchor(at: plot.maxX, plot: plot), .topTrailing)
        assertPoint(AKPerfChartLayout.xTickAnchor(at: plot.midX, plot: plot), .top)

        assertPoint(AKPerfChartLayout.yTickAnchor(at: plot.minY, plot: plot, leading: false), .topTrailing)
        assertPoint(AKPerfChartLayout.yTickAnchor(at: plot.maxY, plot: plot, leading: false), .bottomTrailing)
        assertPoint(AKPerfChartLayout.yTickAnchor(at: plot.midY, plot: plot, leading: false), .trailing)

        assertPoint(AKPerfChartLayout.yTickAnchor(at: plot.minY, plot: plot, leading: true), .topLeading)
        assertPoint(AKPerfChartLayout.yTickAnchor(at: plot.maxY, plot: plot, leading: true), .bottomLeading)
        assertPoint(AKPerfChartLayout.yTickAnchor(at: plot.midY, plot: plot, leading: true), .leading)
    }

    func testPoincarePlotReservesBottomAndSideBands() {
        for size in [CGSize(width: 600, height: 360), CGSize(width: 320, height: 360)] {
            let plot = AKPerfChartLayout.poincarePlotRect(size: size)
            XCTAssertGreaterThan(plot.width, 0)
            XCTAssertGreaterThan(plot.height, 0)
            XCTAssertLessThanOrEqual(plot.maxX + AKPerfChartLayout.rightMarginWithoutAxis, size.width)
            let xTickBottom = plot.maxY + AKPerfChartLayout.xTickOffset + AKPerfChartLayout.tickLineHeight
            XCTAssertLessThanOrEqual(xTickBottom, size.height)
        }
    }
}

final class PhysioLineChartSeriesTests: XCTestCase {

    private func series(_ names: [String]) -> [PhysioChartSeries] {
        return names.enumerated().map { index, name in
            PhysioChartSeries(
                name: name,
                color: index == 0 ? .blue : .red,
                points: [PhysioChartPoint(x: 0, y: Double(index)), PhysioChartPoint(x: 1, y: Double(index + 1))]
            )
        }
    }

    func testLegendIsShownOnlyForMultipleSeries() {
        let single = PhysioLineChart(title: "CP", series: series(["CP"]))
        XCTAssertFalse(single.showsLegend)

        let empty = PhysioLineChart(title: "Brak", series: [])
        XCTAssertFalse(empty.showsLegend)

        let multiple = PhysioLineChart(title: "CP vs FTP", series: series(["CP", "FTP"]))
        XCTAssertTrue(multiple.showsLegend)
        XCTAssertEqual(multiple.series.map(\.name), ["CP", "FTP"])
    }
}

final class HistoryAICoachPresentationTests: XCTestCase {

    func testCoachTitleDoesNotClaimAppleMLX() {
        let title = HistoryAICoachView.title
        XCTAssertFalse(title.localizedCaseInsensitiveContains("MLX"))
        XCTAssertTrue(title.contains("CPU Swift"))
    }

    func testErrorMessagesHideModelEnvironmentPath() {
        let secretPath = "/Users/someone/private-env/cycling_brain_weights.npz"
        let cocoaError = NSError(
            domain: NSCocoaErrorDomain,
            code: NSFileWriteNoPermissionError,
            userInfo: [
                NSFilePathErrorKey: secretPath,
                NSLocalizedDescriptionKey: "Nie można zapisać pliku \(secretPath)",
            ]
        )
        let posixError = NSError(
            domain: NSPOSIXErrorDomain,
            code: Int(EACCES),
            userInfo: [
                NSFilePathErrorKey: secretPath,
                NSLocalizedDescriptionKey: "Brak dostępu do \(secretPath)",
            ]
        )

        for error in [cocoaError as Error, posixError as Error] {
            for message in [
                HistoryAICoachErrorMapper.trainingMessage(for: error),
                HistoryAICoachErrorMapper.modelLoadMessage(for: error),
            ] {
                XCTAssertFalse(message.isEmpty)
                XCTAssertFalse(message.contains(secretPath))
                XCTAssertFalse(message.contains("/Users/"))
                XCTAssertFalse(message.contains("cycling_brain_weights.npz"))
                XCTAssertTrue(message.contains("Nie udało się"))
            }
        }
    }

    func testKnownPolishErrorsArePreserved() {
        XCTAssertEqual(
            HistoryAICoachErrorMapper.trainingMessage(for: HistoryMLError.missingColumn("watts_smooth")),
            "Brak kolumny danych: watts_smooth"
        )
        XCTAssertEqual(
            HistoryAICoachErrorMapper.trainingMessage(for: HistoryMLError.emptyTrainingData("Brak próbek do treningu modelu")),
            "Brak próbek do treningu modelu"
        )
        XCTAssertEqual(
            HistoryAICoachErrorMapper.modelLoadMessage(for: HistoryNPZError.invalid("zła sygnatura NPY")),
            "Nieprawidłowy plik NPZ/NPY: zła sygnatura NPY"
        )
    }
}
