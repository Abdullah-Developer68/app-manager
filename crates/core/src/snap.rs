//! Snaps, asked from snapd over its socket: the `snap` command prints neither sizes nor types.

use crate::{App, Handle, Source};
use anyhow::{Context as _, Result, bail};
use serde::Deserialize;
use std::{
    io::{Read, Write},
    os::unix::net::UnixStream,
    path::PathBuf,
    time::Duration,
};

const SOCKET: &str = "/run/snapd.socket";

#[derive(Deserialize)]
struct Reply {
    result: Vec<Snap>,
}

#[derive(Deserialize)]
#[serde(rename_all = "kebab-case")]
struct Snap {
    name: String,
    #[serde(default)]
    title: String,
    #[serde(default)]
    summary: String,
    #[serde(default)]
    version: String,
    #[serde(default)]
    installed_size: u64,
    #[serde(default)]
    install_date: String,
    #[serde(rename = "type", default)]
    kind: String,
    #[serde(default)]
    apps: Vec<SnapApp>,
}

#[derive(Deserialize)]
#[serde(rename_all = "kebab-case")]
struct SnapApp {
    name: String,
    desktop_file: Option<PathBuf>,
}

pub fn list() -> Vec<App> {
    query().map(|snaps| snaps.into_iter().filter_map(convert).collect()).unwrap_or_default()
}

pub fn installed(name: &str) -> Result<bool> {
    Ok(query()?.iter().any(|s| s.name == name))
}

fn query() -> Result<Vec<Snap>> {
    if !std::path::Path::new(SOCKET).exists() {
        return Ok(Vec::new());
    }
    let mut stream = UnixStream::connect(SOCKET).context("connecting to snapd")?;
    stream.set_read_timeout(Some(Duration::from_secs(10)))?;
    // HTTP/1.0: the reply comes in one piece and ends with the connection.
    stream.write_all(b"GET /v2/snaps HTTP/1.0\r\nHost: localhost\r\n\r\n")?;
    let mut reply = Vec::new();
    stream.read_to_end(&mut reply)?;
    parse(&reply)
}

fn parse(reply: &[u8]) -> Result<Vec<Snap>> {
    let split = reply.windows(4).position(|w| w == b"\r\n\r\n").context("snapd sent no answer")?;
    if !reply.split(|b| *b == b' ').nth(1).is_some_and(|code| code == b"200") {
        bail!("snapd refused to list its snaps");
    }
    Ok(serde_json::from_slice::<Reply>(&reply[split + 4..])?.result)
}

fn convert(s: Snap) -> Option<App> {
    // Runtimes other snaps stand on have no command or launcher of their own, except mesa's internal one.
    if s.kind != "app" || s.apps.is_empty() || s.name.starts_with("mesa-") {
        return None;
    }
    let launchers: Vec<PathBuf> = s.apps.iter().filter_map(|a| a.desktop_file.clone()).collect();
    let mut tokens = vec![s.name.clone()];
    tokens.extend(s.apps.iter().filter(|a| a.desktop_file.is_some()).map(|a| a.name.clone()));
    Some(App {
        key: format!("snap:{}", s.name),
        name: if s.title.is_empty() { s.name.clone() } else { s.title },
        summary: s.summary,
        version: s.version,
        source: Source::Snap,
        size: Some(s.installed_size),
        changed: parse_date(&s.install_date),
        icon: None,
        command_line: launchers.is_empty(),
        launchers,
        programs: vec![PathBuf::from("/snap").join(&s.name)],
        tokens,
        locked: None,
        note: None,
        scalable: false,
        scale: None,
        handle: Handle::Snap { name: s.name },
    })
}

/// `2026-10-30T17:51:52.1+05:00` in seconds since 1970.
fn parse_date(text: &str) -> Option<u64> {
    let num = |r: std::ops::Range<usize>| text.get(r)?.parse::<i64>().ok();
    let (y, m, d) = (num(0..4)?, num(5..7)?, num(8..10)?);
    let (h, min, s) = (num(11..13)?, num(14..16)?, num(17..19)?);
    let zone = text.get(19..)?.trim_start_matches(|c: char| c == '.' || c.is_ascii_digit());
    let offset = match zone.as_bytes().first() {
        Some(sign @ (b'+' | b'-')) => {
            let secs = zone.get(1..3)?.parse::<i64>().ok()? * 3600 + zone.get(4..6)?.parse::<i64>().ok()? * 60;
            if *sign == b'+' { secs } else { -secs }
        }
        _ => 0,
    };
    // Days since 1970, by Howard Hinnant's civil-calendar formula.
    let (y, m) = if m <= 2 { (y - 1, m + 9) } else { (y, m - 3) };
    let days = y.div_euclid(400) * 146_097 + y.rem_euclid(400) * 365 + y.rem_euclid(400) / 4 - y.rem_euclid(400) / 100 + (153 * m + 2) / 5 + d - 1 - 719_468;
    u64::try_from(days * 86_400 + h * 3600 + min * 60 + s - offset).ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn dates_convert_with_their_zone() {
        assert_eq!(parse_date("1970-01-01T00:00:00Z"), Some(0));
        assert_eq!(parse_date("2026-10-30T17:51:52.11720481+05:00"), Some(1_793_364_712));
        assert_eq!(parse_date("2024-02-29T12:00:00-01:30"), Some(1_709_213_400));
        assert_eq!(parse_date("nonsense"), None);
    }

    #[test]
    fn runtimes_are_left_out() {
        let body = br#"HTTP/1.0 200 OK
X: y

{"result":[
 {"name":"core24","type":"base","installed-size":5},
 {"name":"gtk-common-themes","type":"app","installed-size":5},
 {"name":"ghostty","type":"app","title":"Ghostty","installed-size":7,"apps":[{"name":"ghostty","desktop-file":"/d/ghostty_ghostty.desktop"}]},
 {"name":"mongo","type":"app","installed-size":7,"apps":[{"name":"mongosh"}]}]}"#;
        let reply = String::from_utf8_lossy(body).replacen("OK\n", "OK\r\n", 1).replacen("y\n\n", "y\r\n\r\n", 1);
        let apps: Vec<App> = parse(reply.as_bytes()).unwrap().into_iter().filter_map(convert).collect();
        assert_eq!(apps.iter().map(|a| (a.name.as_str(), a.command_line)).collect::<Vec<_>>(), [("Ghostty", false), ("mongo", true)]);
        assert!(parse(b"HTTP/1.0 403 Forbidden\r\n\r\n{}").is_err());
    }
}
