//! Memory for the render thread (spec R3): the crate's global allocator
//! serves a thread that has entered an engine (`enter`) from that engine's
//! arena — one reservation made up front, power-of-two size classes with
//! free lists, no locks, no system calls — and every other thread from the
//! system allocator. A system block freed on a render thread is handed to
//! the collector (`collect_deferred`) instead of freed there.

use std::alloc::{GlobalAlloc, Layout, System};
use std::cell::Cell;
use std::ptr::null_mut;
use std::sync::atomic::{AtomicPtr, AtomicU8, AtomicUsize, Ordering};

const HDR: usize = 16;
const MIN_CLASS: u32 = 5;
const CLASSES: usize = 48;

pub struct Arena {
    base: *mut u8,
    cap: usize,
    top: usize,
    free: [*mut u8; CLASSES],
    /// Bytes handed out and not freed.
    pub live: usize,
    /// Allocations the arena couldn't serve (served by the system instead).
    pub overflow: usize,
}

unsafe impl Send for Arena {}

impl Arena {
    /// Reserves [cap] bytes (pages are committed as they are first touched).
    pub fn new(cap: usize) -> Option<Box<Arena>> {
        let layout = Layout::from_size_align(cap, 4096).ok()?;
        let base = unsafe { System.alloc(layout) };
        if base.is_null() {
            return None;
        }
        let a = Box::new(Arena { base, cap, top: 0, free: [null_mut(); CLASSES], live: 0, overflow: 0 });
        register(&*a as *const Arena as *mut Arena);
        Some(a)
    }

    fn contains(&self, p: *mut u8) -> bool {
        let p = p as usize;
        p >= self.base as usize && p < self.base as usize + self.cap
    }

    unsafe fn alloc(&mut self, size: usize) -> *mut u8 {
        let need = size.max(1) + HDR;
        let mut cls = MIN_CLASS;
        while (1usize << cls) < need {
            cls += 1;
        }
        if cls as usize >= CLASSES {
            return null_mut();
        }
        let block = 1usize << cls;
        let h = if !self.free[cls as usize].is_null() {
            let h = self.free[cls as usize];
            self.free[cls as usize] = *(h.add(HDR) as *mut *mut u8);
            h
        } else {
            if self.top + block > self.cap {
                return null_mut();
            }
            let h = self.base.add(self.top);
            self.top += block;
            h
        };
        *(h as *mut u32) = cls;
        self.live += block;
        h.add(HDR)
    }

    unsafe fn dealloc(&mut self, p: *mut u8) {
        let h = p.sub(HDR);
        let cls = *(h as *const u32);
        self.live -= 1usize << cls;
        *(p as *mut *mut u8) = self.free[cls as usize];
        self.free[cls as usize] = h;
    }

    unsafe fn usable(&self, p: *mut u8) -> usize {
        (1usize << *(p.sub(HDR) as *const u32)) - HDR
    }
}

impl Drop for Arena {
    fn drop(&mut self) {
        unregister(self as *mut Arena);
        unsafe { System.dealloc(self.base, Layout::from_size_align_unchecked(self.cap, 4096)) };
    }
}

// Arenas by address, so a block freed outside its render (an engine's
// teardown) finds its arena.
const MAX_ARENAS: usize = 64;
static ARENAS: [AtomicPtr<Arena>; MAX_ARENAS] = [const { AtomicPtr::new(null_mut()) }; MAX_ARENAS];

fn register(a: *mut Arena) {
    for slot in ARENAS.iter() {
        if slot.compare_exchange(null_mut(), a, Ordering::AcqRel, Ordering::Acquire).is_ok() {
            return;
        }
    }
}

fn unregister(a: *mut Arena) {
    for slot in ARENAS.iter() {
        let _ = slot.compare_exchange(a, null_mut(), Ordering::AcqRel, Ordering::Acquire);
    }
}

fn owner(p: *mut u8) -> *mut Arena {
    let cur = CUR.with(|c| c.get());
    if !cur.is_null() && unsafe { (*cur).contains(p) } {
        return cur;
    }
    for slot in ARENAS.iter() {
        let a = slot.load(Ordering::Acquire);
        if !a.is_null() && unsafe { (*a).contains(p) } {
            return a;
        }
    }
    null_mut()
}

thread_local! {
    static CUR: Cell<*mut Arena> = const { Cell::new(null_mut()) };
    static RT: Cell<bool> = const { Cell::new(false) };
}

/// While the guard lives, this thread allocates from [arena]; [realtime]
/// also hands system frees to the collector.
pub struct Enter {
    prev: *mut Arena,
    prev_rt: bool,
}

pub fn enter(arena: *mut Arena, realtime: bool) -> Enter {
    let prev = CUR.with(|c| c.replace(arena));
    let prev_rt = RT.with(|c| c.replace(realtime));
    Enter { prev, prev_rt }
}

impl Drop for Enter {
    fn drop(&mut self) {
        CUR.with(|c| c.set(self.prev));
        RT.with(|c| c.set(self.prev_rt));
    }
}

// System blocks freed on a render thread, for the collector.
const DEFER: usize = 4096;
struct Deferred {
    state: AtomicU8, // 0 free, 1 writing, 2 full, 3 reading
    ptr: AtomicPtr<u8>,
    size: AtomicUsize,
    align: AtomicUsize,
}
static DEFERRED: [Deferred; DEFER] = [const {
    Deferred {
        state: AtomicU8::new(0),
        ptr: AtomicPtr::new(null_mut()),
        size: AtomicUsize::new(0),
        align: AtomicUsize::new(0),
    }
}; DEFER];
static LEAKED: AtomicUsize = AtomicUsize::new(0);

fn defer(p: *mut u8, layout: Layout) {
    for d in DEFERRED.iter() {
        if d.state.compare_exchange(0, 1, Ordering::AcqRel, Ordering::Relaxed).is_ok() {
            d.ptr.store(p, Ordering::Relaxed);
            d.size.store(layout.size(), Ordering::Relaxed);
            d.align.store(layout.align(), Ordering::Relaxed);
            d.state.store(2, Ordering::Release);
            return;
        }
    }
    LEAKED.fetch_add(1, Ordering::Relaxed);
}

/// Frees the system blocks render threads handed over (any non-render thread).
pub fn collect_deferred() {
    for d in DEFERRED.iter() {
        if d.state.compare_exchange(2, 3, Ordering::AcqRel, Ordering::Relaxed).is_ok() {
            let p = d.ptr.load(Ordering::Relaxed);
            let layout = unsafe {
                Layout::from_size_align_unchecked(d.size.load(Ordering::Relaxed), d.align.load(Ordering::Relaxed))
            };
            unsafe { System.dealloc(p, layout) };
            d.state.store(0, Ordering::Release);
        }
    }
}

pub struct MixAlloc;

unsafe impl GlobalAlloc for MixAlloc {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        let cur = CUR.with(|c| c.get());
        if !cur.is_null() && layout.align() <= HDR {
            let p = (*cur).alloc(layout.size());
            if !p.is_null() {
                return p;
            }
            (*cur).overflow += 1;
        }
        System.alloc(layout)
    }

    unsafe fn alloc_zeroed(&self, layout: Layout) -> *mut u8 {
        let cur = CUR.with(|c| c.get());
        if !cur.is_null() && layout.align() <= HDR {
            let p = (*cur).alloc(layout.size());
            if !p.is_null() {
                std::ptr::write_bytes(p, 0, layout.size());
                return p;
            }
            (*cur).overflow += 1;
        }
        System.alloc_zeroed(layout)
    }

    unsafe fn dealloc(&self, p: *mut u8, layout: Layout) {
        let a = owner(p);
        if !a.is_null() {
            (*a).dealloc(p);
        } else if RT.with(|c| c.get()) {
            defer(p, layout);
        } else {
            System.dealloc(p, layout);
        }
    }

    unsafe fn realloc(&self, p: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
        let a = owner(p);
        if !a.is_null() && (*a).usable(p) >= new_size {
            return p;
        }
        let new_layout = Layout::from_size_align_unchecked(new_size, layout.align());
        let q = self.alloc(new_layout);
        if !q.is_null() {
            std::ptr::copy_nonoverlapping(p, q, layout.size().min(new_size));
            self.dealloc(p, layout);
        }
        q
    }
}
