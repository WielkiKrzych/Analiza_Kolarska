//! Szybki benchmark porównawczy: Swift vs Rust (FFI) dla kluczowych operacji.
//! Uruchamiaj: cargo run --release --example benchmark 2>&1

use std::time::Instant;
use ak_core::stats::{nan_mean, nan_std, nan_variance, correlation, linear_regression};
use ak_core::series::rolling_mean;

fn main() {
    let n = 500_000;
    let window = 100;

    // Generuj dane testowe (z qualche NaN)
    let mut data: Vec<f64> = (0..n).map(|i| (i as f64).sin() * 100.0 + (i as f64).cos() * 50.0).collect();
    for i in (0..n).step_by(1000) {
        data[i] = f64::NAN;
    }
    let data2: Vec<f64> = data.iter().map(|v| *v * 0.5 + 10.0).collect();

    println!("=== Benchmark Rust (release, rayon) ===");
    println!("Rozmiar danych: {} elementów, okno rolling: {}", n, window);
    println!();

    // nan_mean
    let t = Instant::now();
    for _ in 0..100 {
        let _ = nan_mean(&data);
    }
    println!("nan_mean (100 iteracji): {:?}", t.elapsed());

    // nan_std
    let t = Instant::now();
    for _ in 0..100 {
        let _ = nan_std(&data, 1);
    }
    println!("nan_std (100 iteracji): {:?}", t.elapsed());

    // nan_variance
    let t = Instant::now();
    for _ in 0..100 {
        let _ = nan_variance(&data, 1);
    }
    println!("nan_variance (100 iteracji): {:?}", t.elapsed());

    // correlation
    let t = Instant::now();
    for _ in 0..100 {
        let _ = correlation(&data, &data2);
    }
    println!("correlation (100 iteracji): {:?}", t.elapsed());

    // linear_regression
    let t = Instant::now();
    for _ in 0..100 {
        let _ = linear_regression(&data, &data2);
    }
    println!("linear_regression (100 iteracji): {:?}", t.elapsed());

    // rolling_mean
    let t = Instant::now();
    for _ in 0..10 {
        let _ = rolling_mean(&data, window, 1);
    }
    println!("rolling_mean (10 iteracji): {:?}", t.elapsed());

    println!();
    println!("Benchmark zakończony.");
}
