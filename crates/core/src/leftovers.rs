//! The data an application leaves in the home folder: settings, caches, saved state.
//!
//! Nothing records which folder belongs to which application, so folders are matched by name. A wrong match here deletes somebody's
//! files, so every match carries how sure it is, and only sure ones start out ticked.

use crate::{App, Handle, env::Env};
use std::{
    collections::HashSet,
    os::unix::fs::MetadataExt,
    path::{Path, PathBuf},
};

#[derive(Clone, Debug, PartialEq)]
pub struct Leftover {
    pub path: PathBuf,
    /// Bytes on disk. `None` until [`disk_usage`] has been asked, which can take a while.
    pub size: Option<u64>,
    /// Sure enough to be ticked to begin with.
    pub sure: bool,
    /// Why it is not, for the user to judge.
    pub note: Option<String>,
}

/// Folders under the data roots that belong to the desktop or to many applications at once. Never offered, whatever an app is called.
const SHARED: &[&str] = &[
    "applications",
    "autostart",
    "backgrounds",
    "dconf",
    "desktopdirectories",
    "enchant",
    "environmentd",
    "flatpak",
    "folks",
    "fontconfig",
    "fonts",
    "glib20",
    "gnomesession",
    "gnomesettingsdaemon",
    "gnomeshell",
    "goa10",
    "gstreamer10",
    "gtk20",
    "gtk30",
    "gtk40",
    "gvfsmetadata",
    "icc",
    "icons",
    "keyrings",
    "menus",
    "mesashadercache",
    "mime",
    "mimeapps",
    "pixmaps",
    "pki",
    "pulse",
    "recentlyused",
    "session",
    "sounds",
    "systemd",
    "themes",
    "thumbnails",
    "tracker3",
    "trash",
    "wireplumber",
    "xorg",
    "ssh",
    "gnupg",
    "local",
    "config",
    "cache",
    "var",
    "snap",
    "passwordstore",
    "bin",
    "lib",
    "share",
    "state",
    "electron",
    "python",
    "node",
    "java",
    "desktop",
    "app",
    "settings",
];

/// Folders that do not carry the application's name.
const KNOWN: &[(&str, &[&str])] = &[
    ("firefox", &[".mozilla/firefox", ".cache/mozilla/firefox"]),
    ("thunderbird", &[".thunderbird", ".cache/thunderbird"]),
    ("code", &[".vscode"]),
    ("brave-browser", &[".config/BraveSoftware/Brave-Browser", ".cache/BraveSoftware/Brave-Browser"]),
    ("google-chrome-stable", &[".config/google-chrome", ".cache/google-chrome"]),
    ("steam", &[".local/share/Steam", ".steam"]),
    ("steam-launcher", &[".local/share/Steam", ".steam"]),
];

/// Lower case letters and digits only: `Canvas Studio`, `canvas-studio` and `CanvasStudio` are one name.
pub fn normal(name: &str) -> String {
    name.chars().filter(|c| c.is_alphanumeric()).flat_map(char::to_lowercase).collect()
}

/// A name long enough that two unrelated programs are unlikely to share it.
fn distinctive(normal: &str) -> bool {
    normal.len() >= 10
}

/// The data of `app`, without sizes. `others` are the other installed applications, which may use the same folders.
pub fn find(app: &App, others: &[App], env: &Env) -> Vec<Leftover> {
    let mut found: Vec<Leftover> = Vec::new();
    match &app.handle {
        // Flatpak keeps everything in one place, which only this application can write to.
        Handle::Flatpak { id, .. } => {
            let twin = others.iter().any(|o| o.key != app.key && matches!(&o.handle, Handle::Flatpak { id: other, .. } if other == id));
            let note = twin.then(|| "Also used by another installed copy".to_owned());
            add(&mut found, env.home.join(".var/app").join(id), !twin, note);
            return found;
        }
        Handle::Snap { name } => add(&mut found, env.home.join("snap").join(name), true, None),
        _ => {}
    }
    let owned: Vec<&Path> = app.programs.iter().map(PathBuf::as_path).chain(manual_files(app)).collect();
    let names = Names::new(app, others, env);

    for (token, paths) in KNOWN.iter().filter(|(token, _)| app.tokens.iter().any(|t| t == token)) {
        let users = names.others_using(token);
        for path in *paths {
            add(&mut found, env.home.join(path), users.is_empty(), names.also_used(&users));
        }
    }
    for root in [&env.config, &env.cache, &env.data, &env.state] {
        for (path, name) in children(root) {
            if let Some((sure, note)) = names.judge(&name, false) {
                add(&mut found, path, sure, note);
            } else if path.is_dir() && !names.is_someone_elses(&name) && name.matches('.').count() < 2 && !SHARED.contains(&normal(&name).as_str()) {
                // One level down, for `~/.config/Vendor/Application`.
                for (path, inner) in children(&path) {
                    if path.is_dir() && normal(&inner).len() >= 4 && names.judge(&inner, false).is_some() {
                        let note = format!("Inside a folder named “{name}”");
                        add(&mut found, path, false, Some(note));
                    }
                }
            }
        }
    }
    for (path, name) in children(&env.home) {
        if let Some(bare) = name.strip_prefix('.')
            && let Some((sure, note)) = names.judge(bare, true)
        {
            add(&mut found, path, sure, note);
        }
    }
    for (path, name) in children(&env.config.join("autostart")) {
        if app.launchers.iter().any(|l| l.file_name().is_some_and(|f| f == name.as_str())) {
            add(&mut found, path, true, Some("Starts it when you log in".into()));
        }
    }
    // The program itself is not data, even when it lives among data folders.
    found.retain(|l| !owned.iter().any(|o| o.starts_with(&l.path) || l.path.starts_with(o)));
    let inner = found.clone();
    found.retain(|l| !inner.iter().any(|o| o.path != l.path && l.path.starts_with(&o.path)));
    found.sort_by_key(|l| (!l.sure, l.path.clone()));
    found
}

fn manual_files(app: &App) -> impl Iterator<Item = &Path> {
    match &app.handle {
        Handle::Manual { files } => files.iter().map(PathBuf::as_path).collect::<Vec<_>>(),
        Handle::AppImage { file } => vec![file.as_path()],
        _ => Vec::new(),
    }
    .into_iter()
}

fn add(out: &mut Vec<Leftover>, path: PathBuf, sure: bool, note: Option<String>) {
    if std::fs::symlink_metadata(&path).is_ok() && !out.iter().any(|l| l.path == path) {
        out.push(Leftover { path, size: None, sure, note });
    }
}

fn children(dir: &Path) -> Vec<(PathBuf, String)> {
    let entries = std::fs::read_dir(dir).into_iter().flatten().flatten();
    entries.map(|e| (e.path(), e.file_name().to_string_lossy().into_owned())).collect()
}

struct Names<'a> {
    app: &'a App,
    env: &'a Env,
    /// Everything its package installed.
    package_files: HashSet<PathBuf>,
    /// Some data folder has one of its names to the letter, so one that is only similar is suspect.
    has_exact: bool,
    exact: HashSet<&'a str>,
    loose: HashSet<String>,
    others: Vec<(&'a str, HashSet<String>)>,
}

impl<'a> Names<'a> {
    fn new(app: &'a App, others: &'a [App], env: &'a Env) -> Self {
        let loose = |a: &App| a.tokens.iter().map(|t| normal(t)).filter(|t| t.len() >= 2 && !SHARED.contains(&t.as_str())).collect();
        let exact: HashSet<&str> = app.tokens.iter().map(String::as_str).collect();
        let package_files = match &app.handle {
            Handle::Debian { package } => crate::deb::files(&env.dpkg, package).into_iter().map(PathBuf::from).collect(),
            _ => HashSet::new(),
        };
        let roots = [&env.config, &env.cache, &env.data, &env.state];
        Self {
            app,
            env,
            package_files,
            has_exact: roots.iter().any(|r| exact.iter().any(|t| !t.contains('/') && r.join(t).exists())),
            exact,
            loose: loose(app),
            // (Flatpak applications keep to their own folder)
            others: others.iter().filter(|o| o.key != app.key && !matches!(o.handle, Handle::Flatpak { .. })).map(|o| (o.name.as_str(), loose(o))).collect(),
        }
    }

    fn others_using(&self, name: &str) -> Vec<&'a str> {
        let name = normal(name);
        self.others.iter().filter(|(_, tokens)| tokens.contains(&name)).map(|(app, _)| *app).take(3).collect()
    }

    fn is_someone_elses(&self, name: &str) -> bool {
        !self.others_using(name).is_empty()
    }

    fn also_used(&self, users: &[&str]) -> Option<String> {
        let name = |user: &&str| if *user == self.app.name { format!("another copy of {user}") } else { (*user).to_owned() };
        (!users.is_empty()).then(|| format!("Also used by {}", users.iter().map(name).collect::<Vec<_>>().join(", ")))
    }

    /// Whether a program of this name can be started that is not this application: `claude` in a terminal is Claude Code, so a folder
    /// named `claude` may well be its. (`Claude`, spelled as the application spells it, is not.)
    fn another_program(&self, name: &str) -> bool {
        let spelling = if self.exact.contains(name) { name.to_owned() } else { name.to_lowercase() };
        self.env.path.iter().map(|dir| dir.join(&spelling)).any(|path| {
            let Ok(real) = path.canonicalize() else { return false };
            let own = |p: &Path| self.package_files.contains(p) || self.app.programs.iter().any(|o| p.starts_with(o));
            let twin = Path::new("/usr").join(path.strip_prefix("/").unwrap_or(&path));
            !own(&real) && !own(&path) && !own(&twin)
        })
    }

    /// Whether a folder called `name` is this application's, how sure that is, and what to tell the user when it is not certain.
    /// `in_home` is for dot-folders straight in the home folder, where command-line tools keep theirs: `~/.claude` belongs to Claude
    /// Code, not to the Claude desktop application.
    fn judge(&self, name: &str, in_home: bool) -> Option<(bool, Option<String>)> {
        // (settings kept in one file: `~/.config/mpv.conf`)
        let stem = [".conf", ".json", ".ini", ".log"].iter().find_map(|e| name.strip_suffix(e)).unwrap_or(name);
        let plain = normal(stem);
        if !self.loose.contains(&plain) {
            return None;
        }
        let users = self.others_using(stem);
        if !users.is_empty() {
            return Some((false, self.also_used(&users)));
        }
        let alike = distinctive(&plain) || (!in_home && (self.exact.contains(stem) || !self.has_exact));
        let sure = alike && !self.another_program(stem);
        Some((sure, (!sure).then(|| "Similar name: may belong to something else".to_owned())))
    }
}

/// Bytes `path` takes on disk. Links are counted as links, not followed.
pub fn disk_usage(path: &Path) -> u64 {
    let Ok(meta) = std::fs::symlink_metadata(path) else { return 0 };
    let mut total = meta.blocks() * 512;
    if meta.is_dir() {
        for entry in std::fs::read_dir(path).into_iter().flatten().flatten() {
            total += disk_usage(&entry.path());
        }
    }
    total
}

/// Whether `path` is somewhere application data lives, and not one of those places itself. Checked again right before anything is
/// moved to the Trash, whatever the plan says.
pub fn may_trash_data(path: &Path, env: &Env) -> bool {
    if path.components().any(|c| matches!(c, std::path::Component::ParentDir | std::path::Component::CurDir)) {
        return false;
    }
    let name = path.file_name().unwrap_or_default().to_string_lossy().into_owned();
    let bare = normal(name.trim_start_matches('.'));
    let roots = [env.config.clone(), env.cache.clone(), env.data.clone(), env.state.clone(), env.home.join(".var/app"), env.home.join("snap")];
    if roots.iter().any(|r| r.starts_with(path)) {
        return false;
    }
    let autostart = path.parent() == Some(&env.config.join("autostart"));
    if roots.iter().any(|r| path.starts_with(r)) {
        return autostart || path.parent().is_some_and(|p| !roots.iter().any(|r| r == p)) || !SHARED.contains(&bare.as_str());
    }
    path.strip_prefix(&env.home).is_ok_and(|rest| rest.to_string_lossy().starts_with('.')) && !SHARED.contains(&bare.as_str())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{Source, testing::*};

    fn app(name: &str, tokens: &[&str]) -> App {
        App { tokens: tokens.iter().map(|t| t.to_string()).collect(), ..blank(name, Source::Debian, Handle::Debian { package: name.into() }) }
    }

    fn summary(found: &[Leftover], env: &Env) -> Vec<(String, bool)> {
        found.iter().map(|l| (env.tilde(&l.path), l.sure)).collect()
    }

    #[test]
    fn claude_desktop_does_not_take_claude_code_along() {
        let home = TempHome::new("claude");
        for dir in [".config/Claude", ".local/share/claude", ".claude", ".cache/claude"] {
            home.dir(dir);
        }
        let app = app("Claude", &["claude-desktop", "com.anthropic.Claude", "Claude"]);
        let found = find(&app, &[], &home.env);
        let sure: Vec<_> = summary(&found, &home.env).into_iter().filter(|(_, sure)| *sure).map(|(p, _)| p).collect();
        assert_eq!(sure, ["~/.config/Claude"]);
        assert_eq!(found.len(), 4, "the rest are shown, unticked");

        // Even with no folder of its own: `claude` on the PATH is another program.
        std::fs::remove_dir(home.env.config.join("Claude")).unwrap();
        assert!(find(&app, &[], &home.env).iter().any(|l| l.sure), "nothing says otherwise yet");
        home.file(".local/bin/claude", b"x");
        home.dir(".local/share/claude");
        assert!(find(&app, &[], &home.env).iter().all(|l| !l.sure));
    }

    #[test]
    fn one_other_spelling_is_enough_when_there_is_no_exact_one() {
        let home = TempHome::new("code");
        home.dir(".config/Code");
        let mut code = app("Visual Studio Code", &["code"]);
        code.programs = vec![home.env.home.join(".local/bin/code")];
        home.file(".local/bin/code", b"x");
        assert!(find(&code, &[], &home.env)[0].sure);
        home.dir(".cache/code");
        assert_eq!(summary(&find(&code, &[], &home.env), &home.env), [("~/.cache/code".into(), true), ("~/.config/Code".into(), false)]);
    }

    #[test]
    fn folders_another_app_uses_are_not_ticked() {
        let home = TempHome::new("zed");
        home.dir(".config/zed");
        let zed = app("Zed", &["zed", "Zed", "dev.zed.Zed"]);
        let preview = App { key: "other".into(), ..app("Zed Preview", &["zed", "Zed Preview"]) };
        let found = find(&zed, &[preview], &home.env);
        assert_eq!(found.len(), 1);
        assert_eq!((found[0].sure, found[0].note.as_deref()), (false, Some("Also used by Zed Preview")));
        assert!(find(&zed, &[], &home.env)[0].sure);
    }

    #[test]
    fn vendor_folders_are_searched_but_shared_ones_never_offered() {
        let home = TempHome::new("vendor");
        for dir in [".config/Acme/Rocket", ".config/gtk-3.0/Rocket", ".local/share/applications", ".config/Rocket Extra", ".local/share/rocket"] {
            home.dir(dir);
        }
        let mut rocket = app("Rocket", &["rocket", "Rocket", "applications", "fonts"]);
        assert_eq!(summary(&find(&rocket, &[], &home.env), &home.env), [("~/.local/share/rocket".into(), true), ("~/.config/Acme/Rocket".into(), false)]);
        // Installed in what looks like its data folder: that is the program, not data.
        rocket.programs = vec![home.env.data.join("rocket/bin/rocket")];
        assert_eq!(summary(&find(&rocket, &[], &home.env), &home.env), [("~/.config/Acme/Rocket".into(), false)]);
    }

    #[test]
    fn flatpaks_only_ever_offer_their_own_folder() {
        let home = TempHome::new("flatpak");
        home.dir(".var/app/com.x.Chat");
        home.dir(".config/Chat");
        let handle = Handle::Flatpak { id: "com.x.Chat".into(), branch: "stable".into(), system: true };
        let app = App { tokens: vec!["com.x.Chat".into(), "Chat".into()], ..blank("Chat", Source::Flatpak, handle) };
        // (the list of all applications has this one in it too)
        assert_eq!(summary(&find(&app, std::slice::from_ref(&app), &home.env), &home.env), [("~/.var/app/com.x.Chat".into(), true)]);
        let twin = App { key: "user copy".into(), ..app.clone() };
        assert!(!find(&app, &[app.clone(), twin], &home.env)[0].sure);
    }

    #[test]
    fn the_guard_refuses_roots_and_outsiders() {
        let env = Env::at(Path::new("/home/a"));
        for ok in [".config/Claude", ".cache/zed", ".var/app/x.y.Z", ".config/Acme/App", ".vscode", "snap/ghostty", ".config/autostart/x.desktop"] {
            assert!(may_trash_data(&env.home.join(ok), &env), "{ok}");
        }
        for bad in [
            "",
            ".config",
            ".local",
            ".local/share",
            ".var",
            ".var/app",
            "snap",
            "Documents",
            "Documents/x",
            ".ssh",
            ".gnupg",
            ".config/dconf",
            ".config/autostart",
            ".local/share/applications",
            ".config/../Documents",
            ".local/share/Trash",
        ] {
            assert!(!may_trash_data(&env.home.join(bad), &env), "{bad}");
        }
        for bad in ["/", "/home", "/etc/x", "/home/b/.config/x"] {
            assert!(!may_trash_data(Path::new(bad), &env), "{bad}");
        }
    }
}
