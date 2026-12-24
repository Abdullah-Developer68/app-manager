//! Debian packages: read straight from dpkg's own files, so a full listing takes milliseconds.

use crate::{
    env::Env,
    kept::{Names, Quick, State, kept},
    side_by_side,
};
use anyhow::{Context as _, Result, bail};
use std::{
    collections::{BTreeSet, HashMap, HashSet},
    ffi::OsStr,
    os::unix::ffi::OsStrExt,
    path::{Path, PathBuf},
    process::Command,
    sync::OnceLock,
};

#[derive(Clone, Debug, Default)]
pub struct Package {
    pub name: String,
    pub version: String,
    pub summary: String,
    pub section: String,
    pub priority: String,
    pub essential: bool,
    /// In bytes.
    pub size: u64,
    /// More than one when it is installed for two architectures at once.
    architectures: Vec<String>,
    /// It has settings files in `/etc`, which only a purge deletes.
    conffiles: bool,
    provides: Vec<String>,
    /// What has to stay installed for this. Not in here are dependencies with alternatives.
    needs: Vec<String>,
}

#[derive(Default)]
pub struct Database {
    pub packages: Names<Package>,
    links: OnceLock<Links>,
}

/// How packages hang together. The packages are places in `names`.
#[derive(Default)]
struct Links {
    names: Vec<String>,
    /// Package or virtual name to the packages that satisfy it.
    providers: Names<Vec<usize>>,
    /// Name to the packages that cannot do without it.
    wanted_by: Names<Vec<usize>>,
}

/// Packages the desktop is made of. Losing one leaves Zorin OS unable to start, connect, update or be configured.
const SYSTEM: &[&str] = &[
    "zorin-os-desktop",
    "zorin-os-minimal",
    "zorin-os-standard",
    "zorin-appearance",
    "zorin-os-upgrader",
    "ubuntu-desktop",
    "ubuntu-desktop-minimal",
    "ubuntu-minimal",
    "ubuntu-standard",
    "gnome-shell",
    "gnome-session-bin",
    "gnome-session",
    "gdm3",
    "mutter",
    "gnome-control-center",
    "gnome-settings-daemon",
    "nautilus",
    "xdg-desktop-portal",
    "xdg-desktop-portal-gnome",
    "network-manager",
    "systemd",
    "systemd-sysv",
    "dbus",
    "polkitd",
    "pkexec",
    "apt",
    "dpkg",
    "sudo",
    "snapd",
    "flatpak",
    "xwayland",
    "xorg",
    "xserver-xorg-core",
    "pipewire",
    "wireplumber",
    "grub-efi-amd64-signed",
    "grub-pc",
    "shim-signed",
    "linux-generic",
    "linux-image-generic",
    "app-manager",
];

/// Why a removal that takes `package` along must not happen, if it must not.
fn system_reason(package: &str, p: Option<&Package>) -> bool {
    SYSTEM.contains(&package) || package.starts_with("linux-image-") || p.is_some_and(|p| p.essential || p.priority == "required" || p.priority == "important")
}

/// The packages a `Depends` or `Provides` line names, by entry; each entry is a list of alternatives.
fn relations(value: &str) -> impl Iterator<Item = impl Iterator<Item = &str>> {
    fn name(alternative: &str) -> &str {
        alternative.trim().split([' ', '(', ':', '[']).next().unwrap_or("")
    }
    value.split(',').map(move |entry| entry.split('|').map(name).filter(|n| !n.is_empty()))
}

impl Package {
    /// One paragraph of dpkg's list, if it is about an installed package.
    fn parse(block: &str) -> Option<Self> {
        let mut p = Self::default();
        let mut installed = false;
        for line in block.lines().filter(|l| !l.starts_with([' ', '\t'])) {
            let Some((key, value)) = line.split_once(':') else { continue };
            let value = value.trim();
            match key {
                "Package" => p.name = value.into(),
                "Status" => installed = value.ends_with(" installed"),
                "Version" => p.version = value.into(),
                "Architecture" => p.architectures = vec![value.into()],
                "Section" => p.section = value.rsplit('/').next().unwrap_or(value).into(),
                "Priority" => p.priority = value.into(),
                "Essential" | "Protected" => p.essential |= value == "yes",
                "Installed-Size" => p.size = value.parse::<u64>().unwrap_or(0) * 1024,
                "Description" => p.summary = value.into(),
                "Conffiles" => p.conffiles = true,
                "Provides" => p.provides = relations(value).flatten().map(str::to_owned).collect(),
                "Depends" | "Pre-Depends" => p.needs.extend(relations(value).filter_map(|mut entry| {
                    let only = entry.next()?;
                    entry.next().is_none().then(|| only.to_owned())
                })),
                _ => {}
            }
        }
        (installed && !p.name.is_empty()).then_some(p)
    }
}

impl Database {
    pub fn load(dpkg: &Path) -> Result<Self> {
        let text = std::fs::read(dpkg.join("status")).context("reading dpkg's list of packages")?;
        Ok(Self::parse(&String::from_utf8_lossy(&text)))
    }

    pub fn parse(text: &str) -> Self {
        // It is long enough for several threads to share, each with whole paragraphs.
        let (mut parts, mut rest) = (Vec::new(), text);
        let share = text.len() / 6 + 1;
        while let Some(end) = rest.as_bytes().get(share..).and_then(|far| memchr::memmem::find(far, b"\n\n")) {
            let (part, after) = rest.split_at(share + end);
            parts.push(part);
            rest = &after[2..];
        }
        parts.push(rest);
        let read = side_by_side(&parts, |part| part.split("\n\n").filter_map(Package::parse).collect::<Vec<_>>());
        let mut packages: Names<Package> = Names::with_capacity_and_hasher(read.iter().map(Vec::len).sum(), Default::default());
        for mut p in read.into_iter().flatten() {
            // (the first of two architectures wins: applications are not installed twice)
            match packages.get_mut(&p.name) {
                Some(first) => first.architectures.append(&mut p.architectures),
                None => _ = packages.insert(p.name.clone(), p),
            }
        }
        Self { packages, links: OnceLock::new() }
    }

    /// Prepares for [`Self::removal_closure`], which otherwise does it the first time.
    pub fn link(&self) {
        self.links();
    }

    fn links(&self) -> &Links {
        self.links.get_or_init(|| {
            let mut links = Links::default();
            for (at, p) in self.packages.values().enumerate() {
                links.names.push(p.name.clone());
                let note = |map: &mut Names<Vec<usize>>, name: &String| match map.get_mut(name) {
                    Some(places) => places.push(at),
                    None => _ = map.insert(name.clone(), vec![at]),
                };
                p.provides.iter().chain([&p.name]).for_each(|name| note(&mut links.providers, name));
                p.needs.iter().for_each(|name| note(&mut links.wanted_by, name));
            }
            links
        })
    }

    /// Which installed package owns each of `paths`: what [`owners`] says, from the lists dpkg-query itself reads, side by side.
    pub fn owners(&self, dpkg: &Path, paths: &[PathBuf]) -> HashMap<PathBuf, String> {
        self.owners_among(dpkg, &Mentions::find(lists(dpkg), paths)).unwrap_or_else(|| owners(paths))
    }

    /// The same, when the lists have been looked through already. `None` if that did not work.
    pub fn owners_among(&self, dpkg: &Path, mentions: &Option<Mentions>) -> Option<HashMap<PathBuf, String>> {
        // Two packages may list one file when the second has put its own in the place of the first one's. It is the second one's then.
        let diversions = std::fs::read_to_string(dpkg.join("diversions")).unwrap_or_default();
        let diversions: Vec<&str> = diversions.lines().collect();
        let diverted: HashMap<&[u8], &str> = diversions.as_chunks().0.iter().map(|[from, _, package]| (from.as_bytes(), *package)).collect();
        let mut owners: HashMap<PathBuf, String> = HashMap::new();
        for (name, _, paths) in mentions.as_ref()?.0.iter().filter(|(name, ..)| self.packages.contains_key(name)) {
            for path in paths.as_ref()? {
                let owner = owners.entry(path.to_path_buf()).or_insert_with(|| name.clone());
                if diverted.get(path.as_os_str().as_bytes()) == Some(&name.as_str()) {
                    owner.clone_from(name);
                }
            }
        }
        Some(owners)
    }

    /// The installed packages somebody asked for, as opposed to those that came along with another: what `apt-mark showmanual` says.
    fn manual(&self, dpkg: &Path) -> Option<HashSet<&str>> {
        // (apt keeps its notes next to dpkg's)
        let Ok(states) = std::fs::read_to_string(dpkg.with_file_name("apt").join("extended_states")) else {
            let out = Command::new("apt-mark").arg("showmanual").output().ok().filter(|o| o.status.success())?;
            let names = String::from_utf8_lossy(&out.stdout);
            let names = names.lines().map(|l| l.split(':').next().unwrap_or(l));
            return Some(names.filter_map(|n| self.packages.get_key_value(n)).map(|(name, _)| name.as_str()).collect());
        };
        // A package for every architecture (`all`) is listed there under the computer's own one, which is that of dpkg.
        let own = self.packages.get("dpkg")?.architectures.first()?;
        let exact = |architecture: &str| if matches!(architecture, "" | "all" | "any") { own.clone() } else { architecture.to_owned() };
        let mut automatic: HashSet<_, Quick> = HashSet::default();
        for block in states.split("\n\n") {
            let field = |key: &str| block.lines().find_map(|l| l.strip_prefix(key)?.strip_prefix(':')).map_or("", str::trim);
            if field("Auto-Installed").parse::<i32>().is_ok_and(|reason| reason > 0) {
                automatic.insert((field("Package"), exact(field("Architecture"))));
            }
        }
        let asked_for = |p: &Package| p.architectures.iter().any(|a| !automatic.contains(&(p.name.as_str(), exact(a))));
        Some(self.packages.values().filter(|p| asked_for(p)).map(|p| p.name.as_str()).collect())
    }

    /// What cannot stay when `package` goes, itself included: a quick look at dpkg's own list, for marking the packages the desktop
    /// needs. A dependency with alternatives is left out, because apt may install another one instead; [`simulate`] has the last word.
    pub fn removal_closure(&self, package: &str) -> BTreeSet<String> {
        let links = self.links();
        let mut gone = BTreeSet::from([package.to_owned()]);
        let mut queue = vec![package.to_owned()];
        while let Some(next) = queue.pop() {
            let Some(p) = self.packages.get(&next) else { continue };
            for at in p.provides.iter().chain([&p.name]).filter_map(|n| links.wanted_by.get(n)).flatten() {
                let name = &links.names[*at];
                if gone.contains(name) {
                    continue;
                }
                // (a dependency that was not satisfied to begin with says nothing about this removal)
                let lost = |need: &String| links.providers.get(need).is_some_and(|by| by.iter().all(|x| gone.contains(&links.names[*x])));
                if self.packages[name].needs.iter().any(lost) {
                    gone.insert(name.clone());
                    queue.push(name.clone());
                }
            }
        }
        gone
    }

    /// Why removing the packages in `going` must be refused, if it must.
    pub fn refusal<'a>(&self, package: &str, going: impl IntoIterator<Item = &'a String>) -> Option<String> {
        let hits: Vec<&str> = going.into_iter().map(String::as_str).filter(|n| system_reason(n, self.packages.get(*n))).collect();
        if hits.is_empty() {
            None
        } else if hits.contains(&package) {
            Some("Part of the system. Zorin OS needs it to work.".into())
        } else {
            Some(format!("Removing it would also remove {}, which Zorin OS needs.", hits.join(", ")))
        }
    }
}

/// dpkg's lists of files, by package.
pub fn lists(dpkg: &Path) -> Vec<(String, PathBuf)> {
    let entries = std::fs::read_dir(dpkg.join("info")).into_iter().flatten().flatten();
    // `foo.list`, or `foo:amd64.list` for a package that can be installed for several architectures.
    let list = |entry: std::fs::DirEntry| Some((entry.file_name().to_str()?.strip_suffix(".list")?.split(':').next()?.to_owned(), entry.path()));
    entries.filter_map(list).collect()
}

/// What dpkg's lists of files say about some paths, whether or not the packages are still installed: name, list, and which of the paths are
/// in it. `None` for a list that could not be read.
pub struct Mentions<'a>(Vec<(String, PathBuf, Option<Vec<&'a Path>>)>);

impl<'a> Mentions<'a> {
    /// `None` if there are no `lists`.
    pub fn find(lists: Vec<(String, PathBuf)>, paths: &'a [PathBuf]) -> Option<Self> {
        let wanted: HashSet<&[u8], Quick> = paths.iter().filter(|p| plain(p)).map(|p| p.as_os_str().as_bytes()).collect();
        // The lists are some hundred thousand lines, nearly all about something else. The length and the end of a path tell most of them.
        let mark = |path: &[u8]| {
            let end = path.last_chunk().map_or(0, |end| u32::from_le_bytes(*end));
            ((end ^ path.len() as u32).wrapping_mul(0x9E37_79B1) >> 16) as usize
        };
        let mut marked = vec![false; 1 << 16];
        wanted.iter().for_each(|path| marked[mark(path)] = true);
        if lists.is_empty() {
            return None;
        }
        let found = side_by_side(&lists, |(_, list)| {
            let text = std::fs::read(list).ok()?;
            let (mut start, mut found) = (0, Vec::new());
            for end in memchr::memchr_iter(b'\n', &text).chain([text.len()]) {
                let line = &text[start..end];
                start = end + 1;
                if marked[mark(line)] {
                    found.extend(wanted.get(line).map(|path| Path::new(OsStr::from_bytes(path))));
                }
            }
            Some(found)
        });
        let lists = lists.into_iter().zip(found).filter(|(_, found)| found.as_ref().is_none_or(|f| !f.is_empty()));
        let mut lists: Vec<_> = lists.map(|((name, list), found)| (name, list, found)).collect();
        lists.sort();
        Some(Self(lists))
    }
}

/// dpkg-query reads its arguments as patterns: a path with one of these would match other files.
fn plain(path: &Path) -> bool {
    path.is_absolute() && !path.to_string_lossy().contains(['*', '?', '[', '\\'])
}

/// Which package owns each of `paths`, asked from dpkg. Paths no package owns are left out.
pub fn owners(paths: &[PathBuf]) -> HashMap<PathBuf, String> {
    let mut found = HashMap::new();
    let paths: Vec<&PathBuf> = paths.iter().filter(|p| plain(p)).collect();
    for chunk in paths.chunks(500) {
        let Ok(out) = Command::new("dpkg-query").env("LC_ALL", "C").arg("-S").arg("--").args(chunk).output() else { continue };
        for line in String::from_utf8_lossy(&out.stdout).lines() {
            if let Some((package, path)) = line.split_once(": /").filter(|(p, _)| !p.starts_with("diversion ")) {
                let first = package.split([',', ':']).next().unwrap_or(package).trim();
                found.insert(PathBuf::from(format!("/{path}")), first.to_owned());
            }
        }
    }
    found
}

/// When `package` was installed or last updated.
pub fn changed(dpkg: &Path, package: &str) -> Option<u64> {
    let info = dpkg.join("info");
    [format!("{package}.list"), format!("{package}:amd64.list")].iter().find_map(|f| mtime(&info.join(f)))
}

pub fn mtime(path: &Path) -> Option<u64> {
    let modified = std::fs::metadata(path).ok()?.modified().ok()?;
    Some(modified.duration_since(std::time::UNIX_EPOCH).ok()?.as_secs())
}

/// The installer's record of the packages Zorin OS came with.
pub const FIRST_INSTALLATION: &str = "/var/log/installer/initial-status.gz";

/// The names of the packages Zorin OS came with, a line each.
pub fn first_installation(env: &Env) -> Option<String> {
    let read = || {
        let out = Command::new("zcat").arg(FIRST_INSTALLATION).output().ok().filter(|o| o.status.success())?;
        let text = String::from_utf8_lossy(&out.stdout);
        Some(text.lines().filter_map(|l| l.strip_prefix("Package: ")).flat_map(|name| [name, "\n"]).collect())
    };
    kept(env, "first-installation", &State::of([FIRST_INSTALLATION]), read)
}

/// Packages the user added themselves that put a program on the `PATH`: marked manual and not part of the first installation.
pub fn user_commands(db: &Database, dpkg: &Path, initial: Option<&str>) -> Vec<String> {
    let Some(manual) = db.manual(dpkg) else { return Vec::new() };
    // Without the installer's record there is no telling the user's packages from Zorin's own.
    let Some(initial) = initial else { return Vec::new() };
    let initial: HashSet<&str, Quick> = initial.lines().collect();
    let has_program = |name: &str| {
        let folders = ["/usr/bin/", "/usr/sbin/", "/bin/", "/sbin/", "/usr/local/bin/"];
        files(dpkg, name).iter().any(|path| folders.iter().any(|d| path.starts_with(d)))
    };
    manual
        .into_iter()
        .filter(|n| !initial.contains(n) && !n.starts_with("linux-"))
        .filter(|n| db.packages.get(*n).is_some_and(|p| !matches!(p.section.as_str(), "libs" | "libdevel" | "oldlibs" | "metapackages")))
        .filter(|n| has_program(n))
        .map(str::to_owned)
        .collect()
}

/// A name dpkg would accept, so nothing else can reach a root command line.
pub fn valid_name(name: &str) -> bool {
    let mut bytes = name.bytes();
    name.len() > 1
        && bytes.next().is_some_and(|b| b.is_ascii_lowercase() || b.is_ascii_digit())
        && bytes.all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b"+-.".contains(&b))
}

/// What apt itself says it would do. The user confirms this, and the root helper checks it again.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Simulation {
    pub remove: BTreeSet<String>,
    /// Replacements apt would bring in: without GNOME Terminal, something else has to provide a terminal.
    pub install: BTreeSet<String>,
}

pub fn simulate(package: &str, purge: bool) -> Result<Simulation> {
    ask_apt(package, purge, &[])
}

/// What [`simulate`] says about removing `package`, usually much sooner.
///
/// Most of the time apt takes goes into the catalogue of everything that could be installed. It only matters when something else needs
/// the package: then apt may bring in a replacement for it. So first apt is asked without the catalogue, and when nothing but the package
/// itself would go, that is the answer.
pub fn foresee(package: &str) -> Result<Simulation> {
    const NO_CATALOGUE: &[&str] = &[
        "Dir::State::lists=/dev/null/none",
        "Dir::Etc::sourcelist=/dev/null",
        "Dir::Etc::sourceparts=/dev/null",
        // (the prepared copies of it are not read, and those made here are not kept)
        "Dir::Cache::pkgcache=",
        "Dir::Cache::srcpkgcache=",
    ];
    match ask_apt(package, false, NO_CATALOGUE) {
        Ok(alone) if alone.install.is_empty() && alone.remove.len() == 1 => Ok(alone),
        _ => simulate(package, false),
    }
}

fn ask_apt(package: &str, purge: bool, options: &[&str]) -> Result<Simulation> {
    if !valid_name(package) {
        bail!("“{package}” is not a package name");
    }
    let out = Command::new("apt-get")
        .env("LC_ALL", "C")
        .args(["-s", "-o", "Debug::NoLocking=1"])
        .args(options.iter().flat_map(|option| ["-o", option]))
        .args([if purge { "purge" } else { "remove" }, "--", package])
        .output()
        .context("running apt-get")?;
    if !out.status.success() {
        bail!("apt could not work out this removal: {}", String::from_utf8_lossy(&out.stderr).trim());
    }
    let going = parse_simulation(&String::from_utf8_lossy(&out.stdout));
    if !going.remove.contains(package) {
        bail!("apt does not have “{package}” installed");
    }
    Ok(going)
}

fn parse_simulation(text: &str) -> Simulation {
    let mut out = Simulation::default();
    for line in text.lines() {
        let mut words = line.split_whitespace();
        let (Some(verb), Some(name)) = (words.next(), words.next()) else { continue };
        let name = name.split(':').next().unwrap_or(name).to_owned();
        match verb {
            "Remv" | "Purg" => out.remove.insert(name),
            "Inst" => out.install.insert(name),
            _ => false,
        };
    }
    out
}

impl Database {
    /// Whether purging `package` deletes more than removing it: settings in `/etc`, or whatever its own clean-up script takes along.
    pub fn purge_takes_more(&self, dpkg: &Path, package: &str) -> bool {
        let script = || {
            let names = [format!("{package}.postrm"), format!("{package}:amd64.postrm")];
            names.iter().any(|f| std::fs::read(dpkg.join("info").join(f)).is_ok_and(|s| String::from_utf8_lossy(&s).contains("purge")))
        };
        self.packages.get(package).is_some_and(|p| p.conffiles) || script()
    }
}

/// Everything a package put on disk.
pub fn files(dpkg: &Path, package: &str) -> Vec<String> {
    let info = dpkg.join("info");
    let list = [format!("{package}.list"), format!("{package}:amd64.list")].iter().find_map(|f| std::fs::read_to_string(info.join(f)).ok());
    list.unwrap_or_default().lines().map(str::to_owned).collect()
}

/// Bytes taken by the files of a package that does not say how large it is.
pub fn measure(dpkg: &Path, package: &str) -> u64 {
    let size = |path: String| std::fs::symlink_metadata(path).ok().filter(|m| !m.is_dir()).map_or(0, |m| m.len());
    files(dpkg, package).into_iter().map(size).sum()
}

#[cfg(test)]
mod tests {
    use super::*;

    const STATUS: &str = "Package: app\nStatus: install ok installed\nInstalled-Size: 10\nDepends: lib (>= 1), mta, term | xterm\nDescription: An app\n more\n\n\
        Package: lib\nStatus: install ok installed\nPriority: optional\n\n\
        Package: postfix\nStatus: install ok installed\nProvides: mta\n\n\
        Package: exim\nStatus: install ok installed\nProvides: mta (= 1)\n\n\
        Package: xterm\nStatus: install ok installed\n\n\
        Package: plugin\nStatus: install ok installed\nPre-Depends: app\n\n\
        Package: gnome-shell\nStatus: install ok installed\nDepends: shell-lib\n\n\
        Package: shell-lib\nStatus: install ok installed\n\n\
        Package: old\nStatus: deinstall ok config-files\nDepends: lib\n";

    fn names(set: BTreeSet<String>) -> Vec<String> {
        set.into_iter().collect()
    }

    #[test]
    fn closure_follows_dependencies_and_alternatives() {
        let db = Database::parse(STATUS);
        assert_eq!(names(db.removal_closure("lib")), ["app", "lib", "plugin"]);
        assert_eq!(names(db.removal_closure("app")), ["app", "plugin"]);
        // exim still provides an mta, so app can stay
        assert_eq!(names(db.removal_closure("postfix")), ["postfix"]);
        // apt could install a `term` in its place
        assert_eq!(names(db.removal_closure("xterm")), ["xterm"]);
        assert!(!db.packages.contains_key("old"));
        assert_eq!(db.packages["app"].size, 10 * 1024);
    }

    #[test]
    fn owners_and_manual_packages_come_from_the_files() {
        let status = "Package: dpkg\nStatus: install ok installed\nArchitecture: amd64\n\n\
            Package: b\nStatus: install ok installed\nArchitecture: all\n\n\
            Package: lib\nStatus: install ok installed\nArchitecture: amd64\n\n\
            Package: lib\nStatus: install ok installed\nArchitecture: i386\n\n\
            Package: both\nStatus: install ok installed\nArchitecture: amd64\n\n\
            Package: both\nStatus: install ok installed\nArchitecture: i386\n\n\
            Package: old\nStatus: deinstall ok config-files\nArchitecture: amd64\n";
        let db = Database::parse(status);
        let at = std::env::temp_dir().join(format!("app-manager-lists-{}", std::process::id()));
        let dpkg = at.join("dpkg");
        std::fs::create_dir_all(dpkg.join("info")).unwrap();
        std::fs::create_dir_all(at.join("apt")).unwrap();
        for (file, text) in
            [("b.list", "/.\n/opt/b\n/opt/b[1]\n"), ("lib:i386.list", "/usr/lib/x\n/opt/bb"), ("old.list", "/etc/old\n"), ("b.md5sums", "/etc/no\n")]
        {
            std::fs::write(dpkg.join("info").join(file), text).unwrap();
        }
        let paths = ["/opt/b", "/opt/bb", "/opt", "/etc/old", "/etc/no", "/opt/b[1]", "opt/b"].map(PathBuf::from);
        let mut found: Vec<_> = db.owners_among(&dpkg, &Mentions::find(lists(&dpkg), &paths)).unwrap().into_iter().collect();
        found.sort();
        assert_eq!(found, [("/opt/b".into(), "b".to_owned()), ("/opt/bb".into(), "lib".to_owned())]);
        assert!(db.owners_among(&at, &Mentions::find(lists(&at), &paths)).is_none());
        // The same file in two packages is that of the one that diverted it, whichever comes first.
        for (by, file) in [("lib", "b.list"), ("b", "lib.list")] {
            std::fs::write(dpkg.join("info").join(file), "/opt/b\n/opt/bb\n").unwrap();
            std::fs::write(dpkg.join("info/lib:i386.list"), "/opt/b\n/opt/bb\n").unwrap();
            std::fs::write(dpkg.join("diversions"), format!("/opt/b\n/opt/b.real\n{by}\n/opt/bb\n/opt/bb.real\n:\n")).unwrap();
            let found = db.owners_among(&dpkg, &Mentions::find(lists(&dpkg), &paths)).unwrap();
            assert_eq!((found[&paths[0]].as_str(), found[&paths[1]].as_str()), (by, "b"));
        }

        let auto = |name: &str, architecture: &str, value: &str| format!("Package: {name}\nArchitecture: {architecture}\nAuto-Installed: {value}\n");
        let states = [auto("b", "amd64", "1"), auto("lib", "amd64", "1"), auto("lib", "i386", "1"), auto("both", "i386", "1"), auto("dpkg", "amd64", "0")];
        std::fs::write(at.join("apt/extended_states"), states.join("\n")).unwrap();
        let mut manual: Vec<_> = db.manual(&dpkg).unwrap().into_iter().collect();
        manual.sort();
        assert_eq!(manual, ["both", "dpkg"]);
        std::fs::remove_dir_all(&at).unwrap();
    }

    /// Reading the files has to give what dpkg and apt themselves say. Compared on the computer the tests run on.
    #[test]
    fn the_files_say_what_the_commands_say() {
        let dpkg = Path::new("/var/lib/dpkg");
        let Some(db) = Database::load(dpkg).ok().filter(|db| !db.packages.is_empty()) else { return };
        let mut paths: Vec<PathBuf> = Vec::new();
        for folder in ["/usr/bin", "/usr/sbin", "/usr/share/applications", "/bin", "/opt", "/usr/local/bin"] {
            paths.extend(std::fs::read_dir(folder).into_iter().flatten().flatten().map(|e| e.path()).filter(|p| plain(p)));
        }
        let found = db.owners_among(dpkg, &Mentions::find(lists(dpkg), &paths)).unwrap();
        for chunk in paths.chunks(500) {
            let out = Command::new("dpkg-query").env("LC_ALL", "C").args(["-S", "--"]).args(chunk).output().unwrap();
            let text = String::from_utf8_lossy(&out.stdout).into_owned();
            // Several packages may share a folder, and one that is no longer installed may still be listed.
            let asked: HashMap<PathBuf, BTreeSet<&str>> = text
                .lines()
                .filter(|l| !l.starts_with("diversion "))
                .filter_map(|l| l.split_once(": /"))
                .map(|(names, path)| (Path::new("/").join(path), names.split(", ").map(|n| n.split(':').next().unwrap_or(n)).collect::<BTreeSet<_>>()))
                .map(|(path, names)| (path, names.into_iter().filter(|n| db.packages.contains_key(*n)).collect::<BTreeSet<_>>()))
                .filter(|(_, names)| !names.is_empty())
                .collect();
            for path in chunk {
                match (found.get(path), asked.get(path)) {
                    (Some(ours), Some(theirs)) => assert!(theirs.contains(ours.as_str()), "{path:?}: {ours} is not among {theirs:?}"),
                    (ours, theirs) => assert!(ours.is_none() && theirs.is_none(), "{path:?}: {ours:?}, dpkg says {theirs:?}"),
                }
            }
        }

        let Some(out) = Command::new("apt-mark").arg("showmanual").output().ok().filter(|o| o.status.success()) else { return };
        let text = String::from_utf8_lossy(&out.stdout).into_owned();
        let asked: BTreeSet<&str> = text.lines().map(|l| l.split(':').next().unwrap_or(l)).filter(|n| db.packages.contains_key(*n)).collect();
        assert_eq!(db.manual(dpkg).unwrap().into_iter().collect::<BTreeSet<_>>(), asked);
    }

    #[test]
    fn only_packages_with_settings_or_a_cleanup_script_are_said_to_purge_more() {
        let db = Database::parse("Package: a\nStatus: install ok installed\nConffiles:\n /etc/a 12ab\n\nPackage: b\nStatus: install ok installed\n");
        let dpkg = std::env::temp_dir().join(format!("app-manager-dpkg-{}", std::process::id()));
        std::fs::create_dir_all(dpkg.join("info")).unwrap();
        assert!(db.purge_takes_more(&dpkg, "a") && !db.purge_takes_more(&dpkg, "b"));
        std::fs::write(dpkg.join("info/b.postrm"), "[ \"$1\" = purge ] && rm -r /var/lib/b\n").unwrap();
        assert!(db.purge_takes_more(&dpkg, "b"));
        std::fs::remove_dir_all(&dpkg).unwrap();
    }

    #[test]
    fn system_packages_are_refused_directly_and_through_others() {
        let db = Database::parse(STATUS);
        let check = |p: &str| db.refusal(p, &db.removal_closure(p));
        assert!(check("gnome-shell").unwrap().starts_with("Part of the system"));
        assert!(check("shell-lib").unwrap().contains("gnome-shell"));
        assert_eq!(check("app"), None);
    }

    #[test]
    fn simulation_lines_and_names() {
        let text = "Reading...\nRemv zorin-os-desktop [18]\nPurg yelp:amd64 [42] []\nInst xterm (390 Ubuntu [amd64])\nConf xterm (390)\n";
        let found = parse_simulation(text);
        assert_eq!((names(found.remove), names(found.install)), (vec!["yelp".into(), "zorin-os-desktop".into()], vec!["xterm".into()]));
        assert!(valid_name("g++-13") && valid_name("libfoo2.0"));
        for bad in ["", "-y", "a b", "a;b", "../x", "Foo", "a/b", "a="] {
            assert!(!valid_name(bad), "{bad}");
        }
    }
}
