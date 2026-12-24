//! What GNOME tells X11 programs about fonts, theme and pointer, read from its settings. The session's own X11 display has a service for
//! this; the layer has to do it itself.

use app_manager_core::{desktop, env::Env, scan};
use std::path::Path;
use xwayland_satellite::{AppNames, AppSettings, SettingValue, TitleBars, TitleButton};

/// `scale` with the desktop's looks. `screen` is the scale of the screen, where it is known.
pub fn read(scale: f64, screen: Option<f64>) -> AppSettings {
    let env = &Env::system();
    let (desktop, font, windows, app_names) = std::thread::scope(|s| {
        let windows = s.spawn(|| scan::settings(env, "org.gnome.desktop.wm.preferences").remove("button-layout"));
        let names = s.spawn(|| app_names(Path::new(&std::env::var_os("GIO_LAUNCHED_DESKTOP_FILE")?), env));
        let desktop = scan::settings(env, "org.gnome.desktop.interface");
        let font = desktop.get("font-name").filter(|name| !name.is_empty()).and_then(|name| bold_font(name));
        (desktop, font, windows.join().ok().flatten(), names.join().ok().flatten())
    });
    let get = |key: &str| desktop.get(key).filter(|v| !v.is_empty()).map(String::as_str);
    let pointer = get("cursor-size").and_then(|s| s.rsplit(' ').next()?.parse::<f64>().ok()).filter(|s| *s > 0.0).unwrap_or(24.0);
    let cursor_theme = get("cursor-theme").unwrap_or("Adwaita");
    let (left, right) = title_buttons(windows.as_deref().unwrap_or(":minimize,maximize,close"));
    let title_bars = TitleBars {
        dark: get("color-scheme") == Some("prefer-dark") || get("gtk-theme").is_some_and(|t| t.to_lowercase().ends_with("-dark")),
        left,
        right,
        font,
        cursor: Some((cursor_theme.into(), pointer as u32)),
    };
    let mut out =
        AppSettings { scale, screen_scale: screen, desktop: Some("GNOME Shell".into()), title_bars, app_names, xsettings: Vec::new(), resources: Vec::new() };
    let mut set = |name: &str, value: SettingValue| out.xsettings.push((name.into(), value));

    let texts = [
        ("Net/ThemeName", get("gtk-theme")),
        ("Net/IconThemeName", get("icon-theme")),
        ("Gtk/FontName", get("font-name")),
        ("Gtk/MonospaceFontName", get("monospace-font-name")),
        ("Gtk/CursorThemeName", get("cursor-theme")),
        ("Gtk/DecorationLayout", windows.as_deref()),
    ];
    for (name, value) in texts {
        if let Some(value) = value {
            set(name, SettingValue::Text(value.into()));
        }
    }
    for (name, key) in [("Gtk/EnableAnimations", "enable-animations"), ("Net/CursorBlink", "cursor-blink"), ("Gtk/OverlayScrolling", "overlay-scrolling")] {
        if let Some(value) = get(key) {
            set(name, SettingValue::Integer(i32::from(value == "true")));
        }
    }
    let antialiasing = get("font-antialiasing").unwrap_or("grayscale");
    let hinting = get("font-hinting").unwrap_or("slight");
    let order = if antialiasing == "rgba" { get("font-rgba-order").unwrap_or("rgb") } else { "none" };
    let style = format!("hint{hinting}");
    let smooth = i32::from(antialiasing != "none");
    let hinted = i32::from(hinting != "none");
    set("Xft/Antialias", SettingValue::Integer(smooth));
    set("Xft/Hinting", SettingValue::Integer(hinted));
    set("Xft/HintStyle", SettingValue::Text(style.clone()));
    set("Xft/RGBA", SettingValue::Text(order.into()));
    let mut resource = |name: &str, value: String| out.resources.push((name.into(), value));
    resource("Xft.antialias", smooth.to_string());
    resource("Xft.hinting", hinted.to_string());
    resource("Xft.hintstyle", style);
    resource("Xft.rgba", order.into());

    // The pointer stays as large as everywhere else. (Its size is in pixels, and here one pixel is one of the screen's.)
    let size = (pointer * screen.unwrap_or(scale)).round() as i32;
    out.xsettings.push(("Gtk/CursorThemeSize".into(), SettingValue::Integer(size)));
    out.resources.push(("Xcursor.size".into(), size.to_string()));
    out.resources.extend(get("cursor-theme").map(|theme| ("Xcursor.theme".into(), theme.into())));

    // Settings > Accessibility > Large Text.
    out.scale *= get("text-scaling-factor").and_then(|f| f.parse().ok()).filter(|f| (0.5..=3.0).contains(f)).unwrap_or(1.0);
    out
}

/// What the desktop needs to find the launcher of a window: some programs name their windows after something else.
fn app_names(launcher: &Path, env: &Env) -> Option<AppNames> {
    let name = |path: &Path| Some(path.file_stem()?.to_str()?.to_owned());
    let launchers = env.data_dirs.iter().flat_map(|d| desktop::files(&d.join("applications")));
    let class = |text: String| text.lines().find_map(|l| l.strip_prefix("StartupWMClass=")).map(|c| c.trim().to_owned());
    let known = launchers.flat_map(|path| [name(&path), std::fs::read_to_string(&path).ok().and_then(class)]).flatten().filter(|n| !n.is_empty());
    Some(AppNames { known: known.collect(), launcher: name(launcher)? })
}

/// Reads GNOME's `appmenu:minimize,maximize,close`: what is on the left, and what is on the right.
fn title_buttons(layout: &str) -> (Vec<TitleButton>, Vec<TitleButton>) {
    let read = |side: &str| {
        let button = |name: &str| match name.trim() {
            "minimize" => Some(TitleButton::Minimize),
            "maximize" => Some(TitleButton::Maximize),
            "close" => Some(TitleButton::Close),
            _ => None,
        };
        side.split(',').filter_map(button).collect()
    };
    let (left, right) = layout.split_once(':').unwrap_or((layout, ""));
    (read(left), read(right))
}

/// The file of a font given as GNOME writes it, such as `Inter 10`, in bold.
fn bold_font(name: &str) -> Option<(std::path::PathBuf, u32)> {
    let family = name.trim_end_matches(|c: char| c.is_ascii_digit() || c == '.').trim_end().trim_end_matches(',');
    let family: String = family.chars().flat_map(|c| ["-:,\\".contains(c).then_some('\\'), Some(c)]).flatten().collect();
    let out = std::process::Command::new("fc-match").args(["--format=%{index} %{file}", &format!("{family}:bold")]).output().ok()?;
    let text = String::from_utf8(out.stdout).ok()?;
    let (index, file) = text.split_once(' ')?;
    // (the upper half of the number picks a style within a font that holds several)
    Some((file.into(), index.parse::<u32>().ok()? & 0xffff))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn windows_belong_to_the_launcher_that_started_them_unless_another_knows_them() {
        let home = std::env::temp_dir().join(format!("app-manager-names-{}", std::process::id()));
        let env = Env::at(&home);
        let folder = env.data.join("applications");
        std::fs::create_dir_all(&folder).unwrap();
        std::fs::write(folder.join("org.x.Editor.desktop"), "[Desktop Entry]\nName=Editor\n").unwrap();
        std::fs::write(folder.join("web.desktop"), "[Desktop Entry]\nName=Web\nStartupWMClass=Web-Browser\n").unwrap();
        let names = app_names(&folder.join("org.x.Editor.desktop"), &env).unwrap();
        std::fs::remove_dir_all(home).unwrap();
        assert_eq!(names.launcher, "org.x.Editor");
        assert!(["org.x.Editor", "web", "Web-Browser"].iter().all(|n| names.known.contains(*n)) && names.known.len() == 3);
    }

    #[test]
    fn title_buttons_are_read_like_gnome_does() {
        use TitleButton::*;
        assert_eq!(title_buttons("appmenu:minimize,maximize,close"), (vec![], vec![Minimize, Maximize, Close]));
        assert_eq!(title_buttons("close,minimize:"), (vec![Close, Minimize], vec![]));
        assert_eq!(title_buttons(":close"), (vec![], vec![Close]));
    }
}
