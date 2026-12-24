//! What the list of applications needs to know from dpkg. Working it out takes reading every list of files dpkg has, so it is kept until
//! dpkg changes something.

use crate::{
    deb::{self, Database, Mentions},
    env::Env,
    kept::{self, Names, Quick, State},
    side_by_side,
};
use serde::{Deserialize, Serialize};
use std::{
    collections::{BTreeSet, HashMap},
    path::{Path, PathBuf},
};

const KEPT: &str = "debian-packages";

#[derive(Serialize, Deserialize)]
pub struct Installed {
    /// The launchers and programs that were asked about, and the installed package each belongs to, if there is one.
    owners: HashMap<PathBuf, Option<String>, Quick>,
    /// Those packages, and the `commands`.
    facts: Names<Facts>,
    /// Packages the user added to have their programs on the command line. Other packages asked for may be among them.
    pub commands: Vec<String>,
}

#[derive(Serialize, Deserialize)]
pub struct Facts {
    pub summary: String,
    pub version: String,
    pub size: u64,
    pub changed: Option<u64>,
    /// Why it must not be removed.
    pub locked: Option<String>,
}

/// dpkg's own files, read.
pub struct Files {
    db: Database,
    commands: Vec<String>,
    lists: Vec<(String, PathBuf)>,
}

impl Files {
    pub fn read(env: &Env) -> Self {
        std::thread::scope(|s| {
            let lists = s.spawn(|| deb::lists(&env.dpkg));
            let first = s.spawn(|| deb::first_installation(env));
            let db = Database::load(&env.dpkg).unwrap_or_default();
            db.link();
            let commands = deb::user_commands(&db, &env.dpkg, first.join().unwrap_or_default().as_deref());
            Self { db, commands, lists: lists.join().unwrap_or_default() }
        })
    }
}

impl Installed {
    /// What was kept, if it still holds.
    pub fn kept(env: &Env) -> Option<Self> {
        serde_json::from_str(&kept::read(env, KEPT, &state(env))?).ok()
    }

    /// Whether it has an answer for all of these.
    pub fn knows(&self, paths: &[PathBuf]) -> bool {
        paths.iter().all(|path| self.owners.contains_key(path))
    }

    pub fn new(env: &Env, state: &State, files: Files, paths: &[PathBuf]) -> Self {
        let Files { db, commands, lists } = files;
        let mentions = Mentions::find(lists, paths);
        let mut found = db.owners_among(&env.dpkg, &mentions).unwrap_or_else(|| deb::owners(paths));
        found.retain(|_, package| db.packages.contains_key(package));
        let names: Vec<&String> = found.values().chain(&commands).collect::<BTreeSet<_>>().into_iter().collect();
        let facts = side_by_side(&names, |name| (name.to_string(), Facts::new(env, &db, name)));
        let owners = paths.iter().map(|path| (path.clone(), found.get(path).cloned())).collect();
        let this = Self { owners, facts: facts.into_iter().collect(), commands };
        if let Ok(text) = serde_json::to_vec(&this) {
            kept::write(env, KEPT, state, &[&text]);
        }
        this
    }

    /// The installed package `path` belongs to.
    pub fn owner(&self, path: &Path) -> Option<&String> {
        let get = |path: &Path| self.owners.get(path)?.as_ref();
        get(path).or_else(|| get(&twin(path)?))
    }

    pub fn facts(&self, package: &str) -> &Facts {
        &self.facts[package]
    }
}

impl Facts {
    fn new(env: &Env, db: &Database, package: &str) -> Self {
        let p = &db.packages[package];
        Self {
            summary: p.summary.clone(),
            version: p.version.clone(),
            size: if p.size > 0 { p.size } else { deb::measure(&env.dpkg, package) },
            changed: deb::changed(&env.dpkg, package),
            locked: db.refusal(package, &db.removal_closure(package)),
        }
    }
}

/// Since the merge of /bin into /usr/bin, packages may list either.
pub fn twin(path: &Path) -> Option<PathBuf> {
    Some(Path::new("/").join(path.strip_prefix("/usr").ok()?))
}

/// Everything dpkg does shows here: it puts each file in the place of the one before.
pub fn state(env: &Env) -> State {
    let [status, info, diversions] = ["status", "info", "diversions"].map(|name| env.dpkg.join(name));
    State::of([status, info, diversions, env.dpkg.with_file_name("apt").join("extended_states"), deb::FIRST_INSTALLATION.into()])
}
