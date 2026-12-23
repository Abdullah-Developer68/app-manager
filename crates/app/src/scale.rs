//! Choosing the display scale of an application: in the details pane, and for all that have one on a page of their own.

use crate::{
    app::Terminator,
    theme::{Palette, RADIUS, ROW},
    ui::{self, app_icon, choice_grid, icon, icon_button, segmented, spinner, tip},
};
use app_terminator_core::{
    App,
    scale::{self, Reach, Scale},
};
use gpui::{AnyElement, Context, Entity, FontWeight, Role, Window, div, prelude::*, px, uniform_list};
use std::{sync::Arc, time::Duration};

/// Stands for no scale of its own.
const AS_SCREEN: u16 = 0;
const PERCENT: [(u16, &str); 6] = [(AS_SCREEN, "As screen"), (100, "100 %"), (125, "125 %"), (150, "150 %"), (175, "175 %"), (200, "200 %")];
const PERCENT_SHORT: [(u16, &str); 5] = [(100, "100"), (125, "125"), (150, "150"), (175, "175"), (200, "200")];
const REACH: [(Reach, &str); 2] = [(Reach::App, "Only this app"), (Reach::Screen, "Whole screen")];

/// GNOME only reads changed launchers five seconds after the change; until then its menu starts the application as before.
const NOTICED_AFTER: Duration = Duration::from_millis(5_600);

fn reach_label(reach: Reach) -> &'static str {
    REACH.iter().find(|(r, _)| *r == reach).map_or("", |(_, label)| label)
}

/// What a click on one of the choices for `key` does.
fn setter<T: 'static>(
    this: Entity<Terminator>,
    key: String,
    scale: impl Fn(T) -> Option<Scale> + 'static,
) -> impl Fn(T, &mut Window, &mut gpui::App) + 'static {
    move |value, _, cx| this.update(cx, |this, cx| this.set_scale(&key, scale(value), cx))
}

impl Terminator {
    /// The launcher is written right here: it is a small file, and two clicks in a row have to stay in order.
    pub fn set_scale(&mut self, key: &str, scale: Option<Scale>, cx: &mut Context<Self>) {
        let Some(at) = self.apps.iter().position(|a| a.key == key && a.scale != scale) else { return };
        let app = &self.apps[at];
        if let Err(e) = scale::set(app, scale, &self.env) {
            return self.notify_user(format!("The scale of {} was not changed", app.name), format!("{e:#}"), true, false, cx);
        }
        Arc::make_mut(&mut self.apps)[at].scale = scale;
        self.scale_settles = Some(cx.spawn(async move |this, cx| {
            cx.background_executor().timer(NOTICED_AFTER).await;
            let _ = this.update(cx, |this, cx| {
                this.scale_settles = None;
                cx.notify();
            });
        }));
        self.update_rows(cx);
        // The application may have another launcher now, which has to go with it one day.
        self.rescan_quietly(cx);
    }

    /// The part of the details pane about the scale.
    pub fn render_scale(&self, app: &App, p: &Palette, cx: &mut Context<Self>) -> AnyElement {
        let this = cx.entity();
        let reach = app.scale.map_or(Reach::default(), |s| s.reach);
        let percent = app.scale.map_or(AS_SCREEN, |s| s.percent);
        let pick_percent = setter(this.clone(), app.key.clone(), move |percent| (percent != AS_SCREEN).then_some(Scale { percent, reach }));
        let pick_reach = setter(this, app.key.clone(), move |reach| Some(Scale { percent, reach }));
        let text = match app.scale {
            None => "It follows the scale of the screen. Pick another one if it looks blurred or too large.".to_owned(),
            Some(Scale { percent, reach: Reach::App }) => {
                let more = if percent > 100 { " If it stays small, try “Whole screen”." } else { "" };
                format!("Only this app is shown at {percent} %, everything else stays as it is.{more}")
            }
            Some(Scale { percent, .. }) => format!("The whole screen is at {percent} % while this app is open, and changes back when it closes."),
        };
        let note = |text: String| div().text_size(px(12.)).line_height(px(18.)).text_color(p.text_2).child(text);
        div()
            .pb(px(14.))
            .border_b_1()
            .border_color(p.divider)
            .flex()
            .flex_col()
            .gap(px(8.))
            .child(div().text_size(px(12.)).text_color(p.text_3).child("Display scale"))
            .child(choice_grid("scale", 3, &PERCENT, percent, p, pick_percent))
            .when(app.scale.is_some(), |d| d.child(choice_grid("reach", 2, &REACH, reach, p, pick_reach)))
            .child(note(text))
            .when(app.scale.is_some() || self.scale_settles.is_some(), |d| d.child(self.render_when_it_counts(p)))
            .into_any_element()
    }

    /// From when on a choice counts. (The two texts are about as long, so that nothing jumps.)
    pub fn render_when_it_counts(&self, p: &Palette) -> AnyElement {
        let waiting = self.scale_settles.is_some();
        let text =
            if waiting { "One moment, the desktop is taking this over…" } else { "It counts from the next start. If the app is open, close it first." };
        div()
            .id("scale-counts")
            .role(Role::Status)
            .aria_label(text)
            .flex()
            .gap(px(8.))
            .text_size(px(12.))
            .line_height(px(18.))
            .text_color(p.text_2)
            .child(div().pt(px(2.)).child(if waiting { spinner("settling", 14., p.text_2) } else { icon("info", 14., p.text_3).into_any_element() }))
            .child(div().flex_1().min_w_0().child(text))
            .into_any_element()
    }

    /// The page with the applications that have a scale of their own.
    pub fn render_scaled(&self, p: &Palette, window: &Window, cx: &mut Context<Self>) -> AnyElement {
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
            .when(wide, |d| d.child(head("Changes").w(px(112.)).flex_none()))
            .child(head("Scale in %").w(px(236.)).flex_none())
            .child(div().w(px(36.)).flex_none());
        let rows = uniform_list(
            "scaled",
            self.rows.len(),
            cx.processor(move |this, range: std::ops::Range<usize>, _, cx| range.map(|row| this.render_scaled_row(row, wide, &p, cx)).collect::<Vec<_>>()),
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

    fn render_scaled_row(&self, row: usize, wide: bool, p: &Palette, cx: &mut Context<Self>) -> AnyElement {
        let p = *p;
        let app = &self.apps[self.rows[row]];
        let Some(Scale { percent, reach }) = app.scale else { return div().h(ROW).into_any_element() };
        let on = self.selected.as_ref() == Some(&app.key);
        let this = cx.entity();
        let pick = setter(this.clone(), app.key.clone(), move |percent| Some(Scale { percent, reach }));
        let other = if reach == Reach::App { Reach::Screen } else { Reach::App };
        let (turn, reset) = (setter(this.clone(), app.key.clone(), move |()| Some(Scale { percent, reach: other })), setter(this, app.key.clone(), |()| None));
        let key = app.key.clone();
        let changes = div()
            .id(("reach", row))
            .role(Role::Button)
            .aria_label(format!("{} changes: {}", app.name, reach_label(reach)))
            .tab_index(0)
            .h(px(28.))
            .px(px(8.))
            .ml(px(-8.))
            .flex()
            .items_center()
            .rounded(RADIUS)
            .cursor_pointer()
            .text_size(px(12.))
            .text_color(p.text_2)
            .hover(move |s| s.bg(p.hover).text_color(p.text))
            .focus_visible(move |s| s.shadow(ui::ring(&p)))
            .tooltip(tip("Switch between only this app and the whole screen", &p))
            .on_click(move |_, window, cx| {
                cx.stop_propagation();
                turn((), window, cx);
            })
            .child(reach_label(reach));
        div()
            .px(px(6.))
            .h(ROW)
            .child(
                div()
                    .id(("scaled-row", row))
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
                    .on_click(cx.listener(move |this, _, w, cx| this.select(key.clone(), w, cx)))
                    .child(app_icon(self.pictures.get(&app.key), &app.name, app.command_line, 26., &p))
                    .child(div().flex_1().min_w_0().px(px(12.)).truncate().font_weight(FontWeight::MEDIUM).child(app.name.clone()))
                    .when(wide, |d| d.child(div().w(px(112.)).flex_none().flex().child(changes)))
                    .child(div().w(px(236.)).flex_none().flex().child(segmented(("percent", row), &PERCENT_SHORT, percent, &p, pick)))
                    .child(div().w(px(36.)).flex_none().flex().justify_end().child(icon_button(("reset", row), "x", "Same as the screen again", &p).on_click(
                        move |_, window, cx| {
                            cx.stop_propagation();
                            reset((), window, cx);
                        },
                    ))),
            )
            .into_any_element()
    }

    /// Stands in the row of an application that has a scale of its own.
    pub fn render_scale_badge(&self, scale: Scale, p: &Palette) -> AnyElement {
        div()
            .flex_none()
            .flex()
            .items_center()
            .gap(px(4.))
            .px(px(6.))
            .rounded_full()
            .border_1()
            .border_color(p.border)
            .text_size(px(11.))
            .line_height(px(16.))
            .text_color(p.text_2)
            .child(icon("scaling", 10., p.text_3))
            .child(format!("{} %", scale.percent))
            .into_any_element()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn everything_that_can_be_chosen_is_offered() {
        assert_eq!(PERCENT.map(|(p, _)| p)[1..], scale::CHOICES);
        assert_eq!(PERCENT_SHORT.map(|(p, _)| p), scale::CHOICES);
        assert!(PERCENT_SHORT.iter().all(|(p, label)| p.to_string() == *label) && PERCENT[1..].iter().all(|(p, label)| format!("{p} %") == *label));
    }
}
