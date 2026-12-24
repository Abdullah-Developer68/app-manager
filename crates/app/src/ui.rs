//! The controls everything is built from.

use crate::theme::{Palette, RADIUS};
use gpui::{
    Animation, AnimationExt as _, AnyElement, AnyView, App, BoxShadow, ClickEvent, Div, ElementId, FontWeight, Hsla, IntoElement, Pixels, Render, Role,
    SharedString, Stateful, Toggled, Transformation, Window, div, linear_color_stop, linear_gradient, percentage, point, prelude::*, px, svg,
};
use std::{sync::Arc, time::Duration};

pub fn icon(name: &'static str, size: f32, color: Hsla) -> gpui::Svg {
    svg().path(SharedString::from(format!("icons/{name}.svg"))).size(px(size)).flex_none().text_color(color)
}

pub fn spinner(id: impl Into<ElementId>, size: f32, color: Hsla) -> AnyElement {
    // (every step draws the whole window again, for as long as an update takes)
    let turn = Animation::new(Duration::from_millis(900)).repeat().with_max_fps(30.);
    icon("loader", size, color).with_animation(id, turn, |icon, t| icon.with_transformation(Transformation::rotate(percentage(t)))).into_any_element()
}

/// Glass that something sits on: lit from above, with a bright upper edge.
pub fn glass_pill(p: &Palette) -> impl Fn(Div) -> Div + use<> {
    let p = *p;
    move |d| {
        let (top, bottom) = if p.dark { (0.13, 0.05) } else { (0.95, 0.62) };
        d.bg(linear_gradient(180., linear_color_stop(gpui::white().opacity(top), 0.), linear_color_stop(gpui::white().opacity(bottom), 1.)))
            .border_1()
            .border_color(if p.dark { p.border.opacity(1.6) } else { p.border })
            .shadow(vec![
                BoxShadow::new(px(0.), px(1.), p.shine).blur_radius(px(0.)).inset(),
                BoxShadow::new(px(0.), px(1.), gpui::black().opacity(if p.dark { 0.35 } else { 0.10 })).blur_radius(px(3.)),
            ])
    }
}

/// The ring around whatever has the keyboard.
pub fn ring(p: &Palette) -> Vec<BoxShadow> {
    vec![BoxShadow::new(px(0.), px(0.), p.accent.opacity(0.75)).spread_radius(px(2.))]
}

pub fn icon_button(id: impl Into<ElementId>, name: &'static str, label: impl Into<SharedString>, p: &Palette) -> Stateful<Div> {
    let (p, label) = (*p, label.into());
    div()
        .id(id)
        .role(Role::Button)
        .aria_label(label.clone())
        .tab_index(0)
        .size(px(32.))
        .flex_none()
        .flex()
        .items_center()
        .justify_center()
        .rounded(RADIUS)
        .cursor_pointer()
        .hover(move |s| s.bg(p.hover))
        .active(move |s| s.bg(p.pressed))
        .focus_visible(move |s| s.shadow(ring(&p)))
        .tooltip(tip(label, &p))
        .child(icon(name, 16., p.text_2))
}

#[derive(Clone, Copy, PartialEq)]
pub enum Kind {
    Plain,
    /// The one thing a page is for.
    Accent,
    Danger,
}

pub fn button(id: impl Into<ElementId>, label: impl Into<SharedString>, kind: Kind, enabled: bool, p: &Palette) -> Stateful<Div> {
    let (p, label) = (*p, label.into());
    let (fill, text) = match kind {
        Kind::Plain => (p.raised, p.text),
        Kind::Accent => (p.accent, p.on_fill),
        Kind::Danger => (p.danger, p.on_fill),
    };
    div()
        .id(id)
        .role(Role::Button)
        .aria_label(label.clone())
        .h(px(34.))
        .px(px(16.))
        .flex_none()
        .flex()
        .items_center()
        .justify_center()
        .rounded(RADIUS)
        .bg(fill)
        .border_1()
        .border_color(if kind == Kind::Plain { p.border } else { gpui::transparent_black() })
        .text_size(px(13.))
        .font_weight(FontWeight::MEDIUM)
        .text_color(text)
        .child(label)
        .map(|d| {
            if enabled {
                let hover = if kind == Kind::Plain { p.raised.opacity(1.9) } else { fill.opacity(0.88) };
                d.tab_index(0).cursor_pointer().hover(move |s| s.bg(hover)).active(|s| s.opacity(0.8)).focus_visible(move |s| s.shadow(ring(&p)))
            } else {
                d.opacity(0.45)
            }
        })
}

/// A row of choices of which one is picked.
pub fn segmented<T: Copy + PartialEq + 'static>(
    id: impl Into<ElementId>,
    options: &[(T, &'static str)],
    chosen: T,
    p: &Palette,
    pick: impl Fn(T, &mut Window, &mut App) + 'static,
) -> impl IntoElement {
    let id = id.into();
    choices(id.clone(), p).flex().flex_none().children(options_of(id, options, chosen, p, pick).map(|option| option.px(px(12.))))
}

/// The same in `columns` of equal width, for more choices than fit in a row.
pub fn choice_grid<T: Copy + PartialEq + 'static>(
    id: impl Into<ElementId>,
    columns: u16,
    options: &[(T, &'static str)],
    chosen: T,
    p: &Palette,
    pick: impl Fn(T, &mut Window, &mut App) + 'static,
) -> impl IntoElement {
    let id = id.into();
    choices(id.clone(), p).grid().grid_cols(columns).children(options_of(id, options, chosen, p, pick).map(|option| option.justify_center()))
}

fn choices(id: ElementId, p: &Palette) -> Stateful<Div> {
    div().id(id).role(Role::RadioGroup).p(px(3.)).gap(px(2.)).rounded(px(10.)).bg(p.pressed)
}

fn options_of<T: Copy + PartialEq + 'static>(
    id: ElementId,
    options: &[(T, &'static str)],
    chosen: T,
    p: &Palette,
    pick: impl Fn(T, &mut Window, &mut App) + 'static,
) -> impl Iterator<Item = Stateful<Div>> {
    let (p, pick) = (*p, Arc::new(pick));
    options.iter().enumerate().map(move |(i, &(value, label))| {
        let (on, pick) = (value == chosen, pick.clone());
        div()
            .when(on, glass_pill(&p))
            .when(!on, |d| d.border_1().border_color(gpui::transparent_black()))
            .rounded(px(7.))
            .id(ElementId::from((id.clone(), i.to_string())))
            .role(Role::RadioButton)
            .aria_label(label)
            .aria_toggled(if on { Toggled::True } else { Toggled::False })
            .tab_index(0)
            .h(px(28.))
            .flex()
            .items_center()
            .text_size(px(12.))
            .text_color(if on { p.text } else { p.text_2 })
            .cursor_pointer()
            .focus_visible(move |s| s.shadow(ring(&p)))
            .when(!on, |d| d.hover(move |s| s.text_color(p.text)))
            .on_click(move |_: &ClickEvent, window, cx| {
                // (it may stand in a row that can be clicked as well)
                cx.stop_propagation();
                pick(value, window, cx);
            })
            .child(label)
    })
}

pub fn checkbox(on: bool, p: &Palette) -> impl IntoElement {
    div()
        .size(px(16.))
        .flex_none()
        .flex()
        .items_center()
        .justify_center()
        .rounded(px(5.))
        .border_1()
        .border_color(if on { p.accent } else { p.text_3 })
        .when(on, |d| d.bg(p.accent).child(icon("check", 12., p.on_fill)))
}

pub fn radio(on: bool, p: &Palette) -> impl IntoElement {
    div().size(px(16.)).flex_none().flex().items_center().justify_center().rounded_full().border(if on { px(5.) } else { px(1.) }).border_color(if on {
        p.accent
    } else {
        p.text_3
    })
}

/// An application's picture, or its initial on a tile when it has none.
pub fn app_icon(picture: Option<&Picture>, name: &str, terminal: bool, size: f32, p: &Palette) -> AnyElement {
    let side = px(size);
    match picture {
        Some(picture) => gpui::img(picture.clone()).size(side).flex_none().into_any_element(),
        None => {
            let initial: String = name.chars().find(|c| c.is_alphanumeric()).map(|c| c.to_uppercase().collect()).unwrap_or_default();
            div()
                .size(side)
                .flex_none()
                .flex()
                .items_center()
                .justify_center()
                .rounded(px(size * 0.24))
                .bg(p.raised)
                .border_1()
                .border_color(p.border)
                .text_size(px(size * 0.46))
                .font_weight(FontWeight::SEMIBOLD)
                .text_color(p.text_2)
                .map(|d| if terminal { d.child(icon("terminal", size * 0.52, p.text_2)) } else { d.child(initial) })
                .into_any_element()
        }
    }
}

pub type Picture = Arc<gpui::RenderImage>;

struct Tip {
    text: SharedString,
    p: Palette,
}

impl Render for Tip {
    fn render(&mut self, _: &mut Window, _: &mut gpui::Context<Self>) -> impl IntoElement {
        let p = self.p;
        div()
            .max_w(px(300.))
            .px(px(10.))
            .py(px(6.))
            .rounded(RADIUS)
            .bg(p.card)
            .border_1()
            .border_color(p.border)
            .shadow(vec![BoxShadow {
                color: gpui::black().opacity(0.35),
                offset: point(px(0.), px(4.)),
                blur_radius: px(14.),
                spread_radius: px(0.),
                inset: false,
            }])
            .text_size(px(12.))
            .text_color(p.text)
            .child(self.text.clone())
    }
}

pub fn tip(text: impl Into<SharedString>, p: &Palette) -> impl Fn(&mut Window, &mut App) -> AnyView + 'static {
    let (text, p) = (text.into(), *p);
    move |_, cx| cx.new(|_| Tip { text: text.clone(), p }).into()
}

/// A thin bar that is `share` full.
pub fn bar(share: f32, height: Pixels, fill: Hsla, p: &Palette) -> impl IntoElement {
    div().w_full().h(height).rounded_full().bg(p.pressed).child(div().h_full().w(gpui::relative(share.clamp(0., 1.))).rounded_full().bg(fill))
}
