//! What the user chose in Settings, kept in `~/.config/app-terminator/settings.json`.

use crate::theme::{Appearance, Glass};
use app_terminator_core::env::Env;
use serde::{Deserialize, Serialize};
use std::path::PathBuf;

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Prefs {
    pub appearance: Appearance,
    pub glass: Glass,
    /// What the dialog starts on: delete the data too.
    pub with_data: bool,
    pub details: bool,
}

impl Default for Prefs {
    fn default() -> Self {
        Self { appearance: Appearance::System, glass: Glass::Frosted, with_data: false, details: true }
    }
}

fn file(env: &Env) -> PathBuf {
    env.config.join("app-terminator/settings.json")
}

impl Prefs {
    pub fn load(env: &Env) -> Self {
        std::fs::read(file(env)).ok().and_then(|bytes| serde_json::from_slice(&bytes).ok()).unwrap_or_default()
    }

    pub fn save(&self, env: &Env) {
        let file = file(env);
        let written = file.parent().map(std::fs::create_dir_all).transpose().and_then(|_| std::fs::write(&file, serde_json::to_vec_pretty(self)?));
        if let Err(error) = written {
            eprintln!("Settings could not be saved to {}: {error}", file.display());
        }
    }
}
