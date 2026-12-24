//! Launchers: the `.desktop` files behind the applications menu.

use crate::{
    env::Env,
    scale::{self, Scale},
    side_by_side,
};
use std::{
    collections::HashSet,
    ffi::OsStr,
    path::{Path, PathBuf},
};

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Launcher {
    pub path: PathBuf,
    /// File name without `.desktop`.
    pub id: String,
    pub name: String,
    pub comment: String,
    pub icon: String,
    /// The command, without what gives it a scale of its own.
    pub exec: Vec<String>,
    pub scale: Option<Scale>,
    /// The launcher this is a copy of, made to give it a scale of its own.
    pub original: Option<PathBuf>,
    /// Runs inside a terminal window.
    pub terminal: bool,
    pub wm_class: String,
    pub flatpak: Option<String>,
    pub snap: Option<String>,
    /// Shown in the applications menu.
    pub visible: bool,
}

/// Reads the `[Desktop Entry]` group of `text`. `None` when it is not an application.
pub fn parse(path: &Path, text: &str, locale: &str) -> Option<Launcher> {
    let mut out = Launcher { path: path.into(), id: path.file_stem()?.to_string_lossy().into_owned(), visible: true, ..Default::default() };
    let (mut inside, mut kind) = (false, String::new());
    let (mut name_rank, mut comment_rank) = (0, 0);
    for line in text.lines().map(str::trim) {
        if line.starts_with('[') {
            inside = line == "[Desktop Entry]";
            continue;
        }
        if !inside || line.starts_with('#') {
            continue;
        }
        let Some((key, value)) = line.split_once('=') else { continue };
        let key = key.trim();
        let (base, tag) = match key.split_once('[') {
            Some((base, tag)) => (base, tag.trim_end_matches(']')),
            None => (key, ""),
        };
        let rank = locale_rank(tag, locale);
        // (most of a launcher is its name in other languages)
        if rank == 0 {
            continue;
        }
        let value = unescape(value.trim());
        match base {
            "Name" if rank > name_rank => (out.name, name_rank) = (value, rank),
            "Comment" if rank > comment_rank => (out.comment, comment_rank) = (value, rank),
            _ if !tag.is_empty() => {}
            "Type" => kind = value,
            "Icon" => out.icon = value,
            "Exec" => {
                out.exec = split_exec(&value);
                if let Some((scale, words)) = scale::lead(&out.exec) {
                    out.scale = Some(scale);
                    out.exec.drain(..words);
                }
            }
            "StartupWMClass" => out.wm_class = value,
            "Terminal" => out.terminal = value == "true",
            "X-AppManager-Original" => out.original = Some(value.into()),
            "NoDisplay" | "Hidden" if value == "true" => out.visible = false,
            "X-Flatpak" => out.flatpak = Some(value),
            "X-SnapInstanceName" => out.snap = Some(value),
            _ => {}
        }
    }
    (kind == "Application" && !out.name.is_empty()).then_some(out)
}

/// How well a `Name[tag]` suits `locale` (`pt_BR.UTF-8`): 0 not at all, 1 the untranslated text, then better and better.
fn locale_rank(tag: &str, locale: &str) -> u8 {
    let locale = locale.split(['.', '@']).next().unwrap_or("");
    match tag {
        "" => 1,
        _ if tag == locale => 3,
        _ if Some(tag) == locale.split('_').next() => 2,
        _ => 0,
    }
}

fn unescape(value: &str) -> String {
    let mut out = String::with_capacity(value.len());
    let mut chars = value.chars();
    while let Some(c) = chars.next() {
        match (c, c == '\\') {
            (_, true) => match chars.next() {
                Some('s') => out.push(' '),
                Some('n') => out.push('\n'),
                Some('t') => out.push('\t'),
                Some('r') => out.push('\r'),
                Some('\\') => out.push('\\'),
                Some(other) => out.extend(['\\', other]),
                None => out.push('\\'),
            },
            _ => out.push(c),
        }
    }
    out
}

/// Splits an `Exec` line into words, following its quoting rules and dropping field codes such as `%U`.
pub fn split_exec(line: &str) -> Vec<String> {
    let (mut words, mut word, mut quoted, mut any) = (Vec::new(), String::new(), false, false);
    let mut chars = line.chars();
    while let Some(c) = chars.next() {
        match c {
            '"' => (quoted, any) = (!quoted, true),
            '\\' => word.extend(chars.next()),
            c if c.is_whitespace() && !quoted => {
                if any || !word.is_empty() {
                    words.push(std::mem::take(&mut word));
                }
                any = false;
            }
            c => word.push(c),
        }
    }
    if any || !word.is_empty() {
        words.push(word);
    }
    words.retain(|w| !(w.len() == 2 && w.starts_with('%')));
    words
}

impl Launcher {
    /// The launcher that came with the application.
    pub fn origin(&self) -> &Path {
        self.original.as_ref().unwrap_or(&self.path)
    }

    /// The command without a leading `env NAME=value …`.
    pub fn command(&self) -> &[String] {
        let mut words = &self.exec[..];
        if words.first().is_some_and(|w| Path::new(w).file_name() == Some(OsStr::new("env"))) {
            words = &words[1..];
        }
        while words.first().is_some_and(|w| w.contains('=') && !w.starts_with('/')) {
            words = &words[1..];
        }
        words
    }

    /// The program it starts, found on disk. Links are not followed.
    pub fn program(&self, env: &Env) -> Option<PathBuf> {
        let first = self.command().first()?;
        if first.starts_with('/') {
            return Some(PathBuf::from(first)).filter(|p| p.exists());
        }
        env.path.iter().map(|dir| dir.join(first)).find(|p| p.is_file())
    }
}

/// Every launcher in `env`'s folders. One in an earlier folder hides others with its id, as the desktop does; the hidden ones come
/// back in the second list, because removing an application should take them too.
pub fn collect(env: &Env) -> (Vec<Launcher>, Vec<Launcher>) {
    let locale = ["LC_ALL", "LC_MESSAGES", "LANG"].iter().find_map(|v| std::env::var(v).ok().filter(|v| !v.is_empty()));
    let locale = locale.unwrap_or_default();
    let paths: Vec<PathBuf> = env.data_dirs.iter().flat_map(|dir| files(&dir.join("applications"))).collect();
    let read = side_by_side(&paths, |path| parse(path, &std::fs::read_to_string(path).ok()?, &locale));
    let mut seen = HashSet::new();
    read.into_iter().flatten().partition(|launcher| seen.insert(launcher.id.clone()))
}

/// The launchers in a folder and those below it.
pub fn files(dir: &Path) -> Vec<PathBuf> {
    let mut files = Vec::new();
    walk(dir, 0, &mut files);
    files.sort();
    files
}

fn walk(dir: &Path, depth: u8, out: &mut Vec<PathBuf>) {
    for entry in std::fs::read_dir(dir).into_iter().flatten().flatten() {
        let path = entry.path();
        if path.extension() == Some(OsStr::new("desktop")) {
            out.push(path);
        } else if depth < 2 && entry.file_type().is_ok_and(|t| t.is_dir()) {
            walk(&path, depth + 1, out);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn exec_lines_split_like_the_spec() {
        assert_eq!(split_exec(r#""/opt/T3 Code (Beta)/t3code" %U"#), ["/opt/T3 Code (Beta)/t3code"]);
        assert_eq!(split_exec("env A=1 /x/y.appimage --no-sandbox %U"), ["env", "A=1", "/x/y.appimage", "--no-sandbox"]);
        assert_eq!(split_exec(r#"sh -c "echo \"hi\" there""#), ["sh", "-c", r#"echo "hi" there"#]);
    }

    #[test]
    fn env_prefix_is_not_the_program() {
        let l = Launcher { exec: split_exec(r#"/usr/bin/env GDK_DPI_SCALE=0.50 "/home/a/albion/Albion-Online""#), ..Default::default() };
        assert_eq!(l.command(), ["/home/a/albion/Albion-Online"]);
    }

    #[test]
    fn only_the_main_group_counts_and_names_are_localised() {
        let text = "[Desktop Entry]\nType=Application\nName=Files\nName[de]=Dateien\nName[fr]=Fichiers\nExec=nautilus %U\n\
                    [Desktop Action new]\nName=New window\nNoDisplay=true\n";
        let l = parse(Path::new("/a/org.gnome.Nautilus.desktop"), text, "de_AT.UTF-8").unwrap();
        assert_eq!((l.name.as_str(), l.id.as_str(), l.visible), ("Dateien", "org.gnome.Nautilus", true));
        assert_eq!(parse(Path::new("/a/x.desktop"), text, "en_US").unwrap().name, "Files");
        assert!(parse(Path::new("/a/x.desktop"), "[Desktop Entry]\nType=Link\nName=Site\n", "").is_none());
        assert!(parse(Path::new("/a/x.desktop"), "\n", "").is_none());
    }
}
