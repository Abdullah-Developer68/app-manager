//! Runs the package managers: their progress, their endings in words, and how to stop one.

use std::{
    collections::BTreeSet,
    io::{BufRead, BufReader, Read, Write},
    os::unix::process::CommandExt,
    path::Path,
    process::{Child, Command, Stdio},
    sync::{Arc, Mutex, MutexGuard, PoisonError},
};

pub const HELPER: &str = "/usr/libexec/app-manager-helper";

#[derive(Clone, Debug, PartialEq)]
pub enum Progress {
    Step {
        text: String,
        /// It can be broken off here without leaving something half done.
        can_stop: bool,
    },
    /// 0 to 100, of the step it is at.
    Percent(f32),
}

impl Progress {
    pub fn step(text: impl Into<String>) -> Self {
        Self::Step { text: text.into(), can_stop: false }
    }
}

#[derive(Clone, Debug, PartialEq)]
pub enum Failure {
    /// The password prompt was closed or refused. Nothing changed.
    NotAllowed,
    /// The user broke it off.
    Stopped,
    Failed(String),
}

/// What the helper is at while it updates. It says so in a line of its own.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Phase {
    Refresh,
    Download,
    Install,
    Snaps,
}

impl Phase {
    const ALL: [(Phase, &str, &str); 4] = [
        (Phase::Refresh, "phase:refresh", "Asking for the newest versions"),
        (Phase::Download, "phase:download", "Downloading"),
        (Phase::Install, "phase:install", "Installing"),
        (Phase::Snaps, "phase:snaps", "Updating snaps"),
    ];

    pub fn line(self) -> &'static str {
        Self::ALL.iter().find(|(phase, ..)| *phase == self).map_or("", |(_, line, _)| line)
    }

    fn progress(line: &str) -> Option<Progress> {
        let (phase, _, text) = Self::ALL.iter().find(|(_, word, _)| *word == line)?;
        Some(Progress::Step { text: (*text).into(), can_stop: matches!(phase, Phase::Refresh | Phase::Download) })
    }
}

/// Breaks off what is running, from another thread. What must not end halfway ignores it.
#[derive(Clone, Default)]
pub struct Stop(Arc<Mutex<Stopping>>);

#[derive(Default)]
struct Stopping {
    asked: bool,
    child: Option<Child>,
}

impl Stop {
    fn state(&self) -> MutexGuard<'_, Stopping> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }

    pub fn ask(&self) {
        let mut state = self.state();
        state.asked = true;
        let Some(child) = &mut state.child else { return };
        // The helper runs as root, where a signal from here does not reach, and knows better than we do whether it can stop.
        let _ = match &mut child.stdin {
            Some(input) => input.write_all(STOP.as_bytes()).and_then(|_| input.flush()),
            None => child.kill(),
        };
    }

    pub fn asked(&self) -> bool {
        self.state().asked
    }
}

/// What the helper reads when it should stop.
pub const STOP: &str = "stop\n";

/// The root helper with `args`, behind the password prompt.
pub fn helper(args: &[&str]) -> Result<Command, Failure> {
    if !Path::new(HELPER).exists() {
        return Err(Failure::Failed("App Manager’s helper is not installed. Install the .deb package to do this.".into()));
    }
    let mut command = Command::new("pkexec");
    command.arg(HELPER).args(args);
    Ok(command)
}

/// Runs `command`, passing its progress on, and turns how it ended into an answer for the user. Stopping it ends it at once.
pub fn run(command: &mut Command, stop: &Stop, progress: &mut dyn FnMut(Progress)) -> Result<(), Failure> {
    follow(command.stdin(Stdio::null()), stop, progress)
}

/// The same for the [`helper`], which is told when it should stop.
pub fn run_helper(command: &mut Command, stop: &Stop, progress: &mut dyn FnMut(Progress)) -> Result<(), Failure> {
    follow(command.stdin(Stdio::piped()), stop, progress)
}

fn follow(command: &mut Command, stop: &Stop, progress: &mut dyn FnMut(Progress)) -> Result<(), Failure> {
    let name = command.get_program().to_string_lossy().into_owned();
    // (in a group of its own, Ctrl+C in the terminal the app was started from does not reach it)
    command.env("LC_ALL", "C.UTF-8").stdout(Stdio::piped()).stderr(Stdio::piped()).process_group(0);
    let mut child = command.spawn().map_err(|e| Failure::Failed(format!("{name} could not be started: {e}")))?;
    let mut errors = child.stderr.take().expect("piped");
    let output = child.stdout.take().expect("piped");
    stop.state().child = Some(child);
    if stop.asked() {
        stop.ask();
    }
    // Read apart, or a full pipe would stop the program while we wait for the other one.
    let errors = std::thread::spawn(move || {
        let mut bytes = Vec::new();
        let _ = errors.read_to_end(&mut bytes);
        String::from_utf8_lossy(&bytes).into_owned()
    });
    let mut last = String::new();
    for line in BufReader::new(output).split(b'\n').map_while(Result::ok) {
        let line = String::from_utf8_lossy(&line).into_owned();
        match progress_in(&line) {
            Some(news) => progress(news),
            None if !line.trim().is_empty() => last = line,
            None => {}
        }
    }
    let child = stop.state().child.take();
    let status = child.expect("only taken here").wait().map_err(|e| Failure::Failed(e.to_string()))?;
    let errors = errors.join().unwrap_or_default();
    if status.success() {
        return Ok(());
    }
    if stop.asked() {
        return Err(Failure::Stopped);
    }
    Err(explain(&name, status.code(), if errors.trim().is_empty() { &last } else { &errors }))
}

/// `pmstatus:vlc:40.0:Removing vlc (amd64)` and `dlstatus:2:12.5:Retrieving file 2 of 9` from apt, `Updating org.gnome.Platform` from
/// Flatpak, and the phases of the helper.
fn progress_in(line: &str) -> Option<Progress> {
    if let Some(rest) = line.strip_prefix("pmstatus:").or_else(|| line.strip_prefix("dlstatus:")) {
        return rest.split(':').nth(1)?.parse().ok().map(Progress::Percent);
    }
    let from_flatpak = || {
        let (verb, id) = line.trim().split_once(' ')?;
        let one = matches!(verb, "Updating" | "Installing" | "Uninstalling") && id.contains('.') && !id.contains(' ');
        one.then(|| Progress::Step { text: format!("{verb} {}", id.split('/').find(|part| part.contains('.')).unwrap_or(id)), can_stop: true })
    };
    Phase::progress(line).or_else(from_flatpak)
}

/// Whether a program failed because it could not reach the internet, going by its (lower case) words.
pub(crate) fn offline(lower: &str) -> bool {
    let words = ["resolve host", "could not resolve", "failure resolving", "no such host", "could not connect", "network is unreachable", "failed to fetch"];
    words.iter().any(|w| lower.contains(w))
}

fn explain(program: &str, code: Option<i32>, errors: &str) -> Failure {
    let lower = errors.to_lowercase();
    let says = |words: &[&str]| words.iter().any(|w| lower.contains(w));
    if (program == "pkexec" && code == Some(126))
        || says(&["not authorized", "not allowed for user", "access denied", "authentication cancel", "request dismissed", "cancelled"])
    {
        return Failure::NotAllowed;
    }
    if says(&["could not get lock", "dpkg frontend lock"]) {
        return Failure::Failed("Another program is installing or removing software. Try again when it is done.".into());
    }
    if offline(&lower) {
        // apt names each file. When all are from one place, it may just as well be that place.
        let hosts: BTreeSet<&str> = errors.split("Failed to fetch ").skip(1).filter_map(|rest| rest.split('/').nth(2)).collect();
        let from = if let (1, Some(host)) = (hosts.len(), hosts.first()) { format!(" from {host}") } else { String::new() };
        return Failure::Failed(format!("The download{from} failed. Check the internet connection and try again."));
    }
    if says(&["has running apps"]) {
        return Failure::Failed("It is open. Close it and try again.".into());
    }
    // The last line with something to say; apt and flatpak both put the reason there.
    let line = errors.lines().map(str::trim).rfind(|l| !l.is_empty()).unwrap_or("It gave no reason.");
    let line = line.trim_start_matches("E: ").trim_start_matches("error: ").trim_start_matches("Error: ");
    Failure::Failed(line.to_owned())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::{Duration, Instant};

    fn shell(script: &str) -> Command {
        let mut command = Command::new("sh");
        command.args(["-c", script]);
        command
    }

    #[test]
    fn endings_are_explained() {
        assert_eq!(explain("pkexec", Some(126), "Request dismissed"), Failure::NotAllowed);
        assert_eq!(explain("flatpak", Some(1), "error: Flatpak system operation Uninstall not allowed for user"), Failure::NotAllowed);
        assert_eq!(
            explain("pkexec", Some(100), "W: x\nE: Sub-process returned an error code (1)\n"),
            Failure::Failed("Sub-process returned an error code (1)".into())
        );
        let starts = |errors: &str, with: &str| matches!(explain("pkexec", Some(1), errors), Failure::Failed(m) if m.starts_with(with));
        assert!(starts("E: Could not get lock /var/lib/dpkg/lock-frontend", "Another program"));
        assert!(starts("E: Failed to fetch http://x/y.deb  Temporary failure resolving 'x'", "The download from x failed"));
        assert!(starts("E: Failed to fetch http://x/y.deb  a\nE: Failed to fetch https://z/y.deb  a", "The download failed"));
        assert!(starts("error: cannot refresh \"ghostty\": snap \"ghostty\" has running apps (ghostty), pids: 12", "It is open"));
    }

    #[test]
    fn progress_is_found_among_other_lines() {
        assert_eq!(progress_in("pmstatus:vlc:40.0:Removing vlc"), Some(Progress::Percent(40.0)));
        assert_eq!(progress_in("dlstatus:2:12.5:Retrieving file 2 of 9 (3s remaining)"), Some(Progress::Percent(12.5)));
        assert_eq!(progress_in("Removing vlc ..."), None);
        assert_eq!(progress_in("Installing new version of config file /etc/x.conf ..."), None);
        assert_eq!(progress_in("Updating org.gnome.Platform"), Some(Progress::Step { text: "Updating org.gnome.Platform".into(), can_stop: true }));
        assert_eq!(progress_in("Updating app/org.x.Y/x86_64/stable"), Some(Progress::Step { text: "Updating org.x.Y".into(), can_stop: true }));
        let stoppable = |phase: Phase| matches!(progress_in(phase.line()), Some(Progress::Step { can_stop: true, .. }));
        assert_eq!(Phase::ALL.map(|(phase, ..)| stoppable(phase)), [true, true, false, false]);
    }

    #[test]
    fn progress_and_reasons_come_through() {
        let mut seen = Vec::new();
        run(&mut shell("echo phase:install; echo pmstatus:x:50:y; echo other"), &Stop::default(), &mut |p| seen.push(p)).unwrap();
        assert_eq!(seen, [Progress::step("Installing"), Progress::Percent(50.0)]);
        let failed = run(&mut shell("echo E: this >&2; exit 3"), &Stop::default(), &mut |_| {});
        assert_eq!(failed, Err(Failure::Failed("this".into())));
    }

    #[test]
    fn stopping_ends_a_program_or_tells_the_helper() {
        let begin = Instant::now();
        let stop = Stop::default();
        let other = stop.clone();
        let result = run(&mut shell("echo phase:download; exec sleep 20"), &stop, &mut |_| other.ask());
        assert_eq!(result, Err(Failure::Stopped));
        // One that reads is told, and may go on to a good end.
        let stop = Stop::default();
        let other = stop.clone();
        let mut reader = shell("echo phase:download; read word; [ \"$word\" = stop ]");
        assert_eq!(run_helper(&mut reader, &stop, &mut |_| other.ask()), Ok(()));
        // Asked before it began.
        let stop = Stop::default();
        stop.ask();
        assert_eq!(run(&mut shell("exec sleep 20"), &stop, &mut |_| {}), Err(Failure::Stopped));
        assert!(begin.elapsed() < Duration::from_secs(10));
    }
}
