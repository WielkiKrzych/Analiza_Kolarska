//! Physiology math — port z Swift `PhysioMath`.
//! Filtry (Butterworth/filtfilt), Savitzky-Golay, curve fitting,
//! wykrywanie pików, gradienty, statystyki, rozkład Studenta t.

use crate::stats;

/// Clamp value to [lo, hi].
pub fn clamp(x: f64, lo: f64, hi: f64) -> f64 {
    x.clamp(lo, hi)
}

/// Suma elementów.
pub fn sum(a: &[f64]) -> f64 {
    a.iter().sum()
}

/// Wartości skończone.
pub fn finite_values(a: &[f64]) -> Vec<f64> {
    stats::finite_values(a)
}

/// Liczba wartości skończonych.
pub fn count_finite(a: &[f64]) -> usize {
    stats::finite_count(a)
}

/// Średnia pomijając NaN.
pub fn mean(a: &[f64]) -> f64 {
    stats::nan_mean(a)
}

/// Średnia lub 0 jeśli NaN.
pub fn mean_or_zero(a: &[f64]) -> f64 {
    let m = mean(a);
    if m.is_nan() { 0.0 } else { m }
}

/// np.mean — NaN propaguje.
pub fn np_mean(a: &[f64]) -> f64 {
    if a.is_empty() {
        return f64::NAN;
    }
    a.iter().sum::<f64>() / a.len() as f64
}

/// np.std ddof=0.
pub fn np_std(a: &[f64]) -> f64 {
    if a.is_empty() {
        return f64::NAN;
    }
    let m = np_mean(a);
    let mut s = 0.0;
    for &v in a {
        let d = v - m;
        s += d * d;
    }
    (s / a.len() as f64).sqrt()
}

/// np.var ddof=0.
pub fn np_var(a: &[f64]) -> f64 {
    if a.is_empty() {
        return f64::NAN;
    }
    let m = np_mean(a);
    let mut s = 0.0;
    for &v in a {
        let d = v - m;
        s += d * d;
    }
    s / a.len() as f64
}

/// Wariancja (alias np_var).
pub fn variance(a: &[f64]) -> f64 {
    np_var(a)
}

/// sample std ddof=1, pomija NaN.
pub fn sample_std(a: &[f64]) -> f64 {
    let vals: Vec<f64> = a.iter().filter(|v| !v.is_nan()).copied().collect();
    if vals.len() < 2 {
        return f64::NAN;
    }
    let m = np_mean(&vals);
    let mut s = 0.0;
    for &v in &vals {
        let d = v - m;
        s += d * d;
    }
    (s / (vals.len() - 1) as f64).sqrt()
}

/// Min pomijając NaN.
pub fn min_value(a: &[f64]) -> f64 {
    stats::nan_min(a)
}

/// Max pomijając NaN.
pub fn max_value(a: &[f64]) -> f64 {
    stats::nan_max(a)
}

pub fn min_ignoring_nan(a: &[f64]) -> f64 {
    min_value(a)
}

pub fn max_ignoring_nan(a: &[f64]) -> f64 {
    max_value(a)
}

/// Indeks maksimum.
pub fn arg_max(a: &[f64]) -> usize {
    if a.is_empty() {
        return 0;
    }
    let mut best = 0usize;
    for i in 1..a.len() {
        if a[i] > a[best] {
            best = i;
        }
    }
    best
}

/// Indeks minimum.
pub fn arg_min(a: &[f64]) -> usize {
    if a.is_empty() {
        return 0;
    }
    let mut best = 0usize;
    for i in 1..a.len() {
        if a[i] < a[best] {
            best = i;
        }
    }
    best
}

/// Median.
pub fn median(values: &[f64]) -> f64 {
    stats::median(values)
}

/// Kvantyl interpolowany liniowo.
pub fn quantile(values: &[f64], q: f64) -> f64 {
    stats::quantile(values, q)
}

pub fn percentile(values: &[f64], p: f64) -> f64 {
    stats::percentile(values, p)
}

/// Python-style round.
pub fn py_round(x: f64, digits: i32) -> f64 {
    stats::py_round(x, digits)
}

/// Kumulacyjna suma.
pub fn cumsum(a: &[f64]) -> Vec<f64> {
    let mut out = vec![0.0; a.len()];
    let mut run = 0.0;
    for (i, &v) in a.iter().enumerate() {
        run += v;
        out[i] = run;
    }
    out
}

/// Różnice kolejnych elementów.
pub fn diff(a: &[f64]) -> Vec<f64> {
    if a.len() < 2 {
        return Vec::new();
    }
    let mut out = vec![0.0; a.len() - 1];
    for i in 1..a.len() {
        out[i - 1] = a[i] - a[i - 1];
    }
    out
}

/// numpy.gradient(y, x) edge_order=1.
pub fn gradient(y: &[f64], x: &[f64]) -> Vec<f64> {
    let n = y.len();
    if n == 0 {
        return Vec::new();
    }
    if n == 1 {
        return vec![0.0];
    }
    if n == 2 {
        let d = if x.len() == 2 { x[1] - x[0] } else { 1.0 };
        let g = if d == 0.0 { 0.0 } else { (y[1] - y[0]) / d };
        return vec![g, g];
    }
    let x0: Vec<f64> = if x.len() == n {
        x.to_vec()
    } else {
        (0..n).map(|i| i as f64).collect()
    };
    let mut out = vec![0.0; n];
    out[0] = if (x0[1] - x0[0]) == 0.0 {
        0.0
    } else {
        (y[1] - y[0]) / (x0[1] - x0[0])
    };
    for i in 1..(n - 1) {
        let dx = x0[i + 1] - x0[i - 1];
        out[i] = if dx == 0.0 { 0.0 } else { (y[i + 1] - y[i - 1]) / dx };
    }
    out[n - 1] = if (x0[n - 1] - x0[n - 2]) == 0.0 {
        0.0
    } else {
        (y[n - 1] - y[n - 2]) / (x0[n - 1] - x0[n - 2])
    };
    out
}

/// numpy.gradient(y) unit spacing.
pub fn gradient_unit(y: &[f64]) -> Vec<f64> {
    let n = y.len();
    if n == 0 {
        return Vec::new();
    }
    if n == 1 {
        return vec![0.0];
    }
    if n == 2 {
        let g = y[1] - y[0];
        return vec![g, g];
    }
    let mut out = vec![0.0; n];
    out[0] = y[1] - y[0];
    for i in 1..(n - 1) {
        out[i] = (y[i + 1] - y[i - 1]) / 2.0;
    }
    out[n - 1] = y[n - 1] - y[n - 2];
    out
}

/// Numba fastGradient: edge values copied from neighbour.
pub fn fast_gradient(smo2: &[f64], power: &[f64]) -> Vec<f64> {
    let n = smo2.len();
    if n == 0 {
        return Vec::new();
    }
    let mut grad = vec![0.0; n];
    if n == 1 {
        return grad;
    }
    for i in 1..(n - 1) {
        let dp = power[i + 1] - power[i - 1];
        if dp != 0.0 {
            grad[i] = (smo2[i + 1] - smo2[i - 1]) / dp;
        }
    }
    grad[0] = grad[1];
    grad[n - 1] = grad[n - 2];
    grad
}

/// Numba fastCurvature based on fastGradient.
pub fn fast_curvature(smo2: &[f64], power: &[f64]) -> Vec<f64> {
    let n = smo2.len();
    if n == 0 {
        return Vec::new();
    }
    let grad = fast_gradient(smo2, power);
    let mut curv = vec![0.0; n];
    if n == 1 {
        return curv;
    }
    for i in 1..(n - 1) {
        let dp = power[i + 1] - power[i - 1];
        if dp != 0.0 {
            curv[i] = (grad[i + 1] - grad[i - 1]) / dp;
        }
    }
    curv[0] = curv[1];
    curv[n - 1] = curv[n - 2];
    curv
}

/// Rolling mean (pandas semantics).
pub fn rolling_mean(a: &[f64], window: usize, min_periods: Option<usize>, center: bool) -> Vec<f64> {
    let n = a.len();
    if n == 0 || window == 0 {
        return Vec::new();
    }
    let mp = min_periods.unwrap_or(window);
    let offset = if center { window / 2 } else { 0 };
    let mut out = vec![f64::NAN; n];
    for i in 0..n {
        let start = if center {
            i as isize - offset as isize
        } else {
            i as isize - window as isize + 1
        };
        let end = start + window as isize - 1;
        let lo = start.max(0) as usize;
        let hi = end.min(n as isize - 1) as usize;
        if lo > hi {
            continue;
        }
        let mut s = 0.0;
        let mut count = 0usize;
        for j in lo..=hi {
            if !a[j].is_nan() {
                s += a[j];
                count += 1;
            }
        }
        if count >= mp && count > 0 {
            out[i] = s / count as f64;
        }
    }
    out
}

/// Rolling median.
pub fn rolling_median(a: &[f64], window: usize, min_periods: Option<usize>, center: bool) -> Vec<f64> {
    let n = a.len();
    if n == 0 || window == 0 {
        return Vec::new();
    }
    let mp = min_periods.unwrap_or(window);
    let offset = if center { window / 2 } else { 0 };
    let mut out = vec![f64::NAN; n];
    for i in 0..n {
        let start = if center {
            i as isize - offset as isize
        } else {
            i as isize - window as isize + 1
        };
        let end = start + window as isize - 1;
        let lo = start.max(0) as usize;
        let hi = end.min(n as isize - 1) as usize;
        if lo > hi {
            continue;
        }
        let mut vals: Vec<f64> = a[lo..=hi].iter().filter(|v| !v.is_nan()).copied().collect();
        if vals.len() >= mp && !vals.is_empty() {
            vals.sort_by(|a, b| a.partial_cmp(b).unwrap());
            let m = vals.len();
            out[i] = if m % 2 == 1 {
                vals[m / 2]
            } else {
                (vals[m / 2 - 1] + vals[m / 2]) / 2.0
            };
        }
    }
    out
}

/// Rolling sample std.
pub fn rolling_std_sample(a: &[f64], window: usize, min_periods: usize) -> Vec<f64> {
    let n = a.len();
    if n == 0 {
        return Vec::new();
    }
    let mut out = vec![f64::NAN; n];
    for i in 0..n {
        let lo = i.saturating_sub(window - 1);
        let mut vals: Vec<f64> = a[lo..=i].iter().filter(|v| !v.is_nan()).copied().collect();
        if vals.len() >= min_periods && vals.len() >= 2 {
            let m = np_mean(&vals);
            let mut s = 0.0;
            for &v in &vals {
                let d = v - m;
                s += d * d;
            }
            out[i] = (s / (vals.len() - 1) as f64).sqrt();
        }
    }
    out
}

/// Fill NaN from b.
pub fn fill_nan(a: &[f64], b: &[f64]) -> Vec<f64> {
    let mut out = a.to_vec();
    let len = a.len().min(b.len());
    for i in 0..len {
        if out[i].is_nan() {
            out[i] = b[i];
        }
    }
    out
}

/// Backward fill.
pub fn bfill(a: &[f64]) -> Vec<f64> {
    let mut out = a.to_vec();
    let mut next_valid = f64::NAN;
    for i in (0..a.len()).rev() {
        if !out[i].is_nan() {
            next_valid = out[i];
        } else if !next_valid.is_nan() {
            out[i] = next_valid;
        }
    }
    out
}

/// Forward fill.
pub fn ffill(a: &[f64]) -> Vec<f64> {
    let mut out = a.to_vec();
    let mut last_valid = f64::NAN;
    for i in 0..a.len() {
        if !out[i].is_nan() {
            last_valid = out[i];
        } else if !last_valid.is_nan() {
            out[i] = last_valid;
        }
    }
    out
}

/// bfill then ffill.
pub fn bfill_ffill(a: &[f64]) -> Vec<f64> {
    ffill(&bfill(a))
}

/// Linear regression result.
#[derive(Debug, Clone)]
pub struct PhysioLinRegress {
    pub slope: f64,
    pub intercept: f64,
    pub r: f64,
    pub p: f64,
    pub stderr: f64,
}

/// Linregress (throws on identical X).
pub fn linregress(x_in: &[f64], y_in: &[f64]) -> Result<PhysioLinRegress, PhysioError> {
    let n0 = x_in.len().min(y_in.len());
    let mut x: Vec<f64> = Vec::new();
    let mut y: Vec<f64> = Vec::new();
    for i in 0..n0 {
        if x_in[i].is_finite() && y_in[i].is_finite() {
            x.push(x_in[i]);
            y.push(y_in[i]);
        }
    }
    let n = x.len();
    if n < 2 {
        return Ok(PhysioLinRegress {
            slope: 0.0, intercept: 0.0, r: 0.0, p: 0.0, stderr: 0.0,
        });
    }
    let mx = np_mean(&x);
    let my = np_mean(&y);
    let mut sxx = 0.0;
    let mut syy = 0.0;
    let mut sxy = 0.0;
    let mut all_same_x = true;
    for i in 0..n {
        let dx = x[i] - mx;
        let dy = y[i] - my;
        sxx += dx * dx;
        syy += dy * dy;
        sxy += dx * dy;
        if x[i] != x[0] {
            all_same_x = false;
        }
    }
    if all_same_x {
        return Err(PhysioError::IdenticalX);
    }
    let slope = sxy / sxx;
    let intercept = my - slope * mx;
    let r = if syy == 0.0 || sxx == 0.0 {
        f64::NAN
    } else {
        (sxy / (sxx * syy).sqrt()).clamp(-1.0, 1.0)
    };
    let df = (n - 2) as f64;
    let mut stderr = 0.0;
    if n > 2 && syy > 0.0 {
        let r2 = if r.is_nan() { 0.0 } else { r * r };
        let one_minus = (1.0 - r2).max(0.0);
        stderr = (one_minus * (syy / sxx) / df).sqrt();
    }
    let mut p = 0.0;
    if n > 2 && stderr > 0.0 && slope != 0.0 {
        let t = slope / stderr;
        p = two_sided_t_pvalue(t.abs(), df);
    } else if n == 2 {
        p = 0.0;
    } else if n > 2 && stderr == 0.0 && slope != 0.0 {
        p = 0.0;
    } else if n > 2 {
        p = 1.0;
    }
    Ok(PhysioLinRegress {
        slope, intercept, r, p, stderr,
    })
}

/// Pearson correlation.
pub fn pearson(x_in: &[f64], y_in: &[f64]) -> f64 {
    stats::correlation(x_in, y_in)
}

/// Polyfit degree 1 -> [slope, intercept].
pub fn polyfit1(x: &[f64], y: &[f64]) -> [f64; 2] {
    let n = x.len().min(y.len());
    if n < 2 {
        return [0.0, 0.0];
    }
    match stats::linear_regression(x, y) {
        r if r.slope.is_nan() || r.intercept.is_nan() => [0.0, 0.0],
        r => [r.slope, r.intercept],
    }
}

// MARK: - Savitzky-Golay

/// Solve linear system Ax = b via Gaussian elimination with partial pivoting.
fn solve_linear_system(a_in: &mut Vec<Vec<f64>>, b_in: &mut Vec<f64>) -> Option<Vec<f64>> {
    let n = b_in.len();
    let mut a = a_in.clone();
    let mut b = b_in.clone();
    for col in 0..n {
        let mut pivot = col;
        let mut max_val = a[col][col].abs();
        for row in (col + 1)..n {
            if a[row][col].abs() > max_val {
                max_val = a[row][col].abs();
                pivot = row;
            }
        }
        if max_val < 1e-14 {
            return None;
        }
        if pivot != col {
            a.swap(pivot, col);
            b.swap(pivot, col);
        }
        let div = a[col][col];
        for j in col..n {
            a[col][j] /= div;
        }
        b[col] /= div;
        for row in 0..n {
            if row != col {
                let factor = a[row][col];
                if factor != 0.0 {
                    for j in col..n {
                        a[row][j] -= factor * a[col][j];
                    }
                    b[row] -= factor * b[col];
                }
            }
        }
    }
    Some(b)
}

/// Savitzky-Golay coefficients.
pub fn savgol_coeffs(window_length: usize, polyorder: usize) -> Vec<f64> {
    let half = window_length / 2;
    let m = polyorder + 1;
    let mut ata = vec![vec![0.0; m]; m];
    for i in -(half as isize)..=(half as isize) {
        let mut powers = vec![1.0; 2 * polyorder + 1];
        for p in 1..=(2 * polyorder) {
            powers[p] = powers[p - 1] * i as f64;
        }
        for r in 0..m {
            for c in 0..m {
                ata[r][c] += powers[r + c];
            }
        }
    }
    let mut e0 = vec![0.0; m];
    e0[0] = 1.0;
    let mut ata_mut = ata;
    let coeff = match solve_linear_system(&mut ata_mut, &mut e0) {
        Some(c) => c,
        None => return vec![0.0; window_length],
    };
    let mut out = vec![0.0; window_length];
    for (idx, i) in (-(half as isize)..=(half as isize)).enumerate() {
        let mut val = 0.0;
        let mut p = 1.0;
        for k in 0..m {
            val += coeff[k] * p;
            p *= i as f64;
        }
        out[idx] = val;
    }
    Some(out).unwrap_or_else(|| vec![0.0; window_length])
}

fn poly_eval(coeffs: &[f64], x: f64) -> f64 {
    let mut val = 0.0;
    for &c in coeffs.iter().rev() {
        val = val * x + c;
    }
    val
}

fn polyfit(x: &[f64], y: &[f64], degree: usize) -> Option<Vec<f64>> {
    let m = degree + 1;
    let mut ata = vec![vec![0.0; m]; m];
    let mut aty = vec![0.0; m];
    for i in 0..x.len() {
        let mut powers = vec![1.0; 2 * degree + 1];
        for p in 1..=(2 * degree) {
            powers[p] = powers[p - 1] * x[i];
        }
        for r in 0..m {
            aty[r] += powers[r] * y[i];
            for c in 0..m {
                ata[r][c] += powers[r + c];
            }
        }
    }
    let mut ata_mut = ata;
    solve_linear_system(&mut ata_mut, &mut aty)
}

/// scipy.signal.savgol_filter mode='interp'.
pub fn savgol_filter(y: &[f64], window_length: usize, polyorder: usize) -> Vec<f64> {
    let n = y.len();
    let mut w = window_length;
    if w % 2 == 0 {
        w += 1;
    }
    if w > n {
        w = if n % 2 == 1 { n } else { n - 1 };
    }
    if w < 3 || polyorder >= w {
        return y.to_vec();
    }
    if w > n {
        return y.to_vec();
    }
    let half = w / 2;
    let coeffs = savgol_coeffs(w, polyorder);
    let mut out = y.to_vec();
    for i in half..(n - half) {
        let mut val = 0.0;
        for k in 0..w {
            val += coeffs[k] * y[i - half + k];
        }
        out[i] = val;
    }
    if half > 0 {
        let first_x: Vec<f64> = (0..w).map(|i| i as f64).collect();
        let first_y: Vec<f64> = y[0..w].to_vec();
        if let Some(c) = polyfit(&first_x, &first_y, polyorder) {
            for i in 0..half {
                out[i] = poly_eval(&c, i as f64);
            }
        }
        let last_x: Vec<f64> = (0..w).map(|i| i as f64).collect();
        let last_y: Vec<f64> = y[(n - w)..n].to_vec();
        if let Some(c) = polyfit(&last_x, &last_y, polyorder) {
            for i in (n - half)..n {
                out[i] = poly_eval(&c, (i - (n - w)) as f64);
            }
        }
    }
    out
}

/// uniform_filter1d reflect mode, origin 0.
pub fn uniform_filter_1d(input: &[f64], size: usize) -> Vec<f64> {
    let n = input.len();
    if n == 0 || size <= 1 {
        return input.to_vec();
    }
    let half = size / 2;
    let mut out = vec![0.0; n];
    for i in 0..n {
        let mut s = 0.0;
        for k in (i as isize - half as isize)..(i as isize - half as isize + size as isize) {
            s += reflected(input, k);
        }
        out[i] = s / size as f64;
    }
    out
}

fn reflected(input: &[f64], idx: isize) -> f64 {
    let n = input.len();
    if n == 1 {
        return input[0];
    }
    let mut i = idx;
    let period = 2 * (n - 1) as isize;
    while i < 0 || i >= n as isize {
        if i < 0 {
            i = -i;
        }
        if i >= n as isize {
            i = 2 * (n - 1) as isize - i;
        }
    }
    input[i as usize]
}

// MARK: - find_peaks (scipy.signal.find_peaks subset)

pub fn find_peaks(x: &[f64], distance: usize, prominence: Option<f64>) -> Vec<usize> {
    let n = x.len();
    if n < 3 {
        return Vec::new();
    }
    let mut raw: Vec<usize> = Vec::new();
    let mut i = 1usize;
    while i < n - 1 {
        if x[i] > x[i - 1] {
            let mut j = i;
            while j + 1 < n && x[j + 1] == x[i] {
                j += 1;
            }
            if j < n - 1 && x[j] > x[j + 1] {
                raw.push((i + j) / 2);
            }
            i = j + 1;
        } else {
            i += 1;
        }
    }
    let mut kept: Vec<usize> = Vec::new();
    for &p in &raw {
        let mut left_min = x[p];
        let mut k = p;
        while k > 0 {
            k -= 1;
            left_min = left_min.min(x[k]);
            if x[k] > x[p] {
                break;
            }
        }
        let mut right_min = x[p];
        let mut k = p + 1;
        while k < n {
            right_min = right_min.min(x[k]);
            if x[k] > x[p] {
                break;
            }
            k += 1;
        }
        let prom = x[p] - left_min.max(right_min);
        let keep = match prominence {
            Some(req) => prom >= req,
            None => true,
        };
        if keep {
            kept.push(p);
        }
    }
    if distance > 1 && kept.len() > 1 {
        let mut order: Vec<usize> = kept.clone();
        order.sort_by(|&a, &b| x[b].partial_cmp(&x[a]).unwrap());
        let mut selected: Vec<usize> = Vec::new();
        for &p in &order {
            let ok = selected.iter().all(|&s| (s as isize - p as isize).abs() >= distance as isize);
            if ok {
                selected.push(p);
            }
        }
        selected.sort();
        kept = selected;
    }
    kept
}

// MARK: - Curve fitting (bounded Levenberg-Marquardt)

pub fn fit_least_squares(
    x: &[f64],
    y: &[f64],
    initial: &[f64],
    lower: &[f64],
    upper: &[f64],
    max_iter: usize,
    model: &dyn Fn(&[f64], f64) -> f64,
) -> Option<Vec<f64>> {
    let n = x.len();
    let m = initial.len();
    if n < m || m == 0 || y.len() != n {
        return None;
    }
    let mut p: Vec<f64> = Vec::with_capacity(m);
    for j in 0..m {
        let hi = lower[j].max(upper[j]);
        p.push(initial[j].clamp(lower[j], hi));
    }
    let residual = |params: &[f64]| -> Vec<f64> {
        (0..n).map(|i| y[i] - model(params, x[i])).collect()
    };
    let mut r = residual(&p);
    let mut cost: f64 = r.iter().map(|v| v * v).sum();
    if !cost.is_finite() {
        return None;
    }
    let mut lambda = 1e-3;
    for _ in 0..max_iter {
        let mut jac = vec![vec![0.0; m]; n];
        for j in 0..m {
            let hi = lower[j].max(upper[j]);
            let mut h = (1e-7_f64).max(p[j].abs() * 1e-7);
            let mut p_plus = p.clone();
            let mut p_minus = p.clone();
            let mut pp = p[j] + h;
            let mut pm = p[j] - h;
            if pp > hi {
                pp = hi;
                pm = lower[j].max(hi - 2.0 * h);
            }
            if pm < lower[j] {
                pm = lower[j];
                pp = hi.min(lower[j] + 2.0 * h);
            }
            p_plus[j] = pp;
            p_minus[j] = pm;
            let denom = pp - pm;
            let f_plus: Vec<f64> = (0..n).map(|i| model(&p_plus, x[i])).collect();
            let f_minus: Vec<f64> = (0..n).map(|i| model(&p_minus, x[i])).collect();
            for i in 0..n {
                jac[i][j] = if denom == 0.0 { 0.0 } else { (f_plus[i] - f_minus[i]) / denom };
            }
        }
        let mut jtj = vec![vec![0.0; m]; m];
        let mut jtr = vec![0.0; m];
        for i in 0..n {
            for a in 0..m {
                jtr[a] += jac[i][a] * r[i];
                for b in 0..m {
                    jtj[a][b] += jac[i][a] * jac[i][b];
                }
            }
        }
        let mut a_mat = jtj.clone();
        for j in 0..m {
            a_mat[j][j] += lambda * jtj[j][j].max(1e-12);
        }
        // r = y - f, więc krok Gaussa-Newtona to (JᵀJ)δ = +Jᵀr.
        let mut a_mat_mut = a_mat;
        let mut rhs_mut = jtr;
        match solve_linear_system(&mut a_mat_mut, &mut rhs_mut) {
            Some(delta) => {
                let mut candidate = vec![0.0; m];
                for j in 0..m {
                    let hi = lower[j].max(upper[j]);
                    candidate[j] = (p[j] + delta[j]).clamp(lower[j], hi);
                }
                let rc = residual(&candidate);
                let new_cost: f64 = rc.iter().map(|v| v * v).sum();
                if new_cost.is_finite() && new_cost < cost {
                    let improvement = cost - new_cost;
                    p = candidate;
                    r = rc;
                    cost = new_cost;
                    lambda = (lambda * 0.3).max(1e-12);
                    if improvement <= 1e-12 * cost.max(1.0) {
                        break;
                    }
                } else {
                    lambda *= 10.0;
                    if lambda > 1e12 {
                        break;
                    }
                }
            }
            None => {
                lambda *= 10.0;
                if lambda > 1e12 {
                    break;
                }
            }
        }
    }
    if !cost.is_finite() {
        return None;
    }
    Some(p)
}

/// Exponential model y = a * exp(b * x) + c.
pub fn exp_model(x: f64, a: f64, b: f64, c: f64) -> f64 {
    a * (b * x).exp() + c
}

/// curve_fit for y = a * exp(b * x) + c.
pub fn curve_fit_exp(x: &[f64], y: &[f64]) -> Option<(f64, f64, f64)> {
    let y_max = max_value(y);
    let y_min = min_value(y);
    let y_range = y_max - y_min;
    let a_init = -y_range;
    let b_init = -0.01;
    let c_init = y_max;
    let p = fit_least_squares(
        x, y,
        &[a_init, b_init, c_init],
        &[f64::NEG_INFINITY, -1.0, f64::NEG_INFINITY],
        &[0.0, 0.0, f64::INFINITY],
        400,
        &|params, xv| exp_model(xv, params[0], params[1], params[2]),
    )?;
    if p.iter().any(|v| !v.is_finite()) {
        return None;
    }
    Some((p[0], p[1], p[2]))
}

/// Mono-exponential: y = a * (1 - exp(-(t - td) / tau)), 0 for t <= td.
pub fn mono_exponential(t: f64, a: f64, tau: f64, td: f64) -> f64 {
    if t <= td || tau == 0.0 {
        0.0
    } else {
        a * (1.0 - (-(t - td) / tau).exp())
    }
}

/// curve_fit for mono-exponential.
pub fn curve_fit_mono_exponential(t: &[f64], y_delta: &[f64], amplitude_guess: f64) -> Option<(f64, f64, f64)> {
    let p = fit_least_squares(
        t, y_delta,
        &[amplitude_guess, 30.0, 5.0],
        &[-100.0, 1.0, 0.0],
        &[100.0, 120.0, 30.0],
        400,
        &|params, tv| mono_exponential(tv, params[0], params[1], params[2]),
    )?;
    if p.iter().any(|v| !v.is_finite()) {
        return None;
    }
    Some((p[0], p[1], p[2]))
}

// MARK: - Butterworth n=2 lowpass + filtfilt

pub fn butter2_lowpass(wn: f64) -> (Vec<f64>, Vec<f64>) {
    let k = (std::f64::consts::PI * wn / 2.0).tan();
    let k2 = k * k;
    let norm = 1.0 + 2.0f64.sqrt() * k + k2;
    let b0 = k2 / norm;
    let b1 = 2.0 * b0;
    let b2 = b0;
    let a1 = 2.0 * (k2 - 1.0) / norm;
    let a2 = (1.0 - 2.0f64.sqrt() * k + k2) / norm;
    (vec![b0, b1, b2], vec![1.0, a1, a2])
}

fn lfilter_with_zi(b: &[f64], a: &[f64], x: &[f64], zi: &[f64]) -> (Vec<f64>, Vec<f64>) {
    let n = x.len();
    let order = b.len().max(a.len()) - 1;
    let mut state = vec![0.0; order.max(1)];
    for i in 0..zi.len().min(state.len()) {
        state[i] = zi[i];
    }
    let mut y = vec![0.0; n];
    let a0 = a.first().copied().unwrap_or(1.0);
    for i in 0..n {
        let xi = x[i];
        let y0 = (b.first().copied().unwrap_or(0.0) * xi)
            + if state.len() > 0 { state[0] } else { 0.0 };
        y[i] = y0 / a0;
        let mut new_state = vec![0.0; state.len()];
        for k in 0..state.len() {
            let mut val = if k + 1 < state.len() { state[k + 1] } else { 0.0 };
            if k + 1 < b.len() {
                val += b[k + 1] * xi;
            }
            if k + 1 < a.len() {
                val -= a[k + 1] * y0;
            }
            new_state[k] = val;
        }
        state = new_state;
    }
    (y, state)
}

/// filtfilt — zero-phase filtering.
pub fn filtfilt(b: &[f64], a: &[f64], x: &[f64], padlen: usize) -> Vec<f64> {
    let n = x.len();
    if n < 3 {
        return x.to_vec();
    }
    let pad = padlen.min(n - 1);
    let mut ext = vec![0.0; n + 2 * pad];
    for i in 0..pad {
        ext[pad - 1 - i] = 2.0 * x[0] - x[i + 1];
    }
    for i in 0..n {
        ext[pad + i] = x[i];
    }
    for i in 0..pad {
        ext[pad + n + i] = 2.0 * x[n - 1] - x[n - 2 - i];
    }
    let a0 = a.first().copied().unwrap_or(1.0);
    let bb: Vec<f64> = b.iter().map(|v| v / a0).collect();
    let aa: Vec<f64> = a.iter().map(|v| v / a0).collect();
    let order = bb.len().max(aa.len()) - 1;
    let mut zi = vec![0.0; order];
    if order >= 1 {
        let b1 = if bb.len() > 1 { bb[1] } else { 0.0 };
        let b2 = if bb.len() > 2 { bb[2] } else { 0.0 };
        let a1 = if aa.len() > 1 { aa[1] } else { 0.0 };
        let a2 = if aa.len() > 2 { aa[2] } else { 0.0 };
        if order == 1 {
            zi[0] = b1 - a1 * bb[0];
        } else {
            zi[0] = b1 + b2 - a1 - a2;
            zi[1] = b2 - a2;
        }
    }
    let init_zi: Vec<f64> = zi.iter().map(|v| v * ext[0]).collect();
    let fwd = lfilter_with_zi(&bb, &aa, &ext, &init_zi).0;
    let rev: Vec<f64> = fwd.iter().rev().copied().collect();
    let zi_rev: Vec<f64> = zi.iter().map(|v| v * rev[0]).collect();
    let bwd = lfilter_with_zi(&bb, &aa, &rev, &zi_rev).0;
    let mut res: Vec<f64> = bwd.iter().rev().copied().collect();
    if pad == 0 {
        return res;
    }
    res[pad..(pad + n)].to_vec()
}

// MARK: - Student t distribution

pub fn regularized_incomplete_beta(x_in: f64, a: f64, b: f64) -> f64 {
    stats::regularized_incomplete_beta(a, b, x_in)
}

pub fn two_sided_t_pvalue(t: f64, df: f64) -> f64 {
    stats::student_t_two_sided_p(t, df)
}

pub fn t_cdf(t: f64, df: f64) -> f64 {
    if df <= 0.0 {
        return f64::NAN;
    }
    let x = df / (df + t * t);
    let ib = regularized_incomplete_beta(x, df / 2.0, 0.5);
    if t >= 0.0 {
        1.0 - 0.5 * ib
    } else {
        0.5 * ib
    }
}

pub fn t_quantile(p: f64, df: f64) -> f64 {
    if df <= 0.0 {
        return f64::NAN;
    }
    if p <= 0.0 {
        return f64::NEG_INFINITY;
    }
    if p >= 1.0 {
        return f64::INFINITY;
    }
    if p == 0.5 {
        return 0.0;
    }
    let positive = p > 0.5;
    let target = if positive { p } else { 1.0 - p };
    let mut lo = 0.0;
    let mut hi = 1.0;
    while t_cdf(hi, df) < target && hi < 1e6 {
        hi *= 2.0;
    }
    for _ in 0..100 {
        let mid = (lo + hi) / 2.0;
        if t_cdf(mid, df) < target {
            lo = mid;
        } else {
            hi = mid;
        }
    }
    let val = (lo + hi) / 2.0;
    if positive { val } else { -val }
}

/// Time string HH:MM:SS.
pub fn time_string(seconds: f64) -> String {
    let total = seconds as i32;
    let h = total / 3600;
    let m = (total % 3600) / 60;
    let s = total % 60;
    format!("{:02}:{:02}:{:02}", h, m, s)
}

/// Format time short.
pub fn format_time_short(seconds: f64) -> String {
    let h = (seconds / 3600.0) as i32;
    let m = ((seconds % 3600.0) / 60.0) as i32;
    let s = (seconds % 60.0) as i32;
    if h > 0 {
        format!("{:02}:{:02}:{:02}", h, m, s)
    } else {
        format!("{:02}:{:02}", m, s)
    }
}

#[derive(Debug, Clone, PartialEq)]
pub enum PhysioError {
    IdenticalX,
    InvalidInput(String),
    FitFailed,
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn butter2_lowpass_shape() {
        let (b, a) = butter2_lowpass(0.1);
        assert_eq!(b.len(), 3);
        assert_eq!(a.len(), 3);
        assert!(a[0] == 1.0);
    }

    #[test]
    fn filtfilt_basic() {
        let x = vec![1.0, 2.0, 3.0, 4.0, 5.0, 4.0, 3.0, 2.0, 1.0];
        let (b, a) = butter2_lowpass(0.2);
        let y = filtfilt(&b, &a, &x, 3);
        assert_eq!(y.len(), x.len());
    }

    #[test]
    fn savgol_filter_basic() {
        let y = vec![1.0, 2.0, 3.0, 4.0, 5.0, 4.0, 3.0, 2.0, 1.0];
        let out = savgol_filter(&y, 5, 2);
        assert_eq!(out.len(), y.len());
    }

    #[test]
    fn find_peaks_basic() {
        let x = vec![1.0, 3.0, 2.0, 5.0, 4.0, 3.0, 6.0, 2.0];
        let peaks = find_peaks(&x, 1, None);
        assert!(peaks.contains(&1));
        assert!(peaks.contains(&3));
        assert!(peaks.contains(&6));
    }

    #[test]
    fn linregress_perfect() {
        let x = vec![1.0, 2.0, 3.0, 4.0, 5.0];
        let y = vec![2.0, 4.0, 6.0, 8.0, 10.0];
        let r = linregress(&x, &y).unwrap();
        assert!((r.slope - 2.0).abs() < 1e-10);
        assert!((r.r - 1.0).abs() < 1e-10);
    }

    #[test]
    fn linregress_identical_x() {
        let x = vec![1.0, 1.0, 1.0];
        let y = vec![1.0, 2.0, 3.0];
        assert!(matches!(linregress(&x, &y), Err(PhysioError::IdenticalX)));
    }

    #[test]
    fn curve_fit_exp_basic() {
        let x: Vec<f64> = (0..10).map(|i| i as f64).collect();
        // y = -2 * exp(-0.1 * x) + 5  -> a=-2 (ujemny, w boundach), b=-0.1, c=5
        let y: Vec<f64> = x.iter().map(|v| -2.0 * (-0.1 * v).exp() + 5.0).collect();
        let result = curve_fit_exp(&x, &y);
        assert!(result.is_some());
        let (a, b, c) = result.unwrap();
        assert!((a - (-2.0)).abs() < 1e-6, "a={a}");
        assert!((b - (-0.1)).abs() < 1e-6, "b={b}");
        assert!((c - 5.0).abs() < 1e-6, "c={c}");
    }

    #[test]
    fn curve_fit_length_mismatch_returns_none() {
        let long = [0.0, 1.0, 2.0, 3.0, 4.0];
        let short = [1.0, 2.0, 3.0];
        assert!(curve_fit_exp(&long, &short).is_none());
        assert!(curve_fit_exp(&short, &long).is_none());
        assert!(curve_fit_mono_exponential(&long, &short, 1.0).is_none());
    }

    #[test]
    fn uniform_filter_1d_basic() {
        let input = vec![1.0, 2.0, 3.0, 4.0, 5.0];
        let out = uniform_filter_1d(&input, 3);
        assert_eq!(out.len(), 5);
    }

    #[test]
    fn np_mean_propagates_nan() {
        let v = [1.0, 2.0, f64::NAN, 4.0];
        assert!(np_mean(&v).is_nan());
    }

    #[test]
    fn np_mean_basic() {
        let v = [1.0, 2.0, 3.0, 4.0, 5.0];
        assert!((np_mean(&v) - 3.0).abs() < 1e-12);
    }

    #[test]
    fn clamp_basic() {
        assert_eq!(clamp(5.0, 0.0, 10.0), 5.0);
        assert_eq!(clamp(-1.0, 0.0, 10.0), 0.0);
        assert_eq!(clamp(15.0, 0.0, 10.0), 10.0);
        assert!(clamp(f64::NAN, 0.0, 10.0).is_nan());
    }

    #[test]
    fn sum_basic() {
        let v = [1.0, 2.0, 3.0, 4.0, 5.0];
        assert!((sum(&v) - 15.0).abs() < 1e-12);
    }

    #[test]
    fn arg_max_basic() {
        let v = [1.0, 5.0, 3.0, 9.0, 2.0];
        assert_eq!(arg_max(&v), 3);
    }

    #[test]
    fn arg_min_basic() {
        let v = [5.0, 1.0, 3.0, 9.0, 2.0];
        assert_eq!(arg_min(&v), 1);
    }

    #[test]
    fn cumsum_basic() {
        let v = [1.0, 2.0, 3.0, 4.0];
        let out = cumsum(&v);
        assert_eq!(out, vec![1.0, 3.0, 6.0, 10.0]);
    }

    #[test]
    fn diff_basic() {
        let v = [1.0, 4.0, 9.0, 16.0];
        let out = diff(&v);
        assert_eq!(out, vec![3.0, 5.0, 7.0]);
    }

    #[test]
    fn diff_empty() {
        let v = [1.0];
        assert!(diff(&v).is_empty());
    }

    #[test]
    fn rolling_median_basic() {
        let v = [1.0, 2.0, 3.0, 4.0, 5.0];
        let out = rolling_median(&v, 3, Some(1), false);
        // trailing window: [1]->1, [1,2]->1.5, [1,2,3]->2, [2,3,4]->3, [3,4,5]->4
        assert!((out[0] - 1.0).abs() < 1e-12);
        assert!((out[1] - 1.5).abs() < 1e-12);
        assert!((out[2] - 2.0).abs() < 1e-12);
        assert!((out[3] - 3.0).abs() < 1e-12);
        assert!((out[4] - 4.0).abs() < 1e-12);
    }

    #[test]
    fn rolling_std_sample_basic() {
        let v = [1.0, 2.0, 3.0, 4.0, 5.0];
        let out = rolling_std_sample(&v, 3, 1);
        // window trailing, ddof=1
        // i=0: [1] -> NaN (only 1 value, need 2)
        assert!(out[0].is_nan());
        // i=1: [1,2] -> std=0.707
        assert!((out[1] - 0.70710678118).abs() < 1e-6);
    }

    #[test]
    fn pearson_perfect() {
        let x = [1.0, 2.0, 3.0, 4.0, 5.0];
        let y = [2.0, 4.0, 6.0, 8.0, 10.0];
        assert!((pearson(&x, &y) - 1.0).abs() < 1e-12);
    }

    #[test]
    fn polyfit1_perfect() {
        let x = [1.0, 2.0, 3.0, 4.0, 5.0];
        let y = [2.0, 4.0, 6.0, 8.0, 10.0];
        let [slope, intercept] = polyfit1(&x, &y);
        assert!((slope - 2.0).abs() < 1e-10);
        assert!(intercept.abs() < 1e-10);
    }

    #[test]
    fn two_sided_t_pvalue_basic() {
        let p = two_sided_t_pvalue(0.0, 10.0);
        assert!((p - 1.0).abs() < 1e-12);
    }

    #[test]
    fn t_cdf_basic() {
        let cdf0 = t_cdf(0.0, 10.0);
        assert!((cdf0 - 0.5).abs() < 1e-12);
    }

    #[test]
    fn t_quantile_basic() {
        let q = t_quantile(0.5, 10.0);
        assert!(q.abs() < 1e-12);
    }
}
