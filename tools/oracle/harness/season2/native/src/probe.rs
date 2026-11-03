//! Where an event happens in the game's frame, and probes on any function.
//!
//! The exe's FMOD calls run on its audio thread, which takes the main
//! thread's messages when signalled, so the frame number alone does not say
//! whether a start came from this frame's sound step or from the last one;
//! [`timing`] adds the calling thread, whether the main thread is inside a
//! frame and the microseconds since that frame began. `probe` hooks a
//! function entry (main-thread functions only: the hook is placed between
//! frames, and the function must take no float arguments) and emits `{"type":"probe","name":…}` each time it runs, with one
//! register's value when asked, so a main-thread request can be put beside
//! the audio thread's FMOD call it leads to.

use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};
use std::sync::Mutex;
use std::time::Instant;

use ilhook::x64::{CallbackOption, HookFlags, HookType, Hooker, Registers};
use serde_json::{json, Value};
use windows::Win32::System::Threading::GetCurrentThreadId;

use crate::commands::Reply;
use crate::{events, exe, log};

static MAIN_TID: AtomicU32 = AtomicU32::new(0);
static IN_FRAME: AtomicBool = AtomicBool::new(false);
static BEGAN: Mutex<Option<Instant>> = Mutex::new(None);

/// The main thread enters the game's frame (game::on_frame).
pub fn frame_begin() {
    // SAFETY: GetCurrentThreadId has no preconditions.
    MAIN_TID.store(unsafe { GetCurrentThreadId() }, Ordering::Relaxed);
    *BEGAN.lock().unwrap_or_else(|e| e.into_inner()) = Some(Instant::now());
    IN_FRAME.store(true, Ordering::Relaxed);
}

/// The game's frame returned.
pub fn frame_end() {
    IN_FRAME.store(false, Ordering::Relaxed);
}

/// The calling thread, whether it is the main thread, whether the main
/// thread is inside a frame, and the microseconds since that frame began.
pub fn timing() -> Value {
    // SAFETY: GetCurrentThreadId has no preconditions.
    let tid = unsafe { GetCurrentThreadId() };
    let us = BEGAN
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .map(|t| t.elapsed().as_micros() as u64);
    json!({
        "tid": tid,
        "main": tid == MAIN_TID.load(Ordering::Relaxed),
        "in_frame": IN_FRAME.load(Ordering::Relaxed),
        "us": us,
    })
}

struct Probe {
    name: String,
    regs: Vec<String>,
}

static PROBES: Mutex<Vec<Probe>> = Mutex::new(Vec::new());

fn reg_value(regs: &Registers, reg: &str) -> Option<u64> {
    Some(match reg {
        "rcx" => regs.rcx,
        "rdx" => regs.rdx,
        "r8" => regs.r8,
        "r9" => regs.r9,
        "rax" => regs.rax,
        "rbx" => regs.rbx,
        "rsi" => regs.rsi,
        "rdi" => regs.rdi,
        _ => return None,
    })
}

unsafe extern "win64" fn on_probe(regs: *mut Registers, user: usize) {
    if !events::active() {
        return;
    }
    let (name, wanted) = {
        let p = PROBES.lock().unwrap_or_else(|e| e.into_inner());
        match p.get(user) {
            Some(p) => (p.name.clone(), p.regs.clone()),
            None => return,
        }
    };
    let mut ev = json!({"type": "probe", "name": name});
    for r in wanted {
        // SAFETY: the hook passes the live register block.
        if let Some(v) = reg_value(unsafe { &*regs }, &r) {
            ev[r] = json!(format!("{v:#x}"));
        }
    }
    if let (Some(o), Value::Object(t)) = (ev.as_object_mut(), timing()) {
        o.extend(t);
    }
    events::emit(ev);
}

/// `probe {name, addr, reg?}`: hooks the function at `addr` ("0x…", inside
/// the exe's code) so each call emits a `probe` event named `name`, with
/// the registers `reg` names (comma-separated: rcx, rdx, r8, r9, rax, rbx,
/// rsi, rdi) at the entry.
pub fn probe(req: &Value, r: Reply) {
    let Some(name) = req.get("name").and_then(Value::as_str) else {
        return r.err("probe: name");
    };
    let addr = req
        .get("addr")
        .and_then(Value::as_str)
        .and_then(|s| usize::from_str_radix(s.trim_start_matches("0x"), 16).ok());
    let Some(addr) = addr else {
        return r.err("probe: addr as \"0x…\"");
    };
    if exe::read(addr, 16).is_none() {
        return r.err(format!("probe: {addr:#x} is not readable"));
    }
    let regs = req
        .get("reg")
        .and_then(Value::as_str)
        .map(|s| s.split(',').map(str::to_string).collect())
        .unwrap_or_default();
    let user = {
        let mut p = PROBES.lock().unwrap_or_else(|e| e.into_inner());
        p.push(Probe {
            name: name.to_string(),
            regs,
        });
        p.len() - 1
    };
    // SAFETY: the caller names a function entry in the exe's code; the hook
    // is placed from the main thread between frames, when no main-thread
    // function is running, which is why only main-thread functions are
    // probed. The callback may clobber the xmm argument registers, so only
    // functions that take no float arguments may be probed.
    match unsafe {
        Hooker::new(
            addr,
            HookType::JmpBack(on_probe),
            CallbackOption::None,
            user,
            HookFlags::empty(),
        )
        .hook()
    } {
        Ok(h) => {
            std::mem::forget(h);
            log::line(&format!("probe {name} at {addr:#x}"));
            r.ok(json!({"name": name, "addr": format!("{addr:#x}")}));
        }
        Err(e) => r.err(format!("probe {name} at {addr:#x}: {e:?}")),
    }
}
