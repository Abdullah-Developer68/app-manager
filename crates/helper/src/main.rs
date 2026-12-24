//! The one part of App Manager that runs as root, started by `pkexec` after the user gives their password.
//!
//!     app-manager-helper delete remove|purge PACKAGE --expect A,B,C [--install D,E] [--launcher PATH]...
//!     app-manager-helper delete launchers --launcher PATH...
//!     app-manager-helper update [packages] [snaps] [deb:NAME]... [snap:NAME]...
//!     app-manager-helper refresh
//!
//! The first word decides which question polkit asks (see `packaging/app-manager.policy`); `refresh` only fetches package lists and
//! needs no password.
//!
//! It trusts nothing it is told. A package to delete has to be one the desktop can do without, and apt has to be about to remove exactly
//! the packages (and install exactly the replacements) the user saw and agreed to; otherwise it stops before changing anything. An update
//! never removes a package, and only touches what is installed already and what that newly needs.

use app_manager_core::{
    deb,
    env::Env,
    run::{Phase, STOP},
};
use std::{
    collections::BTreeSet,
    ffi::OsStr,
    io::{BufRead, BufReader, Read, Write},
    os::unix::process::CommandExt,
    path::{Path, PathBuf},
    process::{Child, Command, ExitCode, Stdio},
    sync::{Arc, Mutex, PoisonError},
};

const PATH: &str = "/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin";

#[derive(Debug, PartialEq)]
enum Request {
    Delete(Deletion),
    Update(Update),
    Refresh,
}

#[derive(Debug, PartialEq)]
struct Deletion {
    /// The verb for apt and the package, unless only launchers go.
    package: Option<(&'static str, String)>,
    expect: deb::Simulation,
    launchers: Vec<PathBuf>,
}

#[derive(Debug, Default, PartialEq)]
struct Update {
    /// Everything apt has something new for.
    packages: bool,
    debs: Vec<String>,
    /// Everything snapd has something new for.
    snaps: bool,
    names: Vec<String>,
}

const USAGE: &str = "usage: app-manager-helper delete remove|purge PACKAGE --expect LIST [--launcher PATH] | update WHAT... | refresh";

fn parse(args: &[String]) -> Result<Request, String> {
    match args.split_first().map(|(verb, rest)| (verb.as_str(), rest)) {
        Some(("delete", rest)) => deletion(rest).map(Request::Delete),
        Some(("update", rest)) => update(rest).map(Request::Update),
        Some(("refresh", [])) => Ok(Request::Refresh),
        _ => Err(USAGE.into()),
    }
}

fn deletion(args: &[String]) -> Result<Deletion, String> {
    let mut words = args.iter();
    let mut request = Deletion { package: None, expect: deb::Simulation::default(), launchers: Vec::new() };
    match words.next().map(String::as_str) {
        Some("launchers") => {}
        Some(verb @ ("remove" | "purge")) => {
            let name = words.next().filter(|n| deb::valid_name(n)).ok_or("that is not a package name")?;
            request.package = Some((if verb == "purge" { "purge" } else { "remove" }, name.clone()));
        }
        _ => return Err(USAGE.into()),
    }
    while let Some(flag) = words.next() {
        let value = words.next().ok_or("an option has no value")?;
        match flag.as_str() {
            "--expect" => request.expect.remove.extend(value.split(',').map(str::to_owned)),
            "--install" => request.expect.install.extend(value.split(',').map(str::to_owned)),
            "--launcher" => request.launchers.push(launcher(value)?),
            _ => return Err(format!("unknown option {flag}")),
        }
    }
    match &request.package {
        Some((_, name)) if !request.expect.remove.contains(name) => Err("the expected packages do not include the one to remove".into()),
        None if request.launchers.is_empty() => Err("nothing to do".into()),
        _ => Ok(request),
    }
}

/// Only `.desktop` files straight in the two system folders for them.
fn launcher(path: &str) -> Result<PathBuf, String> {
    let path = PathBuf::from(path);
    let place = path.parent().is_some_and(|p| p == Path::new("/usr/share/applications") || p == Path::new("/usr/local/share/applications"));
    if place && path.extension() == Some(OsStr::new("desktop")) { Ok(path) } else { Err(format!("{} is not a system launcher", path.display())) }
}

fn update(words: &[String]) -> Result<Update, String> {
    let mut request = Update::default();
    for word in words {
        match word.split_once(':') {
            None if word == "packages" => request.packages = true,
            None if word == "snaps" => request.snaps = true,
            Some(("deb", name)) if deb::valid_name(name) => request.debs.push(name.into()),
            Some(("snap", name)) if snap_name(name) => request.names.push(name.into()),
            _ => return Err(format!("“{word}” is nothing that can be updated")),
        }
    }
    if request == Update::default() { Err("nothing to do".into()) } else { Ok(request) }
}

/// `firefox`, or `firefox_second` for a snap installed twice.
fn snap_name(name: &str) -> bool {
    let plain = |b: u8| b.is_ascii_lowercase() || b.is_ascii_digit();
    name.bytes().next().is_some_and(plain) && name.bytes().all(|b| plain(b) || b == b'-' || b == b'_')
}

fn delete(request: &Deletion) -> Result<(), String> {
    if let Some((verb, package)) = &request.package {
        let going = deb::simulate(package, *verb == "purge").map_err(|e| e.to_string())?;
        if going != request.expect {
            return Err("What would be removed has changed since you were asked. Open the dialog again to see the new list.".into());
        }
        let db = deb::Database::load(&Env::at(Path::new("/root")).dpkg).map_err(|e| e.to_string())?;
        if let Some(reason) = db.refusal(package, &going.remove) {
            return Err(reason);
        }
        follow(apt().args([verb, "--", package]), None).map_err(|reason| reason.unwrap_or_else(|| "apt could not finish the removal.".into()))?;
    }
    let owned = deb::owners(&request.launchers);
    for path in request.launchers.iter().filter(|p| !owned.contains_key(*p)) {
        match std::fs::remove_file(path) {
            Err(e) if e.kind() != std::io::ErrorKind::NotFound => return Err(format!("{}: {e}", path.display())),
            _ => {}
        }
    }
    Ok(())
}

fn install_updates(request: &Update) -> Result<(), String> {
    let stopper = Stopper::listening();
    let mut problems = Vec::new();
    if request.packages || !request.debs.is_empty() {
        problems.extend(update_packages(request, &stopper).err());
    }
    if (request.snaps || !request.names.is_empty()) && !stopper.asked() {
        say(Phase::Snaps);
        let ended = follow(Command::new("snap").arg("refresh").args(&request.names), None);
        problems.extend(ended.err().map(|reason| reason.unwrap_or_else(|| "Snap could not finish the update.".into())));
    }
    if stopper.asked() {
        problems.push("Stopped.".into());
    }
    if problems.is_empty() { Ok(()) } else { Err(problems.join(" ")) }
}

fn update_packages(request: &Update, stopper: &Stopper) -> Result<(), String> {
    // Picks up an earlier installation that was cut short, such as by a power failure. Otherwise it does nothing.
    let _ = follow(Command::new("dpkg").args(["--configure", "-a", "--force-confdef", "--force-confold"]).env("DEBIAN_FRONTEND", "noninteractive"), None);
    // Naming a package to apt says that the user wants it for its own sake. What came along with something else stays marked as such.
    // (asked about none, apt-mark lists them all)
    let named = (!request.debs.is_empty()).then(|| Command::new("apt-mark").args(["showauto", "--"]).args(&request.debs).stderr(Stdio::null()).output());
    let along = named.and_then(Result::ok).map(|o| String::from_utf8_lossy(&o.stdout).into_owned()).unwrap_or_default();
    let kept = downloads();
    let command = |download: bool| {
        let mut command = apt();
        // Settings files the user has changed stay as they are.
        command.args(["-o", "Dpkg::Options::=--force-confdef", "-o", "Dpkg::Options::=--force-confold", "--no-remove"]);
        command.args(download.then_some("--download-only"));
        if request.packages {
            command.args(["--with-new-pkgs", "upgrade"]);
        } else {
            command.args(["--only-upgrade", "install", "--"]).args(&request.debs);
        }
        command
    };
    let refresh = || {
        say(Phase::Refresh);
        let _ = follow(&mut new_lists(), Some(stopper));
    };
    let give_up = |reason: Option<String>| reason.unwrap_or_else(|| "apt could not finish the update.".into());
    if request.packages {
        refresh();
    }
    // Fetching comes apart from installing, because only the first can be broken off.
    say(Phase::Download);
    if follow(&mut command(true), Some(stopper)).is_err() && !stopper.asked() {
        // With old package lists, apt asks for files that are gone.
        refresh();
        say(Phase::Download);
        follow(&mut command(true), Some(stopper)).map_err(give_up)?;
    }
    if stopper.asked() {
        return Ok(());
    }
    say(Phase::Install);
    let installed = follow(&mut command(false), None);
    if !along.is_empty() {
        let _ = follow(Command::new("apt-mark").args(["auto", "--"]).args(along.lines()), None);
    }
    installed.map_err(give_up)?;
    for file in downloads().difference(&kept) {
        let _ = std::fs::remove_file(file);
    }
    Ok(())
}

/// The packages apt has fetched and still has.
fn downloads() -> BTreeSet<PathBuf> {
    let files = std::fs::read_dir("/var/cache/apt/archives").into_iter().flatten().flatten().map(|entry| entry.path());
    files.filter(|path| path.extension() == Some(OsStr::new("deb"))).collect()
}

fn apt() -> Command {
    // apt closes the channel it reports on before it starts dpkg. Were that the standard output itself, the packages' scripts would have
    // none, and theirs would go nowhere or into whatever file dpkg opens next.
    let mut command = Command::new("/bin/sh");
    command
        .args(["-c", "exec apt-get \"$@\" 3>&1", "apt-get", "-y", "-o", "APT::Status-Fd=3", "-o", "DPkg::Lock::Timeout=60", "-o", "Dpkg::Use-Pty=0"])
        .env("DEBIAN_FRONTEND", "noninteractive")
        .env("NEEDRESTART_SUSPEND", "1");
    command
}

/// By itself, apt calls it a success when it could not reach its sources and kept the old lists.
fn new_lists() -> Command {
    let mut command = apt();
    command.args(["update", "--error-on=any"]);
    command
}

fn say(phase: Phase) {
    let mut out = std::io::stdout();
    let _ = writeln!(out, "{}", phase.line()).and_then(|_| out.flush());
}

/// Ends the program that is running when the window says so, if it is one that may be ended.
#[derive(Clone, Default)]
struct Stopper(Arc<Mutex<(bool, Option<Child>)>>);

impl Stopper {
    fn listening() -> Self {
        let stopper = Self::default();
        let other = stopper.clone();
        std::thread::spawn(move || {
            let mut line = String::new();
            // (when the window is gone there is nothing to read any more, and the update goes on)
            while std::io::stdin().read_line(&mut line).is_ok_and(|read| read > 0) {
                if line == STOP {
                    let mut state = other.state();
                    state.0 = true;
                    if let Some(child) = &mut state.1 {
                        let _ = child.kill();
                    }
                }
                line.clear();
            }
        });
        stopper
    }

    fn state(&self) -> std::sync::MutexGuard<'_, (bool, Option<Child>)> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }

    fn asked(&self) -> bool {
        self.state().0
    }
}

/// Runs a package manager to its end and hands on what it says. The error is its own last word, if it had one.
///
/// It never writes to the window directly: were that closed, the next line would end apt in the middle of an installation.
fn follow(command: &mut Command, stopper: Option<&Stopper>) -> Result<(), Option<String>> {
    // apt runs the packages' own scripts: they get root's identity in full, not half of the user's.
    command.uid(0).gid(0).stdin(Stdio::null()).stdout(Stdio::piped()).stderr(Stdio::piped()).process_group(0);
    let mut child = command.spawn().map_err(|e| Some(format!("{} could not be started: {e}", command.get_program().display())))?;
    let (output, errors) = (child.stdout.take().expect("piped"), child.stderr.take().expect("piped"));
    let holder = stopper.cloned().unwrap_or_default();
    {
        let mut state = holder.state();
        if state.0 {
            let _ = child.kill();
        }
        state.1 = Some(child);
    }
    let errors = std::thread::spawn(move || pass_on(errors, std::io::stderr()));
    pass_on(output, std::io::stdout());
    let reason = errors.join().unwrap_or_default();
    let child = holder.state().1.take();
    let status = child.expect("only taken here").wait().map_err(|e| Some(e.to_string()))?;
    if status.success() { Ok(()) } else { Err(reason) }
}

/// Copies line by line, whether or not anybody is there to read it. Returns the last error among the lines.
fn pass_on(from: impl Read, mut to: impl Write) -> Option<String> {
    let mut reason = None;
    for line in BufReader::new(from).split(b'\n').map_while(Result::ok) {
        let _ = to.write_all(&line).and_then(|_| to.write_all(b"\n")).and_then(|_| to.flush());
        let line = String::from_utf8_lossy(&line);
        let error = line.strip_prefix("E: ").or_else(|| line.strip_prefix("error: "));
        reason = error.map(|e| e.trim().to_owned()).filter(|e| !e.is_empty()).or(reason);
    }
    reason
}

fn run(args: &[String]) -> Result<(), String> {
    match parse(args)? {
        Request::Delete(request) => delete(&request),
        Request::Update(request) => install_updates(&request),
        Request::Refresh => follow(&mut new_lists(), None).map_err(|reason| reason.unwrap_or_else(|| "apt could not get new package lists.".into())),
    }
}

fn main() -> ExitCode {
    // SAFETY: single-threaded, before anything else runs. Whatever the caller's variables were, apt must not see them.
    unsafe {
        let names: Vec<_> = std::env::vars_os().map(|(name, _)| name).collect();
        for name in names {
            std::env::remove_var(name);
        }
        std::env::set_var("PATH", PATH);
        std::env::set_var("LC_ALL", "C.UTF-8");
        std::env::set_var("HOME", "/root");
    }
    let args: Vec<String> = std::env::args().skip(1).collect();
    match run(&args) {
        Ok(()) => ExitCode::SUCCESS,
        Err(message) => {
            let _ = writeln!(std::io::stderr(), "{message}");
            ExitCode::FAILURE
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn parsed(line: &str) -> Result<Request, String> {
        parse(&line.split_whitespace().map(str::to_owned).collect::<Vec<_>>())
    }

    fn deletion(line: &str) -> Deletion {
        match parsed(line) {
            Ok(Request::Delete(request)) => request,
            other => panic!("{other:?}"),
        }
    }

    #[test]
    fn good_requests_are_understood() {
        let r = deletion("delete purge vlc --expect vlc,vlc-plugin --install mpv --launcher /usr/share/applications/vlc-extra.desktop");
        assert_eq!(r.package, Some(("purge", "vlc".into())));
        assert_eq!((r.expect.remove.len(), r.expect.install.len(), r.launchers.len()), (2, 1, 1));
        assert!(parsed("delete launchers --launcher /usr/share/applications/x.desktop").is_ok());
        let all = Update { packages: true, snaps: true, ..Default::default() };
        assert_eq!(parsed("update packages snaps"), Ok(Request::Update(all)));
        let two = Update { debs: vec!["libreoffice-writer".into()], names: vec!["mongo_2".into()], ..Default::default() };
        assert_eq!(parsed("update deb:libreoffice-writer snap:mongo_2"), Ok(Request::Update(two)));
        assert_eq!(parsed("refresh"), Ok(Request::Refresh));
    }

    #[test]
    fn everything_else_is_refused() {
        for bad in [
            "",
            "delete install vlc --expect vlc",
            "delete remove",
            "delete remove -oDir=/x --expect a",
            "delete remove vlc",
            "delete remove vlc --expect mpv",
            "delete remove vlc --expect",
            "delete remove vlc --expect vlc --root /",
            "delete launchers",
            "delete launchers --launcher /etc/passwd",
            "delete launchers --launcher /usr/share/applications/../../../etc/x.desktop",
            "delete launchers --launcher /usr/share/applications/sub/x.desktop",
            "delete launchers --launcher usr/share/applications/x.desktop",
            "remove vlc --expect vlc",
            "refresh now",
            "update",
            "update everything",
            "update deb:",
            "update deb:-oDir=/x",
            "update deb:../x.deb",
            "update deb:/tmp/x.deb",
            "update deb:vlc=1.0",
            "update snap:--devmode",
            "update snap:./x.snap",
            "update packages --allow-unauthenticated",
        ] {
            assert!(parsed(bad).is_err(), "{bad}");
        }
    }

    #[test]
    fn output_is_read_to_the_end_when_nobody_listens() {
        struct Gone;
        impl Write for Gone {
            fn write(&mut self, _: &[u8]) -> std::io::Result<usize> {
                Err(std::io::ErrorKind::BrokenPipe.into())
            }
            fn flush(&mut self) -> std::io::Result<()> {
                Ok(())
            }
        }
        let text: &[u8] = b"E: first\nW: other\nE: the reason\nlast line";
        assert_eq!(pass_on(text, Gone).as_deref(), Some("the reason"));
        let mut out = Vec::new();
        assert_eq!(pass_on(&b"one\ntwo"[..], &mut out), None);
        assert_eq!(out, b"one\ntwo\n");
    }
}
