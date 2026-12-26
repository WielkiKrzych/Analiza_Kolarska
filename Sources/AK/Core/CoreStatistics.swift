import Foundation

/// Linear regression ported from `scipy.stats.linregress` for the fields used
/// by quality/protocol checks (slope, intercept, r, r²). NaN input propagates
/// to NaN results, matching SciPy's default `nan_policy="propagate"`.
enum CoreStatistics {
    struct LinearRegressionResult {
        let slope: Double
        let intercept: Double
        let rValue: Double
        let rSquared: Double
    }

    static func linearRegression(x: [Double], y: [Double]) -> LinearRegressionResult {
        let nanResult = LinearRegressionResult(
            slope: Double.nan, intercept: Double.nan, rValue: Double.nan, rSquared: Double.nan
        )
        guard x.count == y.count, x.count >= 2 else { return nanResult }
        for value in x where value.isNaN { return nanResult }
        for value in y where value.isNaN { return nanResult }
        for value in x where !value.isFinite { return nanResult }
        for value in y where !value.isFinite { return nanResult }

        let n = Double(x.count)
        let meanX = x.reduce(0, +) / n
        let meanY = y.reduce(0, +) / n
        var sxx = 0.0
        var sxy = 0.0
        var syy = 0.0
        for index in x.indices {
            let dx = x[index] - meanX
            let dy = y[index] - meanY
            sxx += dx * dx
            sxy += dx * dy
            syy += dy * dy
        }
        guard sxx > 0 else { return nanResult }
        let slope = sxy / sxx
        let intercept = meanY - slope * meanX
        if syy <= 0 {
            return LinearRegressionResult(
                slope: slope, intercept: intercept, rValue: Double.nan, rSquared: Double.nan
            )
        }
        let r = sxy / (sxx * syy).squareRoot()
        return LinearRegressionResult(
            slope: slope, intercept: intercept, rValue: r, rSquared: r * r
        )
    }
}
