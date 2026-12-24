//! The app was called App Terminator until version 0.2.0. What it kept under that name is taken over once.

use crate::{env::Env, scale};

const OLD: &str = "app-terminator";
const NEW: &str = "app-manager";

/// Moves the settings, and points the launchers with a display scale at the script under its new name.
pub fn take_over(env: &Env) {
    let (old, new) = (env.config.join(OLD), env.config.join(NEW));
    if old.is_dir() && !new.exists() {
        let _ = std::fs::rename(old, new);
    }
    // (the list of fonts it kept is written in another way now)
    let old = env.cache.join(OLD);
    if std::fs::remove_file(old.join("fonts.json")).is_ok() {
        let _ = std::fs::remove_dir(old);
    }
    let old = env.data.join(OLD);
    // The script goes last: as long as a launcher could not be changed, it still needs it.
    if old.is_dir() && scale::take_over(env, &move_words).is_ok() {
        let _ = std::fs::remove_file(old.join("scaled"));
        let _ = std::fs::remove_dir(old);
    }
}

/// The text of a launcher under the new name, or `None` when the old one is not in it.
fn move_words(text: &str) -> Option<String> {
    let new = text.replace(&format!("{OLD}/scaled"), &format!("{NEW}/scaled")).replace("X-AppTerminator-", "X-AppManager-");
    (new != text).then_some(new)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        desktop,
        scale::{Reach, Scale},
        testing::TempHome,
    };

    #[test]
    fn settings_and_scaled_launchers_come_along() {
        let home = TempHome::new("former");
        let env = &home.env;
        home.file(".config/app-terminator/settings.json", b"{}");
        home.file(".cache/app-terminator/fonts.json", b"old");
        home.file(".cache/app-manager/fonts", b"new");
        let script = home.file(".local/share/app-terminator/scaled", b"#!/bin/sh\n");
        let lead = format!("{} 100 app -- ", script.display());
        let text = format!("[Desktop Entry]\nX-AppTerminator-DBusActivatable=false\nType=Application\nName=Game\nExec={lead}/usr/bin/env A=1 \"/h/Game\"\n");
        let game = home.file(".local/share/applications/game.desktop", text.as_bytes());
        let other = home.file(".local/share/applications/other.desktop", b"[Desktop Entry]\nType=Application\nName=Other\nExec=other\n");
        let copy = home.file(
            ".local/share/applications/draw.desktop",
            format!("[Desktop Entry]\nX-AppTerminator-Original=/usr/share/applications/draw.desktop\nType=Application\nName=Draw\nExec={lead}draw\n")
                .as_bytes(),
        );
        let changed = |path: &std::path::Path| std::fs::metadata(path).unwrap().modified().unwrap();
        let before = changed(&other);

        take_over(env);
        let read = |path: &std::path::Path| desktop::parse(path, &std::fs::read_to_string(path).unwrap(), "").unwrap();
        assert_eq!(
            (read(&game).scale, read(&game).exec),
            (Some(Scale { percent: 100, reach: Reach::App }), ["/usr/bin/env", "A=1", "/h/Game"].map(String::from).into())
        );
        assert_eq!(read(&copy).original, Some("/usr/share/applications/draw.desktop".into()));
        for path in [&game, &copy] {
            assert!(!std::fs::read_to_string(path).unwrap().to_lowercase().replace('-', "").contains("appterminator"));
        }
        assert!(env.data.join("app-manager/scaled").is_file() && !env.data.join("app-terminator").exists());
        assert!(env.config.join("app-manager/settings.json").is_file() && !env.config.join("app-terminator").exists());
        assert_eq!(std::fs::read(env.cache.join("app-manager/fonts")).unwrap(), b"new", "what is there already stays");
        assert!(!env.cache.join("app-terminator").exists());
        assert_eq!(changed(&other), before);
        take_over(env);
    }
}
