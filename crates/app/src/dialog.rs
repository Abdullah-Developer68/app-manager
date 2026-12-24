//! The question before anything is deleted, with everything that would go along listed in it.

use crate::{
    app::{Manager, Work},
    theme::{PANEL_RADIUS, Palette, RADIUS},
    ui::{Kind, app_icon, button, checkbox, icon, radio, ring, spinner},
};
use app_manager_core::{
    App, Handle, Source, human_size,
    leftovers::{Leftover, disk_usage},
    plan,
    plan::Plan,
};
use gpui::{AnyElement, BoxShadow, Context, FocusHandle, FontWeight, Role, SharedString, Toggled, Window, div, prelude::*, px};
use std::{collections::HashSet, path::PathBuf};

pub struct Dialog {
    pub app: App,
    pub with_data: bool,
    /// What apt and the home folder have to say about it. `None` while that is being worked out.
    pub plan: Option<Result<Plan, String>>,
    pub ticked: HashSet<PathBuf>,
    pub focus: FocusHandle,
    before: Option<FocusHandle>,
}

impl Manager {
    pub fn ask(&mut self, app: App, window: &mut Window, cx: &mut Context<Self>) {
        if self.jobs.contains_key(&app.key) {
            return;
        }
        let focus = cx.focus_handle();
        let before = window.focused(cx);
        window.focus(&focus, cx);
        let (env, all, wanted) = (self.env.clone(), self.apps.clone(), app.clone());
        let plan = cx.background_spawn(async move { plan::make(&wanted, &all, &env).map_err(|e| e.to_string()) });
        let key = app.key.clone();
        cx.spawn(async move |this, cx| {
            let plan = plan.await;
            let _ = this.update(cx, |this, cx| {
                // (it may have been closed, or opened for another one, by now)
                if let Some(dialog) = this.dialog.as_mut().filter(|d| d.app.key == key) {
                    if let Ok(plan) = &plan {
                        dialog.ticked = plan.data.iter().filter(|l| l.sure).map(|l| l.path.clone()).collect();
                        for item in &plan.data {
                            Self::measure(key.clone(), item.path.clone(), cx);
                        }
                    }
                    dialog.plan = Some(plan);
                    cx.notify();
                }
            });
        })
        .detach();
        self.dialog = Some(Dialog { with_data: self.prefs.with_data, plan: None, ticked: HashSet::new(), focus, before, app });
        cx.notify();
    }

    /// Finds out how large a data folder is, after the dialog is already usable: some hold a million files.
    fn measure(key: String, path: PathBuf, cx: &mut Context<Self>) {
        let target = path.clone();
        let size = cx.background_spawn(async move { disk_usage(&target) });
        cx.spawn(async move |this, cx| {
            let size = size.await;
            let _ = this.update(cx, |this, cx| {
                if let Some(Dialog { plan: Some(Ok(plan)), .. }) = this.dialog.as_mut().filter(|d| d.app.key == key) {
                    plan.data.iter_mut().filter(|l| l.path == path).for_each(|l| l.size = Some(size));
                    cx.notify();
                }
            });
        })
        .detach();
    }

    pub fn close_dialog(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if let Some(dialog) = self.dialog.take() {
            window.focus(&dialog.before.unwrap_or(self.focus.clone()), cx);
        }
        cx.notify();
    }

    fn confirm(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        let Some(Dialog { app, with_data, plan: Some(Ok(plan)), ticked, .. }) = self.dialog.take() else { return };
        window.focus(&self.focus.clone(), cx);
        self.enqueue(Work::Delete(app, plan, with_data.then(|| ticked.into_iter().collect())), cx);
    }

    pub fn render_dialog(&self, dialog: &Dialog, p: &Palette, window: &Window, cx: &mut Context<Self>) -> AnyElement {
        let p = *p;
        let app = &dialog.app;
        let refused = matches!(dialog.plan, Some(Err(_)));
        let kind = match app.source {
            Source::Debian => "Debian package",
            Source::Manual => "Installed by hand",
            other => other.label(),
        };
        let mut facts = vec![kind.to_owned()];
        facts.extend(app.size.map(human_size));
        if app.source == Source::Debian {
            facts.push(app.identifier());
        }

        let header = div().flex().items_center().gap(px(14.)).child(app_icon(self.pictures.get(&app.key), &app.name, app.command_line, 44., &p)).child(
            div()
                .flex_1()
                .min_w_0()
                .child(div().text_size(px(17.)).font_weight(FontWeight::SEMIBOLD).line_height(px(24.)).child(if refused {
                    format!("{} can’t be deleted", app.name)
                } else {
                    format!("Delete {}?", app.name)
                }))
                .child(div().text_size(px(12.)).text_color(p.text_2).truncate().child(facts.join(" · "))),
        );

        let body: Vec<AnyElement> = match &dialog.plan {
            Some(Err(reason)) => vec![note(&p, "lock", p.text_2, reason.clone().into())],
            plan => {
                let plan = plan.as_ref().and_then(|r| r.as_ref().ok());
                let mut parts = vec![self.choices(dialog, plan, &p, cx)];
                if dialog.with_data
                    && let Some(plan) = plan.filter(|plan| !plan.data.is_empty())
                {
                    parts.push(self.checklist(dialog, plan, &p, cx));
                }
                parts.extend(plan.map(|plan| self.warnings(app, plan, dialog.with_data, &p)).unwrap_or_default());
                parts
            }
        };

        let ready = matches!(dialog.plan, Some(Ok(_)));
        let label = if dialog.with_data { "Delete app and data" } else { "Delete app" };
        let footer = div()
            .flex()
            .items_center()
            .gap(px(8.))
            .child(div().flex_1().min_w_0().when(dialog.plan.is_none(), |d| {
                d.flex().items_center().gap(px(8.)).text_size(px(12.)).text_color(p.text_2).child(spinner("checking", 14., p.text_2)).child("Checking…")
            }))
            .child(
                button("cancel", if refused { "Close" } else { "Cancel" }, Kind::Plain, true, &p)
                    .on_click(cx.listener(|this, _, w, cx| this.close_dialog(w, cx))),
            )
            .when(!refused, |d| {
                d.child(button("delete", label, Kind::Danger, ready, &p).when(ready, |b| b.on_click(cx.listener(|this, _, w, cx| this.confirm(w, cx)))))
            });

        let tall = window.viewport_size().height - px(140.);
        div()
            .id("scrim")
            .absolute()
            .inset_0()
            .occlude()
            .rounded(self.corner(window))
            .bg(p.scrim)
            .flex()
            .items_center()
            .justify_center()
            .on_click(cx.listener(|this, _, w, cx| this.close_dialog(w, cx)))
            .child(
                div()
                    .id("dialog")
                    .role(Role::AlertDialog)
                    .aria_label(format!("Delete {}", app.name))
                    .track_focus(&dialog.focus)
                    .key_context("Dialog")
                    .tab_group()
                    .occlude()
                    .on_click(|_, _, cx| cx.stop_propagation())
                    .w(px(480.))
                    .max_h(tall)
                    .p(px(20.))
                    .flex()
                    .flex_col()
                    .gap(px(16.))
                    .rounded(px(16.))
                    .bg(p.card)
                    .border_1()
                    .border_color(p.border)
                    .shadow(vec![
                        BoxShadow::new(px(0.), px(1.), p.shine.opacity(0.6)).inset(),
                        BoxShadow::new(px(0.), px(24.), gpui::black().opacity(0.5)).blur_radius(px(60.)),
                    ])
                    .child(header)
                    .child(div().id("dialog-body").flex_1().min_h_0().overflow_y_scroll().flex().flex_col().gap(px(10.)).children(body))
                    .child(footer),
            )
            .into_any_element()
    }

    /// The two ways to delete.
    fn choices(&self, dialog: &Dialog, plan: Option<&Plan>, p: &Palette, cx: &mut Context<Self>) -> AnyElement {
        let snap = dialog.app.source == Source::Snap;
        let keep: SharedString = if snap {
            "Snap saves a copy of its data first, for “snap restore”.".into()
        } else {
            "Its settings and data stay, for when you install it again.".into()
        };
        // Unknown until every ticked folder has been measured.
        let chosen: Option<u64> = plan.and_then(|plan| plan.data.iter().filter(|l| dialog.ticked.contains(&l.path)).map(|l| l.size).sum());
        let lose: SharedString = match plan {
            None => "Its settings, caches and saved files go to the Trash.".into(),
            Some(plan) if plan.data.is_empty() && snap => "Snap deletes its data for good, without a copy.".into(),
            Some(plan) if plan.data.is_empty() => "No data of it was found in your home folder.".into(),
            Some(_) if !dialog.with_data => match chosen.filter(|size| *size > 0) {
                Some(size) => format!("{} of data was found. You pick what goes to the Trash.", human_size(size)).into(),
                None => "You pick which folders go to the Trash.".into(),
            },
            Some(_) if dialog.ticked.is_empty() => "Nothing is ticked below, so all of it stays.".into(),
            Some(_) => match chosen {
                Some(size) => format!("What is ticked below goes to the Trash: {}.", human_size(size)).into(),
                None => "What is ticked below goes to the Trash.".into(),
            },
        };
        let p = *p;
        let card = |id: &'static str, value: bool, title: &'static str, text: SharedString, cx: &mut Context<Self>| {
            let on = dialog.with_data == value;
            div()
                .id(id)
                .role(Role::RadioButton)
                .aria_label(title)
                .aria_description(text.clone())
                .aria_toggled(if on { Toggled::True } else { Toggled::False })
                .tab_index(0)
                .flex()
                .items_start()
                .gap(px(12.))
                .px(px(14.))
                .py(px(12.))
                .rounded(PANEL_RADIUS)
                .border_1()
                .border_color(if on { p.accent.opacity(0.55) } else { p.border })
                .bg(if on { p.accent.opacity(0.08) } else { p.raised.opacity(0.6) })
                .cursor_pointer()
                .hover(move |s| s.border_color(if on { p.accent.opacity(0.55) } else { p.text_3 }))
                .focus_visible(move |s| s.shadow(ring(&p)))
                .on_click(cx.listener(move |this, _, _, cx| {
                    if let Some(dialog) = &mut this.dialog {
                        dialog.with_data = value;
                        cx.notify();
                    }
                }))
                .child(div().pt(px(2.)).child(radio(on, &p)))
                .child(
                    div()
                        .flex_1()
                        .min_w_0()
                        .child(div().text_size(px(13.)).font_weight(FontWeight::MEDIUM).child(title))
                        .child(div().text_size(px(12.)).line_height(px(17.)).text_color(p.text_2).child(text)),
                )
        };
        div()
            .id("choices")
            .role(Role::RadioGroup)
            .flex()
            .flex_col()
            .gap(px(8.))
            .child(card("app-only", false, "App only", keep, cx))
            .child(card("app-and-data", true, "App and its data", lose, cx))
            .into_any_element()
    }

    fn checklist(&self, dialog: &Dialog, plan: &Plan, p: &Palette, cx: &mut Context<Self>) -> AnyElement {
        let p = *p;
        let rows =
            plan.data.iter().enumerate().map(|(i, item): (usize, &Leftover)| {
                let on = dialog.ticked.contains(&item.path);
                let path = item.path.clone();
                let shown = self.env.tilde(&item.path);
                div()
                    .id(("data", i))
                    .role(Role::CheckBox)
                    .aria_label(shown.clone())
                    .aria_toggled(if on { Toggled::True } else { Toggled::False })
                    .tab_index(0)
                    .flex()
                    .items_center()
                    .gap(px(10.))
                    .px(px(10.))
                    .py(px(7.))
                    .rounded(RADIUS)
                    .cursor_pointer()
                    .hover(move |s| s.bg(p.hover))
                    .focus_visible(move |s| s.shadow(ring(&p)))
                    .on_click(cx.listener(move |this, _, _, cx| {
                        if let Some(dialog) = &mut this.dialog {
                            if !dialog.ticked.remove(&path) {
                                dialog.ticked.insert(path.clone());
                            }
                            cx.notify();
                        }
                    }))
                    .child(checkbox(on, &p))
                    .child(
                        div().flex_1().min_w_0().child(div().text_size(px(12.)).truncate().child(shown)).children(
                            item.note.clone().map(|note| div().text_size(px(11.)).text_color(if on { p.warn } else { p.text_3 }).truncate().child(note)),
                        ),
                    )
                    .child(div().flex_none().text_size(px(12.)).text_color(p.text_2).child(item.size.map(human_size).unwrap_or_else(|| "…".into())))
            });
        div().flex().flex_col().p(px(4.)).rounded(PANEL_RADIUS).border_1().border_color(p.border).children(rows).into_any_element()
    }

    fn warnings(&self, app: &App, plan: &Plan, with_data: bool, p: &Palette) -> Vec<AnyElement> {
        let mut out = Vec::new();
        if plan.running {
            let then = if with_data { ", or it may save its data again" } else { "" };
            out.push(note(p, "alert", p.warn, format!("{} is open. Close it first{then}.", app.name).into()));
        }
        if !plan.also.is_empty() {
            let count = plan.also.len();
            let what = if count == 1 { "1 package that needs it goes too".to_owned() } else { format!("{count} packages that need it go too") };
            out.push(note(p, "package", p.warn, format!("{what}: {}.", plan.also.join(", ")).into()));
        }
        if !plan.packages.install.is_empty() {
            let names: Vec<_> = plan.packages.install.iter().cloned().collect();
            out.push(note(p, "info", p.text_2, format!("Something else has to take its place, so this gets installed: {}.", names.join(", ")).into()));
        }
        if let Some(text) = &app.note {
            out.push(note(p, "info", p.text_2, text.clone().into()));
        }
        if matches!(app.handle, Handle::Manual { .. } | Handle::AppImage { .. }) && !plan.files.is_empty() {
            let icons = plan.files.iter().filter(|f| f.starts_with(self.env.data.join("icons"))).count();
            let mut names: Vec<String> = plan.files.iter().filter(|f| !f.starts_with(self.env.data.join("icons"))).map(|f| self.env.tilde(f)).collect();
            names.extend((icons > 0).then(|| if icons == 1 { "its icon".to_owned() } else { format!("{icons} icon files") }));
            out.push(note(p, "folder", p.text_2, format!("Goes to the Trash: {}.", names.join(", ")).into()));
        }
        if with_data && plan.purges_more {
            out.push(note(p, "info", p.text_2, "What the package keeps outside your home folder, such as settings in /etc, is deleted for good.".into()));
        }
        out
    }
}

fn note(p: &Palette, picture: &'static str, color: gpui::Hsla, text: SharedString) -> AnyElement {
    div()
        .flex()
        .gap(px(10.))
        .px(px(14.))
        .py(px(10.))
        .rounded(PANEL_RADIUS)
        .bg(p.raised.opacity(0.6))
        .child(div().pt(px(2.)).child(icon(picture, 14., color)))
        .child(div().flex_1().min_w_0().text_size(px(12.)).line_height(px(18.)).text_color(p.text_2).child(text))
        .into_any_element()
}
