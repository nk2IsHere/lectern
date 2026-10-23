//! The two main-thread hooks (spec R3): the message pump 0x4438c0 runs the
//! queued commands and the pending waits; the frame 0x655f90 is replaced by a
//! function that holds it while paused and counts steps. A held turn returns
//! true, what the frame returns while its window exists [EXE 0x6563c2–0x6563f6].

use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Mutex, MutexGuard, OnceLock};
use std::time::{Duration, Instant};

use crossbeam_channel::{unbounded, Receiver, Sender};
use ilhook::x86::{CallbackOption, HookFlags, HookType, Hooker, Registers};
use serde_json::{json, Value};

use crate::commands::Reply;
use crate::{capture, exe, log, lua};

struct Job {
    run: fn(&Value, Reply),
    req: Value,
    reply: Reply,
}

static JOBS: OnceLock<(Sender<Job>, Receiver<Job>)> = OnceLock::new();
static HOOKED: AtomicBool = AtomicBool::new(false);

fn jobs() -> &'static (Sender<Job>, Receiver<Job>) {
    JOBS.get_or_init(unbounded)
}

pub fn hooked() -> bool {
    HOOKED.load(Ordering::SeqCst)
}

pub fn queue(run: fn(&Value, Reply), req: Value, reply: Reply) {
    let _ = jobs().0.send(Job { run, req, reply });
}

struct Wait {
    reply: Reply,
    lua: Option<String>,
    until_frame: Option<u32>,
    deadline: Instant,
    last_frame: u32,
}

#[derive(Default)]
struct Ctl {
    paused: bool,
    steps: u32,
    step_reply: Option<(Reply, bool)>,
    waits: Vec<Wait>,
}

static CTL: Mutex<Ctl> = Mutex::new(Ctl { paused: false, steps: 0, step_reply: None, waits: Vec::new() });

fn ctl() -> MutexGuard<'static, Ctl> {
    CTL.lock().unwrap_or_else(|e| e.into_inner())
}

pub fn paused() -> bool {
    ctl().paused
}

pub fn install() {
    // SAFETY: both addresses were checked (exe::check) to hold the traced
    // prologues; hooking happens on the main thread before the main loop runs.
    let pump = unsafe {
        Hooker::new(exe::PUMP_FN, HookType::JmpBack(on_pump), CallbackOption::None, 0, HookFlags::empty()).hook()
    };
    // SAFETY: as above; FrameFn is cdecl with no arguments (retn 0).
    let frame = unsafe {
        Hooker::new(exe::FRAME_FN, HookType::Retn(0, on_frame), CallbackOption::None, 0, HookFlags::empty()).hook()
    };
    match (pump, frame) {
        (Ok(p), Ok(f)) => {
            // The hooks stay for the life of the process.
            std::mem::forget(p);
            std::mem::forget(f);
            HOOKED.store(true, Ordering::SeqCst);
            log::line("hooked pump 0x4438c0 and frame 0x655f90");
        }
        (p, f) => log::line(&format!("hooking failed: pump {:?} frame {:?}", p.err(), f.err())),
    }
}

unsafe extern "cdecl" fn on_pump(_regs: *mut Registers, _user: usize) {
    while let Ok(job) = jobs().1.try_recv() {
        (job.run)(&job.req, job.reply);
    }
    check_waits();
}

unsafe extern "cdecl" fn on_frame(_regs: *mut Registers, ori: usize, _user: usize) -> usize {
    let run = {
        let mut c = ctl();
        if !c.paused {
            true
        } else if c.steps > 0 {
            c.steps -= 1;
            true
        } else {
            false
        }
    };
    if !run {
        // Held: the main loop keeps pumping messages (and our commands). The
        // frame returns true to keep the loop going; false makes the main loop
        // quit ([0xdd3cbe] = 1 at 0x443c62, tested at 0x443e4a).
        std::thread::sleep(Duration::from_millis(2));
        return 1;
    }
    crate::trace::mark("frame_begin");
    // SAFETY: `ori` is the relocated original FrameFn (cdecl, no arguments).
    let f: unsafe extern "C" fn() -> u32 = unsafe { std::mem::transmute(ori) };
    // SAFETY: the game's own frame, called where the main loop called it.
    let r = unsafe { f() };
    crate::trace::mark("frame_end");
    after_frame();
    r as usize
}

fn after_frame() {
    capture::frame_end();
    crate::events::drain_lua();
    let done = {
        let mut c = ctl();
        if c.paused && c.steps == 0 { c.step_reply.take() } else { None }
    };
    if let Some((reply, flush)) = done {
        if flush {
            capture::wait_idle(Duration::from_secs(30));
        }
        reply.ok(frame_info());
    }
}

pub fn frame_info() -> Value {
    json!({
        "frame": exe::frame(),
        "time": exe::read_f32(exe::TOTAL_TIME),
        "dt": exe::read_f32(exe::FRAME_DT),
        "fixed_dt": exe::read_f32(exe::FIXED_DT),
    })
}

fn dt_arg(req: &Value) -> Result<Option<f32>, String> {
    match req.get("dt") {
        None | Some(Value::Null) => Ok(None),
        Some(v) => v.as_f64().map(|d| Some(d as f32)).ok_or_else(|| "dt must be a number".into()),
    }
}

pub fn pause(_: &Value, r: Reply) {
    let mut c = ctl();
    c.paused = true;
    c.steps = 0;
    drop(c);
    r.ok(frame_info());
}

pub fn resume(req: &Value, r: Reply) {
    match dt_arg(req) {
        Err(e) => return r.err(e),
        Ok(Some(dt)) => {
            exe::write_f32(exe::FIXED_DT, dt);
        }
        Ok(None) => {}
    }
    let mut c = ctl();
    c.paused = false;
    c.steps = 0;
    if let Some((reply, _)) = c.step_reply.take() {
        reply.err("step cancelled by resume");
    }
    drop(c);
    r.ok(frame_info());
}

pub fn step(req: &Value, r: Reply) {
    let n = req.get("n").and_then(Value::as_u64).unwrap_or(1).max(1) as u32;
    match dt_arg(req) {
        Err(e) => return r.err(e),
        Ok(Some(dt)) => {
            exe::write_f32(exe::FIXED_DT, dt);
        }
        Ok(None) => {}
    }
    let flush = req.get("flush").and_then(Value::as_bool).unwrap_or(true);
    let mut c = ctl();
    if let Some((old, _)) = c.step_reply.take() {
        old.err("step replaced by a newer step");
    }
    c.paused = true;
    c.steps = n;
    c.step_reply = Some((r, flush));
}

pub fn set_dt(req: &Value, r: Reply) {
    let Some(v) = req.get("value").and_then(Value::as_f64) else { return r.err("dt: value") };
    let old = exe::read_f32(exe::FIXED_DT);
    if exe::write_f32(exe::FIXED_DT, v as f32) {
        r.ok(json!({"old": old, "new": v as f32}))
    } else {
        r.err("dt: write failed")
    }
}

pub fn wait(req: &Value, r: Reply) {
    let timeout = req.get("timeout").and_then(Value::as_f64).unwrap_or(60.0);
    let lua = req.get("lua").and_then(Value::as_str).map(str::to_string);
    let until_frame = req.get("frames").and_then(Value::as_u64).map(|n| exe::frame().wrapping_add(n as u32));
    if lua.is_none() && until_frame.is_none() {
        return r.err("wait: lua or frames");
    }
    let w = Wait {
        reply: r,
        lua,
        until_frame,
        deadline: Instant::now() + Duration::from_secs_f64(timeout.max(0.0)),
        last_frame: u32::MAX,
    };
    ctl().waits.push(w);
}

fn check_waits() {
    let waits = std::mem::take(&mut ctl().waits);
    if waits.is_empty() {
        return;
    }
    let frame = exe::frame();
    let mut keep = Vec::new();
    for mut w in waits {
        if let Some(f) = w.until_frame {
            if frame.wrapping_sub(f) as i32 >= 0 && w.lua.is_none() {
                w.reply.ok(frame_info());
                continue;
            }
        }
        if let Some(code) = &w.lua {
            if w.last_frame != frame {
                w.last_frame = frame;
                match lua::truthy(code) {
                    Ok(Some(v)) => {
                        let mut info = frame_info();
                        info["value"] = v;
                        w.reply.ok(info);
                        continue;
                    }
                    Ok(None) => {}
                    Err(e) => {
                        w.reply.err(format!("wait: {e}"));
                        continue;
                    }
                }
            }
        }
        if Instant::now() >= w.deadline {
            w.reply.err(format!("wait: timed out at frame {frame}"));
            continue;
        }
        keep.push(w);
    }
    ctl().waits.extend(keep);
}
