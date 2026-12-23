//! The display layer: a private Xwayland that shows up on the desktop as ordinary windows.
//!
//! GNOME's own Xwayland gives programs a screen in scaled units and enlarges what they draw, which blurs it. This one gives them every
//! pixel of the screen. It runs as a process of its own, so that whatever happens to it, somebody is left to clean up.

use crate::{family::with_signals, looks};
use anyhow::{Result, bail};
use app_terminator_core::scale::Scale;
use std::{
    cell::RefCell,
    ffi::OsString,
    io::{BufRead, BufReader, Write},
    os::fd::AsRawFd,
    process::{Child, Command, Stdio},
    thread::JoinHandle,
    time::Duration,
};
use xwayland_satellite::{AppSettings, RunData};

/// Makes this program be the layer.
pub const FLAG: &str = "--layer";
const READY_WITHIN: Duration = Duration::from_secs(15);

/// Starts a layer and waits until programs can open windows on it. Also returns its name, such as `:3`.
/// `screen` is the scale of the screen, where it is known.
pub fn start(scale: Scale, screen: Option<f64>) -> Result<(Child, String)> {
    let mut command = Command::new("/proc/self/exe");
    command.arg(FLAG).arg(scale.factor().to_string()).args(screen.map(|s| s.to_string())).stdin(Stdio::null()).stdout(Stdio::piped());
    let mut child = with_signals(&mut command).spawn()?;
    let out = child.stdout.take().unwrap();
    let mut ready = libc::pollfd { fd: out.as_raw_fd(), events: libc::POLLIN, revents: 0 };
    let mut name = String::new();
    // SAFETY: one valid pollfd.
    if unsafe { libc::poll(&mut ready, 1, READY_WITHIN.as_millis() as i32) } == 1 {
        // (not to the end: Xwayland holds the other side open)
        BufReader::new(out).read_line(&mut name)?;
    }
    let name = name.trim_end().to_owned();
    if name.is_empty() {
        stop(child);
        bail!("The display layer did not start. Is Xwayland installed?");
    }
    Ok((child, name))
}

pub fn stop(mut layer: Child) {
    let _ = layer.kill();
    let _ = layer.wait();
}

/// Whether any program is connected to the layer called `display`.
pub fn in_use(display: &str) -> bool {
    let socket = format!("/tmp/.X11-unix/X{}", display.trim_start_matches(':'));
    let connected = |line: &str| {
        let mut words = line.split_ascii_whitespace();
        // Num RefCount Protocol Flags Type St Inode Path, where St is 03 for an open connection.
        words.nth(5) == Some("03") && words.nth(1).is_some_and(|p| p.trim_start_matches('@') == socket)
    };
    std::fs::read_to_string("/proc/net/unix").is_ok_and(|text| text.lines().any(connected))
}

struct Data {
    settings: RefCell<Option<JoinHandle<AppSettings>>>,
}

impl RunData for Data {
    fn display(&self) -> Option<&str> {
        None // the first free one
    }

    fn listenfds(&mut self) -> Vec<std::os::fd::OwnedFd> {
        Vec::new()
    }

    fn app_settings(&self) -> Option<AppSettings> {
        self.settings.borrow_mut().take()?.join().ok()
    }

    /// (called once the settings are in place, so that no program sees others)
    fn xwayland_ready(&self, display: String, _pid: u32) {
        let _ = writeln!(std::io::stdout(), "{display}");
    }
}

/// The layer itself. Returns when Xwayland has ended.
pub fn run(words: &[OsString]) {
    // SAFETY: plain system calls. The layer must not outlive the one who started it.
    unsafe {
        libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGTERM);
        if libc::getppid() == 1 {
            return;
        }
    }
    let number = |i: usize| words.get(i).and_then(|w| w.to_str()?.parse::<f64>().ok());
    let (scale, screen) = (number(0).unwrap_or(1.0), number(1));
    // Read while Xwayland starts.
    let settings = std::thread::spawn(move || looks::read(scale, screen));
    xwayland_satellite::main(Data { settings: RefCell::new(Some(settings)) });
}
