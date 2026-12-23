//! The Settings page.

use crate::{
    app::Terminator,
    theme::{Appearance, Glass, PANEL_RADIUS, Palette},
    ui::{icon, segmented},
};
use gpui::{AnyElement, Context, div, prelude::*, px};

impl Terminator {
    pub fn render_settings(&self, p: &Palette, cx: &mut Context<Self>) -> AnyElement {
        let this = cx.entity().downgrade();
        let set = move |change: fn(&mut crate::prefs::Prefs, u8)| {
            let this = this.clone();
            move |value: u8, window: &mut gpui::Window, cx: &mut gpui::App| {
                let _ = this.update(cx, |this, cx| this.change_prefs(|prefs| change(prefs, value), window, cx));
            }
        };
        const LOOKS: [Appearance; 3] = [Appearance::System, Appearance::Dark, Appearance::Light];
        const GLASS: [Glass; 3] = [Glass::Frosted, Glass::Clear, Glass::Solid];
        let place = |found: Option<usize>| found.unwrap_or(0) as u8;
        let look = place(LOOKS.iter().position(|l| *l == self.prefs.appearance));
        let glass = place(GLASS.iter().position(|g| *g == self.prefs.glass));

        let appearance = segmented("look", &[(0, "System"), (1, "Dark"), (2, "Light")], look, p, set(|prefs, v| prefs.appearance = LOOKS[v as usize]));
        let material = segmented("glass", &[(0, "Frosted"), (1, "Clear"), (2, "Solid")], glass, p, set(|prefs, v| prefs.glass = GLASS[v as usize]));
        let data = segmented("data", &[(0, "App only"), (1, "App and data")], u8::from(self.prefs.with_data), p, set(|prefs, v| prefs.with_data = v == 1));
        let glass_text = match self.prefs.glass {
            Glass::Frosted => "Your wallpaper, blurred, behind everything.",
            Glass::Clear => "The windows behind show through. GNOME cannot blur them.",
            Glass::Solid => "No glass: one plain colour.",
        };
        div()
            .id("settings")
            .size_full()
            .overflow_y_scroll()
            .p(px(24.))
            .child(
                div()
                    .max_w(px(720.))
                    .flex()
                    .flex_col()
                    .gap(px(8.))
                    .child(row(p, "contrast", "Appearance", "System follows Zorin’s light or dark setting.", appearance))
                    .child(row(p, "sparkles", "Glass", glass_text, material))
                    .child(row(p, "trash", "When deleting", "What the dialog starts on. You can change it each time.", data))
                    .child(
                        div()
                            .pt(px(16.))
                            .text_size(px(12.))
                            .line_height(px(18.))
                            .text_color(p.text_3)
                            .child(format!("App Terminator {}", env!("CARGO_PKG_VERSION")))
                            .child("Data and hand-installed apps go to the Trash. Apps from Debian, Flatpak and Snap are uninstalled for good."),
                    ),
            )
            .into_any_element()
    }
}

fn row(p: &Palette, picture: &'static str, title: &'static str, text: &'static str, control: impl IntoElement) -> impl IntoElement {
    div()
        .flex()
        .items_center()
        .gap(px(16.))
        .px(px(16.))
        .py(px(12.))
        .rounded(PANEL_RADIUS)
        .bg(p.raised)
        .border_1()
        .border_color(p.border)
        .child(icon(picture, 18., p.text_2))
        .child(
            div()
                .flex_1()
                .min_w_0()
                .child(div().text_size(px(13.)).text_color(p.text).child(title))
                .child(div().text_size(px(12.)).text_color(p.text_2).child(text)),
        )
        .child(control)
}
