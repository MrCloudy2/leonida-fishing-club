//! S06 port diagnostic: an off-by-default shim at the title-facing save-read
//! boundary of the port (the game-save object's method table and XAsyncCancel).
//!
//! Disabled, every call passes straight through and nothing is recorded.
//! Enabled, it assigns its own monotonic request token at submit, keys live
//! calls by async-block address, and binds each successful copy to the
//! title's buffer range so a later title-side hook can ask which request, if
//! any, produced the bytes it deserializes. Records follow the S05 contract
//! (research/identity/S05.md) so loadtrace.py can check them unchanged.
//!
//! Original code. It calls the port only through the same entry points the
//! title uses and never changes the port's behaviour.
use std::collections::HashMap;
use std::ffi::{CString, c_char, c_void};
use std::sync::Mutex;

use crate::modules::xasync::{self, AsyncBlock, E_ABORT, E_INVALIDARG, E_NOT_SUFFICIENT_BUFFER, E_PENDING};
use crate::modules::xgameruntime::{HRESULT, Object};
use crate::modules::xgamesave::{self, BUFFER_TOO_SMALL};
use crate::sha256;

/// The story payload's blob label (synthetic fixtures use this name).
pub const STORY: &str = "payload";
/// One blob entry in a read layout: name pointer, u32 size, data pointer.
pub const ENTRY: usize = 24;

// Method-table slots of the game-save object (byte offset / 8), identical
// in both pinned revisions; delivery.py checks the table text is unchanged.
const CREATE_CONTAINER: usize = 0x80 / 8;
const CLOSE_CONTAINER: usize = 0x88 / 8;
const READ_BLOBS: usize = 0xa0 / 8;
const READ_ASYNC: usize = 0xa8 / 8;
const READ_RESULT: usize = 0xb0 / 8;

type This = *const Object;
type CreateContainer = extern "system" fn(This, *const c_void, *const c_char, *mut *mut c_void) -> HRESULT;
type CloseContainer = extern "system" fn(This, *mut c_void);
type ReadBlobs =
    extern "system" fn(This, *const c_void, *const *const c_char, *mut u32, usize, *mut u8) -> HRESULT;
type ReadAsync = extern "system" fn(This, *const c_void, *const *const c_char, u32, *mut AsyncBlock) -> HRESULT;
type ReadResult = extern "system" fn(This, *mut AsyncBlock, usize, *mut u8, *mut u32) -> HRESULT;

fn object() -> &'static Object {
    &xgamesave::OBJECT
}
fn slot<T: Copy>(n: usize) -> T {
    // SAFETY: the slot holds a function of type `T` (see the table above).
    unsafe { std::mem::transmute_copy(&object().slot(n)) }
}

/// A JSON value in a record.
pub enum V {
    I(u64),
    S(String),
    B(bool),
}
fn s(x: &str) -> V {
    V::S(x.to_owned())
}

/// What a title-side hook gets back for the buffer it deserializes.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Carrier {
    /// Exactly one live binding at this address with the same bytes.
    Bound { req: u64, slot: u64 },
    /// A later port copy overlapped this binding.
    Superseded { req: u64, by: u64 },
    /// The address is bound but the bytes differ from the copy.
    Changed { req: u64 },
    /// No port copy ever targeted this address.
    Unbound,
}

impl Carrier {
    pub fn name(&self) -> &'static str {
        match self {
            Carrier::Bound { .. } => "bound",
            Carrier::Superseded { .. } => "superseded",
            Carrier::Changed { .. } => "changed",
            Carrier::Unbound => "unbound",
        }
    }
}

struct Live {
    req: u64,
    slot: u64,
    completed: bool,
}

struct Binding {
    start: usize,
    end: usize,
    data: usize,
    req: u64,
    slot: u64,
    digest: String,
    by: Option<u64>,
}

struct State {
    epoch: String,
    t: u64,
    seq: HashMap<&'static str, u64>,
    next: u64,
    slots: HashMap<usize, u64>,
    live: HashMap<usize, Live>,
    bindings: Vec<Binding>,
    buffers: HashMap<usize, u64>,
    lines: Vec<String>,
    unattributed: u64,
}

pub struct Port {
    probe: Option<Mutex<State>>,
}

fn random_epoch() -> String {
    use std::io::Read as _;
    let mut b = [0u8; 16];
    std::fs::File::open("/dev/urandom").and_then(|mut f| f.read_exact(&mut b)).expect("urandom");
    b.iter().map(|x| format!("{x:02x}")).collect()
}

fn class(hr: HRESULT) -> &'static str {
    if hr >= 0 {
        "ok"
    } else if hr == BUFFER_TOO_SMALL || hr == E_NOT_SUFFICIENT_BUFFER {
        "buffer_too_small"
    } else if hr == E_ABORT {
        "abort"
    } else {
        "error"
    }
}

/// Blob label a request asks for: the story payload if named (or if all
/// blobs are asked for), else the first name.
fn label(names: &[&str]) -> String {
    if names.is_empty() || names.contains(&STORY) {
        STORY.into()
    } else {
        names[0].into()
    }
}

/// A parsed, already fixed-up read layout in the title's buffer.
pub struct Parsed {
    pub names: Vec<String>,
    pub end: usize,
    /// (data pointer, length, digest) of the story payload, if present.
    pub story: Option<(usize, usize, String)>,
    /// Digest of all blob data in order, for non-story results.
    pub all: String,
}

/// Reads `count` blob entries at `buf` (absolute pointers, as the port
/// leaves them for the title).
pub fn parse(buf: *const u8, count: u32) -> Parsed {
    let mut names = Vec::new();
    let mut all = Vec::new();
    let mut story = None;
    let mut end = buf as usize + count as usize * ENTRY;
    for i in 0..count as usize {
        // SAFETY: the port wrote `count` entries with valid pointers.
        unsafe {
            let e = buf.add(i * ENTRY);
            let name = e.cast::<*const c_char>().read_unaligned();
            let size = e.add(8).cast::<u32>().read_unaligned() as usize;
            let data = e.add(16).cast::<*const u8>().read_unaligned();
            let name = std::ffi::CStr::from_ptr(name).to_string_lossy().into_owned();
            let bytes = std::slice::from_raw_parts(data, size);
            all.extend_from_slice(bytes);
            end = end.max(data as usize + size);
            if name == STORY {
                story = Some((data as usize, size, sha256::hex(bytes)));
            }
            names.push(name);
        }
    }
    Parsed { names, end, story, all: sha256::hex(&all) }
}

impl State {
    fn emit(&mut self, src: &'static str, kind: &str, fields: Vec<(&str, V)>) {
        self.t += 1;
        let mut out = format!("{{\"t\":{},\"src\":\"{src}\",\"epoch\":\"{}\"", self.t, self.epoch);
        if src != "host" {
            let seq = self.seq.entry(src).or_insert(0);
            *seq += 1;
            out += &format!(",\"seq\":{seq}");
        }
        out += &format!(",\"kind\":\"{kind}\"");
        for (k, v) in fields {
            out += &match v {
                V::I(i) => format!(",\"{k}\":{i}"),
                V::B(b) => format!(",\"{k}\":{b}"),
                V::S(x) => format!(",\"{k}\":\"{}\"", x.replace('\\', "\\\\").replace('"', "\\\"")),
            };
        }
        out.push('}');
        self.lines.push(out);
    }

    /// Ordinal of a buffer address in this process, never the address.
    fn buffer(&mut self, at: usize) -> u64 {
        let n = self.buffers.len() as u64 + 1;
        *self.buffers.entry(at).or_insert(n)
    }

    /// Emits `complete` once, at the first port boundary after the call
    /// finished: submit return, result entry or cancel entry. A completion
    /// routine on another thread can fetch before the submit returns, so
    /// waiting for the submit's return could order `complete` after `result`.
    fn settle(&mut self, block: *mut AsyncBlock) {
        let Some(live) = self.live.get_mut(&(block as usize)) else { return };
        if live.completed {
            return;
        }
        let hr = xasync::XAsyncGetStatus(block, false);
        if hr == E_PENDING {
            return;
        }
        live.completed = true;
        let req = live.req;
        self.emit("port", "complete", vec![("req", V::I(req)), ("hr", s(class(hr)))]);
        if hr < 0 {
            // A failed call is cleaned up at completion; nothing to fetch.
            self.live.remove(&(block as usize));
        }
    }

    /// Marks live bindings overlapping `[start, end)` as overwritten by `req`.
    fn supersede(&mut self, start: usize, end: usize, req: u64) {
        for old in self.bindings.iter_mut() {
            if old.by.is_none() && old.start < end && start < old.end {
                old.by = Some(req);
            }
        }
    }

    fn deliver(&mut self, req: u64, slot: u64, buf: *mut u8, count: u32, mode: &str) {
        let p = parse(buf, count);
        let b = self.buffer(buf as usize);
        let blob = if p.story.is_some() {
            STORY.to_owned()
        } else {
            p.names.first().cloned().unwrap_or_else(|| "none".into())
        };
        let digest = p.story.as_ref().map(|x| x.2.clone()).unwrap_or(p.all);
        self.emit("port", "result", vec![
            ("req", V::I(req)),
            ("hr", s("ok")),
            ("blob", V::S(blob)),
            ("count", V::I(count as u64)),
            ("digest", V::S(digest.clone())),
            ("buf", V::I(b)),
            ("mode", s(mode)),
        ]);
        // Every actual copy, story or not, overwrites what it overlaps: an
        // earlier binding there no longer describes the bytes. Disjoint
        // bindings stay.
        let (start, end) = (buf as usize, p.end);
        self.supersede(start, end, req);
        if let Some((data, _, digest)) = p.story {
            self.bindings.push(Binding { start, end, data, req, slot, digest, by: None });
        }
    }
}

impl Port {
    /// Enabled only when `LFC_S06_DELIVERY=1`.
    pub fn from_env() -> Port {
        Port::new(std::env::var("LFC_S06_DELIVERY").as_deref() == Ok("1"))
    }

    pub fn new(enabled: bool) -> Port {
        let probe = enabled.then(|| {
            let base = std::env::var("LFC_S06_CLOCK_BASE").ok().and_then(|v| v.parse().ok()).unwrap_or(0);
            let mut st = State {
                epoch: random_epoch(),
                t: base,
                seq: HashMap::new(),
                next: 0,
                slots: HashMap::new(),
                live: HashMap::new(),
                bindings: Vec::new(),
                buffers: HashMap::new(),
                lines: Vec::new(),
                unattributed: 0,
            };
            st.emit("host", "epoch", vec![]);
            Mutex::new(st)
        });
        Port { probe }
    }

    pub fn enabled(&self) -> bool {
        self.probe.is_some()
    }

    fn with<R>(&self, f: impl FnOnce(&mut State) -> R) -> Option<R> {
        self.probe.as_ref().map(|m| f(&mut m.lock().unwrap_or_else(|e| e.into_inner())))
    }

    pub fn epoch(&self) -> Option<String> {
        self.with(|st| st.epoch.clone())
    }

    /// Opens a container handle; the probe learns its slot from the
    /// synthetic name `slotN`.
    pub fn create_container(&self, provider: *const c_void, name: &str) -> (HRESULT, *mut c_void) {
        let f: CreateContainer = slot(CREATE_CONTAINER);
        let c = CString::new(name).unwrap();
        let mut out = std::ptr::null_mut();
        let hr = f(object(), provider, c.as_ptr(), &mut out);
        if hr >= 0 {
            let n = name.strip_prefix("slot").and_then(|x| x.parse().ok()).unwrap_or(15);
            self.with(|st| st.slots.insert(out as usize, n));
        }
        (hr, out)
    }

    pub fn close_container(&self, c: *mut c_void) {
        let f: CloseContainer = slot(CLOSE_CONTAINER);
        self.with(|st| st.slots.remove(&(c as usize)));
        f(object(), c);
    }

    pub fn read_async(&self, c: *const c_void, names: &[&str], block: *mut AsyncBlock) -> HRESULT {
        let f: ReadAsync = slot(READ_ASYNC);
        let owned: Vec<CString> = names.iter().map(|n| CString::new(*n).unwrap()).collect();
        let ptrs: Vec<*const c_char> = owned.iter().map(|c| c.as_ptr()).collect();
        let list = if names.is_empty() { std::ptr::null() } else { ptrs.as_ptr() };
        // Token first: with an immediate or thread-pool completion port the
        // title's routine may fetch before this call returns.
        let prev = self.with(|st| {
            let slot = st.slots.get(&(c as usize)).copied().unwrap_or(15);
            st.next += 1;
            let req = st.next;
            st.emit("port", "submit", vec![
                ("req", V::I(req)),
                ("slot", V::I(slot)),
                ("blob", V::S(label(names))),
                ("mode", s("async")),
            ]);
            let prev = st.live.remove(&(block as usize));
            st.live.insert(block as usize, Live { req, slot, completed: false });
            (req, prev)
        });
        let hr = f(object(), c, list, names.len() as u32, block);
        self.with(|st| {
            let (req, prev) = prev.unwrap();
            if hr < 0 {
                // Refused before a call existed: no completion routine, no
                // result. An earlier unfetched call on the block stays live.
                if st.live.get(&(block as usize)).is_some_and(|l| l.req == req) {
                    st.live.remove(&(block as usize));
                }
                st.emit("port", "complete", vec![("req", V::I(req)), ("hr", s("error")), ("why", s("refused"))]);
                if let Some(p) = prev {
                    st.live.insert(block as usize, p);
                }
            } else {
                if let Some(p) = prev {
                    // The port accepted a new call on a block whose result
                    // was never fetched: the old result was retired unread.
                    st.emit("port", "abandon", vec![("req", V::I(p.req)), ("why", s("retired"))]);
                }
                st.settle(block);
            }
        });
        hr
    }

    pub fn read_result(&self, block: *mut AsyncBlock, size: usize, out: *mut u8) -> (HRESULT, u32) {
        let f: ReadResult = slot(READ_RESULT);
        let live = self.with(|st| {
            st.settle(block);
            st.live.get(&(block as usize)).map(|l| (l.req, l.slot))
        });
        let mut count = 0u32;
        let hr = f(object(), block, size, out, &mut count);
        self.with(|st| {
            let Some((req, slot)) = live.flatten() else {
                // A fetch the probe cannot attribute to a live call (second
                // fetch, reused or foreign block). Never guessed.
                st.unattributed += 1;
                return;
            };
            if hr == BUFFER_TOO_SMALL {
                st.emit("port", "result", vec![("req", V::I(req)), ("hr", s("buffer_too_small"))]);
            } else if hr >= 0 {
                st.live.remove(&(block as usize));
                if count == 0 {
                    st.emit("port", "result", vec![
                        ("req", V::I(req)),
                        ("hr", s("ok")),
                        ("blob", s("none")),
                        ("count", V::I(0)),
                        ("mode", s("async")),
                    ]);
                } else {
                    st.deliver(req, slot, out, count, "async");
                }
            } else if hr == E_INVALIDARG {
                // Wrong identity: the call stays fetchable.
            } else {
                st.live.remove(&(block as usize));
                st.emit("port", "result", vec![("req", V::I(req)), ("hr", s(class(hr)))]);
            }
        });
        (hr, count)
    }

    /// The blocking read: each call is its own request.
    pub fn read_blobs(&self, c: *const c_void, names: &[&str], size: usize, out: *mut u8) -> (HRESULT, u32) {
        let f: ReadBlobs = slot(READ_BLOBS);
        let owned: Vec<CString> = names.iter().map(|n| CString::new(*n).unwrap()).collect();
        let ptrs: Vec<*const c_char> = owned.iter().map(|c| c.as_ptr()).collect();
        let list = if names.is_empty() { std::ptr::null() } else { ptrs.as_ptr() };
        let mut count = names.len() as u32;
        let token = self.with(|st| {
            let slot = st.slots.get(&(c as usize)).copied().unwrap_or(15);
            st.next += 1;
            st.emit("port", "submit", vec![
                ("req", V::I(st.next)),
                ("slot", V::I(slot)),
                ("blob", V::S(label(names))),
                ("mode", s("sync")),
            ]);
            (st.next, slot)
        });
        let hr = f(object(), c, list, &mut count, size, out);
        self.with(|st| {
            let (req, slot) = token.unwrap();
            if hr >= 0 {
                st.deliver(req, slot, out, count, "sync");
            } else if hr == BUFFER_TOO_SMALL {
                st.emit("port", "result", vec![("req", V::I(req)), ("hr", s("buffer_too_small"))]);
                // Unlike the async result, nothing is kept: a retry reads the
                // files again as a new request. Close this one explicitly.
                st.emit("port", "abandon", vec![("req", V::I(req)), ("why", s("sync_retry"))]);
            } else {
                st.emit("port", "result", vec![("req", V::I(req)), ("hr", s(class(hr)))]);
            }
        });
        (hr, count)
    }

    /// The title's cancel. Effective only if the call was still pending.
    pub fn cancel(&self, block: *mut AsyncBlock) -> Option<bool> {
        let live = self.with(|st| {
            st.settle(block);
            st.live.get(&(block as usize)).map(|l| (l.req, l.completed))
        });
        xasync::XAsyncCancel(block);
        self.with(|st| {
            let (req, completed) = live.flatten()?;
            let effective = !completed && xasync::XAsyncGetStatus(block, false) == E_ABORT;
            st.emit("port", "cancel", vec![("req", V::I(req)), ("effective", V::B(effective))]);
            if effective {
                st.live.remove(&(block as usize));
            }
            Some(effective)
        })
        .flatten()
    }

    /// Records a submit for a provider-driven substitute call (not a save
    /// read) so cancellation of a genuinely pending call can be exercised.
    pub fn substitute_submit(&self, slot: u64, block: *mut AsyncBlock) {
        self.with(|st| {
            st.next += 1;
            let req = st.next;
            st.emit("port", "submit", vec![
                ("req", V::I(req)),
                ("slot", V::I(slot)),
                ("blob", s(STORY)),
                ("mode", s("substitute")),
            ]);
            st.live.insert(block as usize, Live { req, slot, completed: false });
        });
    }

    /// Settles a call after the title waited on it (for substitute calls).
    pub fn observe(&self, block: *mut AsyncBlock) {
        self.with(|st| st.settle(block));
    }

    /// The title-side hook's question: which request produced the story
    /// payload whose first byte is at `data` and that hashes to `digest`?
    /// Only the payload's own data pointer matches. A buffer base or any
    /// other pointer into the copy proves nothing about what is deserialized.
    pub fn carrier(&self, data: usize, digest: &str) -> Carrier {
        self.with(|st| {
            let Some(b) = st.bindings.iter().rev().find(|b| b.data == data) else {
                return Carrier::Unbound;
            };
            match b.by {
                Some(by) => Carrier::Superseded { req: b.req, by },
                None if b.digest == digest => Carrier::Bound { req: b.req, slot: b.slot },
                None => Carrier::Changed { req: b.req },
            }
        })
        .unwrap_or(Carrier::Unbound)
    }

    /// Simulated title record. Never emitted by the port itself.
    pub fn title(&self, kind: &str, fields: Vec<(&str, V)>) {
        self.with(|st| {
            let mut f = fields;
            f.push(("sim", V::B(true)));
            st.emit("title", kind, f)
        });
    }

    /// A host-side observation hint.
    pub fn hint(&self, kind: &str) {
        self.with(|st| st.emit("host", kind, vec![("sim", V::B(true))]));
    }

    /// Raw record for fault injection (stale tokens across a restart).
    pub fn raw(&self, line: String) {
        self.with(|st| {
            st.t += 1;
            st.lines.push(line.replace("\"t\":0", &format!("\"t\":{}", st.t)));
        });
    }

    pub fn clock(&self) -> u64 {
        self.with(|st| st.t).unwrap_or(0)
    }

    pub fn unattributed(&self) -> u64 {
        self.with(|st| st.unattributed).unwrap_or(0)
    }

    /// Ends the epoch: live unfetched results are abandoned at exit, then a
    /// clean `end` names the final sequence of each source.
    pub fn finish(&self) -> Vec<String> {
        self.with(|st| {
            let mut left: Vec<(usize, u64)> = st.live.iter().map(|(b, l)| (*b, l.req)).collect();
            left.sort_by_key(|x| x.1);
            for (block, req) in left {
                st.settle(block as *mut AsyncBlock);
                if st.live.remove(&block).is_some() {
                    st.emit("port", "abandon", vec![("req", V::I(req)), ("why", s("exit"))]);
                }
            }
            let port = st.seq.get("port").copied().unwrap_or(0);
            let title = st.seq.get("title").copied().unwrap_or(0);
            st.t += 1;
            let line = format!(
                "{{\"t\":{},\"src\":\"host\",\"epoch\":\"{}\",\"kind\":\"end\",\"last\":{{\"port\":{port},\"title\":{title}}}}}",
                st.t, st.epoch
            );
            st.lines.push(line);
            std::mem::take(&mut st.lines)
        })
        .unwrap_or_default()
    }
}
