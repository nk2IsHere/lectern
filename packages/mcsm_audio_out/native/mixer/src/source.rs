//! Sample sources (spec R4, R8): the decoded-audio cache's entries and
//! native streams, bound to the engine's waveform slots by the thread that
//! posts a start, read by the render thread, released by the collector.

use std::cell::UnsafeCell;
use std::ffi::{c_char, c_void, CString};
use std::ptr::null_mut;
use std::sync::atomic::{AtomicI32, AtomicI64, AtomicPtr, AtomicU8, Ordering};

use crate::ring::Spsc;

/// The C cache's and streams' entry points (mcsm_pcm_cache.c,
/// mcsm_stream.c), handed over by Dart at creation.
#[repr(C)]
#[derive(Clone, Copy)]
pub struct CacheApi {
    pub acquire: unsafe extern "C" fn(*const c_char) -> *mut c_void,
    pub state: unsafe extern "C" fn(*mut c_void) -> i32,
    pub wait: unsafe extern "C" fn(*mut c_void) -> i32,
    pub data: unsafe extern "C" fn(*mut c_void, *mut i64, *mut i32, *mut i32) -> *mut f32,
    pub release: unsafe extern "C" fn(*mut c_void),
    pub stream_open: unsafe extern "C" fn(*const c_char, f64) -> *mut c_void,
    pub stream_ready: unsafe extern "C" fn(*mut c_void) -> i32,
    pub stream_read: unsafe extern "C" fn(*mut c_void, *mut f32, i64, i64) -> i64,
    pub stream_take_missing: unsafe extern "C" fn(*mut c_void) -> i64,
    pub stream_close: unsafe extern "C" fn(*mut c_void),
}

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum Kind {
    Pcm,
    Stream,
    /// Not there (missing file, failed decode in capture): a problem when
    /// played, as the Dart loader's null.
    Failed,
}

pub const TAPS: usize = 4;

/// What only the render thread touches.
pub struct SrcRt {
    pub data: *const f32,
    pub frames: i64,
    pub channels: i64,
    pub rate: i64,
    pub taken: bool,
    pub users: i32,
    pub retired: bool,
    pub tstart: [i64; TAPS],
    pub tend: [i64; TAPS],
    pub tused: [i64; TAPS],
    pub ntaps: usize,
    pub clock: i64,
}

pub struct Src {
    pub kind: Kind,
    pub entry: *mut c_void,
    pub gen: i64,
    /// A voice line: owned by its instance, never bound to a slot.
    pub owned: bool,
    pub path: CString,
    /// 0 loading, 1 ready, 2 failed (published by the binder or the service
    /// thread with release order).
    pub ready: AtomicU8,
    pub pdata: AtomicPtr<f32>,
    pub pframes: AtomicI64,
    pub pchannels: AtomicI32,
    pub prate: AtomicI32,
    pub taps: [AtomicPtr<c_void>; TAPS],
    pub rt: UnsafeCell<SrcRt>,
    pub garbage: *const Spsc<*mut Src>,
}

unsafe impl Send for Src {}
unsafe impl Sync for Src {}

impl Src {
    pub fn new(
        kind: Kind,
        path: &str,
        gen: i64,
        frames: i64,
        channels: i64,
        rate: i64,
        garbage: &Spsc<*mut Src>,
    ) -> Box<Src> {
        Box::new(Src {
            kind,
            entry: null_mut(),
            gen,
            owned: false,
            path: CString::new(path).unwrap_or_default(),
            ready: AtomicU8::new(0),
            pdata: AtomicPtr::new(null_mut()),
            pframes: AtomicI64::new(0),
            pchannels: AtomicI32::new(0),
            prate: AtomicI32::new(0),
            taps: [const { AtomicPtr::new(null_mut()) }; TAPS],
            rt: UnsafeCell::new(SrcRt {
                data: std::ptr::null(),
                frames,
                channels,
                rate,
                taken: false,
                users: 0,
                retired: false,
                tstart: [0; TAPS],
                tend: [0; TAPS],
                tused: [0; TAPS],
                ntaps: if kind == Kind::Stream { 1 } else { 0 },
                clock: 0,
            }),
            garbage,
        })
    }

    /// The render thread's fields.
    #[allow(clippy::mut_from_ref)]
    pub unsafe fn rt(&self) -> &mut SrcRt {
        &mut *self.rt.get()
    }

    /// Publishes a decoded entry's data (state 1 ready, −1 failed).
    pub unsafe fn publish(&self, api: &CacheApi, state: i32) {
        if state == 1 {
            let (mut f, mut c, mut r) = (0i64, 0i32, 0i32);
            let p = (api.data)(self.entry, &mut f, &mut c, &mut r);
            self.pdata.store(p, Ordering::Relaxed);
            self.pframes.store(f, Ordering::Relaxed);
            self.pchannels.store(c, Ordering::Relaxed);
            self.prate.store(r, Ordering::Relaxed);
            self.ready.store(1, Ordering::Release);
        } else if state == -1 {
            self.ready.store(2, Ordering::Release);
        }
    }

    /// Releases what it holds (the collector; never the render thread).
    pub unsafe fn destroy(p: *mut Src, api: &CacheApi) {
        let s = Box::from_raw(p);
        if !s.entry.is_null() {
            (api.release)(s.entry);
        }
        for t in &s.taps {
            let t = t.load(Ordering::Acquire);
            if !t.is_null() {
                (api.stream_close)(t);
            }
        }
        drop(s);
    }
}

/// CachedPcmSource._take on the render thread: the decode's format replaces
/// the bank's once the data is there.
pub unsafe fn take(s: &Src) {
    let rt = s.rt();
    if rt.taken || s.kind != Kind::Pcm {
        return;
    }
    match s.ready.load(Ordering::Acquire) {
        1 => {
            rt.data = s.pdata.load(Ordering::Relaxed);
            rt.frames = s.pframes.load(Ordering::Relaxed);
            rt.channels = s.pchannels.load(Ordering::Relaxed) as i64;
            rt.rate = s.prate.load(Ordering::Relaxed) as i64;
            rt.taken = true;
        }
        2 => rt.taken = true,
        _ => {}
    }
}

/// pcmReady.
pub unsafe fn ready(s: &Src, api: &CacheApi) -> bool {
    match s.kind {
        Kind::Pcm => {
            take(s);
            s.rt().taken
        }
        Kind::Stream => {
            let t = s.taps[0].load(Ordering::Acquire);
            !t.is_null() && (api.stream_ready)(t) != 0
        }
        Kind::Failed => true,
    }
}

/// A voice stops reading [s]: a retired binding nobody reads goes to the
/// collector.
pub unsafe fn unuse(s: *mut Src) {
    let src = &*s;
    if src.owned {
        return;
    }
    let rt = src.rt();
    rt.users -= 1;
    if rt.users <= 0 && rt.retired {
        let _ = (*src.garbage).push(s);
    }
}

pub unsafe fn use_(s: *mut Src) {
    if !(*s).owned {
        (*s).rt().users += 1;
    }
}
