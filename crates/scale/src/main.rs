//! Starts one application at a display scale of its own, and stays in the background until it has closed.
//!
//!     app-terminator-scale PERCENT app|screen -- COMMAND…
//!
//! * `app`: the application gets a display layer to itself ([`layer`]), a second Xwayland that shows its windows pixel by pixel.
//! * `screen`: the whole screen takes the scale until the application has closed ([`screen`]).
//!
//! Whatever goes wrong, the application still starts, only at the usual scale.

mod command;
mod family;
mod layer;
mod looks;
mod notice;
mod screen;

use anyhow::{Context, Result};
use app_terminator_core::{
    desktop,
    env::Env,
    scale::{self, Reach, Scale},
};
use command::Start;
use family::Family;
use std::{ffi::OsString, os::unix::process::CommandExt, path::Path, process::ExitCode};

fn main() -> ExitCode {
    let mut words: Vec<OsString> = std::env::args_os().skip(1).collect();
    if words.first().is_some_and(|w| w == layer::FLAG) {
        layer::run(&words[1..]);
        return ExitCode::SUCCESS;
    }
    let text = |i: usize| words.get(i).map(|w| w.to_string_lossy().into_owned()).unwrap_or_default();
    let scale = Scale::from_words(&text(0), &text(1));
    let (Ok(scale), true, true) = (scale, text(2) == "--", words.len() > 3) else {
        eprintln!("Usage: app-terminator-scale PERCENT app|screen -- COMMAND…\nStarts COMMAND at a display scale of its own.");
        return ExitCode::from(2);
    };
    let command = words.split_off(3);
    let current = std::env::var_os("GIO_LAUNCHED_DESKTOP_FILE").map(|launcher| follow_update(Path::new(&launcher), &command));
    let command = current.flatten().unwrap_or(command);
    if command::find(&command[0]).is_none() {
        return plainly(&command);
    }
    let started = match scale.reach {
        Reach::App => alone(scale, &command),
        Reach::Screen => with_screen(scale, &command),
    };
    match started {
        Ok(code) => code,
        Err(problem) => {
            eprintln!("app-terminator-scale: {problem:#}");
            notice::show("Could not set the display scale", "The app starts at the usual scale instead.");
            plainly(&command)
        }
    }
}

/// Becomes the application, which then runs as if we had never been there.
fn plainly(command: &[OsString]) -> ExitCode {
    let problem = std::process::Command::new(&command[0]).args(&command[1..]).exec();
    eprintln!("{}: {problem}", command[0].to_string_lossy());
    ExitCode::from(127)
}

/// An update may have changed how the application starts. The launcher is brought in line for the next time; if its program has moved
/// away already, this is the command to use now.
fn follow_update(launcher: &Path, command: &[OsString]) -> Option<Vec<OsString>> {
    let env = Env::system();
    let changed = scale::refresh(launcher, &env).unwrap_or(false);
    let missing = |program: &OsString| command::find(program).is_none();
    if !changed || !missing(command.first()?) {
        return None;
    }
    let now = desktop::parse(launcher, &std::fs::read_to_string(launcher).ok()?, "")?;
    (!now.exec.is_empty()).then(|| now.exec.into_iter().map(OsString::from).collect())
}

/// The application in a display layer of its own.
fn alone(scale: Scale, command: &[OsString]) -> Result<ExitCode> {
    let family = Family::new()?;
    // In an X11 session the layer has nothing to be shown on.
    let wayland = std::env::var_os("WAYLAND_DISPLAY").is_some_and(|d| !d.is_empty());
    let screens = if wayland { screen::scales().unwrap_or_default() } else { Vec::new() };
    if !wayland || (!screens.is_empty() && screens.iter().all(|s| (s - scale.factor()).abs() < 0.01)) {
        // It is the scale the application would have anyway.
        drop(family);
        return Ok(plainly(command));
    }
    let (layer, display) = layer::start(scale, screens.iter().copied().reduce(f64::min))?;
    let start = Start::inside(command.to_vec(), &display, scale);
    // Something the application started may stay on in the background. It keeps the layer only while it uses it.
    let result = family.live(start, Some(layer.id()), || layer::in_use(&display));
    layer::stop(layer);
    result
}

/// The application with the whole screen at its scale.
fn with_screen(scale: Scale, command: &[OsString]) -> Result<ExitCode> {
    let family = Family::new()?;
    let changed = screen::Changed::to(scale.factor()).context("The screen did not take the scale")?;
    let result = family.live(Start::plain(command.to_vec()), None, || true);
    drop(changed);
    result
}
