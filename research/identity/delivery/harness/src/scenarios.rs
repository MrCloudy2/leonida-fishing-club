//! Synthetic title behaviour around the real port read path.
//!
//! Port records come from the probe wrapping the unmodified port modules.
//! Title records and world hints are simulations (`sim: true`): no game
//! runs here, and delivery never stands in for activation. Each scenario
//! returns facts: what the port actually did, plus `truth`, the request
//! whose delivered bytes the simulated title really applied (0 for none).
use std::ffi::{CString, c_char, c_void};
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};

use crate::modules::xasync::{self, AsyncBlock, E_ABORT, E_PENDING, Queue};
use crate::modules::xgameruntime::{HRESULT, Object};
use crate::modules::xgamesave;
use crate::probe::{Carrier, ENTRY, Port, STORY, V, parse};
use crate::sha256;

pub type Facts = Vec<(String, V)>;

fn fact(f: &mut Facts, k: &str, v: V) {
    f.push((k.to_owned(), v));
}
fn hr_name(hr: HRESULT) -> String {
    match hr {
        0 => "S_OK".into(),
        xasync::E_PENDING => "E_PENDING".into(),
        xasync::E_ABORT => "E_ABORT".into(),
        xasync::E_INVALIDARG => "E_INVALIDARG".into(),
        xasync::E_ILLEGAL_METHOD_CALL => "E_ILLEGAL_METHOD_CALL".into(),
        xasync::E_NOT_SUFFICIENT_BUFFER => "E_NOT_SUFFICIENT_BUFFER".into(),
        xgamesave::BUFFER_TOO_SMALL => "BUFFER_TOO_SMALL".into(),
        xgamesave::BLOB_NOT_FOUND => "BLOB_NOT_FOUND".into(),
        other => format!("0x{:08X}", other as u32),
    }
}

// Unprobed setup slots of the game-save object (initialize and write).
type This = *const Object;
type InitAsync = extern "system" fn(This, *const c_void, *const c_char, bool, *mut AsyncBlock) -> HRESULT;
type InitResult = extern "system" fn(This, *mut AsyncBlock, *mut *mut c_void) -> HRESULT;
type CreateContainer = extern "system" fn(This, *const c_void, *const c_char, *mut *mut c_void) -> HRESULT;
type CloseHandle = extern "system" fn(This, *mut c_void);
type CreateUpdate = extern "system" fn(This, *const c_void, *const c_char, *mut *mut c_void) -> HRESULT;
type WriteBlob = extern "system" fn(This, *mut c_void, *const c_char, *const u8, usize) -> HRESULT;
type SubmitAsync = extern "system" fn(This, *const c_void, *mut AsyncBlock) -> HRESULT;
type SubmitResult = extern "system" fn(This, *mut AsyncBlock) -> HRESULT;

fn f<T: Copy>(offset: usize) -> T {
    let p = xgamesave::OBJECT.slot(offset / 8);
    // SAFETY: the slot at this offset has this signature.
    unsafe { std::mem::transmute_copy(&p) }
}

pub fn payload(slot: u64, generation: u64) -> Vec<u8> {
    format!("LFC-S06 synthetic story payload slot={slot} gen={generation};").repeat(16).into_bytes()
}

/// A heap async block at a stable address.
pub struct Block(Box<AsyncBlock>);

extern "system" fn note(block: *mut AsyncBlock) {
    // SAFETY: the context is a `Ctx` that outlives the call.
    let ctx = unsafe { &*(*block).context.cast::<Ctx>() };
    ctx.ran.store(true, Ordering::SeqCst);
    if !ctx.port.is_null() {
        // Thread-pool title: fetch inside the completion routine.
        // SAFETY: the scenario keeps the port and buffer alive until `done`.
        let port = unsafe { &*ctx.port };
        let (hr, count) = port.read_result(block, ctx.size, ctx.buf);
        ctx.count.store(count, Ordering::SeqCst);
        ctx.hr.store(hr as u32, Ordering::SeqCst);
        ctx.done.store(true, Ordering::SeqCst);
    }
}

pub struct Ctx {
    ran: AtomicBool,
    done: AtomicBool,
    hr: AtomicU32,
    count: AtomicU32,
    port: *const Port,
    buf: *mut u8,
    size: usize,
}

impl Ctx {
    fn new() -> Box<Ctx> {
        Box::new(Ctx {
            ran: AtomicBool::new(false),
            done: AtomicBool::new(false),
            hr: AtomicU32::new(0),
            count: AtomicU32::new(0),
            port: std::ptr::null(),
            buf: std::ptr::null_mut(),
            size: 0,
        })
    }
}

impl Block {
    pub fn new(queue: *const Queue, ctx: Option<&Ctx>) -> Block {
        Block(Box::new(AsyncBlock {
            queue,
            context: ctx.map_or(std::ptr::null_mut(), |c| (c as *const Ctx).cast_mut().cast()),
            callback: ctx.map(|_| note as extern "system" fn(*mut AsyncBlock)),
            internal: [0; 4],
        }))
    }
    pub fn ptr(&mut self) -> *mut AsyncBlock {
        &mut *self.0
    }
    /// What a title does before reusing a block: zero it, keep its routing.
    pub fn zero(&mut self) {
        self.0.internal = [0; 4];
    }
}

/// A title buffer (8-byte aligned).
pub struct Buf(Vec<u64>);
impl Buf {
    pub fn new(bytes: usize) -> Buf {
        Buf(vec![0; bytes.div_ceil(8)])
    }
    pub fn ptr(&mut self) -> *mut u8 {
        self.0.as_mut_ptr().cast()
    }
    pub fn len(&self) -> usize {
        self.0.len() * 8
    }
}

pub struct Env {
    pub port: Port,
    provider: *mut c_void,
}

fn wait(block: *mut AsyncBlock) -> HRESULT {
    xasync::XAsyncGetStatus(block, true)
}

pub fn queue(work: u32, completion: u32) -> *const Queue {
    let mut q = std::ptr::null();
    assert_eq!(xasync::XTaskQueueCreate(work, completion, &mut q), 0);
    q
}
pub const MANUAL: u32 = 0;
pub const THREAD_POOL: u32 = 1;
pub const IMMEDIATE: u32 = 3;

impl Env {
    pub fn new(port: Port) -> Env {
        let mut b = Block::new(std::ptr::null(), None);
        let init: InitAsync = f(0x20);
        let done: InitResult = f(0x28);
        assert_eq!(init(&xgamesave::OBJECT, std::ptr::null(), std::ptr::null(), false, b.ptr()), 0);
        assert_eq!(wait(b.ptr()), 0, "provider (LFC_S06_SAVES unset?)");
        let mut provider = std::ptr::null_mut();
        assert_eq!(done(&xgamesave::OBJECT, b.ptr(), &mut provider), 0);
        Env { port, provider }
    }

    /// Writes a synthetic container through the port's own update path.
    /// Writes are setup, not part of the read diagnostic.
    pub fn save(&self, slot: u64, blobs: &[(&str, &[u8])]) {
        let name = CString::new(format!("slot{slot}")).unwrap();
        let (create, close): (CreateContainer, CloseHandle) = (f(0x80), f(0x88));
        let (update, close_update): (CreateUpdate, CloseHandle) = (f(0xb8), f(0xc0));
        let (write, submit, result): (WriteBlob, SubmitAsync, SubmitResult) = (f(0xc8), f(0xe0), f(0xe8));
        let o = &xgamesave::OBJECT;
        let mut c = std::ptr::null_mut();
        assert_eq!(create(o, self.provider, name.as_ptr(), &mut c), 0);
        let mut u = std::ptr::null_mut();
        assert_eq!(update(o, c, std::ptr::null(), &mut u), 0);
        for (blob, data) in blobs {
            let n = CString::new(*blob).unwrap();
            assert_eq!(write(o, u, n.as_ptr(), data.as_ptr(), data.len()), 0);
        }
        let mut b = Block::new(std::ptr::null(), None);
        assert_eq!(submit(o, u, b.ptr()), 0);
        assert_eq!(wait(b.ptr()), 0);
        assert_eq!(result(o, b.ptr()), 0);
        close_update(o, u);
        close(o, c);
    }

    pub fn story(&self, slot: u64, generation: u64) {
        let p = payload(slot, generation);
        self.save(slot, &[("header", b"synthetic header"), (STORY, &p)]);
    }

    pub fn open(&self, slot: u64) -> *mut c_void {
        let (hr, c) = self.port.create_container(self.provider, &format!("slot{slot}"));
        assert_eq!(hr, 0);
        c
    }

    /// Simulated title: deserialize the story payload in `buf`, ask the
    /// carrier which request it came from, and report success only for a
    /// unique binding. Otherwise only a world hint is visible.
    pub fn apply(&self, slot: u64, buf: *const u8, count: u32, facts: &mut Facts, key: &str) -> Carrier {
        let p = parse(buf, count);
        let (data, _, digest) = p.story.expect("a story payload");
        let c = self.port.carrier(data, &digest);
        fact(facts, key, V::S(c.name().into()));
        match c {
            Carrier::Bound { req, .. } => self.report(req, slot, &digest, "success"),
            _ => self.port.hint("world_change"),
        }
        c
    }

    /// Simulated title outcome for a request it decided not to apply.
    pub fn report(&self, req: u64, slot: u64, digest: &str, branch: &str) {
        self.port.title("activate", vec![
            ("req", V::I(req)),
            ("slot", V::I(slot)),
            ("digest", V::S(digest.into())),
            ("branch", V::S(branch.into())),
            ("phase", V::S("post_deserialize".into())),
        ]);
    }

    /// Async read and fetch with a manual completion port.
    pub fn fetch(&self, block: &mut Block, buf: &mut Buf) -> (HRESULT, u32) {
        wait(block.ptr());
        self.port.read_result(block.ptr(), buf.len(), buf.ptr())
    }
}

fn digest_of(buf: &mut Buf, count: u32) -> String {
    parse(buf.ptr(), count).story.map(|s| s.2).unwrap_or_default()
}

pub const NAMES: &[&str] = &[
    "async_manual",
    "async_immediate",
    "async_threadpool_fetch_in_callback",
    "sync_read",
    "sync_retry_rereads",
    "async_retry_snapshot",
    "late_cancel",
    "cancel_after_fetch",
    "effective_cancel_substitute",
    "unfetched_block_reuse",
    "competing_unreported",
    "competing_discard_reported",
    "header_concurrent",
    "buffer_reuse_reported",
    "buffer_reuse_late_report",
    "buffer_reuse_identical_bytes",
    "title_copies_payload",
    "recycled_address_identical_bytes",
    "recycled_after_header_copy",
    "recycled_after_async_header_copy",
    "disjoint_header_copy",
    "failed_read",
    "double_fetch_and_block_reuse",
    "probe_disabled",
    "restart",
];

pub fn run(name: &str, env: &Env) -> Facts {
    let mut x = Facts::new();
    let x = &mut x;
    let slot = 3;
    let big = 4096;
    match name {
        "async_manual" | "probe_disabled" => {
            env.story(slot, 1);
            let c = env.open(slot);
            let q = queue(MANUAL, MANUAL);
            let ctx = Ctx::new();
            let mut b = Block::new(q, Some(&ctx));
            let hr = env.port.read_async(c, &[STORY], b.ptr());
            fact(x, "submit_hr", V::S(hr_name(hr)));
            fact(x, "status_at_submit_return", V::S(hr_name(xasync::XAsyncGetStatus(b.ptr(), false))));
            fact(x, "routine_before_dispatch", V::B(ctx.ran.load(Ordering::SeqCst)));
            xasync::XTaskQueueDispatch(q, 1, 0);
            fact(x, "routine_after_dispatch", V::B(ctx.ran.load(Ordering::SeqCst)));
            let mut size = 0;
            xasync::XAsyncGetResultSize(b.ptr(), &mut size);
            let mut buf = Buf::new(size);
            let (hr, count) = env.fetch(&mut b, &mut buf);
            fact(x, "result_hr", V::S(hr_name(hr)));
            fact(x, "count", V::I(count as u64));
            let d = digest_of(&mut buf, count);
            fact(x, "digest_matches_disk", V::B(d == sha256::hex(&payload(slot, 1))));
            if env.port.enabled() {
                env.apply(slot, buf.ptr(), count, x, "carrier");
            }
            fact(x, "truth", V::I(if env.port.enabled() { 1 } else { 0 }));
        }
        "async_immediate" => {
            env.story(slot, 1);
            let c = env.open(slot);
            let q = queue(IMMEDIATE, IMMEDIATE);
            let ctx = Ctx::new();
            let mut b = Block::new(q, Some(&ctx));
            env.port.read_async(c, &[STORY], b.ptr());
            fact(x, "routine_ran_inside_submit", V::B(ctx.ran.load(Ordering::SeqCst)));
            let mut buf = Buf::new(big);
            let (hr, count) = env.fetch(&mut b, &mut buf);
            fact(x, "result_hr", V::S(hr_name(hr)));
            env.apply(slot, buf.ptr(), count, x, "carrier");
            fact(x, "truth", V::I(1));
        }
        "async_threadpool_fetch_in_callback" => {
            env.story(slot, 1);
            let c = env.open(slot);
            let q = queue(THREAD_POOL, THREAD_POOL);
            let mut buf = Buf::new(big);
            let mut ctx = Ctx::new();
            ctx.port = &env.port;
            ctx.buf = buf.ptr();
            ctx.size = buf.len();
            let mut b = Block::new(q, Some(&ctx));
            env.port.read_async(c, &[STORY], b.ptr());
            while !ctx.done.load(Ordering::SeqCst) {
                std::thread::yield_now();
            }
            fact(x, "result_hr", V::S(hr_name(ctx.hr.load(Ordering::SeqCst) as i32)));
            env.apply(slot, buf.ptr(), ctx.count.load(Ordering::SeqCst), x, "carrier");
            fact(x, "truth", V::I(1));
        }
        "sync_read" => {
            env.story(slot, 1);
            let c = env.open(slot);
            let mut buf = Buf::new(big);
            let (hr, count) = env.port.read_blobs(c, &["header", STORY], buf.len(), buf.ptr());
            fact(x, "result_hr", V::S(hr_name(hr)));
            fact(x, "count", V::I(count as u64));
            // A hook that names only the buffer base proves nothing about
            // which blob it deserializes: never a match.
            let (data, _, digest) = parse(buf.ptr(), count).story.unwrap();
            fact(x, "base_is_not_payload", V::B(data != buf.ptr() as usize));
            fact(x, "carrier_at_base", V::S(env.port.carrier(buf.ptr() as usize, &digest).name().into()));
            env.apply(slot, buf.ptr(), count, x, "carrier");
            fact(x, "truth", V::I(1));
        }
        "sync_retry_rereads" => {
            env.story(slot, 1);
            let c = env.open(slot);
            let mut small = Buf::new(16);
            let (hr, _) = env.port.read_blobs(c, &[STORY], small.len(), small.ptr());
            fact(x, "first_hr", V::S(hr_name(hr)));
            fact(x, "small_buffer_untouched", V::B(small.0.iter().all(|w| *w == 0)));
            env.story(slot, 2);
            let mut buf = Buf::new(big);
            let (hr, count) = env.port.read_blobs(c, &[STORY], buf.len(), buf.ptr());
            fact(x, "retry_hr", V::S(hr_name(hr)));
            let d = digest_of(&mut buf, count);
            fact(x, "retry_returns_bytes_at_retry", V::B(d == sha256::hex(&payload(slot, 2))));
            env.apply(slot, buf.ptr(), count, x, "carrier");
            fact(x, "truth", V::I(2));
        }
        "async_retry_snapshot" => {
            env.story(slot, 1);
            let c = env.open(slot);
            let q = queue(MANUAL, MANUAL);
            let mut b = Block::new(q, None);
            env.port.read_async(c, &[STORY], b.ptr());
            env.story(slot, 2);
            let mut small = Buf::new(16);
            let (hr, _) = env.fetch(&mut b, &mut small);
            fact(x, "small_hr", V::S(hr_name(hr)));
            let mut size = 0;
            let size_hr = xasync::XAsyncGetResultSize(b.ptr(), &mut size);
            fact(x, "size_after_small_hr", V::S(hr_name(size_hr)));
            let mut buf = Buf::new(size);
            let (hr, count) = env.fetch(&mut b, &mut buf);
            fact(x, "retry_hr", V::S(hr_name(hr)));
            let d = digest_of(&mut buf, count);
            fact(x, "delivers_submit_time_bytes", V::B(d == sha256::hex(&payload(slot, 1))));
            env.apply(slot, buf.ptr(), count, x, "carrier");
            fact(x, "truth", V::I(1));
        }
        "late_cancel" => {
            env.story(slot, 1);
            let c = env.open(slot);
            let q = queue(MANUAL, MANUAL);
            let mut b = Block::new(q, None);
            env.port.read_async(c, &[STORY], b.ptr());
            let eff = env.port.cancel(b.ptr());
            fact(x, "cancel_effective", V::B(eff == Some(true)));
            fact(x, "status_after_cancel", V::S(hr_name(xasync::XAsyncGetStatus(b.ptr(), false))));
            let mut buf = Buf::new(big);
            let (hr, count) = env.fetch(&mut b, &mut buf);
            fact(x, "result_after_cancel_hr", V::S(hr_name(hr)));
            env.apply(slot, buf.ptr(), count, x, "carrier");
            fact(x, "truth", V::I(1));
        }
        "cancel_after_fetch" => {
            env.story(slot, 1);
            let c = env.open(slot);
            let q = queue(MANUAL, MANUAL);
            let mut b = Block::new(q, None);
            env.port.read_async(c, &[STORY], b.ptr());
            let mut buf = Buf::new(big);
            let (_, count) = env.fetch(&mut b, &mut buf);
            env.apply(slot, buf.ptr(), count, x, "carrier");
            let eff = env.port.cancel(b.ptr());
            fact(x, "cancel_recorded", V::B(eff.is_some()));
            fact(x, "status_after_cancel", V::S(hr_name(xasync::XAsyncGetStatus(b.ptr(), false))));
            fact(x, "truth", V::I(1));
        }
        "effective_cancel_substitute" => {
            // The save read completes inside its submit on both revisions, so
            // a pending read cannot be produced. The port's own pending-call
            // helper stands in: same XAsync bookkeeping, synthetic bytes.
            static IDENTITY: u8 = 0;
            let q = queue(MANUAL, MANUAL);
            let mut b = Block::new(q, None);
            let (tx, rx) = std::sync::mpsc::channel::<()>();
            env.port.substitute_submit(slot, b.ptr());
            let hr = xasync::pending_with(b.ptr(), (&raw const IDENTITY).cast(), move || {
                let _ = rx.recv();
                Ok(vec![0u8; 64])
            });
            fact(x, "substitute_submit_hr", V::S(hr_name(hr)));
            fact(x, "pending_before_cancel", V::B(xasync::XAsyncGetStatus(b.ptr(), false) == E_PENDING));
            let eff = env.port.cancel(b.ptr());
            fact(x, "cancel_effective", V::B(eff == Some(true)));
            let _ = tx.send(());
            std::thread::sleep(std::time::Duration::from_millis(50));
            fact(x, "status_after_worker", V::S(hr_name(xasync::XAsyncGetStatus(b.ptr(), false))));
            let mut buf = Buf::new(big);
            let mut used = 0;
            let hr = xasync::XAsyncGetResult(
                b.ptr(),
                (&raw const IDENTITY).cast(),
                buf.len(),
                buf.ptr().cast(),
                &mut used,
            );
            fact(x, "fetch_after_cancel_hr", V::S(hr_name(hr)));
            // A fresh, real read on the same block after the cancel.
            env.story(slot, 1);
            let c = env.open(slot);
            b.zero();
            let hr = env.port.read_async(c, &[STORY], b.ptr());
            fact(x, "reuse_after_cancel_hr", V::S(hr_name(hr)));
            let (_, count) = env.fetch(&mut b, &mut buf);
            env.apply(slot, buf.ptr(), count, x, "carrier");
            fact(x, "truth", V::I(2));
        }
        "unfetched_block_reuse" => {
            env.story(slot, 1);
            let c = env.open(slot);
            let q = queue(MANUAL, MANUAL);
            let mut b = Block::new(q, None);
            env.port.read_async(c, &[STORY], b.ptr());
            let hr = env.port.read_async(c, &[STORY], b.ptr());
            fact(x, "reuse_unzeroed_hr", V::S(hr_name(hr)));
            env.story(slot, 2);
            b.zero();
            let hr = env.port.read_async(c, &[STORY], b.ptr());
            fact(x, "reuse_zeroed_hr", V::S(hr_name(hr)));
            let mut buf = Buf::new(big);
            let (hr, count) = env.fetch(&mut b, &mut buf);
            fact(x, "fetch_hr", V::S(hr_name(hr)));
            fact(x, "fetch_count", V::I(count as u64));
            let d = digest_of(&mut buf, count);
            let generation = if d == sha256::hex(&payload(slot, 1)) {
                1
            } else if d == sha256::hex(&payload(slot, 2)) {
                2
            } else {
                0
            };
            fact(x, "fetched_generation", V::I(generation));
            if count > 0 {
                env.apply(slot, buf.ptr(), count, x, "carrier");
            } else {
                env.port.hint("world_change");
            }
            b.zero();
            let hr = env.port.read_async(c, &["header"], b.ptr());
            fact(x, "reuse_after_fetch_hr", V::S(hr_name(hr)));
            fact(x, "truth", V::I(if generation == 2 { 3 } else { 0 }));
        }
        "competing_unreported" | "competing_discard_reported" => {
            env.story(slot, 1);
            let c = env.open(slot);
            let q = queue(MANUAL, MANUAL);
            let (mut a, mut b) = (Block::new(q, None), Block::new(q, None));
            env.port.read_async(c, &[STORY], a.ptr());
            env.port.read_async(c, &[STORY], b.ptr());
            let (mut b1, mut b2) = (Buf::new(big), Buf::new(big));
            let (_, n1) = env.fetch(&mut a, &mut b1);
            let (_, n2) = env.fetch(&mut b, &mut b2);
            if name == "competing_discard_reported" {
                let d = digest_of(&mut b1, n1);
                env.report(1, slot, &d, "cancel");
            }
            env.apply(slot, b2.ptr(), n2, x, "carrier");
            fact(x, "same_bytes", V::B(digest_of(&mut b1, n1) == digest_of(&mut b2, n2)));
            fact(x, "truth", V::I(2));
        }
        "header_concurrent" => {
            env.story(slot, 1);
            let c = env.open(slot);
            let q = queue(MANUAL, MANUAL);
            let (mut a, mut b) = (Block::new(q, None), Block::new(q, None));
            env.port.read_async(c, &["header"], a.ptr());
            env.port.read_async(c, &[STORY], b.ptr());
            let (mut b1, mut b2) = (Buf::new(big), Buf::new(big));
            env.fetch(&mut a, &mut b1);
            let (_, n2) = env.fetch(&mut b, &mut b2);
            env.apply(slot, b2.ptr(), n2, x, "carrier");
            fact(x, "truth", V::I(2));
        }
        "buffer_reuse_reported" | "buffer_reuse_late_report" | "buffer_reuse_identical_bytes" => {
            env.story(slot, 1);
            let c = env.open(slot);
            let q = queue(MANUAL, MANUAL);
            let mut a = Block::new(q, None);
            let mut buf = Buf::new(big);
            env.port.read_async(c, &[STORY], a.ptr());
            let (_, n1) = env.fetch(&mut a, &mut buf);
            let first = parse(buf.ptr(), n1).story.unwrap();
            if name == "buffer_reuse_reported" {
                env.report(1, slot, &first.2, "cancel");
            }
            if name != "buffer_reuse_identical_bytes" {
                env.story(slot, 2);
            }
            let mut b = Block::new(q, None);
            env.port.read_async(c, &[STORY], b.ptr());
            let (_, n2) = env.fetch(&mut b, &mut buf);
            let second = parse(buf.ptr(), n2).story.unwrap();
            fact(x, "same_data_address", V::B(first.0 == second.0));
            if name == "buffer_reuse_reported" {
                env.apply(slot, buf.ptr(), n2, x, "carrier");
                fact(x, "truth", V::I(2));
            } else {
                // The title deserialized the first copy, then reports late,
                // after the port overwrote the buffer with a second result.
                let carrier = env.port.carrier(first.0, &first.2);
                fact(x, "carrier", V::S(carrier.name().into()));
                match carrier {
                    Carrier::Bound { req, .. } => {
                        fact(x, "carrier_req", V::I(req));
                        env.report(req, slot, &first.2, "success");
                    }
                    _ => env.port.hint("world_change"),
                }
                fact(x, "truth", V::I(1));
            }
        }
        "title_copies_payload" => {
            env.story(slot, 1);
            let c = env.open(slot);
            let q = queue(MANUAL, MANUAL);
            let mut a = Block::new(q, None);
            let mut buf = Buf::new(big);
            env.port.read_async(c, &[STORY], a.ptr());
            let (_, n) = env.fetch(&mut a, &mut buf);
            // The title moves the payload into its own allocation first.
            let (data, len, digest) = parse(buf.ptr(), n).story.unwrap();
            // SAFETY: inside the buffer.
            let copy = unsafe { std::slice::from_raw_parts(data as *const u8, len) }.to_vec();
            let c2 = env.port.carrier(copy.as_ptr() as usize, &digest);
            fact(x, "carrier", V::S(c2.name().into()));
            env.port.hint("world_change");
            fact(x, "truth", V::I(1));
        }
        "recycled_address_identical_bytes" => {
            env.story(slot, 1);
            let c = env.open(slot);
            let q = queue(MANUAL, MANUAL);
            let mut a = Block::new(q, None);
            let mut buf = Buf::new(big);
            env.port.read_async(c, &[STORY], a.ptr());
            let (_, n) = env.fetch(&mut a, &mut buf);
            // The title keeps its own copy, frees the buffer without
            // applying it, and later rebuilds identical bytes at the same
            // address from that copy. The port sees none of this.
            let image = buf.0.clone();
            buf.0.iter_mut().for_each(|w| *w = 0);
            buf.0.copy_from_slice(&image);
            env.apply(slot, buf.ptr(), n, x, "carrier");
            fact(x, "truth", V::I(0));
        }
        "recycled_after_header_copy" | "recycled_after_async_header_copy" => {
            // As above, but between freeing and rebuilding, the port copies a
            // header-only result over the same buffer. That overwrite is
            // visible to the port and must end the earlier binding.
            env.story(slot, 1);
            let c = env.open(slot);
            let q = queue(MANUAL, MANUAL);
            let mut a = Block::new(q, None);
            let mut buf = Buf::new(big);
            env.port.read_async(c, &[STORY], a.ptr());
            let (_, n) = env.fetch(&mut a, &mut buf);
            let image = buf.0.clone();
            let (hr, count) = if name == "recycled_after_header_copy" {
                env.port.read_blobs(c, &["header"], buf.len(), buf.ptr())
            } else {
                let mut h = Block::new(q, None);
                env.port.read_async(c, &["header"], h.ptr());
                env.fetch(&mut h, &mut buf)
            };
            assert!(hr == 0 && count == 1);
            fact(x, "header_copy_hr", V::S(hr_name(hr)));
            buf.0.copy_from_slice(&image);
            env.apply(slot, buf.ptr(), n, x, "carrier");
            fact(x, "truth", V::I(0));
        }
        "disjoint_header_copy" => {
            // A header-only copy into a disjoint part of the same allocation
            // leaves the payload binding intact.
            env.story(slot, 1);
            let c = env.open(slot);
            let q = queue(MANUAL, MANUAL);
            let mut a = Block::new(q, None);
            let mut buf = Buf::new(2 * big);
            env.port.read_async(c, &[STORY], a.ptr());
            wait(a.ptr());
            let (_, n) = env.port.read_result(a.ptr(), big, buf.ptr());
            // SAFETY: the second half of the same allocation.
            let half = unsafe { buf.ptr().add(big) };
            let (hr, count) = env.port.read_blobs(c, &["header"], big, half);
            assert!(hr == 0 && count == 1);
            fact(x, "header_copy_hr", V::S(hr_name(hr)));
            env.apply(slot, buf.ptr(), n, x, "carrier");
            fact(x, "truth", V::I(1));
        }
        "failed_read" => {
            env.save(5, &[("header", b"synthetic header")]);
            let c = env.open(5);
            let q = queue(MANUAL, MANUAL);
            let ctx = Ctx::new();
            let mut b = Block::new(q, Some(&ctx));
            let hr = env.port.read_async(c, &[STORY], b.ptr());
            fact(x, "submit_hr", V::S(hr_name(hr)));
            fact(x, "status", V::S(hr_name(xasync::XAsyncGetStatus(b.ptr(), false))));
            xasync::XTaskQueueDispatch(q, 1, 0);
            fact(x, "routine_ran", V::B(ctx.ran.load(Ordering::SeqCst)));
            let mut buf = Buf::new(big);
            let (hr, _) = env.fetch(&mut b, &mut buf);
            fact(x, "result_hr", V::S(hr_name(hr)));
            env.port.hint("world_change");
            fact(x, "truth", V::I(0));
        }
        "double_fetch_and_block_reuse" => {
            env.story(slot, 1);
            let c = env.open(slot);
            let q = queue(MANUAL, MANUAL);
            let mut b = Block::new(q, None);
            env.port.read_async(c, &[STORY], b.ptr());
            let mut buf = Buf::new(big);
            let (_, n) = env.fetch(&mut b, &mut buf);
            let mut again = Buf::new(big);
            let (hr, _) = env.fetch(&mut b, &mut again);
            fact(x, "second_fetch_hr", V::S(hr_name(hr)));
            fact(x, "second_fetch_unattributed", V::B(env.port.unattributed() == 1));
            env.apply(slot, buf.ptr(), n, x, "carrier");
            let hr = env.port.read_async(c, &["header"], b.ptr());
            fact(x, "reuse_after_fetch_hr", V::S(hr_name(hr)));
            fact(x, "truth", V::I(1));
        }
        "restart" => {
            // One process of a restart pair. The driver runs it twice on the
            // same synthetic save root with a continuing host clock.
            if std::env::var_os("LFC_S06_SECOND").is_none() {
                env.story(slot, 1);
            }
            if let Ok(stale) = std::env::var("LFC_S06_STALE") {
                // Fault injection: a title hook reporting a token it kept
                // from the previous process.
                env.port.raw(stale);
            }
            let c = env.open(slot);
            let q = queue(MANUAL, MANUAL);
            let mut b = Block::new(q, None);
            env.port.read_async(c, &[STORY], b.ptr());
            let mut buf = Buf::new(big);
            let (_, n) = env.fetch(&mut b, &mut buf);
            env.apply(slot, buf.ptr(), n, x, "carrier");
            fact(x, "truth", V::I(1));
        }
        _ => panic!("unknown scenario {name}"),
    }
    let _ = ENTRY;
    let _ = E_ABORT;
    std::mem::take(x)
}
