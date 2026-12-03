use sea_g2p_rs::g2p::G2PEngine;
use sea_g2p_rs::lang::vi::Normalizer;
use std::path::Path;

pub struct G2pFrontend {
    normalizer: Normalizer,
    engine: G2PEngine,
}

impl G2pFrontend {
    pub fn new(dict_path: &Path) -> Result<Self, String> {
        if !dict_path.is_file() {
            return Err(format!("G2P dictionary not found: {}", dict_path.display()));
        }
        let path_str = dict_path
            .to_str()
            .ok_or_else(|| format!("Invalid UTF-8 path for G2P dictionary: {}", dict_path.display()))?;
        let engine = G2PEngine::new(path_str)
            .map_err(|e| format!("Failed to load G2P dictionary {}: {e}", dict_path.display()))?;
        let normalizer = Normalizer::new("vi", Some(path_str));
        Ok(Self { normalizer, engine })
    }

    pub fn phonemize(&self, text: &str) -> String {
        let trimmed = text.trim();
        if trimmed.is_empty() {
            return String::new();
        }
        let normalized = self.normalizer.normalize(trimmed, true);
        self.engine.phonemize(&normalized).trim().to_string()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::path::PathBuf;

    #[test]
    fn phonemize_vietnamese_numbers_and_short_sentence() {
        let dict = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .parent()
            .unwrap()
            .parent()
            .unwrap()
            .join("assets")
            .join("vieneu")
            .join("g2p")
            .join("sea_g2p.bin");
        if !dict.is_file() {
            eprintln!("skipping G2P test: {} not present", dict.display());
            return;
        }
        let g2p = G2pFrontend::new(&dict).expect("load sea_g2p.bin");
        assert!(g2p.phonemize("   ").is_empty());

        let short = g2p.phonemize("Hành lý.");
        assert!(!short.is_empty(), "short sentence phonemes should not be empty");

        let numbers = g2p.phonemize("Tỉ lệ giải ngân đạt 68,5% kế hoạch năm 2026.");
        assert!(!numbers.is_empty(), "normalized sentence phonemes should not be empty");
        assert!(!numbers.contains("68,5%"), "numbers should be normalized before phonemizing");
    }
}
