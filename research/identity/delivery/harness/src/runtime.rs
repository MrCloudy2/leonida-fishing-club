//! The title's save root: a disposable directory named by the driver.
use std::path::PathBuf;

pub struct Title;

pub fn title() -> Title {
    Title
}

impl Title {
    pub fn saves(&self) -> PathBuf {
        std::env::var_os("LFC_S06_SAVES").map(PathBuf::from).unwrap_or_default()
    }
}
