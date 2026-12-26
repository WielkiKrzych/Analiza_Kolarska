import XCTest
@testable import AK

final class HistoryMLTests: XCTestCase {
    private func tinyModel() -> HistoryPhysioNet {
        HistoryPhysioNet(
            l1: HistoryLinearLayer(inDim: 3, outDim: 2, weight: [1, 0, 0, 0, 1, 0], bias: [0, 0]),
            l2: HistoryLinearLayer(inDim: 2, outDim: 2, weight: [1, 0, 0, 1], bias: [0, 0]),
            l3: HistoryLinearLayer(inDim: 2, outDim: 1, weight: [1, 1], bias: [0])
        )
    }

    private func loss(_ model: HistoryPhysioNet, inputs: [[Float]], targets: [Float]) -> Double {
        var total = 0.0
        for i in 0..<inputs.count {
            let diff = Double(model.forward(inputs[i])) - Double(targets[i])
            total += diff * diff
        }
        return total / Double(inputs.count)
    }

    func testForwardUsesReluAndLayerLayout() {
        let model = tinyModel()
        XCTAssertEqual(model.forward([2, 3, 5]), 5.0, accuracy: 1e-6)
        // Negative pre-activations are clamped to zero by ReLU.
        XCTAssertEqual(model.forward([-2, -3, 5]), 0.0, accuracy: 1e-6)
    }

    func testRandomModelIsDeterministicForSeed() {
        let a = HistoryPhysioNet.random(seed: 7)
        let b = HistoryPhysioNet.random(seed: 7)
        let c = HistoryPhysioNet.random(seed: 8)
        XCTAssertEqual(a.l1.weight, b.l1.weight)
        XCTAssertEqual(a.l3.bias, b.l3.bias)
        XCTAssertNotEqual(a.l1.weight, c.l1.weight)
    }

    func testBackpropMatchesFiniteDifferences() {
        var model = HistoryPhysioNet(
            l1: HistoryLinearLayer(inDim: 3, outDim: 2, weight: [0.5, -0.2, 0.1, 0.3, 0.4, -0.1], bias: [0.05, -0.02]),
            l2: HistoryLinearLayer(inDim: 2, outDim: 2, weight: [0.6, -0.3, 0.2, 0.5], bias: [0.01, 0.03]),
            l3: HistoryLinearLayer(inDim: 2, outDim: 1, weight: [0.7, -0.4], bias: [0.02])
        )
        let inputs: [[Float]] = [[1.0, 2.0, -1.0], [0.5, -0.5, 1.5]]
        let targets: [Float] = [0.8, 0.6]
        let grads = HistoryML.computeGradients(model: model, inputs: inputs, targets: targets)

        let eps: Float = 1e-2
        let base = loss(model, inputs: inputs, targets: targets)
        var plus = model
        plus.l1.weight[0] += eps
        var minus = model
        minus.l1.weight[0] -= eps
        let numerical = (loss(plus, inputs: inputs, targets: targets) - loss(minus, inputs: inputs, targets: targets)) / Double(2 * eps)
        XCTAssertEqual(Double(grads.l1Weight[0]), numerical, accuracy: max(2e-2, abs(numerical) * 0.05))
        XCTAssertLessThan(base, Double.greatestFiniteMagnitude)

        var plusBias = model
        plusBias.l3.bias[0] += eps
        var minusBias = model
        minusBias.l3.bias[0] -= eps
        let numericalBias = (loss(plusBias, inputs: inputs, targets: targets) - loss(minusBias, inputs: inputs, targets: targets)) / Double(2 * eps)
        XCTAssertEqual(Double(grads.l3Bias[0]), numericalBias, accuracy: max(2e-2, abs(numericalBias) * 0.05))
    }

    func testModelSaveLoadRoundTripAndTransposedWeight() throws {
        let dir = HistoryTestSupport.tempDirectory()
        let url = dir.appendingPathComponent("weights.npz")
        let model = HistoryPhysioNet.random(seed: 42)
        try HistoryML.saveModel(model, filepath: url.path)

        let arrays = try HistoryNPZ.load(url: url)
        XCTAssertEqual(arrays["l1.weight"]?.shape, [64, 3])
        XCTAssertEqual(arrays["l2.weight"]?.shape, [64, 64])
        XCTAssertEqual(arrays["l3.weight"]?.shape, [1, 64])
        XCTAssertEqual(arrays["l1.bias"]?.shape, [64])
        XCTAssertEqual(arrays["l3.bias"]?.shape, [1])

        var loaded = HistoryPhysioNet.random(seed: 1)
        XCTAssertTrue(HistoryML.loadModel(&loaded, filepath: url.path))
        XCTAssertEqual(loaded.l1.weight, model.l1.weight)
        XCTAssertEqual(loaded.l2.weight, model.l2.weight)
        XCTAssertEqual(loaded.l3.weight, model.l3.weight)
        XCTAssertEqual(loaded.l1.bias, model.l1.bias)
        XCTAssertEqual(loaded.l3.bias, model.l3.bias)

        // Transposed weight layout (in, out) is accepted and transposed on load.
        var transposed = model.l1.weight
        for o in 0..<64 {
            for i in 0..<3 {
                transposed[i * 64 + o] = model.l1.weight[o * 3 + i]
            }
        }
        let altArrays: [String: HistoryNumpyArray] = [
            "l1.weight": HistoryNumpyArray(shape: [3, 64], values: transposed),
            "l1.bias": arrays["l1.bias"] ?? HistoryNumpyArray(shape: [64], values: model.l1.bias),
        ]
        let altURL = dir.appendingPathComponent("alt.npz")
        try HistoryNPZ.write(altArrays, to: altURL)
        var altModel = HistoryPhysioNet.random(seed: 2)
        XCTAssertTrue(HistoryML.loadModel(&altModel, filepath: altURL.path))
        XCTAssertEqual(altModel.l1.weight, model.l1.weight)

        XCTAssertFalse(HistoryML.loadModel(&altModel, filepath: dir.appendingPathComponent("missing.npz").path))
    }

    func testFilterAndPrepareMatchesPythonScaling() throws {
        let rows = 40
        var watts = Array(repeating: 280.0, count: rows)
        for i in 0..<5 { watts[i] = 100.0 }
        let table = HistoryTable(columns: [
            "watts_smooth": watts,
            "heartrate_smooth": Array(repeating: 150.0, count: rows),
            "cadence_smooth": Array(repeating: 80.0, count: rows),
            "time_min": (0..<rows).map { Double($0) },
        ], count: rows)
        let prepared = try XCTUnwrap(HistoryML.filterAndPrepare(table: table, targetWatts: 280))
        XCTAssertEqual(prepared.inputs.count, 35)
        XCTAssertEqual(prepared.inputs[0][0], 280.0 / 500.0, accuracy: 1e-6)
        XCTAssertEqual(prepared.inputs[0][1], 80.0 / 120.0, accuracy: 1e-6)
        XCTAssertEqual(prepared.inputs[0][2], 5.0 / 39.0, accuracy: 1e-6)
        XCTAssertEqual(prepared.targets[0], 150.0 / 200.0, accuracy: 1e-6)
        XCTAssertNil(HistoryML.filterAndPrepare(table: table, targetWatts: 280, minSamples: 36))
        XCTAssertNil(HistoryML.filterAndPrepare(table: table, targetWatts: 500))

        // Cadence column absent -> zeros, like np.zeros_like(w).
        let noCadence = HistoryTable(columns: [
            "watts_smooth": Array(repeating: 280.0, count: rows),
            "heartrate_smooth": Array(repeating: 150.0, count: rows),
            "time_min": Array(repeating: 0.0, count: rows),
        ], count: rows)
        let noCad = try XCTUnwrap(HistoryML.filterAndPrepare(table: noCadence, targetWatts: 280, minSamples: 30))
        XCTAssertEqual(noCad.inputs[0][1], 0)
        // 0 / 0 max time is NaN -> nan_to_num -> 0.
        XCTAssertEqual(noCad.inputs[0][2], 0)

        XCTAssertNil(HistoryML.filterAndPrepare(table: HistoryTable(columns: [:], count: 0), targetWatts: 280))
    }

    func testPredictOnlyUsesSavedWeightsAndScaling() throws {
        let dir = HistoryTestSupport.tempDirectory()
        let modelURL = dir.appendingPathComponent("model.npz")
        let model = HistoryPhysioNet.random(seed: 99)
        try HistoryML.saveModel(model, filepath: modelURL.path)

        let table = HistoryTable(columns: [
            "watts_smooth": [500, 250, 0],
            "cadence_smooth": [120, 60, 0],
            "time_min": [0, 30, 60],
        ], count: 3)
        let predictions = try XCTUnwrap(HistoryML.predictOnly(table: table, modelURL: modelURL))
        XCTAssertEqual(predictions.count, 3)
        var loaded = HistoryPhysioNet.random(seed: 1)
        XCTAssertTrue(HistoryML.loadModel(&loaded, filepath: modelURL.path))
        let inputs: [[Float]] = [
            [1.0, 1.0, 0.0],
            [0.5, 0.5, 0.5],
            [0.0, 0.0, 1.0],
        ]
        for i in 0..<3 {
            let expected = Double(loaded.forward(inputs[i])) * 200.0
            XCTAssertEqual(predictions[i], expected, accuracy: 0.01)
            XCTAssertEqual(predictions[i], Double(loaded.forward(inputs[i]) * Float(200)))
        }
        XCTAssertNil(HistoryML.predictOnly(table: table, modelURL: dir.appendingPathComponent("none.npz")))
        XCTAssertNil(HistoryML.predictOnly(table: HistoryTable(columns: [:], count: 0), modelURL: modelURL))
    }

    func testTrainCyclingBrainProducesModelHistoryAndPredictions() throws {
        let dir = HistoryTestSupport.tempDirectory()
        let modelURL = dir.appendingPathComponent("brain.npz")
        let historyURL = dir.appendingPathComponent("history.json")
        let count = 30
        let table = HistoryTable(columns: [
            "watts_smooth": Array(repeating: 280.0, count: count),
            "heartrate_smooth": Array(repeating: 150.0, count: count),
            "cadence_smooth": Array(repeating: 80.0, count: count),
            "time_min": (0..<count).map { Double($0) },
        ], count: count)

        var statuses: [String] = []
        var progressEvents: [(Int, Int)] = []
        var completed = false
        let callback = HistoryTrainingCallback(
            onStatus: { statuses.append($0) },
            onProgress: { progressEvents.append(($0, $1)) },
            onError: { XCTFail("unexpected load error: \($0)") },
            onComplete: { completed = true }
        )
        let result = try HistoryML.trainCyclingBrain(
            table: table,
            epochs: 2,
            callback: callback,
            trainingZones: [("base", 280.0)],
            modelURL: modelURL,
            historyURL: historyURL
        )
        XCTAssertTrue(completed)
        XCTAssertEqual(result.predictions.count, count)
        XCTAssertTrue(result.predictions.allSatisfy { $0.isFinite })
        XCTAssertFalse(result.wasLoaded)
        XCTAssertNotNil(result.hrBase)
        XCTAssertNil(result.hrThresh)
        XCTAssertEqual(result.history.count, 1)
        XCTAssertNotNil(result.history[0].hrBase)
        XCTAssertNil(result.history[0].hrThresh)
        XCTAssertTrue(statuses.contains("Trenowanie modelu ogólnego (cały plik)..."))
        XCTAssertTrue(statuses.contains("Kalibracja strefy: 280W..."))
        XCTAssertTrue(progressEvents.contains { $0.0 == 0 && $0.1 == 1 })
        XCTAssertTrue(FileManager.default.fileExists(atPath: modelURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: historyURL.path))

        var reloaded = HistoryPhysioNet.random(seed: 5)
        XCTAssertTrue(HistoryML.loadModel(&reloaded, filepath: modelURL.path))

        let rawData = try Data(contentsOf: historyURL)
        let rawObject = try JSONSerialization.jsonObject(with: rawData, options: [])
        let array = try XCTUnwrap(rawObject as? [[String: Any]])
        XCTAssertEqual(array.count, 1)
        XCTAssertTrue(array[0]["hr_thresh"] is NSNull)
        XCTAssertTrue(array[0]["hr_base"] is NSNumber)

        XCTAssertThrowsError(try HistoryML.trainCyclingBrain(table: HistoryTable(columns: [:], count: 0)))
    }

    func testHistoryJSONCompatibilityAndLastValues() throws {
        let dir = HistoryTestSupport.tempDirectory()
        let historyURL = dir.appendingPathComponent("brain_evolution_history.json")
        try HistoryML.updateHistory(
            hrBase: 150.5, hrThresh: nil, fileURL: historyURL, sourceFile: nil
        )
        try HistoryML.updateHistory(
            hrBase: nil, hrThresh: 165.0, fileURL: historyURL, sourceFile: "ride.csv"
        )
        let rawData = try Data(contentsOf: historyURL)
        let rawObject = try JSONSerialization.jsonObject(with: rawData, options: [])
        let array = try XCTUnwrap(rawObject as? [[String: Any]])
        XCTAssertEqual(array.count, 2)
        XCTAssertEqual((array[0]["hr_base"] as? NSNumber)?.doubleValue ?? 0, 150.5, accuracy: 1e-9)
        XCTAssertTrue(array[0]["hr_thresh"] is NSNull)
        XCTAssertNil(array[0]["source_file"])
        XCTAssertTrue(array[1]["hr_base"] is NSNull)
        XCTAssertEqual((array[1]["hr_thresh"] as? NSNumber)?.doubleValue ?? 0, 165.0, accuracy: 1e-9)
        XCTAssertEqual(array[1]["source_file"] as? String, "ride.csv")
        let date = try XCTUnwrap(array[0]["date"] as? String)
        let regex = try NSRegularExpression(pattern: "^\\d{4}-\\d{2}-\\d{2} \\d{2}:\\d{2}$")
        XCTAssertNotNil(regex.firstMatch(in: date, options: [], range: NSRange(location: 0, length: (date as NSString).length)))
        XCTAssertNotNil(array[0]["timestamp"] as? NSNumber)

        let entries = HistoryML.loadHistory(url: historyURL)
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries[0].hrBase, 150.5)
        XCTAssertNil(entries[0].hrThresh)
        XCTAssertNil(entries[1].hrBase)
        XCTAssertEqual(entries[1].hrThresh, 165.0)
        let last = HistoryML.lastHistoryValues(entries)
        XCTAssertEqual(last.base, 150.5)
        XCTAssertEqual(last.thresh, 165.0)

        // Legacy string "None" entries read as nil.
        let legacy = """
        [{"timestamp": 1, "date": "2026-01-01 10:00", "hr_base": "None", "hr_thresh": "160.5"}]
        """
        let legacyURL = dir.appendingPathComponent("legacy.json")
        try Data(legacy.utf8).write(to: legacyURL)
        let legacyEntries = HistoryML.loadHistory(url: legacyURL)
        XCTAssertEqual(legacyEntries.count, 1)
        XCTAssertNil(legacyEntries[0].hrBase)
        XCTAssertEqual(legacyEntries[0].hrThresh, 160.5)

        let corruptURL = dir.appendingPathComponent("corrupt.json")
        try Data("not json".utf8).write(to: corruptURL)
        XCTAssertTrue(HistoryML.loadHistory(url: corruptURL).isEmpty)
    }
}
