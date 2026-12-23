//! What has to change in a command so that the application opens its windows in the layer.

use app_terminator_core::scale::Scale;
use std::{
    ffi::{OsStr, OsString},
    path::{Path, PathBuf},
};

/// A command with the environment it needs.
#[derive(Debug, Default)]
pub struct Start {
    pub words: Vec<OsString>,
    pub set: Vec<(&'static str, String)>,
    pub unset: Vec<&'static str>,
}

/// Settings of the session that would scale the application a second time.
const OWN_SCALING: &[&str] =
    &["GDK_SCALE", "GDK_DPI_SCALE", "QT_SCALE_FACTOR", "QT_SCREEN_SCALE_FACTORS", "QT_FONT_DPI", "QT_AUTO_SCREEN_SCALE_FACTOR", "ELM_SCALE"];

/// Tells Chromium to use X11. Left to itself it goes by the names of the session, and ends if it cannot reach that.
const CHROMIUM: &str = "--ozone-platform=x11";

/// Browsers and what is built on them decide by themselves what to draw on, and have to be told separately.
#[derive(Debug, PartialEq)]
enum Engine {
    Chromium,
    Firefox,
    Other,
}

impl Start {
    pub fn plain(words: Vec<OsString>) -> Self {
        Self { words, ..Default::default() }
    }

    /// `words` for the X11 display `display`, drawing itself at `scale`.
    pub fn inside(mut words: Vec<OsString>, display: &str, scale: Scale) -> Self {
        let factor = scale.factor().to_string();
        // Every toolkit has its own way to be told to use X11.
        let mut set = vec![
            ("GDK_BACKEND", "x11".to_owned()),
            ("QT_QPA_PLATFORM", "xcb".into()),
            ("SDL_VIDEODRIVER", "x11".into()),
            ("SDL_VIDEO_DRIVER", "x11".into()),
            ("CLUTTER_BACKEND", "x11".into()),
            ("ELECTRON_OZONE_PLATFORM_HINT", "x11".into()),
            ("MOZ_ENABLE_WAYLAND", "0".into()),
            ("WINIT_UNIX_BACKEND", "x11".into()),
            // Java draws nothing at all without this one.
            ("_JAVA_AWT_WM_NONREPARENTING", "1".into()),
            ("J2D_UISCALE", factor),
        ];
        if scale.percent != 100 {
            // Older Qt programs only scale their text otherwise, or round to whole numbers.
            set.push(("QT_ENABLE_HIGHDPI_SCALING", "1".into()));
            set.push(("QT_SCALE_FACTOR_ROUNDING_POLICY", "PassThrough".into()));
        }
        let program = program(&words);
        let mut unset = OWN_SCALING.to_vec();
        if let Some(run) = flatpak_run(&words, program) {
            // What a Flatpak may see is decided outside it.
            let mut options = vec!["--socket=x11".to_owned(), "--nosocket=wayland".into()];
            let name = (run + 1..words.len()).find(|i| !words[*i].as_encoded_bytes().starts_with(b"-"));
            match name.map_or(Engine::Other, |at| flatpak_engine(&words[at], &installations())) {
                Engine::Chromium => words.insert(name.unwrap_or(run) + 1, CHROMIUM.into()),
                Engine::Firefox => {}
                Engine::Other => options.extend(["--env=XDG_SESSION_TYPE=x11".into(), "--unset-env=WAYLAND_DISPLAY".into()]),
            }
            options.extend(set.iter().map(|(name, value)| format!("--env={name}={value}")));
            words.splice(run + 1..run + 1, options.into_iter().map(OsString::from));
        } else if let Some(at) = program {
            match engine(&words[at]) {
                // (these keep the names of the Wayland session: they need them to share the screen)
                Engine::Chromium => words.insert(at + 1, CHROMIUM.into()),
                Engine::Firefox => {}
                Engine::Other => {
                    set.push(("XDG_SESSION_TYPE", "x11".into()));
                    unset.push("WAYLAND_DISPLAY");
                }
            }
        }
        set.push(("DISPLAY", display.into()));
        // This one is the key to the session's own X11 display. The layer lets in whoever is the same user.
        unset.extend(["XAUTHORITY", "WAYLAND_SOCKET"]);
        Self { words, set, unset }
    }
}

/// Where the program is in a command that may begin with `env NAME=value …`.
fn program(words: &[OsString]) -> Option<usize> {
    let is_env = words.first().is_some_and(|w| Path::new(w).file_name() == Some(OsStr::new("env")));
    let first = usize::from(is_env);
    let assigns = |w: &OsString| w.to_string_lossy().contains('=') && !w.as_encoded_bytes().starts_with(b"/");
    (first..words.len()).find(|i| !assigns(&words[*i]))
}

/// The position of `run` in `flatpak run …`.
fn flatpak_run(words: &[OsString], program: Option<usize>) -> Option<usize> {
    let program = program?;
    let is_flatpak = Path::new(&words[program]).file_name() == Some(OsStr::new("flatpak"));
    (is_flatpak && words.get(program + 1).is_some_and(|w| w == "run")).then_some(program + 1)
}

/// The file a command name stands for.
pub fn find(program: &OsStr) -> Option<PathBuf> {
    if program.as_encoded_bytes().contains(&b'/') {
        return Some(PathBuf::from(program)).filter(|p| p.exists());
    }
    std::env::split_paths(&std::env::var_os("PATH")?).map(|dir| dir.join(program)).find(|p| p.is_file())
}

/// Tells the browser engines by the files next to the program.
fn engine(program: &OsStr) -> Engine {
    let Some(real) = find(program).and_then(|p| p.canonicalize().ok()) else { return Engine::Other };
    // (`code` is a script one folder below the program)
    let folders = real.ancestors().skip(1).take(2).filter(|f| f.components().count() > 2);
    folders.map(engine_in).find(|e| *e != Engine::Other).unwrap_or(Engine::Other)
}

fn engine_in(folder: &Path) -> Engine {
    if folder.join("chrome_100_percent.pak").exists() {
        Engine::Chromium
    } else if folder.join("libxul.so").exists() {
        Engine::Firefox
    } else {
        Engine::Other
    }
}

/// Where Flatpak keeps its applications.
fn installations() -> Vec<PathBuf> {
    let data = std::env::var_os("XDG_DATA_HOME").map(PathBuf::from).or_else(|| Some(PathBuf::from(std::env::var_os("HOME")?).join(".local/share")));
    data.map(|d| d.join("flatpak")).into_iter().chain(["/var/lib/flatpak".into()]).collect()
}

/// The same for the Flatpak called `name`: its program is somewhere in the top folders, under any name.
fn flatpak_engine(name: &OsStr, installations: &[PathBuf]) -> Engine {
    let Some(files) = installations.iter().map(|i| i.join("app").join(name).join("current/active/files")).find(|f| f.exists()) else {
        return Engine::Other;
    };
    let mut folders = vec![files];
    for _ in 0..4 {
        if let Some(engine) = folders.iter().map(|f| engine_in(f)).find(|e| *e != Engine::Other) {
            return engine;
        }
        let inside = |folder: &PathBuf| std::fs::read_dir(folder).into_iter().flatten().flatten().collect::<Vec<_>>();
        let below = folders.iter().flat_map(inside).filter(|e| e.file_type().is_ok_and(|t| t.is_dir()) && e.file_name() != "share");
        folders = below.map(|e| e.path()).collect();
    }
    Engine::Other
}

#[cfg(test)]
mod tests {
    use super::*;
    use app_terminator_core::scale::Reach;

    const SCALE: Scale = Scale { percent: 125, reach: Reach::App };

    fn inside(words: &[&str]) -> Start {
        Start::inside(words.iter().map(OsString::from).collect(), ":7", SCALE)
    }

    #[test]
    fn a_program_is_sent_to_the_layer() {
        let start = inside(&["env", "GDK_DPI_SCALE=0.50", "/home/a/Albion-Online", "--x=1"]);
        assert_eq!(start.words, ["env", "GDK_DPI_SCALE=0.50", "/home/a/Albion-Online", "--x=1"], "its own settings stay");
        assert!(start.set.contains(&("DISPLAY", ":7".into())) && start.set.contains(&("J2D_UISCALE", "1.25".into())));
        assert!(start.unset.contains(&"WAYLAND_DISPLAY") && start.unset.contains(&"GDK_SCALE"));
    }

    #[test]
    fn a_flatpak_gets_its_options_before_its_name() {
        let start = inside(&["/usr/bin/flatpak", "run", "--branch=stable", "org.x.App", "@@u", "@@"]);
        assert_eq!(start.words[..4], ["/usr/bin/flatpak", "run", "--socket=x11", "--nosocket=wayland"]);
        assert!(start.words.contains(&"--env=GDK_BACKEND=x11".into()));
        assert!(start.words.contains(&"--unset-env=WAYLAND_DISPLAY".into()));
        assert_eq!(start.words[start.words.len() - 4..], ["--branch=stable", "org.x.App", "@@u", "@@"]);
    }

    #[test]
    fn browsers_are_found_inside_a_flatpak() {
        let root = std::env::temp_dir().join(format!("app-terminator-flatpaks-{}", std::process::id()));
        for (app, file) in [("org.x.Chat", "extra/chat/chrome_100_percent.pak"), ("org.x.Web", "web/libxul.so"), ("org.x.Tool", "share/a/libxul.so")] {
            let file = root.join("app").join(app).join("current/active/files").join(file);
            std::fs::create_dir_all(file.parent().unwrap()).unwrap();
            std::fs::write(file, "x").unwrap();
        }
        let engine = |app: &str| flatpak_engine(OsStr::new(app), &[root.join("none"), root.clone()]);
        assert_eq!((engine("org.x.Chat"), engine("org.x.Web")), (Engine::Chromium, Engine::Firefox));
        assert_eq!((engine("org.x.Tool"), engine("org.x.None")), (Engine::Other, Engine::Other));
        std::fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn browsers_are_told_on_their_command_line() {
        let folder = std::env::temp_dir().join(format!("app-terminator-engine-{}", std::process::id()));
        std::fs::create_dir_all(folder.join("bin")).unwrap();
        for file in ["chrome_100_percent.pak", "app", "bin/app"] {
            std::fs::write(folder.join(file), "x").unwrap();
        }
        for program in ["app", "bin/app"] {
            let program = folder.join(program).display().to_string();
            let start = inside(&["env", "A=b", &program, "--new-window"]);
            assert_eq!(start.words[2..], [program.as_str(), "--ozone-platform=x11", "--new-window"]);
            assert!(!start.unset.contains(&"WAYLAND_DISPLAY"));
        }
        std::fs::remove_dir_all(folder).unwrap();
        assert_eq!(engine(OsStr::new("no-such-program")), Engine::Other);
    }
}
