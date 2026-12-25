//! Flatpak applications, as the `flatpak` command reports them.

use crate::{
    App, Handle, Source,
    deb::mtime,
    env::Env,
    kept::{State, kept},
};
use std::{
    path::{Path, PathBuf},
    process::Command,
};

pub fn list(env: &Env) -> Vec<App> {
    let home = std::env::var_os("HOME").map(PathBuf::from).unwrap_or_default();
    let user_root = std::env::var_os("FLATPAK_USER_DIR").map(PathBuf::from).unwrap_or_else(|| home.join(".local/share/flatpak"));
    let mut partly = String::new();
    let mut ask = || {
        let columns = "--columns=application,name,version,size,installation,branch,description";
        let out = Command::new("flatpak").env("LC_ALL", "C.UTF-8").args(["list", "--app", columns]).output().ok()?;
        let text = String::from_utf8_lossy(&out.stdout).into_owned();
        if out.status.success() {
            return Some(text);
        }
        partly = text;
        None
    };
    // Flatpak touches `.changed` after everything it installs, updates or removes, for others to notice.
    let watched = |root: &Path| [root.join(".changed"), root.join("app")];
    let state = State::of(watched(Path::new("/var/lib/flatpak")).into_iter().chain(watched(&user_root)).chain(["/usr/bin/flatpak".into()]));
    // (an administrator may have added installations elsewhere)
    let text = if Path::new("/etc/flatpak/installations.d").exists() { ask() } else { kept(env, "flatpak-list", &state, ask) };
    text.unwrap_or(partly).lines().filter_map(|line| parse(line, &user_root)).collect()
}

fn parse(line: &str, user_root: &Path) -> Option<App> {
    let mut cells = line.split('\t').map(str::trim);
    let id = cells.next().filter(|id| id.contains('.'))?.to_owned();
    let mut next = || cells.next().unwrap_or("").to_owned();
    let (name, version, size, installation, branch, summary) = (next(), next(), next(), next(), next(), next());
    let system = installation != "user";
    let root = if system { PathBuf::from("/var/lib/flatpak") } else { user_root.into() };
    Some(App {
        key: format!("flatpak:{installation}:{id}:{branch}"),
        name: if name.is_empty() { id.clone() } else { name },
        summary,
        version,
        source: Source::Flatpak,
        size: parse_size(&size),
        changed: installed_at(&root.join("app").join(&id)),
        icon: None,
        launchers: Vec::new(),
        programs: Vec::new(),
        tokens: vec![id.clone()],
        command_line: false,
        // A named installation other than these two is set up by an administrator.
        locked: (!matches!(installation.as_str(), "system" | "user")).then(|| format!("It is in the “{installation}” Flatpak installation.")),
        note: None,
        scalable: false,
        scale: None,
        update: None,
        handle: Handle::Flatpak { id, branch, system },
    })
}

/// When the build in use was put into the application's folder.
fn installed_at(app: &Path) -> Option<u64> {
    let metadata = app.join("current/active/metadata").canonicalize().ok();
    metadata.and_then(|m| mtime(m.parent()?)).or_else(|| mtime(app))
}

/// `444.3 MB` (with a no-break space) in bytes.
pub(crate) fn parse_size(text: &str) -> Option<u64> {
    let split = text.find(|c: char| !c.is_ascii_digit() && c != '.')?;
    let scale = match text[split..].trim() {
        "bytes" | "byte" | "B" => 1.0,
        "kB" => 1e3,
        "MB" => 1e6,
        "GB" => 1e9,
        "TB" => 1e12,
        _ => return None,
    };
    Some((text[..split].parse::<f64>().ok()? * scale) as u64)
}

/// The ids of the Flatpak applications running now.
pub fn running() -> Vec<String> {
    let out = Command::new("flatpak").args(["ps", "--columns=application"]).output();
    out.map(|o| String::from_utf8_lossy(&o.stdout).lines().map(|l| l.trim().to_owned()).collect()).unwrap_or_default()
}

pub fn installed(id: &str, branch: &str, system: bool) -> bool {
    let scope = if system { "--system" } else { "--user" };
    Command::new("flatpak").args(["info", scope, id, branch]).output().is_ok_and(|o| o.status.success())
}

/// Which build of an application is installed.
pub fn commit(id: &str, branch: &str, system: bool) -> Option<String> {
    let scope = if system { "--system" } else { "--user" };
    let out = Command::new("flatpak").args(["info", "--show-commit", scope, id, branch]).output().ok()?;
    out.status.success().then(|| String::from_utf8_lossy(&out.stdout).trim().to_owned())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rows_become_apps() {
        let app = parse("org.blender.Blender\tBlender\t5.3\t1.2\u{a0}GB\tsystem\tstable\t3D suite", "/u".as_ref()).unwrap();
        assert_eq!((app.name.as_str(), app.size, app.summary.as_str()), ("Blender", Some(1_200_000_000), "3D suite"));
        assert!(matches!(app.handle, Handle::Flatpak { system: true, .. }) && app.locked.is_none());
        assert!(parse("a.b.C\tC\t\t5 MB\tlab\tstable\t", "/u".as_ref()).unwrap().locked.is_some());
        assert!(parse("", "/u".as_ref()).is_none());
        assert_eq!(parse_size("512 bytes"), Some(512));
        assert_eq!(parse_size(""), None);
    }

    #[test]
    fn the_date_is_that_of_the_build_in_use() {
        let app = std::env::temp_dir().join(format!("app-manager-flatpak-{}", std::process::id()));
        let build = app.join("x86_64/stable/0123abcd");
        std::fs::create_dir_all(&build).unwrap();
        std::fs::write(build.join("metadata"), "").unwrap();
        std::os::unix::fs::symlink("x86_64/stable", app.join("current")).unwrap();
        std::os::unix::fs::symlink("0123abcd", app.join("x86_64/stable/active")).unwrap();
        let at = |seconds| std::time::UNIX_EPOCH + std::time::Duration::from_secs(seconds);
        std::fs::File::open(&build).unwrap().set_modified(at(1000)).unwrap();
        std::fs::File::open(&app).unwrap().set_modified(at(2000)).unwrap();
        let with_build = installed_at(&app);
        std::fs::remove_file(app.join("current")).unwrap();
        std::fs::File::open(&app).unwrap().set_modified(at(2000)).unwrap();
        let without = installed_at(&app);
        std::fs::remove_dir_all(&app).unwrap();
        assert_eq!((with_build, without), (Some(1000), Some(2000)));
    }
}
