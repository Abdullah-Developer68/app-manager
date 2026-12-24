//! Gets the graphics driver going before anything else, because it takes the longest.
//!
//! A computer has drivers for chips of every make, and looking for a graphics chip loads them all. With one chip, whose make is known, the
//! others are left alone.

use std::{os::unix::process::CommandExt, path::Path};

/// How Vulkan is told which drivers to load.
const SELECT: &str = "VK_LOADER_DRIVERS_SELECT";
/// Ways the user may have done that already, or chosen a chip.
const CHOSEN: &[&str] = &[SELECT, "VK_LOADER_DRIVERS_DISABLE", "VK_DRIVER_FILES", "VK_ICD_FILENAMES", "GPUI_DEVICE_ID", ALL];
/// Set when the driver alone was not enough.
const ALL: &str = "APP_MANAGER_ALL_DRIVERS";

/// To be called before there is a second thread.
pub fn choose_drivers() {
    if CHOSEN.iter().all(|name| std::env::var_os(name).is_none())
        && let Some(drivers) = only_drivers(Path::new("/sys/class/drm"))
    {
        // Safety: nothing else runs yet that could read them.
        unsafe {
            std::env::set_var(SELECT, drivers);
            // (it asks the display server which of several chips to use)
            std::env::set_var("NODEVICE_SELECT", "1");
        }
    }
}

/// Begins to make what the window will be drawn with, and calls `done` when it is there.
pub fn prepare(done: impl FnOnce() + Send + 'static) {
    gpui_renderer_wgpu::prepare(give_up, done);
}

/// The names of the Vulkan drivers for the one graphics chip of this computer.
fn only_drivers(drm: &Path) -> Option<&'static str> {
    let entries = std::fs::read_dir(drm).ok()?.flatten();
    let mut chips = entries.filter(|e| e.file_name().to_string_lossy().starts_with("renderD"));
    let chip = chips.next().filter(|_| chips.next().is_none())?;
    let device = chip.path().join("device");
    match device.join("driver").canonicalize().ok()?.file_name()?.to_str()? {
        "i915" | "xe" => {
            let id = std::fs::read_to_string(device.join("device")).unwrap_or_default();
            Some(if is_recent_intel(id.trim()) { "*intel_icd*" } else { "*intel*" })
        }
        "amdgpu" | "radeon" => Some("*radeon*,*amd*"),
        "nvidia" => Some("*nvidia*"),
        _ => None,
    }
}

/// Up to Broadwell, of 2015, they have another driver than those that came later. Which of the two it is shows in how the numbers begin.
fn is_recent_intel(id: &str) -> bool {
    let number = id.strip_prefix("0x").and_then(|id| u16::from_str_radix(id, 16).ok());
    number.is_some_and(|number| !matches!(number >> 8, 0x01 | 0x04 | 0x0a | 0x0c | 0x0d | 0x0f | 0x16 | 0x22))
}

/// There is no window.
pub fn give_up(error: anyhow::Error) -> ! {
    start_over_with_every_driver();
    eprintln!("The window could not be opened: {error:#}");
    std::process::exit(1);
}

/// The window could not be opened with that one driver. There are others that need no graphics chip at all.
fn start_over_with_every_driver() {
    if std::env::var_os(ALL).is_some() || std::env::var_os("NODEVICE_SELECT").is_none() {
        return;
    }
    let Ok(program) = std::env::current_exe() else { return };
    let mut again = std::process::Command::new(program);
    let error = again.args(std::env::args_os().skip(1)).env(ALL, "1").env_remove(SELECT).env_remove("NODEVICE_SELECT").exec();
    eprintln!("Starting again did not work: {error}");
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{fs, os::unix::fs::symlink};

    #[test]
    fn other_makes_are_left_out_only_when_there_is_one_known_chip() {
        let dir = std::env::temp_dir().join(format!("app-manager-drm-{}", std::process::id()));
        let chip = |name: &str, driver: &str| {
            fs::create_dir_all(dir.join(name).join("device")).unwrap();
            fs::create_dir_all(dir.join("drivers").join(driver)).unwrap();
            symlink(dir.join("drivers").join(driver), dir.join(name).join("device/driver")).unwrap();
        };
        assert_eq!(only_drivers(&dir), None, "no such folder");
        chip("renderD128", "i915");
        fs::create_dir_all(dir.join("card1")).unwrap();
        assert_eq!(only_drivers(&dir), Some("*intel*"), "of which age is not known");
        for (id, drivers) in [("0x46a8\n", "*intel_icd*"), ("0x1912\n", "*intel_icd*"), ("0x1616\n", "*intel*"), ("0x0416\n", "*intel*"), ("", "*intel*")] {
            fs::write(dir.join("renderD128/device/device"), id).unwrap();
            assert_eq!(only_drivers(&dir), Some(drivers), "{id}");
        }
        chip("renderD129", "nvidia");
        assert_eq!(only_drivers(&dir), None, "two chips");
        fs::remove_dir_all(dir.join("renderD128")).unwrap();
        fs::remove_dir_all(dir.join("renderD129")).unwrap();
        chip("renderD128", "vc4");
        assert_eq!(only_drivers(&dir), None, "an unknown one");
        fs::remove_dir_all(&dir).unwrap();
    }
}
