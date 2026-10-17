//! Memory for the render thread (spec R3): the crate's global allocator
//! serves a thread that has entered an engine ([enter]) from that engine's
//! arena — one region reserved up front, managed by `rlsf`'s TLSF
//! allocator (constant time, no locks, no system calls) — and every other
//! thread from the system allocator.
//!
//! Debug builds check the rule: the system allocator is reached through
//! `assert_no_alloc`'s wrapper, so a system allocation or free inside the
//! render (`Renderer::render` runs under `assert_no_alloc`) aborts. Release
//! builds count them instead ([ArenaBox::system]).
//!
//! This module and the FFI layer are the only places with `unsafe`
//! (docs/memory/decision-native-rust.md).
//!
//! Miri checks this under Tree Borrows (`-Zmiri-tree-borrows`): TLSF reads
//! a block's header just before the payload and writes its free-list links
//! into the payload, both through the pointer it is handed. Stacked Borrows
//! has no pointer that allows both (the caller's covers only the payload;
//! the region's conflicts with a `Box`'s protector while it is freed).
//!
//! Blocks of an arena can be freed by other threads (a stream's state the
//! feeder thread drops last, an engine's teardown), so the allocator state
//! is behind a spin lock: uncontended in the render (one atomic swap), held
//! only for a TLSF call. An arena whose box is dropped while blocks are
//! still live stays registered and is freed with its last block, so a late
//! free never reaches the system allocator with an arena address (the
//! 2026-10-17 "pointer being freed was not allocated" crash on the
//! mcsm-stream-feeder thread after "Launcher").

use std::alloc::{GlobalAlloc, Layout};
use std::cell::{Cell, UnsafeCell};
use std::ptr::{null_mut, NonNull};
use std::sync::atomic::{AtomicBool, AtomicPtr, AtomicUsize, Ordering};

/// The system allocator; in debug builds behind `assert_no_alloc`'s check.
#[cfg(debug_assertions)]
static SYSTEM: assert_no_alloc::AllocDisabler = assert_no_alloc::AllocDisabler;
#[cfg(not(debug_assertions))]
static SYSTEM: std::alloc::System = std::alloc::System;

/// TLSF over the region: blocks up to 32 << 28 bytes, 8 second-level
/// classes per power of two.
type Tlsf = rlsf::Tlsf<'static, u32, u32, 28, 8>;

const REGION_ALIGN: usize = 4096;

pub struct Arena {
    base: NonNull<u8>,
    cap: usize,
    /// Touched only under [lock].
    tlsf: UnsafeCell<Tlsf>,
    lock: AtomicBool,
    /// The box was dropped with blocks still live: the last free frees it.
    orphaned: AtomicBool,
    /// Bytes handed out and not freed (as asked for).
    live: AtomicUsize,
    /// System allocator calls made inside the render (allocations the arena
    /// couldn't serve, frees of system blocks).
    system: AtomicUsize,
}

impl Arena {
    fn contains(&self, p: *mut u8) -> bool {
        let (p, b) = (p as usize, self.base.as_ptr() as usize);
        p >= b && p < b + self.cap
    }

    /// Runs [f] on the allocator state, under the lock.
    ///
    /// # Safety
    /// [f] doesn't allocate through the global allocator (it is TLSF's own
    /// code), so it can't re-enter the lock.
    unsafe fn with<T>(&self, f: impl FnOnce(&mut Tlsf) -> T) -> T {
        while self.lock.compare_exchange_weak(false, true, Ordering::Acquire, Ordering::Relaxed).is_err() {
            std::hint::spin_loop();
        }
        // SAFETY: the lock is held: no other reference to the state while
        // `f` runs.
        let r = f(unsafe { &mut *self.tlsf.get() });
        self.lock.store(false, Ordering::Release);
        r
    }

    /// # Safety
    /// The arena is alive (registered or entered).
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        // SAFETY: the caller's contract.
        match unsafe { self.with(|t| t.allocate(layout)) } {
            Some(p) => {
                self.live.fetch_add(layout.size(), Ordering::Relaxed);
                p.as_ptr()
            }
            None => null_mut(),
        }
    }

    /// # Safety
    /// [p] came from this arena with [layout] and is freed once.
    unsafe fn dealloc(&self, p: *mut u8, layout: Layout) {
        let p = NonNull::new(p).expect("a live block");
        // SAFETY: the caller's contract: a live block of this arena's TLSF,
        // allocated with this alignment.
        unsafe { self.with(|t| t.deallocate(p, layout.align())) };
        let before = self.live.fetch_sub(layout.size(), Ordering::AcqRel);
        if before == layout.size() && self.orphaned.swap(false, Ordering::AcqRel) {
            // The last block of an arena whose box is gone.
            // SAFETY: orphaned and empty: nothing refers to it any more, and
            // the swap made this the one call that frees it.
            unsafe { free_arena(NonNull::from(self).as_ptr()) };
        }
    }

    /// Grows or shrinks [p] inside the arena (in place when TLSF can); null
    /// when the arena has no room, [p] then left as it was.
    ///
    /// # Safety
    /// As `dealloc` for [p] with [old]; [new] has [old]'s alignment and a
    /// non-zero size.
    unsafe fn realloc(&self, p: *mut u8, old: Layout, new: Layout) -> *mut u8 {
        let p = NonNull::new(p).expect("a live block");
        // SAFETY: the caller's contract.
        match unsafe { self.with(|t| t.reallocate(p, new)) } {
            Some(q) => {
                self.live.fetch_sub(old.size(), Ordering::Relaxed);
                self.live.fetch_add(new.size(), Ordering::Relaxed);
                q.as_ptr()
            }
            None => null_mut(),
        }
    }
}

/// An engine's arena, owned: registered while it lives, so a block freed
/// outside the render (an engine's teardown) finds it.
pub struct ArenaBox(NonNull<Arena>);

// SAFETY: the arena's allocator state is only touched under the module's
// lock (`Arena::with`); what other threads read through
// the box (`live`, `system`) is atomic.
unsafe impl Send for ArenaBox {}
// SAFETY: as for Send.
unsafe impl Sync for ArenaBox {}

impl ArenaBox {
    /// Reserves [cap] bytes (pages are committed as they are first touched
    /// on macOS and Linux; Windows commits the reservation).
    pub fn new(cap: usize) -> Option<ArenaBox> {
        let layout = Layout::from_size_align(cap, REGION_ALIGN).ok()?;
        // SAFETY: a non-zero size (callers ask for MiBs) and a valid layout.
        let base = NonNull::new(unsafe { SYSTEM.alloc(layout) })?;
        let mut tlsf = Tlsf::new();
        // SAFETY: the region is ours, unused, valid for `cap` bytes, and
        // outlives the TLSF (both are freed together by the box's drop).
        unsafe { tlsf.insert_free_block_ptr(NonNull::slice_from_raw_parts(base, cap)) };
        let a = Box::new(Arena {
            base,
            cap,
            tlsf: UnsafeCell::new(tlsf),
            lock: AtomicBool::new(false),
            orphaned: AtomicBool::new(false),
            live: AtomicUsize::new(0),
            system: AtomicUsize::new(0),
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

    /// System allocator calls made inside the render.
    pub fn system(&self) -> usize {
        self.get().system.load(Ordering::Relaxed)
    }
}

impl Drop for ArenaBox {
    fn drop(&mut self) {
        let a = self.get();
        // Blocks still live (freed later by other threads): the arena stays
        // registered and its last free frees it. Re-checked after marking, so
        // a free racing this drop can't leave it orphaned and empty.
        a.orphaned.store(true, Ordering::Release);
        if a.live.load(Ordering::Acquire) != 0 || !a.orphaned.swap(false, Ordering::AcqRel) {
            return;
        }
        // SAFETY: empty, and the swap made this the one call that frees it.
        unsafe { free_arena(self.0.as_ptr()) };
    }
}

/// Unregisters and frees arena [a] with its region.
///
/// # Safety
/// [a] was made by `ArenaBox::new`, has no live blocks, and is freed once.
unsafe fn free_arena(a: *mut Arena) {
    unregister(a);
    // SAFETY: the caller's contract: made with Box, its region with this
    // layout, and nothing refers to either any more.
    unsafe {
        let a = Box::from_raw(a);
        SYSTEM.dealloc(a.base.as_ptr(), Layout::from_size_align_unchecked(a.cap, REGION_ALIGN));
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

/// The arena [p] belongs to, if any.
fn owner<'a>(p: *mut u8) -> Option<&'a Arena> {
    // SAFETY: a current arena is alive while its `Enter` guard is (the
    // guard borrows the box).
    if let Some(cur) = current().map(|a| unsafe { &*a }) {
        if cur.contains(p) {
            return Some(cur);
        }
    }
    ARENAS.iter().find_map(|slot| {
        let a = slot.load(Ordering::Acquire);
        // SAFETY: a registered arena is alive until its box unregisters it
        // (engines are torn down after their render stops).
        (!a.is_null()).then(|| unsafe { &*a }).filter(|a| a.contains(p))
    })
}

thread_local! {
    static CUR: Cell<*const Arena> = const { Cell::new(std::ptr::null()) };
}

fn current() -> Option<*const Arena> {
    let cur = CUR.with(|c| c.get());
    (!cur.is_null()).then_some(cur)
}

/// While the guard lives, this thread allocates from the arena.
pub struct Enter<'a> {
    prev: *const Arena,
    _arena: std::marker::PhantomData<&'a ArenaBox>,
}

/// Enters [arena] on this thread (the caller is the arena's one thread
/// until the guard drops: the render, or the engine's setup and teardown).
pub fn enter(arena: &ArenaBox) -> Enter<'_> {
    let prev = CUR.with(|c| c.replace(arena.0.as_ptr().cast_const()));
    Enter { prev, _arena: std::marker::PhantomData }
}

impl Drop for Enter<'_> {
    fn drop(&mut self) {
        CUR.with(|c| c.set(self.prev));
    }
}

pub struct MixAlloc;

/// The entered arena, if any.
///
/// # Safety
/// The returned reference is only used while the thread stays entered.
unsafe fn entered<'a>() -> Option<&'a Arena> {
    // SAFETY: an entered arena is alive while its guard is.
    current().map(|a| unsafe { &*a })
}

// SAFETY: blocks come from the current arena (TLSF honours any layout) or
// the system allocator, and every free and resize goes to where its block
// came from (`owner`).
unsafe impl GlobalAlloc for MixAlloc {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        // SAFETY: used within this call, on the entered thread.
        if let Some(a) = unsafe { entered() } {
            // SAFETY: the entered arena is alive while its guard is; its
            // state is behind its lock.
            let p = unsafe { a.alloc(layout) };
            if !p.is_null() {
                return p;
            }
            a.system.fetch_add(1, Ordering::Relaxed);
        }
        // SAFETY: the caller's layout (non-zero size, GlobalAlloc's rule).
        unsafe { SYSTEM.alloc(layout) }
    }

    unsafe fn dealloc(&self, p: *mut u8, layout: Layout) {
        match owner(p) {
            // SAFETY: `p` is a block of arena `a` (by address) with this
            // layout, freed once (the caller's contract); its state is behind its lock
            // (the invariant).
            Some(a) => unsafe { a.dealloc(p, layout) },
            None => {
                // SAFETY: used within this call.
                if let Some(a) = unsafe { entered() } {
                    a.system.fetch_add(1, Ordering::Relaxed);
                }
                // SAFETY: a system block with its layout (the caller's
                // contract).
                unsafe { SYSTEM.dealloc(p, layout) }
            }
        }
    }

    unsafe fn realloc(&self, p: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
        // SAFETY: GlobalAlloc's rules: the new size is non-zero and fits
        // the alignment's limits.
        let new_layout = unsafe { Layout::from_size_align_unchecked(new_size, layout.align()) };
        if let Some(a) = owner(p) {
            // SAFETY: `p` is a live block of arena `a` with `layout`, on
            // its state behind its lock.
            let q = unsafe { a.realloc(p, layout, new_layout) };
            if !q.is_null() {
                return q;
            }
        } else if current().is_none() {
            // A system block outside the render stays with the system.
            // SAFETY: the caller's contract.
            return unsafe { SYSTEM.realloc(p, layout, new_size) };
        }
        // Moves to wherever `alloc` serves this thread.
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
            let _g = enter(&arena);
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
        let arena = ArenaBox::new(1 << 14).unwrap();
        let _g = enter(&arena);
        let a = Box::new([0u8; 100]);
        let pa = &*a as *const _ as usize;
        drop(a);
        let b = Box::new([1u8; 100]);
        assert_eq!(&*b as *const _ as usize, pa);
        // Bigger than the arena: the system serves it.
        let big = assert_no_alloc::permit_alloc(|| vec![0u8; 1 << 15]);
        assert_eq!(arena.system(), 1);
        assert_no_alloc::permit_alloc(|| drop(big));
        assert_eq!(arena.system(), 2);
        drop(b);
        // Growing in the arena, and any alignment.
        let mut grow: Vec<u32> = Vec::new();
        for i in 0..200 {
            grow.push(i);
        }
        assert_eq!(grow.iter().sum::<u32>(), 199 * 200 / 2);
        #[repr(align(256))]
        struct Wide(#[allow(dead_code)] [u8; 8]);
        let w = Box::new(Wide([3; 8]));
        assert_eq!(&*w as *const _ as usize % 256, 0);
        assert!(arena.get().contains(&*w as *const _ as *mut u8));
        drop((grow, w));
        assert_eq!(arena.system(), 2);
        assert_eq!(arena.live(), 0);
    }

    #[test]
    fn the_render_never_reaches_the_system_allocator() {
        let arena = ArenaBox::new(1 << 16).unwrap();
        let _g = enter(&arena);
        // assert_no_alloc aborts on a system call inside (debug builds).
        let n = assert_no_alloc::assert_no_alloc(|| {
            let v: Vec<f64> = (0..1000).map(|i| i as f64).collect();
            let s: Vec<String> = (0..10).map(|i| format!("{i}")).collect();
            v.len() + s.len()
        });
        assert_eq!(n, 1010);
        assert_eq!(arena.system(), 0);
    }
}
