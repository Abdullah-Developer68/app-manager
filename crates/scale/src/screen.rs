//! The scale of the whole screen, through GNOME's display service. It is changed for the session only: what is chosen in Settings stays
//! chosen, and counts again after the application has closed, at the latest after the next login.

use anyhow::{Context, Result, bail};
use serde::{Deserialize, Serialize};
use std::{
    collections::HashMap,
    fs::File,
    io::{Read, Seek, Write},
    path::PathBuf,
};
use zbus::{
    blocking::Connection,
    zvariant::{OwnedValue, Value},
};

const SERVICE: &str = "org.gnome.Mutter.DisplayConfig";
const PATH: &str = "/org/gnome/Mutter/DisplayConfig";

type Properties = HashMap<String, OwnedValue>;
/// Name, width, height, refresh rate, preferred scale, supported scales.
type Mode = (String, i32, i32, f64, f64, Vec<f64>, Properties);
type Name = (String, String, String, String);
type Monitor = (Name, Vec<Mode>, Properties);
/// X, y, scale, transform, primary, the monitors that show it.
type Area = (i32, i32, f64, u32, bool, Vec<Name>, Properties);

struct Screens {
    bus: Connection,
    serial: u32,
    monitors: Vec<Monitor>,
    areas: Vec<Area>,
    properties: Properties,
}

fn flag(properties: &Properties, name: &str) -> bool {
    properties.get(name).is_some_and(|v| bool::try_from(v) == Ok(true))
}

impl Screens {
    fn read() -> Result<Self> {
        let bus = Connection::session()?;
        let reply = bus.call_method(Some(SERVICE), PATH, Some(SERVICE), "GetCurrentState", &())?;
        let (serial, monitors, areas, properties) = reply.body().deserialize()?;
        Ok(Self { bus, serial, monitors, areas, properties })
    }

    fn mode(&self, area: &Area) -> Option<&Mode> {
        let shown = area.5.first()?;
        self.monitors.iter().find(|m| m.0 == *shown)?.1.iter().find(|mode| flag(&mode.6, "is-current"))
    }

    fn scales(&self) -> HashMap<String, f64> {
        self.areas.iter().filter_map(|a| Some((a.5.first()?.0.clone(), a.2))).collect()
    }

    /// Gives every screen the scale `wanted` has for it, or the nearest it supports.
    fn apply(&self, wanted: impl Fn(&str) -> Option<f64>) -> Result<()> {
        let mut new = Vec::new();
        for area in &self.areas {
            let name = &area.5.first().context("A screen without a monitor")?.0;
            let mode = self.mode(area).context("A screen without a mode")?;
            let wanted = wanted(name).unwrap_or(area.2);
            let nearest = mode.5.iter().copied().min_by(|a, b| (a - wanted).abs().total_cmp(&(b - wanted).abs())).unwrap_or(1.0);
            // (1.75 is not possible on every screen; 1.739 is as good)
            if (nearest - wanted).abs() > 0.13 {
                bail!("{name} cannot be shown at {:.0} %", wanted * 100.0);
            }
            let turned = area.3 % 2 == 1;
            let (width, height) = if turned { (mode.2, mode.1) } else { (mode.1, mode.2) };
            // In the older layout, positions count pixels and do not depend on the scale.
            let unit = |scale: f64| if self.logical() { scale } else { 1.0 };
            let size = |scale: f64| ((f64::from(width) / unit(scale)).round() as i32, (f64::from(height) / unit(scale)).round() as i32);
            new.push(Placed { old: (area.0, area.1), old_size: size(area.2), size: size(nearest), scale: nearest });
        }
        let places = arrange(&new);
        let config: Vec<_> = self
            .areas
            .iter()
            .zip(&new)
            .zip(places)
            .map(|((area, new), (x, y))| {
                let shown: Vec<(String, String, HashMap<&str, Value>)> = area
                    .5
                    .iter()
                    .filter_map(|name| {
                        let mode = self.monitors.iter().find(|m| m.0 == *name)?.1.iter().find(|mode| flag(&mode.6, "is-current"))?;
                        Some((name.0.clone(), mode.0.clone(), HashMap::new()))
                    })
                    .collect();
                (x, y, new.scale, area.3, area.4, shown)
            })
            .collect();
        let mut properties = HashMap::<&str, Value>::new();
        if self.properties.contains_key("supports-changing-layout-mode")
            && let Some(mode) = self.properties.get("layout-mode").and_then(|v| u32::try_from(v).ok())
        {
            properties.insert("layout-mode", mode.into());
        }
        const TEMPORARY: u32 = 1;
        self.bus.call_method(Some(SERVICE), PATH, Some(SERVICE), "ApplyMonitorsConfig", &(self.serial, TEMPORARY, config, properties))?;
        Ok(())
    }

    fn logical(&self) -> bool {
        self.properties.get("layout-mode").and_then(|v| u32::try_from(v).ok()) == Some(1)
    }
}

struct Placed {
    old: (i32, i32),
    old_size: (i32, i32),
    size: (i32, i32),
    scale: f64,
}

/// Where screens of a new size go so that those next to each other still touch.
fn arrange(screens: &[Placed]) -> Vec<(i32, i32)> {
    let along = |start: fn(&Placed) -> i32, old: fn(&Placed) -> i32, new: fn(&Placed) -> i32| {
        let mut order: Vec<usize> = (0..screens.len()).collect();
        order.sort_by_key(|i| start(&screens[*i]));
        let mut at = vec![0; screens.len()];
        for i in order {
            let me = start(&screens[i]);
            let before = screens.iter().enumerate().filter(|(_, s)| start(s) + old(s) == me && old(s) > 0);
            at[i] = before.map(|(j, s)| at[j] + new(s)).max().unwrap_or_else(|| {
                // Not flush with another: keep its share of the distance.
                let s = &screens[i];
                if me == 0 { 0 } else { (f64::from(me) * f64::from(new(s)) / f64::from(old(s).max(1))).round() as i32 }
            });
        }
        at
    };
    let xs = along(|s| s.old.0, |s| s.old_size.0, |s| s.size.0);
    let ys = along(|s| s.old.1, |s| s.old_size.1, |s| s.size.1);
    xs.into_iter().zip(ys).collect()
}

/// The scale of each screen now.
pub fn scales() -> Result<Vec<f64>> {
    Ok(Screens::read()?.areas.iter().map(|a| a.2).collect())
}

/// Who changed the scale, and from what. Shared by all running applications of this kind.
#[derive(Default, Serialize, Deserialize)]
struct Record {
    before: HashMap<String, f64>,
    /// In the order they started: process, when it started, and the scale it asked for.
    users: Vec<(u32, u64, f64)>,
}

impl Record {
    /// The record, locked until it is dropped. Leaves out users that have crashed.
    fn open() -> Result<(File, Self)> {
        let folder = PathBuf::from(std::env::var_os("XDG_RUNTIME_DIR").context("no XDG_RUNTIME_DIR")?).join("app-terminator");
        std::fs::create_dir_all(&folder)?;
        let mut file = File::options().read(true).write(true).create(true).truncate(false).open(folder.join("screen.json"))?;
        file.lock()?;
        let mut text = String::new();
        file.read_to_string(&mut text)?;
        let mut record: Self = serde_json::from_str(&text).unwrap_or_default();
        record.users.retain(|(pid, started, _)| start_time(*pid) == Some(*started));
        Ok((file, record))
    }

    fn save(&self, file: &mut File) -> Result<()> {
        file.set_len(0)?;
        file.rewind()?;
        file.write_all(serde_json::to_string(self)?.as_bytes())?;
        Ok(())
    }
}

/// Tells a process from a later one with the same number.
fn start_time(pid: u32) -> Option<u64> {
    let stat = std::fs::read_to_string(format!("/proc/{pid}/stat")).ok()?;
    stat.rsplit_once(')')?.1.split_ascii_whitespace().nth(19)?.parse().ok()
}

/// The screen at another scale, until this is dropped.
pub struct Changed;

impl Changed {
    pub fn to(scale: f64) -> Result<Self> {
        let (mut file, mut record) = Record::open()?;
        let screens = Screens::read()?;
        let now = screens.scales();
        // After a crash the record still knows the scale from before.
        let left_over = record.users.is_empty() && !record.before.is_empty() && is(&now, |_| Some(scale));
        if record.users.is_empty() && !left_over {
            record.before = now.clone();
        }
        let me = std::process::id();
        record.users.push((me, start_time(me).unwrap_or(0), scale));
        if !is(&now, |_| Some(scale)) {
            screens.apply(|_| Some(scale))?;
        }
        record.save(&mut file)?;
        Ok(Self)
    }

    fn undo() -> Result<()> {
        let (mut file, mut record) = Record::open()?;
        let me = std::process::id();
        let mine = record.users.iter().find(|u| u.0 == me).map(|u| u.2);
        record.users.retain(|u| u.0 != me);
        let screens = Screens::read()?;
        let now = screens.scales();
        match record.users.last() {
            // Another application still wants its scale.
            Some((.., scale)) => {
                if !is(&now, |_| Some(*scale)) {
                    screens.apply(|_| Some(*scale))?;
                }
            }
            None => {
                // If it is not what we made it, somebody has chosen another scale meanwhile, and that one stays.
                if mine.is_some_and(|mine| is(&now, |_| Some(mine))) && !is(&now, |name| record.before.get(name).copied()) {
                    screens.apply(|name| record.before.get(name).copied())?;
                }
                record = Record::default();
            }
        }
        record.save(&mut file)
    }
}

/// Whether all screens are at the scale `wanted` has for them.
fn is(now: &HashMap<String, f64>, wanted: impl Fn(&str) -> Option<f64>) -> bool {
    now.iter().all(|(name, scale)| wanted(name).is_none_or(|w| (w - scale).abs() < 0.13))
}

impl Drop for Changed {
    fn drop(&mut self) {
        if let Err(problem) = Self::undo() {
            eprintln!("app-terminator-scale: the screen keeps its scale: {problem:#}");
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn screen(old: (i32, i32), pixels: (i32, i32), from: f64, to: f64) -> Placed {
        let size = |s: f64| ((f64::from(pixels.0) / s).round() as i32, (f64::from(pixels.1) / s).round() as i32);
        Placed { old, old_size: size(from), size: size(to), scale: to }
    }

    #[test]
    fn neighbouring_screens_still_touch() {
        let one = [screen((0, 0), (1920, 1080), 1.25, 1.0)];
        assert_eq!(arrange(&one), [(0, 0)]);
        // A laptop at 125 % to the left of a larger screen at 100 %.
        let two = [screen((0, 0), (1920, 1080), 1.25, 1.0), screen((1536, 0), (2560, 1440), 1.0, 1.0)];
        assert_eq!(arrange(&two), [(0, 0), (1920, 0)]);
        // The second one above the first.
        let above = [screen((0, 864), (1920, 1080), 1.25, 1.0), screen((0, 0), (1920, 1080), 1.25, 1.0)];
        assert_eq!(arrange(&above), [(0, 1080), (0, 0)]);
    }

    #[test]
    fn a_process_is_known_by_its_start() {
        let me = std::process::id();
        assert!(start_time(me).is_some_and(|t| t > 0) && start_time(me) == start_time(me));
        assert_eq!(start_time(u32::MAX), None);
    }
}
