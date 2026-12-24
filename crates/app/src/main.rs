//! App Manager: every installed application in one list, with its updates, and a delete button that works.

mod app;
mod assets;
mod dialog;
mod early;
mod fonts;
mod glass;
mod graphics;
mod icons;
mod letters;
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
use gpui_platform_linux::FirstWindow;
use std::time::Duration;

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
    graphics::choose_drivers();
    let (title, app_id) = ("App Manager", "app-manager");
    let (window_size, min_size) = (size(px(app::WINDOW_SIZE.0 as f32), px(app::WINDOW_SIZE.1 as f32)), Some(size(px(720.), px(540.))));
    // The display server and the graphics driver get to know the window before it is opened.
    let window = FirstWindow { title: title.into(), app_id: app_id.into(), size: window_size, min_size, own_decorations: true };
    gpui_platform_linux::announce_first_window(window);
    cosmic_text::set_system_font_loader(fonts::load);
    letters::keep();
    let tell_font = letters::expect();
    let application = gpui_platform::application().with_assets(assets::Assets);
    let env = Env::system();
    let (working, ready) = early::ready();
    graphics::prepare({
        let ready = ready.clone();
        move || ready.stop_waiting()
    });
    former::take_over(&env);
    let prefs = prefs::Prefs::load(&env);
    let early = early::Early::begin(&env, &prefs, tell_font, working);
    let its_env = env.clone();
    application.run(move |cx: &mut App| {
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
            window_bounds: Some(WindowBounds::Windowed(Bounds::centered(None, window_size, cx))),
            window_min_size: min_size,
            titlebar: Some(gpui::TitlebarOptions { title: Some(title.into()), appears_transparent: true, ..Default::default() }),
            // The corners are ours to round, so the window has to be see-through there.
            window_background: WindowBackgroundAppearance::Transparent,
            window_decorations: Some(WindowDecorations::Client),
            app_id: Some(app_id.into()),
            ..Default::default()
        };
        cx.spawn(async move |cx| {
            // The first frame can show everything if it waits a moment, which costs nothing as long as the graphics are not ready.
            ready.wait().await;
            let opened = cx.update(|cx| cx.open_window(options, |window, cx| cx.new(|cx| app::Manager::new(env, prefs, ask, early, window, cx))));
            if let Err(error) = opened.await {
                graphics::give_up(error);
            }
            // By then the window shows what the next one will begin with.
            cx.background_executor().timer(Duration::from_secs(3)).await;
            cx.background_spawn(async move { letters::save(&its_env) }).await;
        })
        .detach();
        cx.activate(true);
    });
    letters::save(&Env::system());
}
