//! Starts the application and waits for all of it: many launchers are scripts that start the real program and end at once.

use crate::command::Start;
use anyhow::{Context, Result};
use std::{
    os::{
        fd::RawFd,
        unix::process::{CommandExt, ExitStatusExt},
    },
    process::{Command, ExitCode, ExitStatus},
    time::{Duration, Instant},
};

/// How often to look whether helpers in the background still matter, and how long they may not before we stop waiting for them. (A
/// launcher that closes a moment before its game opens is not the end.)
const CHECK_EVERY: Duration = Duration::from_secs(10);
const PATIENCE: Duration = Duration::from_secs(60);

pub struct Family {
    signals: RawFd,
}

impl Family {
    /// To be called first of all: a thread that exists already would take the signals away from us, and a program started already could
    /// end unnoticed.
    pub fn new() -> Result<Self> {
        // SAFETY: plain system calls on local values.
        let signals = unsafe {
            // Programs whose parent has ended become our children instead of the session's.
            libc::prctl(libc::PR_SET_CHILD_SUBREAPER, 1);
            let set = watched();
            libc::sigprocmask(libc::SIG_BLOCK, &set, std::ptr::null_mut());
            libc::signalfd(-1, &set, libc::SFD_CLOEXEC | libc::SFD_NONBLOCK)
        };
        if signals < 0 {
            return Err(std::io::Error::last_os_error()).context("signalfd");
        }
        Ok(Self { signals })
    }

    /// Runs `start` until it and everything it started has ended, or until only helpers are left and `matter` has said for a while that they do
    /// not.
    /// `layer` is a child of ours that is not part of the application.
    pub fn live(&self, start: Start, layer: Option<u32>, matter: impl Fn() -> bool) -> Result<ExitCode> {
        let mut command = Command::new(&start.words[0]);
        command.args(&start.words[1..]).envs(start.set.iter().map(|(k, v)| (k, v)));
        start.unset.iter().for_each(|name| {
            command.env_remove(name);
        });
        let main = with_signals(&mut command).spawn().with_context(|| start.words[0].to_string_lossy().into_owned())?.id() as i32;
        let mut ended: Option<ExitStatus> = None;
        let mut idle: Option<Instant> = None;
        loop {
            // Collect everybody who has ended. The layer is left to its owner.
            for pid in children() {
                if Some(pid as u32) == layer {
                    continue;
                }
                let mut status = 0;
                // SAFETY: `status` is ours, and `pid` is a child.
                if unsafe { libc::waitpid(pid, &mut status, libc::WNOHANG) } == pid && pid == main {
                    ended = Some(ExitStatus::from_raw(status));
                }
            }
            let left = children().into_iter().any(|pid| Some(pid as u32) != layer);
            if let Some(status) = ended {
                idle = if left && matter() { None } else { idle.or_else(|| Some(Instant::now())) };
                if !left || idle.is_some_and(|since| since.elapsed() > PATIENCE) {
                    return Ok(ExitCode::from(status.code().unwrap_or(1) as u8));
                }
            }
            // While the command itself runs, nothing wakes us up but its end.
            let timeout = if ended.is_some() { CHECK_EVERY.as_millis() as i32 } else { -1 };
            if let Some(signal) = self.next(timeout).filter(|s| *s != libc::SIGCHLD) {
                // SAFETY: a signal to a child that has not been collected yet.
                if ended.is_none() {
                    unsafe { libc::kill(main, signal) };
                }
                return Ok(ExitCode::from(128 + signal as u8));
            }
        }
    }

    fn next(&self, timeout: i32) -> Option<i32> {
        let mut poll = libc::pollfd { fd: self.signals, events: libc::POLLIN, revents: 0 };
        // SAFETY: reads one whole structure into one of ours.
        unsafe {
            if libc::poll(&mut poll, 1, timeout) != 1 {
                return None;
            }
            let mut info: libc::signalfd_siginfo = std::mem::zeroed();
            let size = std::mem::size_of_val(&info);
            (libc::read(self.signals, (&raw mut info).cast(), size) == size as isize).then_some(info.ssi_signo as i32)
        }
    }
}

impl Drop for Family {
    fn drop(&mut self) {
        // (this program may be about to become the application)
        // SAFETY: plain system calls; the descriptor is ours.
        unsafe {
            libc::prctl(libc::PR_SET_CHILD_SUBREAPER, 0);
            libc::close(self.signals);
            unblock();
        }
    }
}

fn watched() -> libc::sigset_t {
    // SAFETY: fills in a local value.
    unsafe {
        let mut set: libc::sigset_t = std::mem::zeroed();
        libc::sigemptyset(&mut set);
        for signal in [libc::SIGCHLD, libc::SIGTERM, libc::SIGINT, libc::SIGHUP] {
            libc::sigaddset(&mut set, signal);
        }
        set
    }
}

fn unblock() {
    // SAFETY: a plain system call.
    unsafe { libc::sigprocmask(libc::SIG_UNBLOCK, &watched(), std::ptr::null_mut()) };
}

/// Lets a program we start have the signals we keep to ourselves: it would inherit that, and could not be asked to end.
pub fn with_signals(command: &mut Command) -> &mut Command {
    // SAFETY: only makes system calls that are allowed between fork and exec.
    unsafe {
        command.pre_exec(|| {
            unblock();
            Ok(())
        })
    }
}

/// Our children, those that have ended but were not collected included.
fn children() -> Vec<i32> {
    let read = |task: std::fs::DirEntry| std::fs::read_to_string(task.path().join("children")).ok();
    let tasks = std::fs::read_dir("/proc/self/task").into_iter().flatten().flatten();
    tasks.filter_map(read).flat_map(|text| text.split_ascii_whitespace().filter_map(|p| p.parse().ok()).collect::<Vec<_>>()).collect()
}
