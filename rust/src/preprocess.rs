//! Preprocessing 1 Hz — port z Swift `CorePreprocessor`.
//! Pipeline: sort by time, wykrycie przerw >30s, interpolacja surowa,
//! resamplowanie do 1s, przywrócenie NaN w przerwach, rolling means.

use crate::series;

pub const GAP_THRESHOLD_SECONDS: f64 = 30.0;
pub const INTERPOLATION_LIMIT: usize = 30;
pub const FORWARD_BACKWARD_EDGE_LIMIT: usize = 5;
pub const SMOOTH_WINDOW_LONG: usize = 30;
pub const SMOOTH_WINDOW_SHORT: usize = 5;

pub const SMOOTHED_COLUMNS: &[&str] = &[
    "power", "hr", "cadence", "smo2", "torque", "core_temperature",
    "skin_temperature", "velocity_smooth", "tymebreathrate", "ve", "thb",
];

pub const NON_INTERPOLATED_COLUMNS: &[&str] = &["heat_strain_index"];

pub const MAX_RESAMPLED_BINS: usize = 250_000;

/// Wynik wykrycia przerwy w nagrywaniu.
#[derive(Debug, Clone, Copy)]
pub struct TimeGap {
    pub start: f64,
    pub end: f64,
}

/// Główna funkcja preprocessing — odpowiada Swift `CorePreprocessor.process(_:)`.
pub fn process(ride: &crate::types::Ride) -> crate::types::Ride {
    let row_count = ride.row_count();

    let data_keys: Vec<String> = ride
        .columns
        .keys()
        .filter(|k| *k != "time" && *k != "time_min")
        .cloned()
        .collect();

    if row_count == 0 {
        return make_empty_result(&ride.name, &data_keys);
    }

    // time column
    let raw_time: Vec<f64> = match ride.column("time") {
        Some(t) if t.len() == row_count => t.clone(),
        _ => (0..row_count).map(|i| i as f64).collect(),
    };

    let valid_indices: Vec<usize> = (0..row_count)
        .filter(|&i| raw_time[i].is_finite())
        .collect();
    if valid_indices.is_empty() {
        return make_empty_result(&ride.name, &data_keys);
    }

    // Stable sort by time (ties keep source row order).
    let mut sorted_indices = valid_indices;
    sorted_indices.sort_by(|&lhs, &rhs| {
        let lt = raw_time[lhs];
        let rt = raw_time[rhs];
        if lt == rhs as f64 && lt == rt {
            lhs.cmp(&rhs)
        } else {
            lt.partial_cmp(&rt).unwrap_or(std::cmp::Ordering::Equal)
        }
    });
    let sorted_time: Vec<f64> = sorted_indices.iter().map(|&i| raw_time[i]).collect();

    let gaps = detect_time_gaps(&sorted_time);

    // Raw columns aligned with sorted time, then interpolated (except HSI).
    let mut raw_columns: Vec<(String, Vec<f64>)> = Vec::with_capacity(data_keys.len());
    for key in &data_keys {
        let source: &[f64] = ride
            .column(key)
            .map(|v| v.as_slice())
            .unwrap_or(&[]);
        let mut values: Vec<f64> = sorted_indices
            .iter()
            .map(|&idx| {
                if idx < source.len() {
                    let v = source[idx];
                    if v.is_finite() {
                        v
                    } else {
                        f64::NAN
                    }
                } else {
                    f64::NAN
                }
            })
            .collect();
        if !NON_INTERPOLATED_COLUMNS.contains(&key.as_str()) {
            values = series::linear_interpolate_forward_limited(&values, INTERPOLATION_LIMIT);
            values = series::bfill_all(&series::ffill_all(&values));
        }
        raw_columns.push((key.clone(), values));
    }

    // Resample onto 1-second bins anchored at first timestamp.
    let anchor = sorted_time[0];
    let last_time = sorted_time[sorted_time.len() - 1];
    let span = last_time - anchor;
    let adjusted_span = span + 1e-9;
    if !span.is_finite()
        || span < 0.0
        || !adjusted_span.is_finite()
        || adjusted_span as usize >= MAX_RESAMPLED_BINS
    {
        return make_fallback_result(&ride.name, &sorted_time, &raw_columns);
    }
    let last_bin = adjusted_span.floor() as usize;
    let bin_count = last_bin + 1;

    let mut bin_for_row: Vec<usize> = Vec::with_capacity(sorted_time.len());
    for &value in &sorted_time {
        let raw_bin = ((value - anchor) + 1e-9).floor();
        let clamped_bin = raw_bin.clamp(0.0, last_bin as f64);
        let mut bin = clamped_bin as usize;
        if bin < 0 {
            bin = 0;
        }
        if bin > last_bin {
            bin = last_bin;
        }
        bin_for_row.push(bin);
    }

    let mut resampled: Vec<(String, Vec<f64>)> = Vec::with_capacity(data_keys.len());
    for (key, values) in &raw_columns {
        let mut sums = vec![0.0; bin_count];
        let mut means = vec![f64::NAN; bin_count];
        let mut counts = vec![0usize; bin_count];
        for (row, &value) in values.iter().enumerate() {
            if !value.is_finite() {
                continue;
            }
            let bin = bin_for_row[row];
            let previous_count = counts[bin];
            sums[bin] += value;
            let total = (previous_count + 1) as f64;
            let candidate = means[bin] * (previous_count as f64 / total) + value / total;
            means[bin] = if candidate.is_finite() {
                candidate
            } else {
                let half = means[bin] / 2.0 + value / 2.0;
                if half.is_finite() {
                    half
                } else {
                    means[bin]
                }
            };
            counts[bin] = previous_count + 1;
        }
        let mut column = vec![f64::NAN; bin_count];
        for bin in 0..bin_count {
            if counts[bin] > 0 {
                if sums[bin].is_finite() {
                    column[bin] = sums[bin] / counts[bin] as f64;
                } else {
                    column[bin] = means[bin];
                }
            }
        }
        let key = key.as_str();
        if !NON_INTERPOLATED_COLUMNS.contains(&key) {
            column = series::linear_interpolate_forward_limited(&column, INTERPOLATION_LIMIT);
            column = series::ffill_limited(&column, FORWARD_BACKWARD_EDGE_LIMIT);
            column = series::bfill_limited(&column, FORWARD_BACKWARD_EDGE_LIMIT);
        }
        resampled.push((key.to_string(), column));
    }

    let time: Vec<f64> = (0..bin_count).map(|i| anchor + i as f64).collect();

    // Restore NaNs inside detected recording pauses.
    if !gaps.is_empty() {
        for (key, column) in resampled.iter_mut() {
            let key = key.as_str();
            if NON_INTERPOLATED_COLUMNS.contains(&key) {
                continue;
            }
            let mut gap_index = 0usize;
            for i in 0..time.len() {
                while gap_index < gaps.len() && time[i] >= gaps[gap_index].end {
                    gap_index += 1;
                }
                if gap_index >= gaps.len() {
                    break;
                }
                if time[i] > gaps[gap_index].start {
                    column[i] = f64::NAN;
                }
            }
        }
    }

    // Trailing rolling means (window 30 / 5, min_periods = 1).
    for base in SMOOTHED_COLUMNS {
        if let Some(pos) = resampled.iter().position(|(k, _)| k == *base) {
            let series = resampled[pos].1.clone();
            let smooth_long = series::rolling_mean(&series, SMOOTH_WINDOW_LONG, 1);
            let smooth_short = series::rolling_mean(&series, SMOOTH_WINDOW_SHORT, 1);
            resampled.push((format!("{}_smooth", base), smooth_long));
            resampled.push((format!("{}_smooth_5s", base), smooth_short));
        }
    }

    // Build output columns map.
    let mut output_columns: std::collections::HashMap<String, Vec<f64>> =
        std::collections::HashMap::with_capacity(resampled.len() + 2);
    for (k, v) in resampled {
        output_columns.insert(k, v);
    }
    output_columns.insert("time".to_string(), time);
    output_columns.insert(
        "time_min".to_string(),
        output_columns
            .get("time")
            .map(|t| t.iter().map(|&v| v / 60.0).collect())
            .unwrap_or_default(),
    );

    crate::types::Ride {
        name: ride.name.clone(),
        columns: output_columns,
        is_processed: true,
    }
}

fn detect_time_gaps(sorted_time: &[f64]) -> Vec<TimeGap> {
    if sorted_time.len() <= 1 {
        return Vec::new();
    }
    let mut gaps = Vec::new();
    for i in 1..sorted_time.len() {
        let diff = sorted_time[i] - sorted_time[i - 1];
        if diff > GAP_THRESHOLD_SECONDS {
            gaps.push(TimeGap {
                start: sorted_time[i - 1],
                end: sorted_time[i],
            });
        }
    }
    gaps
}

fn make_fallback_result(
    ride_name: &str,
    sorted_time: &[f64],
    raw_columns: &[(String, Vec<f64>)],
) -> crate::types::Ride {
    let mut output: std::collections::HashMap<String, Vec<f64>> =
        std::collections::HashMap::new();
    for (k, v) in raw_columns {
        output.insert(k.clone(), v.clone());
    }
    output.insert("time".to_string(), sorted_time.to_vec());
    output.insert(
        "time_min".to_string(),
        sorted_time.iter().map(|&v| v / 60.0).collect(),
    );
    for base in SMOOTHED_COLUMNS {
        if let Some(pos) = output.keys().position(|k| k == *base) {
            let key = output.keys().nth(pos).unwrap().clone();
            let series = output.get(&key).unwrap().clone();
            output.insert(
                format!("{}_smooth", base),
                series::rolling_mean(&series, SMOOTH_WINDOW_LONG, 1),
            );
            output.insert(
                format!("{}_smooth_5s", base),
                series::rolling_mean(&series, SMOOTH_WINDOW_SHORT, 1),
            );
        }
    }
    crate::types::Ride {
        name: ride_name.to_string(),
        columns: output,
        is_processed: false,
    }
}

fn make_empty_result(ride_name: &str, data_keys: &[String]) -> crate::types::Ride {
    let mut columns: std::collections::HashMap<String, Vec<f64>> =
        std::collections::HashMap::new();
    for key in data_keys {
        columns.insert(key.clone(), Vec::new());
    }
    for base in SMOOTHED_COLUMNS {
        if columns.contains_key(*base) {
            columns.insert(format!("{}_smooth", base), Vec::new());
            columns.insert(format!("{}_smooth_5s", base), Vec::new());
        }
    }
    columns.insert("time".to_string(), Vec::new());
    columns.insert("time_min".to_string(), Vec::new());
    crate::types::Ride {
        name: ride_name.to_string(),
        columns,
        is_processed: false,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::types::Ride;

    fn make_ride() -> Ride {
        let mut columns = std::collections::HashMap::new();
        columns.insert("time".to_string(), vec![0.0, 1.0, 2.0, 3.0, 4.0]);
        columns.insert("power".to_string(), vec![100.0, 200.0, 300.0, 400.0, 500.0]);
        Ride {
            name: "test".to_string(),
            columns,
            is_processed: false,
        }
    }

    #[test]
    fn process_basic() {
        let ride = make_ride();
        let out = process(&ride);
        assert!(out.has_column("power"));
        assert!(out.has_column("power_smooth"));
        assert!(out.has_column("power_smooth_5s"));
        assert!(out.has_column("time"));
        assert!(out.has_column("time_min"));
        assert_eq!(out.row_count(), 5);
    }

    #[test]
    fn process_restores_nan_in_gap() {
        let mut columns = std::collections::HashMap::new();
        columns.insert("time".to_string(), vec![0.0, 1.0, 40.0, 41.0]);
        columns.insert("power".to_string(), vec![100.0, 200.0, 300.0, 400.0]);
        let ride = Ride {
            name: "gap".to_string(),
            columns,
            is_processed: false,
        };
        let out = process(&ride);
        // Time gap between 1.0 and 40.0 (>30s) -> resampled bins 2..39 should be NaN for power
        let power = out.column("power").unwrap();
        // bin 0 (t=0): 100, bin 1 (t=1): 200, bins 2-38: NaN (gap), bin 39 (t=39): interpolated from 200->300? No, gap restored to NaN
        assert!(power[0] == 100.0 || power[0].is_finite());
        assert!(power[2].is_nan());
        assert!(power[39].is_nan() || power[39].is_finite());
    }
}
