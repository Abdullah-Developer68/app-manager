mod server;
pub mod xstate;

use crate::server::{NoConnection, PendingSurfaceState, ServerState};
use crate::xstate::{RealConnection, XState};
use log::{error, info};
use rustix::event::{PollFd, PollFlags, Timespec, poll};
use server::selection::{Clipboard, Primary};
use smithay_client_toolkit::data_device_manager::WritePipe;
use std::io::{BufRead, BufReader, Read, Write};
use std::os::fd::{AsFd, AsRawFd, BorrowedFd, OwnedFd};
use std::os::unix::net::UnixStream;
use std::os::unix::process::{CommandExt, ExitStatusExt};
use std::process::{Command, ExitStatus, Stdio};
use wayland_server::Display;
use xcb::x;

pub trait XConnection: Sized + 'static {
    type X11Selection: X11Selection;

    fn set_window_dims(&mut self, window: x::Window, dims: PendingSurfaceState) -> bool;
    fn set_window_state(&mut self, window: x::Window, fullscreen: bool, maximized: bool);
    fn focus_window(&mut self, window: x::Window, output_name: Option<String>);
    fn send_take_focus(&mut self, window: x::Window);
    fn close_window(&mut self, window: x::Window);
    fn unmap_window(&mut self, window: x::Window);
    fn raise_to_top(&mut self, window: x::Window);
}

pub trait X11Selection {
    fn mime_types(&self) -> Vec<&str>;
    fn write_to(&self, mime: &str, pipe: WritePipe);
}

type EarlyServerState = ServerState<NoConnection<<RealConnection as XConnection>::X11Selection>>;
type RealServerState = ServerState<RealConnection>;

pub trait RunData {
    fn display(&self) -> Option<&str>;
    fn listenfds(&mut self) -> Vec<OwnedFd>;
    fn flags(&self) -> &[String] {
        &[]
    }
    fn server(&self) -> Option<UnixStream> {
        None
    }
    fn created_server(&self) {}
    fn connected_server(&self) {}
    fn quit_rx(&self) -> Option<UnixStream> {
        None
    }
    fn xwayland_ready(&self, _display: String, _pid: u32) {}
    fn max_req_len_bytes(&self) -> Option<usize> {
        None
    }
    /// What the apps are told about text size and looks. Without it, the text size follows the screen's scale.
    fn app_settings(&self) -> Option<AppSettings> {
        None
    }
}

/// What the apps inside are told, whatever the screen's scale is.
#[derive(Debug, Clone)]
pub struct AppSettings {
    /// The size apps should draw themselves at: 1.0 is the normal size.
    pub scale: f64,
    /// The scale of the screen, so that the first window is right from the start. Otherwise it is only known once there is one.
    pub screen_scale: Option<f64>,
    /// The name the window manager gives itself. Some programs only draw their own title bars on desktops they know.
    pub desktop: Option<String>,
    pub title_bars: TitleBars,
    pub app_names: Option<AppNames>,
    /// Further desktop settings, by their XSETTINGS name, such as `Net/ThemeName`.
    pub xsettings: Vec<(String, SettingValue)>,
    /// Further X resources, such as `Xcursor.theme`.
    pub resources: Vec<(String, String)>,
}

/// By which name the desktop knows the app of a window, and so its icon and its place in the dock.
#[derive(Debug, Clone)]
pub struct AppNames {
    /// Classes of windows that some launcher on this computer is for, and the names of those launchers.
    pub known: std::collections::HashSet<String>,
    /// The launcher the app was started with: for windows with any other class, or none.
    pub launcher: String,
}

impl AppNames {
    fn of(&self, class: Option<&str>) -> String {
        // (the two ways GNOME looks for it)
        let known = |class: &&str| {
            self.known.contains(*class) || self.known.contains(&class.to_lowercase().replace(' ', "-"))
        };
        class.filter(known).unwrap_or(&self.launcher).to_owned()
    }
}

/// Title bars for windows whose program leaves them to the desktop.
#[derive(Debug, Clone)]
pub struct TitleBars {
    pub dark: bool,
    pub left: Vec<TitleButton>,
    pub right: Vec<TitleButton>,
    /// A font file, and which of the fonts in it.
    pub font: Option<(std::path::PathBuf, u32)>,
    /// The pointer's theme and size.
    pub cursor: Option<(String, u32)>,
}

impl Default for TitleBars {
    fn default() -> Self {
        Self {
            dark: false,
            left: Vec::new(),
            right: vec![
                TitleButton::Minimize,
                TitleButton::Maximize,
                TitleButton::Close,
            ],
            font: None,
            cursor: None,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TitleButton {
    Minimize,
    Maximize,
    Close,
}

#[derive(Debug, Clone, PartialEq)]
pub enum SettingValue {
    Integer(i32),
    Text(String),
}

pub const fn timespec_from_millis(millis: u64) -> Timespec {
    let d = std::time::Duration::from_millis(millis);
    Timespec {
        tv_sec: d.as_secs() as i64,
        tv_nsec: d.subsec_nanos() as i64,
    }
}

pub fn version() -> &'static str {
    env!("CARGO_PKG_VERSION")
}

pub fn main(mut data: impl RunData) -> Option<()> {
    info!("Starting xwayland-satellite version {}", version());

    let mut display = Display::new().unwrap();
    let dh = display.handle();
    data.created_server();

    let (xsock_wl, xsock_xwl) = UnixStream::pair().unwrap();
    let (ready_tx, ready_rx) = UnixStream::pair().unwrap();
    // Xwayland gets its connection to us ready-made. With a socket it has to find by name, it can end up with another one of us that
    // has the same name just then.
    let (connection, connection_xwl) = UnixStream::pair().unwrap();
    let mut xwayland = Command::new("Xwayland");
    if let Some(display) = data.display() {
        xwayland.arg(display);
    }

    let fds = data.listenfds();
    for fd in &fds {
        xwayland.args(["-listenfd", &fd.as_raw_fd().to_string()]);
    }

    xwayland
        .args([
            "-rootless",
            // Otherwise it starts over when its last program has left, and looks for a desktop to show itself on once more.
            "-noreset",
            "-force-xrandr-emulation",
            "-wm",
            &xsock_xwl.as_raw_fd().to_string(),
            "-displayfd",
            &ready_tx.as_raw_fd().to_string(),
        ])
        .args(data.flags())
        .env("WAYLAND_SOCKET", connection_xwl.as_raw_fd().to_string())
        .stderr(Stdio::piped());
    let for_xwayland = [&xsock_xwl, &ready_tx, &connection_xwl].map(|s| s.as_raw_fd());
    // Only Xwayland keeps them, and no other program that is started meanwhile.
    // SAFETY: a system call that is allowed between fork and exec, on descriptors that are open until after spawn.
    unsafe {
        xwayland.pre_exec(move || {
            for fd in for_xwayland {
                rustix::io::fcntl_setfd(BorrowedFd::borrow_raw(fd), rustix::io::FdFlags::empty())?;
            }
            Ok(())
        });
    }
    let mut xwayland = xwayland.spawn().unwrap();

    // Now that Xwayland spawned and got the listenfds, we can close them here.
    drop(fds);
    // Close our copy of the WM socket so Xwayland exiting produces EOF on xsock_wl.
    drop(xsock_xwl);
    drop(connection_xwl);

    let xwl_pid = xwayland.id();

    let (mut finish_tx, finish_rx) = UnixStream::pair().unwrap();
    let stderr = xwayland.stderr.take().unwrap();
    std::thread::spawn(move || {
        let reader = BufReader::new(stderr);
        for line in reader.lines() {
            let line = line.unwrap();
            info!(target: "xwayland_process", "{line}");
        }
        let status = xwayland.wait().unwrap().into_raw();
        // On a successful integration test, the rx will be dropped, so keep logs/GDB clean
        let _ = finish_tx.write_all(&status.to_ne_bytes());
    });

    fn xwayland_exit_code(rx: &mut UnixStream) -> ExitStatus {
        let mut data = [0; std::mem::size_of::<i32>()];
        rx.read_exact(&mut data).unwrap();
        ExitStatus::from_raw(i32::from_ne_bytes(data))
    }

    data.connected_server();
    let mut server_state = EarlyServerState::new(dh, data.server(), connection);
    server_state.run();

    // Remove the lifetimes on our fds to avoid borrowing issues, since we know they will exist for
    // the rest of our program anyway
    let server_fd = unsafe { BorrowedFd::borrow_raw(server_state.clientside_fd().as_raw_fd()) };
    let display_fd = unsafe { BorrowedFd::borrow_raw(display.backend().poll_fd().as_raw_fd()) };

    // `finish_rx` only writes the status code of `Xwayland` exiting, so it is reasonable to use as
    // the UnixStream of choice when not running the integration tests.
    let mut quit_rx = data.quit_rx().unwrap_or(finish_rx);

    let mut fds = [
        PollFd::from_borrowed_fd(server_fd, PollFlags::IN),
        PollFd::new(&xsock_wl, PollFlags::IN),
        PollFd::from_borrowed_fd(display_fd, PollFlags::IN),
        PollFd::new(&quit_rx, PollFlags::IN),
        PollFd::new(&ready_rx, PollFlags::IN),
    ];

    loop {
        match poll(&mut fds, None) {
            Ok(_) => {
                if !fds[3].revents().is_empty() {
                    let status = xwayland_exit_code(&mut quit_rx);
                    if status != ExitStatus::default() {
                        error!("Xwayland exited early with {status}");
                    }
                    return None;
                }
                if !fds[4].revents().is_empty() {
                    break;
                }
            }
            Err(other) => panic!("Poll failed: {other:?}"),
        }

        display.dispatch_clients(&mut *server_state).unwrap();
        server_state.run();
        display.flush_clients().unwrap();
    }

    let mut xstate = XState::new(xsock_wl.as_fd());
    if let Some(bytes) = data.max_req_len_bytes() {
        xstate.set_max_req_bytes(bytes);
    }
    let app_settings = data.app_settings();
    if let Some(settings) = &app_settings {
        xstate.apply_app_settings(settings);
        let _ = server::LOOK.set(settings.title_bars.clone());
        if let Some(scale) = settings.screen_scale {
            server_state.set_screen_scale(scale);
        }
        if let Some(names) = &settings.app_names {
            server_state.set_app_names(names.clone());
        }
    }

    let mut reader = BufReader::new(&ready_rx);
    {
        let mut display = String::new();
        reader.read_line(&mut display).unwrap();
        display.pop();
        display.insert(0, ':');
        info!("Connected to Xwayland on {display}");
        data.xwayland_ready(display, xwl_pid);
    }
    let mut server_state = xstate.server_state_setup(server_state);

    loop {
        xstate.handle_events(&mut server_state);

        display.dispatch_clients(&mut *server_state).unwrap();
        server_state.run();
        display.flush_clients().unwrap();

        if let Some(sel) = server_state.new_selection::<Clipboard>() {
            xstate.set_clipboard(sel);
        }

        if let Some(sel) = server_state.new_selection::<Primary>() {
            xstate.set_primary_selection(sel);
        }

        if let Some(scale) = server_state.new_global_scale()
            && app_settings.is_none()
        {
            xstate.update_global_scale(scale);
        }

        let no_wait = Timespec::default();
        match poll(&mut fds, xstate.events_waiting().then_some(&no_wait)) {
            Ok(_) => {
                if !fds[3].revents().is_empty() {
                    let status = xwayland_exit_code(&mut quit_rx);
                    if status != ExitStatus::default() {
                        error!("Xwayland exited early with {status}");
                    }
                    return None;
                }
            }
            Err(other) => panic!("Poll failed: {other:?}"),
        }
    }
}
