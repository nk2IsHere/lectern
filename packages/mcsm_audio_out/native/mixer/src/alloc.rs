//! Memory for the render thread (spec R3): the crate's global allocator
//! serves a thread that has entered an engine ([enter]) from that engine's
//! arena — one reservation made up front, power-of-two size classes with
//! free lists, no locks, no system calls — and every other thread from the
//! system allocator. A system block freed on a render thread is handed to
//! the collector ([collect_deferred]) instead of freed there.
//!
//! This module and the FFI layer are the only places with `unsafe`
//! (docs/memory/decision-native-rust.md).
//!
//! The arena's invariant: its free lists and top are only touched by the
//! one thread inside it at a time — the render thread (the device's
//! callback, or the lockstep caller under the engine's lock) — or, once the
//! render has stopped, by the thread tearing the engine down. Blocks of the
//! arena never leave the render: everything the render hands to other
//! threads (records, problems) is plain data, and sources are allocated by
//! the posters.

use std::alloc::{GlobalAlloc, Layout, System};
use std::cell::{Cell, UnsafeCell};
use std::ptr::{null_mut, NonNull};
use std::sync::atomic::{AtomicPtr, AtomicU8, AtomicUsize, Ordering};

const HDR: usize = 16;
const MIN_CLASS: u32 = 5;
const CLASSES: usize = 48;

pub struct Arena {
    base: *mut u8,
    cap: usize,
    /// Only its one thread touches it (the invariant).
    state: UnsafeCell<State>,
    /// Bytes handed out and not freed.
    live: AtomicUsize,
    /// Allocations the arena couldn't serve (served by the system instead).
    overflow: AtomicUsize,
}

struct State {
    top: usize,
    free: [*mut u8; CLASSES],
}

impl Arena {
    fn contains(&self, p: *mut u8) -> bool {
        let p = p as usize;
        p >= self.base as usize && p < self.base as usize + self.cap
    }

    /// [p] (a payload of this arena) with the reservation's provenance: a
    /// caller's pointer only covers its payload, not the header before it.
    fn own(&self, p: *mut u8) -> *mut u8 {
        self.base.with_addr(p.addr())
    }

    /// # Safety
    /// The caller is the arena's one thread (the module's invariant).
    unsafe fn alloc(&self, size: usize) -> *mut u8 {
        // SAFETY: the caller's contract: no other reference to the state.
        let st = unsafe { &mut *self.state.get() };
        let need = size.max(1) + HDR;
        let mut cls = MIN_CLASS;
        while (1usize << cls) < need {
            cls += 1;
        }
        if cls as usize >= CLASSES {
            return null_mut();
        }
        let block = 1usize << cls;
        let h = if !st.free[cls as usize].is_null() {
            let h = st.free[cls as usize];
            // SAFETY: a free block of this class holds the next free block's
            // header address in its first word past the header (`dealloc`).
            st.free[cls as usize] = unsafe { *(h.add(HDR) as *mut *mut u8) };
            h
        } else {
            if st.top + block > self.cap {
                return null_mut();
            }
            // SAFETY: top + block ≤ cap: inside the reservation.
            let h = unsafe { self.base.add(st.top) };
            st.top += block;
            h
        };
        // SAFETY: `h` starts a block of `block` ≥ 32 bytes, 16-aligned (the
        // base is page-aligned, blocks are powers of two from 32): the header
        // fits, and the payload starts HDR bytes in.
        unsafe {
            *(h as *mut u32) = cls;
            self.live.fetch_add(block, Ordering::Relaxed);
            h.add(HDR)
        }
    }

    /// # Safety
    /// [p] came from this arena's `alloc` and is freed once; the caller is
    /// the arena's one thread.
    unsafe fn dealloc(&self, p: *mut u8) {
        // SAFETY: the caller's contract: no other reference to the state;
        // `p` is a payload, its header HDR bytes before it holds the class,
        // and the payload has room for a pointer (≥ 16 bytes).
        unsafe {
            let st = &mut *self.state.get();
            // The header through the reservation's provenance; the link
            // into the payload through the caller's.
            let h = self.own(p).sub(HDR);
            let cls = *(h as *const u32);
            self.live.fetch_sub(1usize << cls, Ordering::Relaxed);
            *(p as *mut *mut u8) = st.free[cls as usize];
            st.free[cls as usize] = h;
        }
    }

    /// # Safety
    /// [p] is a live payload of this arena.
    unsafe fn usable(&self, p: *mut u8) -> usize {
        // SAFETY: the caller's contract: its header holds the class.
        (1usize << unsafe { *(self.own(p).sub(HDR) as *const u32) }) - HDR
    }
}

/// An engine's arena, owned: registered while it lives, so a block freed
/// outside the render (an engine's teardown) finds it.
pub struct ArenaBox(NonNull<Arena>);

// SAFETY: the arena's mutable state is only touched under the module's
// invariant (one thread inside at a time); what other threads read through
// the box (`live`, `overflow`) is atomic.
unsafe impl Send for ArenaBox {}
// SAFETY: as for Send.
unsafe impl Sync for ArenaBox {}

impl ArenaBox {
    /// Reserves [cap] bytes (pages are committed as they are first touched).
    pub fn new(cap: usize) -> Option<ArenaBox> {
        let layout = Layout::from_size_align(cap, 4096).ok()?;
        // SAFETY: a non-zero size (callers ask for MiBs) and a valid layout.
        let base = unsafe { System.alloc(layout) };
        if base.is_null() {
            return None;
        }
        let a = Box::new(Arena {
            base,
            cap,
            state: UnsafeCell::new(State { top: 0, free: [null_mut(); CLASSES] }),
            live: AtomicUsize::new(0),
            overflow: AtomicUsize::new(0),
        });
        let p = NonNull::from(Box::leak(a));
        register(p.as_ptr());
        Some(ArenaBox(p))
    }

    fn get(&self) -> &Arena {
        // SAFETY: the box owns a live arena; its mutable state is behind an
        // UnsafeCell.
        unsafe { self.0.as_ref() }
    }

    /// Bytes handed out and not freed.
    pub fn live(&self) -> usize {
        self.get().live.load(Ordering::Relaxed)
    }

    /// Allocations the arena couldn't serve.
    pub fn overflow(&self) -> usize {
        self.get().overflow.load(Ordering::Relaxed)
    }
}

impl Drop for ArenaBox {
    fn drop(&mut self) {
        unregister(self.0.as_ptr());
        // SAFETY: the box made the arena with Box and its reservation with
        // this layout; nothing allocates from it any more (whoever entered
        // it held the box), and it is unregistered.
        unsafe {
            let a = Box::from_raw(self.0.as_ptr());
            System.dealloc(a.base, Layout::from_size_align_unchecked(a.cap, 4096));
        }
    }
}

// Arenas by address, so a block freed outside its render finds its arena.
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

/// The arena [p] belongs to, or null.
fn owner(p: *mut u8) -> *const Arena {
    let cur = CUR.with(|c| c.get());
    // SAFETY: a current arena is alive while its `Enter` guard is (the
    // guard borrows the box).
    if !cur.is_null() && unsafe { (*cur).contains(p) } {
        return cur;
    }
    for slot in ARENAS.iter() {
        let a = slot.load(Ordering::Acquire);
        // SAFETY: a registered arena is alive until its box unregisters it
        // (engines are torn down after their render stops).
        if !a.is_null() && unsafe { (*a).contains(p) } {
            return a;
        }
    }
    null_mut()
}

thread_local! {
    static CUR: Cell<*const Arena> = const { Cell::new(std::ptr::null()) };
    static RT: Cell<bool> = const { Cell::new(false) };
}

/// While the guard lives, this thread allocates from the arena; [realtime]
/// also hands system frees to the collector.
pub struct Enter<'a> {
    prev: *const Arena,
    prev_rt: bool,
    _arena: std::marker::PhantomData<&'a ArenaBox>,
}

/// Enters [arena] on this thread (the caller is the arena's one thread
/// until the guard drops: the render, or the engine's setup and teardown).
pub fn enter(arena: &ArenaBox, realtime: bool) -> Enter<'_> {
    let prev = CUR.with(|c| c.replace(arena.0.as_ptr().cast_const()));
    let prev_rt = RT.with(|c| c.replace(realtime));
    Enter { prev, prev_rt, _arena: std::marker::PhantomData }
}

impl Drop for Enter<'_> {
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

/// Frees the system blocks render threads handed over (any non-render
/// thread).
pub fn collect_deferred() {
    for d in DEFERRED.iter() {
        if d.state.compare_exchange(2, 3, Ordering::AcqRel, Ordering::Relaxed).is_ok() {
            let p = d.ptr.load(Ordering::Relaxed);
            // SAFETY: the slot holds a system block and the layout it was
            // allocated with (stored by `defer` before it published the
            // slot); taking the slot (2 → 3) makes this its only free.
            unsafe {
                let layout =
                    Layout::from_size_align_unchecked(d.size.load(Ordering::Relaxed), d.align.load(Ordering::Relaxed));
                System.dealloc(p, layout);
            }
            d.state.store(0, Ordering::Release);
        }
    }
}

pub struct MixAlloc;

// SAFETY: blocks come from the current arena (aligned to 16, which every
// layout served from it needs at most) or the system allocator, and every
// free goes back to where its block came from (`owner`).
unsafe impl GlobalAlloc for MixAlloc {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        let cur = CUR.with(|c| c.get());
        if !cur.is_null() && layout.align() <= HDR {
            // SAFETY: this thread entered the arena, which is alive while
            // entered.
            let a = unsafe { &*cur };
            // SAFETY: this thread is the arena's one thread (the invariant).
            let p = unsafe { a.alloc(layout.size()) };
            if !p.is_null() {
                return p;
            }
            a.overflow.fetch_add(1, Ordering::Relaxed);
        }
        // SAFETY: the caller's layout (non-zero size, GlobalAlloc's rule).
        unsafe { System.alloc(layout) }
    }

    unsafe fn alloc_zeroed(&self, layout: Layout) -> *mut u8 {
        let cur = CUR.with(|c| c.get());
        if !cur.is_null() && layout.align() <= HDR {
            // SAFETY: as in `alloc`.
            let a = unsafe { &*cur };
            // SAFETY: as in `alloc`; the block has room for the size.
            unsafe {
                let p = a.alloc(layout.size());
                if !p.is_null() {
                    std::ptr::write_bytes(p, 0, layout.size());
                    return p;
                }
            }
            a.overflow.fetch_add(1, Ordering::Relaxed);
        }
        // SAFETY: as in `alloc`.
        unsafe { System.alloc_zeroed(layout) }
    }

    unsafe fn dealloc(&self, p: *mut u8, layout: Layout) {
        let a = owner(p);
        if !a.is_null() {
            // SAFETY: `p` is a block of arena `a` (by address), freed once
            // (the caller's contract), on its one thread (the invariant).
            unsafe { (*a).dealloc(p) };
        } else if RT.with(|c| c.get()) {
            defer(p, layout);
        } else {
            // SAFETY: a system block with its layout (the caller's contract).
            unsafe { System.dealloc(p, layout) };
        }
    }

    unsafe fn realloc(&self, p: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
        let a = owner(p);
        // SAFETY: `p` is a live block of arena `a` (the caller's contract).
        if !a.is_null() && unsafe { (*a).usable(p) } >= new_size {
            return p;
        }
        // SAFETY: GlobalAlloc's rules: the new size is non-zero and fits
        // the alignment's limits.
        let new_layout = unsafe { Layout::from_size_align_unchecked(new_size, layout.align()) };
        // SAFETY: as in `alloc`.
        let q = unsafe { self.alloc(new_layout) };
        if !q.is_null() {
            // SAFETY: both blocks hold at least the copied bytes and are
            // distinct; `p` is freed once, with its own layout.
            unsafe {
                std::ptr::copy_nonoverlapping(p, q, layout.size().min(new_size));
                self.dealloc(p, layout);
            }
        }
        q
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_entered_thread_allocates_from_its_arena() {
        let arena = ArenaBox::new(1 << 20).unwrap();
        let v: Vec<u64> = {
            let _g = enter(&arena, false);
            let v: Vec<u64> = (0..100).collect();
            assert!(arena.get().contains(v.as_ptr() as *mut u8));
            assert!(arena.live() >= 800);
            v
        };
        // Freed outside: it finds its arena.
        drop(v);
        assert_eq!(arena.live(), 0);
        // Not entered: the system's.
        let w = vec![1u8; 64];
        assert!(!arena.get().contains(w.as_ptr() as *mut u8));
    }

    #[test]
    fn blocks_are_reused_and_overflow_goes_to_the_system() {
        let arena = ArenaBox::new(1 << 12).unwrap();
        let _g = enter(&arena, false);
        let a = Box::new([0u8; 100]);
        let pa = &*a as *const _ as usize;
        drop(a);
        let b = Box::new([1u8; 100]);
        assert_eq!(&*b as *const _ as usize, pa);
        // Bigger than the arena: the system serves it.
        let big = vec![0u8; 1 << 13];
        assert_eq!(arena.overflow(), 1);
        drop(big);
        drop(b);
        let mut grow: Vec<u32> = Vec::new();
        for i in 0..200 {
            grow.push(i);
        }
        assert_eq!(grow.iter().sum::<u32>(), 199 * 200 / 2);
    }

    #[test]
    fn a_realtime_thread_defers_system_frees() {
        let arena = ArenaBox::new(1 << 16).unwrap();
        let sys = vec![7u8; 256];
        {
            let _g = enter(&arena, true);
            drop(sys);
        }
        collect_deferred();
    }
}
