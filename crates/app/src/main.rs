//! App Manager: every installed application in one list, with its updates, and a delete button that works.

mod app;
mod assets;
mod dialog;
mod early;
mod fonts;
mod glass;
mod graphics;
mod icons;
mod list;
mod notices;
mod prefs;
mod scale;
mod settings;
mod text_input;
mod theme;
mod ui;
mod updates;

use app_manager_core::{env::Env, former};
use gpui::{App, Bounds, KeyBinding, WindowBackgroundAppearance, WindowBounds, WindowDecorations, WindowOptions, prelude::*, px, size};

const USAGE: &str = "App Manager: see, update and delete the applications on this computer.

Usage: app-manager [NAME]

  NAME        open with the delete dialog for this application (its name, package or Flatpak id)
  --version   print the version
  --help      print this";

fn main() {
    let ask = match std::env::args().nth(1).as_deref() {
        Some("--help" | "-h") => return println!("{USAGE}"),
        Some("--version" | "-V") => return println!("app-manager {}", env!("CARGO_PKG_VERSION")),
        Some(flag) if flag.starts_with('-') => {
            eprintln!("Unknown option {flag}\n\n{USAGE}");
            std::process::exit(2);
        }
        name => name.map(str::to_owned),
    };
    graphics::prepare();
    let env = Env::system();
    former::take_over(&env);
    let prefs = prefs::Prefs::load(&env);
    let early = early::Early::begin(&env, &prefs);
    cosmic_text::set_system_font_loader(fonts::load);
    gpui_platform::application().with_assets(assets::Assets).run(move |cx: &mut App| {
        cx.bind_keys(text_input::bindings());
        cx.bind_keys([
            KeyBinding::new("up", app::Previous, None),
            KeyBinding::new("down", app::Next, None),
            KeyBinding::new("delete", app::DeleteSelected, Some("List")),
            KeyBinding::new("ctrl-f", app::Search, None),
            KeyBinding::new("f5", app::Refresh, None),
            KeyBinding::new("ctrl-r", app::Refresh, None),
            KeyBinding::new("ctrl-,", app::OpenSettings, None),
            KeyBinding::new("escape", app::Back, None),
            KeyBinding::new("tab", app::FocusNext, None),
            KeyBinding::new("shift-tab", app::FocusPrevious, None),
            KeyBinding::new("ctrl-w", app::Quit, None),
            KeyBinding::new("ctrl-q", app::Quit, None),
        ]);
        let options = WindowOptions {
            window_bounds: Some(WindowBounds::Windowed(Bounds::centered(None, size(px(app::WINDOW_SIZE.0 as f32), px(app::WINDOW_SIZE.1 as f32)), cx))),
            window_min_size: Some(size(px(720.), px(540.))),
            titlebar: Some(gpui::TitlebarOptions { title: Some("App Manager".into()), appears_transparent: true, ..Default::default() }),
            // The corners are ours to round, so the window has to be see-through there.
            window_background: WindowBackgroundAppearance::Transparent,
            window_decorations: Some(WindowDecorations::Client),
            app_id: Some("app-manager".into()),
            ..Default::default()
        };
        let opened = cx.open_window(options, |window, cx| cx.new(|cx| app::Manager::new(env, prefs, ask, early, window, cx)));
        cx.spawn(async move |_| {
            if let Err(error) = opened.await {
                graphics::start_over_with_every_driver();
                eprintln!("The window could not be opened: {error:#}");
                std::process::exit(1);
            }
        })
        .detach();
        cx.activate(true);
    });
}
