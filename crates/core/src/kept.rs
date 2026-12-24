//! Answers that take long to find, kept in `~/.cache/app-manager` for as long as nothing they depend on has changed.

use crate::env::Env;
use std::{
    collections::HashMap,
    fmt, fs,
    hash::{BuildHasherDefault, Hasher},
    io::{Read, Write},
    os::unix::fs::MetadataExt,
    path::Path,
    time::{SystemTime, UNIX_EPOCH},
};

/// How the files an answer comes from look right now. Every way of changing one shows in it, and nothing can hide that: the time a file
/// or folder last changed in any way is set by the system alone.
#[derive(Clone, Debug, PartialEq)]
pub struct State {
    text: String,
    /// Nothing changed in the last moments. Something that did may do so again without its time moving on.
    settled: bool,
}

/// The state of nothing at all.
impl Default for State {
    fn default() -> Self {
        Self { text: String::new(), settled: true }
    }
}

impl fmt::Display for State {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        self.text.fmt(f)
    }
}

impl State {
    /// The state of these files or folders, any of which may be missing.
    pub fn of<P: AsRef<Path>>(paths: impl IntoIterator<Item = P>) -> Self {
        let now = SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |t| t.as_secs() as i64);
        let mut state = Self::default();
        for path in paths {
            match fs::metadata(path) {
                Ok(data) => {
                    state.settled &= data.ctime() < now - 1;
                    state.text += &format!("{:x}.{:x}.{:x}.{:x} ", data.ctime(), data.ctime_nsec(), data.size(), data.ino());
                }
                Err(_) => state.text += "- ",
            }
        }
        state
    }

    pub fn settled(&self) -> bool {
        self.settled
    }

    /// Something else the answer depends on.
    pub fn and(mut self, what: impl AsRef<str>) -> Self {
        // (the state is one line)
        self.text += &what.as_ref().replace('\n', " ");
        self.text.push(' ');
        self
    }
}

/// What `find` says, or said when things were in this `state` before. Without an answer nothing is kept.
pub fn kept(env: &Env, name: &str, state: &State, find: impl FnOnce() -> Option<String>) -> Option<String> {
    read(env, name, state).or_else(|| {
        let found = find()?;
        write(env, name, state, &[found.as_bytes()]);
        Some(found)
    })
}

/// What was written when things were in this `state`.
pub fn read(env: &Env, name: &str, state: &State) -> Option<String> {
    let mut text = String::new();
    open(env, name, state)?.read_to_string(&mut text).ok()?;
    Some(text)
}

/// The same as a file to read on from.
pub fn open(env: &Env, name: &str, state: &State) -> Option<fs::File> {
    let mut file = fs::File::open(env.cache.join("app-manager").join(name)).ok()?;
    let wanted = head(state).into_bytes();
    let mut found = vec![0; wanted.len()];
    file.read_exact(&mut found).ok()?;
    (found == wanted).then_some(file)
}

pub fn write(env: &Env, name: &str, state: &State, answer: &[&[u8]]) {
    if state.settled {
        let head = head(state);
        put(&env.cache.join("app-manager").join(name), &[&[head.as_bytes()], answer].concat());
    }
}

/// (another version may ask, or write, in another way)
fn head(state: &State) -> String {
    format!("{} {}\n", env!("CARGO_PKG_VERSION"), state.text)
}

/// Writes a file in the cache. It is written beside it and moved into place, so nobody ever reads half of it. Without it the next start is
/// only slower, so nothing is said when it does not work.
pub fn put(file: &Path, parts: &[&[u8]]) {
    let beside = file.with_extension(format!("{}.tmp", std::process::id()));
    let write = || {
        fs::create_dir_all(file.parent().unwrap_or(Path::new("/")))?;
        let mut out = fs::File::create(&beside)?;
        parts.iter().try_for_each(|part| out.write_all(part))?;
        fs::rename(&beside, file)
    };
    if write().is_err() {
        let _ = fs::remove_file(&beside);
    }
}

/// A map from the names of packages and files. The usual one guards against names chosen to make it slow, which takes longer than
/// everything else about it.
pub type Names<V> = HashMap<String, V, Quick>;
pub type Quick = BuildHasherDefault<Hash>;

/// The hash the Rust compiler uses for its own names.
#[derive(Default)]
pub struct Hash(u64);

impl Hash {
    fn add(&mut self, word: u64) {
        self.0 = (self.0.rotate_left(5) ^ word).wrapping_mul(0x517c_c1b7_2722_0a95);
    }
}

impl Hasher for Hash {
    fn write(&mut self, bytes: &[u8]) {
        let (words, rest) = bytes.as_chunks();
        words.iter().for_each(|word| self.add(u64::from_le_bytes(*word)));
        if !rest.is_empty() {
            let mut last = [0; 8];
            last[..rest.len()].copy_from_slice(rest);
            self.add(u64::from_le_bytes(last));
        }
    }

    fn write_u8(&mut self, byte: u8) {
        self.add(byte.into());
    }

    fn write_usize(&mut self, number: usize) {
        self.add(number as u64);
    }

    fn finish(&self) -> u64 {
        // (a map goes by the lowest bits, and the highest are the best mixed)
        self.0.rotate_left(26)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testing::TempHome;
    use std::time::Duration;

    #[test]
    fn an_answer_is_kept_until_something_changes() {
        let home = TempHome::new("kept");
        let file = home.file("source", b"1");
        let ask = |state: &State, answer: &str| kept(&home.env, "answer", state, || Some(answer.to_owned())).unwrap();
        let state = || State { settled: true, ..State::of([&file]) };
        let first = state();
        assert_eq!(ask(&first, "one\ntwo"), "one\ntwo");
        assert_eq!(ask(&state(), "other"), "one\ntwo", "nothing changed");
        assert_eq!(ask(&state().and("light"), "other"), "other", "asked differently");
        std::thread::sleep(Duration::from_millis(20));
        home.file("source", b"2");
        assert_ne!(state(), first);
        assert_eq!(ask(&state(), "new"), "new");
        std::fs::remove_file(&file).unwrap();
        assert_eq!(ask(&state(), "gone"), "gone");
        assert!(kept(&home.env, "nothing", &state(), || None).is_none());
        assert!(!home.env.cache.join("app-manager/nothing").exists());
    }

    #[test]
    fn what_changed_a_moment_ago_is_not_relied_on() {
        let home = TempHome::new("unsettled");
        let file = home.file("source", b"1");
        let state = State::of([&file]);
        assert!(!state.settled);
        assert_eq!(kept(&home.env, "answer", &state, || Some("one".into())).unwrap(), "one");
        assert_eq!(kept(&home.env, "answer", &state, || Some("two".into())).unwrap(), "two");
        assert!(State::of(["/usr", "/nonexistent"]).settled);
    }
}
