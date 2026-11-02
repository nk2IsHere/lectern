//! A small ring of timing marks (frame begin/end, Present with its thread)
//! for checking how the game's frames and presents line up; `trace` returns
//! and clears it.

use std::collections::VecDeque;
use std::sync::Mutex;
use std::time::Instant;

use serde_json::{json, Value};
use windows::Win32::System::Threading::GetCurrentThreadId;

use crate::commands::Reply;
use crate::exe;

static RING: Mutex<VecDeque<Value>> = Mutex::new(VecDeque::new());
static T0: std::sync::OnceLock<Instant> = std::sync::OnceLock::new();

pub fn mark(what: &str) {
    let t = T0.get_or_init(Instant::now).elapsed().as_secs_f64();
    // SAFETY: GetCurrentThreadId has no preconditions.
    let tid = unsafe { GetCurrentThreadId() };
    let mut r = RING.lock().unwrap_or_else(|e| e.into_inner());
    if r.len() >= 1024 {
        r.pop_front();
    }
    r.push_back(
        json!({"t": (t * 1e6).round() / 1e6, "what": what, "frame": exe::frame(), "tid": tid}),
    );
}

pub fn take(_: &Value, r: Reply) {
    let v: Vec<Value> = RING
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .drain(..)
        .collect();
    r.ok(json!(v));
}
