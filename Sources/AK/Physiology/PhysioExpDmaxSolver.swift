import Foundation
import Accelerate

/// Bounded Trust-Region Reflective least squares for the Exp-Dmax model.
///
/// This mirrors `scipy.optimize.curve_fit` with the defaults used by
/// `detect_exp_dmax` / `detect_t2_exp_dmax`:
/// - `method = "trf"` (scipy.optimize._lsq.trf.trf_bounds)
/// - `jac = "2-point"`, finite differences with bounds
/// - `loss = "linear"`, `x_scale = 1`, `tr_solver = "exact"`
/// - `ftol = xtol = gtol = 1e-8`, `max_nfev = 5000`
///
/// The model is y = a * exp(b * x) + c with bounds
/// `a <= 0`, `-1 <= b <= 0`, `c` unbounded, and initial guess
/// `[-y_range, -0.01, max(y)]` (same as the Python code).
enum PhysioExpDmaxSolver {

    private static let eps = 2.220446049250313e-16

    // MARK: - Entry point

    static func curveFitExp(_ x: [Double], _ y: [Double]) -> (a: Double, b: Double, c: Double)? {
        guard !x.isEmpty, x.count == y.count else { return nil }
        for value in x where !value.isFinite { return nil }
        for value in y where !value.isFinite { return nil }
        var yMax = -Double.infinity
        var yMin = Double.infinity
        for value in y {
            if value > yMax { yMax = value }
            if value < yMin { yMin = value }
        }
        guard yMax.isFinite, yMin.isFinite else { return nil }
        let yRange = yMax - yMin
        let p0 = [-yRange, -0.01, yMax]
        let lower = [-Double.infinity, -1.0, -Double.infinity]
        let upper = [0.0, 0.0, Double.infinity]
        guard let p = leastSquaresExp(
            xData: x, yData: y, p0: p0, lb: lower, ub: upper, maxNFev: 5000
        ) else { return nil }
        for value in p where !value.isFinite { return nil }
        return (p[0], p[1], p[2])
    }

    // MARK: - Trust-region reflective solver

    private static func residual(_ params: [Double], _ xData: [Double], _ yData: [Double]) -> [Double] {
        let a = params[0]
        let b = params[1]
        let c = params[2]
        var out = [Double](repeating: 0.0, count: xData.count)
        for i in 0..<xData.count {
            out[i] = a * exp(b * xData[i]) + c - yData[i]
        }
        return out
    }

    private static func leastSquaresExp(
        xData: [Double],
        yData: [Double],
        p0: [Double],
        lb: [Double],
        ub: [Double],
        maxNFev: Int
    ) -> [Double]? {
        let n = 3
        let m = xData.count
        let ftol = 1e-8
        let xtol = 1e-8
        let gtol = 1e-8

        var x = makeStrictlyFeasible(p0, lb, ub, rstep: 1e-10)
        var f = residual(x, xData, yData)
        for value in f where !value.isFinite { return nil }
        var nfev = 1
        var J = approxJacobian(
            xData: xData, yData: yData, params: x, f0: f, lb: lb, ub: ub
        )
        var cost = 0.5 * dot(f, f)
        var g = computeGradient(J, f)

        let scale: [Double] = [1.0, 1.0, 1.0]
        let scaleInv: [Double] = [1.0, 1.0, 1.0]
        let initialScaling = clScalingVector(x, g, lb, ub)
        var v = initialScaling.v
        var dv = initialScaling.dv
        for i in 0..<n where dv[i] != 0 { v[i] *= scaleInv[i] }
        var deltaVec = [Double](repeating: 0.0, count: n)
        for i in 0..<n { deltaVec[i] = x[i] * scaleInv[i] / pow(v[i], 0.5) }
        var delta = norm(deltaVec)
        if delta == 0.0 { delta = 1.0 }

        var alpha = 0.0
        var terminationStatus: Int? = nil
        var iteration = 0

        while true {
            let scaling = clScalingVector(x, g, lb, ub)
            v = scaling.v
            dv = scaling.dv
            var gScaled = [Double](repeating: 0.0, count: n)
            for i in 0..<n { gScaled[i] = g[i] * v[i] }
            let gNorm = infNorm(gScaled)
            if gNorm < gtol { terminationStatus = 1 }
            if terminationStatus != nil || nfev == maxNFev { break }
            for i in 0..<n where dv[i] != 0 { v[i] *= scaleInv[i] }

            var d = [Double](repeating: 0.0, count: n)
            var diagH = [Double](repeating: 0.0, count: n)
            var gH = [Double](repeating: 0.0, count: n)
            for i in 0..<n {
                d[i] = pow(v[i], 0.5) * scale[i]
                diagH[i] = g[i] * dv[i] * scale[i]
                gH[i] = d[i] * g[i]
            }

            var fAug = [Double](repeating: 0.0, count: m + n)
            for i in 0..<m { fAug[i] = f[i] }
            var jAugCols = [[Double]](
                repeating: [Double](repeating: 0.0, count: m + n), count: n
            )
            var jhCols = [[Double]](
                repeating: [Double](repeating: 0.0, count: m), count: n
            )
            for j in 0..<n {
                let dj = d[j]
                for i in 0..<m {
                    let value = J[j][i] * dj
                    jhCols[j][i] = value
                    jAugCols[j][i] = value
                }
                jAugCols[j][m + j] = pow(diagH[j], 0.5)
            }
            guard let svd = thinSVD(augmentedColumns: jAugCols, fAug: fAug) else { return nil }
            let s = svd.s
            let V = svd.V
            let uf = svd.uf
            let theta = Swift.max(0.995, 1.0 - gNorm)

            var actualReduction = -1.0
            var xNew = x
            var fNew = f
            var costNew = cost

            while actualReduction <= 0.0 && nfev < maxNFev {
                guard let tr = solveLsqTrustRegion(
                    n: n, m: m, uf: uf, s: s, V: V, delta: delta, initialAlpha: alpha
                ) else { return nil }
                alpha = tr.alpha
                let pH = tr.p
                var p = [Double](repeating: 0.0, count: n)
                for i in 0..<n { p[i] = d[i] * pH[i] }
                guard let selected = selectStep(
                    x: x, jCols: jhCols, diagH: diagH, gH: gH,
                    pIn: p, pHIn: pH, d: d, delta: delta,
                    lb: lb, ub: ub, theta: theta
                ) else { return nil }
                let step = selected.step
                let stepH = selected.stepH
                let predictedReduction = selected.predictedReduction

                var xTrial = [Double](repeating: 0.0, count: n)
                for i in 0..<n { xTrial[i] = x[i] + step[i] }
                xNew = makeStrictlyFeasible(xTrial, lb, ub, rstep: 0.0)
                fNew = residual(xNew, xData, yData)
                nfev += 1
                let stepHNorm = norm(stepH)

                var finiteTrial = true
                for value in fNew where !value.isFinite {
                    finiteTrial = false
                    break
                }
                if !finiteTrial {
                    delta = 0.25 * stepHNorm
                    continue
                }

                costNew = 0.5 * dot(fNew, fNew)
                actualReduction = cost - costNew
                let ratio: Double
                if predictedReduction > 0.0 {
                    ratio = actualReduction / predictedReduction
                } else if predictedReduction == 0.0 && actualReduction == 0.0 {
                    ratio = 1.0
                } else {
                    ratio = 0.0
                }
                var deltaNew = delta
                if ratio < 0.25 {
                    deltaNew = 0.25 * stepHNorm
                } else if ratio > 0.75 && stepHNorm > 0.95 * delta {
                    deltaNew = delta * 2.0
                }
                let stepNorm = norm(step)
                let ftolSatisfied = actualReduction < ftol * cost && ratio > 0.25
                let xtolSatisfied = stepNorm < xtol * (xtol + norm(x))
                if ftolSatisfied && xtolSatisfied {
                    terminationStatus = 4
                } else if ftolSatisfied {
                    terminationStatus = 2
                } else if xtolSatisfied {
                    terminationStatus = 3
                } else {
                    terminationStatus = nil
                }
                if terminationStatus != nil { break }
                alpha *= delta / deltaNew
                delta = deltaNew
            }

            if actualReduction > 0.0 {
                x = xNew
                f = fNew
                cost = costNew
                J = approxJacobian(
                    xData: xData, yData: yData, params: x, f0: f, lb: lb, ub: ub
                )
                g = computeGradient(J, f)
            }
            iteration += 1
            if iteration > 100_000 { return nil }
        }

        guard let status = terminationStatus, status > 0 else { return nil }
        for value in x where !value.isFinite { return nil }
        return x
    }

    // MARK: - Finite-difference Jacobian (scipy.optimize._numdiff.approx_derivative)

    private static func approxJacobian(
        xData: [Double],
        yData: [Double],
        params: [Double],
        f0: [Double],
        lb: [Double],
        ub: [Double]
    ) -> [[Double]] {
        let n = params.count
        let m = xData.count
        let relStep = pow(eps, 0.5)
        var h = [Double](repeating: 0.0, count: n)
        for j in 0..<n {
            let signX0 = params[j] >= 0.0 ? 1.0 : -1.0
            h[j] = relStep * signX0 * Swift.max(1.0, abs(params[j]))
        }
        var hAdjusted = h
        for j in 0..<n {
            let lowerDist = params[j] - lb[j]
            let upperDist = ub[j] - params[j]
            let ht = h[j]
            let shifted = params[j] + ht
            let violated = shifted < lb[j] || shifted > ub[j]
            let fitting = abs(ht) <= Swift.max(lowerDist, upperDist)
            if violated && fitting {
                hAdjusted[j] *= -1.0
            } else if !fitting {
                hAdjusted[j] = upperDist >= lowerDist ? upperDist : -lowerDist
            }
        }
        var columns = [[Double]](
            repeating: [Double](repeating: 0.0, count: m), count: n
        )
        for j in 0..<n {
            var shiftedParams = params
            shiftedParams[j] = params[j] + hAdjusted[j]
            let f1 = residual(shiftedParams, xData, yData)
            let dx = (params[j] + hAdjusted[j]) - params[j]
            for i in 0..<m {
                columns[j][i] = (f1[i] - f0[i]) / dx
            }
        }
        return columns
    }

    // MARK: - SVD (thin, LAPACK dgesdd; matches scipy.linalg.svd)

    private static func thinSVD(
        augmentedColumns: [[Double]],
        fAug: [Double]
    ) -> (s: [Double], V: [[Double]], uf: [Double])? {
        let n = augmentedColumns.count
        guard n > 0 else { return nil }
        let M = augmentedColumns[0].count
        guard M >= n else { return nil }
        for column in augmentedColumns where column.count != M { return nil }
        guard M <= Int(Int32.max), n <= Int(Int32.max) else { return nil }

        var jobz: [CChar] = [0x53, 0]  // "S"
        var mInt = Int32(M)
        var nInt = Int32(n)
        var lda = mInt
        var ldu = mInt
        var ldvt = nInt

        // Column-major copy of A (M x n), the layout LAPACK expects.
        var a = [Double](repeating: 0.0, count: M * n)
        for j in 0..<n {
            let column = augmentedColumns[j]
            let offset = j * M
            for i in 0..<M { a[offset + i] = column[i] }
        }
        var s = [Double](repeating: 0.0, count: n)
        var u = [Double](repeating: 0.0, count: M * n)
        var vt = [Double](repeating: 0.0, count: n * n)
        var iwork = [Int32](repeating: 0, count: 8 * n)
        var info: Int32 = 0

        var workQuery = [Double](repeating: 0.0, count: 1)
        var lwork: Int32 = -1
        _ = dgesdd_(
            &jobz, &mInt, &nInt, &a, &lda, &s, &u, &ldu, &vt, &ldvt,
            &workQuery, &lwork, &iwork, &info
        )
        guard info == 0, workQuery[0].isFinite, workQuery[0] >= 1.0,
              workQuery[0] <= Double(Int32.max) else { return nil }
        let workCount = Int(workQuery[0].rounded(.up))
        var work = [Double](repeating: 0.0, count: workCount)
        lwork = Int32(workCount)
        info = 0
        _ = dgesdd_(
            &jobz, &mInt, &nInt, &a, &lda, &s, &u, &ldu, &vt, &ldvt,
            &work, &lwork, &iwork, &info
        )
        guard info == 0 else { return nil }
        for value in s where !value.isFinite { return nil }

        // scipy: V = VT.T
        var V = [[Double]](repeating: [Double](repeating: 0.0, count: n), count: n)
        for i in 0..<n {
            let row = i * n
            for j in 0..<n { V[i][j] = vt[row + j] }
        }

        // scipy: uf = U.T.dot(f_augmented). U from LAPACK is column-major
        // (M x n), so U.T is row-major (n x M) with lda = M.
        var uf = [Double](repeating: 0.0, count: n)
        u.withUnsafeBufferPointer { uBuf in
            fAug.withUnsafeBufferPointer { fBuf in
                uf.withUnsafeMutableBufferPointer { ufBuf in
                    guard let uBase = uBuf.baseAddress,
                          let fBase = fBuf.baseAddress,
                          let ufBase = ufBuf.baseAddress else { return }
                    cblas_dgemv(
                        CblasRowMajor, CblasNoTrans, nInt, mInt,
                        1.0, uBase, mInt, fBase, 1, 0.0, ufBase, 1
                    )
                }
            }
        }
        return (s, V, uf)
    }

    // MARK: - Gradient (scipy.optimize._lsq.common.compute_grad)

    private static func computeGradient(_ jCols: [[Double]], _ f: [Double]) -> [Double] {
        let n = jCols.count
        let m = jCols.first?.count ?? 0
        var g = [Double](repeating: 0.0, count: n)
        guard n > 0, m > 0 else { return g }
        // scipy: J comes from approx_derivative as J_transposed.T (F-order),
        // so J.T is C-order row-major (n x m) with rows equal to J's columns.
        var jt = [Double](repeating: 0.0, count: n * m)
        for j in 0..<n {
            let column = jCols[j]
            let offset = j * m
            for i in 0..<m { jt[offset + i] = column[i] }
        }
        jt.withUnsafeBufferPointer { jBuf in
            f.withUnsafeBufferPointer { fBuf in
                g.withUnsafeMutableBufferPointer { gBuf in
                    guard let jBase = jBuf.baseAddress,
                          let fBase = fBuf.baseAddress,
                          let gBase = gBuf.baseAddress else { return }
                    cblas_dgemv(
                        CblasRowMajor, CblasNoTrans, Int32(n), Int32(m),
                        1.0, jBase, Int32(m), fBase, 1, 0.0, gBase, 1
                    )
                }
            }
        }
        return g
    }

    // MARK: - Trust-region subproblem (scipy.optimize._lsq.common.solve_lsq_trust_region)

    private static func solveLsqTrustRegion(
        n: Int,
        m: Int,
        uf: [Double],
        s: [Double],
        V: [[Double]],
        delta: Double,
        initialAlpha: Double?
    ) -> (p: [Double], alpha: Double)? {
        var suf = [Double](repeating: 0.0, count: n)
        for j in 0..<n { suf[j] = s[j] * uf[j] }

        let fullRank: Bool
        if m >= n && !s.isEmpty {
            let threshold = eps * Double(m) * s[0]
            fullRank = s[n - 1] > threshold
        } else {
            fullRank = false
        }

        if fullRank {
            var p = [Double](repeating: 0.0, count: n)
            for i in 0..<n {
                var sum = 0.0
                for j in 0..<n {
                    sum += V[i][j] * (uf[j] / s[j])
                }
                p[i] = -sum
            }
            if norm(p) <= delta { return (p, 0.0) }
        }

        var alphaUpper = norm(suf) / delta
        var alphaLower: Double
        if fullRank {
            let ph = phiAndDerivative(alpha: 0.0, suf: suf, s: s, delta: delta)
            alphaLower = -ph.phi / ph.phiPrime
        } else {
            alphaLower = 0.0
        }

        var alpha: Double
        let useFormula: Bool
        if let ia = initialAlpha {
            useFormula = (!fullRank && ia == 0.0)
        } else {
            useFormula = true
        }
        if useFormula {
            alpha = Swift.max(0.001 * alphaUpper, pow(alphaLower * alphaUpper, 0.5))
        } else {
            alpha = initialAlpha ?? 0.0
        }

        for _ in 0..<10 {
            if alpha < alphaLower || alpha > alphaUpper {
                alpha = Swift.max(0.001 * alphaUpper, pow(alphaLower * alphaUpper, 0.5))
            }
            let ph = phiAndDerivative(alpha: alpha, suf: suf, s: s, delta: delta)
            if ph.phi < 0.0 { alphaUpper = alpha }
            let ratio = ph.phi / ph.phiPrime
            alphaLower = Swift.max(alphaLower, alpha - ratio)
            alpha -= (ph.phi + delta) * ratio / delta
            if abs(ph.phi) < 0.01 * delta { break }
        }

        var p = [Double](repeating: 0.0, count: n)
        for i in 0..<n {
            var sum = 0.0
            for j in 0..<n {
                let denom = s[j] * s[j] + alpha
                sum += V[i][j] * (suf[j] / denom)
            }
            p[i] = -sum
        }
        let pNorm = norm(p)
        guard pNorm > 0.0, pNorm.isFinite else { return nil }
        let factor = delta / pNorm
        for i in 0..<n { p[i] *= factor }
        for value in p where !value.isFinite { return nil }
        return (p, alpha)
    }

    private static func phiAndDerivative(
        alpha: Double,
        suf: [Double],
        s: [Double],
        delta: Double
    ) -> (phi: Double, phiPrime: Double) {
        let count = s.count
        var ratios = [Double](repeating: 0.0, count: count)
        for j in 0..<count {
            let denom = s[j] * s[j] + alpha
            ratios[j] = suf[j] / denom
        }
        let pNorm = norm(ratios)
        let phi = pNorm - delta
        var sum = 0.0
        for j in 0..<count {
            let denom = s[j] * s[j] + alpha
            sum += (suf[j] * suf[j]) / (denom * denom * denom)
        }
        let phiPrime = -sum / pNorm
        return (phi, phiPrime)
    }

    // MARK: - Step selection (scipy.optimize._lsq.trf.select_step)

    private static func selectStep(
        x: [Double],
        jCols: [[Double]],
        diagH: [Double],
        gH: [Double],
        pIn: [Double],
        pHIn: [Double],
        d: [Double],
        delta: Double,
        lb: [Double],
        ub: [Double],
        theta: Double
    ) -> (step: [Double], stepH: [Double], predictedReduction: Double)? {
        let n = x.count
        var p = pIn
        var pH = pHIn

        var withinBounds = true
        for i in 0..<n {
            let value = x[i] + p[i]
            if !(value >= lb[i] && value <= ub[i]) {
                withinBounds = false
                break
            }
        }
        if withinBounds {
            let pValue = evaluateQuadratic(jCols, gH, pH, diag: diagH)
            return (p, pH, -pValue)
        }

        let strideInfo = stepSizeToBound(x, p, lb, ub)
        let pStride = strideInfo.step
        let hits = strideInfo.hits
        var rH = pH
        for i in 0..<n where hits[i] != 0 { rH[i] *= -1.0 }
        var r = [Double](repeating: 0.0, count: n)
        for i in 0..<n { r[i] = d[i] * rH[i] }
        for i in 0..<n {
            p[i] *= pStride
            pH[i] *= pStride
        }
        var xOnBound = [Double](repeating: 0.0, count: n)
        for i in 0..<n { xOnBound[i] = x[i] + p[i] }

        guard let tr = intersectTrustRegion(pH, rH, delta) else { return nil }
        let toTR = tr.second
        let toBound = stepSizeToBound(xOnBound, r, lb, ub).step
        var rStride = Swift.min(toBound, toTR)
        var rValue = Double.infinity
        var rStrideL = 0.0
        var rStrideU = -1.0
        if rStride > 0.0 {
            rStrideL = (1.0 - theta) * pStride / rStride
            if rStride == toBound {
                rStrideU = theta * toBound
            } else {
                rStrideU = toTR
            }
        }
        if rStrideL <= rStrideU {
            let q = buildQuadratic1D(jCols, gH, rH, diag: diagH, s0: pH)
            let minimized = minimizeQuadratic1D(
                a: q.a, b: q.b, lb: rStrideL, ub: rStrideU, c: q.c
            )
            rStride = minimized.t
            rValue = minimized.y
            for i in 0..<n { rH[i] *= rStride }
            for i in 0..<n { rH[i] += pH[i] }
            for i in 0..<n { r[i] = rH[i] * d[i] }
        } else {
            rValue = Double.infinity
        }

        for i in 0..<n {
            p[i] *= theta
            pH[i] *= theta
        }
        let pValue = evaluateQuadratic(jCols, gH, pH, diag: diagH)

        var agH = [Double](repeating: 0.0, count: n)
        var ag = [Double](repeating: 0.0, count: n)
        for i in 0..<n { agH[i] = -gH[i] }
        for i in 0..<n { ag[i] = d[i] * agH[i] }
        let agNorm = norm(agH)
        let toTRAg = agNorm == 0.0 ? Double.infinity : delta / agNorm
        let toBoundAg = stepSizeToBound(x, ag, lb, ub).step
        let agStrideUpper = toBoundAg < toTRAg ? theta * toBoundAg : toTRAg
        let qAg = buildQuadratic1D(jCols, gH, agH, diag: diagH, s0: nil)
        let minimizedAg = minimizeQuadratic1D(
            a: qAg.a, b: qAg.b, lb: 0.0, ub: agStrideUpper
        )
        let agStride = minimizedAg.t
        let agValue = minimizedAg.y
        for i in 0..<n {
            agH[i] *= agStride
            ag[i] *= agStride
        }

        if pValue < rValue && pValue < agValue {
            return (p, pH, -pValue)
        }
        if rValue < pValue && rValue < agValue {
            return (r, rH, -rValue)
        }
        return (ag, agH, -agValue)
    }

    private static func stepSizeToBound(
        _ x: [Double],
        _ s: [Double],
        _ lb: [Double],
        _ ub: [Double]
    ) -> (step: Double, hits: [Int]) {
        let n = x.count
        var steps = [Double](repeating: Double.infinity, count: n)
        for i in 0..<n where s[i] != 0.0 {
            let lower = (lb[i] - x[i]) / s[i]
            let upper = (ub[i] - x[i]) / s[i]
            steps[i] = Swift.max(lower, upper)
        }
        var minStep = steps[0]
        for i in 1..<n where steps[i] < minStep { minStep = steps[i] }
        var hits = [Int](repeating: 0, count: n)
        for i in 0..<n where steps[i] == minStep {
            hits[i] = s[i] > 0.0 ? 1 : (s[i] < 0.0 ? -1 : 0)
        }
        return (minStep, hits)
    }

    private static func intersectTrustRegion(
        _ x: [Double],
        _ s: [Double],
        _ delta: Double
    ) -> (first: Double, second: Double)? {
        let a = dot(s, s)
        if a == 0.0 { return nil }
        let b = dot(x, s)
        let c = dot(x, x) - delta * delta
        if c > 0.0 { return nil }
        let d = sqrt(b * b - a * c)
        let q = -(b + copysignValue(d, b))
        let t1 = q / a
        let t2 = c / q
        if t1 < t2 { return (t1, t2) }
        return (t2, t1)
    }

    // MARK: - Quadratic helpers

    private static func buildQuadratic1D(
        _ jCols: [[Double]],
        _ g: [Double],
        _ s: [Double],
        diag: [Double]?,
        s0: [Double]?
    ) -> (a: Double, b: Double, c: Double) {
        let v = matVec(jCols, s)
        var a = dot(v, v)
        if let dg = diag {
            var cross = 0.0
            for i in 0..<s.count { cross += (s[i] * dg[i]) * s[i] }
            a += cross
        }
        a *= 0.5
        var b = dot(g, s)
        var c = 0.0
        if let start = s0 {
            let u = matVec(jCols, start)
            b += dot(u, v)
            c = 0.5 * dot(u, u) + dot(g, start)
            if let dg = diag {
                var cross = 0.0
                for i in 0..<s.count { cross += (start[i] * dg[i]) * s[i] }
                b += cross
                var quad = 0.0
                for i in 0..<s.count { quad += (start[i] * dg[i]) * start[i] }
                c += 0.5 * quad
            }
        }
        return (a, b, c)
    }

    private static func minimizeQuadratic1D(
        a: Double,
        b: Double,
        lb: Double,
        ub: Double,
        c: Double = 0.0
    ) -> (t: Double, y: Double) {
        var candidates = [lb, ub]
        if a != 0.0 {
            let extremum = -0.5 * b / a
            if lb < extremum && extremum < ub { candidates.append(extremum) }
        }
        var bestT = candidates[0]
        var bestY = candidates[0] * (a * candidates[0] + b) + c
        if candidates.count > 1 {
            for index in 1..<candidates.count {
                let t = candidates[index]
                let y = t * (a * t + b) + c
                if y < bestY {
                    bestY = y
                    bestT = t
                }
            }
        }
        return (bestT, bestY)
    }

    private static func evaluateQuadratic(
        _ jCols: [[Double]],
        _ g: [Double],
        _ s: [Double],
        diag: [Double]?
    ) -> Double {
        let js = matVec(jCols, s)
        var q = dot(js, js)
        if let dg = diag {
            var cross = 0.0
            for i in 0..<s.count { cross += (s[i] * dg[i]) * s[i] }
            q += cross
        }
        return 0.5 * q + dot(s, g)
    }

    private static func matVec(_ jCols: [[Double]], _ s: [Double]) -> [Double] {
        let n = jCols.count
        let m = jCols.first?.count ?? 0
        var out = [Double](repeating: 0.0, count: m)
        for j in 0..<n {
            let sj = s[j]
            let col = jCols[j]
            for i in 0..<m { out[i] += col[i] * sj }
        }
        return out
    }

    // MARK: - Bounds / scaling helpers

    private static func clScalingVector(
        _ x: [Double],
        _ g: [Double],
        _ lb: [Double],
        _ ub: [Double]
    ) -> (v: [Double], dv: [Double]) {
        let n = x.count
        var v = [Double](repeating: 1.0, count: n)
        var dv = [Double](repeating: 0.0, count: n)
        for i in 0..<n {
            if g[i] < 0.0 && ub[i].isFinite {
                v[i] = ub[i] - x[i]
                dv[i] = -1.0
            }
            if g[i] > 0.0 && lb[i].isFinite {
                v[i] = x[i] - lb[i]
                dv[i] = 1.0
            }
        }
        return (v, dv)
    }

    private static func findActiveConstraints(
        _ x: [Double],
        _ lb: [Double],
        _ ub: [Double],
        rtol: Double
    ) -> [Int] {
        let n = x.count
        var active = [Int](repeating: 0, count: n)
        if rtol == 0.0 {
            for i in 0..<n {
                if x[i] <= lb[i] { active[i] = -1 }
                if x[i] >= ub[i] { active[i] = 1 }
            }
            return active
        }
        for i in 0..<n {
            let lowerDist = x[i] - lb[i]
            let upperDist = ub[i] - x[i]
            let lowerThreshold = rtol * Swift.max(1.0, abs(lb[i]))
            let upperThreshold = rtol * Swift.max(1.0, abs(ub[i]))
            let lowerActive = lb[i].isFinite && lowerDist <= Swift.min(upperDist, lowerThreshold)
            let upperActive = ub[i].isFinite && upperDist <= Swift.min(lowerDist, upperThreshold)
            if lowerActive { active[i] = -1 }
            if upperActive { active[i] = 1 }
        }
        return active
    }

    private static func makeStrictlyFeasible(
        _ xIn: [Double],
        _ lb: [Double],
        _ ub: [Double],
        rstep: Double
    ) -> [Double] {
        let n = xIn.count
        var xNew = xIn
        let active = findActiveConstraints(xIn, lb, ub, rtol: rstep)
        for i in 0..<n {
            if active[i] == -1 {
                if rstep == 0.0 {
                    xNew[i] = nextafter(lb[i], ub[i])
                } else {
                    xNew[i] = lb[i] + rstep * Swift.max(1.0, abs(lb[i]))
                }
            } else if active[i] == 1 {
                if rstep == 0.0 {
                    xNew[i] = nextafter(ub[i], lb[i])
                } else {
                    xNew[i] = ub[i] - rstep * Swift.max(1.0, abs(ub[i]))
                }
            }
            if xNew[i] < lb[i] || xNew[i] > ub[i] {
                xNew[i] = 0.5 * (lb[i] + ub[i])
            }
        }
        return xNew
    }

    private static func nextafter(_ a: Double, _ b: Double) -> Double {
        if a < b { return a.nextUp }
        if a > b { return a.nextDown }
        return b
    }

    private static func copysignValue(_ magnitude: Double, _ signSource: Double) -> Double {
        return signSource.sign == .minus ? -abs(magnitude) : abs(magnitude)
    }

    // MARK: - Small linear algebra

    private static func dot(_ a: [Double], _ b: [Double]) -> Double {
        let count = Swift.min(a.count, b.count)
        if count == 0 { return 0.0 }
        return a.withUnsafeBufferPointer { aBuf in
            b.withUnsafeBufferPointer { bBuf in
                guard let aBase = aBuf.baseAddress,
                      let bBase = bBuf.baseAddress else { return 0.0 }
                return cblas_ddot(Int32(count), aBase, 1, bBase, 1)
            }
        }
    }

    private static func norm(_ values: [Double]) -> Double {
        return sqrt(dot(values, values))
    }

    private static func infNorm(_ values: [Double]) -> Double {
        var best = 0.0
        for value in values {
            let magnitude = abs(value)
            if magnitude > best { best = magnitude }
        }
        return best
    }
}
