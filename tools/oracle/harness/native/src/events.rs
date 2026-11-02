//! The event stream (spec R8): mid-function hooks (like cdb breakpoints, but
//! no debugger) turn engine calls into events named as the player's
//! events.jsonl names them. Subscribers get `{"ev":{...}}` lines; `events.log`
//! appends the same objects to a file in the VM.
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
use ilhook::x86::{CallbackOption, HookFlags, HookType, Hooker, Registers};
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

/// Agent::SetVisible 0x4edb90 (thiscall: ecx = agent, arg 1 = the value byte)
/// [EXE; vm/vissv.cdb]. Fires for every set, also when the value is unchanged.
unsafe extern "cdecl" fn on_set_visible(regs: *mut Registers, _: usize) {
    if !ACTIVE.load(Ordering::Relaxed) {
        return;
    }
    // SAFETY: the hook passes the live register block; esp points at the
    // return address with the argument above it.
    let (agent, value) = unsafe { ((*regs).ecx as usize, (*regs).get_arg(1) & 0xff) };
    emit(json!({"type": "visible", "agent": exe::agent_name(agent), "value": value != 0}));
}

/// Chore::Play 0x6eda60 (thiscall: ecx = the Chore, whose mName is the MSVC
/// string at +0 [EXE 0x710f3f, DlgExchangeGetChore]); every engine and Lua
/// chore play goes through it [REPORT-chore-nesting].
unsafe extern "cdecl" fn on_chore_play(regs: *mut Registers, _: usize) {
    if !ACTIVE.load(Ordering::Relaxed) {
        return;
    }
    // SAFETY: the hook passes the live register block; at the entry esp
    // points at the return address, the arguments above it: (out ChoreInst,
    // priority, remap, controller, …) [REPORT-chore-nesting, 0x6eda8f].
    let (chore, prio, ctrl) = unsafe {
        (
            (*regs).ecx as usize,
            (*regs).get_arg(2) as i32,
            (*regs).get_arg(4) as usize,
        )
    };
    let file = exe::msvc_string(chore);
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

/// PlaybackController::Stop 0x5fc310 and ::Kill 0x5fd710 (thiscall, ecx = the
/// controller) [REPORT-engine Q2]: `chore_end` for a controller Chore::Play
/// started. A chore that reaches its end and is never stopped or killed
/// (end-paused, or finished and dropped) has no chore_end here.
unsafe extern "cdecl" fn on_ctrl_stop(regs: *mut Registers, how: usize) {
    if !ACTIVE.load(Ordering::Relaxed) {
        return;
    }
    // SAFETY: the hook passes the live register block.
    let ctrl = unsafe { (*regs).ecx as usize };
    let Some(file) = playing().remove(&ctrl) else {
        return;
    };
    emit(
        json!({"type": "chore_end", "file": file, "how": if how == 1 { "kill" } else { "stop" }, "controller": format!("{ctrl:#x}")}),
    );
}

/// The channel play path's FMOD `getEventByID` call 0x9d9cb0 (GUID pointer at
/// [esp+4], channel = edi − 0xd4) [EXE; vm/ft_ge.cdb]: the event a sound
/// channel is about to create and start.
unsafe extern "cdecl" fn on_get_event(regs: *mut Registers, _: usize) {
    if !ACTIVE.load(Ordering::Relaxed) {
        return;
    }
    // SAFETY: the hook passes the live register block.
    let (gp, chan) = unsafe {
        (
            (*regs).get_arg(1) as usize,
            ((*regs).edi as usize).wrapping_sub(0xd4),
        )
    };
    let Some(g) = exe::read(gp, 16) else { return };
    let d1 = u32::from_le_bytes([g[0], g[1], g[2], g[3]]);
    let d2 = u16::from_le_bytes([g[4], g[5]]);
    let d3 = u16::from_le_bytes([g[6], g[7]]);
    let guid = format!(
        "{d1:08x}-{d2:04x}-{d3:04x}-{:02x}{:02x}-{:02x}{:02x}{:02x}{:02x}{:02x}{:02x}",
        g[8], g[9], g[10], g[11], g[12], g[13], g[14], g[15]
    );
    chans().insert(chan, guid.clone());
    emit(json!({"type": "sound", "state": "start", "guid": guid, "channel": format!("{chan:#x}")}));
}

/// Sound channels seen at getEventByID, by address, with their event GUID;
/// FMOD instances seen at start, with their channel and GUID.
fn chans() -> MutexGuard<'static, std::collections::HashMap<usize, String>> {
    static CHANS: std::sync::OnceLock<Mutex<std::collections::HashMap<usize, String>>> =
        std::sync::OnceLock::new();
    CHANS
        .get_or_init(Default::default)
        .lock()
        .unwrap_or_else(|e| e.into_inner())
}

struct Inst {
    chan: usize,
    guid: Option<String>,
    volume: Option<u32>,
}

fn insts() -> MutexGuard<'static, std::collections::HashMap<usize, Inst>> {
    static INSTS: std::sync::OnceLock<Mutex<std::collections::HashMap<usize, Inst>>> =
        std::sync::OnceLock::new();
    INSTS
        .get_or_init(Default::default)
        .lock()
        .unwrap_or_else(|e| e.into_inner())
}

/// GameApp.exe's own FMOD Studio import thunks (`jmp [IAT]`, so FMOD's
/// internal calls to the same exports never come here) [EXE; vm/fmodcalls.cdb]:
/// 0xb4db36 EventInstance::start (inst at [esp+4]), 0xb4dac4 ::stop (inst, mode: 0 ALLOWFADEOUT,
/// 1 IMMEDIATE), 0xb4dab8 ::setVolume (inst, float; sent as an event only
/// when the instance's value changes), 0xb4dabe ::setPaused (inst, bool).
/// Called on the game's audio thread. Events: `fmod` with `call`, `inst`
/// and the GUID of the event the channel started (as the `sound` event's).
unsafe extern "cdecl" fn on_fmod(regs: *mut Registers, call: usize) {
    if !ACTIVE.load(Ordering::Relaxed) {
        return;
    }
    // SAFETY: the hook passes the live register block; at the thunk esp points
    // at the caller's return address with the stdcall arguments above it.
    let (inst, arg, esi, edi, ret) = unsafe {
        (
            (*regs).get_arg(1) as usize,
            (*regs).get_arg(2),
            (*regs).esi as usize,
            (*regs).edi as usize,
            (*regs).get_arg(0) as usize,
        )
    };
    // The sound channel whose instance (+0xd8, createInstance's out) this is:
    // edi in EventChannel::Play 0x9dab80, esi in its Stop 0x9d99a0.
    let owner = [edi, esi]
        .into_iter()
        .find(|&c| c > 0x10000 && exe::read_u32(c + 0xd8) == Some(inst as u32))
        .unwrap_or(0);
    let mut map = insts();
    match call {
        0 => {
            let chan = owner;
            let guid = chans().get(&chan).cloned();
            map.insert(
                inst,
                Inst {
                    chan,
                    guid: guid.clone(),
                    volume: None,
                },
            );
            drop(map);
            emit(
                json!({"type": "fmod", "call": "start", "inst": format!("{inst:#x}"), "channel": format!("{chan:#x}"), "guid": guid, "ret": format!("{ret:#x}")}),
            );
        }
        1 => {
            let (chan, guid) = map
                .get(&inst)
                .map(|i| (i.chan, i.guid.clone()))
                .unwrap_or((owner, None));
            drop(map);
            emit(
                json!({"type": "fmod", "call": "stop", "inst": format!("{inst:#x}"), "mode": arg, "channel": format!("{chan:#x}"), "guid": guid, "ret": format!("{ret:#x}")}),
            );
        }
        2 => {
            let Some(i) = map.get_mut(&inst) else { return };
            if i.volume == Some(arg) {
                return;
            }
            i.volume = Some(arg);
            let guid = i.guid.clone();
            drop(map);
            emit(
                json!({"type": "fmod", "call": "volume", "inst": format!("{inst:#x}"), "value": f32::from_bits(arg), "guid": guid}),
            );
        }
        _ => {
            let guid = map.get(&inst).and_then(|i| i.guid.clone());
            drop(map);
            emit(
                json!({"type": "fmod", "call": "paused", "inst": format!("{inst:#x}"), "value": arg & 0xff != 0, "guid": guid}),
            );
        }
    }
}

/// The Telltale sound side's StopChannel 0x9e20b0 (audio thread; arg 1 = the
/// message, its first dword the channel handle) [EXE, REPORT-bridge §2]:
/// `stop_channel` at the entry (`how`: 0) and at its ring-out decision
/// 0x9e210b (`how`: 1: esi = the channel, bl = ring out, [ebp+8] = the
/// position (float bits) when not looping, [esi+0x40] = the resync
/// tolerance, [esi+0x158] = a dialog channel's sound length, [esi+0x18] the
/// state). A ring-out skips Stop(false), so no `fmod` stop follows.
unsafe extern "cdecl" fn on_stop_channel(regs: *mut Registers, how: usize) {
    if !ACTIVE.load(Ordering::Relaxed) {
        return;
    }
    if how == 0 {
        // SAFETY: the hook passes the live register block; at the entry the
        // message pointer is the first stack argument.
        let msg = unsafe { (*regs).get_arg(1) as usize };
        let handle = exe::read_u32(msg);
        emit(json!({"type": "stop_channel", "at": "entry", "handle": handle}));
        return;
    }
    // SAFETY: the hook passes the live register block (ebp is the frame).
    let (chan, bl, ebp) = unsafe {
        (
            (*regs).esi as usize,
            (*regs).ebx & 0xff,
            (*regs).ebp as usize,
        )
    };
    let guid = chans().get(&chan).cloned();
    let pos = exe::read_u32(ebp + 8).map(f32::from_bits);
    let tol = exe::read_f32(chan + 0x40);
    let len = exe::read_f32(chan + 0x158);
    let state = exe::read_u32(chan + 0x18);
    let inst = exe::read_u32(chan + 0xd8);
    emit(
        json!({"type": "stop_channel", "at": "decision", "channel": format!("{chan:#x}"), "inst": inst.map(|i| format!("{i:#x}")),
        "guid": guid, "ring_out": bl != 0, "pos": pos, "tol": tol, "len158": len, "state": state}),
    );
}

pub fn install() {
    let a = exe::a();
    let hooks: [(usize, ilhook::x86::JmpBackRoutine, &str, usize); 11] = [
        (a.agent_set_visible, on_set_visible, "Agent::SetVisible", 0),
        (a.chore_play, on_chore_play, "Chore::Play", 0),
        (a.get_event_by_id_call, on_get_event, "getEventByID call", 0),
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
        (a.fmod_event_start, on_fmod, "EventInstance::start thunk", 0),
        (a.fmod_event_stop, on_fmod, "EventInstance::stop thunk", 1),
        (
            a.fmod_event_set_volume,
            on_fmod,
            "EventInstance::setVolume thunk",
            2,
        ),
        (
            a.fmod_event_set_paused,
            on_fmod,
            "EventInstance::setPaused thunk",
            3,
        ),
        (a.stop_channel, on_stop_channel, "StopChannel", 0),
        (
            a.stop_channel_ring_out,
            on_stop_channel,
            "StopChannel ring-out decision",
            1,
        ),
    ];
    for (addr, f, what, user) in hooks {
        // SAFETY: each address is a traced instruction boundary (a function
        // entry or a call instruction) on the main thread's code, hooked
        // before the main loop runs.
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
