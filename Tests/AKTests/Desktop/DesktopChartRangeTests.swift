import XCTest
import Foundation
import CoreGraphics
@testable import AK

final class DesktopChartRangeTests: XCTestCase {

    func testFullRangeUsesFiniteXValues() {
        let range = AKDChartXRange.fullRange(of: [5.0, 0.0, 10.0, .nan, .infinity])
        XCTAssertEqual(range.lower, 0.0, accuracy: 1e-12)
        XCTAssertEqual(range.upper, 10.0, accuracy: 1e-12)

        let flat = AKDChartXRange.fullRange(of: [3.0, 3.0])
        XCTAssertEqual(flat.lower, 3.0, accuracy: 1e-12)
        XCTAssertEqual(flat.upper, 4.0, accuracy: 1e-12)

        let empty = AKDChartXRange.fullRange(of: [])
        XCTAssertEqual(empty.lower, 0.0, accuracy: 1e-12)
        XCTAssertEqual(empty.upper, 1.0, accuracy: 1e-12)
    }

    func testClampedKeepsRangeInsideFullDomainWithMinimumSpan() {
        let full = AKDChartXRange(lower: 0, upper: 100)
        XCTAssertEqual(AKDChartXRange(lower: 60, upper: 20), AKDChartXRange(lower: 20, upper: 60))
        XCTAssertEqual(AKDChartXRange(lower: -5, upper: 120).clamped(to: full), full)
        XCTAssertEqual(AKDChartXRange(lower: -5, upper: 20).clamped(to: full), AKDChartXRange(lower: 0, upper: 25))
        XCTAssertEqual(AKDChartXRange(lower: 90, upper: 120).clamped(to: full), AKDChartXRange(lower: 70, upper: 100))

        let degenerate = AKDChartXRange(lower: 40, upper: 40).clamped(to: full)
        XCTAssertEqual(degenerate.span, 0.01, accuracy: 1e-9)
        XCTAssertEqual(degenerate.lower, 39.995, accuracy: 1e-9)
        XCTAssertEqual(degenerate.upper, 40.005, accuracy: 1e-9)
    }

    func testZoomKeepsAnchorAndClampsSpan() {
        let full = AKDChartXRange(lower: 0, upper: 100)
        XCTAssertEqual(full.zoomed(by: 2, around: 50, within: full), AKDChartXRange(lower: 25, upper: 75))
        XCTAssertEqual(full.zoomed(by: 2, around: 0, within: full), AKDChartXRange(lower: 0, upper: 50))
        XCTAssertEqual(full.zoomed(by: 2, around: 100, within: full), AKDChartXRange(lower: 50, upper: 100))
        XCTAssertEqual(full.zoomed(by: 0.5, around: 50, within: full), full)

        let range = AKDChartXRange(lower: 25, upper: 75)
        XCTAssertEqual(range.zoomed(by: 2, around: 25, within: full), AKDChartXRange(lower: 25, upper: 50))

        let veryTight = full.zoomed(by: 1e12, around: 50, within: full)
        XCTAssertEqual(veryTight.span, 0.01, accuracy: 1e-9)
        XCTAssertEqual(veryTight.lower, 49.995, accuracy: 1e-9)
        XCTAssertEqual(veryTight.upper, 50.005, accuracy: 1e-9)

        XCTAssertEqual(range.zoomed(by: .nan, around: 50, within: full), range)
    }

    func testPanClampsAtBothEdges() {
        let full = AKDChartXRange(lower: 0, upper: 100)
        let range = AKDChartXRange(lower: 20, upper: 40)
        XCTAssertEqual(range.panned(by: 5, within: full), AKDChartXRange(lower: 25, upper: 45))
        XCTAssertEqual(range.panned(by: 100, within: full), AKDChartXRange(lower: 80, upper: 100))
        XCTAssertEqual(range.panned(by: -100, within: full), AKDChartXRange(lower: 0, upper: 20))
        XCTAssertEqual(full.panned(by: 10, within: full), full)
    }

    func testSelectionNormalizesClampsAndRejectsTinyOrDisjointRanges() {
        let full = AKDChartXRange(lower: 0, upper: 100)
        XCTAssertEqual(
            AKDChartXRange.selection(from: 60, to: 30, within: full),
            AKDChartXRange(lower: 30, upper: 60)
        )
        XCTAssertEqual(
            AKDChartXRange.selection(from: -10, to: 20, within: full),
            AKDChartXRange(lower: 0, upper: 20)
        )
        XCTAssertEqual(
            AKDChartXRange.selection(from: 90, to: 150, within: full),
            AKDChartXRange(lower: 90, upper: 100)
        )
        XCTAssertEqual(AKDChartXRange.selection(from: -10, to: 150, within: full), full)
        XCTAssertNil(AKDChartXRange.selection(from: 10, to: 10, within: full))
        XCTAssertNil(AKDChartXRange.selection(from: -20, to: -5, within: full))
        XCTAssertNil(AKDChartXRange.selection(from: .nan, to: 20, within: full))
    }

    func testLayoutZoomUsesVisibleDataForYAxis() {
        let spec = AKDChartSpec(
            x: [0, 1, 2, 3, 4],
            series: [AKDChartSeries(name: "Moc", values: [10, 20, 30, 40, 50], colorHex: "#00cc96")],
            title: ""
        )
        let size = CGSize(width: 400, height: 300)
        let full = AKDChartLayout(spec: spec, size: size)
        XCTAssertEqual(full.xMin, 0, accuracy: 1e-12)
        XCTAssertEqual(full.xMax, 4, accuracy: 1e-12)
        XCTAssertEqual(full.leftMin, 8, accuracy: 1e-9)
        XCTAssertEqual(full.leftMax, 52, accuracy: 1e-9)

        let zoomed = AKDChartLayout(
            spec: spec,
            size: size,
            xRange: AKDChartXRange(lower: 2, upper: 4)
        )
        XCTAssertEqual(zoomed.xMin, 2, accuracy: 1e-12)
        XCTAssertEqual(zoomed.xMax, 4, accuracy: 1e-12)
        XCTAssertEqual(zoomed.leftMin, 29, accuracy: 1e-9)
        XCTAssertEqual(zoomed.leftMax, 51, accuracy: 1e-9)
        XCTAssertGreaterThan(zoomed.leftMin, full.leftMin)
        XCTAssertLessThan(zoomed.leftMax, full.leftMax)
    }

    func testLayoutIgnoresHiddenSeriesAndKeepsFixedRange() {
        let spec = AKDChartSpec(
            x: [0, 1, 2, 3, 4],
            series: [
                AKDChartSeries(name: "A", values: [100, 200, 300, 400, 500], colorHex: "#00cc96", axis: .left),
                AKDChartSeries(name: "B", values: [10, 20, 30, 40, 50], colorHex: "#ef553b", axis: .left),
                AKDChartSeries(name: "R", values: [1, 2, 3, 4, 5], colorHex: "#ab63fa", axis: .right)
            ],
            title: ""
        )
        let size = CGSize(width: 400, height: 300)
        let all = AKDChartLayout(spec: spec, size: size)
        XCTAssertTrue(all.hasRight)

        let hidden = AKDChartLayout(spec: spec, size: size, hiddenSeries: [0, 2])
        XCTAssertFalse(hidden.hasRight)
        XCTAssertEqual(hidden.leftMin, 8, accuracy: 1e-9)
        XCTAssertEqual(hidden.leftMax, 52, accuracy: 1e-9)
        XCTAssertEqual(hidden.rightMin, 0, accuracy: 1e-12)
        XCTAssertEqual(hidden.rightMax, 1, accuracy: 1e-12)

        let fixedSpec = AKDChartSpec(
            x: [0, 1, 2, 3, 4],
            series: [AKDChartSeries(name: "SmO2", values: [40, 50, 60, 70, 80], colorHex: "#ab63fa")],
            title: "",
            fixedLeftRange: 0...100
        )
        let zoomedFixed = AKDChartLayout(
            spec: fixedSpec,
            size: size,
            xRange: AKDChartXRange(lower: 1, upper: 2)
        )
        XCTAssertEqual(zoomedFixed.leftMin, 0, accuracy: 1e-12)
        XCTAssertEqual(zoomedFixed.leftMax, 100, accuracy: 1e-12)
    }

    func testNearestIndexRespectsVisibleRange() {
        let spec = AKDChartSpec(
            x: [0, 1, 2, 3, 4],
            series: [AKDChartSeries(name: "Moc", values: [0, 10, 20, 30, 40], colorHex: "#00cc96")],
            title: ""
        )
        let size = CGSize(width: 400, height: 300)
        let full = AKDChartLayout(spec: spec, size: size)
        XCTAssertEqual(full.nearestIndex(spec: spec, targetX: 1.2) ?? -1, 1)
        XCTAssertEqual(full.nearestIndex(spec: spec, targetX: 3.6) ?? -1, 4)

        let zoomed = AKDChartLayout(
            spec: spec,
            size: size,
            xRange: AKDChartXRange(lower: 2, upper: 4)
        )
        XCTAssertEqual(zoomed.nearestIndex(spec: spec, targetX: 2.8) ?? -1, 3)
        XCTAssertEqual(zoomed.nearestIndex(spec: spec, targetX: 0.5) ?? -1, 2)
        XCTAssertEqual(zoomed.nearestIndex(spec: spec, targetX: 10.0) ?? -1, 4)
    }
}
