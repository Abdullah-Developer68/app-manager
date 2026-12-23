//! AppImages: single-file programs that can lie anywhere, so the usual folders are searched for them.

use crate::env::Env;
use std::{
    fs::File,
    io::Read,
    path::{Path, PathBuf},
};

const FOLDERS: &[&str] = &["Applications", "AppImages", "Apps", "Downloads", "Desktop", "bin", ".local/bin", ".appimages", ".local/share/appimages"];

/// The AppImages in the usual folders, each once, with links followed.
pub fn find(env: &Env) -> Vec<PathBuf> {
    let mut found = Vec::new();
    for dir in FOLDERS.iter().map(|f| env.home.join(f)).chain(["/opt".into()]) {
        search(&dir, 0, &mut found);
    }
    found.sort();
    found.dedup();
    found
}

fn search(dir: &Path, depth: u8, out: &mut Vec<PathBuf>) {
    for entry in std::fs::read_dir(dir).into_iter().flatten().flatten() {
        let path = entry.path();
        if named_like_one(&path) && is_appimage(&path) {
            out.extend(path.canonicalize());
        } else if depth < 1 && entry.file_type().is_ok_and(|t| t.is_dir()) {
            search(&path, depth + 1, out);
        }
    }
}

pub fn named_like_one(path: &Path) -> bool {
    path.extension().is_some_and(|e| e.eq_ignore_ascii_case("appimage"))
}

/// An ELF program carrying the AppImage mark (`AI` at byte 8). A half-finished download or a text file has neither.
pub fn is_appimage(path: &Path) -> bool {
    let mut head = [0; 10];
    File::open(path).and_then(|mut f| f.read_exact(&mut head)).is_ok() && head.starts_with(b"\x7fELF") && &head[8..] == b"AI"
}

/// `Elyx-1.2.3-x86_64.AppImage` as `Elyx`.
pub fn name_of(path: &Path) -> String {
    let stem = path.file_stem().unwrap_or_default().to_string_lossy();
    let words = stem.split(['-', '_', ' ']).filter(|w| !w.is_empty());
    let is_name = |w: &&str| {
        let lower = w.to_ascii_lowercase();
        let version = lower.trim_start_matches('v').starts_with(|c: char| c.is_ascii_digit());
        !version && !matches!(lower.as_str(), "x86" | "x64" | "amd64" | "arm64" | "aarch64" | "linux" | "latest" | "64")
    };
    let name = words.take_while(is_name).collect::<Vec<_>>().join(" ");
    let name = if name.is_empty() { stem.into_owned() } else { name };
    let mut chars = name.chars();
    chars.next().map(|c| c.to_uppercase().chain(chars).collect()).unwrap_or(name)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn names_lose_versions_and_platforms() {
        for (file, name) in [
            ("Elyx-1.2.3-x86_64.AppImage", "Elyx"),
            ("requestly_api_client.appimage", "Requestly api client"),
            ("LM-Studio-v0.3.AppImage", "LM Studio"),
            ("7zip.AppImage", "7zip"),
        ] {
            assert_eq!(name_of(Path::new(file)), name);
        }
    }
}
