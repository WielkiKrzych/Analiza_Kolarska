//! Performance math — port z Swift `AKPerfMath` (bez SwiftUI Color).
//! Regresja, TTE, np.interp, line fit, formatowanie czasu.

use crate::stats;

/// Python-style round (banker's rounding).
pub fn py_round(value: f64, digits: i32) -> f64 {
    stats::py_round(value, digits)
}

/// Format fixed-point with given digits.
pub fn format_fixed(value: f64, digits: i32) -> String {
    if value.is_nan() {
        return "nan".to_string();
    }
    if value.is_infinite() {
        return if value > 0.0 { "inf" } else { "-inf" }.to_string();
    }
    format!("{:.digits$}", value, digits = digits as usize)
}

/// Format signed fixed-point.
pub fn format_signed_fixed(value: f64, digits: i32) -> String {
    if value.is_nan() {
        return "nan".to_string();
    }
    if value.is_infinite() {
        return if value > 0.0 { "+inf" } else { "-inf" }.to_string();
    }
    format!("{}{:+.*}", if value >= 0.0 { "+" } else { "" }, digits as usize, value)
}

/// Format int with zero padding.
pub fn format_int_width(value: i32, width: i32) -> String {
    format!("{:0width$}", value, width = width as usize)
}

/// NaN-aware mean.
pub fn nan_mean(values: &[f64]) -> f64 {
    stats::nan_mean(values)
}

/// NaN-aware sum.
pub fn nan_sum(values: &[f64]) -> f64 {
    stats::nan_sum(values)
}

/// NaN-aware min.
pub fn nan_min(values: &[f64]) -> f64 {
    stats::nan_min(values)
}

/// NaN-aware max.
pub fn nan_max(values: &[f64]) -> f64 {
    stats::nan_max(values)
}

/// NaN-aware variance with ddof.
pub fn nan_variance(values: &[f64], ddof: usize) -> f64 {
    stats::nan_variance(values, ddof)
}

/// NaN-aware std with ddof.
pub fn nan_std(values: &[f64], ddof: usize) -> f64 {
    stats::nan_std(values, ddof)
}

/// Quantile interpolated linearly (0..1), ignores NaN.
pub fn quantile(values: &[f64], p: f64) -> f64 {
    stats::quantile(values, p)
}

pub fn percentile(values: &[f64], p: f64) -> f64 {
    stats::percentile(values, p)
}

pub fn median(values: &[f64]) -> f64 {
    stats::median(values)
}

/// Rolling mean (trailing).
pub fn rolling_mean(values: &[f64], window: usize, min_periods: usize) -> Vec<f64> {
    crate::series::rolling_mean(values, window, min_periods)
}

/// Centered rolling mean.
pub fn centered_rolling_mean(values: &[f64], window: usize) -> Vec<f64> {
    crate::series::centered_rolling_mean(values, window)
}

/// Interpolate linear forward limit.
pub fn interpolate_linear_forward_limit(values: &[f64], limit: usize) -> Vec<f64> {
    crate::series::linear_interpolate_forward_limited(values, limit)
}

/// Forward fill limited.
pub fn ffill_limit(values: &[f64], limit: usize) -> Vec<f64> {
    crate::series::ffill_limited(values, limit)
}

/// Backward fill limited.
pub fn bfill_limit(values: &[f64], limit: usize) -> Vec<f64> {
    crate::series::bfill_limited(values, limit)
}

/// Correlation Pearson.
pub fn correlation(x: &[f64], y: &[f64]) -> f64 {
    stats::correlation(x, y)
}

/// Regression result.
#[derive(Debug, Clone)]
pub struct RegressionResult {
    pub slope: f64,
    pub intercept: f64,
    pub r: f64,
    pub p_value: f64,
    pub std_err: f64,
    pub n: usize,
}

/// Linear regression (scipy.stats.linregress equivalent).
pub fn linear_regression(x: &[f64], y: &[f64]) -> RegressionResult {
    let r = stats::linear_regression(x, y);
    RegressionResult {
        slope: r.slope,
        intercept: r.intercept,
        r: r.r,
        p_value: r.p_value,
        std_err: r.std_err,
        n: r.n,
    }
}

/// np.interp — 1D linear interpolation.
pub fn interp(x: &[f64], xp: &[f64], fp: &[f64]) -> Vec<f64> {
    let n = xp.len();
    if n != fp.len() || n == 0 {
        return vec![f64::NAN; x.len()];
    }
    let mut out = vec![f64::NAN; x.len()];
    for (idx, &value) in x.iter().enumerate() {
        if value.is_nan() {
            continue;
        }
        if value <= xp[0] {
            out[idx] = fp[0];
            continue;
        }
        if value >= xp[n - 1] {
            out[idx] = fp[n - 1];
            continue;
        }
        let mut lo = 0usize;
        let mut hi = n - 1;
        while hi - lo > 1 {
            let mid = (lo + hi) / 2;
            if xp[mid] <= value {
                lo = mid;
            } else {
                hi = mid;
            }
        }
        let denom = xp[hi] - xp[lo];
        out[idx] = if denom == 0.0 {
            fp[hi]
        } else {
            fp[lo] + (fp[hi] - fp[lo]) * (value - xp[lo]) / denom
        };
    }
    out
}

/// Line fit degree 1 (polyfit).
pub fn line_fit(x: &[f64], y: &[f64]) -> Option<(f64, f64)> {
    let reg = stats::linear_regression(x, y);
    if reg.slope.is_nan() || reg.intercept.is_nan() {
        return None;
    }
    if x.len() == 1 {
        return Some((0.0, y[0]));
    }
    Some((reg.slope, reg.intercept))
}

/// Time to exhaustion (TTE) based on CP model: TTE = W' / (P - CP) if P > CP, else infinity.
pub fn tte(power: f64, cp: f64, w_prime: f64) -> f64 {
    if power <= cp {
        f64::INFINITY
    } else {
        w_prime / (power - cp)
    }
}

/// Parse HH:MM:SS to seconds.
pub fn parse_time_to_seconds(text: &str) -> Option<i32> {
    let parts: Vec<&str> = text.split(':').collect();
    let mut values: Vec<i32> = Vec::new();
    for part in parts {
        match part.trim().parse::<i32>() {
            Ok(v) => values.push(v),
            Err(_) => return None,
        }
    }
    match values.len() {
        3 => Some(values[0] * 3600 + values[1] * 60 + values[2]),
        2 => Some(values[0] * 60 + values[1]),
        1 => Some(values[0]),
        _ => None,
    }
}

/// Format seconds as HH:MM:SS.
pub fn format_hms(seconds: f64) -> String {
    let total = seconds.max(0.0) as i32;
    let h = total / 3600;
    let m = (total % 3600) / 60;
    let s = total % 60;
    format!("{:02}:{:02}:{:02}", h, m, s)
}

/// Format seconds as MM:SS.
pub fn format_mmss(seconds: i32) -> String {
    if seconds <= 0 {
        return "00:00".to_string();
    }
    let m = seconds / 60;
    let s = seconds % 60;
    format!("{:02}:{:02}", m, s)
}

/// Format duration short.
pub fn format_duration_short(seconds: i32) -> String {
    if seconds < 60 {
        return format!("{}s", seconds);
    }
    if seconds < 3600 {
        let mins = seconds / 60;
        let secs = seconds % 60;
        if secs > 0 {
            return format!("{}:{:02}", mins, secs);
        }
        return format!("{}min", mins);
    }
    let hours = seconds / 3600;
    let mins = (seconds % 3600) / 60;
    if mins > 0 {
        return format!("{}h{:02}", hours, mins);
    }
    format!("{}h", hours)
}

/// Format TTE short.
pub fn format_tte_short(seconds: f64) -> String {
    if seconds == f64::INFINITY {
        return "∞ (sustainable)".to_string();
    }
    if seconds < 60.0 {
        return format_fixed(seconds, 0) + "s";
    }
    if seconds < 3600.0 {
        let mins = (seconds / 60.0) as i32;
        let secs = (seconds % 60.0) as i32;
        return format!("{}:{:02}", mins, secs);
    }
    ">1h".to_string()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn tte_above_cp() {
        assert!((tte(400.0, 300.0, 15000.0) - 150.0).abs() < 1e-12);
    }

    #[test]
    fn tte_below_cp() {
        assert!(tte(200.0, 300.0, 15000.0).is_infinite());
    }

    #[test]
    fn interp_basic() {
        let x = [1.0, 2.0, 3.0];
        let xp = [0.0, 1.0, 2.0];
        let fp = [10.0, 20.0, 30.0];
        let out = interp(&x, &xp, &fp);
        assert!((out[0] - 20.0).abs() < 1e-12); // x=1 -> xp[1]=1.0 -> fp[1]=20
        assert!((out[1] - 30.0).abs() < 1e-12); // x=2 -> xp[2]=2.0 -> fp[2]=30
    }

    #[test]
    fn format_hms_test() {
        assert_eq!(super::format_hms(3661.0), "01:01:01");
    }

    #[test]
    fn format_tte_short_inf() {
        assert_eq!(format_tte_short(f64::INFINITY), "∞ (sustainable)");
    }

    #[test]
    fn parse_time_to_seconds_hms() {
        assert_eq!(parse_time_to_seconds("1:02:03"), Some(3723));
        assert_eq!(parse_time_to_seconds("05:30"), Some(330));
        assert_eq!(parse_time_to_seconds("45"), Some(45));
    }
}
