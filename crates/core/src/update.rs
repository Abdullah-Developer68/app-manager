//! Looks for newer versions and installs them: of one application, or of everything on the computer.
//!
//! Looking needs no password and changes nothing. What was found is kept in the cache folder until the package managers' own files change
//! or a few hours have passed, because asking takes seconds.

use crate::{
    App, Handle, Source, deb,
    env::Env,
    flatpak,
    run::{Failure, Progress, Stop, helper, offline, run, run_helper},
    snap,
};
use serde::{Deserialize, Serialize};
use std::{
    collections::{BTreeMap, HashMap, HashSet},
    io::Read,
    path::{Path, PathBuf},
    process::{Command, Stdio},
    time::{Duration, SystemTime, UNIX_EPOCH},
};

/// Those that can say what is new. Nobody keeps count of AppImages and of what was installed by hand.
pub const SOURCES: [Source; 3] = [Source::Debian, Source::Flatpak, Source::Snap];

/// How long an answer counts, in seconds.
const FRESH: u64 = 3 * 3600;

/// Something that can be updated: an application, or a part of the system.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Offer {
    /// The key of the application. That of anything else belongs to none.
    pub key: String,
    pub name: String,
    pub source: Source,
    /// Empty when it is not known, or not installed yet.
    pub old: String,
    pub new: String,
    /// Bytes to fetch. Flatpak often needs fewer than it says.
    pub download: Option<u64>,
}

/// The answer of one source.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct Checked {
    /// In seconds since 1970.
    pub at: u64,
    /// Changes when something was installed, or when there are new package lists.
    stamp: u64,
    pub offers: Vec<Offer>,
    /// Keys of what has a newer version that apt does not install yet.
    pub held: Vec<String>,
    /// Keys of what no package source has.
    pub orphans: Vec<String>,
    /// Why there is no (full) answer.
    pub problem: Option<String>,
}

pub type Found = BTreeMap<Source, Checked>;

/// How it stands with one application.
#[derive(Clone, Debug, PartialEq)]
pub enum Standing {
    /// Nobody was asked yet.
    Unknown,
    /// See [`App::update`].
    Newer,
    Held,
    /// No package source has it.
    NoSource,
    /// No package manager knows it.
    ByItself,
    Latest {
        at: u64,
    },
    Failed(String),
}

fn now() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_secs())
}

fn stamp(source: Source, env: &Env) -> u64 {
    let files: [PathBuf; 2] = match source {
        Source::Debian => [env.dpkg.join("status"), env.dpkg.with_file_name("apt").join("lists")],
        Source::Flatpak => ["/var/lib/flatpak/.changed".into(), env.data.join("flatpak/.changed")],
        _ => ["/var/lib/snapd/snaps".into(), "/var/lib/snapd/sequence".into()],
    };
    let changed = |file: &PathBuf| Some(std::fs::metadata(file).ok()?.modified().ok()?.duration_since(UNIX_EPOCH).ok()?.as_nanos() as u64);
    files.iter().filter_map(changed).fold(0, |sum, time| sum.rotate_left(7) ^ time)
}

fn file(env: &Env) -> PathBuf {
    env.cache.join("app-manager/updates.json")
}

/// What was found last time, without what has been overtaken since.
pub fn load(env: &Env) -> Found {
    let found: Found = std::fs::read(file(env)).ok().and_then(|bytes| serde_json::from_slice(&bytes).ok()).unwrap_or_default();
    found.into_iter().filter(|(source, checked)| checked.stamp == stamp(*source, env)).collect()
}

pub fn save(found: &Found, env: &Env) {
    let file = file(env);
    let written = file.parent().map(std::fs::create_dir_all).transpose().and_then(|_| std::fs::write(&file, serde_json::to_vec(found)?));
    if let Err(error) = written {
        eprintln!("The list of updates could not be saved to {}: {error}", file.display());
    }
}

/// The sources that have to be asked again.
pub fn overdue(found: &Found) -> Vec<Source> {
    let fresh = |source: &Source| found.get(source).is_some_and(|c| c.problem.is_none() && now().saturating_sub(c.at) < FRESH);
    SOURCES.into_iter().filter(|s| !fresh(s)).collect()
}

/// Gets new package lists for apt. This needs no password: it installs nothing.
pub fn refresh() -> Result<(), Failure> {
    run_helper(&mut helper(&["refresh"])?, &Stop::default(), &mut |_| {})
}

/// Asks one source what is new. Takes seconds.
pub fn check(source: Source, env: &Env) -> Checked {
    // (before asking: what changes meanwhile makes the answer old)
    let stamp = stamp(source, env);
    let checked = match source {
        Source::Debian => check_debian(),
        Source::Flatpak => check_flatpak(),
        Source::Snap => check_snap(),
        _ => Ok(Checked::default()),
    };
    let checked = checked.unwrap_or_else(|problem| Checked { problem: Some(problem), ..Default::default() });
    Checked { at: now(), stamp, ..checked }
}

/// Without a connection, Flatpak tries for minutes.
const PATIENCE: Duration = Duration::from_secs(60);

const OFFLINE: &str = "There is no answer from the internet.";

/// The output of a program, or its last word on what went wrong. A program that is not installed has nothing to say.
fn ask(program: &str, args: &[&str], patience: Duration) -> Result<String, String> {
    let mut command = Command::new(program);
    command.env("LC_ALL", "C.UTF-8").args(args).stdin(Stdio::null()).stdout(Stdio::piped()).stderr(Stdio::piped());
    let mut child = match command.spawn() {
        Ok(child) => child,
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Ok(String::new()),
        Err(e) => return Err(format!("{program} could not be started: {e}")),
    };
    let (mut output, mut errors) = (child.stdout.take().expect("piped"), child.stderr.take().expect("piped"));
    let (send, ended) = std::sync::mpsc::channel();
    std::thread::scope(|s| {
        let errors = s.spawn(move || {
            let mut bytes = Vec::new();
            let _ = errors.read_to_end(&mut bytes);
            String::from_utf8_lossy(&bytes).into_owned()
        });
        let output = s.spawn(move || {
            let mut bytes = Vec::new();
            let _ = output.read_to_end(&mut bytes);
            let _ = send.send(());
            String::from_utf8_lossy(&bytes).into_owned()
        });
        let too_long = ended.recv_timeout(patience).is_err();
        if too_long {
            let _ = child.kill();
        }
        let status = child.wait().map_err(|e| e.to_string())?;
        let (output, errors) = (output.join().unwrap_or_default(), errors.join().unwrap_or_default());
        if status.success() {
            return Ok(output);
        }
        if too_long || offline(&errors.to_lowercase()) {
            return Err(OFFLINE.into());
        }
        let line = errors.lines().map(str::trim).rfind(|l| !l.is_empty()).unwrap_or("it gave no reason");
        Err(line.trim_start_matches("E: ").trim_start_matches("error: ").to_owned())
    })
}

fn check_debian() -> Result<Checked, String> {
    let (upgrade, list) = std::thread::scope(|s| {
        let list = s.spawn(|| ask("apt", &["list", "--installed"], PATIENCE));
        // One question for the versions, for what is held back, and for the sizes.
        let upgrade = ask("apt-get", &["-y", "-V", "--print-uris", "-o", "Debug::NoLocking=1", "--with-new-pkgs", "upgrade"], PATIENCE);
        (upgrade, list.join().unwrap_or_else(|_| Ok(String::new())))
    });
    let mut checked = parse_upgrade(&upgrade?);
    checked.orphans = list.map(|text| parse_orphans(&text)).unwrap_or_default();
    Ok(checked)
}

/// Reads what `apt-get -V --print-uris upgrade` says:
///
/// ```text
/// The following packages will be upgraded:
///    vlc (3.0.20-3 => 3.0.21-1)
/// 'http://…/vlc_3.0.21-1_amd64.deb' vlc_3.0.21-1_amd64.deb 36634 MD5Sum:…
/// ```
fn parse_upgrade(text: &str) -> Checked {
    #[derive(PartialEq)]
    enum List {
        Comes,
        Held,
        Other,
    }
    let mut list = List::Other;
    let (mut comes, mut held) = (Vec::new(), Vec::new());
    // By name: the architecture and the size of each file.
    let mut files: HashMap<String, Vec<(String, u64)>> = HashMap::new();
    for line in text.lines() {
        if line.starts_with("The following") {
            list = if line.contains("will be upgraded") || line.contains("NEW packages") {
                List::Comes
            } else if line.contains("kept back") || line.contains("deferred due to phasing") {
                List::Held
            } else {
                List::Other
            };
        } else if line.starts_with('\'') {
            let mut words = line.split_whitespace().skip(1);
            let (Some(file), Some(size)) = (words.next(), words.next().and_then(|w| w.parse().ok())) else { continue };
            let mut parts = file.trim_end_matches(".deb").split('_');
            if let (Some(name), Some(architecture)) = (parts.next(), parts.next_back()) {
                files.entry(name.into()).or_default().push((architecture.into(), size));
            }
        } else if let Some((name, versions)) = line.strip_prefix("  ").and_then(|l| l.trim().split_once(" (")) {
            let versions = versions.trim_end_matches(')');
            let (old, new) = versions.split_once(" => ").unwrap_or(("", versions));
            match list {
                List::Comes => comes.push((name.to_owned(), old.to_owned(), new.to_owned())),
                List::Held => held.push(debian_key(name)),
                List::Other => {}
            }
        } else if !line.starts_with(' ') {
            list = List::Other;
        }
    }
    // One for another architecture is written `name:i386`.
    let native: HashSet<String> = comes.iter().filter(|(name, ..)| !name.contains(':')).map(|(name, ..)| name.clone()).collect();
    let offer = |(name, old, new): (String, String, String)| {
        let (bare, foreign) = name.split_once(':').map_or((name.as_str(), None), |(bare, architecture)| (bare, Some(architecture)));
        let fits = |architecture: &str| match foreign {
            Some(foreign) => architecture == foreign,
            None => !comes.iter().any(|(other, ..)| other.strip_prefix(bare).and_then(|o| o.strip_prefix(':')) == Some(architecture)),
        };
        // (nothing to fetch: it is on the disk already)
        let download = files.get(bare).into_iter().flatten().filter(|(architecture, _)| fits(architecture)).map(|(_, size)| *size).sum();
        let key = if native.contains(bare) { format!("deb:{name}") } else { debian_key(&name) };
        Offer { key, name, source: Source::Debian, old, new, download: Some(download) }
    };
    let offers = comes.clone().into_iter().map(offer).collect();
    Checked { offers, held, ..Default::default() }
}

/// The key an application made of this package has.
fn debian_key(name: &str) -> String {
    format!("deb:{}", name.split(':').next().unwrap_or(name))
}

/// `brave-browser/now 1.100.58 amd64 [installed,local]`: installed, but in none of the package lists.
fn parse_orphans(text: &str) -> Vec<String> {
    let local = |line: &str| {
        let (name, rest) = line.split_once("/now ")?;
        let tags = rest.rsplit_once('[')?.1.trim_end_matches(']');
        tags.split(',').any(|t| t == "local").then(|| debian_key(name))
    };
    text.lines().filter_map(local).collect()
}

fn check_flatpak() -> Result<Checked, String> {
    let of = |scope: &'static str| {
        let option = format!("--{scope}");
        let text = ask("flatpak", &["remote-ls", "--updates", &option, "--columns=ref,name,version,download-size"], PATIENCE)?;
        Ok::<_, String>(text.lines().filter_map(|line| parse_flatpak(line, scope)).collect::<Vec<_>>())
    };
    let (system, user) = std::thread::scope(|s| {
        let user = s.spawn(|| of("user"));
        (of("system"), user.join().unwrap_or_else(|_| Ok(Vec::new())))
    });
    let mut checked = Checked::default();
    for offers in [system, user] {
        match offers {
            Ok(offers) => checked.offers.extend(offers),
            Err(problem) => checked.problem = Some(problem),
        }
    }
    Ok(checked)
}

fn parse_flatpak(line: &str, scope: &str) -> Option<Offer> {
    let mut cells = line.split('\t').map(str::trim);
    let reference = cells.next()?;
    let [kind, id, architecture, branch] = reference.split('/').collect::<Vec<_>>()[..] else { return None };
    let (name, new) = (cells.next().unwrap_or(""), cells.next().unwrap_or(""));
    let download = cells.next().and_then(flatpak::parse_size);
    let app = kind == "app";
    Some(Offer {
        key: if app { format!("flatpak:{scope}:{id}:{branch}") } else { format!("flatpak:{scope}:{kind}/{id}/{architecture}/{branch}") },
        name: match (name, app) {
            ("", _) => id.into(),
            (name, true) => name.into(),
            // Several of one name can be there at once.
            (name, false) => format!("{name} ({branch})"),
        },
        source: Source::Flatpak,
        old: String::new(),
        new: new.into(),
        download,
    })
}

fn check_snap() -> Result<Checked, String> {
    let (offers, installed) = std::thread::scope(|s| {
        let installed = s.spawn(snap::versions);
        (snap::newer(), installed.join().unwrap_or_default())
    });
    let mut offers = offers.map_err(|e| format!("{e:#}")).map_err(|e| if offline(&e.to_lowercase()) { OFFLINE.into() } else { e })?;
    for offer in &mut offers {
        offer.old = installed.get(&offer.name).cloned().unwrap_or_default();
    }
    Ok(Checked { offers, ..Default::default() })
}

/// Takes the answer of `source` in. One without any news, because of a problem, does not wipe out what was known before.
pub fn learn(found: &mut Found, source: Source, new: Checked) {
    let known = found.remove(&source).filter(|_| new.problem.is_some() && new.offers.is_empty());
    found.insert(source, known.map_or_else(|| new.clone(), |known| Checked { problem: new.problem.clone(), ..known }));
}

/// Notes in each application what was found for it.
pub fn mark(apps: &mut [App], found: &Found) {
    let offers: HashMap<&str, &Offer> = found.values().flat_map(|c| &c.offers).map(|o| (o.key.as_str(), o)).collect();
    for app in apps {
        // (one for another version than the installed one was found before something else updated it)
        let fits = |offer: &&&Offer| offer.old.is_empty() || app.version.is_empty() || offer.old == app.version;
        let offer = offers.get(app.key.as_str()).filter(fits).map(|offer| (*offer).clone());
        app.update = offer.map(|offer| Offer { old: app.version.clone(), ..offer });
    }
}

/// What can be updated and belongs to no application: libraries, runtimes, the system itself.
pub fn parts(apps: &[App], found: &Found) -> Vec<Offer> {
    let own: HashSet<&str> = apps.iter().map(|a| a.key.as_str()).collect();
    let mut parts: Vec<Offer> = found.values().flat_map(|c| &c.offers).filter(|o| !own.contains(o.key.as_str())).cloned().collect();
    parts.sort_by_cached_key(|o| (o.source, o.name.to_lowercase()));
    parts
}

pub fn standing(app: &App, found: &Found) -> Standing {
    if app.update.is_some() {
        return Standing::Newer;
    }
    if !SOURCES.contains(&app.source) {
        return Standing::ByItself;
    }
    match found.get(&app.source) {
        None => Standing::Unknown,
        Some(checked) if checked.held.contains(&app.key) => Standing::Held,
        Some(checked) if checked.orphans.contains(&app.key) => Standing::NoSource,
        Some(Checked { problem: Some(problem), .. }) => Standing::Failed(problem.clone()),
        Some(checked) => Standing::Latest { at: checked.at },
    }
}

/// Some updates, such as those of the kernel, count from the next start of the computer.
pub fn restart_needed() -> bool {
    Path::new("/run/reboot-required").exists()
}

/// Updates one application, with whatever else its new version needs. Nothing is ever removed for it.
pub fn update(app: &App, env: &Env, stop: &Stop, progress: &mut dyn FnMut(Progress)) -> Result<(), Failure> {
    progress(Progress::step(format!("Updating {}", app.name)));
    match &app.handle {
        Handle::Debian { package } => {
            run_helper(&mut helper(&["update", &format!("deb:{package}")])?, stop, progress)?;
            let version = deb::Database::load(&env.dpkg).ok().and_then(|db| Some(db.packages.get(package)?.version.clone()));
            if version.as_ref() == Some(&app.version) {
                return Err(Failure::Failed("apt has no newer version that can be installed now.".into()));
            }
            Ok(())
        }
        Handle::Flatpak { id, branch, system } => {
            let scope = if *system { "--system" } else { "--user" };
            let mut command = Command::new("flatpak");
            command.args(["update", scope, "--app", "-y", "--noninteractive", &format!("{id}//{branch}")]);
            let before = flatpak::commit(id, branch, *system);
            run(&mut command, stop, progress)?;
            // It calls it a success when it could not fetch anything.
            if before.is_some() && flatpak::commit(id, branch, *system) == before {
                return Err(Failure::Failed("Flatpak could not get a newer version. Check the internet connection and try again.".into()));
            }
            Ok(())
        }
        Handle::Snap { name } => run_helper(&mut helper(&["update", &format!("snap:{name}")])?, stop, progress),
        Handle::AppImage { .. } | Handle::Manual { .. } => Err(Failure::Failed("No package manager knows it, so it has to update itself.".into())),
    }
}

/// Updates everything there is something new for. A source that fails does not keep the others from being updated.
pub fn update_everything(found: &Found, stop: &Stop, progress: &mut dyn FnMut(Progress)) -> Result<(), Failure> {
    progress(Progress::step("Updating everything"));
    let count = |source: Source| found.get(&source).map_or(0, |c| c.offers.len());
    let mut problems = Vec::new();
    // What needs the password comes first, while whoever knows it is still there.
    let mut words = vec!["update"];
    words.extend((count(Source::Debian) > 0).then_some("packages"));
    words.extend((count(Source::Snap) > 0).then_some("snaps"));
    if words.len() > 1 {
        match helper(&words).and_then(|mut command| run_helper(&mut command, stop, progress)) {
            Err(Failure::Failed(reason)) => problems.push(reason),
            other => other?,
        }
    }
    let flatpaks = count(Source::Flatpak);
    if flatpaks > 0 {
        if stop.asked() {
            return Err(Failure::Stopped);
        }
        let mut done = 0;
        // Flatpak names each one as it begins with it.
        let mut counted = |news: Progress| {
            let next = matches!(news, Progress::Step { .. });
            progress(news);
            if next {
                progress(Progress::Percent((done as f32 / flatpaks as f32 * 100.).min(99.)));
                done += 1;
            }
        };
        match run(Command::new("flatpak").args(["update", "-y", "--noninteractive"]), stop, &mut counted) {
            Err(Failure::Failed(reason)) => problems.push(reason),
            Ok(()) if done == 0 => problems.push("Flatpak could not get its updates.".into()),
            other => other?,
        }
    }
    if problems.is_empty() { Ok(()) } else { Err(Failure::Failed(problems.join(" "))) }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testing::{TempHome, blank};

    const UPGRADE: &str = "Reading package lists...\nCalculating upgrade...\n\
        The following packages were automatically installed and are no longer required:\n   libold (1.0)\nUse 'sudo apt autoremove' to remove it.\n\
        The following NEW packages will be installed:\n   linux-image-7.0.0-60 (7.0.0-60.62)\n\
        The following upgrades have been deferred due to phasing:\n   mutter (46.2-1 => 46.2-2)\n\
        The following packages have been kept back:\n   gimp (2.10 => 3.0)\n\
        The following packages will be upgraded:\n   code (1.1 => 1.2)\n   libz (1:1.3~a => 1:1.3~b)\n   libz:i386 (1:1.3~a => 1:1.3~b)\n   steam:i386 (1 => 2)\n   vlc (3 => 4)\n\
        5 upgraded, 1 newly installed, 0 to remove and 2 not upgraded.\nNeed to get 264 MB of archives.\n\
        'https://x/code_1.2_amd64.deb' code_1.2_amd64.deb 263101974 SHA256:ab\n\
        'https://x/libz_1%3a1.3%7eb_amd64.deb' libz_1%3a1.3~b_amd64.deb 100 MD5Sum:ab\n\
        'https://x/libz_1%3a1.3%7eb_i386.deb' libz_1%3a1.3~b_i386.deb 90 MD5Sum:ab\n\
        'https://x/steam_2_i386.deb' steam_2_i386.deb 70 \n\
        'https://x/linux-image-7.0.0-60_7.0.0-60.62_amd64.deb' linux-image-7.0.0-60_7.0.0-60.62_amd64.deb 16 MD5Sum:ab\n";

    fn debian(name: &str, version: &str) -> App {
        App { key: format!("deb:{name}"), version: version.into(), ..blank(name, Source::Debian, Handle::Debian { package: name.into() }) }
    }

    #[test]
    fn apt_is_understood() {
        let checked = parse_upgrade(UPGRADE);
        let rows: Vec<_> = checked.offers.iter().map(|o| (o.key.as_str(), o.old.as_str(), o.new.as_str(), o.download.unwrap())).collect();
        assert_eq!(
            rows,
            [
                ("deb:linux-image-7.0.0-60", "", "7.0.0-60.62", 16),
                ("deb:code", "1.1", "1.2", 263_101_974),
                ("deb:libz", "1:1.3~a", "1:1.3~b", 100),
                ("deb:libz:i386", "1:1.3~a", "1:1.3~b", 90),
                ("deb:steam", "1", "2", 70),
                ("deb:vlc", "3", "4", 0),
            ]
        );
        assert_eq!(checked.held, ["deb:mutter", "deb:gimp"]);
        assert_eq!(parse_upgrade("Reading package lists...\n0 upgraded, 0 newly installed, 0 to remove and 0 not upgraded.\n"), Checked::default());
        let list =
            "Listing...\nbash/noble-updates,now 5.2 amd64 [installed]\nbrave/now 1.1 amd64 [installed,local]\ncode/now 1 amd64 [installed,upgradable to: 2]\n";
        assert_eq!(parse_orphans(list), ["deb:brave"]);
    }

    #[test]
    fn flatpak_is_understood() {
        let app = parse_flatpak("app/org.blender.Blender/x86_64/stable\tBlender\t5.4\t685.2\u{a0}MB", "system").unwrap();
        assert_eq!((app.key.as_str(), app.new.as_str(), app.download), ("flatpak:system:org.blender.Blender:stable", "5.4", Some(685_200_000)));
        let runtime = parse_flatpak("runtime/org.gnome.Platform/x86_64/50\tGNOME Platform\t\t", "user").unwrap();
        assert_eq!((runtime.name.as_str(), runtime.download), ("GNOME Platform (50)", None));
        assert!(parse_flatpak("", "user").is_none());
    }

    #[test]
    fn offers_find_their_applications_and_the_rest_are_parts() {
        let found = Found::from([(Source::Debian, Checked { orphans: vec!["deb:brave".into()], at: 7, ..parse_upgrade(UPGRADE) })]);
        let mut apps = vec![debian("code", "1.1"), debian("vlc", "4"), debian("steam", "1"), debian("gimp", "2.10"), debian("brave", "1"), debian("bash", "5")];
        apps.push(blank("Tool", Source::AppImage, Handle::AppImage { file: "/t".into() }));
        apps.push(blank("Pen", Source::Snap, Handle::Snap { name: "pen".into() }));
        mark(&mut apps, &found);
        let standings: Vec<_> = apps.iter().map(|a| standing(a, &found)).collect();
        let latest = Standing::Latest { at: 7 };
        assert_eq!(
            standings,
            // (vlc was updated since)
            [Standing::Newer, latest.clone(), Standing::Newer, Standing::Held, Standing::NoSource, latest, Standing::ByItself, Standing::Unknown]
        );
        let parts: Vec<_> = parts(&apps, &found).into_iter().map(|p| p.name).collect();
        assert_eq!(parts, ["libz", "libz:i386", "linux-image-7.0.0-60"]);
    }

    #[test]
    fn a_problem_does_not_wipe_out_what_was_known() {
        let good = Checked { at: 5, ..parse_upgrade(UPGRADE) };
        let bad = Checked { at: 9, problem: Some(OFFLINE.into()), ..Default::default() };
        let mut found = Found::new();
        learn(&mut found, Source::Debian, good.clone());
        learn(&mut found, Source::Debian, bad.clone());
        assert_eq!(found[&Source::Debian], Checked { problem: bad.problem.clone(), ..good });
        learn(&mut found, Source::Debian, Checked { at: 12, ..Default::default() });
        assert_eq!((found[&Source::Debian].offers.len(), found[&Source::Debian].at), (0, 12));
        learn(&mut found, Source::Snap, bad.clone());
        assert_eq!(found[&Source::Snap], bad);
    }

    #[test]
    fn programs_are_asked_with_patience_but_not_forever() {
        let sh = |script: &str, patience| ask("sh", &["-c", script], patience);
        let long = Duration::from_secs(20);
        assert_eq!(sh("echo a; echo b >&2", long), Ok("a\n".into()));
        assert_eq!(sh("echo 'E: broken' >&2; exit 2", long), Err("broken".into()));
        assert_eq!(sh("echo \"error: [6] Couldn't resolve host name\" >&2; exit 1", long), Err(OFFLINE.into()));
        assert_eq!(ask("no-such-program-here", &[], long), Ok(String::new()));
        let begin = std::time::Instant::now();
        assert_eq!(sh("exec sleep 20", Duration::from_millis(200)), Err(OFFLINE.into()));
        assert!(begin.elapsed() < Duration::from_secs(10));
    }

    #[test]
    fn answers_are_kept_until_something_changes() {
        let mut home = TempHome::new("updates");
        let status = home.file("dpkg/status", b"x");
        home.env.dpkg = home.env.home.join("dpkg");
        let env = &home.env;
        let checked = Checked { at: now(), stamp: stamp(Source::Debian, env), held: vec!["deb:x".into()], ..Default::default() };
        let mut found = Found::from([(Source::Debian, checked)]);
        save(&found, env);
        assert_eq!(load(env), found);
        assert_eq!(overdue(&found), [Source::Flatpak, Source::Snap]);
        found.get_mut(&Source::Debian).unwrap().at -= FRESH;
        assert_eq!(overdue(&found), SOURCES);
        std::fs::File::options().write(true).open(status).unwrap().set_modified(SystemTime::now() + std::time::Duration::from_secs(9)).unwrap();
        assert!(load(env).is_empty());
    }
}
