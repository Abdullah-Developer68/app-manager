//! Carries a confirmed plan out: the application first, its data only once that worked.

use crate::{
    App, Handle, deb,
    env::Env,
    flatpak,
    leftovers::may_trash_data,
    plan::Plan,
    run::{Failure, Progress, Stop, helper, run, run_helper},
    snap,
    trash::trash,
};
use std::{
    path::{Path, PathBuf},
    process::Command,
};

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
    progress(Progress::step(format!("Removing {}", app.name)));
    // (half a removal is worse than all of it, so nothing here can be stopped)
    let stop = &Stop::default();
    let with_data = data.is_some();
    match &app.handle {
        Handle::Debian { package } => {
            run_helper(&mut debian_command(package, plan, with_data), stop, progress)?;
            let still = deb::Database::load(&env.dpkg).is_ok_and(|db| db.packages.contains_key(package));
            confirm_gone(still, app)?;
        }
        Handle::Flatpak { id, branch, system } => {
            let scope = if *system { "--system" } else { "--user" };
            let mut command = Command::new("flatpak");
            command.args(["uninstall", scope, "--app", "-y", "--noninteractive"]);
            // Its folder goes to the Trash below, not away for good as `--delete-data` would have it.
            command.args([id, branch]);
            run(&mut command, stop, progress)?;
            confirm_gone(flatpak::installed(id, branch, *system), app)?;
        }
        Handle::Snap { name } => {
            // Snap deletes the data either way. Without `--purge` it saves a snapshot first, which `snap restore` brings back.
            let mut command = Command::new("snap");
            command.arg("remove").args(with_data.then_some("--purge")).arg(name);
            run(&mut command, stop, progress)?;
            confirm_gone(snap::installed(name).unwrap_or(false), app)?;
        }
        Handle::AppImage { .. } | Handle::Manual { .. } => {
            if !plan.system_launchers.is_empty() {
                run_helper(&mut with_launchers(&["delete", "launchers"], &plan.system_launchers)?, stop, progress)?;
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
        progress(Progress::step("Moving its data to the Trash"));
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

fn with_launchers(args: &[&str], launchers: &[PathBuf]) -> Result<Command, Failure> {
    let mut command = helper(args)?;
    for launcher in launchers {
        command.arg("--launcher").arg(launcher);
    }
    Ok(command)
}

fn debian_command(package: &str, plan: &Plan, purge: bool) -> Command {
    let verb = if purge { "purge" } else { "remove" };
    let list = |set: &std::collections::BTreeSet<String>| set.iter().cloned().collect::<Vec<_>>().join(",");
    let (expect, install) = (list(&plan.packages.remove), list(&plan.packages.install));
    let mut args = vec!["delete", verb, package, "--expect", &expect];
    if !install.is_empty() {
        args.extend(["--install", &install]);
    }
    with_launchers(&args, &plan.system_launchers).unwrap_or_else(|_| {
        // Not installed from the package: ask apt directly, never a helper from a folder the user can write to.
        let mut command = Command::new("pkexec");
        command.args(["env", "DEBIAN_FRONTEND=noninteractive", "sh", "-c", "exec apt-get \"$@\" 3>&1", "apt-get"]);
        command.args(["-y", "-o", "APT::Status-Fd=3", verb, "--", package]);
        command
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{Source, leftovers::Leftover, testing::*};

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
