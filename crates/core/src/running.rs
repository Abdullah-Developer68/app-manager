//! Whether an application is open now: removing it then is allowed, but it may write its data back.

use crate::{App, Handle, flatpak};
use std::path::{Path, PathBuf};

pub fn is_running(app: &App) -> bool {
    match &app.handle {
        Handle::Flatpak { id, .. } => flatpak::running().iter().any(|r| r == id),
        Handle::AppImage { file } => processes().any(|p| exe(&p).is_some_and(|e| e == *file) || started_from_appimage(&p, file)),
        _ => processes().filter_map(|p| exe(&p)).any(|e| app.programs.iter().any(|program| e.starts_with(program))),
    }
}

fn processes() -> impl Iterator<Item = PathBuf> {
    let all = std::fs::read_dir("/proc").into_iter().flatten().flatten().map(|e| e.path());
    all.filter(|p| p.file_name().is_some_and(|n| n.as_encoded_bytes().iter().all(u8::is_ascii_digit)))
}

fn exe(process: &Path) -> Option<PathBuf> {
    std::fs::read_link(process.join("exe")).ok()
}

/// A mounted AppImage runs from `/tmp`, but tells its programs where the file is.
fn started_from_appimage(process: &Path, file: &Path) -> bool {
    let vars = std::fs::read(process.join("environ")).unwrap_or_default();
    vars.split(|b| *b == 0).filter_map(|v| v.strip_prefix(b"APPIMAGE=")).any(|v| v == file.as_os_str().as_encoded_bytes())
}
