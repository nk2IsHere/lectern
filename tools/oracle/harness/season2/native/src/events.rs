//! The event stream (S2 design R7): function-entry hooks (like cdb
//! breakpoints, but no debugger) turn engine calls into events named as the
//! player's events.jsonl names them. Subscribers get `{"ev":{...}}` lines;
//! `events.log` appends the same objects to a file in the prefix.
//!
//! To add an event: hook its address in [`install`] with a `JmpBack` routine
//! that reads the registers/arguments (as the cdb scripts in tools/oracle/vm do)
//! and calls [`emit`] — or, for what Lua can see, queue it in harness.lua
//! (`H.emit`, `H.drain`), which the DLL drains after each frame.

use std::fs::{File, OpenOptions};
use std::io::Write;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Mutex, MutexGuard};

use crossbeam_channel::Sender;
use ilhook::x64::{CallbackOption, HookFlags, HookType, Hooker, Registers};
use serde_json::{json, Value};

use crate::commands::Reply;
use crate::{exe, log};

struct Sinks {
    subs: Vec<(u64, Sender<String>)>,
    file: Option<File>,
}

static SINKS: Mutex<Sinks> = Mutex::new(Sinks {
    subs: Vec::new(),
    file: None,
});
static ACTIVE: AtomicBool = AtomicBool::new(false);

fn sinks() -> MutexGuard<'static, Sinks> {
    SINKS.lock().unwrap_or_else(|e| e.into_inner())
}

fn update_active(s: &Sinks) {
    ACTIVE.store(!s.subs.is_empty() || s.file.is_some(), Ordering::SeqCst);
}

/// Sends an event to every sink, with the frame and game time added.
pub fn emit(mut ev: Value) {
    if !ACTIVE.load(Ordering::Relaxed) {
        return;
    }
    ev["frame"] = json!(exe::frame());
    ev["t"] = json!(exe::read_f32(exe::a().total_time));
    let text = ev.to_string();
    let mut s = sinks();
    let line = format!("{{\"ev\":{text}}}");
    s.subs.retain(|(_, tx)| tx.send(line.clone()).is_ok());
    if let Some(f) = s.file.as_mut() {
        let _ = writeln!(f, "{text}");
    }
    update_active(&s);
}

pub fn subscribe(_: &Value, r: Reply) {
    let mut s = sinks();
    let conn = r.conn();
    if !s.subs.iter().any(|(c, _)| *c == conn) {
        s.subs.push((conn, r.sender()));
    }
    update_active(&s);
    drop(s);
    r.ok(json!({"frame": exe::frame()}));
}

pub fn unsubscribe(conn: u64) {
    let mut s = sinks();
    s.subs.retain(|(c, _)| *c != conn);
    update_active(&s);
}

pub fn unsubscribe_cmd(_: &Value, r: Reply) {
    unsubscribe(r.conn());
    r.ok(json!(true));
}

pub fn log_cmd(req: &Value, r: Reply) {
    let path = req.get("path").and_then(Value::as_str);
    let mut s = sinks();
    if let Some(dir) = path.and_then(|p| std::path::Path::new(p).parent()) {
        let _ = std::fs::create_dir_all(dir);
    }
    s.file = match path {
        Some(p) => match OpenOptions::new().create(true).append(true).open(p) {
            Ok(f) => Some(f),
            Err(e) => {
                drop(s);
                return r.err(format!("events.log: {p}: {e}"));
            }
        },
        None => None,
    };
    update_active(&s);
    drop(s);
    r.ok(json!({"path": path}));
}

pub fn active() -> bool {
    ACTIVE.load(Ordering::Relaxed)
}

/// Main thread, after each frame while events are on: the Lua side's events
/// (subtitle lines, scene open/close, user `H.emit`) from harness.lua's queue.
pub fn drain_lua() {
    if !active() {
        return;
    }
    match crate::lua::call_h("drain", &[]) {
        Ok(Value::Array(list)) => {
            for ev in list {
                if ev.is_object() {
                    emit(ev);
                }
            }
        }
        Ok(_) => {}
        Err(e) => log::line(&format!("events drain: {e}")),
    }
}

/// A Chore's name: its mName, the first member, a Telltale String: an MSVC
/// 2015 x64 std::basic_string with Telltale's allocator, which puts one
/// qword before the usual layout, so the buffer/pointer is at +8, the size at
/// +0x18 and the capacity at +0x20 [ORACLE2 harness String read].
fn chore_name(chore: usize) -> Option<String> {
    exe::tt_string(chore)
}

/// Chore::Play (rcx = the Chore, rdx = the out ChoreInst, r9d = the
/// priority, 6th argument = the PlaybackController; formats/s2/exe.md).
unsafe extern "win64" fn on_chore_play(regs: *mut Registers, _: usize) {
    if !ACTIVE.load(Ordering::Relaxed) {
        return;
    }
    // SAFETY: the hook passes the live register block; at the entry rsp
    // points at the return address with the stack arguments above the
    // 32-byte home area: the 6th at [rsp+0x30].
    let (chore, prio, ctrl) = unsafe {
        (
            (*regs).rcx as usize,
            (*regs).r9 as i32,
            (*regs).get_stack(6) as usize,
        )
    };
    let file = chore_name(chore);
    if let Some(f) = &file {
        playing().insert(ctrl, f.clone());
    }
    emit(
        json!({"type": "chore_start", "file": file, "priority": prio, "controller": format!("{ctrl:#x}")}),
    );
}

/// The controllers Chore::Play started, by address, with their chore's name.
fn playing() -> MutexGuard<'static, std::collections::HashMap<usize, String>> {
    static PLAYING: std::sync::OnceLock<Mutex<std::collections::HashMap<usize, String>>> =
        std::sync::OnceLock::new();
    PLAYING
        .get_or_init(Default::default)
        .lock()
        .unwrap_or_else(|e| e.into_inner())
}

/// PlaybackController::Stop and ::Kill (rcx = the controller; formats/s2/
/// exe.md): `chore_end` for a controller Chore::Play
/// started. A chore that runs out without a stop or kill has no end event.
unsafe extern "win64" fn on_ctrl_stop(regs: *mut Registers, how: usize) {
    if !ACTIVE.load(Ordering::Relaxed) {
        return;
    }
    // SAFETY: the hook passes the live register block.
    let ctrl = unsafe { (*regs).rcx as usize };
    let Some(file) = playing().remove(&ctrl) else {
        return;
    };
    emit(
        json!({"type": "chore_end", "file": file, "how": if how == 1 { "kill" } else { "stop" }, "controller": format!("{ctrl:#x}")}),
    );
}

pub fn install() {
    let a = exe::a();
    let hooks: [(usize, ilhook::x64::JmpBackRoutine, &str, usize); 3] = [
        (a.chore_play, on_chore_play, "Chore::Play", 0),
        (
            a.controller_stop,
            on_ctrl_stop,
            "PlaybackController::Stop",
            0,
        ),
        (
            a.controller_kill,
            on_ctrl_stop,
            "PlaybackController::Kill",
            1,
        ),
    ];
    for (addr, f, what, user) in hooks {
        // SAFETY: each address is a traced function entry on the game's own
        // code, hooked from DllMain before the exe's entry point runs. The
        // callbacks may clobber xmm0 (ilhook's x64 trampoline gives them a
        // 16-byte home area), which none of these functions takes.
        match unsafe {
            Hooker::new(
                addr,
                HookType::JmpBack(f),
                CallbackOption::None,
                user,
                HookFlags::empty(),
            )
            .hook()
        } {
            Ok(h) => {
                std::mem::forget(h);
                log::line(&format!("event hook {what} at {addr:#x}"));
            }
            Err(e) => log::line(&format!("event hook {what} at {addr:#x} failed: {e:?}")),
        }
    }
}

// ---------------------------------------------------------------------------
// Sounds: the exe's own FMOD Studio 1.09 calls, through its import table
// (FMOD's internal calls never pass there). getEventByID names each event
// description by its GUID, createInstance hands that on to the instance,
// and start/stop give `sound` events with the GUID, as S1's `sound` event
// (whose GUIDs the slices' bank models name). The slots are in formats/s2/
// exe.md "FMOD Studio 1.09 imports".

static ORIG_GET_EVENT: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);
static ORIG_CREATE: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);
static ORIG_START: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);
static ORIG_STOP: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);

fn guid_map() -> MutexGuard<'static, std::collections::HashMap<usize, String>> {
    static M: std::sync::OnceLock<Mutex<std::collections::HashMap<usize, String>>> =
        std::sync::OnceLock::new();
    M.get_or_init(Default::default)
        .lock()
        .unwrap_or_else(|e| e.into_inner())
}

/// The event GUID an instance was made from (getEventByID, createInstance).
pub fn guid_of(inst: usize) -> Option<String> {
    guid_map().get(&inst).cloned()
}

fn guid_text(p: usize) -> Option<String> {
    let g = exe::read(p, 16)?;
    let d1 = u32::from_le_bytes([g[0], g[1], g[2], g[3]]);
    let d2 = u16::from_le_bytes([g[4], g[5]]);
    let d3 = u16::from_le_bytes([g[6], g[7]]);
    Some(format!(
        "{d1:08x}-{d2:04x}-{d3:04x}-{:02x}{:02x}-{:02x}{:02x}{:02x}{:02x}{:02x}{:02x}",
        g[8], g[9], g[10], g[11], g[12], g[13], g[14], g[15]
    ))
}

unsafe extern "system" fn fmod_get_event_by_id(this: usize, guid: usize, out: *mut usize) -> i32 {
    // SAFETY: the stored original import has this signature.
    let f: unsafe extern "system" fn(usize, usize, *mut usize) -> i32 =
        unsafe { std::mem::transmute(ORIG_GET_EVENT.load(Ordering::SeqCst)) };
    // SAFETY: the caller's arguments, unchanged.
    let r = unsafe { f(this, guid, out) };
    if r == 0 && !out.is_null() {
        // SAFETY: on FMOD_OK `out` holds the description.
        let desc = unsafe { *out };
        if let Some(g) = guid_text(guid) {
            guid_map().insert(desc, g);
        }
    }
    r
}

unsafe extern "system" fn fmod_create_instance(desc: usize, out: *mut usize) -> i32 {
    // SAFETY: the stored original import has this signature.
    let f: unsafe extern "system" fn(usize, *mut usize) -> i32 =
        unsafe { std::mem::transmute(ORIG_CREATE.load(Ordering::SeqCst)) };
    // SAFETY: the caller's arguments, unchanged.
    let r = unsafe { f(desc, out) };
    if r == 0 && !out.is_null() {
        // SAFETY: on FMOD_OK `out` holds the instance.
        let inst = unsafe { *out };
        let mut m = guid_map();
        if let Some(g) = m.get(&desc).cloned() {
            m.insert(inst, g);
        }
    }
    r
}

/// A sound event with where it happened in the frame (crate::probe): the
/// exe calls FMOD from its audio thread.
fn with_timing(mut ev: Value) -> Value {
    if let (Some(o), Value::Object(t)) = (ev.as_object_mut(), crate::probe::timing()) {
        o.extend(t);
    }
    ev
}

unsafe extern "system" fn fmod_start(inst: usize) -> i32 {
    if ACTIVE.load(Ordering::Relaxed) {
        let guid = guid_map().get(&inst).cloned();
        emit(with_timing(
            json!({"type": "sound", "state": "start", "guid": guid, "inst": format!("{inst:#x}")}),
        ));
    }
    // SAFETY: the stored original import has this signature.
    let f: unsafe extern "system" fn(usize) -> i32 =
        unsafe { std::mem::transmute(ORIG_START.load(Ordering::SeqCst)) };
    // SAFETY: the caller's argument, unchanged.
    unsafe { f(inst) }
}

unsafe extern "system" fn fmod_stop(inst: usize, mode: u32) -> i32 {
    if ACTIVE.load(Ordering::Relaxed) {
        let guid = guid_map().get(&inst).cloned();
        emit(with_timing(
            json!({"type": "sound", "state": "stop", "mode": mode, "guid": guid, "inst": format!("{inst:#x}")}),
        ));
    }
    // SAFETY: the stored original import has this signature.
    let f: unsafe extern "system" fn(usize, u32) -> i32 =
        unsafe { std::mem::transmute(ORIG_STOP.load(Ordering::SeqCst)) };
    // SAFETY: the caller's arguments, unchanged.
    unsafe { f(inst, mode) }
}

/// `fmod {on}`: points the exe's FMOD Studio import slots at the wrappers
/// above (on) or back at FMOD (off); answers whether they are hooked. Off by
/// default: with them on from the launch, the treasure room's coplanar
/// banners came out differently from launch to launch (their order is a
/// load-timing race), while three launches without them matched byte for
/// byte [ORACLE2 ep201 Treasure Room Intro]. Turn them on for sound events, before the
/// scene loads when its first sounds matter.
pub fn fmod(req: &Value, r: Reply) {
    let mut slots = vec![
        (
            exe::a().iat_get_event_by_id,
            fmod_get_event_by_id as usize,
            &ORIG_GET_EVENT,
        ),
        (
            exe::a().iat_create_instance,
            fmod_create_instance as usize,
            &ORIG_CREATE,
        ),
        (exe::a().iat_start, fmod_start as usize, &ORIG_START),
        (exe::a().iat_stop, fmod_stop as usize, &ORIG_STOP),
    ];
    slots.extend(crate::fmod_values::slots());
    if let Some(on) = req.get("on").and_then(Value::as_bool) {
        for &(slot, new, orig) in &slots {
            let Some(cur) = exe::read_u64(slot).map(|v| v as usize) else {
                continue;
            };
            if on && cur != new {
                orig.store(cur, Ordering::SeqCst);
                exe::write(slot, &new.to_le_bytes());
            } else if !on && cur == new {
                exe::write(slot, &orig.load(Ordering::SeqCst).to_le_bytes());
            }
        }
        log::line(&format!(
            "FMOD import hooks {}",
            if on { "on" } else { "off" }
        ));
    }
    let hooked = slots
        .iter()
        .all(|(slot, new, _)| exe::read_u64(*slot).map(|v| v as usize) == Some(*new));
    r.ok(json!({"hooked": hooked}))
}
