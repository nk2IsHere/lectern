//! Sample sources (spec R4, R8): the decoded-audio cache's entries and
//! streams, bound to the engine's waveform slots by the thread that posts a
//! start, read by the render thread, freed by the collector.
//!
//! A source is shared through [SrcRef]s. Freeing one takes locks (the
//! cache's, a stream's), which the render thread must not, so the last
//! reference never goes away where it is dropped: a dropped [SrcRef] hands
//! its share to the engine's garbage queue, and the collector (the service
//! thread, or the lockstep caller after a render) drops it there.

use std::sync::atomic::{AtomicBool, AtomicI64, AtomicUsize, Ordering::Relaxed};
use std::sync::{Arc, OnceLock};

use crossbeam_queue::ArrayQueue;

use crate::decode::cache::{Held, FAILED, READY};
use crate::decode::stream::Stream;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Kind {
    Pcm,
    Stream,
    /// Not there (missing file, failed decode in capture): a problem when
    /// played, as the Dart loader's null.
    Failed,
}

pub const TAPS: usize = 4;

/// Sources waiting for the collector.
pub type Garbage = ArrayQueue<Arc<Src>>;

/// The render thread's view of a source. Only the render thread writes it
/// once the source is shared (atomics with relaxed order: plain loads and
/// stores, no locks).
pub struct View {
    frames: AtomicI64,
    channels: AtomicI64,
    rate: AtomicI64,
    /// The decode's format replaced the bank's (or the decode failed).
    taken: AtomicBool,
    /// Stream taps: the frames each read last, and when.
    pub tstart: [AtomicI64; TAPS],
    pub tend: [AtomicI64; TAPS],
    pub tused: [AtomicI64; TAPS],
    pub ntaps: AtomicUsize,
    pub clock: AtomicI64,
}

pub struct Src {
    pub kind: Kind,
    pub gen: i64,
    pub path: String,
    /// The cache entry it plays (Kind::Pcm).
    pcm: Option<Held>,
    /// Stream readers, opened by the service thread on the render thread's
    /// request (tap 0 when bound).
    pub taps: [OnceLock<Stream>; TAPS],
    pub view: View,
    garbage: Arc<Garbage>,
}

impl Src {
    pub fn new(kind: Kind, path: &str, gen: i64, frames: i64, channels: i64, rate: i64, garbage: &Arc<Garbage>) -> Src {
        Src {
            kind,
            gen,
            path: path.to_string(),
            pcm: None,
            taps: [const { OnceLock::new() }; TAPS],
            view: View {
                frames: AtomicI64::new(frames),
                channels: AtomicI64::new(channels),
                rate: AtomicI64::new(rate),
                taken: AtomicBool::new(false),
                tstart: [const { AtomicI64::new(0) }; TAPS],
                tend: [const { AtomicI64::new(0) }; TAPS],
                tused: [const { AtomicI64::new(0) }; TAPS],
                ntaps: AtomicUsize::new(if kind == Kind::Stream { 1 } else { 0 }),
                clock: AtomicI64::new(0),
            },
            garbage: garbage.clone(),
        }
    }

    /// Plays [held] (a cache entry).
    pub fn with_pcm(mut self, held: Held) -> Src {
        self.pcm = Some(held);
        self
    }

    pub fn held(&self) -> Option<&Held> {
        self.pcm.as_ref()
    }

    pub fn frames(&self) -> i64 {
        self.view.frames.load(Relaxed)
    }
    pub fn channels(&self) -> i64 {
        self.view.channels.load(Relaxed)
    }
    pub fn rate(&self) -> i64 {
        self.view.rate.load(Relaxed)
    }

    /// The decoded samples once taken (None: not there, or failed).
    pub fn data(&self) -> Option<&[f32]> {
        if !self.view.taken.load(Relaxed) {
            return None;
        }
        self.pcm.as_ref().and_then(|h| h.entry().pcm()).map(|p| &p.samples[..])
    }

    /// CachedPcmSource._take on the render thread: the decode's format
    /// replaces the bank's once the data is there.
    pub fn take(&self) {
        let v = &self.view;
        if v.taken.load(Relaxed) || self.kind != Kind::Pcm {
            return;
        }
        let Some(e) = self.pcm.as_ref().map(Held::entry) else { return };
        match e.state() {
            READY => {
                if let Some(p) = e.pcm() {
                    v.frames.store(p.frames, Relaxed);
                    v.channels.store(p.channels as i64, Relaxed);
                    v.rate.store(p.rate as i64, Relaxed);
                }
                v.taken.store(true, Relaxed);
            }
            FAILED => v.taken.store(true, Relaxed),
            _ => {}
        }
    }

    /// pcmReady.
    pub fn ready(&self) -> bool {
        match self.kind {
            Kind::Pcm => {
                self.take();
                self.view.taken.load(Relaxed)
            }
            Kind::Stream => self.taps[0].get().is_some_and(|t| t.ready() != 0),
            Kind::Failed => true,
        }
    }
}

/// A shared reference to a source; dropping it never frees the source
/// where it is dropped (see the module comment).
pub struct SrcRef(Option<Arc<Src>>);

impl SrcRef {
    pub fn new(src: Src) -> SrcRef {
        SrcRef(Some(Arc::new(src)))
    }

    pub fn ptr_eq(a: &SrcRef, b: &SrcRef) -> bool {
        match (&a.0, &b.0) {
            (Some(a), Some(b)) => Arc::ptr_eq(a, b),
            _ => false,
        }
    }
}

impl std::ops::Deref for SrcRef {
    type Target = Src;
    fn deref(&self) -> &Src {
        self.0.as_ref().expect("a live SrcRef")
    }
}

impl Clone for SrcRef {
    fn clone(&self) -> SrcRef {
        SrcRef(self.0.clone())
    }
}

impl Drop for SrcRef {
    fn drop(&mut self) {
        if let Some(s) = self.0.take() {
            let g = s.garbage.clone();
            if let Err(s) = g.push(s) {
                // The queue is full (the collector stalled): keep the
                // source rather than free it here.
                std::mem::forget(s);
            }
        }
    }
}

/// The collector: drops what the queue holds (never the render thread).
pub fn collect(garbage: &Garbage) {
    while let Some(s) = garbage.pop() {
        drop(s);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn garbage() -> Arc<Garbage> {
        Arc::new(ArrayQueue::new(8))
    }

    #[test]
    fn a_dropped_reference_goes_to_the_collector() {
        let g = garbage();
        let a = SrcRef::new(Src::new(Kind::Failed, "x", 0, 0, 1, 48000, &g));
        let b = a.clone();
        let weak = Arc::downgrade(a.0.as_ref().unwrap());
        drop(a);
        drop(b);
        // Both shares wait in the queue; the source is still there.
        assert_eq!(g.len(), 2);
        assert!(weak.upgrade().is_some());
        collect(&g);
        assert_eq!(g.len(), 0);
        assert!(weak.upgrade().is_none());
    }

    #[test]
    // The kept source is leaked on purpose, which Miri reports.
    #[cfg_attr(miri, ignore)]
    fn a_full_queue_keeps_the_source() {
        let g: Arc<Garbage> = Arc::new(ArrayQueue::new(1));
        let a = SrcRef::new(Src::new(Kind::Failed, "a", 0, 0, 1, 48000, &g));
        let b = SrcRef::new(Src::new(Kind::Failed, "b", 0, 0, 1, 48000, &g));
        let wb = Arc::downgrade(b.0.as_ref().unwrap());
        drop(a);
        drop(b);
        assert_eq!(g.len(), 1);
        assert!(wb.upgrade().is_some());
        collect(&g);
    }

    #[test]
    fn shares_cross_threads() {
        let g = garbage();
        let a = SrcRef::new(Src::new(Kind::Pcm, "p", 3, 10, 2, 44100, &g));
        let b = a.clone();
        let t = std::thread::spawn(move || {
            assert_eq!(b.frames(), 10);
            assert_eq!(b.gen, 3);
        });
        t.join().unwrap();
        assert!(!a.ready());
        drop(a);
        collect(&g);
        assert_eq!(g.len(), 0);
    }
}
