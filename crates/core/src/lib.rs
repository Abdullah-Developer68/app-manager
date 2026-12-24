//! Finds installed applications, updates them, works out what removing one would do, and does it. No UI in here.
//!
//! * [`scan`] lists the applications ([`App`]) from every source.
//! * [`plan`] says what would go with one: other packages, launchers, and the data it left in the home folder.
//! * [`remove`] carries a confirmed plan out.
//! * [`update`] looks for newer versions of the applications and of everything else, and installs them.

pub mod appimage;
pub mod deb;
pub mod desktop;
pub mod env;
pub mod flatpak;
pub mod former;
pub mod icons;
pub mod installed;
pub mod kept;
pub mod leftovers;
pub mod plan;
pub mod remove;
pub mod run;
pub mod running;
pub mod scale;
pub mod scan;
pub mod snap;
pub mod trash;
pub mod update;

use serde::{Deserialize, Serialize};
use std::{
    path::PathBuf,
    sync::atomic::{AtomicUsize, Ordering},
};

/// `work` on each of `items`, by several threads at once; the results are in the order of the items. For reading many small files: most of
/// the time goes into waiting for the disk, so there are more threads than processors.
pub fn side_by_side<'a, T: Sync, R: Send>(items: &'a [T], work: impl Fn(&'a T) -> R + Sync) -> Vec<R> {
    let threads = std::thread::available_parallelism().map_or(4, |n| n.get() * 2).clamp(4, 16).min(items.len());
    let next = AtomicUsize::new(0);
    let share = || {
        let mut done = Vec::new();
        loop {
            let i = next.fetch_add(1, Ordering::Relaxed);
            let Some(item) = items.get(i) else { return done };
            done.push((i, work(item)));
        }
    };
    let mut done: Vec<(usize, R)> = std::thread::scope(|s| {
        let workers: Vec<_> = (0..threads).map(|_| s.spawn(share)).collect();
        workers.into_iter().flat_map(|w| w.join().unwrap()).collect()
    });
    done.sort_unstable_by_key(|(i, _)| *i);
    done.into_iter().map(|(_, result)| result).collect()
}

/// Where an application came from, and so who has to remove it.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, PartialOrd, Ord, Serialize, Deserialize)]
pub enum Source {
    Debian,
    Flatpak,
    Snap,
    AppImage,
    /// Unpacked by hand or by its own installer: no package manager knows it.
    Manual,
}

impl Source {
    pub const ALL: [Source; 5] = [Source::Debian, Source::Flatpak, Source::Snap, Source::AppImage, Source::Manual];

    pub fn label(self) -> &'static str {
        match self {
            Source::Debian => "Debian",
            Source::Flatpak => "Flatpak",
            Source::Snap => "Snap",
            Source::AppImage => "AppImage",
            Source::Manual => "By hand",
        }
    }
}

/// What the remover needs to know, by source.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Handle {
    Debian {
        package: String,
    },
    Flatpak {
        id: String,
        branch: String,
        system: bool,
    },
    Snap {
        name: String,
    },
    AppImage {
        file: PathBuf,
    },
    /// The program's own files; empty when only its launcher is left.
    Manual {
        files: Vec<PathBuf>,
    },
}

#[derive(Clone, Debug)]
pub struct App {
    /// Unique across sources, and stable between scans.
    pub key: String,
    pub name: String,
    pub summary: String,
    pub version: String,
    pub source: Source,
    pub handle: Handle,
    /// Bytes on disk, without its data. `None` while unknown.
    pub size: Option<u64>,
    /// When it was installed or last updated, in seconds since 1970.
    pub changed: Option<u64>,
    pub icon: Option<PathBuf>,
    /// Every launcher that starts it. The first is the one its name and icon came from.
    pub launchers: Vec<PathBuf>,
    /// Program files or folders that show it is running when a process was started from them.
    pub programs: Vec<PathBuf>,
    /// Names its data folders may go by (desktop id, package, window class, program), exactly as written.
    pub tokens: Vec<String>,
    /// No launcher: used from a terminal.
    pub command_line: bool,
    /// Why it cannot be removed here, when it cannot.
    pub locked: Option<String>,
    /// Something worth knowing, such as a launcher whose program is gone.
    pub note: Option<String>,
    /// It has a launcher and opens windows, so it can be given a scale of its own.
    pub scalable: bool,
    pub scale: Option<scale::Scale>,
    /// A newer version that can be installed, filled in by [`update::mark`].
    pub update: Option<update::Offer>,
}

impl App {
    /// The name its package manager knows it by, or its path.
    pub fn identifier(&self) -> String {
        match &self.handle {
            Handle::Debian { package } => package.clone(),
            Handle::Flatpak { id, .. } => id.clone(),
            Handle::Snap { name } => name.clone(),
            Handle::AppImage { file } => file.display().to_string(),
            Handle::Manual { files } => files.first().or(self.launchers.first()).map(|p| p.display().to_string()).unwrap_or_default(),
        }
    }
}

/// `1_234_567` as `1.2 MB` (decimal units, as GNOME writes them).
pub fn human_size(bytes: u64) -> String {
    const UNITS: [&str; 5] = ["B", "kB", "MB", "GB", "TB"];
    let (mut value, mut unit) = (bytes as f64, 0);
    while value >= 999.5 && unit < UNITS.len() - 1 {
        value /= 1000.0;
        unit += 1;
    }
    match unit {
        0 => format!("{bytes} B"),
        1 => format!("{value:.0} kB"),
        _ => format!("{value:.1} {}", UNITS[unit]),
    }
}

#[cfg(test)]
mod tests {
    use super::human_size;

    #[test]
    fn sizes_read_like_gnome() {
        assert_eq!(human_size(0), "0 B");
        assert_eq!(human_size(999), "999 B");
        assert_eq!(human_size(1_000), "1 kB");
        assert_eq!(human_size(999_999), "1.0 MB");
        assert_eq!(human_size(1_234_567_890), "1.2 GB");
    }
}

#[cfg(test)]
pub(crate) mod testing {
    use super::*;
    use crate::env::Env;

    pub fn blank(name: &str, source: Source, handle: Handle) -> App {
        App {
            key: format!("{source:?}:{name}"),
            name: name.into(),
            summary: String::new(),
            version: String::new(),
            source,
            handle,
            size: None,
            changed: None,
            icon: None,
            launchers: Vec::new(),
            programs: Vec::new(),
            tokens: Vec::new(),
            command_line: false,
            locked: None,
            note: None,
            scalable: false,
            scale: None,
            update: None,
        }
    }

    /// An empty home folder that disappears with the test.
    pub struct TempHome {
        pub env: Env,
    }

    impl TempHome {
        pub fn new(name: &str) -> Self {
            let home = std::env::temp_dir().join(format!("app-manager-{}-{name}", std::process::id()));
            std::fs::create_dir_all(&home).unwrap();
            let mut env = Env::at(&home.canonicalize().unwrap());
            env.path = vec![env.home.join(".local/bin")]; // not the programs of the machine running the test
            Self { env }
        }

        pub fn dir(&self, path: &str) -> PathBuf {
            let path = self.env.home.join(path);
            std::fs::create_dir_all(&path).unwrap();
            path
        }

        pub fn file(&self, path: &str, content: &[u8]) -> PathBuf {
            let path = self.env.home.join(path);
            std::fs::create_dir_all(path.parent().unwrap()).unwrap();
            std::fs::write(&path, content).unwrap();
            path
        }
    }

    impl Drop for TempHome {
        fn drop(&mut self) {
            let _ = std::fs::remove_dir_all(&self.env.home);
        }
    }
}
