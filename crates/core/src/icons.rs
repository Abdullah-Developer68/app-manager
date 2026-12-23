//! Finds an application's icon file the way the desktop does: the user's theme first, then what it inherits, then `hicolor`.

use crate::env::Env;
use std::{
    collections::HashSet,
    path::{Path, PathBuf},
};

pub struct Icons {
    /// Folders to look in, best first.
    folders: Vec<PathBuf>,
}

/// The size, in pixels, icons are picked for: the largest place they are shown at, on a 2x display.
const WANTED: u32 = 96;

impl Icons {
    pub fn new(env: &Env, theme: &str) -> Self {
        let mut bases = vec![env.home.join(".icons")];
        bases.extend(env.data_dirs.iter().map(|d| d.join("icons")));
        bases.retain(|b| b.is_dir());
        let (mut queue, mut seen, mut folders) = (vec![theme.to_owned()], HashSet::new(), Vec::new());
        while !queue.is_empty() {
            let theme = queue.remove(0);
            if theme.is_empty() || theme.contains('/') || !seen.insert(theme.clone()) {
                continue;
            }
            let mut sized = Vec::new();
            for dir in bases.iter().map(|b| b.join(&theme)).filter(|d| d.is_dir()) {
                if theme != "hicolor" {
                    queue.extend(inherits(&dir));
                }
                application_folders(&dir, &mut sized);
            }
            // (stable: of two folders with one size, the one from the more important place stays first)
            sized.sort_by_key(|(size, _)| cost(*size));
            folders.extend(sized.into_iter().map(|(_, path)| path));
            if queue.is_empty() {
                queue.extend(["Adwaita".into(), "hicolor".into()].into_iter().filter(|t: &String| !seen.contains(t)).take(1));
            }
        }
        folders.extend(env.data_dirs.iter().map(|d| d.join("pixmaps")).filter(|d| d.is_dir()));
        Self { folders }
    }

    pub fn find(&self, icon: &str) -> Option<PathBuf> {
        if icon.is_empty() {
            return None;
        }
        if icon.starts_with('/') {
            return Some(PathBuf::from(icon)).filter(|p| p.is_file() && drawable(p));
        }
        let icon = [".png", ".svg", ".xpm"].iter().find_map(|e| icon.strip_suffix(e)).unwrap_or(icon);
        if icon.contains('/') {
            return None;
        }
        self.folders.iter().flat_map(|f| [f.join(format!("{icon}.svg")), f.join(format!("{icon}.png"))]).find(|p| p.is_file())
    }
}

/// Files GPUI can draw. An icon with no extension is looked into.
fn drawable(path: &Path) -> bool {
    match path.extension().and_then(|e| e.to_str()) {
        Some(e) => matches!(e.to_ascii_lowercase().as_str(), "png" | "svg" | "jpg" | "jpeg" | "webp"),
        None => std::fs::read(path).is_ok_and(|b| b.starts_with(b"\x89PNG") || b.starts_with(b"<svg") || b.starts_with(b"<?xml")),
    }
}

fn cost(size: Option<u32>) -> u32 {
    match size {
        None => 0, // scalable
        Some(s) if s >= WANTED => s - WANTED + 1,
        Some(s) => (WANTED - s) * 100, // enlarging looks worse than shrinking
    }
}

fn inherits(theme: &Path) -> Vec<String> {
    let text = std::fs::read_to_string(theme.join("index.theme")).unwrap_or_default();
    let line = text.lines().find_map(|l| l.strip_prefix("Inherits="));
    line.map(|l| l.split(',').map(|s| s.trim().to_owned()).collect()).unwrap_or_default()
}

/// The kinds of folder launchers take their icons from.
const KINDS: [&str; 5] = ["apps", "categories", "devices", "preferences", "legacy"];

/// The `48x48/apps`, `scalable/apps` or `apps/48` folders of a theme, and the same for the other `KINDS`.
fn application_folders(theme: &Path, out: &mut Vec<(Option<u32>, PathBuf)>) {
    let subdirs = |p: &Path| std::fs::read_dir(p).into_iter().flatten().flatten().map(|e| e.path()).filter(|p| p.is_dir()).collect::<Vec<_>>();
    let size_of = |p: &Path| {
        let name = p.file_name().unwrap_or_default().to_string_lossy().into_owned();
        let (base, scale) = name.split_once('@').unwrap_or((&name, "1"));
        let base = base.split('x').next().unwrap_or("").parse::<u32>();
        let scale = scale.trim_end_matches('x').parse::<u32>().unwrap_or(1);
        match base {
            Ok(n) => Some(Some(n * scale)),
            Err(_) if name.starts_with("scalable") => Some(None),
            Err(_) => None,
        }
    };
    for dir in subdirs(theme) {
        if KINDS.iter().any(|kind| dir.ends_with(kind)) {
            out.extend(subdirs(&dir).into_iter().filter_map(|d| Some((size_of(&d)?, d))));
        } else if let Some(size) = size_of(&dir) {
            out.extend(KINDS.iter().map(|kind| dir.join(kind)).filter(|d| d.is_dir()).map(|d| (size, d)));
        }
    }
}
