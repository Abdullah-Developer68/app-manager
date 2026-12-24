//! The window: its state, and the frame, sidebar, list and details that show it.

use crate::{
    dialog::Dialog,
    early::{Early, Pane},
    glass::{self, Wallpaper},
    list::{self, Column, Filter, Sort},
    notices::Notice,
    prefs::Prefs,
    text_input::{Changed, TextInput},
    theme::{DETAILS, Desktop, Glass, PANEL_RADIUS, Palette, RADIUS, ROW, SHADOW, SIDEBAR, TOOLBAR, TOP_BAR, WINDOW_RADIUS},
    ui::{self, Picture, app_icon, bar, icon, icon_button, spinner, tip},
};
use app_manager_core::{
    App, Source,
    env::Env,
    human_size,
    plan::Plan,
    remove,
    run::{Failure, Progress, Stop},
    running, scale, scan,
    update::{self, Found, Offer},
};
use gpui::{
    AnyElement, BoxShadow, Context, CursorStyle, Decorations, Entity, FocusHandle, Focusable as _, FontWeight, HitboxBehavior, MouseButton, Orientation,
    Pixels, Point, RenderImage, ResizeEdge, Role, ScrollStrategy, SharedString, Size, SvgRenderer, Task, UniformListScrollHandle, Window, WindowAppearance,
    WindowBackgroundAppearance, WindowButton, WindowButtonLayout, actions, canvas, div, img, prelude::*, px, uniform_list,
};
use std::{
    collections::{HashMap, VecDeque},
    path::PathBuf,
    sync::Arc,
    time::{Duration, SystemTime, UNIX_EPOCH},
};

actions!(manager, [Previous, Next, DeleteSelected, Search, Refresh, OpenSettings, Back, FocusNext, FocusPrevious, Quit]);

/// A removal or an update that is waiting or under way.
pub struct Job {
    pub step: SharedString,
    pub percent: Option<f32>,
    /// It is an update, not a removal.
    pub updates: bool,
    /// Breaks it off, while that is possible.
    stop: Option<Stop>,
    can_stop: bool,
}

pub enum Work {
    /// With the data that goes too, or `None` to keep all of it.
    Delete(App, Plan, Option<Vec<PathBuf>>),
    Update(App),
    UpdateAll,
}

/// The key of [`Work::UpdateAll`] among the jobs, where the others have that of their application.
pub const EVERYTHING: &str = "everything";

impl Work {
    fn key(&self) -> &str {
        match self {
            Work::Delete(app, ..) | Work::Update(app) => &app.key,
            Work::UpdateAll => EVERYTHING,
        }
    }
}

enum Done {
    Deleted(remove::Done),
    Updated {
        /// The application was open meanwhile, and still is the old one.
        open: bool,
    },
}

/// The size the window opens with.
pub const WINDOW_SIZE: (u32, u32) = (1120, 740);

/// The step of a job whose turn has not come.
const WAITING: &str = "Waiting";

/// Icons are drawn at this size: the largest one shown, for a screen at twice the scale.
const ICON_PIXELS: u32 = 112;

pub struct Manager {
    pub env: Env,
    pub prefs: Prefs,
    desktop: Desktop,
    pub apps: Arc<Vec<App>>,
    /// Places in `apps` of the rows shown.
    pub rows: Vec<usize>,
    pub pictures: HashMap<String, Picture>,
    loading: bool,
    /// Runs while the desktop has not noticed a changed scale yet.
    pub scale_settles: Option<Task<()>>,
    /// Counts what makes earlier scans out of date: changes, and later scans.
    scan: usize,
    filter: Filter,
    sort: Sort,
    pub selected: Option<String>,
    on_settings: bool,
    search: Entity<TextInput>,
    pub scroll: UniformListScrollHandle,
    pub focus: FocusHandle,
    pub dialog: Option<Dialog>,
    pub jobs: HashMap<String, Job>,
    waiting: VecDeque<Work>,
    working: bool,
    /// The window was closed while something was under way. It is only put away until that has ended.
    close_when_done: bool,
    window: gpui::AnyWindowHandle,
    /// What can be updated, by source.
    pub found: Found,
    /// The updates that belong to no application, and the places in there of the rows shown.
    pub parts: Vec<Offer>,
    pub part_rows: Vec<usize>,
    /// The sources that are being asked what is new. One at a time each: the value is there when it has to be asked again after that, and
    /// says whether with new package lists.
    pub asking: HashMap<Source, Option<bool>>,
    /// The computer has to be restarted for an update to count.
    pub restart: bool,
    pub notices: Vec<Notice>,
    pub next_notice: usize,
    /// The application named on the command line, asked about once the list is there.
    ask_first: Option<String>,
    wallpaper: Option<Arc<Wallpaper>>,
    pane: Option<Arc<RenderImage>>,
    /// The window size the pane was made for.
    pane_size: (u32, u32),
    pane_task: Option<Task<()>>,
    was_dark: Option<bool>,
    early: Early,
    /// The desktop has told the window that it is dark, which it does a moment after the first frame. Until then the window says it is
    /// light, whatever is true, and says so again whenever its frame changes.
    told_dark: bool,
}

impl Manager {
    pub fn new(env: Env, prefs: Prefs, ask_first: Option<String>, mut early: Early, window: &mut Window, cx: &mut Context<Self>) -> Self {
        let desktop = early.desktop.take().and_then(|d| d.recv_blocking().ok()).unwrap_or_else(Desktop::read);
        let told_dark = is_dark(window.appearance());
        let palette = Palette::new(prefs.appearance, prefs.glass, &desktop, told_dark || desktop.dark);
        let search = cx.new(|cx| TextInput::new("Search apps", palette, cx));
        cx.subscribe(&search, |this, _, _: &Changed, cx| {
            this.on_settings = false;
            this.update_rows(cx);
            this.scroll.scroll_to_item(0, ScrollStrategy::Top);
        })
        .detach();
        cx.observe_window_appearance(window, |this, window, cx| {
            this.told_dark |= is_dark(window.appearance());
            cx.notify();
        })
        .detach();
        let focus = cx.focus_handle();
        window.focus(&focus, cx);
        // A button that was pressed may be gone the next moment, and the keyboard would go with it.
        cx.on_focus_lost(window, |this: &mut Self, window, cx| {
            let place = this.dialog.as_ref().map_or(&this.focus, |d| &d.focus).clone();
            window.focus(&place, cx);
        })
        .detach();
        let closing = cx.entity().downgrade();
        window.on_window_should_close(cx, move |window, cx| closing.update(cx, |this, _| this.may_close(window)).unwrap_or(true));
        cx.observe_window_activation(window, |this, window, _| {
            // (somebody got it back)
            this.close_when_done &= !window.is_window_active();
        })
        .detach();
        let found = update::load(&env);
        let mut this = Self {
            env,
            prefs,
            desktop,
            apps: Arc::default(),
            rows: Vec::new(),
            pictures: HashMap::new(),
            loading: false,
            scale_settles: None,
            scan: 0,
            filter: Filter::All,
            sort: Sort { column: Column::Name, reversed: false },
            selected: None,
            on_settings: false,
            search,
            scroll: UniformListScrollHandle::new(),
            focus,
            dialog: None,
            jobs: HashMap::new(),
            waiting: VecDeque::new(),
            working: false,
            close_when_done: false,
            window: window.window_handle(),
            found,
            parts: Vec::new(),
            part_rows: Vec::new(),
            asking: HashMap::new(),
            restart: update::restart_needed(),
            notices: Vec::new(),
            next_notice: 0,
            ask_first,
            wallpaper: None,
            pane: None,
            pane_size: (0, 0),
            pane_task: None,
            was_dark: None,
            early,
            told_dark,
        };
        this.set_material(window);
        // (a question about an application needs the window to be there, so that waits as if the list was not ready)
        let ready = this.early.apps.as_ref().filter(|_| this.ask_first.is_none()).and_then(|apps| apps.try_recv().ok());
        match ready {
            Some(apps) => this.show_apps(apps, cx),
            None => this.rescan(window, cx),
        }
        this.refresh_scales(cx);
        this.look_for_updates_soon(cx);
        this
    }

    fn system_is_dark(&self, window: &Window) -> bool {
        is_dark(window.appearance()) || (self.desktop.dark && !self.told_dark)
    }

    fn set_material(&self, window: &Window) {
        // Where the desktop can blur (KDE, Hyprland), clear glass is blurred too.
        let clear = self.prefs.glass == Glass::Clear;
        window.set_background_appearance(if clear { WindowBackgroundAppearance::Blurred } else { WindowBackgroundAppearance::Transparent });
    }

    pub fn change_prefs(&mut self, change: impl FnOnce(&mut Prefs), window: &mut Window, cx: &mut Context<Self>) {
        change(&mut self.prefs);
        self.set_material(window);
        let (prefs, env) = (self.prefs.clone(), self.env.clone());
        cx.background_spawn(async move { prefs.save(&env) }).detach();
        cx.notify();
    }

    fn rescan(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if self.loading {
            return;
        }
        self.loading = true;
        self.scan += 1;
        let scan = self.scan;
        let (env, early) = (self.env.clone(), self.early.apps.take());
        let found = cx.background_spawn(async move {
            match early {
                Some(early) => early.recv().await.ok(),
                None => None,
            }
            .unwrap_or_else(|| scan::scan(&env))
        });
        cx.spawn_in(window, async move |this, cx| {
            let apps = found.await;
            let _ = this.update_in(cx, |this, window, cx| {
                if this.scan == scan {
                    this.show_apps(apps, cx);
                } else {
                    this.loading = false;
                }
                if let Some(name) = this.ask_first.take() {
                    let wanted = this.apps.iter().find(|a| a.identifier() == name).or_else(|| this.apps.iter().find(|a| a.name.eq_ignore_ascii_case(&name)));
                    match wanted.cloned() {
                        Some(app) => {
                            this.selected = Some(app.key.clone());
                            this.reveal_selected();
                            this.ask(app, window, cx);
                        }
                        None => this.notify_user("Not installed".into(), format!("There is no application called “{name}”."), true, false, cx),
                    }
                }
            });
        })
        .detach();
        cx.notify();
    }

    fn show_apps(&mut self, mut apps: Vec<App>, cx: &mut Context<Self>) {
        update::mark(&mut apps, &self.found);
        (self.apps, self.loading, self.early.apps) = (Arc::new(apps), false, None);
        self.load_icons(cx);
        if self.selected.as_ref().is_some_and(|key| !self.apps.iter().any(|a| a.key == *key)) {
            self.selected = None;
        }
        self.update_rows(cx);
    }

    /// Nothing is known yet: numbers would all be zero.
    fn first_look(&self) -> bool {
        self.loading && self.apps.is_empty()
    }

    /// Fills in the icons that are missing, after the list is on screen.
    fn load_icons(&mut self, cx: &mut Context<Self>) {
        self.pictures.retain(|key, _| self.apps.iter().any(|a| a.key == *key));
        let wanted: Vec<_> = self.apps.iter().filter(|a| !self.pictures.contains_key(&a.key)).filter_map(|a| Some((a.key.clone(), a.icon.clone()?))).collect();
        // (taken even if there is nothing to draw: they are those of the first list only)
        let early = self.early.pictures.take();
        if wanted.is_empty() {
            return;
        }
        if let Some(pictures) = early.as_ref().and_then(|early| early.try_recv().ok()) {
            self.pictures.extend(pictures);
            return;
        }
        let svg = cx.svg_renderer();
        let drawn = cx.background_spawn(async move {
            match early {
                Some(early) => early.recv().await.ok(),
                None => None,
            }
            .unwrap_or_else(|| draw_icons(&wanted, &svg))
        });
        cx.spawn(async move |this, cx| {
            let drawn = drawn.await;
            let _ = this.update(cx, |this, cx| {
                this.pictures.extend(drawn);
                cx.notify();
            });
        })
        .detach();
    }

    pub fn update_rows(&mut self, cx: &mut Context<Self>) {
        let query = self.search.read(cx).text().to_owned();
        self.rows = list::visible(&self.apps, self.filter, &query, self.sort);
        // (without the applications there is no telling what belongs to none of them)
        self.parts = if self.apps.is_empty() { Vec::new() } else { update::parts(&self.apps, &self.found) };
        let words: Vec<String> = query.split_whitespace().map(str::to_lowercase).collect();
        let fits = |offer: &Offer| words.iter().all(|w| offer.name.to_lowercase().contains(w.as_str()));
        self.part_rows = (0..self.parts.len()).filter(|i| fits(&self.parts[*i])).collect();
        cx.notify();
    }

    fn show(&mut self, filter: Filter, cx: &mut Context<Self>) {
        self.filter = filter;
        self.on_settings = false;
        self.update_rows(cx);
        self.scroll.scroll_to_item(0, ScrollStrategy::Top);
    }

    pub fn select(&mut self, key: String, window: &mut Window, cx: &mut Context<Self>) {
        self.selected = Some(key);
        window.focus(&self.focus.clone(), cx);
        cx.notify();
    }

    fn selected_app(&self) -> Option<&App> {
        let key = self.selected.as_ref()?;
        self.apps.iter().find(|a| a.key == *key)
    }

    fn reveal_selected(&self) {
        if let Some(row) = self.rows.iter().position(|i| Some(&self.apps[*i].key) == self.selected.as_ref()) {
            self.scroll.scroll_to_item(row, ScrollStrategy::Center);
        }
    }

    fn step(&mut self, by: isize, cx: &mut Context<Self>) {
        if self.rows.is_empty() || self.dialog.is_some() || self.on_settings {
            return;
        }
        let now = self.rows.iter().position(|i| Some(&self.apps[*i].key) == self.selected.as_ref());
        let next = now.map_or(0, |n| (n as isize + by).clamp(0, self.rows.len() as isize - 1) as usize);
        self.selected = Some(self.apps[self.rows[next]].key.clone());
        self.scroll.scroll_to_item(next, ScrollStrategy::Nearest);
        cx.notify();
    }

    /// Tab and Shift+Tab. While the dialog is open they stay inside it: Enter must never press a button behind it.
    fn move_focus(&mut self, step: fn(&mut Window, &mut gpui::App), window: &mut Window, cx: &mut Context<Self>) {
        step(window, cx);
        let Some(inside) = self.dialog.as_ref().map(|d| d.focus.clone()) else { return };
        let first = window.focused(cx);
        while !inside.contains_focused(window, cx) {
            step(window, cx);
            if window.focused(cx) == first {
                return window.focus(&inside, cx);
            }
        }
    }

    fn delete_selected(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if self.dialog.is_none()
            && let Some(app) = self.selected_app().cloned()
        {
            self.ask(app, window, cx);
        }
    }

    /// Escape: closes whatever is on top.
    fn back(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if self.dialog.is_some() {
            self.close_dialog(window, cx);
        } else if self.on_settings {
            self.on_settings = false;
        } else if !self.search.read(cx).text().is_empty() {
            self.search.update(cx, |s, cx| s.clear(window, cx));
        } else {
            self.selected = None;
            window.focus(&self.focus.clone(), cx);
        }
        cx.notify();
    }

    /// Whether the window may close now. While something is being installed or deleted it is put away instead, and closes when that is done.
    fn may_close(&mut self, window: &mut Window) -> bool {
        if self.working {
            self.close_when_done = true;
            window.minimize_window();
        }
        !self.working
    }

    fn close(&mut self, window: &mut Window) {
        if self.may_close(window) {
            window.remove_window();
        }
    }

    /// F5 and the button: looks again for what the page shows.
    fn refresh(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if self.filter == Filter::Updates && !self.on_settings {
            if self.asking.is_empty() {
                // (an update that is running gets the package lists itself, and has them locked)
                self.look_for_updates(update::SOURCES.into(), !self.working, cx);
            }
        } else {
            self.rescan(window, cx);
        }
    }

    /// Queues a confirmed removal or an update. They run one after the other: apt allows no more.
    pub fn enqueue(&mut self, work: Work, cx: &mut Context<Self>) {
        if self.jobs.contains_key(work.key()) {
            return;
        }
        let updates = !matches!(work, Work::Delete(..));
        self.jobs.insert(work.key().into(), Job { step: WAITING.into(), percent: None, updates, stop: None, can_stop: false });
        self.waiting.push_back(work);
        self.work(cx);
        cx.notify();
    }

    fn work(&mut self, cx: &mut Context<Self>) {
        if self.working {
            return;
        }
        let Some(work) = self.waiting.pop_front() else { return };
        self.working = true;
        let (send, receive) = async_channel::unbounded();
        let (env, found, stop, key) = (self.env.clone(), self.found.clone(), Stop::default(), work.key().to_owned());
        if let Some(job) = self.jobs.get_mut(&key).filter(|job| job.updates) {
            job.stop = Some(stop.clone());
        }
        // Its own thread: this waits for a password, which can take as long as it likes.
        std::thread::spawn(move || {
            let mut progress = |p| drop(send.send_blocking(Ok(p)));
            let result = match &work {
                Work::Delete(app, plan, data) => remove::remove(app, plan, data.as_deref(), &env, &mut progress).map(Done::Deleted),
                Work::Update(app) => update::update(app, &env, &stop, &mut progress).map(|()| Done::Updated { open: running::is_running(app) }),
                Work::UpdateAll => update::update_everything(&found, &stop, &mut progress).map(|()| Done::Updated { open: false }),
            };
            let _ = send.send_blocking(Err((work, result)));
        });
        cx.spawn(async move |this, cx| {
            while let Ok(message) = receive.recv().await {
                let _ = this.update(cx, |this, cx| {
                    match message {
                        Ok(progress) => {
                            if let Some(job) = this.jobs.get_mut(&key) {
                                match progress {
                                    Progress::Step { text, can_stop } => (job.step, job.percent, job.can_stop) = (text.into(), None, can_stop),
                                    // (what still comes after it was stopped is of no interest)
                                    Progress::Percent(percent) => job.percent = (!job.stop.as_ref().is_some_and(Stop::asked)).then_some(percent),
                                }
                            }
                        }
                        Err((work, result)) => this.finished(&work, result, cx),
                    }
                    cx.notify();
                });
            }
        })
        .detach();
    }

    fn finished(&mut self, work: &Work, result: Result<Done, Failure>, cx: &mut Context<Self>) {
        self.jobs.remove(work.key());
        self.working = false;
        let failed = matches!(result, Err(Failure::Failed(_)));
        match work {
            Work::Delete(app, ..) => self.deleted(app, result, cx),
            Work::Update(app) => self.updated(Some(app), result, cx),
            Work::UpdateAll => self.updated(None, result, cx),
        }
        if self.close_when_done && (failed || self.waiting.is_empty()) {
            // Something went wrong: that has to be read before the window goes.
            self.close_when_done = false;
            let window = self.window;
            cx.defer(move |cx| {
                let _ = window.update(cx, |_, window, _| if failed { window.activate_window() } else { window.remove_window() });
            });
        }
        if self.waiting.is_empty() {
            self.rescan_quietly(cx);
        } else {
            self.work(cx);
        }
    }

    /// After an update of `app`, or of everything.
    fn updated(&mut self, app: Option<&App>, result: Result<Done, Failure>, cx: &mut Context<Self>) {
        let sources: Vec<Source> = match app {
            Some(app) => vec![app.source],
            None => self.found.iter().filter(|(_, c)| !c.offers.is_empty()).map(|(source, _)| *source).collect(),
        };
        let count = self.offers().count();
        self.restart = update::restart_needed();
        let restart = if self.restart { "Restart the computer to finish. " } else { "" };
        let failed = app.map_or_else(|| "Not everything was updated".to_owned(), |app| format!("{} was not updated", app.name));
        let refused = if app.is_some() { failed.clone() } else { "Nothing was updated".into() };
        match result {
            Ok(done) => {
                let open = matches!(done, Done::Updated { open: true });
                let again = if open { "It is open: close it and start it again to get the new version." } else { "" };
                let title = match app {
                    Some(app) => format!("{} was updated", app.name),
                    None if count == 1 => "1 update was installed".into(),
                    None => format!("{count} updates were installed"),
                };
                self.forget_offers(|offer| app.is_none_or(|app| offer.key == app.key), cx);
                self.notify_user(title, format!("{restart}{again}").trim().to_owned(), false, false, cx);
            }
            Err(Failure::NotAllowed) => self.notify_user(refused, "The password prompt was closed. Nothing has changed.".into(), true, false, cx),
            Err(Failure::Stopped) => {
                let text = if app.is_some() { "Nothing has changed." } else { "What was finished before that stays updated." };
                self.notify_user("The update was stopped".into(), text.into(), false, false, cx);
            }
            Err(Failure::Failed(reason)) => self.notify_user(failed, reason, true, false, cx),
        }
        self.look_for_updates(sources, false, cx);
    }

    fn deleted(&mut self, app: &App, result: Result<Done, Failure>, cx: &mut Context<Self>) {
        match result {
            Ok(Done::Updated { .. }) => {}
            Ok(Done::Deleted(done)) => {
                // Gone from the list at once; the scan that follows confirms it.
                let left: Vec<App> = self.apps.iter().filter(|a| a.key != app.key).cloned().collect();
                self.apps = Arc::new(left);
                if self.selected.as_ref() == Some(&app.key) {
                    self.selected = None;
                }
                self.update_rows(cx);
                let mut text = if done.trashed > 0 { format!("{} of data is in the Trash.", human_size(done.trashed)) } else { String::new() };
                if !done.kept.is_empty() {
                    text = format!("{text} Could not be moved: {}", done.kept.join("; ")).trim().to_owned();
                }
                let by_hand = matches!(app.source, Source::Manual | Source::AppImage);
                self.notify_user(format!("{} was deleted", app.name), text, !done.kept.is_empty(), done.trashed > 0 || by_hand, cx);
            }
            Err(Failure::NotAllowed | Failure::Stopped) => {
                self.notify_user(format!("{} was not deleted", app.name), "The password prompt was closed. Nothing has changed.".into(), true, false, cx);
            }
            Err(Failure::Failed(reason)) => self.notify_user(format!("{} was not deleted", app.name), reason, true, false, cx),
        }
    }

    /// Launchers made for a scale are copies: the originals may have been updated or removed since.
    fn refresh_scales(&self, cx: &mut Context<Self>) {
        let env = self.env.clone();
        let changed = cx.background_spawn(async move { scale::refresh_all(&env) });
        cx.spawn(async move |this, cx| {
            if changed.await {
                let _ = this.update(cx, |this, cx| this.rescan_quietly(cx));
            }
        })
        .detach();
    }

    pub fn rescan_quietly(&mut self, cx: &mut Context<Self>) {
        self.scan += 1;
        let scan = self.scan;
        let env = self.env.clone();
        let found = cx.background_spawn(async move { scan::scan(&env) });
        cx.spawn(async move |this, cx| {
            let mut apps = found.await;
            let _ = this.update(cx, |this, cx| {
                // (a removal that began meanwhile makes this list old; its own scan is on the way)
                if !this.working && this.scan == scan {
                    update::mark(&mut apps, &this.found);
                    this.apps = Arc::new(apps);
                    this.update_rows(cx);
                }
            });
        })
        .detach();
    }

    /// Makes the pane of glass again when the window has another size, once it has stopped changing.
    fn prepare_glass(&mut self, size: Size<Pixels>, dark: bool, cx: &mut Context<Self>) {
        if self.prefs.glass != Glass::Frosted {
            return;
        }
        let wanted = (f32::from(size.width).round() as u32, f32::from(size.height).round() as u32);
        let other_wallpaper = self.was_dark != Some(dark);
        if (wanted == self.pane_size && !other_wallpaper) || wanted.0 == 0 || wanted.1 == 0 {
            return;
        }
        (self.pane_size, self.was_dark) = (wanted, Some(dark));
        let fits = move |pane: &Pane| pane.dark == dark && pane.size == wanted;
        let early = self.early.pane.take();
        let ready = early.as_ref().and_then(|early| early.try_recv().ok());
        if let Some(pane) = ready.as_ref().filter(|pane| fits(pane)) {
            (self.wallpaper, self.pane) = (Some(pane.wallpaper.clone()), Some(pane.image.clone()));
            return;
        }
        let loaded = self.wallpaper.clone().filter(|_| !other_wallpaper);
        let settle = if self.pane.is_some() { 90 } else { 0 };
        self.pane_task = Some(cx.spawn(async move |this, cx| {
            cx.background_executor().timer(Duration::from_millis(settle)).await;
            let made = cx
                .background_spawn(async move {
                    let early = match (ready, early) {
                        (None, Some(early)) => early.recv().await.ok(),
                        (ready, _) => ready,
                    };
                    if let Some(pane) = early.as_ref().filter(|pane| fits(pane)) {
                        return Some((pane.wallpaper.clone(), pane.image.clone()));
                    }
                    let loaded = loaded.or(early.filter(|pane| pane.dark == dark).map(|pane| pane.wallpaper));
                    let wallpaper = loaded.or_else(|| Wallpaper::load(dark).map(Arc::new))?;
                    let pane = glass::render(&wallpaper, wanted.0, wanted.1, WINDOW_RADIUS.into(), dark);
                    Some((wallpaper, pane))
                })
                .await;
            let _ = this.update(cx, |this, cx| {
                let old = this.pane.take();
                if let Some((wallpaper, pane)) = made {
                    (this.wallpaper, this.pane) = (Some(wallpaper), Some(pane));
                }
                // The old one would otherwise stay in the graphics memory for good.
                if let Some(old) = old {
                    cx.drop_image(old, None);
                }
                cx.notify();
            });
        }));
    }

    pub fn corner(&self, window: &Window) -> Pixels {
        match window.window_decorations() {
            Decorations::Client { tiling } if !tiling.is_tiled() && !window.is_maximized() => WINDOW_RADIUS,
            _ => px(0.),
        }
    }
}

/// The icons of `wanted`, by application. Shared between threads, because some take a while to draw.
pub fn draw_icons(wanted: &[(String, PathBuf)], svg: &SvgRenderer) -> HashMap<String, Picture> {
    let threads = std::thread::available_parallelism().map_or(2, |n| n.get().min(6));
    let part =
        |start: usize| wanted.iter().skip(start).step_by(threads).filter_map(|(key, path)| Some((key.clone(), glass::small_icon(path, ICON_PIXELS, svg)?)));
    std::thread::scope(|scope| {
        let parts: Vec<_> = (0..threads).map(|start| scope.spawn(move || part(start).collect::<Vec<_>>())).collect();
        parts.into_iter().flat_map(|p| p.join().unwrap_or_default()).collect()
    })
}

fn is_dark(appearance: WindowAppearance) -> bool {
    matches!(appearance, WindowAppearance::Dark | WindowAppearance::VibrantDark)
}

pub fn source_icon(source: Source) -> &'static str {
    match source {
        Source::Debian => "package",
        Source::Flatpak => "layers",
        Source::Snap => "diamonds",
        Source::AppImage => "window",
        Source::Manual => "folder",
    }
}

pub fn now() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_secs())
}

impl Render for Manager {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let p = Palette::new(self.prefs.appearance, self.prefs.glass, &self.desktop, self.system_is_dark(window));
        self.search.update(cx, |s, _| s.set_palette(p));
        let decorations = window.window_decorations();
        let framed = matches!(decorations, Decorations::Client { .. });
        let corner = self.corner(window);
        // The shadow lives in a margin of the window itself, which also is where it is resized from.
        let margin = if framed && corner > px(0.) { SHADOW } else { px(0.) };
        window.set_client_inset(margin);
        let view = window.viewport_size();
        let inner = gpui::size(view.width - margin * 2., view.height - margin * 2.);
        self.prepare_glass(inner, p.dark, cx);

        let has_pane = self.prefs.glass == Glass::Frosted && self.pane.is_some();
        // Until the glass is ready (or without a wallpaper) the window is plain.
        let wash = if self.prefs.glass == Glass::Frosted && !has_pane { p.window.alpha(1.) } else { p.window };
        let content = if self.on_settings { self.render_settings(&p, cx) } else { self.render_list(&p, window, cx) };
        let roomy = inner.width > px(940.);
        let details = self.prefs.details && !self.on_settings && roomy;

        let pane = div()
            .relative()
            .size_full()
            .rounded(corner)
            .when(corner > px(0.), |d| d.shadow(vec![BoxShadow::new(px(0.), px(3.), gpui::black().opacity(0.45)).blur_radius(SHADOW)]))
            .when_some(self.pane.clone().filter(|_| has_pane), |d, pane| {
                d.child(img(pane).absolute().inset_0().size_full().object_fit(gpui::ObjectFit::Fill).rounded(corner))
            })
            .child(div().absolute().inset_0().rounded(corner).bg(wash))
            .child(
                div().relative().size_full().flex().flex_col().child(self.render_top_bar(&p, window, cx)).child(
                    div().flex_1().min_h_0().flex().child(self.render_sidebar(&p, cx)).child(
                        div()
                            .flex_1()
                            .min_w_0()
                            .mr(px(10.))
                            .mb(px(10.))
                            .flex()
                            .flex_col()
                            .rounded(PANEL_RADIUS)
                            .bg(p.content)
                            .border_1()
                            .border_color(p.border)
                            .child(self.render_toolbar(roomy, &p, cx))
                            .child(
                                div()
                                    .flex_1()
                                    .min_h_0()
                                    .flex()
                                    .child(div().flex_1().min_w_0().h_full().child(content))
                                    .when(details, |d| d.child(self.render_details(&p, cx))),
                            )
                            .when(!self.on_settings || !self.jobs.is_empty(), |d| d.child(self.render_status(&p, cx))),
                    ),
                ),
            )
            .child(self.render_notices(&p, cx))
            .when_some(self.dialog.as_ref(), |d, dialog| d.child(self.render_dialog(dialog, &p, window, cx)))
            // One hairline over everything, so the scrim does not swallow the window's edge.
            .child(div().absolute().inset_0().rounded(corner).border_1().border_color(p.border));

        div()
            .id("window")
            .key_context("List")
            .track_focus(&self.focus)
            .size_full()
            .font_family(self.desktop.font.clone())
            .text_size(px(13.))
            .line_height(px(19.))
            .text_color(p.text)
            .cursor(CursorStyle::Arrow)
            .when(margin > px(0.), |d| {
                d.p(margin).child(resize_border(margin)).on_mouse_down(MouseButton::Left, move |e, window, _| {
                    if let Some(edge) = edge_at(e.position, margin, window.viewport_size()) {
                        window.start_window_resize(edge);
                    }
                })
            })
            .on_action(cx.listener(|this, _: &Previous, _, cx| this.step(-1, cx)))
            .on_action(cx.listener(|this, _: &Next, _, cx| this.step(1, cx)))
            .on_action(cx.listener(|this, _: &DeleteSelected, w, cx| this.delete_selected(w, cx)))
            .on_action(cx.listener(|this, _: &Refresh, w, cx| this.refresh(w, cx)))
            .on_action(cx.listener(|this, _: &Quit, w, _| this.close(w)))
            .on_action(cx.listener(|this, _: &Back, w, cx| this.back(w, cx)))
            .on_action(cx.listener(|this, _: &Search, w, cx| {
                if this.dialog.is_none() {
                    w.focus(&this.search.focus_handle(cx), cx);
                }
            }))
            .on_action(cx.listener(|this, _: &OpenSettings, _, cx| {
                if this.dialog.is_none() {
                    this.on_settings = true;
                    cx.notify();
                }
            }))
            .on_action(cx.listener(|this, _: &FocusNext, w, cx| this.move_focus(Window::focus_next, w, cx)))
            .on_action(cx.listener(|this, _: &FocusPrevious, w, cx| this.move_focus(Window::focus_prev, w, cx)))
            .child(pane)
    }
}

impl Manager {
    fn render_top_bar(&self, p: &Palette, window: &Window, cx: &mut Context<Self>) -> AnyElement {
        let p = *p;
        let this = cx.entity().downgrade();
        let layout = cx.button_layout().unwrap_or_else(WindowButtonLayout::linux_default);
        let maximized = window.is_maximized();
        let controls = |side: &[Option<WindowButton>]| {
            let buttons: Vec<AnyElement> = side
                .iter()
                .flatten()
                .map(|b| {
                    let (id, picture, label) = match b {
                        WindowButton::Minimize => ("minimize", "minus", "Minimize"),
                        WindowButton::Maximize if maximized => ("maximize", "restore", "Restore"),
                        WindowButton::Maximize => ("maximize", "square", "Maximize"),
                        WindowButton::Close => ("close", "x", "Close"),
                    };
                    let (b, this) = (*b, this.clone());
                    icon_button(id, picture, label, &p)
                        .on_mouse_down(MouseButton::Left, |_, _, cx| cx.stop_propagation())
                        .on_click(move |_, window, cx| match b {
                            WindowButton::Minimize => window.minimize_window(),
                            WindowButton::Maximize => window.zoom_window(),
                            WindowButton::Close => drop(this.update(cx, |this, _| this.close(window))),
                        })
                        .into_any_element()
                })
                .collect();
            div().flex().gap(px(2.)).children(buttons)
        };
        let typed = !self.search.read(cx).text().is_empty();
        let searching = self.search.focus_handle(cx).is_focused(window);
        div()
            .id("top-bar")
            .h(TOP_BAR)
            .flex_none()
            .flex()
            .items_center()
            .gap(px(12.))
            .pr(px(10.))
            .on_mouse_down(MouseButton::Left, |e, window, _| if e.click_count == 2 { window.titlebar_double_click() } else { window.start_window_move() })
            .on_mouse_down(MouseButton::Right, |e, window, _| window.show_window_menu(e.position))
            .child(
                div()
                    .w(SIDEBAR - px(12.))
                    .flex_none()
                    .pl(px(16.))
                    .flex()
                    .items_center()
                    .gap(px(10.))
                    .child(controls(&layout.left))
                    .child(img("logo.svg").size(px(22.)).flex_none())
                    .child(div().text_size(px(13.)).font_weight(FontWeight::SEMIBOLD).child("App Manager")),
            )
            .child(
                div()
                    .flex_1()
                    .h(px(36.))
                    .flex()
                    .items_center()
                    .gap(px(10.))
                    .pl(px(14.))
                    .pr(px(6.))
                    .rounded_full()
                    .bg(p.content)
                    .border_1()
                    .border_color(if searching { p.accent.opacity(0.6) } else { p.border })
                    .on_mouse_down(
                        MouseButton::Left,
                        cx.listener(|this, _, w, cx| {
                            cx.stop_propagation();
                            w.focus(&this.search.focus_handle(cx), cx);
                        }),
                    )
                    .cursor(CursorStyle::IBeam)
                    .child(icon("search", 15., p.text_3))
                    .child(self.search.clone())
                    .when(typed, |d| {
                        d.child(
                            icon_button("clear", "x", "Clear search", &p)
                                .size(px(24.))
                                .rounded_full()
                                .on_click(cx.listener(|this, _, w, cx| this.search.update(cx, |s, cx| s.clear(w, cx)))),
                        )
                    }),
            )
            .child(controls(&layout.right))
            .into_any_element()
    }

    fn render_sidebar(&self, p: &Palette, cx: &mut Context<Self>) -> AnyElement {
        let p = *p;
        let count = |f: Filter| self.apps.iter().filter(|a| f.holds(a)).count();
        let item = |id: &'static str, picture: &'static str, label: &'static str, on: bool, count: Option<usize>| {
            div()
                .when(on, ui::glass_pill(&p))
                .when(!on, |d| d.border_1().border_color(gpui::transparent_black()))
                .rounded(px(10.))
                .id(id)
                .role(Role::Tab)
                .aria_label(label)
                .aria_selected(on)
                .tab_index(0)
                .h(px(34.))
                .px(px(10.))
                .flex()
                .items_center()
                .gap(px(10.))
                .cursor_pointer()
                .when(!on, |d| d.hover(move |s| s.bg(p.hover)))
                .focus_visible(move |s| s.shadow(ui::ring(&p)))
                .child(icon(picture, 16., p.accent))
                .child(div().flex_1().min_w_0().truncate().child(label))
                .children(count.map(|n| div().text_size(px(12.)).text_color(p.text_3).child(n.to_string())))
        };
        let section = |label: &'static str| {
            div().pt(px(16.)).pb(px(6.)).pl(px(11.)).text_size(px(11.)).font_weight(FontWeight::SEMIBOLD).text_color(p.text_3).child(label)
        };
        let link = |id: &'static str, picture: &'static str, filter: Filter, cx: &mut Context<Self>| {
            let on = self.filter == filter && !self.on_settings;
            item(id, picture, filter.title(), on, (!self.first_look()).then(|| count(filter)))
                .on_click(cx.listener(move |this, _, _, cx| this.show(filter, cx)))
        };
        let on = self.filter == Filter::Updates && !self.on_settings;
        let known = !self.first_look() && !self.found.is_empty();
        let updates = item("updates", "update", Filter::Updates.title(), on, known.then(|| self.offers().count()))
            .on_click(cx.listener(|this, _, _, cx| this.show(Filter::Updates, cx)));
        let sources = Source::ALL.map(|s| link(s.label(), source_icon(s), Filter::From(s), cx));
        div()
            .id("sidebar")
            .role(Role::TabList)
            .aria_orientation(Orientation::Vertical)
            .w(SIDEBAR)
            .flex_none()
            .h_full()
            .px(px(10.))
            .pb(px(10.))
            .flex()
            .flex_col()
            .child(div().flex().flex_col().gap(px(2.)).child(link("all", "grid", Filter::All, cx)).child(updates))
            .child(section("Installed from"))
            .child(div().flex().flex_col().gap(px(2.)).children(sources))
            .child(section("Without a window"))
            .child(link("command-line", "terminal", Filter::CommandLine, cx))
            .child(section("On screen"))
            .child(link("display-scale", "scaling", Filter::Scaled, cx))
            .child(div().flex_1())
            .child(div().h(px(1.)).mx(px(2.)).mb(px(8.)).bg(p.divider))
            .child(item("open-settings", "settings", "Settings", self.on_settings, None).on_click(cx.listener(|this, _, _, cx| {
                this.on_settings = true;
                cx.notify();
            })))
            .into_any_element()
    }

    fn render_toolbar(&self, roomy: bool, p: &Palette, cx: &mut Context<Self>) -> AnyElement {
        let p = *p;
        let title = if self.on_settings { "Settings" } else { self.filter.title() };
        let updates = self.filter == Filter::Updates;
        let (looking, again) = if updates { (!self.asking.is_empty(), "Look for updates (F5)") } else { (self.loading, "Look again (F5)") };
        let refresh = if looking {
            div().size(px(32.)).flex().items_center().justify_center().child(spinner("loading", 16., p.text_2)).into_any_element()
        } else {
            icon_button("refresh", "refresh", again, &p).on_click(cx.listener(|this, _, w, cx| this.refresh(w, cx))).into_any_element()
        };
        let shown = self.prefs.details;
        div()
            .h(TOOLBAR)
            .flex_none()
            .flex()
            .items_center()
            .gap(px(4.))
            .pl(px(18.))
            .pr(px(8.))
            .border_b_1()
            .border_color(p.divider)
            .child(div().flex_1().text_size(px(15.)).font_weight(FontWeight::SEMIBOLD).child(title))
            .when(!self.on_settings, |d| {
                d.when(updates, |d| d.child(self.render_update_everything(&p, cx))).child(refresh).when(roomy, |d| {
                    d.child(
                        icon_button("details", "panel-right", if shown { "Hide details" } else { "Show details" }, &p)
                            .when(shown, |b| b.bg(p.pressed))
                            .on_click(cx.listener(|this, _, w, cx| this.change_prefs(|prefs| prefs.details = !prefs.details, w, cx))),
                    )
                })
            })
            .into_any_element()
    }

    fn render_list(&self, p: &Palette, window: &Window, cx: &mut Context<Self>) -> AnyElement {
        let p = *p;
        if self.rows.is_empty() && (self.filter != Filter::Updates || self.part_rows.is_empty()) {
            return self.render_empty(&p, cx);
        }
        if self.filter == Filter::Updates {
            return self.render_updates(&p, window, cx);
        }
        if self.filter == Filter::Scaled {
            return self.render_scaled(&p, window, cx);
        }
        let head = |id: &'static str, label: &'static str, column: Column, cx: &mut Context<Self>| {
            let on = self.sort.column == column;
            let arrow = if self.sort.reversed { "chevron-down" } else { "chevron-up" };
            div()
                .id(id)
                .role(Role::ColumnHeader)
                .aria_label(label)
                .flex()
                .items_center()
                .gap(px(4.))
                .cursor_pointer()
                .text_color(if on { p.text } else { p.text_2 })
                .hover(move |s| s.text_color(p.text))
                .on_click(cx.listener(move |this, _, _, cx| {
                    this.sort = this.sort.click(column);
                    this.update_rows(cx);
                }))
                .child(label)
                .when(on, |d| d.child(icon(arrow, 12., p.text_2)))
        };
        let wide = window.viewport_size().width > px(860.);
        let header = div()
            .h(px(32.))
            .flex_none()
            .flex()
            .items_center()
            .pl(px(18.))
            .pr(px(10.))
            .border_b_1()
            .border_color(p.divider)
            .text_size(px(12.))
            .child(head("by-name", "Name", Column::Name, cx).flex_1())
            .when(wide, |d| d.child(head("by-source", "From", Column::Source, cx).w(px(92.)).flex_none()))
            .child(head("by-size", "Size", Column::Size, cx).w(px(84.)).flex_none().justify_end())
            .child(head("by-date", "Updated", Column::Changed, cx).w(px(112.)).flex_none().pl(px(20.)))
            .child(div().w(if self.any_newer() { px(68.) } else { px(36.) }).flex_none());
        let now = now();
        let rows = uniform_list(
            "apps",
            self.rows.len(),
            cx.processor(move |this, range: std::ops::Range<usize>, _, cx| range.map(|row| this.render_row(row, wide, now, &p, cx)).collect::<Vec<_>>()),
        )
        .track_scroll(&self.scroll)
        .size_full()
        .py(px(6.));
        div()
            .size_full()
            .flex()
            .flex_col()
            .child(header)
            .child(div().relative().flex_1().min_h_0().child(rows).child(self.render_scrollbar(&p)))
            .into_any_element()
    }

    fn render_row(&self, row: usize, wide: bool, now: u64, p: &Palette, cx: &mut Context<Self>) -> AnyElement {
        let p = *p;
        let app = &self.apps[self.rows[row]];
        let on = self.selected.as_ref() == Some(&app.key);
        let key = app.key.clone();
        let job = self.jobs.get(&app.key);
        // Two applications can have one name; then it matters more where each lies than what it does.
        let twin = self.rows.iter().any(|i| self.apps[*i].name == app.name && self.apps[*i].key != app.key);
        let aside: SharedString = match job {
            Some(job) => job.step.clone(),
            None if twin => self.env.tilde(std::path::Path::new(&app.identifier())).into(),
            None => app.note.clone().unwrap_or_else(|| app.summary.clone()).into(),
        };
        let end = if job.is_some() {
            div().size(px(32.)).flex().items_center().justify_center().child(spinner(("job", row), 15., p.text_2)).into_any_element()
        } else if let Some(reason) = &app.locked {
            let why = reason.clone();
            div()
                .id(("locked", row))
                .role(Role::Image)
                .aria_label(why.clone())
                .size(px(32.))
                .flex()
                .items_center()
                .justify_center()
                .tooltip(tip(why, &p))
                .child(icon("lock", 14., p.text_3))
                .into_any_element()
        } else {
            let app = app.clone();
            let group = SharedString::from(format!("trash-{row}"));
            div()
                .id(("delete", row))
                .group(group.clone())
                .role(Role::Button)
                .aria_label(format!("Delete {}", app.name))
                .size(px(32.))
                .flex()
                .items_center()
                .justify_center()
                .rounded(RADIUS)
                .cursor_pointer()
                .hover(move |s| s.bg(p.danger.opacity(0.14)))
                .active(move |s| s.bg(p.danger.opacity(0.24)))
                .tooltip(tip("Delete", &p))
                .on_click(cx.listener(move |this, _, w, cx| {
                    cx.stop_propagation();
                    this.selected = Some(app.key.clone());
                    this.ask(app.clone(), w, cx);
                }))
                .child(icon("trash", 16., p.text_3).group_hover(group, move |s| s.text_color(p.danger)))
                .into_any_element()
        };
        let arrow = self.any_newer().then(|| div().size(px(32.)).flex_none().children(self.render_update_arrow(row, app, &p, cx)));
        div()
            .px(px(6.))
            .h(ROW)
            .child(
                div()
                    .id(("row", row))
                    .role(Role::Row)
                    .aria_label(app.name.clone())
                    .aria_selected(on)
                    .h(ROW)
                    .pl(px(12.))
                    .pr(px(4.))
                    .flex()
                    .items_center()
                    .rounded(RADIUS)
                    .when(on, |d| d.bg(p.pressed))
                    .when(!on, |d| d.hover(move |s| s.bg(p.hover)))
                    .when(job.is_some(), |d| d.opacity(0.6))
                    .on_click(cx.listener(move |this, _, w, cx| this.select(key.clone(), w, cx)))
                    .child(app_icon(self.pictures.get(&app.key), &app.name, app.command_line, 26., &p))
                    .child(
                        div()
                            .flex_1()
                            .min_w_0()
                            .pl(px(12.))
                            .pr(px(12.))
                            .flex()
                            .items_center()
                            .gap(px(10.))
                            .child(div().flex_none().max_w(gpui::relative(0.75)).truncate().font_weight(FontWeight::MEDIUM).child(app.name.clone()))
                            .children(app.scale.map(|scale| self.render_scale_badge(scale, &p)))
                            .child(div().flex_1().min_w_0().truncate().text_size(px(12.)).text_color(p.text_3).child(aside)),
                    )
                    .when(wide, |d| d.child(div().w(px(92.)).flex_none().text_size(px(12.)).text_color(p.text_2).child(app.source.label())))
                    .child(
                        div()
                            .w(px(84.))
                            .flex_none()
                            .flex()
                            .justify_end()
                            .text_size(px(12.))
                            .text_color(p.text_2)
                            .child(app.size.map(human_size).unwrap_or_else(|| "–".into())),
                    )
                    .child(div().w(px(112.)).flex_none().pl(px(20.)).text_size(px(12.)).text_color(p.text_2).child(list::when(app.changed, now)))
                    .children(arrow)
                    .child(div().w(px(36.)).flex_none().flex().justify_end().child(end)),
            )
            .into_any_element()
    }

    /// Whether the list needs room for the arrows of those that can be updated.
    fn any_newer(&self) -> bool {
        self.apps.iter().any(|a| a.update.is_some())
    }

    pub fn render_scrollbar(&self, p: &Palette) -> AnyElement {
        let (scroll, color) = (self.scroll.clone(), p.text_3.opacity(0.7));
        // Drawn from where the list is now, after it has been laid out.
        canvas(
            |_, _, _| {},
            move |bounds, _, window, _| {
                let state = scroll.0.borrow();
                let hidden = state.base_handle.max_offset().y;
                if hidden <= px(0.) {
                    return;
                }
                let tall = bounds.size.height - px(8.);
                let thumb = (tall * (bounds.size.height / (bounds.size.height + hidden))).max(px(28.));
                let along = (-state.base_handle.offset().y / hidden).clamp(0., 1.);
                let top = bounds.top() + px(4.) + (tall - thumb) * along;
                let area = gpui::Bounds::new(gpui::point(bounds.left(), top), gpui::size(px(4.), thumb));
                window.paint_quad(gpui::fill(area, color).corner_radii(px(2.)));
            },
        )
        .absolute()
        .top_0()
        .bottom_0()
        .right(px(2.))
        .w(px(4.))
        .into_any_element()
    }

    fn render_empty(&self, p: &Palette, cx: &mut Context<Self>) -> AnyElement {
        let query = self.search.read(cx).text().to_owned();
        let (picture, title, text) = if self.loading {
            (None, "Looking for your apps".to_owned(), "Debian, Flatpak, Snap, AppImage and those installed by hand.".to_owned())
        } else if !query.is_empty() {
            (
                Some("search"),
                format!("Nothing found for “{query}”"),
                if self.filter == Filter::All { "Try part of the name.".into() } else { format!("Only “{}” was searched.", self.filter.title()) },
            )
        } else if self.filter == Filter::Updates {
            self.no_updates()
        } else if self.filter == Filter::Scaled {
            let text = "They all follow the screen. Select an app to give it another scale in the panel on the right.".to_owned();
            (Some("scaling"), "No app has its own scale".to_owned(), text)
        } else {
            (Some("package"), "Nothing here".to_owned(), "No application on this computer was installed this way.".to_owned())
        };
        div()
            .size_full()
            .flex()
            .flex_col()
            .items_center()
            .justify_center()
            .gap(px(8.))
            .child(match picture {
                Some(name) => icon(name, 28., p.text_3).into_any_element(),
                None => spinner("looking", 26., p.text_3),
            })
            .child(div().pt(px(4.)).text_size(px(15.)).font_weight(FontWeight::SEMIBOLD).child(title))
            .child(div().text_size(px(12.)).text_color(p.text_2).child(text))
            .when(query.is_empty() && self.filter == Filter::Updates && self.asking.is_empty() && !self.loading, |d| {
                let again = ui::button("look-again", "Look again", ui::Kind::Plain, true, p);
                d.child(div().pt(px(8.)).child(again.on_click(cx.listener(|this, _, w, cx| this.refresh(w, cx)))))
            })
            .when(!self.loading && query.is_empty() && self.filter == Filter::Scaled, |d| {
                d.child(div().pt(px(8.)).child(ui::button("choose-app", "Choose an app", ui::Kind::Plain, true, p).on_click(cx.listener(|this, _, w, cx| {
                    this.change_prefs(|prefs| prefs.details = true, w, cx);
                    this.show(Filter::All, cx);
                }))))
            })
            .into_any_element()
    }

    fn render_details(&self, p: &Palette, cx: &mut Context<Self>) -> AnyElement {
        let p = *p;
        let pane =
            div().id("details-pane").w(DETAILS).flex_none().h_full().overflow_y_scroll().border_l_1().border_color(p.divider).p(px(18.)).flex().flex_col();
        let Some(app) = self.selected_app().cloned() else {
            let overview = if self.filter == Filter::Updates { self.render_update_overview(&p) } else { self.render_overview(&p) };
            return pane.child(overview).into_any_element();
        };
        let fact = |label: &'static str, value: String| {
            div()
                .flex()
                .gap(px(10.))
                .text_size(px(12.))
                .line_height(px(18.))
                .child(div().w(px(66.)).flex_none().text_color(p.text_3).child(label))
                .child(div().flex_1().min_w_0().text_color(p.text).child(value))
        };
        let place = match &app.handle {
            app_manager_core::Handle::AppImage { file } => Some(file.clone()),
            app_manager_core::Handle::Manual { files } => files.first().or(app.launchers.first()).cloned(),
            _ => app.programs.first().cloned(),
        };
        let id = match app.source {
            Source::Debian => Some("Package"),
            Source::Flatpak => Some("App ID"),
            Source::Snap => Some("Snap"),
            _ => None,
        };
        let busy = self.jobs.contains_key(&app.key);
        let ask = app.clone();
        let delete = ui::button("delete-this", "Delete…", ui::Kind::Plain, app.locked.is_none() && !busy, &p)
            .w_full()
            .when(app.locked.is_none(), |b| b.text_color(p.danger))
            .when(app.locked.is_none() && !busy, |b| b.on_click(cx.listener(move |this, _, w, cx| this.ask(ask.clone(), w, cx))));
        pane.gap(px(14.))
            .child(app_icon(self.pictures.get(&app.key), &app.name, app.command_line, 56., &p))
            .child(
                div()
                    .flex()
                    .flex_col()
                    .gap(px(4.))
                    .child(div().text_size(px(15.)).font_weight(FontWeight::SEMIBOLD).line_height(px(21.)).child(app.name.clone()))
                    .when(!app.summary.is_empty(), |d| d.child(div().text_size(px(12.)).line_height(px(18.)).text_color(p.text_2).child(app.summary.clone()))),
            )
            .child(
                div()
                    .py(px(12.))
                    .border_y_1()
                    .border_color(p.divider)
                    .flex()
                    .flex_col()
                    .gap(px(6.))
                    .child(fact("From", Filter::From(app.source).title().into()))
                    .children(id.map(|label| fact(label, app.identifier())))
                    .when(!app.version.is_empty(), |d| d.child(fact("Version", app.version.clone())))
                    .children(app.size.map(|s| fact("Size", human_size(s))))
                    .child(fact("Updated", list::when(app.changed, now())))
                    .children(place.as_ref().map(|path| fact("Location", self.env.tilde(path)))),
            )
            .child(self.render_update(&app, &p, cx))
            .when(app.scalable, |d| d.child(self.render_scale(&app, &p, cx)))
            .children(app.locked.clone().or(app.note.clone()).map(|text| {
                let picture = if app.locked.is_some() { "lock" } else { "info" };
                div()
                    .flex()
                    .gap(px(8.))
                    .text_size(px(12.))
                    .line_height(px(18.))
                    .text_color(p.text_2)
                    .child(div().pt(px(2.)).child(icon(picture, 14., p.text_3)))
                    .child(div().flex_1().min_w_0().child(text))
            }))
            .child(div().flex().flex_col().gap(px(8.)).child(delete).children(
                place.map(|path| ui::button("reveal", "Show in Files", ui::Kind::Plain, true, &p).w_full().on_click(move |_, _, cx| cx.reveal_path(&path))),
            ))
            .into_any_element()
    }

    /// With nothing selected: how much room each source takes.
    fn render_overview(&self, p: &Palette) -> AnyElement {
        if self.first_look() {
            return div().into_any_element();
        }
        let of = |s: Source| self.apps.iter().filter(|a| a.source == s).filter_map(|a| a.size).sum::<u64>();
        let total: u64 = Source::ALL.into_iter().map(of).sum();
        let most = Source::ALL.into_iter().map(of).max().unwrap_or(0).max(1);
        let rows = Source::ALL.into_iter().filter(|s| of(*s) > 0).map(|s| {
            div()
                .flex()
                .flex_col()
                .gap(px(6.))
                .child(
                    div().flex().justify_between().text_size(px(12.)).child(Filter::From(s).title()).child(div().text_color(p.text_2).child(human_size(of(s)))),
                )
                .child(bar(of(s) as f32 / most as f32, px(3.), p.accent, p))
        });
        div()
            .flex()
            .flex_col()
            .gap(px(14.))
            .child(
                div()
                    .child(div().text_size(px(12.)).text_color(p.text_2).child("Space used by apps"))
                    .child(div().text_size(px(22.)).line_height(px(30.)).font_weight(FontWeight::SEMIBOLD).child(human_size(total))),
            )
            .children(rows)
            .child(
                div()
                    .pt(px(4.))
                    .text_size(px(12.))
                    .line_height(px(18.))
                    .text_color(p.text_3)
                    .child("Without their data and shared runtimes. Select an app to see more about it."),
            )
            .into_any_element()
    }

    fn render_status(&self, p: &Palette, cx: &mut Context<Self>) -> AnyElement {
        let size: u64 = self.rows.iter().filter_map(|i| self.apps[*i].size).sum();
        let count = self.rows.len();
        let left = if self.on_settings || self.first_look() {
            String::new()
        } else if self.filter == Filter::Updates {
            self.updates_in_short()
        } else {
            format!("{count} {} · {}", if count == 1 { "app" } else { "apps" }, human_size(size))
        };
        let job = self.jobs.iter().find(|(_, j)| j.step.as_ref() != WAITING);
        let waiting = self.waiting.len();
        div()
            .id("status")
            .role(Role::Status)
            .h(px(32.))
            .flex_none()
            .flex()
            .items_center()
            .px(px(18.))
            .gap(px(12.))
            .border_t_1()
            .border_color(p.divider)
            .text_size(px(12.))
            .text_color(p.text_2)
            .child(div().flex_1().min_w_0().truncate().child(left))
            .when(self.filter == Filter::Scaled && !self.on_settings && count > 0, |d| d.child(self.render_when_it_counts(p)))
            .children(job.map(|(key, job)| {
                let key = key.clone();
                div()
                    .flex()
                    .items_center()
                    .gap(px(10.))
                    .child(div().text_color(p.text).child(job.step.clone()))
                    .children(job.percent.map(|percent| div().w(px(120.)).child(bar(percent / 100., px(4.), p.accent, p))))
                    .children(job.percent.map(|percent| format!("{percent:.0} %")))
                    .children(job.stop.clone().filter(|stop| job.can_stop && !stop.asked()).map(|stop| {
                        icon_button("stop", "x", "Stop", p).size(px(24.)).on_click(cx.listener(move |this, _, _, cx| {
                            stop.ask();
                            if let Some(job) = this.jobs.get_mut(&key) {
                                (job.step, job.percent) = ("Stopping".into(), None);
                            }
                            cx.notify();
                        }))
                    }))
                    .when(waiting > 0, |d| d.child(format!("{waiting} more")))
            }))
            .into_any_element()
    }
}

/// Shows the right pointer over the margin around the window.
fn resize_border(margin: Pixels) -> impl IntoElement {
    canvas(
        |bounds, window, _| window.insert_hitbox(bounds, HitboxBehavior::Normal),
        move |_, hitbox, window, _| {
            let Some(edge) = edge_at(window.mouse_position(), margin, window.viewport_size()) else { return };
            let style = match edge {
                ResizeEdge::Top | ResizeEdge::Bottom => CursorStyle::ResizeUpDown,
                ResizeEdge::Left | ResizeEdge::Right => CursorStyle::ResizeLeftRight,
                ResizeEdge::TopLeft | ResizeEdge::BottomRight => CursorStyle::ResizeUpLeftDownRight,
                ResizeEdge::TopRight | ResizeEdge::BottomLeft => CursorStyle::ResizeUpRightDownLeft,
            };
            window.set_cursor_style(style, &hitbox);
        },
    )
    .absolute()
    .inset_0()
}

fn edge_at(at: Point<Pixels>, margin: Pixels, size: Size<Pixels>) -> Option<ResizeEdge> {
    // The corners reach a little further in, or they would be hard to hit.
    let near = |v: Pixels, end: Pixels, reach: Pixels| (v < reach, v > end - reach);
    let ((left, right), (top, bottom)) = (near(at.x, size.width, margin), near(at.y, size.height, margin));
    if !(left || right || top || bottom) {
        return None;
    }
    let corner = margin * 1.6;
    let ((l, r), (t, b)) = (near(at.x, size.width, corner), near(at.y, size.height, corner));
    Some(match (l, r, t, b) {
        (true, _, true, _) => ResizeEdge::TopLeft,
        (_, true, true, _) => ResizeEdge::TopRight,
        (true, _, _, true) => ResizeEdge::BottomLeft,
        (_, true, _, true) => ResizeEdge::BottomRight,
        _ if top => ResizeEdge::Top,
        _ if bottom => ResizeEdge::Bottom,
        _ if left => ResizeEdge::Left,
        _ => ResizeEdge::Right,
    })
}
