//! Free space of the disposable save root. Large and fixed so quota and
//! disk checks never interfere with the read path under test. Newer port
//! revisions return an option (unknown free space); delivery.py enables the
//! `free-option` feature when the copied module expects that.
use std::path::Path;

const FREE: u64 = 1 << 40;

#[cfg(not(feature = "free-option"))]
pub(crate) fn disk_free(_: &Path) -> u64 {
    FREE
}

#[cfg(feature = "free-option")]
pub(crate) fn disk_free(_: &Path) -> Option<u64> {
    Some(FREE)
}
