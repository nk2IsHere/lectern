//! The main thread's QueryPerformanceCounter, stepped with the frames while
//! a fixed dt is set: S2's engine times some things by it directly, apart
//! from the tick's dt (a dialog Wait's time condition laps QPC,
//! docs/formats/s2/exe.md "Tick"), so at the harness's fixed dt they would
//! follow the host's speed. Each frame begins one fixed dt of counts after
//! the last; within a frame every call advances the count by 1 µs, so a
//! loop that polls the clock still ends. Other threads read the real
//! counter.

use std::sync::atomic::{AtomicBool, AtomicI64, AtomicU32, AtomicUsize, Ordering};

use windows::Win32::System::Performance::{QueryPerformanceCounter, QueryPerformanceFrequency};
use windows::Win32::System::Threading::GetCurrentThreadId;

use crate::exe;

static ORIG: AtomicUsize = AtomicUsize::new(0);
static MAIN: AtomicU32 = AtomicU32::new(0);
static ACTIVE: AtomicBool = AtomicBool::new(false);
static FREQ: AtomicI64 = AtomicI64::new(0);
static BASE: AtomicI64 = AtomicI64::new(0);
static NOW: AtomicI64 = AtomicI64::new(0);

/// Points the exe's QueryPerformanceCounter import at [`qpc`]; called on
/// the main thread before the main loop.
pub fn install() {
    // SAFETY: plain Win32 queries on the calling thread.
    unsafe {
        MAIN.store(GetCurrentThreadId(), Ordering::SeqCst);
        let mut f = 0i64;
        let _ = QueryPerformanceFrequency(&mut f);
        FREQ.store(f, Ordering::SeqCst);
    }
    let slot = exe::a().iat_qpc;
    if let Some(cur) = exe::read_u64(slot).map(|v| v as usize) {
        ORIG.store(cur, Ordering::SeqCst);
        exe::write(slot, &(qpc as usize).to_le_bytes());
    }
}

/// Before each frame: with a fixed dt the main thread's counter starts the
/// frame one fixed dt after the last frame's start.
pub fn frame_begin() {
    let fixed = exe::read_f32(exe::a().fixed_dt).unwrap_or(0.0);
    if fixed <= 0.0 {
        ACTIVE.store(false, Ordering::SeqCst);
        return;
    }
    if !ACTIVE.load(Ordering::SeqCst) {
        BASE.store(real(), Ordering::SeqCst);
        ACTIVE.store(true, Ordering::SeqCst);
    }
    let step = (fixed as f64 * FREQ.load(Ordering::SeqCst) as f64).round() as i64;
    let b = BASE.fetch_add(step, Ordering::SeqCst) + step;
    NOW.store(b, Ordering::SeqCst);
}

fn real() -> i64 {
    let mut v = 0i64;
    // SAFETY: the stored original import, QueryPerformanceCounter's signature.
    let f: unsafe extern "system" fn(*mut i64) -> i32 =
        unsafe { std::mem::transmute(ORIG.load(Ordering::SeqCst)) };
    if ORIG.load(Ordering::SeqCst) == 0 {
        // SAFETY: the system's own counter into our local.
        let _ = unsafe { QueryPerformanceCounter(&mut v) };
        return v;
    }
    // SAFETY: as above, into our local.
    unsafe { f(&mut v) };
    v
}

/// The import's replacement.
unsafe extern "system" fn qpc(out: *mut i64) -> i32 {
    // SAFETY: GetCurrentThreadId has no preconditions.
    let main = unsafe { GetCurrentThreadId() } == MAIN.load(Ordering::SeqCst);
    let v = if main && ACTIVE.load(Ordering::SeqCst) {
        let us = (FREQ.load(Ordering::SeqCst) / 1_000_000).max(1);
        NOW.fetch_add(us, Ordering::SeqCst) + us
    } else {
        real()
    };
    if !out.is_null() {
        // SAFETY: the caller's out pointer, as QueryPerformanceCounter takes it.
        unsafe { *out = v };
    }
    1
}
