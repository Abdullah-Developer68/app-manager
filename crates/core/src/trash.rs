//! Everything taken from the home folder goes to the Trash, so a wrong choice can be undone from Files.

use anyhow::{Context as _, Result, bail};
use std::{path::Path, process::Command};

pub fn trash(path: &Path) -> Result<()> {
    if !path.is_absolute() {
        bail!("{} is not a full path", path.display());
    }
    let out = Command::new("gio").arg("trash").arg("--").arg(path).output().context("running gio")?;
    if !out.status.success() {
        // `gio: file:///a/b: Unable to trash file /a/b: Permission denied`: the caller says which file it was.
        let error = String::from_utf8_lossy(&out.stderr).trim().to_owned();
        bail!("{}", error.rsplit(": ").next().unwrap_or(&error));
    }
    if std::fs::symlink_metadata(path).is_ok() {
        bail!("{} is still there", path.display());
    }
    Ok(())
}
