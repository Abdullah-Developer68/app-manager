//! A display scale of its own for one application.
//!
//! The choice lives in the application's launcher and nowhere else: each `Exec` line is led by a small script, which hands the command to
//! `app-manager-scale`. A launcher in the home folder is changed in place. One that belongs to a package is copied there first, where
//! the desktop prefers it; the copy remembers its original, so it can follow updates and go away again.

use crate::{App, desktop, env::Env};
use anyhow::{Context, Result, bail};
use std::{
    fmt,
    os::unix::fs::PermissionsExt,
    path::{Path, PathBuf},
    str::FromStr,
};

/// The program that starts an application at its own scale.
pub const RUNNER: &str = "/usr/libexec/app-manager-scale";
/// What can be chosen, in percent.
pub const CHOICES: [u16; 5] = [100, 125, 150, 175, 200];

const SCRIPT: &str = "app-manager/scaled";
const ORIGINAL: &str = "X-AppManager-Original";
/// Where `DBusActivatable=true` goes meanwhile: it makes the desktop skip the `Exec` line.
const ACTIVATABLE: &str = "X-AppManager-DBusActivatable";

/// What changes its scale while the application runs.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Default)]
pub enum Reach {
    /// Only the application, in a display layer of its own.
    #[default]
    App,
    /// The whole screen, until the application closes.
    Screen,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Scale {
    pub percent: u16,
    pub reach: Reach,
}

impl fmt::Display for Reach {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        f.write_str(match self {
            Reach::App => "app",
            Reach::Screen => "screen",
        })
    }
}

impl FromStr for Reach {
    type Err = anyhow::Error;

    fn from_str(word: &str) -> Result<Self> {
        match word {
            "app" => Ok(Reach::App),
            "screen" => Ok(Reach::Screen),
            _ => bail!("“{word}” is neither app nor screen"),
        }
    }
}

impl Scale {
    /// Reads the two words that stand for it on a command line.
    pub fn from_words(percent: &str, reach: &str) -> Result<Self> {
        let percent = percent.parse().ok().filter(|p| (100..=400).contains(p)).with_context(|| format!("“{percent}” is not a scale"))?;
        Ok(Self { percent, reach: reach.parse()? })
    }

    pub fn factor(self) -> f64 {
        f64::from(self.percent) / 100.0
    }
}

/// Takes the lead off a command, given as words: the scale it asks for, and how many words that took.
pub fn lead(words: &[String]) -> Option<(Scale, usize)> {
    let [script, percent, reach, dashes, ..] = words else { return None };
    let ours = Path::new(script).ends_with(SCRIPT) && dashes == "--";
    ours.then(|| Scale::from_words(percent, reach).ok())?.map(|scale| (scale, 4))
}

/// Runs the application at its scale, or as usual once App Manager is no longer installed.
fn script() -> String {
    format!(
        "#!/bin/sh\n\
         # Written by App Manager, for the launchers of apps with their own display scale.\n\
         # It starts them as usual once App Manager is no longer installed.\n\
         [ -x {RUNNER} ] && exec {RUNNER} \"$@\"\n\
         while [ \"$1\" != -- ]; do shift; done\n\
         shift\n\
         exec \"$@\"\n"
    )
}

fn write_script(env: &Env) -> Result<()> {
    let path = env.data.join(SCRIPT);
    if std::fs::read_to_string(&path).ok().as_deref() == Some(&script()) { Ok(()) } else { write(&path, &script(), Some(0o755)) }
}

/// A path as it has to be written in an `Exec` line.
fn quoted(path: &Path) -> String {
    let text = path.display().to_string();
    if text.chars().all(|c| c.is_alphanumeric() || "/._-+@:,".contains(c)) {
        return text;
    }
    // Quoting rules first, then those of any value in the file: a backslash is doubled twice.
    let mut out = String::from("\"");
    for c in text.chars() {
        match c {
            '\\' => out.push_str("\\\\\\\\"),
            '"' | '`' | '$' => out.extend(['\\', '\\', c]),
            '%' => out.push_str("%%"),
            c => out.push(c),
        }
    }
    out + "\""
}

/// The rest of an `Exec` value after the lead, if there is one.
fn without_lead(value: &str) -> &str {
    match value.find(SCRIPT).filter(|at| value[..*at].chars().all(|c| !c.is_whitespace()) || value.starts_with('"')) {
        Some(at) => value[at..].split_once(" -- ").map_or(value, |(_, rest)| rest),
        None => value,
    }
}

/// `text` with `scale` in every `Exec` line, or without any. `original` is where a copy came from.
fn rewrite(text: &str, scale: Option<Scale>, original: Option<&Path>, env: &Env) -> String {
    let mut out = String::with_capacity(text.len() + 256);
    let mut noted = false;
    for line in text.split_inclusive('\n') {
        let bare = line.trim_end_matches(['\n', '\r']);
        let end = &line[bare.len()..];
        let (key, value) = bare.split_once('=').map_or((bare, ""), |(k, v)| (k.trim(), v.trim_start()));
        match key {
            "Exec" if !value.is_empty() => {
                let command = without_lead(value);
                match scale {
                    Some(Scale { percent, reach }) => {
                        out.push_str(&format!("Exec={} {percent} {reach} -- {command}{end}", quoted(&env.data.join(SCRIPT))));
                    }
                    None if command == value => out.push_str(line),
                    None => out.push_str(&format!("Exec={command}{end}")),
                }
            }
            "DBusActivatable" if scale.is_some() => out.push_str(&format!("{ACTIVATABLE}={value}{end}")),
            ACTIVATABLE if scale.is_none() => out.push_str(&format!("DBusActivatable={value}{end}")),
            _ => out.push_str(line),
        }
        if let Some(original) = original.filter(|_| !noted && bare.trim() == "[Desktop Entry]") {
            noted = true;
            out.push_str(&format!("{ORIGINAL}={}\n", original.display()));
        }
    }
    out
}

fn original_of(text: &str) -> Option<PathBuf> {
    text.lines().find_map(|l| l.strip_prefix(ORIGINAL)?.trim_start().strip_prefix('=')).map(|p| PathBuf::from(p.trim()))
}

/// Writes all of a file or nothing, keeping its permissions.
fn write(path: &Path, text: &str, mode: Option<u32>) -> Result<()> {
    // (a launcher that is a link stays one)
    let path = &path.canonicalize().unwrap_or_else(|_| path.into());
    let folder = path.parent().context("no folder")?;
    std::fs::create_dir_all(folder)?;
    let mode = mode.or_else(|| Some(std::fs::metadata(path).ok()?.permissions().mode()));
    let new = folder.join(format!(".{}.{}", path.file_name().unwrap_or_default().to_string_lossy(), std::process::id()));
    let done = std::fs::write(&new, text)
        .and_then(|_| mode.map_or(Ok(()), |m| std::fs::set_permissions(&new, PermissionsExt::from_mode(m))))
        .and_then(|_| std::fs::rename(&new, path));
    if done.is_err() {
        let _ = std::fs::remove_file(&new);
    }
    done.with_context(|| format!("Could not write {}", path.display()))
}

/// The launchers of `app` the desktop uses, without those that another application's launcher of the same name hides.
fn in_use(app: &App, env: &Env) -> Vec<(PathBuf, PathBuf)> {
    let mut found: Vec<(PathBuf, PathBuf)> = Vec::new();
    for path in &app.launchers {
        let Some(name) = env.data_dirs.iter().find_map(|d| path.strip_prefix(d.join("applications")).ok()) else { continue };
        let Some(first) = env.data_dirs.iter().map(|d| d.join("applications").join(name)).find(|p| p.exists()) else { continue };
        // (a copy made since the applications were listed is not among them yet)
        let ours = || std::fs::read_to_string(&first).ok().and_then(|text| original_of(&text)).is_some_and(|o| o == *path);
        if (first == *path || ours()) && !found.iter().any(|(p, _)| *p == first) {
            found.push((first, name.into()));
        }
    }
    found
}

/// Gives `app` a scale of its own, or takes it away again. It counts from the next time the application starts.
pub fn set(app: &App, scale: Option<Scale>, env: &Env) -> Result<()> {
    let launchers = in_use(app, env);
    if launchers.is_empty() {
        bail!("{} has no launcher that could hold its scale.", app.name);
    }
    if scale.is_some() {
        write_script(env)?;
    }
    let home = env.data.join("applications");
    for (path, name) in launchers {
        let text = std::fs::read_to_string(&path).with_context(|| format!("Could not read {}", path.display()))?;
        let copied_from = original_of(&text);
        if !path.starts_with(&home) {
            if scale.is_some() {
                write(&home.join(name), &rewrite(&text, scale, Some(&path), env), Some(0o644))?;
            }
        } else if let Some(original) = copied_from {
            match (scale, std::fs::read_to_string(&original)) {
                (Some(_), Ok(now)) => write(&path, &rewrite(&now, scale, Some(&original), env), None)?,
                (Some(_), Err(_)) => write(&path, &rewrite(&text, scale, None, env), None)?,
                (None, _) => std::fs::remove_file(&path).with_context(|| format!("Could not remove {}", path.display()))?,
            }
        } else {
            let new = rewrite(&text, scale, None, env);
            if new != text {
                write(&path, &new, None)?;
            }
        }
    }
    Ok(())
}

/// Changes the text of the launchers in the home folder with `change`, after writing the script they may then need.
pub(crate) fn take_over(env: &Env, change: &dyn Fn(&str) -> Option<String>) -> Result<()> {
    write_script(env)?;
    for path in desktop::files(&env.data.join("applications")) {
        if let Some(new) = std::fs::read_to_string(&path).ok().and_then(|text| change(&text)) {
            write(&path, &new, None)?;
        }
    }
    Ok(())
}

/// Brings one copied launcher in line with its original. Says whether anything changed.
pub fn refresh(path: &Path, env: &Env) -> Result<bool> {
    let text = std::fs::read_to_string(path)?;
    let Some(original) = original_of(&text) else { return Ok(false) };
    if !path.starts_with(env.data.join("applications")) {
        return Ok(false);
    }
    let Ok(now) = std::fs::read_to_string(&original) else {
        // Its application is gone. (A folder that cannot be seen at all, such as an unmounted disk, says nothing.)
        let gone = !original.exists() && original.parent().is_some_and(Path::exists);
        if gone {
            std::fs::remove_file(path)?;
        }
        return Ok(gone);
    };
    let scale = desktop::parse(path, &text, "").and_then(|l| l.scale);
    let new = rewrite(&now, scale, Some(&original), env);
    if new == text {
        return Ok(false);
    }
    write(path, &new, None)?;
    Ok(true)
}

/// Brings all copied launchers in line with their originals: applications get updated and removed without App Manager, too.
pub fn refresh_all(env: &Env) -> bool {
    let files = desktop::files(&env.data.join("applications"));
    files.iter().fold(false, |any, path| refresh(path, env).unwrap_or(false) | any)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        Handle, Source,
        testing::{TempHome, blank},
    };

    const HUNDRED: Scale = Scale { percent: 100, reach: Reach::App };
    const SYSTEM: &str = "[Desktop Entry]\nType=Application\nName=Draw\nDBusActivatable=true\nExec=draw --new \"%F\"\nActions=blank;\n\n\
                          [Desktop Action blank]\nName=Blank\nExec=env A=1 draw --blank\n";

    /// A home, a system folder next to it, and an application with a launcher in one of them.
    fn with(name: &str, file: &str, text: &str) -> (TempHome, App, PathBuf) {
        let mut home = TempHome::new(name);
        home.env.data_dirs.push(home.env.home.join("usr/share"));
        let path = home.file(file, text.as_bytes());
        let mut app = blank("Draw", Source::Manual, Handle::Manual { files: vec![] });
        app.launchers.push(path.clone());
        (home, app, path)
    }

    fn read(path: &Path) -> desktop::Launcher {
        desktop::parse(path, &std::fs::read_to_string(path).unwrap(), "").unwrap()
    }

    #[test]
    fn a_launcher_in_the_home_folder_is_changed_in_place_and_back() {
        let text = "[Desktop Entry]\r\nType=Application\nName=Albion\nExec = /usr/bin/env GDK_DPI_SCALE=0.50 \"/home/a b/Albion-Online\" %U\nPath=/home/a b";
        let (home, app, path) = with("scale-home", ".local/share/applications/albion.desktop", text);
        let before = read(&path);
        set(&app, Some(HUNDRED), &home.env).unwrap();
        let after = read(&path);
        assert_eq!((after.scale, &after.exec), (Some(HUNDRED), &before.exec), "the command itself reads as before");
        set(&app, Some(Scale { percent: 150, reach: Reach::Screen }), &home.env).unwrap();
        let text = std::fs::read_to_string(&path).unwrap();
        assert_eq!(text.matches("app-manager/scaled").count(), 1, "{text}");
        assert!(text.contains("scaled 150 screen -- /usr/bin/env GDK_DPI_SCALE=0.50 \"/home/a b/Albion-Online\" %U\n"), "{text}");
        let script = home.env.data.join(SCRIPT);
        assert_eq!(std::fs::metadata(script).unwrap().permissions().mode() & 0o777, 0o755);
        set(&app, None, &home.env).unwrap();
        let after = std::fs::read_to_string(&path).unwrap();
        assert_eq!(
            after,
            "[Desktop Entry]\r\nType=Application\nName=Albion\nExec=/usr/bin/env GDK_DPI_SCALE=0.50 \"/home/a b/Albion-Online\" %U\nPath=/home/a b"
        );
    }

    #[test]
    fn a_system_launcher_is_copied_and_the_copy_follows_it() {
        let (home, mut app, system) = with("scale-system", "usr/share/applications/org.draw.desktop", SYSTEM);
        let env = &home.env;
        let copy = env.data.join("applications/org.draw.desktop");
        set(&app, Some(HUNDRED), env).unwrap();
        assert_eq!(std::fs::read_to_string(&system).unwrap(), SYSTEM, "the original is left alone");
        let text = std::fs::read_to_string(&copy).unwrap();
        assert_eq!(text.matches("scaled 100 app -- ").count(), 2, "actions too: {text}");
        assert!(!text.contains("\nDBusActivatable=true"), "{text}");
        assert_eq!((read(&copy).scale, read(&copy).original), (Some(HUNDRED), Some(system.clone())));

        // Chosen again before the applications were listed anew.
        let other = Scale { percent: 150, reach: Reach::Screen };
        set(&app, Some(other), env).unwrap();
        assert_eq!((read(&copy).scale, read(&copy).original), (Some(other), Some(system.clone())));
        set(&app, Some(HUNDRED), env).unwrap();

        app.launchers.insert(0, copy.clone());
        assert!(!refresh_all(env), "nothing to do");
        std::fs::write(&system, SYSTEM.replace("draw --new", "draw2 --new")).unwrap();
        assert!(refresh_all(env));
        assert_eq!((read(&copy).scale, read(&copy).exec[0].as_str()), (Some(HUNDRED), "draw2"));

        set(&app, None, env).unwrap();
        assert!(!copy.exists() && system.exists());
        set(&App { launchers: vec![system.clone()], ..app }, Some(HUNDRED), env).unwrap();
        std::fs::remove_file(&system).unwrap();
        assert!(refresh_all(env) && !copy.exists(), "it goes with its application");
    }

    #[test]
    fn a_scaled_application_is_still_the_same_one_and_its_copy_goes_with_it() {
        let (home, _, system) = with("scale-scan", "usr/share/applications/org.draw.desktop", &SYSTEM.replace("Exec=draw", "Exec=/opt/draw/draw"));
        let env = &home.env;
        let program = home.file(".local/bin/draw", b"#!/bin/sh\n");
        std::fs::set_permissions(&program, PermissionsExt::from_mode(0o755)).unwrap();
        let text = std::fs::read_to_string(&system).unwrap().replace("/opt/draw/draw", &program.display().to_string());
        std::fs::write(&system, text).unwrap();
        let find = || crate::scan::scan(env).into_iter().find(|a| a.name == "Draw").unwrap();
        let before = find();
        assert!(before.scalable && before.scale.is_none());
        set(&before, Some(HUNDRED), env).unwrap();
        let after = find();
        let copy = env.data.join("applications/org.draw.desktop");
        assert_eq!((&after.key, after.source, after.scale), (&before.key, before.source, Some(HUNDRED)));
        assert!(after.launchers.contains(&copy), "{:?}", after.launchers);
        assert!(crate::plan::make(&after, std::slice::from_ref(&after), env).unwrap().files.contains(&copy));
        set(&after, None, env).unwrap();
        assert_eq!((find().scale, copy.exists()), (None, false));
    }

    #[test]
    fn a_launcher_of_the_same_name_in_the_home_folder_wins() {
        let (home, mut app, system) = with("scale-both", "usr/share/applications/draw.desktop", SYSTEM);
        let own = home.file(".local/share/applications/draw.desktop", b"[Desktop Entry]\nType=Application\nName=Draw\nExec=draw --mine\n");
        app.launchers.push(own.clone());
        set(&app, Some(HUNDRED), &home.env).unwrap();
        assert_eq!((read(&own).scale, read(&own).exec, read(&own).original), (Some(HUNDRED), vec!["draw".into(), "--mine".into()], None));
        assert_eq!(std::fs::read_to_string(&system).unwrap(), SYSTEM);
        set(&app, None, &home.env).unwrap();
        assert!(own.exists());
    }

    #[test]
    fn a_home_folder_with_odd_characters_is_quoted() {
        let mut home = TempHome::new("scale-odd");
        home.env.data = home.env.home.join("my data \"$1\"");
        let text = rewrite("Exec=draw %U\n", Some(HUNDRED), None, &home.env);
        let words = desktop::parse(Path::new("/a/x.desktop"), &format!("[Desktop Entry]\nType=Application\nName=X\n{text}"), "").unwrap();
        assert_eq!((words.scale, words.exec), (Some(HUNDRED), vec!["draw".to_owned()]), "{text}");
        assert_eq!(rewrite(&text, None, None, &home.env), "Exec=draw %U\n");
    }

    #[test]
    fn only_our_lead_is_taken_off() {
        let words = |s: &str| s.split(' ').map(str::to_owned).collect::<Vec<_>>();
        assert_eq!(lead(&words("/h/.local/share/app-manager/scaled 125 screen -- draw")), Some((Scale { percent: 125, reach: Reach::Screen }, 4)));
        for other in ["draw 125 screen -- x", "/h/app-manager/scaled 5 app -- x", "/h/app-manager/scaled 100 all -- x", "draw"] {
            assert_eq!(lead(&words(other)), None, "{other}");
        }
    }
}
