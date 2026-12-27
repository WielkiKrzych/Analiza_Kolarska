//! Struktury danych odpowiadające Swift `Ride` i `Settings`.
//! Przechowywane za nieprzezroczystymi uchwytami FFI (`AkRide`, `AkSettings`).

use std::collections::HashMap;

/// Odpowiednik Swift `Ride { columns: [String: [Double]], name: String, isProcessed: Bool }`.
#[derive(Debug, Clone)]
pub struct Ride {
    pub name: String,
    pub columns: HashMap<String, Vec<f64>>,
    pub is_processed: bool,
}

impl Ride {
    pub fn new(name: String) -> Self {
        Ride {
            name,
            columns: HashMap::new(),
            is_processed: false,
        }
    }

    pub fn row_count(&self) -> usize {
        self.columns.values().map(|v| v.len()).max().unwrap_or(0)
    }

    pub fn has_column(&self, key: &str) -> bool {
        self.columns.contains_key(key)
    }

    pub fn column(&self, key: &str) -> Option<&Vec<f64>> {
        self.columns.get(key)
    }

    pub fn add_column(&mut self, key: String, values: Vec<f64>) {
        self.columns.insert(key, values);
    }
}

/// Odpowiednik Swift `Settings { ftp, weight, cp, wPrime, maxHR, extra }`.
#[derive(Debug, Clone)]
pub struct Settings {
    pub ftp: f64,
    pub weight: f64,
    pub cp: f64,
    pub w_prime: f64,
    pub max_hr: f64,
    pub extra: HashMap<String, f64>,
}

impl Default for Settings {
    fn default() -> Self {
        let mut extra = HashMap::new();
        extra.insert("rider_height".to_string(), 180.0);
        extra.insert("rider_age".to_string(), 30.0);
        extra.insert("is_male".to_string(), 1.0);
        extra.insert("vt1_watts".to_string(), 310.0);
        extra.insert("vt2_watts".to_string(), 360.0);
        extra.insert("vt1_vent".to_string(), 73.0);
        extra.insert("vt2_vent".to_string(), 105.0);
        extra.insert("crank_length".to_string(), 165.0);

        Settings {
            ftp: 275.0,
            weight: 97.0,
            cp: 380.0,
            w_prime: 15600.0,
            max_hr: 185.0,
            extra,
        }
    }
}

impl Settings {
    pub fn rider_height(&self) -> f64 {
        self.extra.get("rider_height").copied().unwrap_or(180.0)
    }
    pub fn rider_age(&self) -> f64 {
        self.extra.get("rider_age").copied().unwrap_or(30.0)
    }
    pub fn is_male(&self) -> bool {
        self.extra.get("is_male").copied().unwrap_or(1.0) > 0.5
    }
    pub fn vt1_watts(&self) -> f64 {
        self.extra.get("vt1_watts").copied().unwrap_or(310.0)
    }
    pub fn vt2_watts(&self) -> f64 {
        self.extra.get("vt2_watts").copied().unwrap_or(360.0)
    }
    pub fn vt1_vent(&self) -> f64 {
        self.extra.get("vt1_vent").copied().unwrap_or(73.0)
    }
    pub fn vt2_vent(&self) -> f64 {
        self.extra.get("vt2_vent").copied().unwrap_or(105.0)
    }
    pub fn crank_length(&self) -> f64 {
        self.extra.get("crank_length").copied().unwrap_or(165.0)
    }
}
