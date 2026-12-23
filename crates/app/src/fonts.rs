//! The list of installed fonts, remembered between starts.
//!
//! GPUI's text library reads every font file on the computer before a window can open: a second or more when they are not in memory yet.
//! What it takes from them is kept in `~/.cache/app-terminator/fonts.json` instead, for as long as the font folders have not changed,
//! which is how the rest of the desktop does it too. The list itself is the same one, in the same order: the order decides which font
//! wins when two are equally good.

use app_terminator_core::{env::Env, side_by_side};
use cosmic_text::{
    WeightAxes,
    fontdb::{Database, FaceInfo, ID, Language, Source, Stretch, Style, Weight},
    weight_axis,
};
use serde::{Deserialize, Serialize};
use std::{
    collections::HashSet,
    fs::{self, DirEntry, FileType},
    os::unix::fs::MetadataExt,
    path::{Path, PathBuf},
    sync::Arc,
    thread::JoinHandle,
    time::{Duration, SystemTime},
};

/// Goes up when [`Index`] changes, so an older one is not misread.
const FORMAT: u32 = 1;

/// Seconds and nanoseconds. The time a folder or file last changed in any way, which nothing can set back.
type Changed = (i64, i64);

#[derive(Debug, PartialEq, Serialize, Deserialize)]
struct Index {
    format: u32,
    roots: Vec<PathBuf>,
    /// Every folder that was looked in. `None` for one that is not there.
    folders: Vec<(PathBuf, Option<Changed>)>,
    /// Every link in them, and where it leads.
    links: Vec<(PathBuf, Option<PathBuf>)>,
    files: Vec<File>,
}

#[derive(Debug, PartialEq, Serialize, Deserialize)]
struct File {
    path: PathBuf,
    changed: Option<Changed>,
    faces: Vec<Face>,
}

#[derive(Debug, PartialEq, Serialize, Deserialize)]
struct Face {
    index: u32,
    families: Vec<String>,
    name: String,
    /// 0 normal, 1 italic, 2 oblique.
    style: u8,
    weight: u16,
    /// 1 to 9, as in the font file.
    stretch: u16,
    monospaced: bool,
    weights: Option<(f32, f32)>,
}

/// Puts the installed fonts into `db`, as [`Database::load_system_fonts`] would.
pub fn load(db: &mut Database) -> WeightAxes {
    load_from(db, roots, &Env::system().cache.join("app-terminator/fonts.json")).0
}

/// Also returns the thread that looks after the saved list.
fn load_from(db: &mut Database, roots: impl Fn(&mut Database) -> Vec<PathBuf>, saved: &Path) -> (WeightAxes, JoinHandle<()>) {
    let roots = roots(db);
    let known = Index::read(saved).filter(|index| index.is_current(&roots));
    let is_new = known.is_none();
    let index = Arc::new(known.unwrap_or_else(|| Index::build(roots)));
    let axes = index.fill(db);
    let saved = saved.to_owned();
    // Neither is worth waiting for.
    let upkeep = std::thread::spawn(move || {
        if is_new {
            index.save(&saved);
        } else if !index.files_are_current() {
            // A font was overwritten in place, which does not show on its folder. The next start reads them again.
            let _ = fs::remove_file(saved);
        }
    });
    (axes, upkeep)
}

impl Index {
    fn read(saved: &Path) -> Option<Self> {
        serde_json::from_slice(&fs::read(saved).ok()?).ok()
    }

    fn is_current(&self, roots: &[PathBuf]) -> bool {
        self.format == FORMAT
            && self.roots == roots
            && self.folders.iter().all(|(folder, was)| changed(folder) == *was)
            && self.links.iter().all(|(link, was)| link.canonicalize().ok() == *was)
    }

    fn files_are_current(&self) -> bool {
        self.files.iter().all(|file| changed(&file.path) == file.changed)
    }

    fn build(roots: Vec<PathBuf>) -> Self {
        let mut walk = Walk::default();
        for root in &roots {
            walk.enter(root);
        }
        let files = side_by_side(&walk.files, |path| read(path));
        Self { format: FORMAT, roots, folders: walk.folders, links: walk.links, files }
    }

    fn save(&self, saved: &Path) {
        // Something that changed just now may change again without its time moving on.
        let settled = SystemTime::now() - Duration::from_secs(2);
        let settled = settled.duration_since(SystemTime::UNIX_EPOCH).map_or(0, |t| t.as_secs() as i64);
        let changes = self.folders.iter().map(|(_, changed)| changed).chain(self.files.iter().map(|f| &f.changed));
        if changes.flatten().any(|(seconds, _)| *seconds >= settled) {
            return;
        }
        // Written beside it and moved into place, so nobody ever reads half of it. Without it the next start is only slower.
        let beside = saved.with_extension(format!("{}.tmp", std::process::id()));
        let written = saved
            .parent()
            .map(fs::create_dir_all)
            .transpose()
            .and_then(|_| fs::write(&beside, serde_json::to_vec(self)?))
            .and_then(|()| fs::rename(&beside, saved));
        if written.is_err() {
            let _ = fs::remove_file(beside);
        }
    }

    fn fill(&self, db: &mut Database) -> WeightAxes {
        let mut axes = WeightAxes::default();
        for file in &self.files {
            for face in &file.faces {
                let id = db.push_face_info(face.info(&file.path));
                axes.insert(id, face.weights);
            }
        }
        axes
    }
}

const STYLES: [Style; 3] = [Style::Normal, Style::Italic, Style::Oblique];
const STRETCHES: [Stretch; 9] = [
    Stretch::UltraCondensed,
    Stretch::ExtraCondensed,
    Stretch::Condensed,
    Stretch::SemiCondensed,
    Stretch::Normal,
    Stretch::SemiExpanded,
    Stretch::Expanded,
    Stretch::ExtraExpanded,
    Stretch::UltraExpanded,
];

impl Face {
    fn new(info: &FaceInfo, weights: Option<(f32, f32)>) -> Self {
        Self {
            index: info.index,
            families: info.families.iter().map(|(name, _)| name.clone()).collect(),
            name: info.post_script_name.clone(),
            style: STYLES.iter().position(|s| *s == info.style).unwrap_or_default() as u8,
            weight: info.weight.0,
            stretch: info.stretch.to_number(),
            monospaced: info.monospaced,
            weights,
        }
    }

    fn info(&self, path: &Path) -> FaceInfo {
        FaceInfo {
            id: ID::dummy(),
            source: Source::File(path.into()),
            index: self.index,
            // (nothing asks which language a name is in, only which comes first)
            families: self.families.iter().map(|name| (name.clone(), Language::English_UnitedStates)).collect(),
            post_script_name: self.name.clone(),
            style: STYLES.get(usize::from(self.style)).copied().unwrap_or_default(),
            weight: Weight(self.weight),
            stretch: STRETCHES.get(usize::from(self.stretch).wrapping_sub(1)).copied().unwrap_or_default(),
            monospaced: self.monospaced,
        }
    }
}

fn changed(path: &Path) -> Option<Changed> {
    let data = fs::metadata(path).ok()?;
    Some((data.ctime(), data.ctime_nsec()))
}

/// The font files in a folder, in the order [`Database::load_fonts_dir`] comes across them.
#[derive(Default)]
struct Walk {
    seen: HashSet<PathBuf>,
    folders: Vec<(PathBuf, Option<Changed>)>,
    links: Vec<(PathBuf, Option<PathBuf>)>,
    files: Vec<PathBuf>,
}

impl Walk {
    fn enter(&mut self, folder: &Path) {
        // (before looking inside, so a change made meanwhile is noticed next time)
        self.folders.push((folder.into(), changed(folder)));
        let Ok(entries) = fs::read_dir(folder) else { return };
        for entry in entries.flatten() {
            let Some((path, kind)) = self.resolve(&entry) else { continue };
            if kind.is_dir() {
                self.enter(&path);
            } else if kind.is_file() && matches!(path.extension().and_then(|e| e.to_str()), Some("ttf" | "ttc" | "TTF" | "TTC" | "otf" | "otc" | "OTF" | "OTC"))
            {
                self.files.push(path);
            }
        }
    }

    /// Follows a link, and leaves out what has been seen. Until the first link there is nothing that could come up twice.
    fn resolve(&mut self, entry: &DirEntry) -> Option<(PathBuf, FileType)> {
        let (path, kind) = (entry.path(), entry.file_type().ok()?);
        if !kind.is_symlink() {
            return (self.seen.is_empty() || self.seen.insert(path.clone())).then_some((path, kind));
        }
        let real = path.canonicalize().ok();
        self.links.push((path, real.clone()));
        let real = real?;
        let kind = fs::metadata(&real).ok()?.file_type();
        self.seen.insert(real.clone()).then_some((real, kind))
    }
}

fn read(path: &Path) -> File {
    let changed = changed(path);
    let mut db = Database::new();
    let _ = db.load_font_file(path);
    let faces = db.faces().map(|face| Face::new(face, weight_axis(&db, face.id))).collect();
    File { path: path.into(), changed, faces }
}

/// The folders the system keeps its fonts in, by the same rules as `fontdb`. The names behind “serif” and the like go into `db`.
fn roots(db: &mut Database) -> Vec<PathBuf> {
    let home = std::env::var("HOME").ok();
    let mut config = fontconfig_parser::FontConfig::default();
    if let Ok(file) = std::env::var("FONTCONFIG_FILE") {
        let _ = config.merge_config(Path::new(&file));
    } else {
        let own = std::env::var("XDG_CONFIG_HOME").map(PathBuf::from).ok().or_else(|| Some(Path::new(home.as_ref()?).join(".config")));
        if own.is_none_or(|own| config.merge_config(&own.join("fontconfig/fonts.conf")).is_err()) {
            let _ = config.merge_config(Path::new("/etc/fonts/local.conf"));
        }
        let _ = config.merge_config(Path::new("/etc/fonts/fonts.conf"));
    }
    for alias in &config.aliases {
        let Some(name) = alias.prefer.first().or(alias.accept.first()).or(alias.default.first()) else { continue };
        match alias.alias.to_lowercase().as_str() {
            "serif" => db.set_serif_family(name),
            "sans-serif" | "sans serif" => db.set_sans_serif_family(name),
            "monospace" => db.set_monospace_family(name),
            "cursive" => db.set_cursive_family(name),
            "fantasy" => db.set_fantasy_family(name),
            _ => {}
        }
    }
    let home = home.as_deref().map(Path::new);
    if config.dirs.is_empty() {
        let known = ["/usr/share/fonts/", "/usr/local/share/fonts/"].map(PathBuf::from);
        return known.into_iter().chain(home.iter().flat_map(|home| [home.join(".fonts"), home.join(".local/share/fonts")])).collect();
    }
    let folders = config.dirs.into_iter().map(|dir| dir.path);
    folders.filter_map(|path| if let Ok(rest) = path.strip_prefix("~") { Some(home?.join(rest)) } else { Some(path) }).collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::os::unix::fs::symlink;

    fn names(db: &Database) -> Vec<String> {
        db.faces()
            .map(|f| {
                format!(
                    "{:?} {} {:?} {} {:?} {:?} {:?} {}",
                    f.source,
                    f.index,
                    f.families.iter().map(|n| &n.0).collect::<Vec<_>>(),
                    f.post_script_name,
                    f.style,
                    f.weight,
                    f.stretch,
                    f.monospaced
                )
            })
            .collect()
    }

    /// Any font on this computer, to make copies of.
    fn some_fonts() -> Vec<PathBuf> {
        let mut walk = Walk::default();
        walk.enter(Path::new("/usr/share/fonts"));
        walk.files.sort_by_key(|f| (fs::metadata(f).map_or(u64::MAX, |m| m.len()), f.clone()));
        walk.files.dedup_by_key(|f| f.file_name().map(ToOwned::to_owned));
        walk.files.truncate(4);
        walk.files
    }

    fn folder(name: &str) -> PathBuf {
        let folder = std::env::temp_dir().join(format!("app-terminator-fonts-{}-{name}", std::process::id()));
        let _ = fs::remove_dir_all(&folder);
        fs::create_dir_all(folder.join("fonts")).unwrap();
        folder.canonicalize().unwrap()
    }

    #[test]
    fn the_list_is_the_one_the_library_makes() {
        let mut expected = Database::new();
        expected.load_system_fonts();
        let mut db = Database::new();
        let index = Index::build(roots(&mut db));
        let axes = index.fill(&mut db);
        assert_eq!(names(&db), names(&expected));
        let families = |db: &Database| {
            use cosmic_text::fontdb::Family::*;
            [Serif, SansSerif, Cursive, Fantasy, Monospace].map(|f| db.family_name(&f).to_owned())
        };
        assert_eq!(families(&db), families(&expected));
        for (ours, theirs) in db.faces().zip(expected.faces()) {
            assert_eq!(axes[&ours.id], weight_axis(&expected, theirs.id), "{ours:?}");
        }
        // Nothing is lost on the way to the disk and back.
        let text = serde_json::to_vec(&index).unwrap();
        assert_eq!(serde_json::from_slice::<Index>(&text).unwrap(), index);
    }

    #[test]
    fn links_are_followed_once() {
        let fonts = some_fonts();
        let [a, b, ..] = fonts.as_slice() else { return };
        let at = folder("links");
        let root = at.join("fonts");
        fs::create_dir_all(root.join("one/two")).unwrap();
        fs::create_dir_all(at.join("elsewhere")).unwrap();
        fs::copy(a, root.join("a.ttf")).unwrap();
        fs::copy(b, root.join("one/two/b.TTF")).unwrap();
        fs::copy(b, root.join("one/ignored.txt")).unwrap();
        fs::write(root.join("broken.otf"), "not a font").unwrap();
        fs::copy(b, at.join("elsewhere/c.otf")).unwrap();
        symlink(at.join("elsewhere"), root.join("folder")).unwrap();
        symlink(at.join("elsewhere/c.otf"), root.join("again.otf")).unwrap();
        symlink(root.join("one"), root.join("loop")).unwrap();
        symlink("nowhere.ttf", root.join("dead.ttf")).unwrap();
        let mut expected = Database::new();
        expected.load_fonts_dir(&root);
        let mut db = Database::new();
        Index::build(vec![root]).fill(&mut db);
        assert_eq!(names(&db), names(&expected));
        fs::remove_dir_all(at).unwrap();
    }

    #[test]
    fn a_change_is_noticed() {
        let fonts = some_fonts();
        let [a, b, c, ..] = fonts.as_slice() else { return };
        let at = folder("changes");
        let (root, saved) = (at.join("fonts"), at.join("cache/fonts.json"));
        let absent = at.join("absent");
        let roots = vec![root.clone(), absent.clone()];
        fs::create_dir(root.join("sub")).unwrap();
        fs::copy(a, root.join("a.ttf")).unwrap();
        fs::copy(b, at.join("b.ttf")).unwrap();
        fs::copy(b, at.join("c.ttf")).unwrap();
        symlink(at.join("b.ttf"), root.join("link.ttf")).unwrap();

        let index = Index::build(roots.clone());
        assert_eq!(index.files.len(), 2);
        // It is too fresh to be trusted.
        index.save(&saved);
        assert!(!saved.exists());
        std::thread::sleep(Duration::from_secs(3));
        index.save(&saved);
        assert_eq!(Index::read(&saved).as_ref(), Some(&index));
        assert_eq!(fs::read_dir(at.join("cache")).unwrap().count(), 1);
        assert!(index.is_current(&roots) && index.files_are_current());
        assert!(!index.is_current(&roots[..1]));
        assert!(!Index { format: 0, ..Index::build(roots.clone()) }.is_current(&roots));

        let changed_by = |change: &dyn Fn()| {
            let index = Index::build(roots.clone());
            assert!(index.is_current(&roots));
            std::thread::sleep(Duration::from_millis(20));
            change();
            !index.is_current(&roots)
        };
        assert!(changed_by(&|| assert!(fs::copy(c, root.join("sub/new.ttf")).is_ok())));
        assert!(changed_by(&|| fs::remove_file(root.join("a.ttf")).unwrap()));
        assert!(changed_by(&|| fs::create_dir(&absent).unwrap()));
        // Where a link leads can change without its folder knowing.
        fs::create_dir(at.join("way")).unwrap();
        symlink(at.join("b.ttf"), at.join("way/on.ttf")).unwrap();
        symlink(at.join("way/on.ttf"), root.join("far.ttf")).unwrap();
        assert!(changed_by(&|| {
            fs::remove_file(at.join("way/on.ttf")).unwrap();
            symlink(at.join("c.ttf"), at.join("way/on.ttf")).unwrap();
        }));
        // Written over in place: the folder looks the same, the file does not.
        let index = Index::build(roots.clone());
        std::thread::sleep(Duration::from_millis(20));
        fs::write(at.join("b.ttf"), fs::read(c).unwrap()).unwrap();
        assert!(index.is_current(&roots) && !index.files_are_current());
        fs::remove_dir_all(at).unwrap();
    }

    #[test]
    fn a_damaged_list_is_not_used() {
        let fonts = some_fonts();
        let [a, ..] = fonts.as_slice() else { return };
        let at = folder("damaged");
        let (root, saved) = (at.join("fonts"), at.join("fonts.json"));
        fs::copy(a, root.join("a.ttf")).unwrap();
        for text in ["", "{", "[]", r#"{"format":1}"#] {
            fs::write(&saved, text).unwrap();
            let mut db = Database::new();
            load_from(&mut db, |_| vec![root.clone()], &saved).1.join().unwrap();
            assert!(!db.is_empty());
        }
        fs::remove_dir_all(at).unwrap();
    }
}
