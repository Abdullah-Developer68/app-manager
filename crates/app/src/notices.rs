//! Small cards in the corner that say how something ended.

use crate::{
    app::Terminator,
    theme::{PANEL_RADIUS, Palette},
    ui::{Kind, button, icon, icon_button},
};
use gpui::{AnyElement, BoxShadow, Context, FontWeight, Role, SharedString, div, prelude::*, px};
use std::time::Duration;

pub struct Notice {
    id: usize,
    title: SharedString,
    text: SharedString,
    failed: bool,
    trash: bool,
}

impl Terminator {
    /// Good news leaves by itself; bad news waits to be read.
    pub fn notify_user(&mut self, title: String, text: String, failed: bool, trash: bool, cx: &mut Context<Self>) {
        self.next_notice += 1;
        let id = self.next_notice;
        self.notices.push(Notice { id, title: title.into(), text: text.into(), failed, trash });
        if self.notices.len() > 3 {
            self.notices.remove(0);
        }
        if !failed {
            cx.spawn(async move |this, cx| {
                cx.background_executor().timer(Duration::from_secs(8)).await;
                let _ = this.update(cx, |this, cx| {
                    this.notices.retain(|n| n.id != id);
                    cx.notify();
                });
            })
            .detach();
        }
        cx.notify();
    }

    pub fn render_notices(&self, p: &Palette, cx: &mut Context<Self>) -> AnyElement {
        let p = *p;
        let cards = self.notices.iter().map(|n| {
            let id = n.id;
            div()
                .id(("notice", id))
                .role(if n.failed { Role::Alert } else { Role::Status })
                .aria_label(format!("{}. {}", n.title, n.text))
                .occlude()
                .w(px(340.))
                .p(px(14.))
                .flex()
                .gap(px(12.))
                .rounded(PANEL_RADIUS)
                .bg(p.card)
                .border_1()
                .border_color(p.border)
                .shadow(vec![BoxShadow::new(px(0.), px(10.), gpui::black().opacity(0.4)).blur_radius(px(28.))])
                .child(div().pt(px(1.)).child(if n.failed { icon("alert", 16., p.warn) } else { icon("check", 16., p.accent) }))
                .child(
                    div()
                        .flex_1()
                        .min_w_0()
                        .flex()
                        .flex_col()
                        .gap(px(4.))
                        .child(div().text_size(px(13.)).font_weight(FontWeight::SEMIBOLD).child(n.title.clone()))
                        .when(!n.text.is_empty(), |d| d.child(div().text_size(px(12.)).line_height(px(17.)).text_color(p.text_2).child(n.text.clone())))
                        .when(n.trash, |d| {
                            let open = button(("trash", id), "Open Trash", Kind::Plain, true, &p).h(px(28.)).px(px(12.)).text_size(px(12.));
                            d.child(div().pt(px(6.)).flex().child(open.on_click(|_, _, cx| cx.open_url("trash:///"))))
                        }),
                )
                .child(icon_button(("dismiss", id), "x", "Dismiss", &p).size(px(24.)).on_click(cx.listener(move |this, _, _, cx| {
                    this.notices.retain(|n| n.id != id);
                    cx.notify();
                })))
        });
        div().absolute().right(px(20.)).bottom(px(48.)).flex().flex_col().gap(px(8.)).children(cards).into_any_element()
    }
}
