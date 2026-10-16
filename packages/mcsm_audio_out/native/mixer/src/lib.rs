//! mcsm's native audio mixer (docs/superpowers/specs/2026-10-16-native-mixer-
//! design.md): mcsm_audio's Dart render (event instances, voices, bus
//! strips, DSPs, the Master Bank graph, snapshots) on a thread outside the
//! Dart heap, driven by commands any isolate posts, rendering the same bits.
//!
//! Threads: posters (Dart isolates) bind sources and push commands; the
//! render thread (the device's IO callback, or the caller in lockstep)
//! drains them and renders; the service thread publishes decodes, opens
//! stream taps and releases what the render thread let go.

pub mod alloc;
pub mod device;
pub mod dmath;
pub mod dsp;
pub mod engine;
pub mod model;
pub mod ring;
pub mod source;

use std::cell::UnsafeCell;
use std::ffi::{c_char, c_void, CStr};
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::path::Path;
use std::sync::atomic::{AtomicBool, AtomicI64, AtomicPtr, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use engine::{Cmd, Core, Shared, Stat};
use source::{CacheApi, Kind, Src};

#[global_allocator]
static ALLOC: alloc::MixAlloc = alloc::MixAlloc;

/// The render thread's arena: 1 GiB of address space, committed as used.
const ARENA: usize = 1 << 30;

pub struct Engine {
    arena: *mut alloc::Arena,
    model: *mut model::Model,
    shared: *mut Shared,
    core: UnsafeCell<Option<Core>>,
    service: Mutex<Option<std::thread::JoinHandle<()>>>,
    run: Arc<AtomicBool>,
    device: Mutex<Option<device::Device>>,
    broken: AtomicBool,
    start: Instant,
    last_cb: AtomicI64,
    problems_lock: Mutex<()>,
    /// Problems found while posting (the render thread's ring has one
    /// producer).
    poster_problems: Mutex<Vec<String>>,
}

unsafe impl Send for Engine {}
unsafe impl Sync for Engine {}

impl Engine {
    fn sh(&self) -> &Shared {
        unsafe { &*self.shared }
    }
    #[allow(clippy::mut_from_ref)]
    unsafe fn core(&self) -> &mut Core {
        (*self.core.get()).as_mut().unwrap()
    }

    /// One render (the device's callback or lockstep).
    fn render(&self, out: &mut [f32], realtime: bool) {
        if self.broken.load(Ordering::Relaxed) {
            out.fill(0.0);
            return;
        }
        let _g = alloc::enter(self.arena, realtime);
        let r = catch_unwind(AssertUnwindSafe(|| unsafe { self.core().render(self.sh(), out) }));
        if r.is_err() {
            self.broken.store(true, Ordering::Relaxed);
            out.fill(0.0);
            let mut b = [0u8; engine::PROBLEM_LEN];
            let msg = b"audio render panicked: the native mixer is silent from here";
            b[..msg.len()].copy_from_slice(msg);
            let _ = self.sh().problems.push(b);
        }
    }
}

unsafe fn cstr<'a>(p: *const c_char) -> Option<&'a str> {
    if p.is_null() {
        None
    } else {
        CStr::from_ptr(p).to_str().ok()
    }
}

fn exists(path: &str) -> bool {
    Path::new(path).exists()
}

/// A source for waveform [w] of generation [gen] (posters only).
unsafe fn make_src(sh: &Shared, w: usize, gen: i64, pending: &mut Vec<*mut Src>) -> *mut Src {
    let m = sh.m;
    let wv = &m.waves[w];
    let path = m.str(wv.path);
    let failed = || Box::into_raw(Src::new(Kind::Failed, path, gen, 0, 1, 48000, &sh.garbage));
    if !wv.has_file || !exists(path) {
        return failed();
    }
    if sh.streaming && wv.streamed && wv.ogg {
        let s = Src::new(Kind::Stream, path, gen, wv.frames, wv.channels, wv.rate, &sh.garbage);
        let t = (sh.api.stream_open)(s.path.as_ptr(), 0.5);
        s.taps[0].store(t, Ordering::Release);
        return Box::into_raw(s);
    }
    let mut s = Src::new(Kind::Pcm, path, gen, wv.frames, wv.channels, wv.rate, &sh.garbage);
    s.entry = (sh.api.acquire)(s.path.as_ptr());
    if sh.streaming {
        // Real time: it plays once decoded (the bank's format until then).
        let st = (sh.api.state)(s.entry);
        if st == 1 || st == -1 {
            s.publish(&sh.api, st);
            let p = Box::into_raw(s);
            return p;
        }
        let p = Box::into_raw(s);
        pending.push(p);
        return p;
    }
    // Capture: decoded now, in its own format from the start (the Dart
    // capture decodes whole files at load).
    let st = (sh.api.wait)(s.entry);
    if st != 1 {
        (sh.api.release)(s.entry);
        s.entry = std::ptr::null_mut();
        s.kind = Kind::Failed;
        return Box::into_raw(s);
    }
    s.publish(&sh.api, st);
    source::take(&s);
    Box::into_raw(s)
}

/// Binds waveform [w] for generation [gen] (spec R4).
unsafe fn bind(sh: &Shared, w: usize, gen: i64, pending: &mut Vec<*mut Src>) {
    let slot = &sh.slots[w];
    loop {
        let cur = slot.load(Ordering::Acquire);
        if !cur.is_null() && ((*cur).kind == Kind::Stream || (*cur).gen >= gen) {
            return;
        }
        let new = make_src(sh, w, gen, pending);
        match slot.compare_exchange(cur, new, Ordering::AcqRel, Ordering::Acquire) {
            Ok(_) => {
                if !cur.is_null() {
                    let mut c = Cmd::new(engine::OP_RETIRE, 0, -1);
                    c.src = cur;
                    let _ = sh.ring.push(c);
                }
                return;
            }
            Err(_) => {
                pending.retain(|&p| p != new);
                Src::destroy(new, &sh.api);
            }
        }
    }
}

/// A voice line, acquired and waited for (a programmer sound never starts
/// half-loaded); null when it won't load.
unsafe fn voice(sh: &Shared, path: &str) -> *mut Src {
    if !exists(path) {
        return std::ptr::null_mut();
    }
    let mut s = Src::new(Kind::Pcm, path, 0, 0, 1, 48000, &sh.garbage);
    s.owned = true;
    s.entry = (sh.api.acquire)(s.path.as_ptr());
    let st = (sh.api.wait)(s.entry);
    if st != 1 {
        (sh.api.release)(s.entry);
        return std::ptr::null_mut();
    }
    s.publish(&sh.api, st);
    source::take(&s);
    Box::into_raw(s)
}

fn collect(e: &Engine) {
    let sh = e.sh();
    while let Some(p) = sh.garbage.pop() {
        unsafe { Src::destroy(p, &sh.api) };
    }
    alloc::collect_deferred();
}

/// The service thread: publishes decodes, opens stream taps, frees garbage.
fn service(e: &Engine, run: &AtomicBool) {
    let sh = e.sh();
    while run.load(Ordering::Acquire) {
        {
            let mut pending = sh.bind.lock().unwrap();
            pending.retain(|&p| unsafe {
                let s = &*p;
                let st = (sh.api.state)(s.entry);
                if st == 1 || st == -1 {
                    s.publish(&sh.api, st);
                    false
                } else {
                    true
                }
            });
        }
        while let Some((s, tap)) = sh.requests.pop() {
            unsafe {
                let src = &*s;
                let t = (sh.api.stream_open)(src.path.as_ptr(), 0.5);
                src.taps[tap].store(t, Ordering::Release);
            }
        }
        collect(e);
        std::thread::sleep(Duration::from_millis(2));
    }
}

/// Creates an engine from a model blob. [streaming]: real time (streamed
/// waveforms stream, decodes are not waited for). Null on a bad blob.
#[no_mangle]
pub unsafe extern "C" fn mcsm_mix_create(
    blob: *const u8,
    len: i64,
    seed: i64,
    streaming: i32,
    api: *const CacheApi,
) -> *mut Engine {
    let Some(m) = model::read(std::slice::from_raw_parts(blob, len as usize)) else {
        return std::ptr::null_mut();
    };
    let Some(arena) = alloc::Arena::new(ARENA) else {
        return std::ptr::null_mut();
    };
    let arena = Box::into_raw(arena);
    let model = Box::into_raw(m);
    let mr: &'static model::Model = &*model;
    let nwaves = mr.waves.len();
    let shared = Box::into_raw(Box::new(Shared {
        m: mr,
        api: *api,
        streaming: streaming != 0,
        ring: ring::Mpsc::new(4096),
        slots: (0..nwaves).map(|_| AtomicPtr::new(std::ptr::null_mut())).collect(),
        gen: AtomicI64::new(0),
        bind: Mutex::new(Vec::new()),
        garbage: ring::Spsc::new(8192),
        requests: ring::Spsc::new(256),
        problems: ring::Spsc::new(256),
        stats: ring::Spsc::new(8192),
        position: AtomicI64::new(0),
        consumed: AtomicI64::new(0),
        paused: AtomicBool::new(false),
        muted: AtomicBool::new(false),
    }));
    let core = {
        let _g = alloc::enter(arena, false);
        Core::new(&*shared, seed)
    };
    Box::into_raw(Box::new(Engine {
        arena,
        model,
        shared,
        core: UnsafeCell::new(Some(core)),
        service: Mutex::new(None),
        run: Arc::new(AtomicBool::new(false)),
        device: Mutex::new(None),
        broken: AtomicBool::new(false),
        start: Instant::now(),
        last_cb: AtomicI64::new(0),
        problems_lock: Mutex::new(()),
        poster_problems: Mutex::new(Vec::new()),
    }))
}

#[no_mangle]
pub unsafe extern "C" fn mcsm_mix_destroy(e: *mut Engine) {
    if e.is_null() {
        return;
    }
    let eb = Box::from_raw(e);
    *eb.device.lock().unwrap() = None;
    eb.run.store(false, Ordering::Release);
    if let Some(h) = eb.service.lock().unwrap().take() {
        let _ = h.join();
    }
    let sh = &*eb.shared;
    {
        let _g = alloc::enter(eb.arena, false);
        if let Some(core) = (*eb.core.get()).take() {
            for p in core.pending_sources() {
                Src::destroy(p, &sh.api);
            }
            drop(core);
        }
    }
    while let Some(c) = sh.ring.pop() {
        if !c.src.is_null() {
            Src::destroy(c.src, &sh.api);
        }
    }
    collect(&eb);
    for slot in &sh.slots {
        let p = slot.swap(std::ptr::null_mut(), Ordering::AcqRel);
        if !p.is_null() {
            Src::destroy(p, &sh.api);
        }
    }
    drop(Box::from_raw(eb.shared));
    drop(Box::from_raw(eb.model));
    drop(Box::from_raw(eb.arena));
}

/// Posts a command (any thread). START: [name] the event path, [voice] the
/// voice line's file or null. SET_PARAM / SET_SNAP_PARAM: [name] the
/// lower-cased parameter name. START_SNAPSHOT: [name] the path. Returns 0,
/// or −1 when the ring is full.
#[no_mangle]
pub unsafe extern "C" fn mcsm_mix_post(
    e: *const Engine,
    op: i32,
    id: i32,
    at: i64,
    value: f64,
    seek: f64,
    has_resync: i32,
    resync: f64,
    flag: i32,
    name: *const c_char,
    voice_path: *const c_char,
) -> i32 {
    let e = &*e;
    let sh = e.sh();
    let m = sh.m;
    let mut c = Cmd::new(op, id, at);
    c.value = value;
    c.seek = seek;
    c.has_resync = has_resync != 0;
    c.resync = resync;
    c.flag = flag != 0;
    let name = cstr(name).unwrap_or("");
    match op {
        engine::OP_START => {
            c.set_name(name);
            let sid = m.id(name);
            c.event = if sid >= 0 { m.event_by_string[sid as usize] } else { -1 };
            if c.event >= 0 {
                let gen = sh.gen.load(Ordering::Acquire);
                let mut pending = sh.bind.lock().unwrap();
                for &w in &m.events[c.event as usize].waves {
                    bind(sh, w as usize, gen, &mut pending);
                }
            }
            if let Some(v) = cstr(voice_path) {
                c.src = voice(sh, v);
                if c.src.is_null() {
                    let file = v.rsplit('/').next().unwrap_or(v);
                    e.poster_problems.lock().unwrap().push(format!("no voice {file}"));
                }
            }
        }
        engine::OP_SET_PARAM | engine::OP_SET_SNAP_PARAM => c.name_id = m.id(name),
        engine::OP_START_SNAPSHOT => {
            c.set_name(name);
            let sid = m.id(name);
            c.event = if sid >= 0 { m.snap_by_string[sid as usize] } else { -1 };
        }
        _ => {}
    }
    if sh.ring.push(c) {
        0
    } else {
        if !c.src.is_null() {
            Src::destroy(c.src, &sh.api);
        }
        -1
    }
}

/// A scene change: bindings older than it are let go (playing voices keep
/// theirs).
#[no_mangle]
pub unsafe extern "C" fn mcsm_mix_scene(e: *const Engine) {
    let sh = (*e).sh();
    let gen = sh.gen.fetch_add(1, Ordering::AcqRel) + 1;
    let mut c = Cmd::new(engine::OP_FORGET, 0, -1);
    c.gen = gen;
    let _ = sh.ring.push(c);
}

/// Lockstep: renders [frames] stereo frames into [out] on the caller's
/// thread, then frees what the render let go.
#[no_mangle]
pub unsafe extern "C" fn mcsm_mix_render(e: *const Engine, out: *mut f32, frames: i64) {
    let e = &*e;
    let buf = std::slice::from_raw_parts_mut(out, (frames * 2) as usize);
    e.render(buf, false);
    collect(e);
}

/// Lockstep only: moves the render head to [frames] without rendering (a
/// capture's fast-forward); commands at or before it apply at the next
/// frame, as AudioEngine.position's setter does. −1 while a device renders.
#[no_mangle]
pub unsafe extern "C" fn mcsm_mix_set_position(e: *const Engine, frames: i64) -> i32 {
    let e = &*e;
    if e.device.lock().unwrap().is_some() {
        return -1;
    }
    e.core().position = frames;
    e.sh().position.store(frames, Ordering::Release);
    0
}

#[no_mangle]
pub unsafe extern "C" fn mcsm_mix_position(e: *const Engine) -> i64 {
    (*e).sh().position.load(Ordering::Acquire)
}

/// The next problem text into [out] (NUL-terminated); its length, 0 when
/// none.
#[no_mangle]
pub unsafe extern "C" fn mcsm_mix_problem(e: *const Engine, out: *mut u8, cap: i32) -> i32 {
    let e = &*e;
    let _l = e.problems_lock.lock();
    if let Some(p) = e.poster_problems.lock().unwrap().pop() {
        let n = p.len().min(cap.max(1) as usize - 1);
        std::ptr::copy_nonoverlapping(p.as_ptr(), out, n);
        *out.add(n) = 0;
        return n as i32;
    }
    match e.sh().problems.pop() {
        None => 0,
        Some(b) => {
            let n = b.iter().position(|&c| c == 0).unwrap_or(b.len()).min(cap.max(1) as usize - 1);
            std::ptr::copy_nonoverlapping(b.as_ptr(), out, n);
            *out.add(n) = 0;
            n as i32
        }
    }
}

unsafe fn device_render(ctx: *const c_void, out: &mut [f32]) {
    let e = &*(ctx as *const Engine);
    let sh = e.sh();
    let t0 = Instant::now();
    let wall = t0.duration_since(e.start).as_micros() as i64;
    let frames = (out.len() / 2) as i64;
    if sh.paused.load(Ordering::Relaxed) {
        out.fill(0.0);
        return;
    }
    e.render(out, true);
    if sh.muted.load(Ordering::Relaxed) {
        out.fill(0.0);
    }
    sh.consumed.fetch_add(frames, Ordering::AcqRel);
    let last = e.last_cb.swap(wall, Ordering::Relaxed);
    let _ = sh.stats.push(Stat {
        wall_us: wall,
        frames,
        render_us: t0.elapsed().as_micros() as i64,
        gap_us: if last == 0 { 0 } else { wall - last },
    });
}

/// Real time: starts the service thread and the output device. 0 on
/// success, else the platform's error.
#[no_mangle]
pub unsafe extern "C" fn mcsm_mix_start(e: *const Engine) -> i32 {
    let er = &*e;
    er.run.store(true, Ordering::Release);
    let ep = e as usize;
    let run = er.run.clone();
    let h = std::thread::Builder::new()
        .name("mcsm-mix-service".into())
        .spawn(move || service(&*(ep as *const Engine), &run));
    match h {
        Ok(h) => *er.service.lock().unwrap() = Some(h),
        Err(_) => return -3,
    }
    match device::Device::start(device_render, e as *const c_void, 1024) {
        Ok(d) => {
            *er.device.lock().unwrap() = Some(d);
            0
        }
        Err(code) => code,
    }
}

/// Audio frames handed to the device so far.
#[no_mangle]
pub unsafe extern "C" fn mcsm_mix_consumed(e: *const Engine) -> i64 {
    (*e).sh().consumed.load(Ordering::Acquire)
}

#[no_mangle]
pub unsafe extern "C" fn mcsm_mix_set_paused(e: *const Engine, paused: i32) {
    (*e).sh().paused.store(paused != 0, Ordering::Release);
}

#[no_mangle]
pub unsafe extern "C" fn mcsm_mix_set_muted(e: *const Engine, muted: i32) {
    (*e).sh().muted.store(muted != 0, Ordering::Release);
}

/// Up to [max] callback records into [out] (wall µs, frames, render µs, gap
/// µs each); the count.
#[no_mangle]
pub unsafe extern "C" fn mcsm_mix_stats(e: *const Engine, out: *mut i64, max: i32) -> i32 {
    let sh = (*e).sh();
    let mut n = 0;
    while n < max {
        let Some(s) = sh.stats.pop() else { break };
        let o = out.add(n as usize * 4);
        *o = s.wall_us;
        *o.add(1) = s.frames;
        *o.add(2) = s.render_us;
        *o.add(3) = s.gap_us;
        n += 1;
    }
    n
}

/// Frames streams read as silence since the last call.
#[no_mangle]
pub unsafe extern "C" fn mcsm_mix_missing(e: *const Engine) -> i64 {
    let sh = (*e).sh();
    let mut m = 0;
    for slot in &sh.slots {
        let p = slot.load(Ordering::Acquire);
        if p.is_null() || (*p).kind != Kind::Stream {
            continue;
        }
        for t in &(*p).taps {
            let t = t.load(Ordering::Acquire);
            if !t.is_null() {
                m += (sh.api.stream_take_missing)(t);
            }
        }
    }
    m
}

/// The arena: [bytes live, allocations it couldn't serve].
#[no_mangle]
pub unsafe extern "C" fn mcsm_mix_arena(e: *const Engine, out: *mut i64) {
    let a = &*(*e).arena;
    *out = a.live as i64;
    *out.add(1) = a.overflow as i64;
}
