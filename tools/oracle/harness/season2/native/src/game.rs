//! The two main-thread hooks: the message pump runs the queued commands and
//! the pending waits; the frame is replaced by a function that holds it while
//! paused and counts steps. A held turn returns true (false makes the main
//! loop set its quit flag; formats/s2/exe.md "Main loop").

use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU8, Ordering};
use std::sync::{Arc, Mutex, MutexGuard, OnceLock};
use std::time::{Duration, Instant};

use crossbeam_channel::{unbounded, Receiver, Sender};
use ilhook::x64::{CallbackOption, HookFlags, HookType, Hooker, Registers};
use serde_json::{json, Value};

use crate::commands::Reply;
use crate::{capture, exe, log, lua};

struct Job {
    run: fn(&Value, Reply),
    req: Value,
    reply: Reply,
    /// 0 queued, 1 running, 2 returned (the watchdog's view).
    state: Arc<AtomicU8>,
}

/// A main-thread command the watchdog keeps an eye on: its guard answers
/// with an error when the main thread doesn't take it, or doesn't return
/// from it, within `limit` (the request's `server_timeout`, default 30 s), so
/// a hung game never blocks the client forever. Commands that answer later
/// (step, wait, shot) return at once and are not timed here.
struct Watched {
    name: String,
    guard: Reply,
    state: Arc<AtomicU8>,
    since: Instant,
    started: Option<Instant>,
    limit: Duration,
}

static WATCHED: Mutex<Vec<Watched>> = Mutex::new(Vec::new());

/// The frame counter as the watchdog last saw it change, and when.
static LAST_FRAME: AtomicU32 = AtomicU32::new(0);
static LAST_CHANGE: Mutex<Option<Instant>> = Mutex::new(None);

/// Seconds since the game's frame counter last moved (watchdog thread,
/// sampled every 250 ms).
pub fn stalled_s() -> f64 {
    let now = exe::frame();
    let mut lc = LAST_CHANGE.lock().unwrap_or_else(|e| e.into_inner());
    if LAST_FRAME.swap(now, Ordering::SeqCst) != now || lc.is_none() {
        *lc = Some(Instant::now());
    }
    lc.map(|t| t.elapsed().as_secs_f64()).unwrap_or(0.0)
}

/// The main loop stopped: no frame for > 5 s while not paused.
pub fn hung() -> bool {
    !paused() && stalled_s() > 5.0
}

pub fn start_watchdog() {
    let _ = std::thread::Builder::new().name("harness-watchdog".into()).spawn(|| loop {
        std::thread::sleep(Duration::from_millis(250));
        let stalled = stalled_s();
        let mut w = WATCHED.lock().unwrap_or_else(|e| e.into_inner());
        w.retain_mut(|j| {
            let st = j.state.load(Ordering::SeqCst);
            if st == 2 || j.guard.answered() {
                return false;
            }
            if st == 1 && j.started.is_none() {
                j.started = Some(Instant::now());
            }
            let (late, what) = match j.started {
                None => (j.since.elapsed() > j.limit, "was not taken by the main thread"),
                Some(t) => (t.elapsed() > j.limit, "is still running on the main thread"),
            };
            if late {
                j.guard.guard().err(format!(
                    "{} {} after {:.0} s (frame {}, no new frame for {:.1} s{}): run `recover` if the game hung",
                    j.name,
                    what,
                    j.limit.as_secs_f64(),
                    exe::frame(),
                    stalled,
                    if paused() { ", paused" } else { "" },
                ));
                return false;
            }
            true
        });
    });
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
    let state = Arc::new(AtomicU8::new(0));
    let limit = req
        .get("server_timeout")
        .and_then(Value::as_f64)
        .unwrap_or(30.0)
        .max(1.0);
    WATCHED
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .push(Watched {
            name: req
                .get("cmd")
                .and_then(Value::as_str)
                .unwrap_or("?")
                .to_string(),
            guard: reply.guard(),
            state: state.clone(),
            since: Instant::now(),
            started: None,
            limit: Duration::from_secs_f64(limit),
        });
    let _ = jobs().0.send(Job {
        run,
        req,
        reply,
        state,
    });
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

static CTL: Mutex<Ctl> = Mutex::new(Ctl {
    paused: false,
    steps: 0,
    step_reply: None,
    waits: Vec::new(),
});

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
        Hooker::new(
            exe::a().pump_fn,
            HookType::JmpBack(on_pump),
            CallbackOption::None,
            0,
            HookFlags::empty(),
        )
        .hook()
    };
    // SAFETY: as above; the frame takes no arguments and returns a bool.
    let frame = unsafe {
        Hooker::new(
            exe::a().frame_fn,
            HookType::Retn(on_frame),
            CallbackOption::None,
            0,
            HookFlags::empty(),
        )
        .hook()
    };
    // SAFETY: as above; the site is the instruction after the tick stores
    // its wall-clock delta, a RIP-relative load whose bytes were checked.
    let real_dt = unsafe {
        Hooker::new(
            exe::a().real_dt_site,
            HookType::JmpBack(on_real_dt),
            CallbackOption::None,
            0,
            HookFlags::empty(),
        )
        .hook()
    };
    match real_dt {
        Ok(h) => std::mem::forget(h),
        Err(e) => log::line(&format!("real dt hook failed: {e:?}")),
    }
    crate::clock::install();
    match (pump, frame) {
        (Ok(p), Ok(f)) => {
            // The hooks stay for the life of the process.
            std::mem::forget(p);
            std::mem::forget(f);
            HOOKED.store(true, Ordering::SeqCst);
            log::line(&format!(
                "hooked pump {:#x} and frame {:#x}",
                exe::a().pump_fn,
                exe::a().frame_fn
            ));
        }
        (p, f) => log::line(&format!(
            "hooking failed: pump {:?} frame {:?}",
            p.err(),
            f.err()
        )),
    }
}

/// The tick's wall-clock delta, which the engine keeps beside its game dt
/// and some timers count (a dialog Wait's time condition): set to the fixed
/// dt while one is set, so those timers follow the stepped frames as the
/// game dt does (docs/formats/s2/exe.md "Tick").
unsafe extern "win64" fn on_real_dt(_regs: *mut Registers, _user: usize) {
    let fixed = exe::read_f32(exe::a().fixed_dt).unwrap_or(0.0);
    if fixed > 0.0 {
        exe::write_f32(exe::a().real_dt, fixed);
    }
}

unsafe extern "win64" fn on_pump(_regs: *mut Registers, _user: usize) {
    while let Ok(job) = jobs().1.try_recv() {
        if job.reply.answered() {
            // The watchdog gave up on it; don't run it late.
            job.state.store(2, Ordering::SeqCst);
            continue;
        }
        job.state.store(1, Ordering::SeqCst);
        (job.run)(&job.req, job.reply);
        job.state.store(2, Ordering::SeqCst);
    }
    check_waits();
}

unsafe extern "win64" fn on_frame(_regs: *mut Registers, ori: usize, _user: usize) -> usize {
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
        // quit.
        std::thread::sleep(Duration::from_millis(2));
        return 1;
    }
    crate::trace::mark("frame_begin");
    crate::clock::frame_begin();
    crate::probe::frame_begin();
    // SAFETY: `ori` is the relocated original frame (no arguments, bool in al).
    let f: unsafe extern "C" fn() -> u8 = unsafe { std::mem::transmute(ori) };
    // SAFETY: the game's own frame, called where the main loop called it.
    let r = unsafe { f() };
    crate::probe::frame_end();
    crate::trace::mark("frame_end");
    after_frame();
    r as usize
}

/// Lua run on the main state after every frame (`every {code}`), in
/// whatever state is current: it outlives the engine's state resets
/// (project switch, LoadScript), unlike a callback registered in the game's Lua.
static EVERY: Mutex<Option<String>> = Mutex::new(None);

pub fn every(req: &Value, r: Reply) {
    let code = req
        .get("code")
        .and_then(Value::as_str)
        .filter(|c| !c.is_empty())
        .map(str::to_string);
    *EVERY.lock().unwrap_or_else(|e| e.into_inner()) = code.clone();
    r.ok(json!({"code": code}));
}

/// H.keep's values as the last state left them, for the next state
/// (harness_s2.lua "Values a run keeps").
static KEPT: Mutex<Value> = Mutex::new(Value::Null);

/// Gives the current state the kept values when it has none yet, and takes
/// back what it holds.
fn sync_kept() {
    let mut kept = KEPT.lock().unwrap_or_else(|e| e.into_inner());
    match lua::call_h("sync_kept", &[kept.clone()]) {
        Ok(v) => *kept = v,
        Err(e) => log::line(&format!("sync_kept: {e}")),
    }
}

fn after_frame() {
    let every = EVERY.lock().unwrap_or_else(|e| e.into_inner()).clone();
    if let Some(code) = every {
        sync_kept();
        if let Err(e) = lua::eval(&code) {
            log::line(&format!("every: {e}"));
        }
        sync_kept();
    }
    capture::frame_end();
    crate::events::drain_lua();
    let done = {
        let mut c = ctl();
        if c.paused && c.steps == 0 {
            c.step_reply.take()
        } else {
            None
        }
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
        "time": exe::read_f32(exe::a().total_time),
        "dt": exe::read_f32(exe::a().frame_dt),
        "fixed_dt": exe::read_f32(exe::a().fixed_dt),
    })
}

fn dt_arg(req: &Value) -> Result<Option<f32>, String> {
    match req.get("dt") {
        None | Some(Value::Null) => Ok(None),
        Some(v) => v
            .as_f64()
            .map(|d| Some(d as f32))
            .ok_or_else(|| "dt must be a number".into()),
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
            exe::write_f32(exe::a().fixed_dt, dt);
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
            exe::write_f32(exe::a().fixed_dt, dt);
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
    let Some(v) = req.get("value").and_then(Value::as_f64) else {
        return r.err("dt: value");
    };
    let old = exe::read_f32(exe::a().fixed_dt);
    if exe::write_f32(exe::a().fixed_dt, v as f32) {
        r.ok(json!({"old": old, "new": v as f32}))
    } else {
        r.err("dt: write failed")
    }
}

pub fn wait(req: &Value, r: Reply) {
    let timeout = req.get("timeout").and_then(Value::as_f64).unwrap_or(60.0);
    let lua = req.get("lua").and_then(Value::as_str).map(str::to_string);
    let until_frame = req
        .get("frames")
        .and_then(Value::as_u64)
        .map(|n| exe::frame().wrapping_add(n as u32));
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
