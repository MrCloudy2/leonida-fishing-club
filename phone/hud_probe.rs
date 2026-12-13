// Debug-only, passive observation of the existing phone renderer's shared UI callbacks.
// Drop bursts instead of stalling gameplay. No UI mutation and no captured strings.
use std::io::{BufWriter, Write};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{
    OnceLock,
    mpsc::{SyncSender, sync_channel},
};
use std::time::{SystemTime, UNIX_EPOCH};

type Sample = (u128, &'static str, u32, u32, u32);
static TX: OnceLock<SyncSender<Sample>> = OnceLock::new();
static DROPPED: AtomicUsize = AtomicUsize::new(0);

pub(super) fn observe(kind: &'static str, a: u32, b: u32, c: u32) {
    if let Some(tx) = TX.get() {
        let ms = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_millis();
        if tx.try_send((ms, kind, a, b, c)).is_err() {
            DROPPED.fetch_add(1, Ordering::Relaxed);
        }
    }
}

pub(super) fn start() {
    let dir = crate::home().join("mods/scripts/Club");
    if !dir.join("hud-probe.on").is_file() {
        return;
    }
    let (tx, rx) = sync_channel::<Sample>(2048);
    let Ok(file) = std::fs::File::create(dir.join("hud-probe.log")) else {
        return;
    };
    let worker = std::thread::Builder::new()
        .name("club-hud-log".into())
        .spawn(move || {
            let mut out = BufWriter::new(file);
            let mut left = 120_000usize;
            while left > 0 {
                std::thread::sleep(std::time::Duration::from_millis(150));
                let dropped = DROPPED.swap(0, Ordering::Relaxed);
                if dropped > 0 {
                    let _ = writeln!(out, "dropped {dropped}");
                }
                for (ms, kind, a, b, c) in rx.try_iter().take(2048.min(left)) {
                    if writeln!(out, "{ms} {kind} {a:08x} {b:08x} {c:08x}").is_err() {
                        return;
                    }
                    left -= 1;
                }
                if out.flush().is_err() {
                    return;
                }
            }
            let _ = writeln!(out, "limit reached");
        });
    if worker.is_ok() {
        let _ = TX.set(tx);
    }
}
