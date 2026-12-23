//! The folders everything else looks in. Kept in one value so tests can point it at a made-up home.

use std::path::{Path, PathBuf};

#[derive(Clone, Debug)]
pub struct Env {
    pub home: PathBuf,
    pub config: PathBuf,
    pub cache: PathBuf,
    pub data: PathBuf,
    pub state: PathBuf,
    /// Folders holding `applications/` and `icons/`, most important first.
    pub data_dirs: Vec<PathBuf>,
    /// Folders programs are started from.
    pub path: Vec<PathBuf>,
    pub dpkg: PathBuf,
}

fn absolute(name: &str) -> Option<PathBuf> {
    std::env::var_os(name).map(PathBuf::from).filter(|p| p.is_absolute())
}

impl Env {
    pub fn system() -> Self {
        let home = absolute("HOME").unwrap_or_else(|| PathBuf::from("/nonexistent"));
        let mut env = Self::at(&home);
        env.config = absolute("XDG_CONFIG_HOME").unwrap_or(env.config);
        env.cache = absolute("XDG_CACHE_HOME").unwrap_or(env.cache);
        env.data = absolute("XDG_DATA_HOME").unwrap_or(env.data);
        env.state = absolute("XDG_STATE_HOME").unwrap_or(env.state);
        env.data_dirs = vec![env.data.clone()];
        let listed = std::env::var_os("XDG_DATA_DIRS").unwrap_or_default();
        // The well-known folders are added in case the app was started without the session's variables.
        let known = [
            env.data.join("flatpak/exports/share"),
            "/var/lib/flatpak/exports/share".into(),
            "/usr/local/share".into(),
            "/usr/share".into(),
            "/var/lib/snapd/desktop".into(),
        ];
        for dir in std::env::split_paths(&listed).chain(known) {
            let dir: PathBuf = dir.components().collect();
            if dir.is_absolute() && !env.data_dirs.contains(&dir) {
                env.data_dirs.push(dir);
            }
        }
        for dir in std::env::split_paths(&std::env::var_os("PATH").unwrap_or_default()) {
            if dir.is_absolute() && !env.path.contains(&dir) {
                env.path.push(dir);
            }
        }
        env
    }

    /// The default layout under `home`, with no system folders but the usual `PATH`.
    pub fn at(home: &Path) -> Self {
        Self {
            home: home.into(),
            config: home.join(".config"),
            cache: home.join(".cache"),
            data: home.join(".local/share"),
            state: home.join(".local/state"),
            data_dirs: vec![home.join(".local/share")],
            path: vec![home.join(".local/bin"), "/usr/local/bin".into(), "/usr/bin".into(), "/bin".into(), "/snap/bin".into()],
            dpkg: "/var/lib/dpkg".into(),
        }
    }

    /// `path` with the home folder written as `~`.
    pub fn tilde(&self, path: &Path) -> String {
        match path.strip_prefix(&self.home) {
            Ok(rest) => format!("~/{}", rest.display()),
            Err(_) => path.display().to_string(),
        }
    }
}
