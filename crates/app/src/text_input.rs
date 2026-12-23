//! A single-line text field, after GPUI's `input` example (Apache-2.0).

use crate::theme::Palette;
use gpui::{
    App, Bounds, ClipboardItem, Context, CursorStyle, ElementId, ElementInputHandler, Entity, EntityInputHandler, EventEmitter, FocusHandle, Focusable,
    GlobalElementId, InspectorElementId, KeyBinding, LayoutId, MouseButton, MouseDownEvent, MouseMoveEvent, MouseUpEvent, PaintQuad, Pixels, Point, Role,
    ShapedLine, SharedString, Style, TextRun, UTF16Selection, UnderlineStyle, Window, actions, div, fill, point, prelude::*, px, relative, size,
};
use std::ops::Range;
use unicode_segmentation::UnicodeSegmentation;

actions!(
    field,
    [Backspace, Delete, DeleteWord, Left, Right, WordLeft, WordRight, SelectLeft, SelectRight, SelectAll, Home, End, SelectHome, SelectEnd, Paste, Cut, Copy]
);

pub const CONTEXT: &str = "TextInput";

pub fn bindings() -> Vec<KeyBinding> {
    let c = Some(CONTEXT);
    vec![
        KeyBinding::new("backspace", Backspace, c),
        KeyBinding::new("ctrl-backspace", DeleteWord, c),
        KeyBinding::new("delete", Delete, c),
        KeyBinding::new("left", Left, c),
        KeyBinding::new("right", Right, c),
        KeyBinding::new("ctrl-left", WordLeft, c),
        KeyBinding::new("ctrl-right", WordRight, c),
        KeyBinding::new("shift-left", SelectLeft, c),
        KeyBinding::new("shift-right", SelectRight, c),
        KeyBinding::new("ctrl-a", SelectAll, c),
        KeyBinding::new("home", Home, c),
        KeyBinding::new("end", End, c),
        KeyBinding::new("shift-home", SelectHome, c),
        KeyBinding::new("shift-end", SelectEnd, c),
        KeyBinding::new("ctrl-v", Paste, c),
        KeyBinding::new("ctrl-x", Cut, c),
        KeyBinding::new("ctrl-c", Copy, c),
    ]
}

/// The text changed.
pub struct Changed;

pub struct TextInput {
    focus: FocusHandle,
    text: SharedString,
    placeholder: SharedString,
    palette: Palette,
    selected: Range<usize>,
    reversed: bool,
    marked: Option<Range<usize>>,
    layout: Option<ShapedLine>,
    bounds: Option<Bounds<Pixels>>,
    selecting: bool,
}

impl EventEmitter<Changed> for TextInput {}

impl TextInput {
    pub fn new(placeholder: impl Into<SharedString>, palette: Palette, cx: &mut Context<Self>) -> Self {
        Self {
            focus: cx.focus_handle().tab_stop(true),
            text: "".into(),
            placeholder: placeholder.into(),
            palette,
            selected: 0..0,
            reversed: false,
            marked: None,
            layout: None,
            bounds: None,
            selecting: false,
        }
    }

    pub fn text(&self) -> &str {
        &self.text
    }

    pub fn set_palette(&mut self, palette: Palette) {
        self.palette = palette;
    }

    pub fn clear(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        self.selected = 0..self.text.len();
        self.marked = None;
        self.replace_text_in_range(None, "", window, cx);
    }

    fn cursor(&self) -> usize {
        if self.reversed { self.selected.start } else { self.selected.end }
    }

    fn move_to(&mut self, offset: usize, window: &Window, cx: &mut Context<Self>) {
        self.selected = offset..offset;
        self.reversed = false;
        window.notify_text_selection_changed(&self.focus);
        cx.notify();
    }

    fn select_to(&mut self, offset: usize, window: &Window, cx: &mut Context<Self>) {
        if self.reversed {
            self.selected.start = offset
        } else {
            self.selected.end = offset
        }
        if self.selected.end < self.selected.start {
            self.reversed = !self.reversed;
            self.selected = self.selected.end..self.selected.start;
        }
        window.notify_text_selection_changed(&self.focus);
        cx.notify();
    }

    fn before(&self, offset: usize) -> usize {
        self.text.grapheme_indices(true).rev().find_map(|(i, _)| (i < offset).then_some(i)).unwrap_or(0)
    }

    fn after(&self, offset: usize) -> usize {
        self.text.grapheme_indices(true).find_map(|(i, _)| (i > offset).then_some(i)).unwrap_or(self.text.len())
    }

    fn word_before(&self, offset: usize) -> usize {
        self.text.unicode_word_indices().rev().find_map(|(i, _)| (i < offset).then_some(i)).unwrap_or(0)
    }

    fn word_after(&self, offset: usize) -> usize {
        self.text.unicode_word_indices().map(|(i, w)| i + w.len()).find(|end| *end > offset).unwrap_or(self.text.len())
    }

    fn erase_to(&mut self, offset: usize, window: &mut Window, cx: &mut Context<Self>) {
        if self.selected.is_empty() {
            self.select_to(offset, window, cx);
        }
        self.replace_text_in_range(None, "", window, cx);
    }

    fn copy_selection(&self, cx: &mut Context<Self>) {
        if !self.selected.is_empty() {
            cx.write_to_clipboard(ClipboardItem::new_string(self.text[self.selected.clone()].to_string()));
        }
    }

    fn index_at(&self, position: Point<Pixels>) -> usize {
        match (&self.bounds, &self.layout) {
            (Some(bounds), Some(line)) if !self.text.is_empty() => line.closest_index_for_x(position.x - bounds.left()).min(self.text.len()),
            _ => 0,
        }
    }

    fn offset_from_utf16(&self, offset: usize) -> usize {
        let mut units = 0;
        for (i, c) in self.text.char_indices() {
            if units >= offset {
                return i;
            }
            units += c.len_utf16();
        }
        self.text.len()
    }

    fn to_utf16(&self, offset: usize) -> usize {
        self.text[..offset.min(self.text.len())].encode_utf16().count()
    }

    fn range_from_utf16(&self, r: &Range<usize>) -> Range<usize> {
        self.offset_from_utf16(r.start)..self.offset_from_utf16(r.end)
    }

    fn range_to_utf16(&self, r: &Range<usize>) -> Range<usize> {
        self.to_utf16(r.start)..self.to_utf16(r.end)
    }

    fn put(&mut self, range: Option<Range<usize>>, new: &str) -> Range<usize> {
        let range = range.map(|r| self.range_from_utf16(&r)).or(self.marked.clone()).unwrap_or(self.selected.clone());
        self.text = format!("{}{new}{}", &self.text[..range.start], &self.text[range.end..]).into();
        self.reversed = false;
        range.start..range.start + new.len()
    }

    fn changed(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        window.notify_text_input_changed(&self.focus);
        cx.emit(Changed);
        cx.notify();
    }
}

impl EntityInputHandler for TextInput {
    fn text_for_range(&mut self, range: Range<usize>, actual: &mut Option<Range<usize>>, _: &mut Window, _: &mut Context<Self>) -> Option<String> {
        let range = self.range_from_utf16(&range);
        actual.replace(self.range_to_utf16(&range));
        Some(self.text[range].to_string())
    }

    fn selected_text_range(&mut self, _: bool, _: &mut Window, _: &mut Context<Self>) -> Option<UTF16Selection> {
        Some(UTF16Selection { range: self.range_to_utf16(&self.selected), reversed: self.reversed })
    }

    fn set_selected_text_range(&mut self, range: Range<usize>, window: &mut Window, cx: &mut Context<Self>) {
        self.selected = self.range_from_utf16(&range);
        self.reversed = false;
        window.notify_text_selection_changed(&self.focus);
        cx.notify();
    }

    fn text_length_utf16(&mut self, _: &mut Window, _: &mut Context<Self>) -> Option<usize> {
        Some(self.text.encode_utf16().count())
    }

    fn marked_text_range(&self, _: &mut Window, _: &mut Context<Self>) -> Option<Range<usize>> {
        self.marked.as_ref().map(|r| self.range_to_utf16(r))
    }

    fn unmark_text(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        self.marked = None;
        window.notify_text_input_changed(&self.focus);
        cx.notify();
    }

    fn replace_text_in_range(&mut self, range: Option<Range<usize>>, new: &str, window: &mut Window, cx: &mut Context<Self>) {
        let placed = self.put(range, new);
        self.selected = placed.end..placed.end;
        self.marked = None;
        self.changed(window, cx);
    }

    fn replace_and_mark_text_in_range(
        &mut self,
        range: Option<Range<usize>>,
        new: &str,
        selected: Option<Range<usize>>,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        let placed = self.put(range, new);
        let start = self.to_utf16(placed.start);
        self.selected = selected.map_or(placed.end..placed.end, |s| self.range_from_utf16(&(start + s.start..start + s.end)));
        self.marked = (!new.is_empty()).then_some(placed);
        self.changed(window, cx);
    }

    fn bounds_for_range(&mut self, range: Range<usize>, bounds: Bounds<Pixels>, _: &mut Window, _: &mut Context<Self>) -> Option<Bounds<Pixels>> {
        let line = self.layout.as_ref().filter(|l| l.text == self.text)?;
        let range = self.range_from_utf16(&range);
        let at = |i| bounds.left() + line.x_for_index(i);
        Some(Bounds::from_corners(point(at(range.start), bounds.top()), point(at(range.end), bounds.bottom())))
    }

    fn character_index_for_point(&mut self, point: Point<Pixels>, _: &mut Window, _: &mut Context<Self>) -> Option<usize> {
        self.bounds?.localize(&point)?;
        Some(self.to_utf16(self.index_at(point)))
    }
}

impl Focusable for TextInput {
    fn focus_handle(&self, _: &App) -> FocusHandle {
        self.focus.clone()
    }
}

impl Render for TextInput {
    fn render(&mut self, _: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        div()
            .id("search-field")
            .role(Role::SearchInput)
            .aria_label(self.placeholder.clone())
            .aria_value(self.text.clone())
            .flex_1()
            .h_full()
            .flex()
            .items_center()
            .key_context(CONTEXT)
            .track_focus(&self.focus)
            .cursor(CursorStyle::IBeam)
            .on_action(cx.listener(|t, _: &Backspace, w, cx| t.erase_to(t.before(t.cursor()), w, cx)))
            .on_action(cx.listener(|t, _: &DeleteWord, w, cx| t.erase_to(t.word_before(t.cursor()), w, cx)))
            .on_action(cx.listener(|t, _: &Delete, w, cx| t.erase_to(t.after(t.cursor()), w, cx)))
            .on_action(cx.listener(|t, _: &Left, w, cx| t.move_to(if t.selected.is_empty() { t.before(t.cursor()) } else { t.selected.start }, w, cx)))
            .on_action(cx.listener(|t, _: &Right, w, cx| t.move_to(if t.selected.is_empty() { t.after(t.cursor()) } else { t.selected.end }, w, cx)))
            .on_action(cx.listener(|t, _: &WordLeft, w, cx| t.move_to(t.word_before(t.cursor()), w, cx)))
            .on_action(cx.listener(|t, _: &WordRight, w, cx| t.move_to(t.word_after(t.cursor()), w, cx)))
            .on_action(cx.listener(|t, _: &SelectLeft, w, cx| t.select_to(t.before(t.cursor()), w, cx)))
            .on_action(cx.listener(|t, _: &SelectRight, w, cx| t.select_to(t.after(t.cursor()), w, cx)))
            .on_action(cx.listener(|t, _: &SelectHome, w, cx| t.select_to(0, w, cx)))
            .on_action(cx.listener(|t, _: &SelectEnd, w, cx| t.select_to(t.text.len(), w, cx)))
            .on_action(cx.listener(|t, _: &Home, w, cx| t.move_to(0, w, cx)))
            .on_action(cx.listener(|t, _: &End, w, cx| t.move_to(t.text.len(), w, cx)))
            .on_action(cx.listener(|t, _: &SelectAll, w, cx| {
                t.move_to(0, w, cx);
                t.select_to(t.text.len(), w, cx);
            }))
            .on_action(cx.listener(|t, _: &Copy, _, cx| t.copy_selection(cx)))
            .on_action(cx.listener(|t, _: &Cut, w, cx| {
                t.copy_selection(cx);
                if !t.selected.is_empty() {
                    t.replace_text_in_range(None, "", w, cx);
                }
            }))
            .on_action(cx.listener(|t, _: &Paste, w, cx| {
                if let Some(text) = cx.read_from_clipboard().and_then(|item| item.text()) {
                    t.replace_text_in_range(None, &text.replace(['\n', '\r'], " "), w, cx);
                }
            }))
            .on_mouse_down(
                MouseButton::Left,
                cx.listener(|t, e: &MouseDownEvent, w, cx| {
                    cx.stop_propagation();
                    w.focus(&t.focus, cx);
                    t.selecting = true;
                    let index = t.index_at(e.position);
                    match e.click_count {
                        2.. => {
                            t.move_to(0, w, cx);
                            t.select_to(t.text.len(), w, cx);
                        }
                        _ if e.modifiers.shift => t.select_to(index, w, cx),
                        _ => t.move_to(index, w, cx),
                    }
                }),
            )
            .on_mouse_up(MouseButton::Left, cx.listener(|t, _: &MouseUpEvent, _, _| t.selecting = false))
            .on_mouse_up_out(MouseButton::Left, cx.listener(|t, _: &MouseUpEvent, _, _| t.selecting = false))
            .on_mouse_move(cx.listener(|t, e: &MouseMoveEvent, w, cx| {
                if t.selecting {
                    t.select_to(t.index_at(e.position), w, cx);
                }
            }))
            .child(Line { input: cx.entity() })
    }
}

struct Line {
    input: Entity<TextInput>,
}

struct Painted {
    line: Option<ShapedLine>,
    cursor: Option<PaintQuad>,
    selection: Option<PaintQuad>,
}

impl Element for Line {
    type RequestLayoutState = ();
    type PrepaintState = Painted;

    fn id(&self) -> Option<ElementId> {
        None
    }

    fn source_location(&self) -> Option<&'static core::panic::Location<'static>> {
        None
    }

    fn request_layout(&mut self, _: Option<&GlobalElementId>, _: Option<&InspectorElementId>, window: &mut Window, cx: &mut App) -> (LayoutId, ()) {
        let mut style = Style::default();
        style.size.width = relative(1.).into();
        style.size.height = window.line_height().into();
        (window.request_layout(style, [], cx), ())
    }

    fn prepaint(
        &mut self,
        _: Option<&GlobalElementId>,
        _: Option<&InspectorElementId>,
        bounds: Bounds<Pixels>,
        _: &mut (),
        window: &mut Window,
        cx: &mut App,
    ) -> Painted {
        let input = self.input.read(cx);
        let palette = input.palette;
        let style = window.text_style();
        let empty = input.text.is_empty();
        let (text, color) = if empty { (input.placeholder.clone(), palette.text_3) } else { (input.text.clone(), palette.text) };
        let run = |len| TextRun { len, font: style.font(), color, background_color: None, underline: None, strikethrough: None };
        let runs: Vec<TextRun> = match input.marked.clone().filter(|_| !empty) {
            Some(marked) => {
                let underline = Some(UnderlineStyle { color: Some(color), thickness: px(1.), wavy: false });
                vec![run(marked.start), TextRun { underline, ..run(marked.len()) }, run(text.len() - marked.end)]
            }
            None => vec![run(text.len())],
        };
        let runs: Vec<TextRun> = runs.into_iter().filter(|r| r.len > 0).collect();
        let line = window.text_system().shape_line(text, style.font_size.to_pixels(window.rem_size()), &runs, None);
        let at = |i| bounds.left() + line.x_for_index(i);
        let (cursor, selection) = if input.selected.is_empty() || empty {
            let x = if empty { bounds.left() } else { at(input.cursor()) };
            (Some(fill(Bounds::new(point(x, bounds.top()), size(px(1.5), bounds.size.height)), palette.accent)), None)
        } else {
            let corners = Bounds::from_corners(point(at(input.selected.start), bounds.top()), point(at(input.selected.end), bounds.bottom()));
            (None, Some(fill(corners, palette.accent.opacity(0.3))))
        };
        Painted { line: Some(line), cursor, selection }
    }

    fn paint(
        &mut self,
        _: Option<&GlobalElementId>,
        _: Option<&InspectorElementId>,
        bounds: Bounds<Pixels>,
        _: &mut (),
        painted: &mut Painted,
        window: &mut Window,
        cx: &mut App,
    ) {
        let focus = self.input.read(cx).focus.clone();
        window.handle_input(&focus, ElementInputHandler::new(bounds, self.input.clone()), cx);
        if let Some(selection) = painted.selection.take() {
            window.paint_quad(selection);
        }
        let Some(line) = painted.line.take() else { return };
        let _ = line.paint(bounds.origin, window.line_height(), gpui::TextAlign::Left, None, window, cx);
        if focus.is_focused(window)
            && let Some(cursor) = painted.cursor.take()
        {
            window.paint_quad(cursor);
        }
        self.input.update(cx, |input, _| (input.layout, input.bounds) = (Some(line), Some(bounds)));
    }
}
