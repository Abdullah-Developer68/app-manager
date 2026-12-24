//! The applications' icons, drawn once at the size they are shown at. Drawing them all takes longer than anything else about the list, so
//! the drawn ones are kept in `~/.cache/app-manager` too.

use crate::{app::ICON_PIXELS, glass, ui::Picture};
use app_manager_core::{
    env::Env,
    kept::{self, State},
};
use gpui::{RenderImage, SvgRenderer};
use image::{Frame, RgbaImage};
use std::{
    collections::{HashMap, HashSet},
    fs::File,
    io::{BufReader, Read},
    path::PathBuf,
    sync::Arc,
};

const KEPT: &str = "icons";

/// The icons of `wanted`, by application. Shared between threads, because some take a while to draw.
pub fn draw(wanted: &[(String, PathBuf)], svg: &SvgRenderer) -> HashMap<String, Picture> {
    let threads = std::thread::available_parallelism().map_or(2, |n| n.get().min(6));
    let part =
        |start: usize| wanted.iter().skip(start).step_by(threads).filter_map(|(key, path)| Some((key.clone(), glass::small_icon(path, ICON_PIXELS, svg)?)));
    std::thread::scope(|scope| {
        let parts: Vec<_> = (0..threads).map(|start| scope.spawn(move || part(start).collect::<Vec<_>>())).collect();
        parts.into_iter().flat_map(|p| p.join().unwrap_or_default()).collect()
    })
}

/// The same for all applications there are, from what was kept as far as the files have not changed. What is new is kept from now on.
pub fn draw_all(env: &Env, wanted: &[(String, PathBuf)], svg: &SvgRenderer) -> HashMap<String, Picture> {
    // An icon goes by its file and how that looks.
    let named: Vec<(String, State)> = wanted.iter().map(|(_, path)| State::of([path])).zip(wanted).map(|(s, (_, path))| (name(path, &s), s)).collect();
    let mut known: HashMap<String, Option<Picture>> = open(env).map(read).unwrap_or_default();
    // (two applications may share an icon)
    let mut seen = HashSet::new();
    let missing = wanted.iter().zip(&named).filter(|(_, (name, _))| !known.contains_key(name) && seen.insert(name));
    let missing: Vec<_> = missing.map(|((_, path), (name, _))| (name.clone(), path.clone())).collect();
    if !missing.is_empty() {
        let mut drawn = draw(&missing, svg);
        // (one that shows nothing is remembered as that)
        known.extend(missing.into_iter().map(|(name, _)| (name.clone(), drawn.remove(&name))));
        write(env, &named, &known);
    }
    wanted.iter().zip(&named).filter_map(|((key, _), (name, _))| Some((key.clone(), known.get(name)?.clone()?))).collect()
}

fn name(path: &std::path::Path, state: &State) -> String {
    format!("{} {state}", path.display())
}

/// They all depend on how icons are drawn, and nothing else.
fn all() -> State {
    State::default().and(ICON_PIXELS.to_string())
}

fn open(env: &Env) -> Option<File> {
    kept::open(env, KEPT, &all())
}

/// Each is its name, its width and height, and its pixels; the numbers and the length of the name take four bytes each.
fn read(file: File) -> HashMap<String, Option<Picture>> {
    let mut file = BufReader::new(file);
    let mut next = || {
        let mut head = [0; 12];
        file.read_exact(&mut head).ok()?;
        let [length, width, height] = std::array::from_fn(|i| u32::from_le_bytes(std::array::from_fn(|b| head[i * 4 + b])));
        if length > 1 << 16 || width > ICON_PIXELS || height > ICON_PIXELS {
            return None;
        }
        let mut name = vec![0; length as usize];
        let mut pixels = vec![0; (width * height * 4) as usize];
        file.read_exact(&mut name).ok()?;
        file.read_exact(&mut pixels).ok()?;
        let picture = (!pixels.is_empty()).then(|| RgbaImage::from_raw(width, height, pixels)).flatten();
        Some((String::from_utf8(name).ok()?, picture.map(|p| Arc::new(RenderImage::new(vec![Frame::new(p)])))))
    };
    std::iter::from_fn(&mut next).collect()
}

fn write(env: &Env, named: &[(String, State)], known: &HashMap<String, Option<Picture>>) {
    let mut heads = Vec::new();
    let mut seen = HashSet::new();
    for (name, _) in named.iter().filter(|(name, state)| state.settled() && seen.insert(name)) {
        let Some(picture) = known.get(name) else { continue };
        let size = picture.as_ref().map_or_else(Default::default, |p| p.size(0));
        let numbers = [name.len() as u32, size.width.0 as u32, size.height.0 as u32];
        let head: Vec<u8> = numbers.iter().flat_map(|n| n.to_le_bytes()).chain(name.bytes()).collect();
        heads.push((head, picture.as_ref().and_then(|p| p.as_bytes(0)).unwrap_or_default()));
    }
    let parts: Vec<&[u8]> = heads.iter().flat_map(|(head, pixels)| [head.as_slice(), pixels]).collect();
    kept::write(env, KEPT, &all(), &parts);
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{fs, time::Duration};

    #[test]
    fn kept_icons_are_the_drawn_ones_until_their_files_change() {
        let home = std::env::temp_dir().join(format!("app-manager-kept-icons-{}", std::process::id()));
        fs::create_dir_all(&home).unwrap();
        let env = Env::at(&home);
        let svg = SvgRenderer::new(Arc::new(()));
        let file = |name: &str, body: &str| {
            let path = home.join(name);
            fs::write(&path, format!(r#"<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64">{body}</svg>"#)).unwrap();
            path
        };
        let square = |color: &str| format!(r#"<rect width="64" height="64" fill="{color}"/>"#);
        let wanted = [("a", file("a.svg", &square("red"))), ("b", file("b.svg", "")), ("c", home.join("none.png")), ("d", home.join("a.svg"))];
        let wanted = wanted.map(|(key, path)| (key.to_owned(), path));
        let first = |pictures: &HashMap<String, Picture>, key: &str| pictures[key].as_bytes(0).unwrap()[..4].to_vec();
        let drawn = draw_all(&env, &wanted, &svg);
        assert_eq!(drawn.len(), 2);
        assert_eq!(first(&drawn, "a"), [0, 0, 255, 255]);
        assert!(open(&env).map(read).unwrap_or_default().values().flatten().next().is_none(), "files this new are not relied on");
        std::thread::sleep(Duration::from_millis(2100));
        draw_all(&env, &wanted, &svg);
        let known = read(open(&env).unwrap());
        assert_eq!((known.len(), known.values().flatten().count()), (3, 1), "one is shared, and two show nothing");
        let again = draw_all(&env, &wanted, &svg);
        assert_eq!((again.len(), first(&again, "d")), (2, first(&drawn, "a")));
        file("a.svg", &square("blue"));
        assert_eq!(first(&draw_all(&env, &wanted, &svg), "a"), [255, 0, 0, 255]);
        // Half a file is as good as none.
        let kept = env.cache.join("app-manager").join(KEPT);
        let bytes = fs::read(&kept).unwrap();
        fs::write(&kept, &bytes[..bytes.len() / 2]).unwrap();
        assert_eq!(draw_all(&env, &wanted, &svg).len(), 2);
        fs::remove_dir_all(&home).unwrap();
    }
}
