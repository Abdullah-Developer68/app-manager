//! Carries a confirmed plan out: the application first, its data only once that worked.

use crate::{App, Handle, deb, env::Env, flatpak, leftovers::may_trash_data, plan::Plan, snap, trash::trash};
use std::{
    io::{BufRead, BufReader, Read},
    path::{Path, PathBuf},
    process::{Command, Stdio},
};

pub const HELPER: &str = "/usr/libexec/app-terminator-helper";

#[derive(Clone, Debug, PartialEq)]
pub enum Progress {
    Step(String),
    /// 0 to 100, from apt.
    Percent(f32),
}

#[derive(Debug, PartialEq)]
pub enum Failure {
    /// The password prompt was closed or refused. Nothing changed.
    NotAllowed,
    Failed(String),
}

#[derive(Debug, Default, PartialEq)]
pub struct Done {
    /// Bytes of data moved to the Trash.
    pub trashed: u64,
    /// What could not be moved, and why.
    pub kept: Vec<String>,
}

/// `data` is what the user ticked; `None` keeps all of it, package settings included.
pub fn remove(app: &App, plan: &Plan, data: Option<&[PathBuf]>, env: &Env, progress: &mut dyn FnMut(Progress)) -> Result<Done, Failure> {
    if let Some(reason) = &app.locked {
        return Err(Failure::Failed(reason.clone()));
    }
    progress(Progress::Step(format!("Removing {}", app.name)));
    let with_data = data.is_some();
    match &app.handle {
        Handle::Debian { package } => {
            run(&mut debian_command(package, plan, with_data), progress)?;
            let still = deb::Database::load(&env.dpkg).is_ok_and(|db| db.packages.contains_key(package));
            confirm_gone(still, app)?;
        }
        Handle::Flatpak { id, branch, system } => {
            let scope = if *system { "--system" } else { "--user" };
            let mut command = Command::new("flatpak");
            command.args(["uninstall", scope, "--app", "-y", "--noninteractive"]);
            // Its folder goes to the Trash below, not away for good as `--delete-data` would have it.
            command.args([id, branch]);
            run(&mut command, progress)?;
            confirm_gone(flatpak::installed(id, branch, *system), app)?;
        }
        Handle::Snap { name } => {
            // Snap deletes the data either way. Without `--purge` it saves a snapshot first, which `snap restore` brings back.
            let mut command = Command::new("snap");
            command.arg("remove").args(with_data.then_some("--purge")).arg(name);
            run(&mut command, progress)?;
            confirm_gone(snap::installed(name).unwrap_or(false), app)?;
        }
        Handle::AppImage { .. } | Handle::Manual { .. } => {
            if !plan.system_launchers.is_empty() {
                run(&mut helper(&["launchers"], &plan.system_launchers)?, progress)?;
            }
        }
    }

    let mut done = Done::default();
    let program = matches!(app.handle, Handle::AppImage { .. } | Handle::Manual { .. });
    for (index, file) in plan.files.iter().filter(|f| exists(f)).enumerate() {
        let allowed = file.starts_with(&env.home) && file.parent().is_some_and(|p| p.starts_with(&env.home));
        let result = if allowed { trash(file) } else { Err(anyhow::anyhow!("outside the home folder")) };
        if let Err(error) = result {
            // The program itself has to go; a launcher or an icon left behind is only worth a line.
            if program && index == 0 {
                return Err(Failure::Failed(format!("{} could not be moved to the Trash: {error}", env.tilde(file))));
            }
            done.kept.push(format!("{}: {error}", env.tilde(file)));
        }
    }
    if let Some(chosen) = data {
        progress(Progress::Step("Moving its data to the Trash".into()));
        for item in plan.data.iter().filter(|l| chosen.contains(&l.path) && exists(&l.path)) {
            let result = if may_trash_data(&item.path, env) { trash(&item.path) } else { Err(anyhow::anyhow!("protected folder")) };
            match result {
                Ok(()) => done.trashed += item.size.unwrap_or(0),
                Err(error) => done.kept.push(format!("{}: {error}", env.tilde(&item.path))),
            }
        }
    }
    Ok(done)
}

fn exists(path: &Path) -> bool {
    std::fs::symlink_metadata(path).is_ok()
}

fn confirm_gone(still_there: bool, app: &App) -> Result<(), Failure> {
    if still_there { Err(Failure::Failed(format!("{} reported success, but {} is still installed.", app.source.label(), app.name))) } else { Ok(()) }
}

fn helper(args: &[&str], launchers: &[PathBuf]) -> Result<Command, Failure> {
    if !Path::new(HELPER).exists() {
        return Err(Failure::Failed("App Terminator’s helper is not installed. Install the .deb package to remove this one.".into()));
    }
    let mut command = Command::new("pkexec");
    command.arg(HELPER).args(args);
    for launcher in launchers {
        command.arg("--launcher").arg(launcher);
    }
    Ok(command)
}

fn debian_command(package: &str, plan: &Plan, purge: bool) -> Command {
    let verb = if purge { "purge" } else { "remove" };
    let list = |set: &std::collections::BTreeSet<String>| set.iter().cloned().collect::<Vec<_>>().join(",");
    let (expect, install) = (list(&plan.packages.remove), list(&plan.packages.install));
    let mut args = vec![verb, package, "--expect", &expect];
    if !install.is_empty() {
        args.extend(["--install", &install]);
    }
    helper(&args, &plan.system_launchers).unwrap_or_else(|_| {
        // Not installed from the package: ask apt directly, never a helper from a folder the user can write to.
        let mut command = Command::new("pkexec");
        command.args(["env", "DEBIAN_FRONTEND=noninteractive", "apt-get", "-y", "-o", "APT::Status-Fd=1", verb, "--", package]);
        command
    })
}

/// Runs `command`, passing apt's percentages on, and turns how it ended into an answer for the user.
fn run(command: &mut Command, progress: &mut dyn FnMut(Progress)) -> Result<(), Failure> {
    let name = command.get_program().to_string_lossy().into_owned();
    let child = command.env("LC_ALL", "C.UTF-8").stdin(Stdio::null()).stdout(Stdio::piped()).stderr(Stdio::piped()).spawn();
    let mut child = child.map_err(|e| Failure::Failed(format!("{name} could not be started: {e}")))?;
    let mut errors = child.stderr.take().expect("piped");
    // Read apart, or a full pipe would stop the program while we wait for the other one.
    let errors = std::thread::spawn(move || {
        let mut bytes = Vec::new();
        let _ = errors.read_to_end(&mut bytes);
        String::from_utf8_lossy(&bytes).into_owned()
    });
    let mut last = String::new();
    for line in BufReader::new(child.stdout.take().expect("piped")).split(b'\n').map_while(Result::ok) {
        let line = String::from_utf8_lossy(&line).into_owned();
        match apt_percent(&line) {
            Some(percent) => progress(Progress::Percent(percent)),
            None if !line.trim().is_empty() => last = line,
            None => {}
        }
    }
    let status = child.wait().map_err(|e| Failure::Failed(e.to_string()))?;
    let errors = errors.join().unwrap_or_default();
    if status.success() {
        return Ok(());
    }
    Err(explain(&name, status.code(), if errors.trim().is_empty() { &last } else { &errors }))
}

/// `pmstatus:vlc:40.0:Removing vlc (amd64)`.
fn apt_percent(line: &str) -> Option<f32> {
    line.strip_prefix("pmstatus:")?.split(':').nth(1)?.parse().ok()
}

fn explain(program: &str, code: Option<i32>, errors: &str) -> Failure {
    let lower = errors.to_lowercase();
    let refused = ["not authorized", "not allowed for user", "access denied", "authentication cancel", "request dismissed", "cancelled"];
    if (program == "pkexec" && code == Some(126)) || refused.iter().any(|r| lower.contains(r)) {
        return Failure::NotAllowed;
    }
    if lower.contains("could not get lock") || lower.contains("dpkg frontend lock") {
        return Failure::Failed("Another program is installing or removing software. Try again when it is done.".into());
    }
    // The last line with something to say; apt and flatpak both put the reason there.
    let line = errors.lines().map(str::trim).rfind(|l| !l.is_empty()).unwrap_or("It gave no reason.");
    let line = line.trim_start_matches("E: ").trim_start_matches("error: ").trim_start_matches("Error: ");
    Failure::Failed(line.to_owned())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{Source, leftovers::Leftover, testing::*};

    #[test]
    fn endings_are_explained() {
        assert_eq!(explain("pkexec", Some(126), "Request dismissed"), Failure::NotAllowed);
        assert_eq!(explain("flatpak", Some(1), "error: Flatpak system operation Uninstall not allowed for user"), Failure::NotAllowed);
        assert_eq!(
            explain("pkexec", Some(100), "W: x\nE: Sub-process returned an error code (1)\n"),
            Failure::Failed("Sub-process returned an error code (1)".into())
        );
        assert!(
            matches!(explain("pkexec", Some(100), "E: Could not get lock /var/lib/dpkg/lock-frontend"), Failure::Failed(m) if m.starts_with("Another program"))
        );
        assert_eq!(apt_percent("pmstatus:vlc:40.0:Removing vlc"), Some(40.0));
        assert_eq!(apt_percent("Removing vlc ..."), None);
    }

    #[test]
    fn nothing_outside_the_plan_or_the_safe_folders_is_touched() {
        let home = TempHome::new("guard");
        let documents = home.file("Documents/thesis.txt", b"x");
        let handle = Handle::Manual { files: Vec::new() };
        let app = blank("Trap", Source::Manual, handle);
        let item = Leftover { path: documents.clone(), size: Some(1), sure: true, note: None };
        let plan = Plan { files: vec!["/etc/hostname".into()], data: vec![item], ..Default::default() };
        // A plan that names a system file as the program fails before any data is looked at.
        let result = remove(&app, &plan, Some(std::slice::from_ref(&documents)), &home.env, &mut |_| {});
        assert!(matches!(result, Err(Failure::Failed(_))), "{result:?}");
        let plan = Plan { files: Vec::new(), ..plan };
        let done = remove(&app, &plan, Some(std::slice::from_ref(&documents)), &home.env, &mut |_| {}).unwrap();
        assert_eq!((done.trashed, done.kept.len()), (0, 1));
        assert!(documents.exists() && Path::new("/etc/hostname").exists());
    }

    #[test]
    fn locked_apps_are_left_alone() {
        let home = TempHome::new("locked");
        let file = home.file("Applications/a.appimage", b"x");
        let app = App { locked: Some("no".into()), ..blank("A", Source::AppImage, Handle::AppImage { file: file.clone() }) };
        let plan = Plan { files: vec![file.clone()], ..Default::default() };
        assert_eq!(remove(&app, &plan, None, &home.env, &mut |_| {}), Err(Failure::Failed("no".into())));
        assert!(file.exists());
    }
}
