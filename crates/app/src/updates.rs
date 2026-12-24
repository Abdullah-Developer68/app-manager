//! Looking for updates and installing them: in the details pane, in the list, and all of them on a page of their own.

use crate::{
    app::{EVERYTHING, Manager, Work, source_icon},
    list::{Filter, when},
    theme::{Palette, ROW},
    ui::{Kind, app_icon, bar, button, icon, icon_button, spinner},
};
use app_manager_core::{
    App, Source, human_size,
    update::{self, Offer, Standing},
};
use gpui::{AnyElement, Context, FontWeight, Role, SharedString, Window, div, prelude::*, px, uniform_list};
use std::{sync::Arc, time::Duration};

/// The window comes first; what is new can wait a moment.
const AFTER_START: Duration = Duration::from_millis(1_200);

/// `1:3.0.20-3` without what stands before the colon: it only tells apt how to compare.
fn without_epoch(version: &str) -> &str {
    version.split_once(':').filter(|(epoch, _)| epoch.parse::<u32>().is_ok()).map_or(version, |(_, rest)| rest)
}

/// `3.0.20-3 → 3.0.21-1`.
fn versions(offer: &Offer) -> String {
    match (without_epoch(&offer.old), without_epoch(&offer.new)) {
        (_, "") => "Newer build".into(),
        ("", new) => new.into(),
        (old, new) if old == new => format!("{new}, newer build"),
        (old, new) => format!("{old} → {new}"),
    }
}

/// The same for a row, where there is little room: `3.0.20 → 3.0.21`, or the whole new version when only the packaging has changed.
fn versions_in_short(offer: &Offer) -> String {
    if offer.source != Source::Debian {
        return versions(offer);
    }
    // `30.2.3+dfsg-3~bpo24.04.1` is version 30.2.3 of the program.
    let program = |version: &str| {
        without_epoch(version).rsplit_once('-').map_or(without_epoch(version), |(program, _)| program).split(['+', '~']).next().unwrap_or("").to_owned()
    };
    match (program(&offer.old), program(&offer.new)) {
        (old, new) if old.is_empty() || new.is_empty() || old == new => without_epoch(&offer.new).into(),
        (old, new) => format!("{old} → {new}"),
    }
}

/// What has to be fetched. Nothing, when it lies on the disk already.
fn fetched(offer: &Offer) -> String {
    match offer.download {
        Some(0) => "Ready".into(),
        Some(size) => human_size(size),
        None => "–".into(),
    }
}

impl Manager {
    /// Shortly after the start, for the sources whose last answer is old.
    pub fn look_for_updates_soon(&self, cx: &mut Context<Self>) {
        cx.spawn(async move |this, cx| {
            cx.background_executor().timer(AFTER_START).await;
            let _ = this.update(cx, |this, cx| {
                let sources = update::overdue(&this.found).into_iter().filter(|source| !this.asking.contains_key(source)).collect();
                this.look_for_updates(sources, false, cx);
            });
        })
        .detach();
    }

    /// Asks `sources` what is new; with `lists`, after getting new package lists for apt.
    pub fn look_for_updates(&mut self, sources: Vec<Source>, lists: bool, cx: &mut Context<Self>) {
        for source in sources {
            // The question that is running may be from before something was installed, and a second one next to it could read package lists
            // that are just being replaced. So it is asked again afterwards.
            if let Some(again) = self.asking.get_mut(&source) {
                *again = Some(again.unwrap_or(false) || lists);
                continue;
            }
            self.asking.insert(source, None);
            let (send, answer) = async_channel::bounded(1);
            let env = self.env.clone();
            // Its own thread: this waits for the network.
            std::thread::spawn(move || {
                let trouble = if lists && source == Source::Debian { update::refresh().err() } else { None };
                let mut checked = update::check(source, &env);
                if let Some(app_manager_core::run::Failure::Failed(reason)) = trouble {
                    checked.problem = checked.problem.or(Some(reason));
                }
                let _ = send.send_blocking(checked);
            });
            cx.spawn(async move |this, cx| {
                let Ok(checked) = answer.recv().await else { return };
                let _ = this.update(cx, |this, cx| {
                    if let Some(lists) = this.asking.remove(&source).flatten() {
                        return this.look_for_updates(vec![source], lists, cx);
                    }
                    update::learn(&mut this.found, source, checked);
                    this.found_changed(cx);
                });
            })
            .detach();
        }
        cx.notify();
    }

    /// Brings the list and the saved copy in line with `found`.
    pub fn found_changed(&mut self, cx: &mut Context<Self>) {
        let (found, env) = (self.found.clone(), self.env.clone());
        cx.background_spawn(async move { update::save(&found, &env) }).detach();
        let apps: &mut Vec<App> = Arc::make_mut(&mut self.apps);
        update::mark(apps, &self.found);
        self.update_rows(cx);
    }

    /// What was just installed is not on offer any more, even before the sources have been asked again.
    pub fn forget_offers(&mut self, of: impl Fn(&Offer) -> bool, cx: &mut Context<Self>) {
        for checked in self.found.values_mut() {
            checked.offers.retain(|offer| !of(offer));
        }
        self.found_changed(cx);
    }

    fn update_app(&mut self, app: App, cx: &mut Context<Self>) {
        self.enqueue(Work::Update(app), cx);
    }

    /// Whether `app` can be updated by a click now.
    fn can_update(&self, app: &App) -> bool {
        app.update.is_some() && !self.jobs.contains_key(&app.key) && !self.jobs.contains_key(EVERYTHING)
    }

    /// All updates there are, applications and parts.
    pub fn offers(&self) -> impl Iterator<Item = &Offer> {
        self.apps.iter().filter_map(|a| a.update.as_ref()).chain(&self.parts)
    }

    fn checked_when(&self, now: u64) -> Option<String> {
        let oldest = self.found.values().map(|c| c.at).min()?;
        (self.found.len() == update::SOURCES.len()).then(|| when(Some(oldest), now).to_lowercase())
    }

    pub fn render_update_everything(&self, p: &Palette, cx: &mut Context<Self>) -> AnyElement {
        let busy = self.jobs.contains_key(EVERYTHING);
        let ready = !busy && self.offers().next().is_some();
        button("update-everything", if busy { "Updating…" } else { "Update everything" }, Kind::Accent, ready, p)
            .h(px(30.))
            .px(px(14.))
            .mr(px(6.))
            .when(ready, |b| b.on_click(cx.listener(|this, _, _, cx| this.enqueue(Work::UpdateAll, cx))))
            .into_any_element()
    }

    /// The arrow in the row of an application on the other pages.
    pub fn render_update_arrow(&self, row: usize, app: &App, p: &Palette, cx: &mut Context<Self>) -> Option<AnyElement> {
        let offer = app.update.as_ref().filter(|_| self.can_update(app))?;
        let label = format!("Update {}: {}", app.name, versions(offer));
        let wanted = app.clone();
        let arrow = icon_button(("update", row), "update", label, p).on_click(cx.listener(move |this, _, _, cx| {
            cx.stop_propagation();
            this.update_app(wanted.clone(), cx);
        }));
        Some(arrow.into_any_element())
    }

    /// The page with everything that can be updated: applications first, then what belongs to none.
    pub fn render_updates(&self, p: &Palette, window: &Window, cx: &mut Context<Self>) -> AnyElement {
        let p = *p;
        let wide = window.viewport_size().width > px(860.);
        let head = |label: &'static str| div().id(label).role(Role::ColumnHeader).aria_label(label).child(label);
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
            .text_color(p.text_2)
            .child(head("Name").flex_1())
            .when(wide, |d| d.child(head("From").w(px(80.)).flex_none()))
            .child(head("Download").w(px(76.)).flex_none().flex().justify_end())
            .child(div().w(px(98.)).flex_none());
        let (apps, parts) = (self.rows.len(), self.part_rows.len());
        let rows = uniform_list(
            "updates",
            apps + if parts > 0 { parts + 1 } else { 0 },
            cx.processor(move |this, range: std::ops::Range<usize>, _, cx| {
                range
                    .map(|row| match row.checked_sub(apps) {
                        None => this.render_update_row(row, wide, &p, cx),
                        Some(0) => this.render_parts_head(&p),
                        Some(part) => this.render_part(part - 1, wide, &p),
                    })
                    .collect::<Vec<_>>()
            }),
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

    fn render_update_row(&self, row: usize, wide: bool, p: &Palette, cx: &mut Context<Self>) -> AnyElement {
        let p = *p;
        let app = &self.apps[self.rows[row]];
        let Some(offer) = &app.update else { return div().h(ROW).into_any_element() };
        let on = self.selected.as_ref() == Some(&app.key);
        let job = self.jobs.get(&app.key);
        let (key, wanted, ready) = (app.key.clone(), app.clone(), self.can_update(app));
        let end = if job.is_some() {
            div().w(px(80.)).flex().justify_center().child(spinner(("updating", row), 15., p.text_2)).into_any_element()
        } else {
            button(("update-row", row), "Update", Kind::Plain, ready, &p)
                .aria_label(format!("Update {}", app.name))
                .h(px(28.))
                .w(px(80.))
                .px(px(0.))
                .text_size(px(12.))
                .when(ready, |b| {
                    b.on_click(cx.listener(move |this, _, _, cx| {
                        cx.stop_propagation();
                        this.update_app(wanted.clone(), cx);
                    }))
                })
                .into_any_element()
        };
        let aside: SharedString = job.map_or_else(|| versions_in_short(offer).into(), |job| job.step.clone());
        div()
            .px(px(6.))
            .h(ROW)
            .child(
                div()
                    .id(("update-app", row))
                    .role(Role::Row)
                    .aria_label(app.name.clone())
                    .aria_selected(on)
                    .h(ROW)
                    .pl(px(12.))
                    .pr(px(4.))
                    .flex()
                    .items_center()
                    .rounded(px(8.))
                    .when(on, |d| d.bg(p.pressed))
                    .when(!on, |d| d.hover(move |s| s.bg(p.hover)))
                    .on_click(cx.listener(move |this, _, w, cx| this.select(key.clone(), w, cx)))
                    .child(app_icon(self.pictures.get(&app.key), &app.name, app.command_line, 26., &p))
                    .child(name_and_versions(app.name.clone().into(), aside, &p))
                    .when(wide, |d| d.child(cell(80., app.source.label().into(), &p)))
                    .child(cell(76., fetched(offer), &p).flex().justify_end())
                    .child(div().w(px(98.)).flex_none().flex().justify_end().child(end)),
            )
            .into_any_element()
    }

    fn render_parts_head(&self, p: &Palette) -> AnyElement {
        div()
            .w_full()
            .h(ROW)
            .px(px(18.))
            .pb(px(8.))
            .flex()
            .items_end()
            .gap(px(10.))
            .child(div().flex_none().text_size(px(11.)).font_weight(FontWeight::SEMIBOLD).text_color(p.text_2).child("System and shared parts"))
            .child(div().flex_1().min_w_0().truncate().text_size(px(11.)).text_color(p.text_3).child("They come with “Update everything”"))
            .into_any_element()
    }

    fn render_part(&self, part: usize, wide: bool, p: &Palette) -> AnyElement {
        let Some(offer) = self.part_rows.get(part).and_then(|i| self.parts.get(*i)) else { return div().h(ROW).into_any_element() };
        div()
            .id(("part", part))
            .role(Role::Row)
            .aria_label(offer.name.clone())
            .w_full()
            .h(ROW)
            .pl(px(18.))
            .pr(px(10.))
            .flex()
            .items_center()
            .child(div().size(px(26.)).flex_none().flex().items_center().justify_center().child(icon(source_icon(offer.source), 16., p.text_3)))
            .child(name_and_versions(offer.name.clone().into(), versions_in_short(offer).into(), p))
            .when(wide, |d| d.child(cell(80., offer.source.label().into(), p)))
            .child(cell(76., fetched(offer), p).flex().justify_end())
            .child(div().w(px(98.)).flex_none())
            .into_any_element()
    }

    /// The part of the details pane about the version of one application.
    pub fn render_update(&self, app: &App, p: &Palette, cx: &mut Context<Self>) -> AnyElement {
        let section = div().pb(px(14.)).border_b_1().border_color(p.divider).flex().flex_col().gap(px(8.));
        let section = section.child(div().text_size(px(12.)).text_color(p.text_3).child("Update"));
        let line = |picture: AnyElement, text: String| {
            div()
                .flex()
                .gap(px(8.))
                .text_size(px(12.))
                .line_height(px(18.))
                .text_color(p.text_2)
                .child(div().pt(px(2.)).child(picture))
                .child(div().flex_1().min_w_0().child(text))
        };
        let info = |text: String| line(icon("info", 14., p.text_3).into_any_element(), text);
        if let Some(job) = self.jobs.get(&app.key).filter(|job| job.updates) {
            return section
                .child(line(spinner("update-job", 14., p.text_2), job.step.to_string()))
                .child(bar(job.percent.unwrap_or(0.) / 100., px(4.), p.accent, p))
                .into_any_element();
        }
        let asking = self.asking.contains_key(&app.source);
        let content = match update::standing(app, &self.found) {
            Standing::Newer => {
                let (wanted, ready) = (app.clone(), self.can_update(app));
                let offer = app.update.as_ref();
                let size = offer.and_then(|o| o.download).filter(|size| *size > 0).map(|size| format!(", {} to download", human_size(size)));
                let text = format!("{}{}", offer.map(versions).unwrap_or_default(), size.unwrap_or_default());
                return section
                    .child(line(icon("update", 14., p.accent).into_any_element(), text))
                    .child(
                        button("update-this", if ready { "Update" } else { "Waiting" }, Kind::Accent, ready, p)
                            .w_full()
                            .when(ready, |b| b.on_click(cx.listener(move |this, _, _, cx| this.update_app(wanted.clone(), cx)))),
                    )
                    .into_any_element();
            }
            _ if asking => line(spinner("asking", 14., p.text_2), "Looking for a newer version…".into()),
            Standing::Unknown => info("Not looked for yet.".into()),
            Standing::Latest { at } => {
                let text = format!("Up to date. Checked {}.", when(Some(at), crate::app::now()).to_lowercase());
                line(icon("check-circle", 14., p.accent).into_any_element(), text)
            }
            Standing::Held => {
                info("There is a newer version, but apt waits with it: it reaches computers in stages, or something would have to go for it.".into())
            }
            Standing::NoSource => info(
                "No package source on this computer has it. It was installed from a file, or its source was switched off, as system upgrades do. \
                 Get newer versions from its website."
                    .into(),
            ),
            Standing::ByItself => info("No package manager knows it. It updates itself, or comes from its website.".into()),
            Standing::Failed(problem) => line(icon("alert", 14., p.warn).into_any_element(), format!("Could not look for updates. {problem}")),
        };
        section.child(content).into_any_element()
    }

    /// In the details pane of the page while nothing is selected.
    pub fn render_update_overview(&self, p: &Palette) -> AnyElement {
        let of = |source: Source| {
            let offers: Vec<&Offer> = self.offers().filter(|o| o.source == source).collect();
            (offers.len(), offers.iter().filter_map(|o| o.download).sum::<u64>())
        };
        let total: u64 = update::SOURCES.into_iter().map(|s| of(s).1).sum();
        let rows = update::SOURCES.into_iter().filter(|s| of(*s).0 > 0).map(|source| {
            let (count, size) = of(source);
            let sum = if size > 0 { format!("{count} · {}", human_size(size)) } else { count.to_string() };
            div().flex().justify_between().text_size(px(12.)).child(Filter::From(source).title()).child(div().text_color(p.text_2).child(sum))
        });
        let note = |picture: &'static str, color: gpui::Hsla, text: String| {
            div()
                .flex()
                .gap(px(8.))
                .text_size(px(12.))
                .line_height(px(18.))
                .text_color(p.text_2)
                .child(div().pt(px(2.)).child(icon(picture, 14., color)))
                .child(div().flex_1().min_w_0().child(text))
        };
        let problems = self.found.iter().filter_map(|(source, c)| Some(format!("{}: {}", source.label(), c.problem.as_ref()?)));
        let held: usize = self.found.values().map(|c| c.held.len()).sum();
        let what = if held == 1 { "1 more is held back by apt for now.".to_owned() } else { format!("{held} more are held back by apt for now.") };
        div()
            .flex()
            .flex_col()
            .gap(px(14.))
            .child(
                div()
                    .child(div().text_size(px(12.)).text_color(p.text_2).child("To download"))
                    .child(div().text_size(px(22.)).line_height(px(30.)).font_weight(FontWeight::SEMIBOLD).child(human_size(total))),
            )
            .children(rows)
            .children(problems.map(|text| note("alert", p.warn, text)))
            .when(held > 0, |d| d.child(note("info", p.text_3, what)))
            .when(self.restart, |d| d.child(note("restore", p.warn, "An update counts from the next start: restart the computer when it suits you.".into())))
            .child(
                div()
                    .pt(px(4.))
                    .text_size(px(12.))
                    .line_height(px(18.))
                    .text_color(p.text_3)
                    .child("Update single apps in the list, or everything at once: apps, shared parts and the system. Nothing is removed for an update."),
            )
            .into_any_element()
    }

    /// `12 updates · 340 MB to download · checked 5 min ago`, for the status bar.
    pub fn updates_in_short(&self) -> String {
        let shown = self.rows.iter().filter_map(|i| self.apps[*i].update.as_ref()).chain(self.part_rows.iter().filter_map(|i| self.parts.get(*i)));
        let (count, size) = shown.fold((0, 0), |(count, size), offer| (count + 1, size + offer.download.unwrap_or(0)));
        let checked =
            if self.asking.is_empty() { self.checked_when(crate::app::now()).map(|w| format!("checked {w}")) } else { Some("looking for more".into()) };
        let mut facts = vec![if count == 1 { "1 update".to_owned() } else { format!("{count} updates") }];
        facts.extend((size > 0).then(|| format!("{} to download", human_size(size))));
        facts.extend(checked);
        facts.join(" · ")
    }

    /// Picture, title and text for the page when there is nothing on it.
    pub fn no_updates(&self) -> (Option<&'static str>, String, String) {
        let problems: Vec<&String> = self.found.values().filter_map(|c| c.problem.as_ref()).collect();
        if !self.asking.is_empty() || self.found.is_empty() {
            (None, "Looking for updates".into(), "Debian packages, Flatpak and Snap are being asked. This takes a few seconds.".into())
        } else if let Some(problem) = problems.first() {
            (Some("alert"), "Could not look for all updates".into(), (*problem).clone())
        } else {
            let checked = self.checked_when(crate::app::now()).map(|w| format!("Checked {w}.")).unwrap_or_default();
            (Some("check-circle"), "Everything is up to date".into(), checked)
        }
    }
}

fn name_and_versions(name: SharedString, aside: SharedString, p: &Palette) -> impl IntoElement {
    div()
        .flex_1()
        .min_w_0()
        .px(px(12.))
        .flex()
        .items_center()
        .gap(px(10.))
        .child(div().flex_none().max_w(gpui::relative(0.65)).truncate().font_weight(FontWeight::MEDIUM).child(name))
        .child(div().flex_1().min_w_0().truncate().text_size(px(12.)).text_color(p.text_3).child(aside))
}

fn cell(width: f32, text: String, p: &Palette) -> gpui::Div {
    div().w(px(width)).flex_none().text_size(px(12.)).text_color(p.text_2).child(text)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn versions_are_short() {
        let of = |old: &str, new: &str| {
            versions(&Offer { key: String::new(), name: String::new(), source: Source::Debian, old: old.into(), new: new.into(), download: None })
        };
        assert_eq!(of("1:3.0.20-3", "1:3.0.21-1"), "3.0.20-3 → 3.0.21-1");
        assert_eq!(of("", "7.0.0-60"), "7.0.0-60");
        assert_eq!(of("1.2", "1.2"), "1.2, newer build");
        assert_eq!(of("", ""), "Newer build");
        assert_eq!(of("a:1", "a:2"), "a:1 → a:2");
        let short = |old: &str, new: &str| {
            versions_in_short(&Offer { key: String::new(), name: String::new(), source: Source::Debian, old: old.into(), new: new.into(), download: None })
        };
        assert_eq!(short("1:3.0.20-3", "1:3.0.21-1"), "3.0.20 → 3.0.21");
        assert_eq!(short("30.2.3+dfsg-3~bpo24.04.1", "30.3.0+dfsg-1"), "30.2.3 → 30.3.0");
        assert_eq!(short("8.5.0-2ubuntu10.17", "8.5.0-2ubuntu10.18"), "8.5.0-2ubuntu10.18");
        assert_eq!(short("", "7.0.0-60.62"), "7.0.0-60.62");
    }
}
