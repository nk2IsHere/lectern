//! Lock-free rings with fixed capacity (no allocation after creation):
//! [Mpsc] is Dmitry Vyukov's bounded queue with one consumer (commands from
//! any isolate to the render thread); [Spsc] has one producer and one
//! consumer (problems, garbage, tap requests, timing records).

use std::cell::UnsafeCell;
use std::mem::MaybeUninit;
use std::sync::atomic::{AtomicU64, Ordering};

struct Cell<T> {
    seq: AtomicU64,
    val: UnsafeCell<MaybeUninit<T>>,
}

pub struct Mpsc<T: Copy> {
    cells: Box<[Cell<T>]>,
    mask: u64,
    enq: AtomicU64,
    deq: UnsafeCell<u64>,
}

unsafe impl<T: Copy + Send> Sync for Mpsc<T> {}
unsafe impl<T: Copy + Send> Send for Mpsc<T> {}

impl<T: Copy> Mpsc<T> {
    /// [cap] is a power of two.
    pub fn new(cap: usize) -> Self {
        let cells = (0..cap)
            .map(|i| Cell { seq: AtomicU64::new(i as u64), val: UnsafeCell::new(MaybeUninit::uninit()) })
            .collect::<Vec<_>>()
            .into_boxed_slice();
        Mpsc { cells, mask: cap as u64 - 1, enq: AtomicU64::new(0), deq: UnsafeCell::new(0) }
    }

    /// From any thread; false when full.
    pub fn push(&self, v: T) -> bool {
        let mut pos = self.enq.load(Ordering::Relaxed);
        loop {
            let cell = &self.cells[(pos & self.mask) as usize];
            let seq = cell.seq.load(Ordering::Acquire);
            let dif = seq as i64 - pos as i64;
            if dif == 0 {
                match self.enq.compare_exchange_weak(pos, pos + 1, Ordering::Relaxed, Ordering::Relaxed) {
                    Ok(_) => {
                        unsafe { (*cell.val.get()).write(v) };
                        cell.seq.store(pos + 1, Ordering::Release);
                        return true;
                    }
                    Err(p) => pos = p,
                }
            } else if dif < 0 {
                return false;
            } else {
                pos = self.enq.load(Ordering::Relaxed);
            }
        }
    }

    /// The consumer only.
    pub fn pop(&self) -> Option<T> {
        let pos = unsafe { *self.deq.get() };
        let cell = &self.cells[(pos & self.mask) as usize];
        let seq = cell.seq.load(Ordering::Acquire);
        if (seq as i64 - (pos + 1) as i64) < 0 {
            return None;
        }
        let v = unsafe { (*cell.val.get()).assume_init() };
        cell.seq.store(pos + self.mask + 1, Ordering::Release);
        unsafe { *self.deq.get() = pos + 1 };
        Some(v)
    }
}

pub struct Spsc<T: Copy> {
    buf: Box<[UnsafeCell<MaybeUninit<T>>]>,
    w: AtomicU64,
    r: AtomicU64,
}

unsafe impl<T: Copy + Send> Sync for Spsc<T> {}
unsafe impl<T: Copy + Send> Send for Spsc<T> {}

impl<T: Copy> Spsc<T> {
    pub fn new(cap: usize) -> Self {
        let buf = (0..cap).map(|_| UnsafeCell::new(MaybeUninit::uninit())).collect::<Vec<_>>().into_boxed_slice();
        Spsc { buf, w: AtomicU64::new(0), r: AtomicU64::new(0) }
    }

    /// The producer only; false when full.
    pub fn push(&self, v: T) -> bool {
        let w = self.w.load(Ordering::Relaxed);
        let r = self.r.load(Ordering::Acquire);
        if w - r >= self.buf.len() as u64 {
            return false;
        }
        unsafe { (*self.buf[(w % self.buf.len() as u64) as usize].get()).write(v) };
        self.w.store(w + 1, Ordering::Release);
        true
    }

    /// The consumer only.
    pub fn pop(&self) -> Option<T> {
        let r = self.r.load(Ordering::Relaxed);
        let w = self.w.load(Ordering::Acquire);
        if r == w {
            return None;
        }
        let v = unsafe { (*self.buf[(r % self.buf.len() as u64) as usize].get()).assume_init() };
        self.r.store(r + 1, Ordering::Release);
        Some(v)
    }
}
