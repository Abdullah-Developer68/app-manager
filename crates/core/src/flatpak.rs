//! Flatpak applications, as the `flatpak` command reports them.

use crate::{App, Handle, Source, deb::mtime};
use std::{path::PathBuf, process::Command};

pub fn list() -> Vec<App> {
    let columns = "--columns=application,name,version,size,installation,branch,description";
    let Ok(out) = Command::new("flatpak").env("LC_ALL", "C.UTF-8").args(["list", "--app", columns]).output() else { return Vec::new() };
    let home = std::env::var_os("HOME").map(PathBuf::from).unwrap_or_default();
    let user_root = std::env::var_os("FLATPAK_USER_DIR").map(PathBuf::from).unwrap_or_else(|| home.join(".local/share/flatpak"));
    String::from_utf8_lossy(&out.stdout).lines().filter_map(|line| parse(line, &user_root)).collect()
}

fn parse(line: &str, user_root: &std::path::Path) -> Option<App> {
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
        changed: mtime(&root.join("app").join(&id).join("current/active/metadata").canonicalize().unwrap_or_default().join(".."))
            .or_else(|| mtime(&root.join("app").join(&id))),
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
}
