//! Operacje na seriach numerycznych — port z Swift `CoreNumericSeries`.
//! Rolling means, interpolacje, ffill/bfill.
//! Duże tablice są przetwarzane równolegle przez rayon.

use rayon::prelude::*;

/// Próg liczby elementów powyżej którego włączana jest równoległość.
const PAR_THRESHOLD: usize = 10_000;

/// Średnia arytmetyczna pomijając NaN.
pub fn mean(values: &[f64]) -> f64 {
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

/// Rolling mean (trailing window, pomija NaN) — jak pandas rolling(window).mean().
pub fn rolling_mean(values: &[f64], window: usize, min_periods: usize) -> Vec<f64> {
    if values.is_empty() {
        return Vec::new();
    }
    if window == 0 {
        return vec![f64::NAN; values.len()];
    }
    let n = values.len();
    if n > PAR_THRESHOLD {
        // Równoległa wersja: każdy indeks obliczany niezależnie
        (0..n)
            .into_par_iter()
            .map(|i| {
                let start = i.saturating_sub(window - 1);
                let mut sum = 0.0;
                let mut count = 0usize;
                for j in start..=i {
                    let v = values[j];
                    if v.is_finite() {
                        sum += v;
                        count += 1;
                    }
                }
                if count >= min_periods && count > 0 {
                    sum / count as f64
                } else {
                    f64::NAN
                }
            })
            .collect()
    } else {
        let mut result = vec![f64::NAN; n];
        let mut sum = 0.0;
        let mut finite_count = 0;
        let mut queue: Vec<f64> = Vec::with_capacity(window.min(n));
        for (i, &value) in values.iter().enumerate() {
            if value.is_finite() {
                sum += value;
                finite_count += 1;
            }
            queue.push(value);
            if queue.len() > window {
                let removed = queue.remove(0);
                if removed.is_finite() {
                    sum -= removed;
                    finite_count -= 1;
                }
            }
            if finite_count >= min_periods && finite_count > 0 {
                if sum.is_finite() {
                    result[i] = sum / finite_count as f64;
                } else {
                    result[i] = stable_mean(queue.iter().copied());
                }
            }
        }
        result
    }
}

/// Centered rolling mean honoring min_periods (pandas FixedWindowIndexer semantics).
/// Window for index i is [i-window+1+offset ... i+offset], offset=(window-1)/2,
/// clipped to array bounds. Skips NaN; NaN when finite count < min_periods or 0.
/// No ffill/bfill.
pub fn centered_rolling_mean_min_periods(
    values: &[f64],
    window: usize,
    min_periods: usize,
) -> Vec<f64> {
    let n = values.len();
    if n == 0 {
        return Vec::new();
    }
    if window == 0 {
        return vec![f64::NAN; n];
    }
    let offset = ((window - 1) / 2) as isize;
    let compute = |i: usize| -> f64 {
        let start_i = i as isize - window as isize + 1 + offset;
        let end_i = (i as isize + offset).min(n as isize - 1);
        let start = start_i.max(0);
        if start > end_i {
            return f64::NAN;
        }
        let mut sum = 0.0;
        let mut count = 0usize;
        for j in start..=end_i {
            let v = values[j as usize];
            if v.is_finite() {
                sum += v;
                count += 1;
            }
        }
        if count >= min_periods && count > 0 {
            sum / count as f64
        } else {
            f64::NAN
        }
    };
    if n > PAR_THRESHOLD {
        (0..n).into_par_iter().map(compute).collect()
    } else {
        (0..n).map(compute).collect()
    }
}

/// Centered rolling mean — jak pandas rolling(window, center=True).mean().bfill().ffill().
pub fn centered_rolling_mean(values: &[f64], window: usize) -> Vec<f64> {
    if values.is_empty() {
        return Vec::new();
    }
    let count = values.len();
    let mut result = vec![f64::NAN; count];
    if window == 0 {
        return result;
    }
    let left = window / 2;
    let right = window - 1 - left;
    for i in 0..count {
        let start = i as isize - left as isize;
        let end = i as isize + right as isize;
        if start < 0 || end >= count as isize {
            continue;
        }
        let mut sum = 0.0;
        let mut valid = 0;
        let mut has_nan = false;
        for j in start..=end {
            let v = values[j as usize];
            if !v.is_finite() {
                has_nan = true;
                break;
            }
            sum += v;
            valid += 1;
        }
        if !has_nan && valid == window {
            if sum.is_finite() {
                result[i] = sum / window as f64;
            } else {
                result[i] = stable_mean(values[start as usize..=end as usize].iter().copied());
            }
        }
    }
    ffill_all(&bfill_all(&result))
}

/// Linear interpolate forward limited — jak pandas interpolate(limit, limit_direction='forward').
pub fn linear_interpolate_forward_limited(values: &[f64], limit: usize) -> Vec<f64> {
    if values.is_empty() {
        return Vec::new();
    }
    let mut result = vec![f64::NAN; values.len()];
    let valid_indices: Vec<usize> = values
        .iter()
        .enumerate()
        .filter(|(_, v)| v.is_finite())
        .map(|(i, _)| i)
        .collect();
    if valid_indices.is_empty() {
        return result;
    }
    // leading NaNs stay NaN
    for pair_index in 0..(valid_indices.len().saturating_sub(1)) {
        let left = valid_indices[pair_index];
        let right = valid_indices[pair_index + 1];
        result[left] = values[left];
        let gap = right - left - 1;
        if gap == 0 {
            continue;
        }
        let fill_count = gap.min(limit);
        if fill_count > 0 {
            let y_left = values[left];
            let y_right = values[right];
            let span = (right - left) as f64;
            for step in 1..=fill_count {
                result[left + step] = interpolate(y_left, y_right, step as f64 / span);
            }
        }
    }
    if let Some(&last) = valid_indices.last() {
        result[last] = values[last];
        let trailing = values.len() - last - 1;
        if trailing > 0 {
            let fill_count = trailing.min(limit);
            for step in 1..=fill_count {
                result[last + step] = values[last];
            }
        }
    }
    result
}

/// Linear interpolate unlimited.
pub fn linear_interpolate_unlimited(values: &[f64]) -> Vec<f64> {
    linear_interpolate_forward_limited(values, usize::MAX)
}

/// Forward fill all NaNs.
pub fn ffill_all(values: &[f64]) -> Vec<f64> {
    let mut result = values.to_vec();
    let mut last: Option<f64> = None;
    for v in result.iter_mut() {
        if !v.is_finite() {
            *v = last.unwrap_or(f64::NAN);
        } else {
            last = Some(*v);
        }
    }
    result
}

/// Backward fill all NaNs.
pub fn bfill_all(values: &[f64]) -> Vec<f64> {
    let mut result = values.to_vec();
    let mut next: Option<f64> = None;
    for v in result.iter_mut().rev() {
        if !v.is_finite() {
            *v = next.unwrap_or(f64::NAN);
        } else {
            next = Some(*v);
        }
    }
    result
}

/// Forward fill limited (max `limit` consecutive NaNs after a valid value).
pub fn ffill_limited(values: &[f64], limit: usize) -> Vec<f64> {
    let mut result = values.to_vec();
    let mut last: Option<f64> = None;
    let mut filled = 0usize;
    for v in result.iter_mut() {
        let value = *v;
        if !value.is_finite() {
            if let Some(l) = last {
                if filled < limit {
                    *v = l;
                    filled += 1;
                } else {
                    *v = f64::NAN;
                }
            } else {
                *v = f64::NAN;
            }
        } else {
            last = Some(value);
            filled = 0;
        }
    }
    result
}

/// Backward fill limited.
pub fn bfill_limited(values: &[f64], limit: usize) -> Vec<f64> {
    let mut result = values.to_vec();
    let mut next: Option<f64> = None;
    let mut filled = 0usize;
    for v in result.iter_mut().rev() {
        let value = *v;
        if !value.is_finite() {
            if let Some(n) = next {
                if filled < limit {
                    *v = n;
                    filled += 1;
                } else {
                    *v = f64::NAN;
                }
            } else {
                *v = f64::NAN;
            }
        } else {
            next = Some(value);
            filled = 0;
        }
    }
    result
}

/// Python-style round.
pub fn round(value: f64, digits: i32) -> f64 {
    if !value.is_finite() {
        return value;
    }
    let factor = 10.0_f64.powi(digits);
    (value * factor).round_ties_even() / factor
}

/// Overflow-safe mean (fallback).
fn stable_mean<S: Iterator<Item = f64>>(values: S) -> f64 {
    let mut mean = 0.0;
    let mut count = 0usize;
    for v in values {
        if v.is_finite() {
            count += 1;
            if count == 1 {
                mean = v;
            } else {
                let previous = (count - 1) as f64;
                let total = count as f64;
                let candidate = mean * (previous / total) + v / total;
                if candidate.is_finite() {
                    mean = candidate;
                } else {
                    let half = mean / 2.0 + v / 2.0;
                    mean = if half.is_finite() { half } else { mean };
                }
            }
        }
    }
    if count == 0 {
        f64::NAN
    } else {
        mean
    }
}

fn interpolate(y_left: f64, y_right: f64, fraction: f64) -> f64 {
    let delta = y_right - y_left;
    if delta.is_finite() {
        let value = y_left + delta * fraction;
        if value.is_finite() {
            return value;
        }
    }
    let weighted = y_left * (1.0 - fraction) + y_right * fraction;
    if weighted.is_finite() {
        return weighted;
    }
    if fraction < 0.5 {
        y_left
    } else {
        y_right
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rolling_mean_basic() {
        let v = [1.0, 2.0, 3.0, 4.0, 5.0];
        let r = rolling_mean(&v, 3, 1);
        assert!((r[0] - 1.0).abs() < 1e-12);
        assert!((r[1] - 1.5).abs() < 1e-12);
        assert!((r[2] - 2.0).abs() < 1e-12);
        assert!((r[3] - 3.0).abs() < 1e-12);
        assert!((r[4] - 4.0).abs() < 1e-12);
    }

    #[test]
    fn centered_rolling_mean_min_periods_basic() {
        let v = [1.0, 2.0, f64::NAN, 4.0, 5.0];
        let r = centered_rolling_mean_min_periods(&v, 3, 1);
        assert!((r[0] - 1.5).abs() < 1e-12);
        assert!((r[1] - 1.5).abs() < 1e-12);
        assert!((r[2] - 3.0).abs() < 1e-12);
        assert!((r[3] - 4.5).abs() < 1e-12);
        assert!((r[4] - 4.5).abs() < 1e-12);

        let sparse = [1.0, f64::NAN, f64::NAN, 4.0, 5.0];
        let strict = centered_rolling_mean_min_periods(&sparse, 3, 2);
        assert!(strict[0].is_nan());
        assert!(strict[1].is_nan());
        assert!(strict[2].is_nan());
        assert!((strict[3] - 4.5).abs() < 1e-12);
        assert!((strict[4] - 4.5).abs() < 1e-12);

        let none = centered_rolling_mean_min_periods(&v, 3, 3);
        assert!(none.iter().all(|x| x.is_nan()));
    }

    #[test]
    fn centered_rolling_mean_min_periods_even_window() {
        // window 4 -> offset 1, window [i-2 ... i+1]
        let v = [1.0, 2.0, 3.0, 4.0, 5.0];
        let r = centered_rolling_mean_min_periods(&v, 4, 1);
        assert!((r[0] - 1.5).abs() < 1e-12); // [0,1]
        assert!((r[1] - 2.0).abs() < 1e-12); // [0,2]
        assert!((r[2] - 2.5).abs() < 1e-12); // [0,3]
        assert!((r[3] - 3.5).abs() < 1e-12); // [1,4]
        assert!((r[4] - 4.0).abs() < 1e-12); // [2,4]
    }

    #[test]
    fn centered_rolling_mean_min_periods_parallel_path() {
        let n = 10_001usize;
        let v: Vec<f64> = (0..n).map(|i| i as f64).collect();
        let r = centered_rolling_mean_min_periods(&v, 4, 2);
        assert_eq!(r.len(), n);
        assert!((r[0] - 0.5).abs() < 1e-12); // [0,1]
        assert!((r[5000] - 4999.5).abs() < 1e-12); // [4998..=5001]
        assert!((r[n - 1] - 9999.0).abs() < 1e-12); // [9998..=10000]
    }

    #[test]
    fn ffill_all_basic() {
        let v = [1.0, f64::NAN, f64::NAN, 4.0, f64::NAN];
        let r = ffill_all(&v);
        assert!((r[0] - 1.0).abs() < 1e-12);
        assert!((r[1] - 1.0).abs() < 1e-12);
        assert!((r[2] - 1.0).abs() < 1e-12);
        assert!((r[3] - 4.0).abs() < 1e-12);
        assert!((r[4] - 4.0).abs() < 1e-12);
    }

    #[test]
    fn bfill_all_basic() {
        let v = [f64::NAN, f64::NAN, 3.0, f64::NAN, 5.0];
        let r = bfill_all(&v);
        assert!((r[0] - 3.0).abs() < 1e-12);
        assert!((r[1] - 3.0).abs() < 1e-12);
        assert!((r[2] - 3.0).abs() < 1e-12);
        assert!((r[3] - 5.0).abs() < 1e-12);
        assert!((r[4] - 5.0).abs() < 1e-12);
    }

    #[test]
    fn interpolate_forward_limited() {
        let v = [1.0, f64::NAN, f64::NAN, 4.0, f64::NAN];
        let r = linear_interpolate_forward_limited(&v, 10);
        // 1 -> 4 over gap of 2 NaNs: indices 1,2 get 2, 3
        assert!((r[1] - 2.0).abs() < 1e-12);
        assert!((r[2] - 3.0).abs() < 1e-12);
        assert!((r[4] - 4.0).abs() < 1e-12); // trailing fill
    }

    #[test]
    fn round_basic() {
        assert!((round(1.2345, 2) - 1.23).abs() < 1e-12);
        assert!((round(1.235, 2) - 1.24).abs() < 1e-12);
    }
}
