//! Icons built into the program, so it needs no files of its own at run time.

use gpui::{AssetSource, Result, SharedString};
use std::borrow::Cow;

macro_rules! icons {
    ($($name:literal),* $(,)?) => {
        &[$((concat!("icons/", $name, ".svg"), include_bytes!(concat!("../assets/icons/", $name, ".svg")) as &[u8])),*]
    };
}

const FILES: &[(&str, &[u8])] = icons![
    "search",
    "trash",
    "lock",
    "x",
    "minus",
    "square",
    "restore",
    "refresh",
    "chevron-up",
    "chevron-down",
    "grid",
    "package",
    "diamonds",
    "layers",
    "window",
    "folder",
    "terminal",
    "settings",
    "panel-right",
    "alert",
    "info",
    "check",
    "loader",
    "contrast",
    "sparkles",
    "scaling",
    "update",
    "check-circle",
];
const LOGO: (&str, &[u8]) = ("logo.svg", include_bytes!("../../../assets/icon.svg"));

pub struct Assets;

impl AssetSource for Assets {
    fn load(&self, path: &str) -> Result<Option<Cow<'static, [u8]>>> {
        Ok(FILES.iter().chain([&LOGO]).find(|(name, _)| *name == path).map(|(_, bytes)| Cow::Borrowed(*bytes)))
    }

    fn list(&self, path: &str) -> Result<Vec<SharedString>> {
        Ok(FILES.iter().filter(|(name, _)| name.starts_with(path)).map(|(name, _)| (*name).into()).collect())
    }
}
