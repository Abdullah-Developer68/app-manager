//! The one part of App Terminator that runs as root, started by `pkexec` after the user gives their password.
//!
//!     app-terminator-helper remove|purge PACKAGE --expect A,B,C [--install D,E] [--launcher PATH]...
//!     app-terminator-helper launchers --launcher PATH...
//!
//! It trusts nothing it is told. The package has to be one the desktop can do without, and apt has to be about to remove exactly the
//! packages (and install exactly the replacements) the user saw and agreed to; otherwise it stops before changing anything.

use app_terminator_core::{deb, env::Env};
use std::{
    ffi::OsStr,
    os::unix::process::CommandExt,
    path::{Path, PathBuf},
    process::{Command, ExitCode},
};

const PATH: &str = "/usr/sbin:/usr/bin:/sbin:/bin";

#[derive(Debug, PartialEq)]
struct Request {
    /// The verb for apt and the package, unless only launchers go.
    package: Option<(&'static str, String)>,
    expect: deb::Simulation,
    launchers: Vec<PathBuf>,
}

fn parse(args: &[String]) -> Result<Request, String> {
    let mut words = args.iter();
    let mut request = Request { package: None, expect: deb::Simulation::default(), launchers: Vec::new() };
    match words.next().map(String::as_str) {
        Some("launchers") => {}
        Some(verb @ ("remove" | "purge")) => {
            let name = words.next().filter(|n| deb::valid_name(n)).ok_or("that is not a package name")?;
            request.package = Some((if verb == "purge" { "purge" } else { "remove" }, name.clone()));
        }
        _ => return Err("usage: app-terminator-helper remove|purge PACKAGE --expect LIST [--launcher PATH]".into()),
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

fn run(args: &[String]) -> Result<(), String> {
    let request = parse(args)?;
    if let Some((verb, package)) = &request.package {
        let going = deb::simulate(package, *verb == "purge").map_err(|e| e.to_string())?;
        if going != request.expect {
            return Err("What would be removed has changed since you were asked. Open the dialog again to see the new list.".into());
        }
        let db = deb::Database::load(&Env::at(Path::new("/root")).dpkg).map_err(|e| e.to_string())?;
        if let Some(reason) = db.refusal(package, &going.remove) {
            return Err(reason);
        }
        let status = Command::new("apt-get")
            .args(["-y", "-o", "APT::Status-Fd=1", "-o", "DPkg::Lock::Timeout=30", "-o", "Dpkg::Use-Pty=0", verb, "--", package])
            .env("DEBIAN_FRONTEND", "noninteractive")
            .env("NEEDRESTART_SUSPEND", "1")
            // apt runs the packages' own scripts: they get root's identity in full, not half of the user's.
            .uid(0)
            .gid(0)
            .status()
            .map_err(|e| format!("apt-get could not be started: {e}"))?;
        if !status.success() {
            return Err("apt could not finish the removal.".into());
        }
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
            eprintln!("{message}");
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

    #[test]
    fn good_requests_are_understood() {
        let r = parsed("purge vlc --expect vlc,vlc-plugin --install mpv --launcher /usr/share/applications/vlc-extra.desktop").unwrap();
        assert_eq!(r.package, Some(("purge", "vlc".into())));
        assert_eq!((r.expect.remove.len(), r.expect.install.len(), r.launchers.len()), (2, 1, 1));
        assert!(parsed("launchers --launcher /usr/share/applications/x.desktop").is_ok());
    }

    #[test]
    fn everything_else_is_refused() {
        for bad in [
            "",
            "install vlc --expect vlc",
            "remove",
            "remove -oDir=/x --expect a",
            "remove vlc",
            "remove vlc --expect mpv",
            "remove vlc --expect",
            "remove vlc --expect vlc --root /",
            "launchers",
            "launchers --launcher /etc/passwd",
            "launchers --launcher /usr/share/applications/../../../etc/x.desktop",
            "launchers --launcher /usr/share/applications/sub/x.desktop",
            "launchers --launcher usr/share/applications/x.desktop",
        ] {
            assert!(parsed(bad).is_err(), "{bad}");
        }
    }
}
