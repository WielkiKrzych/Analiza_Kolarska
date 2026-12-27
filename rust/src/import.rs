//! CSV/TXT importer — port z Swift `RideImporter`.
//! Dekodowanie (UTF-8 / Windows-1250 / ISO-Latin-1), wykrywanie delimitera,
//! parsowanie CSV z cudzysłowami, normalizacja kolumn, czyszczenie HRV,
//! synteza `time` gdy brak.

use std::collections::HashMap;
use std::fs;
use crate::types::Ride;
use crate::series;

const RR_SEARCH_TERMS: &[&str] = &["rr", "rr_interval", "hrv", "ibi", "r-r", "rr_ms"];
const NON_INTERPOLATED_COLUMNS: &[&str] = &["heat_strain_index"];

/// Błędy importu.
#[derive(Debug, Clone, PartialEq)]
pub enum ImportError {
    UnreadableFile(String),
    UnsupportedEncoding,
    EmptyFile,
}

impl std::fmt::Display for ImportError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            ImportError::UnreadableFile(detail) => {
                write!(f, "Nie udało się odczytać pliku: {}", detail)
            }
            ImportError::UnsupportedEncoding => write!(f, "Nieobsługiwane kodowanie pliku."),
            ImportError::EmptyFile => write!(f, "Plik jest pusty lub nie zawiera nagłówka."),
        }
    }
}

/// Wczytuje plik CSV/TXT ze ścieżki.
pub fn load_csv(path: &str) -> Result<Ride, ImportError> {
    let data = fs::read(path).map_err(|e| ImportError::UnreadableFile(e.to_string()))?;
    let name = std::path::Path::new(path)
        .file_name()
        .and_then(|n| n.to_str())
        .unwrap_or("ride")
        .to_string();
    load_data(&data, &name)
}

/// Wczytuje dane z pamięci.
pub fn load_data(data: &[u8], name: &str) -> Result<Ride, ImportError> {
    let text = decode(data)?;
    if text.trim().is_empty() {
        return Err(ImportError::EmptyFile);
    }
    let delimiter = sniff_delimiter(&text);
    let parsed = parse_csv(&text, delimiter)?;

    if parsed.columns.is_empty() {
        return Err(ImportError::EmptyFile);
    }

    let mut raw_columns = parsed.columns;
    let row_count = parsed.row_count;

    // HRV cleaning: interpolate unlimited, then ffill/bfill.
    if let Some(hrv) = raw_columns.get_mut("hrv") {
        *hrv = series::linear_interpolate_unlimited(hrv);
        *hrv = series::bfill_all(&series::ffill_all(hrv));
    }

    // Synthesize time when absent (0..n-1 seconds).
    if raw_columns.get("time").is_none() {
        raw_columns.insert(
            "time".to_string(),
            (0..row_count).map(|i| i as f64).collect(),
        );
    }

    Ok(Ride {
        name: name.to_string(),
        columns: raw_columns,
        is_processed: false,
    })
}

/// Dekodowanie bajtów na string (kolejność jak Swift: UTF-8, Windows-1250, ISO-Latin-1).
fn decode(data: &[u8]) -> Result<String, ImportError> {
    let candidates: &[&dyn Fn(&[u8]) -> Option<String>] = &[
        &|d| String::from_utf8(d.to_vec()).ok(),
        &|d| encoding_rs_windows1250(d),
        &|d| encoding_rs_iso_latin_1(d),
    ];
    for candidate in candidates {
        if let Some(mut text) = candidate(data) {
            // Strip BOM.
            if text.starts_with('\u{FEFF}') {
                text.remove(0);
            }
            return Ok(text);
        }
    }
    Err(ImportError::UnsupportedEncoding)
}

fn encoding_rs_windows1250(data: &[u8]) -> Option<String> {
    // Bajt nieokreślony w Windows-1250 -> None, jak Foundation; `decode` próbuje wtedy ISO-Latin-1.
    data.iter()
        .map(|&b| Some(windows1250_to_char(b)).filter(|&c| c != '\u{FFFD}'))
        .collect()
}

fn encoding_rs_iso_latin_1(data: &[u8]) -> Option<String> {
    let mut result = String::with_capacity(data.len());
    for &b in data {
        result.push(b as char);
    }
    Some(result)
}

fn windows1250_to_char(b: u8) -> char {
    if b < 0x80 {
        return b as char;
    }
    // Windows-1250, bajty 0x80..0xFF; nieokreslone -> U+FFFD.
    const TABLE: [char; 128] = [
        '\u{20AC}', '\u{FFFD}', '\u{201A}', '\u{FFFD}', '\u{201E}', '\u{2026}', '\u{2020}', '\u{2021}',
        '\u{FFFD}', '\u{2030}', '\u{0160}', '\u{2039}', '\u{015A}', '\u{0164}', '\u{017D}', '\u{0179}',
        '\u{FFFD}', '\u{2018}', '\u{2019}', '\u{201C}', '\u{201D}', '\u{2022}', '\u{2013}', '\u{2014}',
        '\u{FFFD}', '\u{2122}', '\u{0161}', '\u{203A}', '\u{015B}', '\u{0165}', '\u{017E}', '\u{017A}',
        '\u{00A0}', '\u{02C7}', '\u{02D8}', '\u{0141}', '\u{00A4}', '\u{0104}', '\u{00A6}', '\u{00A7}',
        '\u{00A8}', '\u{00A9}', '\u{015E}', '\u{00AB}', '\u{00AC}', '\u{00AD}', '\u{00AE}', '\u{017B}',
        '\u{00B0}', '\u{00B1}', '\u{02DB}', '\u{0142}', '\u{00B4}', '\u{00B5}', '\u{00B6}', '\u{00B7}',
        '\u{00B8}', '\u{0105}', '\u{015F}', '\u{00BB}', '\u{013D}', '\u{02DD}', '\u{013E}', '\u{017C}',
        '\u{0154}', '\u{00C1}', '\u{00C2}', '\u{0102}', '\u{00C4}', '\u{0139}', '\u{0106}', '\u{00C7}',
        '\u{010C}', '\u{00C9}', '\u{0118}', '\u{00CB}', '\u{011A}', '\u{00CD}', '\u{00CE}', '\u{010E}',
        '\u{0110}', '\u{0143}', '\u{0147}', '\u{00D3}', '\u{00D4}', '\u{0150}', '\u{00D6}', '\u{00D7}',
        '\u{0158}', '\u{016E}', '\u{00DA}', '\u{0170}', '\u{00DC}', '\u{00DD}', '\u{0162}', '\u{00DF}',
        '\u{0155}', '\u{00E1}', '\u{00E2}', '\u{0103}', '\u{00E4}', '\u{013A}', '\u{0107}', '\u{00E7}',
        '\u{010D}', '\u{00E9}', '\u{0119}', '\u{00EB}', '\u{011B}', '\u{00ED}', '\u{00EE}', '\u{010F}',
        '\u{0111}', '\u{0144}', '\u{0148}', '\u{00F3}', '\u{00F4}', '\u{0151}', '\u{00F6}', '\u{00F7}',
        '\u{0159}', '\u{016F}', '\u{00FA}', '\u{0171}', '\u{00FC}', '\u{00FD}', '\u{0163}', '\u{02D9}',
    ];
    TABLE[(b - 0x80) as usize]
}

/// Czyszczenie wartości RR (odpowiednik Swift `cleanRRValue`).
pub fn clean_rr_value(raw: &str) -> f64 {
    let value = raw.trim();
    if value.is_empty() {
        return f64::NAN;
    }
    if let Ok(number) = value.parse::<f64>() {
        return clean_rr_numeric(number);
    }
    if value.contains(':') {
        let parts: Vec<&str> = value.split(':').collect();
        if parts.len() == 3 {
            if let (Ok(h), Ok(m), Ok(s)) = (
                parts[0].trim().parse::<f64>(),
                parts[1].trim().parse::<f64>(),
                parts[2].trim().parse::<f64>(),
            ) {
                let total_ms = (h * 3600.0 + m * 60.0 + s) * 1000.0;
                if total_ms.is_finite() && total_ms >= 300.0 && total_ms <= 2000.0 {
                    return total_ms;
                }
            }
        }
    }
    f64::NAN
}

fn clean_rr_numeric(value: f64) -> f64 {
    if !value.is_finite() {
        return f64::NAN;
    }
    if value >= 300.0 && value <= 2000.0 {
        return value;
    }
    if value >= 0.3 && value <= 2.0 {
        return value * 1000.0;
    }
    if value >= 300000.0 && value <= 2000000.0 {
        return value / 1000.0;
    }
    f64::NAN
}

/// Wynik parsowania CSV.
struct ParsedTable {
    columns: HashMap<String, Vec<f64>>,
    row_count: usize,
}

/// Wykrywanie delimitera z pierwszej linii (kolejność: comma, semicolon, tab).
pub fn sniff_delimiter(text: &str) -> char {
    let header = text.lines().next().unwrap_or("");
    let comma = header.chars().filter(|&c| c == ',').count();
    let semicolon = header.chars().filter(|&c| c == ';').count();
    let tab = header.chars().filter(|&c| c == '\t').count();
    let mut best = ',';
    let mut best_count = comma;
    if semicolon > best_count {
        best = ';';
        best_count = semicolon;
    }
    if tab > best_count {
        best = '\t';
    }
    best
}

pub fn parse_csv(text: &str, delimiter: char) -> Result<ParsedTable, ImportError> {
    let bytes = text.as_bytes();
    let delimiter_byte = delimiter as u8;
    let quote: u8 = b'"';
    let newline: u8 = b'\n';
    let carriage_return: u8 = b'\r';

    let mut header_keys: Option<Vec<Option<String>>> = None;
    let mut rr_value_keys: std::collections::HashSet<String> = std::collections::HashSet::new();
    let mut columns: HashMap<String, Vec<f64>> = HashMap::new();
    let mut row_count = 0usize;

    let mut row_fields: Vec<Vec<u8>> = Vec::new();
    let mut field: Vec<u8> = Vec::new();
    let mut in_quotes = false;
    let mut row_has_content = false;
    let mut index = 0;

    fn emit_row(
        row_fields: &[Vec<u8>],
        header_keys: &mut Option<Vec<Option<String>>>,
        rr_value_keys: &mut std::collections::HashSet<String>,
        columns: &mut HashMap<String, Vec<f64>>,
        row_count: &mut usize,
    ) -> Result<(), ImportError> {
        // Skip blank lines.
        if row_fields.len() == 1 {
            let s = String::from_utf8_lossy(&row_fields[0]);
            if s.trim().is_empty() {
                return Ok(());
            }
        }

        if header_keys.is_none() {
            let fields: Vec<String> = row_fields
                .iter()
                .map(|f| String::from_utf8_lossy(f).to_string())
                .collect();
            let mut keys: Vec<Option<String>> = Vec::new();
            let mut seen = std::collections::HashSet::new();
            for (index, raw_header) in fields.iter().enumerate() {
                let lowered = normalize_header(raw_header);
                let key = if lowered.is_empty() {
                    format!("column_{}", index + 1)
                } else {
                    lowered.clone()
                };
                if seen.contains(&key) {
                    keys.push(None);
                } else {
                    seen.insert(key.clone());
                    keys.push(Some(key.clone()));
                    columns.insert(key, Vec::new());
                }
            }
            let present_keys: Vec<String> = keys.iter().filter_map(|k| k.clone()).collect();
            let exact_matches: Vec<&String> = present_keys
                .iter()
                .filter(|k| RR_SEARCH_TERMS.contains(&k.as_str()))
                .collect();
            if !exact_matches.is_empty() {
                rr_value_keys.extend(
                    exact_matches
                        .iter()
                        .filter(|k| !k.contains("hrv"))
                        .map(|k| k.as_str())
                        .map(|s| s.to_string()),
                );
            } else if let Some(partial) = present_keys.iter().find(|k| {
                !k.contains("hrv") && RR_SEARCH_TERMS.iter().any(|t| k.contains(t))
            }) {
                rr_value_keys.insert(partial.clone());
            }
            *header_keys = Some(keys);
            return Ok(());
        }

        let keys = header_keys.as_ref().unwrap();
        *row_count += 1;
        for (index, key) in keys.iter().enumerate() {
            let key = match key {
                Some(k) => k,
                None => continue,
            };
            let field = if index < row_fields.len() {
                String::from_utf8_lossy(&row_fields[index]).to_string()
            } else {
                String::new()
            };
            let value = if key == "hrv" {
                clean_hrv_value(&field)
            } else if rr_value_keys.contains(key) {
                clean_rr_value(&field)
            } else {
                parse_finite_double(&field)
            };
            columns.get_mut(key).unwrap().push(value);
        }
        Ok(())
    }

    while index < bytes.len() {
        let byte = bytes[index];
        if in_quotes {
            if byte == quote {
                if index + 1 < bytes.len() && bytes[index + 1] == quote {
                    field.push(quote);
                    index += 2;
                    continue;
                }
                in_quotes = false;
                index += 1;
                continue;
            }
            field.push(byte);
            index += 1;
            continue;
        }
        if byte == quote && field.is_empty() {
            in_quotes = true;
            row_has_content = true;
            index += 1;
            continue;
        }
        if byte == delimiter_byte {
            row_fields.push(field);
            field = Vec::new();
            row_has_content = true;
            index += 1;
            continue;
        }
        if byte == newline || byte == carriage_return {
            if byte == carriage_return && index + 1 < bytes.len() && bytes[index + 1] == newline {
                index += 2;
            } else {
                index += 1;
            }
            if row_has_content || !field.is_empty() || !row_fields.is_empty() {
                row_fields.push(field);
                field = Vec::new();
                emit_row(
                    &row_fields,
                    &mut header_keys,
                    &mut rr_value_keys,
                    &mut columns,
                    &mut row_count,
                )?;
                row_fields = Vec::new();
                row_has_content = false;
            } else {
                field = Vec::new();
            }
            continue;
        }
        field.push(byte);
        row_has_content = true;
        index += 1;
    }

    if row_has_content || !field.is_empty() || !row_fields.is_empty() {
        row_fields.push(field);
        emit_row(
            &row_fields,
            &mut header_keys,
            &mut rr_value_keys,
            &mut columns,
            &mut row_count,
        )?;
    }

    if header_keys.is_none() {
        return Err(ImportError::EmptyFile);
    }

    Ok(ParsedTable {
        columns,
        row_count,
    })
}

fn normalize_header(raw: &str) -> String {
    raw.to_lowercase().trim().to_string()
}

fn parse_finite_double(field: &str) -> f64 {
    let trimmed = field.trim();
    if trimmed.is_empty() {
        return f64::NAN;
    }
    match trimmed.parse::<f64>() {
        Ok(v) if v.is_finite() => v,
        _ => f64::NAN,
    }
}

fn clean_hrv_value(field: &str) -> f64 {
    let value = field.trim().to_lowercase();
    if value == "nan" || value.is_empty() {
        return f64::NAN;
    }
    if value.contains(':') {
        let raw_parts: Vec<&str> = value.split(':').filter(|p| !p.is_empty()).collect();
        if raw_parts.is_empty() {
            return f64::NAN;
        }
        let mut parts: Vec<f64> = Vec::with_capacity(raw_parts.len());
        for part in &raw_parts {
            let cleaned = part.trim();
            match cleaned.parse::<f64>() {
                Ok(n) if n.is_finite() => parts.push(n),
                _ => return f64::NAN,
            }
        }
        let sum: f64 = parts.iter().sum();
        if sum.is_finite() {
            return sum / parts.len() as f64;
        }
        let divisor = parts.len() as f64;
        let scaled_mean: f64 = parts.iter().map(|&p| p / divisor).sum();
        if scaled_mean.is_finite() {
            return scaled_mean;
        }
        return f64::NAN;
    }
    // Plain number
    match value.parse::<f64>() {
        Ok(v) if v.is_finite() => v,
        _ => f64::NAN,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sniff_delimiter_comma() {
        assert_eq!(sniff_delimiter("time,power,hr\n1,100,150"), ',');
    }

    #[test]
    fn sniff_delimiter_semicolon() {
        assert_eq!(sniff_delimiter("time;power;hr\n1;100;150"), ';');
    }

    #[test]
    fn sniff_delimiter_tab() {
        assert_eq!(sniff_delimiter("time\tpower\thr\n1\t100\t150"), '\t');
    }

    #[test]
    fn parse_csv_basic() {
        let text = "time,power,hr\n0,100,150\n1,200,160\n2,300,170";
        let parsed = parse_csv(text, ',').unwrap();
        assert_eq!(parsed.row_count, 3);
        assert_eq!(parsed.columns["time"], vec![0.0, 1.0, 2.0]);
        assert_eq!(parsed.columns["power"], vec![100.0, 200.0, 300.0]);
    }

    #[test]
    fn windows1250_polish_letters() {
        let lower = [
            (0xB9u8, 'ą'), (0xE6, 'ć'), (0xEA, 'ę'), (0xB3, 'ł'), (0xF1, 'ń'),
            (0xF3, 'ó'), (0x9C, 'ś'), (0x9F, 'ź'), (0xBF, 'ż'),
        ];
        let upper = [
            (0xA5u8, 'Ą'), (0xC6, 'Ć'), (0xCA, 'Ę'), (0xA3, 'Ł'), (0xD1, 'Ń'),
            (0xD3, 'Ó'), (0x8C, 'Ś'), (0x8F, 'Ź'), (0xAF, 'Ż'),
        ];
        for (byte, ch) in lower.iter().chain(upper.iter()) {
            assert_eq!(windows1250_to_char(*byte), *ch, "byte 0x{:02X}", byte);
        }
        assert_eq!(windows1250_to_char(0x81), '\u{FFFD}');
    }

    #[test]
    fn decode_cp1250_tetno_header() {
        let bytes = [b't', 0xEA, b't', b'n', b'o'];
        let text = decode(&bytes).unwrap();
        assert_eq!(text, "tętno");
    }

    #[test]
    fn decode_falls_back_to_latin1_on_undefined_cp1250_byte() {
        for b in [0x81u8, 0x83, 0x88, 0x90, 0x98] {
            assert_eq!(decode(&[0xEA, b]).unwrap(), format!("ê{}", b as char));
        }
    }

    #[test]
    fn clean_rr_value_numeric_ms() {
        assert!((clean_rr_value("800") - 800.0).abs() < 1e-12);
    }

    #[test]
    fn clean_rr_value_seconds() {
        assert!((clean_rr_value("0.8") - 800.0).abs() < 1e-12);
    }

    #[test]
    fn clean_rr_value_invalid() {
        assert!(clean_rr_value("abc").is_nan());
    }
}
