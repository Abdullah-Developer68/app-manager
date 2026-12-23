//! What removing an application would do, worked out before anything is touched so it can be shown and confirmed.

use crate::{
    App, Handle, deb,
    desktop::{self, Launcher},
    env::Env,
    leftovers::{self, Leftover},
    running,
};
use anyhow::{Result, bail};
use std::{
    collections::BTreeSet,
    path::{Path, PathBuf},
};

#[derive(Clone, Debug, Default)]
pub struct Plan {
    /// Other packages that have to go with it.
    pub also: Vec<String>,
    /// Everything apt would do. The root helper refuses to do anything else.
    pub packages: deb::Simulation,
    /// Program files, launchers, links and icons in the home folder that go to the Trash with the application.
    pub files: Vec<PathBuf>,
    /// Launchers in system folders that no package owns.
    pub system_launchers: Vec<PathBuf>,
    pub data: Vec<Leftover>,
    /// Deleting the data too also deletes, for good, what its packages keep outside the home folder.
    pub purges_more: bool,
    pub running: bool,
}

pub fn make(app: &App, all: &[App], env: &Env) -> Result<Plan> {
    if let Some(reason) = &app.locked {
        bail!("{reason}");
    }
    let mut plan = Plan { running: running::is_running(app), ..Default::default() };
    if let Handle::Debian { package } = &app.handle {
        plan.packages = deb::simulate(package, false)?;
        let db = deb::Database::load(&env.dpkg)?;
        if let Some(reason) = db.refusal(package, &plan.packages.remove) {
            bail!("{reason}");
        }
        plan.purges_more = plan.packages.remove.iter().any(|p| db.purge_takes_more(&env.dpkg, p));
        plan.also = plan.packages.remove.iter().filter(|p| *p != package).cloned().collect();
    }
    match &app.handle {
        Handle::AppImage { file } => plan.files.push(file.clone()),
        Handle::Manual { files } => plan.files.extend(files.iter().cloned()),
        _ => {}
    }
    (plan.system_launchers, plan.files) = with_launchers(app, all, env, plan.files);

    plan.data = leftovers::find(app, all, env);
    plan.data.retain(|l| leftovers::may_trash_data(&l.path, env) && !plan.files.contains(&l.path));
    Ok(plan)
}

/// Adds what points at the application: its launchers, their icons, and links to its program.
fn with_launchers(app: &App, all: &[App], env: &Env, mut files: Vec<PathBuf>) -> (Vec<PathBuf>, Vec<PathBuf>) {
    let (mine, elsewhere): (Vec<_>, Vec<_>) = app.launchers.iter().cloned().partition(|l| l.starts_with(&env.home));
    // Launchers a package owns go with the package; Flatpak and Snap clean up their own.
    let managed = |l: &Path| l.starts_with("/var/lib/") || l.starts_with(env.data.join("flatpak"));
    let mine: Vec<PathBuf> = mine.into_iter().filter(|l| !managed(l)).collect();
    let elsewhere: Vec<PathBuf> = elsewhere.into_iter().filter(|l| !managed(l)).collect();
    let owned = deb::owners(&elsewhere);
    let system = elsewhere.into_iter().filter(|l| !owned.contains_key(l)).collect();

    let read = |path: &PathBuf| desktop::parse(path, &std::fs::read_to_string(path).ok()?, "");
    let launchers: Vec<Launcher> = mine.iter().filter_map(read).collect();
    let kept: Vec<Launcher> = all.iter().filter(|a| a.key != app.key).flat_map(|a| &a.launchers).filter_map(read).collect();
    for icon in launchers.iter().map(|l| l.icon.as_str()).filter(|i| !i.is_empty() && !kept.iter().any(|k| k.icon == **i)) {
        files.extend(own_icons(icon, env));
    }
    let programs: Vec<PathBuf> = files.iter().filter_map(|f| f.canonicalize().ok()).collect();
    for entry in std::fs::read_dir(env.home.join(".local/bin")).into_iter().flatten().flatten() {
        let link = entry.path();
        if entry.file_type().is_ok_and(|t| t.is_symlink())
            && let Ok(target) = link.canonicalize()
            && programs.iter().any(|p| target.starts_with(p))
            // (a link that is itself the program says nothing about its target)
            && !files.contains(&link)
            && !app_is_link(app)
        {
            files.push(link);
        }
    }
    files.extend(mine);
    let mut seen = BTreeSet::new();
    files.retain(|f| seen.insert(f.clone()));
    // A file inside a folder that goes anyway needs no line of its own.
    let all_files = files.clone();
    files.retain(|f| !all_files.iter().any(|o| o != f && f.starts_with(o)));
    (system, files)
}

fn app_is_link(app: &App) -> bool {
    matches!(&app.handle, Handle::Manual { files } if files.first().is_some_and(|f| f.is_symlink()))
}

/// The icon files of a launcher in the home folder that lie there too.
fn own_icons(icon: &str, env: &Env) -> Vec<PathBuf> {
    if icon.starts_with('/') {
        let path = PathBuf::from(icon);
        let hidden = path.strip_prefix(&env.home).is_ok_and(|rest| rest.components().any(|c| c.as_os_str().as_encoded_bytes().starts_with(b".")));
        // (an icon in Pictures or in a project folder is the user's)
        return if hidden && path.is_file() { vec![path] } else { Vec::new() };
    }
    if icon.contains('/') || leftovers::normal(icon).len() < 2 {
        return Vec::new();
    }
    let mut found = Vec::new();
    for size in std::fs::read_dir(env.data.join("icons/hicolor")).into_iter().flatten().flatten() {
        found.extend(["png", "svg", "xpm"].map(|e| size.path().join("apps").join(format!("{icon}.{e}"))));
    }
    found.extend(["png", "svg", "xpm"].map(|e| env.data.join("icons").join(format!("{icon}.{e}"))));
    found.retain(|p| p.is_file());
    found
}
