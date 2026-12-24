//! Puts one list together from every source, with each application in it once however many launchers it has.

use crate::{
    App, Handle, Source, appimage, deb,
    desktop::{self, Launcher},
    env::Env,
    flatpak,
    icons::Icons,
    installed::{self, Files, Installed},
    kept::{State, kept},
    leftovers, side_by_side, snap,
};
use std::{
    collections::{BTreeMap, HashMap},
    path::{Path, PathBuf},
};

/// Programs that only run something else: a launcher starting one of these is not an application of theirs.
const RUNNERS: &[&str] =
    &["sh", "bash", "dash", "python", "python3", "perl", "node", "java", "gjs", "wine", "electron", "xdg-open", "gtk-launch", "gio", "pkexec", "sudo"];

pub fn scan(env: &Env) -> Vec<App> {
    scan_with(env, || settings(env, "org.gnome.desktop.interface").remove("icon-theme").unwrap_or_default())
}

/// The same, for somebody who knows the desktop's icon theme.
pub fn scan_with(env: &Env, icon_theme: impl FnOnce() -> String + Send) -> Vec<App> {
    // Everything slow happens at once: programs to wait for, and folders and long files to read.
    std::thread::scope(|s| {
        let flatpaks = s.spawn(|| flatpak::list(env));
        let snaps = s.spawn(|| snap::list(env));
        let images = s.spawn(|| appimage::find(env));
        let icons = s.spawn(|| Icons::new(env, &icon_theme()));
        let state = installed::state(env);
        let known = Installed::kept(env);
        let files = known.is_none().then(|| s.spawn(|| Files::read(env)));
        let (shown, shadowed) = desktop::collect(env);
        let launchers: Vec<Launcher> = shown.into_iter().chain(shadowed).collect();
        let entries = side_by_side(&launchers, |launcher| Entry::new(launcher, env));
        let images = images.join().unwrap_or_default();
        let ask = paths_to_ask(&entries, &images, env);
        let installed = known.filter(|known| known.knows(&ask)).unwrap_or_else(|| {
            let files = files.and_then(|files| files.join().ok()).unwrap_or_else(|| Files::read(env));
            Installed::new(env, &state, files, &ask)
        });
        let mut sorter = Sorter { env, installed: &installed, apps: BTreeMap::new(), named: HashMap::new() };
        for app in flatpaks.join().unwrap_or_default().into_iter().chain(snaps.join().unwrap_or_default()) {
            sorter.apps.insert(app.key.clone(), app);
        }
        for entry in &entries {
            sorter.place(entry);
        }
        for image in images {
            sorter.place_image(&image);
        }
        for package in &installed.commands {
            let key = format!("deb:{package}");
            if !sorter.apps.contains_key(&key) {
                let mut app = sorter.debian(package);
                app.command_line = true;
                sorter.apps.insert(key, app);
            }
        }
        let Sorter { apps, named, .. } = sorter;
        finish(apps, &named, &icons.join().unwrap(), env)
    })
}

/// A launcher and the program behind it, which takes some looking.
struct Entry<'a> {
    launcher: &'a Launcher,
    program: Option<PathBuf>,
    /// The program with links followed.
    real: Option<PathBuf>,
}

impl<'a> Entry<'a> {
    fn new(launcher: &'a Launcher, env: &Env) -> Self {
        let program = launcher.program(env);
        let real = program.as_ref().and_then(|p| p.canonicalize().ok());
        Self { launcher, program, real }
    }
}

/// The paths whose owners tell which package a launcher belongs to.
fn paths_to_ask(entries: &[Entry], images: &[PathBuf], env: &Env) -> Vec<PathBuf> {
    let mut ask: Vec<PathBuf> = images.to_vec();
    for entry in entries {
        ask.push(entry.launcher.origin().into());
        ask.extend(entry.real.iter().chain(&entry.program).cloned());
    }
    let twins: Vec<PathBuf> = ask.iter().filter_map(|p| installed::twin(p)).collect();
    ask.extend(twins);
    ask.retain(|p| !p.starts_with(&env.home));
    ask.sort();
    ask.dedup();
    ask
}

/// Fills in what depends on everything being in its place: names, icons and sizes.
fn finish(mut apps: BTreeMap<String, App>, named: &HashMap<String, &Launcher>, icons: &Icons, env: &Env) -> Vec<App> {
    for (key, app) in &mut apps {
        if let Some(launcher) = named.get(key) {
            app.scale = launcher.scale.filter(|_| app.scalable);
            let from_launcher = app.source != Source::Flatpak && app.source != Source::Snap;
            if from_launcher || app.name.is_empty() {
                app.name = launcher.name.clone();
            }
            if app.summary.is_empty() || (from_launcher && !launcher.comment.is_empty()) {
                app.summary = launcher.comment.clone();
            }
            app.icon = icons.find(&launcher.icon);
        }
        if app.summary.eq_ignore_ascii_case(&app.name) {
            app.summary.clear();
        }
        if app.icon.is_none() {
            app.icon = app.tokens.iter().find_map(|t| icons.find(t));
        }
        app.tokens.push(app.name.clone());
        // `Cisco Packet Tracer 9.0.1` keeps its data where `Cisco Packet Tracer` does.
        let unversioned = app.name.trim_end_matches(|c: char| c.is_ascii_digit() || c == '.').trim_end();
        app.tokens.extend((unversioned.len() > 3 && app.name[unversioned.len()..].starts_with(' ')).then(|| unversioned.to_owned()));
        app.tokens.retain(|t| t.len() > 1);
        app.tokens.sort();
        app.tokens.dedup();
    }
    icons.keep(env);
    // An application only something else starts (no launcher in the menu, not a command) is not one the user knows about.
    let mut apps: Vec<App> = apps.into_values().filter(|a| !a.name.is_empty()).collect();
    apps.sort_by_cached_key(|a| (a.name.to_lowercase(), a.source, a.key.clone()));
    std::thread::scope(|s| {
        for app in apps.iter_mut().filter(|a| a.size.is_none()) {
            let size = &mut app.size;
            if let Handle::Manual { files } = &app.handle
                && !files.is_empty()
            {
                s.spawn(move || *size = Some(files.iter().map(|f| leftovers::disk_usage(f)).sum()));
            }
        }
    });
    apps
}

/// The settings in a GNOME schema, without the quotes.
pub fn settings(env: &Env, schema: &str) -> HashMap<String, String> {
    let ask = || {
        let out = std::process::Command::new("gsettings").args(["list-recursively", schema]).output().ok().filter(|o| o.status.success())?;
        Some(String::from_utf8_lossy(&out.stdout).into_owned())
    };
    // What the user chose, what an administrator did, and what applies when neither did. Each is put in the place of the one before.
    let own = [env.config.join("dconf/user"), "/etc/dconf/db".into(), "/etc/dconf/profile".into()];
    let defaults = env.data_dirs.iter().map(|dir| dir.join("glib-2.0/schemas/gschemas.compiled"));
    let mut state = State::of(own.into_iter().chain(defaults));
    for name in ["XDG_CURRENT_DESKTOP", "GSETTINGS_BACKEND", "GSETTINGS_SCHEMA_DIR", "DCONF_PROFILE"] {
        state = state.and(format!("{:?}", std::env::var_os(name)));
    }
    let read = |line: &str| {
        let (key, value) = line.strip_prefix(schema)?.trim_start().split_once(' ')?;
        Some((key.to_owned(), value.trim().trim_matches('\'').to_owned()))
    };
    kept(env, &format!("settings-{schema}"), &state, ask).unwrap_or_default().lines().filter_map(read).collect()
}

struct Sorter<'a> {
    env: &'a Env,
    installed: &'a Installed,
    apps: BTreeMap<String, App>,
    /// The launcher each application is named after.
    named: HashMap<String, &'a Launcher>,
}

impl<'a> Sorter<'a> {
    fn place(&mut self, entry: &Entry<'a>) {
        let Some(key) = self.belongs_to(entry) else { return };
        let launcher = entry.launcher;
        let Some(app) = self.apps.get_mut(&key) else { return };
        if !app.launchers.contains(&launcher.path) {
            app.launchers.push(launcher.path.clone());
        }
        app.scalable |= launcher.visible && !launcher.terminal && entry.program.is_some();
        // Flatpak and Snap already told us all there is to know about names.
        if !matches!(app.source, Source::Flatpak) {
            app.tokens.push(launcher.id.trim_start_matches(&format!("{}_", app.identifier())).to_owned());
            app.tokens.extend((!launcher.wm_class.is_empty()).then(|| launcher.wm_class.clone()));
            if let Some(program) = &entry.program {
                let stem = if appimage::named_like_one(program) { program.file_stem() } else { program.file_name() };
                app.tokens.extend(stem.map(|s| s.to_string_lossy().into_owned()).filter(|s| !RUNNERS.contains(&s.as_str())));
                app.programs.extend(entry.real.as_deref().and_then(running_from));
            }
        }
        let better = |old: &&Launcher| {
            let rank = |l: &Launcher| (l.visible, launcher_fits(l, &key), std::cmp::Reverse(l.name.len()));
            rank(launcher) > rank(old)
        };
        if self.named.get(&key).is_none_or(better) {
            self.named.insert(key, launcher);
        }
    }

    /// The application `launcher` starts, added to the list if this is the first time it is seen.
    fn belongs_to(&mut self, entry: &Entry) -> Option<String> {
        let Entry { launcher, program, real } = entry;
        let command = launcher.command();
        let flatpak_run = command.first().is_some_and(|c| c.ends_with("flatpak")) && command.get(1).is_some_and(|c| c == "run");
        let flatpak_id = launcher.flatpak.clone().or_else(|| flatpak_run.then(|| command[2..].iter().find(|w| !w.starts_with('-')).cloned())?);
        if let Some(id) = flatpak_id {
            // (the user's own installation comes first, as it does in the menu)
            let of = |scope: &str| self.apps.keys().find(|k| k.starts_with(&format!("flatpak:{scope}:{id}:"))).cloned();
            return of("user").or_else(|| of("system")).or_else(|| self.manual(entry));
        }
        if let Some(name) = &launcher.snap {
            return Some(format!("snap:{name}")).filter(|k| self.apps.contains_key(k));
        }
        let package = self.installed.owner(launcher.origin()).or_else(|| {
            let owner = real.as_ref().and_then(|p| self.installed.owner(p)).or_else(|| program.as_ref().and_then(|p| self.installed.owner(p)))?;
            let name = program.as_ref()?.file_name()?.to_string_lossy();
            // `steam steam://rungameid/1` is a game, not Steam; `brave --app-id=…` is a web page, not Brave.
            let borrows = |w: &String| w.contains("://") || w.starts_with('/') || w.starts_with("--app=") || w.starts_with("--app-id");
            let only_uses = RUNNERS.contains(&name.as_ref()) || command[1..].iter().any(borrows);
            (!only_uses).then_some(owner)
        });
        if let Some(package) = package.cloned() {
            let key = format!("deb:{package}");
            if !self.apps.contains_key(&key) {
                if !launcher.visible {
                    return None;
                }
                let app = self.debian(&package);
                self.apps.insert(key.clone(), app);
            }
            return Some(key);
        }
        if let Some(file) = real.as_ref().filter(|p| appimage::named_like_one(p) && appimage::is_appimage(p)) {
            return Some(self.add_image(file));
        }
        self.manual(entry)
    }

    fn blank(source: Source, key: String, handle: Handle) -> App {
        App {
            key,
            name: String::new(),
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

    fn debian(&self, package: &str) -> App {
        let facts = self.installed.facts(package);
        App {
            name: package.into(),
            summary: facts.summary.clone(),
            version: facts.version.clone(),
            size: Some(facts.size),
            changed: facts.changed,
            tokens: vec![package.into()],
            locked: facts.locked.clone(),
            ..Self::blank(Source::Debian, format!("deb:{package}"), Handle::Debian { package: package.into() })
        }
    }

    fn place_image(&mut self, file: &Path) {
        // One that a package installed is that package's program.
        if self.installed.owner(file).is_none() {
            self.add_image(file);
        }
    }

    fn add_image(&mut self, file: &Path) -> String {
        let key = format!("appimage:{}", file.display());
        let env = self.env;
        self.apps.entry(key.clone()).or_insert_with(|| App {
            name: appimage::name_of(file),
            size: Some(leftovers::disk_usage(file)),
            changed: deb::mtime(file),
            locked: outside(file, env),
            ..Self::blank(Source::AppImage, key.clone(), Handle::AppImage { file: file.into() })
        });
        key
    }

    /// A program unpacked by hand, or a launcher with nothing behind it.
    fn manual(&mut self, entry: &Entry) -> Option<String> {
        let Entry { launcher, program, real } = entry;
        let mut files = Vec::new();
        let mut note = None;
        let mut locked = None;
        match program {
            None => {
                note = Some("Its program is gone. Only the launcher is left.".to_owned());
                // (and the link to it, if that is what stopped working)
                let link = launcher.command().first().map(PathBuf::from);
                files.extend(link.filter(|l| l.is_symlink() && l.parent() == Some(&self.env.home.join(".local/bin"))));
            }
            Some(program) => match real.as_deref().and_then(|real| program_files(program, real, launcher, self.env)) {
                Some(found) => {
                    locked = found.iter().find_map(|f| outside(f, self.env));
                    files = found;
                }
                None => note = Some(format!("A shortcut. Only the launcher is removed; {} stays.", self.env.tilde(program))),
            },
        }
        let key = files.first().map_or_else(|| format!("manual:{}", launcher.id), |f| format!("manual:{}", f.display()));
        if !self.apps.contains_key(&key) {
            if !launcher.visible {
                return None;
            }
            let changed = files.first().or(Some(&launcher.path)).and_then(|p| deb::mtime(p));
            let app = App { changed, note, locked, ..Self::blank(Source::Manual, key.clone(), Handle::Manual { files }) };
            self.apps.insert(key.clone(), app);
        }
        Some(key)
    }
}

fn launcher_fits(launcher: &Launcher, key: &str) -> bool {
    let id = key.rsplit([':', '/']).next().unwrap_or(key);
    leftovers::normal(&launcher.id).contains(&leftovers::normal(id))
}

/// Only what lies in the home folder is the user's to delete.
fn outside(path: &Path, env: &Env) -> Option<String> {
    (!path.starts_with(&env.home)).then(|| format!("{} belongs to the system administrator, and no package manager knows it.", path.display()))
}

/// Where a process of this program would have been started from.
fn running_from(real: &Path) -> Option<PathBuf> {
    let parent = real.parent()?;
    let own_folder = real.starts_with("/opt") || real.starts_with("/usr/lib") || real.starts_with("/usr/share");
    // `/opt/Foo/bin/foo` runs helpers from all over `/opt/Foo`; a program in `/usr/bin` stands alone.
    Some(if own_folder && parent.components().count() > 3 {
        real.components().take(4).collect()
    } else if own_folder {
        parent.into()
    } else {
        real.into()
    })
    .filter(|p: &PathBuf| !RUNNERS.iter().any(|r| p.file_name().is_some_and(|n| n.to_string_lossy().starts_with(r))))
}

/// The files that make up a program installed by hand, or `None` when it is only borrowed from somewhere the user works.
fn program_files(program: &Path, real: &Path, launcher: &Launcher, env: &Env) -> Option<Vec<PathBuf>> {
    let name = program.file_name()?.to_string_lossy().into_owned();
    if RUNNERS.contains(&name.as_str()) {
        return None;
    }
    let names: Vec<String> = [name.as_str(), &launcher.id, &launcher.name, &launcher.wm_class, launcher.id.rsplit('.').next().unwrap_or("")]
        .iter()
        .map(|n| leftovers::normal(n))
        .filter(|n| n.len() > 2)
        .collect();
    let home = &env.home;
    let containers = [
        env.data.clone(),
        home.join(".local/opt"),
        home.join(".local/lib"),
        home.join(".local"),
        home.join("Applications"),
        home.join("Apps"),
        home.join("opt"),
        home.clone(),
        "/opt".into(),
    ];
    for container in &containers {
        let Ok(rest) = real.strip_prefix(container) else { continue };
        let mut parts = rest.components();
        let (Some(first), Some(_)) = (parts.next(), parts.next()) else { continue };
        let first = first.as_os_str().to_string_lossy().into_owned();
        let folder = leftovers::normal(first.strip_suffix(".app").unwrap_or(&first));
        // The folder has to be named after the program: `~/zed.app/bin/zed` is one, `~/Projects/tool/run.sh` is not.
        if folder.len() > 2 && names.iter().any(|n| *n == folder || n.starts_with(&folder) || folder.starts_with(n.as_str())) {
            let mut files = vec![container.join(first)];
            if program.is_symlink() && program.starts_with(home) && !program.starts_with(&files[0]) {
                files.push(program.into());
            }
            return Some(files);
        }
    }
    if !program.starts_with(home) {
        return if program.starts_with("/opt") || program.starts_with("/usr/local") { Some(vec![program.into()]) } else { None };
    }
    // A single file, in a folder meant for programs. If it is a link, only the link: its target is somebody's work.
    let bins = [home.join(".local/bin"), home.join("bin"), home.join("Applications"), home.join("Apps")];
    bins.iter().any(|b| program.parent() == Some(b)).then(|| vec![program.into()])
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testing::TempHome;
    use std::os::unix::fs::symlink;

    fn launcher(home: &TempHome, id: &str, name: &str, exec: &str) {
        let text = format!("[Desktop Entry]\nType=Application\nName={name}\nExec={exec}\n");
        home.file(&format!(".local/share/applications/{id}.desktop"), text.as_bytes());
    }

    /// The scan of a made-up home. Flatpaks and snaps of the machine running the test are left out.
    fn scanned(home: &TempHome) -> Vec<App> {
        scan(&home.env).into_iter().filter(|a| matches!(a.source, Source::AppImage | Source::Manual)).collect()
    }

    fn get<'a>(apps: &'a [App], name: &str) -> &'a App {
        apps.iter().find(|a| a.name == name).unwrap_or_else(|| panic!("{name} not in {:?}", apps.iter().map(|a| &a.name).collect::<Vec<_>>()))
    }

    #[test]
    fn hand_installed_programs_are_told_from_projects_and_shortcuts() {
        let home = TempHome::new("manual");
        let h = home.env.home.display().to_string();
        home.file(".local/zed.app/bin/zed", b"x");
        launcher(&home, "dev.zed.Zed", "Zed", &format!("{h}/.local/zed.app/bin/zed %U"));
        home.file("Desktop/Dev/tool/launch.sh", b"x");
        home.dir(".local/bin");
        symlink(home.env.home.join("Desktop/Dev/tool/launch.sh"), home.env.home.join(".local/bin/hc")).unwrap();
        launcher(&home, "hc", "Handwriting", &format!("{h}/.local/bin/hc %U"));
        home.file("Desktop/Dev/other/run.sh", b"x");
        launcher(&home, "other", "Other", &format!("{h}/Desktop/Dev/other/run.sh"));
        launcher(&home, "gone", "Gone", "/nowhere/gone");
        home.file("albiononline/Albion-Online", b"x");
        launcher(&home, "albion_1", "Albion Online", &format!("/usr/bin/env A=1 \"{h}/albiononline/Albion-Online\""));

        let apps = scanned(&home);
        let files = |name: &str| match &get(&apps, name).handle {
            Handle::Manual { files } => files.iter().map(|f| home.env.tilde(f)).collect::<Vec<_>>(),
            other => panic!("{other:?}"),
        };
        assert_eq!(files("Zed"), ["~/.local/zed.app"]);
        assert_eq!(files("Handwriting"), ["~/.local/bin/hc"], "the link, never the project behind it");
        assert_eq!(files("Other"), [] as [&str; 0]);
        assert!(get(&apps, "Other").note.as_ref().unwrap().contains("stays"));
        assert!(get(&apps, "Gone").note.as_ref().unwrap().contains("gone"));
        assert_eq!(files("Albion Online"), ["~/albiononline"]);
    }

    #[test]
    fn an_appimage_and_its_launchers_are_one_app() {
        let home = TempHome::new("appimage");
        let file = home.file("AppImages/pen.appimage", b"\x7fELF\x02\x01\x01\0AI\x02rest");
        home.file("Downloads/Half.AppImage", b"<html>");
        home.file("Downloads/Tool-1.0-x86_64.AppImage", b"\x7fELF\x02\x01\x01\0AI\x02rest");
        launcher(&home, "pen", "Pen", &format!("env DESKTOPINTEGRATION=1 {} --no-sandbox %U", file.display()));
        launcher(&home, "pen-url", "Pen links", &format!("{} %u", file.display()));
        let apps = scanned(&home);
        assert_eq!(apps.iter().map(|a| a.name.as_str()).collect::<Vec<_>>(), ["Pen", "Tool"]);
        assert_eq!(get(&apps, "Pen").launchers.len(), 2);
        assert!(get(&apps, "Pen").locked.is_none());
    }
}
