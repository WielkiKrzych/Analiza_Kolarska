//! Statystyki NaN-aware — port z Swift `AKPerfMath` i `PhysioMath`.
//! Wszystkie funkcje pomijają NaN (pandas/numpy semantics).
//! Duże tablice są przetwarzane równolegle przez rayon.

use crate::error::set_last_error;
use rayon::prelude::*;

/// Próg liczby elementów powyżej którego włączana jest równoległość.
const PAR_THRESHOLD: usize = 10_000;

/// Filtruje wartości skończone (nie NaN, nie Inf).
pub fn finite_values(values: &[f64]) -> Vec<f64> {
    if values.len() > PAR_THRESHOLD {
        values.par_iter().filter(|v| v.is_finite()).copied().collect()
    } else {
        values.iter().filter(|v| v.is_finite()).copied().collect()
    }
}

/// Liczba wartości skończonych.
pub fn finite_count(values: &[f64]) -> usize {
    values.iter().filter(|v| v.is_finite()).count()
}

/// Średnia pomijając NaN; NaN gdy brak wartości ważnych.
pub fn nan_mean(values: &[f64]) -> f64 {
    if values.is_empty() {
        return f64::NAN;
    }
    let (sum, count): (f64, usize) = if values.len() > PAR_THRESHOLD {
        values
            .par_iter()
            .filter(|v| v.is_finite())
            .map(|v| (*v, 1usize))
            .reduce(
                || (0.0, 0usize),
                |(s1, c1), (s2, c2)| (s1 + s2, c1 + c2),
            )
    } else {
        let mut s = 0.0;
        let mut c = 0usize;
        for &v in values {
            if v.is_finite() {
                s += v;
                c += 1;
            }
        }
        (s, c)
    };
    if count == 0 {
        f64::NAN
    } else {
        sum / count as f64
    }
}

/// Suma pomijając NaN.
pub fn nan_sum(values: &[f64]) -> f64 {
    values.iter().filter(|v| v.is_finite()).sum()
}

/// Min pomijając NaN; NaN gdy brak wartości ważnych.
pub fn nan_min(values: &[f64]) -> f64 {
    let finite = finite_values(values);
    finite.into_iter().fold(f64::NAN, |acc, v| {
        if acc.is_nan() || v < acc { v } else { acc }
    })
}

/// Max pomijając NaN; NaN gdy brak wartości ważnych.
pub fn nan_max(values: &[f64]) -> f64 {
    let finite = finite_values(values);
    finite.into_iter().fold(f64::NAN, |acc, v| {
        if acc.is_nan() || v > acc { v } else { acc }
    })
}

/// Wariancja pomijając NaN z ddof.
pub fn nan_variance(values: &[f64], ddof: usize) -> f64 {
    if values.len() <= ddof {
        return f64::NAN;
    }
    let n = values.len();
    let mean = if values.len() > PAR_THRESHOLD {
        let (sum, count): (f64, usize) = values
            .par_iter()
            .filter(|v| v.is_finite())
            .map(|v| (*v, 1usize))
            .reduce(
                || (0.0, 0usize),
                |(s1, c1), (s2, c2)| (s1 + s2, c1 + c2),
            );
        if count == 0 {
            return f64::NAN;
        }
        sum / count as f64
    } else {
        nan_mean(values)
    };
    if mean.is_nan() {
        return f64::NAN;
    }
    let sum_sq: f64 = if values.len() > PAR_THRESHOLD {
        values
            .par_iter()
            .filter(|v| v.is_finite())
            .map(|v| {
                let d = v - mean;
                d * d
            })
            .sum()
    } else {
        values.iter().filter(|v| v.is_finite()).map(|v| {
            let d = v - mean;
            d * d
        }).sum()
    };
    let count = values.iter().filter(|v| v.is_finite()).count();
    if count <= ddof {
        f64::NAN
    } else {
        sum_sq / (count - ddof) as f64
    }
}

/// Odchylenie standardowe pomijając NaN z ddof.
pub fn nan_std(values: &[f64], ddof: usize) -> f64 {
    let var = nan_variance(values, ddof);
    if var.is_nan() {
        f64::NAN
    } else {
        var.max(0.0).sqrt()
    }
}

/// Kvantyl interpolowany liniowo (pandas quantile / numpy percentile), pomija NaN.
pub fn quantile(values: &[f64], p: f64) -> f64 {
    let mut finite = finite_values(values);
    finite.sort_by(|a, b| a.partial_cmp(b).unwrap());
    if finite.is_empty() {
        return f64::NAN;
    }
    if finite.len() == 1 {
        return finite[0];
    }
    let clamped = p.clamp(0.0, 1.0);
    let pos = clamped * (finite.len() - 1) as f64;
    let low = pos.floor() as usize;
    let high = pos.ceil() as usize;
    if low == high {
        return finite[low];
    }
    let frac = pos - low as f64;
    finite[low] + (finite[high] - finite[low]) * frac
}

pub fn percentile(values: &[f64], p: f64) -> f64 {
    quantile(values, p / 100.0)
}

pub fn median(values: &[f64]) -> f64 {
    quantile(values, 0.5)
}

/// Python-style round (banker's rounding / toNearestOrEven).
pub fn py_round(value: f64, digits: i32) -> f64 {
    if !value.is_finite() {
        return value;
    }
    let factor = 10.0_f64.powi(digits);
    (value * factor).round_ties_even() / factor
}

/// Korelacja Pearsona (pomiń pary z NaN).
pub fn correlation(x: &[f64], y: &[f64]) -> f64 {
    let n = x.len().min(y.len());
    if n < 2 {
        return f64::NAN;
    }
    if n > PAR_THRESHOLD {
        // Równoległe obliczanie sum i średnich
        let (sum_x, sum_y, count): (f64, f64, usize) = (0..n)
            .into_par_iter()
            .filter(|&i| x[i].is_finite() && y[i].is_finite())
            .map(|i| (x[i], y[i], 1usize))
            .reduce(
                || (0.0, 0.0, 0usize),
                |(sx1, sy1, c1), (sx2, sy2, c2)| (sx1 + sx2, sy1 + sy2, c1 + c2),
            );
        if count < 2 {
            return f64::NAN;
        }
        let mean_x = sum_x / count as f64;
        let mean_y = sum_y / count as f64;
        let (sxx, syy, sxy): (f64, f64, f64) = (0..n)
            .into_par_iter()
            .filter(|&i| x[i].is_finite() && y[i].is_finite())
            .map(|i| {
                let dx = x[i] - mean_x;
                let dy = y[i] - mean_y;
                (dx * dx, dy * dy, dx * dy)
            })
            .reduce(
                || (0.0, 0.0, 0.0),
                |(a1, b1, c1), (a2, b2, c2)| (a1 + a2, b1 + b2, c1 + c2),
            );
        if sxx <= 0.0 || syy <= 0.0 {
            return f64::NAN;
        }
        return sxy / (sxx * syy).sqrt();
    }
    let mut sum_x = 0.0;
    let mut sum_y = 0.0;
    let mut count = 0usize;
    for i in 0..n {
        if x[i].is_finite() && y[i].is_finite() {
            sum_x += x[i];
            sum_y += y[i];
            count += 1;
        }
    }
    if count < 2 {
        return f64::NAN;
    }
    let mean_x = sum_x / count as f64;
    let mean_y = sum_y / count as f64;
    let mut sxx = 0.0;
    let mut syy = 0.0;
    let mut sxy = 0.0;
    for i in 0..n {
        if x[i].is_finite() && y[i].is_finite() {
            let dx = x[i] - mean_x;
            let dy = y[i] - mean_y;
            sxx += dx * dx;
            syy += dy * dy;
            sxy += dx * dy;
        }
    }
    if sxx <= 0.0 || syy <= 0.0 {
        return f64::NAN;
    }
    sxy / (sxx * syy).sqrt()
}

/// Wynik regresji liniowej (odpowiednik scipy.stats.linregress).
#[derive(Debug, Clone)]
pub struct RegressionResult {
    pub slope: f64,
    pub intercept: f64,
    pub r: f64,
    pub p_value: f64,
    pub std_err: f64,
    pub n: usize,
}

/// Regresja liniowa dla par skończonych.
pub fn linear_regression(x: &[f64], y: &[f64]) -> RegressionResult {
    let n = x.len().min(y.len());
    if n < 2 {
        return RegressionResult {
            slope: f64::NAN,
            intercept: f64::NAN,
            r: f64::NAN,
            p_value: f64::NAN,
            std_err: f64::NAN,
            n: 0,
        };
    }
    // Zbierz pary skończone
    let pairs: Vec<(f64, f64)> = if n > PAR_THRESHOLD {
        (0..n)
            .into_par_iter()
            .filter(|&i| x[i].is_finite() && y[i].is_finite())
            .map(|i| (x[i], y[i]))
            .collect()
    } else {
        let mut v = Vec::with_capacity(n);
        for i in 0..n {
            if x[i].is_finite() && y[i].is_finite() {
                v.push((x[i], y[i]));
            }
        }
        v
    };
    let m = pairs.len();
    if m < 2 {
        return RegressionResult {
            slope: f64::NAN,
            intercept: f64::NAN,
            r: f64::NAN,
            p_value: f64::NAN,
            std_err: f64::NAN,
            n: m,
        };
    }
    let (mean_x, mean_y): (f64, f64) = if m > PAR_THRESHOLD {
        let (sx, sy): (f64, f64) = pairs
            .par_iter()
            .map(|&(xv, yv)| (xv, yv))
            .reduce(
                || (0.0, 0.0),
                |(a1, b1), (a2, b2)| (a1 + a2, b1 + b2),
            );
        (sx / m as f64, sy / m as f64)
    } else {
        let mut sx = 0.0;
        let mut sy = 0.0;
        for &(xv, yv) in &pairs {
            sx += xv;
            sy += yv;
        }
        (sx / m as f64, sy / m as f64)
    };
    let (sxx, syy, sxy): (f64, f64, f64) = if m > PAR_THRESHOLD {
        pairs
            .par_iter()
            .map(|&(xv, yv)| {
                let dx = xv - mean_x;
                let dy = yv - mean_y;
                (dx * dx, dy * dy, dx * dy)
            })
            .reduce(
                || (0.0, 0.0, 0.0),
                |(a1, b1, c1), (a2, b2, c2)| (a1 + a2, b1 + b2, c1 + c2),
            )
    } else {
        let mut sxx = 0.0;
        let mut syy = 0.0;
        let mut sxy = 0.0;
        for &(xv, yv) in &pairs {
            let dx = xv - mean_x;
            let dy = yv - mean_y;
            sxx += dx * dx;
            syy += dy * dy;
            sxy += dx * dy;
        }
        (sxx, syy, sxy)
    };
    if sxx == 0.0 {
        return RegressionResult {
            slope: f64::NAN,
            intercept: f64::NAN,
            r: f64::NAN,
            p_value: f64::NAN,
            std_err: f64::NAN,
            n: m,
        };
    }
    let slope = sxy / sxx;
    let intercept = mean_y - slope * mean_x;
    if syy == 0.0 {
        // Stary kod Swift zwraca slope=0, intercept=mean_y i NaN dla r/p/stdErr.
        return RegressionResult {
            slope: 0.0,
            intercept: mean_y,
            r: f64::NAN,
            p_value: f64::NAN,
            std_err: f64::NAN,
            n: m,
        };
    }
    let r = (sxy / (sxx * syy).sqrt()).clamp(-1.0, 1.0);
    let df = (m - 2) as f64;
    let (p_value, std_err) = if df > 0.0 {
        let sse = (syy - slope * sxy).max(0.0);
        let std_err = (sse / df).sqrt() / sxx.sqrt();
        let r_clamped = r.clamp(-1.0 + 1e-15, 1.0 - 1e-15);
        let p_value = if r.abs() >= 1.0 {
            0.0
        } else {
            let t = r_clamped.abs() * (df / (1.0 - r_clamped * r_clamped)).sqrt();
            student_t_two_sided_p(t, df)
        };
        (p_value, std_err)
    } else if m == 2 {
        (0.0, 0.0)
    } else {
        (f64::NAN, f64::NAN)
    };
    RegressionResult {
        slope,
        intercept,
        r,
        p_value,
        std_err,
        n: m,
    }
}

/// Dwustronna p-value rozkładu Studenta t (regularized incomplete beta).
pub fn student_t_two_sided_p(t: f64, df: f64) -> f64 {
    if t.is_nan() || df <= 0.0 {
        return f64::NAN;
    }
    if t.is_infinite() {
        return 0.0;
    }
    let x = df / (df + t * t);
    regularized_incomplete_beta(df / 2.0, 0.5, x)
}

/// Regularized incomplete beta I_x(a, b) — publiczne dla modułu physiology.
pub fn regularized_incomplete_beta(a: f64, b: f64, x: f64) -> f64 {
    if x <= 0.0 {
        return 0.0;
    }
    if x >= 1.0 {
        return 1.0;
    }
    let log_term = lgamma(a + b) - lgamma(a) - lgamma(b) + a * x.ln() + b * (1.0 - x).ln();
    let bt = log_term.exp();
    if x < (a + 1.0) / (a + b + 2.0) {
        bt * beta_cf(a, b, x) / a
    } else {
        1.0 - bt * beta_cf(b, a, 1.0 - x) / b
    }
}

/// Ciąg ułamka łańcuchowego dla incomplete beta.
fn beta_cf(a: f64, b: f64, x: f64) -> f64 {
    let max_iter = 200;
    let eps = 3.0e-14;
    let fp_min = 1.0e-300;
    let qab = a + b;
    let qap = a + 1.0;
    let qam = a - 1.0;
    let mut c = 1.0;
    let mut d = 1.0 - qab * x / qap;
    if d.abs() < fp_min {
        d = fp_min;
    }
    d = 1.0 / d;
    let mut h = d;
    for m in 1..=max_iter {
        let m2 = 2 * m;
        let mut aa = (m as f64) * (b - m as f64) * x / ((qam + m2 as f64) * (a + m2 as f64));
        d = 1.0 + aa * d;
        if d.abs() < fp_min {
            d = fp_min;
        }
        c = 1.0 + aa / c;
        if c.abs() < fp_min {
            c = fp_min;
        }
        d = 1.0 / d;
        h *= d * c;
        aa = -(a + m as f64) * (qab + m as f64) * x / ((a + m2 as f64) * (qap + m2 as f64));
        d = 1.0 + aa * d;
        if d.abs() < fp_min {
            d = fp_min;
        }
        c = 1.0 + aa / c;
        if c.abs() < fp_min {
            c = fp_min;
        }
        d = 1.0 / d;
        let del = d * c;
        h *= del;
        if (del - 1.0).abs() < eps {
            break;
        }
    }
    h
}

fn lgamma(x: f64) -> f64 {
    unsafe { lgamma_raw(x) }
}

extern "C" {
    #[link_name = "lgamma"]
    fn lgamma_raw(x: f64) -> f64;
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn nan_mean_skips_nan() {
        let v = [1.0, f64::NAN, 3.0, f64::NAN, 5.0];
        assert!((nan_mean(&v) - 3.0).abs() < 1e-12);
    }

    #[test]
    fn nan_mean_all_nan() {
        let v = [f64::NAN, f64::NAN];
        assert!(nan_mean(&v).is_nan());
    }

    #[test]
    fn nan_std_sample() {
        let v = [1.0, 2.0, 3.0, 4.0, 5.0];
        // sample std ddof=1
        let s = nan_std(&v, 1);
        assert!((s - 1.5811388300841898).abs() < 1e-10);
    }

    #[test]
    fn quantile_linear() {
        let v = [1.0, 2.0, 3.0, 4.0, 5.0];
        assert!((quantile(&v, 0.5) - 3.0).abs() < 1e-12);
        assert!((quantile(&v, 0.25) - 2.0).abs() < 1e-12);
    }

    #[test]
    fn correlation_perfect() {
        let x = [1.0, 2.0, 3.0, 4.0, 5.0];
        let y = [2.0, 4.0, 6.0, 8.0, 10.0];
        assert!((correlation(&x, &y) - 1.0).abs() < 1e-12);
    }

    #[test]
    fn linear_regression_perfect() {
        let x = [1.0, 2.0, 3.0, 4.0, 5.0];
        let y = [2.0, 4.0, 6.0, 8.0, 10.0];
        let r = linear_regression(&x, &y);
        assert!((r.slope - 2.0).abs() < 1e-12);
        assert!((r.intercept).abs() < 1e-12);
        assert!((r.r - 1.0).abs() < 1e-12);
    }

    #[test]
    fn linear_regression_p_value_and_stderr() {
        let x = [1.0, 2.0, 3.0, 4.0, 5.0];
        let y = [2.0, 4.0, 5.0, 4.0, 5.0];
        let r = linear_regression(&x, &y);
        assert!((r.slope - 0.6).abs() < 1e-12);
        assert!((r.intercept - 2.2).abs() < 1e-12);
        assert!((r.r - 0.7745966692414835).abs() < 1e-12);
        assert!((r.p_value - 0.12402706265755445).abs() < 1e-9);
        assert!((r.std_err - 0.28284271247461895).abs() < 1e-12);
        assert_eq!(r.n, 5);
    }

    #[test]
    fn linear_regression_edge_cases_match_old_swift() {
        // m < 2 (pary skonczone): wszystko NaN, n = liczba par.
        let r = linear_regression(&[1.0, f64::NAN], &[2.0, 4.0]);
        assert!(r.slope.is_nan() && r.intercept.is_nan() && r.r.is_nan());
        assert!(r.p_value.is_nan() && r.std_err.is_nan());
        assert_eq!(r.n, 1);

        // sxx == 0: wszystko NaN.
        let r = linear_regression(&[1.0, 1.0, 1.0], &[1.0, 2.0, 3.0]);
        assert!(r.slope.is_nan() && r.intercept.is_nan() && r.r.is_nan());
        assert!(r.p_value.is_nan() && r.std_err.is_nan());
        assert_eq!(r.n, 3);

        // syy == 0: slope 0, intercept = mean_y, r/p/stdErr NaN.
        let r = linear_regression(&[1.0, 2.0, 3.0], &[5.0, 5.0, 5.0]);
        assert_eq!(r.slope, 0.0);
        assert!((r.intercept - 5.0).abs() < 1e-12);
        assert!(r.r.is_nan() && r.p_value.is_nan() && r.std_err.is_nan());
        assert_eq!(r.n, 3);

        // m == 2: slope/intercept/r wyliczone, pValue = 0, stdErr = 0.
        let r = linear_regression(&[1.0, 2.0], &[2.0, 4.0]);
        assert!((r.slope - 2.0).abs() < 1e-12);
        assert!(r.intercept.abs() < 1e-12);
        assert!((r.r - 1.0).abs() < 1e-12);
        assert_eq!(r.p_value, 0.0);
        assert_eq!(r.std_err, 0.0);
        assert_eq!(r.n, 2);

        // NaN w parze: n liczy tylko pary skonczone.
        let r = linear_regression(&[1.0, 2.0, 3.0, 4.0, f64::NAN], &[2.0, 4.0, 6.0, 8.0, 10.0]);
        assert_eq!(r.n, 4);
        assert!((r.slope - 2.0).abs() < 1e-12);
    }

    #[test]
    fn py_round_bankers() {
        assert!((py_round(2.5, 0) - 2.0).abs() < 1e-12);
        assert!((py_round(3.5, 0) - 4.0).abs() < 1e-12);
    }
}
