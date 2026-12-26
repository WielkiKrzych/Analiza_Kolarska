import Foundation

enum HistoryMLError: Error, LocalizedError {
    case missingColumn(String)
    case emptyTrainingData(String)

    var errorDescription: String? {
        switch self {
        case .missingColumn(let name): return "Brak kolumny danych: \(name)"
        case .emptyTrainingData(let message): return message
        }
    }
}

struct HistoryLinearLayer {
    var inDim: Int
    var outDim: Int
    var weight: [Float] // row-major (outDim x inDim)
    var bias: [Float]   // (outDim)

    init(inDim: Int, outDim: Int, weight: [Float]? = nil, bias: [Float]? = nil) {
        self.inDim = inDim
        self.outDim = outDim
        if let weight, weight.count == outDim * inDim {
            self.weight = weight
        } else {
            self.weight = Array(repeating: 0, count: outDim * inDim)
        }
        if let bias, bias.count == outDim {
            self.bias = bias
        } else {
            self.bias = Array(repeating: 0, count: outDim)
        }
    }
}

/// Deterministic pseudo-random generator used for fresh model initialization.
struct HistoryRandomGenerator {
    var state: UInt64
    init(seed: UInt64) { self.state = seed }
    mutating func nextUnit() -> Float {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        let value = Double(state >> 11) / Double(UInt64(1) << 53)
        return Float(value)
    }
    mutating func uniform(_ bound: Float) -> Float {
        return (nextUnit() * 2.0 - 1.0) * bound
    }
}

/// Port of `PhysioNet` from `modules/ml_logic.py`: 3 -> 64 -> 64 -> 1 with ReLU.
struct HistoryPhysioNet {
    var l1: HistoryLinearLayer
    var l2: HistoryLinearLayer
    var l3: HistoryLinearLayer

    init(
        l1: HistoryLinearLayer = HistoryLinearLayer(inDim: 3, outDim: 64),
        l2: HistoryLinearLayer = HistoryLinearLayer(inDim: 64, outDim: 64),
        l3: HistoryLinearLayer = HistoryLinearLayer(inDim: 64, outDim: 1)
    ) {
        self.l1 = l1
        self.l2 = l2
        self.l3 = l3
    }

    static func random(seed: UInt64 = 0x5EED1234) -> HistoryPhysioNet {
        var rng = HistoryRandomGenerator(seed: seed)
        func makeLayer(inDim: Int, outDim: Int) -> HistoryLinearLayer {
            let bound = 1.0 / Float(inDim).squareRoot()
            var weight = [Float](repeating: 0, count: outDim * inDim)
            for i in weight.indices { weight[i] = rng.uniform(bound) }
            var bias = [Float](repeating: 0, count: outDim)
            for i in bias.indices { bias[i] = rng.uniform(bound) }
            return HistoryLinearLayer(inDim: inDim, outDim: outDim, weight: weight, bias: bias)
        }
        return HistoryPhysioNet(
            l1: makeLayer(inDim: 3, outDim: 64),
            l2: makeLayer(inDim: 64, outDim: 64),
            l3: makeLayer(inDim: 64, outDim: 1)
        )
    }

    static func layerForward(_ layer: HistoryLinearLayer, input: [Float], relu: Bool) -> [Float] {
        var out = [Float](repeating: 0, count: layer.outDim)
        for o in 0..<layer.outDim {
            var sum = layer.bias[o]
            let base = o * layer.inDim
            for i in 0..<layer.inDim {
                let x = i < input.count ? input[i] : 0
                sum += layer.weight[base + i] * x
            }
            out[o] = relu ? (sum > 0 ? sum : 0) : sum
        }
        return out
    }

    func forward(_ input: [Float]) -> Float {
        let padded: [Float]
        if input.count == l1.inDim {
            padded = input
        } else {
            var x = [Float](repeating: 0, count: l1.inDim)
            for i in 0..<min(input.count, l1.inDim) { x[i] = input[i] }
            padded = x
        }
        let h1 = HistoryPhysioNet.layerForward(l1, input: padded, relu: true)
        let h2 = HistoryPhysioNet.layerForward(l2, input: h1, relu: true)
        let out = HistoryPhysioNet.layerForward(l3, input: h2, relu: false)
        return out.first ?? 0
    }

    func forwardAll(_ inputs: [[Float]]) -> [Float] {
        return inputs.map { forward($0) }
    }
}

struct HistoryGradients {
    var l1Weight: [Float]
    var l1Bias: [Float]
    var l2Weight: [Float]
    var l2Bias: [Float]
    var l3Weight: [Float]
    var l3Bias: [Float]

    static func zeros(for model: HistoryPhysioNet) -> HistoryGradients {
        HistoryGradients(
            l1Weight: Array(repeating: 0, count: model.l1.weight.count),
            l1Bias: Array(repeating: 0, count: model.l1.bias.count),
            l2Weight: Array(repeating: 0, count: model.l2.weight.count),
            l2Bias: Array(repeating: 0, count: model.l2.bias.count),
            l3Weight: Array(repeating: 0, count: model.l3.weight.count),
            l3Bias: Array(repeating: 0, count: model.l3.bias.count)
        )
    }
}

/// Adam optimizer matching `mlx.optimizers.Adam` defaults (lr 0.02, betas 0.9/0.999, eps 1e-8).
final class HistoryAdamOptimizer {
    let learningRate: Float
    private let beta1: Float = 0.9
    private let beta2: Float = 0.999
    private let eps: Float = 1e-8
    private var stepCount = 0
    private var firstMoment: HistoryGradients?
    private var secondMoment: HistoryGradients?

    init(learningRate: Float) {
        self.learningRate = learningRate
    }

    func step(model: inout HistoryPhysioNet, grads: HistoryGradients) {
        if firstMoment == nil {
            firstMoment = HistoryGradients.zeros(for: model)
            secondMoment = HistoryGradients.zeros(for: model)
        }
        guard var m = firstMoment, var v = secondMoment else { return }
        stepCount += 1
        let biasCorrection1 = Float(1.0 - pow(Double(beta1), Double(stepCount)))
        let biasCorrection2 = Float(1.0 - pow(Double(beta2), Double(stepCount)))

        func update(_ param: inout [Float], _ grad: [Float], _ mean: inout [Float], _ variance: inout [Float]) {
            let count = min(param.count, min(grad.count, min(mean.count, variance.count)))
            for i in 0..<count {
                let g = grad[i]
                let mi = beta1 * mean[i] + (1.0 - beta1) * g
                let vi = beta2 * variance[i] + (1.0 - beta2) * g * g
                mean[i] = mi
                variance[i] = vi
                let mHat = mi / biasCorrection1
                let vHat = vi / biasCorrection2
                param[i] -= learningRate * mHat / (vHat.squareRoot() + eps)
            }
        }

        update(&model.l1.weight, grads.l1Weight, &m.l1Weight, &v.l1Weight)
        update(&model.l1.bias, grads.l1Bias, &m.l1Bias, &v.l1Bias)
        update(&model.l2.weight, grads.l2Weight, &m.l2Weight, &v.l2Weight)
        update(&model.l2.bias, grads.l2Bias, &m.l2Bias, &v.l2Bias)
        update(&model.l3.weight, grads.l3Weight, &m.l3Weight, &v.l3Weight)
        update(&model.l3.bias, grads.l3Bias, &m.l3Bias, &v.l3Bias)

        firstMoment = m
        secondMoment = v
    }
}

struct HistoryTrainingCallback {
    var onStatus: (String) -> Void
    var onProgress: (Int, Int) -> Void
    var onError: (Error) -> Void
    var onComplete: () -> Void

    init(
        onStatus: @escaping (String) -> Void = { _ in },
        onProgress: @escaping (Int, Int) -> Void = { _, _ in },
        onError: @escaping (Error) -> Void = { _ in },
        onComplete: @escaping () -> Void = {}
    ) {
        self.onStatus = onStatus
        self.onProgress = onProgress
        self.onError = onError
        self.onComplete = onComplete
    }
}

struct HistoryBrainEntry {
    var timestamp: Double?
    var date: String
    var sourceFile: String?
    var hrBase: Double?
    var hrThresh: Double?
}

struct HistoryTrainResult {
    var predictions: [Double]
    var hrBase: Double?
    var hrThresh: Double?
    var wasLoaded: Bool
    var history: [HistoryBrainEntry]
}

/// Port of `modules/ml_logic.py` (PhysioNet weights I/O, prediction, training,
/// brain_evolution_history.json) with a pure-Swift neural network implementation.
enum HistoryML {
    static let mlEpochsDefault = 200
    static let mlLearningRateDefault: Float = 0.02

    // MARK: - Weights (.npz) I/O

    private static func extractWeight(
        _ array: HistoryNumpyArray, outDim: Int, inDim: Int
    ) -> [Float]? {
        guard array.values.count == outDim * inDim else { return nil }
        if array.shape.count == 2 {
            if array.shape[0] == outDim && array.shape[1] == inDim { return array.values }
            if array.shape[0] == inDim && array.shape[1] == outDim {
                var transposed = [Float](repeating: 0, count: outDim * inDim)
                for o in 0..<outDim {
                    for i in 0..<inDim {
                        transposed[o * inDim + i] = array.values[i * outDim + o]
                    }
                }
                return transposed
            }
            return nil
        }
        if array.shape.count == 1 { return array.values }
        return nil
    }

    private static func applyWeights(
        _ arrays: [String: HistoryNumpyArray], prefix: String, layer: inout HistoryLinearLayer
    ) throws {
        guard let weightArray = arrays["\(prefix).weight"] else { return }
        guard let biasArray = arrays["\(prefix).bias"] else { return }
        guard let weight = extractWeight(weightArray, outDim: layer.outDim, inDim: layer.inDim) else {
            throw HistoryNPZError.invalid("zły kształt wag \(prefix).weight")
        }
        guard biasArray.values.count == layer.outDim else {
            throw HistoryNPZError.invalid("zły kształt biasu \(prefix).bias")
        }
        layer.weight = weight
        layer.bias = biasArray.values
    }

    @discardableResult
    static func loadModel(
        _ model: inout HistoryPhysioNet, filepath: String, onError: ((Error) -> Void)? = nil
    ) -> Bool {
        guard FileManager.default.fileExists(atPath: filepath) else { return false }
        do {
            let arrays = try HistoryNPZ.load(url: URL(fileURLWithPath: filepath))
            try applyWeights(arrays, prefix: "l1", layer: &model.l1)
            try applyWeights(arrays, prefix: "l2", layer: &model.l2)
            try applyWeights(arrays, prefix: "l3", layer: &model.l3)
            return true
        } catch {
            onError?(error)
            return false
        }
    }

    static func saveModel(_ model: HistoryPhysioNet, filepath: String) throws {
        let arrays: [String: HistoryNumpyArray] = [
            "l1.weight": HistoryNumpyArray(shape: [model.l1.outDim, model.l1.inDim], values: model.l1.weight),
            "l1.bias": HistoryNumpyArray(shape: [model.l1.outDim], values: model.l1.bias),
            "l2.weight": HistoryNumpyArray(shape: [model.l2.outDim, model.l2.inDim], values: model.l2.weight),
            "l2.bias": HistoryNumpyArray(shape: [model.l2.outDim], values: model.l2.bias),
            "l3.weight": HistoryNumpyArray(shape: [model.l3.outDim, model.l3.inDim], values: model.l3.weight),
            "l3.bias": HistoryNumpyArray(shape: [model.l3.outDim], values: model.l3.bias),
        ]
        try HistoryNPZ.write(arrays, to: URL(fileURLWithPath: filepath))
    }

    // MARK: - Backprop + MSE

    static func computeGradients(
        model: HistoryPhysioNet, inputs: [[Float]], targets: [Float]
    ) -> HistoryGradients {
        var grads = HistoryGradients.zeros(for: model)
        let n = min(inputs.count, targets.count)
        if n == 0 { return grads }
        let twoOverN = Float(2.0) / Float(n)
        let d1 = model.l1.outDim
        let i1 = model.l1.inDim
        let d2 = model.l2.outDim
        let i2 = model.l2.inDim
        let d3 = model.l3.outDim
        let i3 = model.l3.inDim

        var pre1 = [Float](repeating: 0, count: d1)
        var h1 = [Float](repeating: 0, count: d1)
        var pre2 = [Float](repeating: 0, count: d2)
        var h2 = [Float](repeating: 0, count: d2)
        var out = [Float](repeating: 0, count: d3)
        var dOut = [Float](repeating: 0, count: d3)
        var dh2 = [Float](repeating: 0, count: d2)
        var dh1 = [Float](repeating: 0, count: d1)

        for sample in 0..<n {
            let x = inputs[sample]
            for o in 0..<d1 {
                var sum = model.l1.bias[o]
                let base = o * i1
                for i in 0..<i1 {
                    let xv = i < x.count ? x[i] : 0
                    sum += model.l1.weight[base + i] * xv
                }
                pre1[o] = sum
                h1[o] = sum > 0 ? sum : 0
            }
            for o in 0..<d2 {
                var sum = model.l2.bias[o]
                let base = o * i2
                for i in 0..<i2 {
                    let hv = i < h1.count ? h1[i] : 0
                    sum += model.l2.weight[base + i] * hv
                }
                pre2[o] = sum
                h2[o] = sum > 0 ? sum : 0
            }
            for o in 0..<d3 {
                var sum = model.l3.bias[o]
                let base = o * i3
                for i in 0..<i3 {
                    let hv = i < h2.count ? h2[i] : 0
                    sum += model.l3.weight[base + i] * hv
                }
                out[o] = sum
            }

            let y = targets[sample]
            for o in 0..<d3 {
                dOut[o] = twoOverN * (out[o] - (o == 0 ? y : 0))
            }
            for i in 0..<d2 { dh2[i] = 0 }
            for o in 0..<d3 {
                let d = dOut[o]
                grads.l3Bias[o] += d
                let base = o * i3
                for i in 0..<i3 {
                    let hv = i < h2.count ? h2[i] : 0
                    grads.l3Weight[base + i] += d * hv
                    if i < d2 {
                        dh2[i] += d * model.l3.weight[base + i]
                    }
                }
            }
            for i in 0..<d2 where pre2[i] <= 0 {
                dh2[i] = 0
            }
            for i in 0..<d1 { dh1[i] = 0 }
            for o in 0..<d2 {
                let d = dh2[o]
                grads.l2Bias[o] += d
                let base = o * i2
                for i in 0..<i2 {
                    let hv = i < h1.count ? h1[i] : 0
                    grads.l2Weight[base + i] += d * hv
                    if i < d1 {
                        dh1[i] += d * model.l2.weight[base + i]
                    }
                }
            }
            for i in 0..<d1 where pre1[i] <= 0 {
                dh1[i] = 0
            }
            for o in 0..<d1 {
                let d = dh1[o]
                grads.l1Bias[o] += d
                let base = o * i1
                for i in 0..<i1 {
                    let xv = i < x.count ? x[i] : 0
                    grads.l1Weight[base + i] += d * xv
                }
            }
        }
        return grads
    }

    // MARK: - Dataset preparation (ml_logic.py: predict_only / filter_and_prepare)

    private static func buildGeneralDataset(
        _ table: HistoryTable
    ) throws -> (inputs: [[Float]], targets: [Float]) {
        guard table.has("watts_smooth") else { throw HistoryMLError.missingColumn("watts_smooth") }
        guard table.has("heartrate_smooth") else { throw HistoryMLError.missingColumn("heartrate_smooth") }
        guard table.has("time_min") else { throw HistoryMLError.missingColumn("time_min") }
        let watts = table.values("watts_smooth")
        let hr = table.values("heartrate_smooth")
        let timeMin = table.values("time_min")
        let n = min(table.count, min(watts.count, min(hr.count, timeMin.count)))
        if n == 0 { throw HistoryMLError.emptyTrainingData("Brak próbek do treningu modelu") }
        let maxTime = HistoryMath.nanMax(timeMin)
        let hasCadence = table.has("cadence_smooth")
        let cadence = table.values("cadence_smooth")
        var inputs: [[Float]] = []
        var targets: [Float] = []
        inputs.reserveCapacity(n)
        targets.reserveCapacity(n)
        for i in 0..<n {
            let w = HistoryMath.sanitizeFloat(watts[i] / 500.0)
            let c: Float = hasCadence
                ? HistoryMath.sanitizeFloat((i < cadence.count ? cadence[i] : Double.nan) / 120.0)
                : 0.0
            let t = HistoryMath.sanitizeFloat(timeMin[i] / maxTime)
            let y = HistoryMath.sanitizeFloat(hr[i] / 200.0)
            inputs.append([w, c, t])
            targets.append(y)
        }
        return (inputs, targets)
    }

    static func filterAndPrepare(
        table: HistoryTable, targetWatts: Double, tolerance: Double = 15.0, minSamples: Int = 30
    ) -> (inputs: [[Float]], targets: [Float])? {
        guard table.has("watts_smooth"), table.has("heartrate_smooth"), table.has("time_min") else {
            return nil
        }
        let watts = table.values("watts_smooth")
        let hr = table.values("heartrate_smooth")
        let timeMin = table.values("time_min")
        let n = min(table.count, min(watts.count, min(hr.count, timeMin.count)))
        if n == 0 { return nil }
        let hasCadence = table.has("cadence_smooth")
        let cadence = table.values("cadence_smooth")
        let maxTime = HistoryMath.nanMax(timeMin)

        var indices: [Int] = []
        for i in 0..<n {
            let w = watts[i]
            if w.isNaN { continue }
            if w >= targetWatts - tolerance && w <= targetWatts + tolerance {
                indices.append(i)
            }
        }
        if indices.count < minSamples { return nil }

        var inputs: [[Float]] = []
        var targets: [Float] = []
        inputs.reserveCapacity(indices.count)
        targets.reserveCapacity(indices.count)
        for i in indices {
            let w = HistoryMath.sanitizeFloat(watts[i] / 500.0)
            let c: Float = hasCadence
                ? HistoryMath.sanitizeFloat((i < cadence.count ? cadence[i] : Double.nan) / 120.0)
                : 0.0
            let t = HistoryMath.sanitizeFloat(timeMin[i] / maxTime)
            let y = HistoryMath.sanitizeFloat(hr[i] / 200.0)
            inputs.append([w, c, t])
            targets.append(y)
        }
        return (inputs, targets)
    }

    /// `modules/ml_logic.py:predict_only` — scaled HR prediction for a resampled frame.
    static func predictOnly(
        table: HistoryTable, modelURL: URL? = nil, onError: ((Error) -> Void)? = nil
    ) -> [Double]? {
        let path = (modelURL ?? HistoryPaths.modelURL).path
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        guard table.has("watts_smooth"), table.has("time_min") else { return nil }
        let watts = table.values("watts_smooth")
        let timeMin = table.values("time_min")
        let n = min(table.count, min(watts.count, timeMin.count))
        if n == 0 { return nil }
        let hasCadence = table.has("cadence_smooth")
        let cadence = table.values("cadence_smooth")
        let maxTime = HistoryMath.nanMax(timeMin)

        var inputs: [[Float]] = []
        inputs.reserveCapacity(n)
        for i in 0..<n {
            let w = HistoryMath.sanitizeFloat(watts[i] / 500.0)
            let c: Float = hasCadence
                ? HistoryMath.sanitizeFloat((i < cadence.count ? cadence[i] : Double.nan) / 120.0)
                : 0.0
            let t = HistoryMath.sanitizeFloat(timeMin[i] / maxTime)
            inputs.append([w, c, t])
        }

        var model = HistoryPhysioNet.random()
        guard loadModel(&model, filepath: path, onError: onError) else { return nil }
        // NumPy scales the float32 prediction array before pandas promotes it to Double.
        return inputs.map { Double(model.forward($0) * 200.0) }
    }

    // MARK: - Training (ml_logic.py:train_cycling_brain)

    static func trainCyclingBrain(
        table: HistoryTable,
        epochs: Int = HistoryML.mlEpochsDefault,
        callback: HistoryTrainingCallback = HistoryTrainingCallback(),
        trainingZones: [(String, Double)] = [("base", 280.0), ("thresh", 360.0)],
        modelURL: URL? = nil,
        historyURL: URL? = nil,
        learningRate: Float = HistoryML.mlLearningRateDefault
    ) throws -> HistoryTrainResult {
        let modelPath = (modelURL ?? HistoryPaths.modelURL).path
        let historyPath = historyURL ?? HistoryPaths.brainHistoryURL
        let dataset = try buildGeneralDataset(table)

        var model = HistoryPhysioNet.random()
        let wasLoaded = loadModel(&model, filepath: modelPath, onError: { callback.onError($0) })
        let optimizer = HistoryAdamOptimizer(learningRate: learningRate)

        callback.onStatus("Trenowanie modelu ogólnego (cały plik)...")
        for _ in 0..<100 {
            let grads = computeGradients(model: model, inputs: dataset.inputs, targets: dataset.targets)
            optimizer.step(model: &model, grads: grads)
        }

        let predictions = model.forwardAll(dataset.inputs).map { Double($0 * 200.0) }
        try saveModel(model, filepath: modelPath)
        callback.onProgress(0, 1)

        var results: [String: Double] = [:]
        var step = 0
        let totalSteps = trainingZones.count * epochs

        for (name, watts) in trainingZones {
            let wattsLabel = watts.rounded() == watts ? String(Int(watts)) : HistoryMath.formatFixed(watts, 1)
            callback.onStatus("Kalibracja strefy: \(wattsLabel)W...")
            if let chunk = filterAndPrepare(table: table, targetWatts: watts) {
                for i in 0..<epochs {
                    let grads = computeGradients(
                        model: model, inputs: chunk.inputs, targets: chunk.targets
                    )
                    optimizer.step(model: &model, grads: grads)
                    if i % 10 == 0 {
                        step += 10
                        callback.onProgress(step, totalSteps)
                    }
                }
                let zoneInput: [Float] = [
                    HistoryMath.sanitizeFloat(watts / 500.0),
                    HistoryMath.sanitizeFloat(80.0 / 120.0),
                    HistoryMath.sanitizeFloat(0.5),
                ]
                results[name] = Double(model.forward(zoneInput)) * 200.0
            } else {
                step += epochs
            }
        }

        callback.onComplete()

        let hrBase = results["base"]
        let hrThresh = results["thresh"]
        let history = try updateHistory(
            hrBase: hrBase, hrThresh: hrThresh, fileURL: historyPath
        )
        return HistoryTrainResult(
            predictions: predictions,
            hrBase: hrBase,
            hrThresh: hrThresh,
            wasLoaded: wasLoaded,
            history: history
        )
    }

    // MARK: - brain_evolution_history.json

    static func loadHistory(url: URL? = nil) -> [HistoryBrainEntry] {
        let file = url ?? HistoryPaths.brainHistoryURL
        guard let data = try? Data(contentsOf: file),
              let object = try? JSONSerialization.jsonObject(with: data, options: []),
              let array = object as? [Any] else {
            return []
        }
        var entries: [HistoryBrainEntry] = []
        for item in array {
            guard let dict = item as? [String: Any] else { continue }
            entries.append(HistoryBrainEntry(
                timestamp: HistoryJSON.double(dict["timestamp"]),
                date: HistoryJSON.string(dict["date"]) ?? "",
                sourceFile: HistoryJSON.string(dict["source_file"]),
                hrBase: HistoryJSON.double(dict["hr_base"]),
                hrThresh: HistoryJSON.double(dict["hr_thresh"])
            ))
        }
        return entries
    }

    @discardableResult
    static func updateHistory(
        hrBase: Double?, hrThresh: Double?, fileURL: URL? = nil, sourceFile: String? = nil
    ) throws -> [HistoryBrainEntry] {
        let file = fileURL ?? HistoryPaths.brainHistoryURL
        var raw: [Any] = []
        if FileManager.default.fileExists(atPath: file.path),
           let data = try? Data(contentsOf: file),
           let object = try? JSONSerialization.jsonObject(with: data, options: []),
           let array = object as? [Any] {
            raw = array
        }
        let baseValue: Any
        if let hrBase { baseValue = hrBase } else { baseValue = NSNull() }
        let threshValue: Any
        if let hrThresh { threshValue = hrThresh } else { threshValue = NSNull() }
        var entry: [String: Any] = [
            "timestamp": Date().timeIntervalSince1970,
            "date": HistoryDates.formatToday("yyyy-MM-dd HH:mm"),
            "hr_base": baseValue,
            "hr_thresh": threshValue,
        ]
        if let sourceFile {
            entry["source_file"] = sourceFile
        }
        raw.append(entry)
        let data = try JSONSerialization.data(withJSONObject: raw, options: [])
        let parent = file.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: parent.path) {
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        }
        try data.write(to: file, options: .atomic)
        return loadHistory(url: file)
    }

    /// Last non-null Baza/Próg values (AI Coach "Aktualna Forma" cards).
    static func lastHistoryValues(_ entries: [HistoryBrainEntry]) -> (base: Double?, thresh: Double?) {
        var base: Double?
        var thresh: Double?
        for entry in entries.reversed() {
            if base == nil, let value = entry.hrBase { base = value }
            if thresh == nil, let value = entry.hrThresh { thresh = value }
            if base != nil && thresh != nil { break }
        }
        return (base, thresh)
    }
}
