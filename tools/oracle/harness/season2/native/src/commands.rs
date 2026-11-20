//! The command registry (S1 spec R5, kept for S2: the same protocol and
//! command names as S1's harness, so tools/oracle/harness.dart drives both). A command is a name, where it runs, a
//! one-line help and a function that answers through its [`Reply`] — at once
//! or later (`step`, `wait`, `shot` keep the reply until their condition is met).
//!
//! To add a command: write `fn my_cmd(req: &Value, r: Reply)` and add one
//! [`Command`] line to [`COMMANDS`]. `On::Main` commands run on the game's main
//! thread between frames (the pump hook), where calling into the exe is safe;
//! `On::Any` commands run on the connection's thread. Many reads need no Rust at
//! all: a Lua function `H.<name>` in harness.lua is callable as `{"cmd":"h","fn":"<name>"}`.

use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;

use crossbeam_channel::Sender;
use serde_json::{json, Value};

use crate::{capture, d3d, events, exe, game, input, lua, seed, PROTOCOL, VERSION};

pub struct Reply {
    id: Value,
    conn: u64,
    tx: Sender<String>,
    /// Shared with the main-thread watchdog's guard (game::queue): the first
    /// answer wins, a late one is dropped.
    answered: Arc<AtomicBool>,
}

impl Reply {
    pub fn new(id: Value, conn: u64, tx: Sender<String>) -> Self {
        Reply {
            id,
            conn,
            tx,
            answered: Arc::new(AtomicBool::new(false)),
        }
    }
    /// A second handle on the same request (the watchdog's).
    pub fn guard(&self) -> Reply {
        Reply {
            id: self.id.clone(),
            conn: self.conn,
            tx: self.tx.clone(),
            answered: self.answered.clone(),
        }
    }
    pub fn answered(&self) -> bool {
        self.answered.load(Ordering::SeqCst)
    }
    pub fn ok(self, result: Value) {
        if self.answered.swap(true, Ordering::SeqCst) {
            return;
        }
        let _ = self
            .tx
            .send(json!({"id": self.id, "ok": true, "result": result}).to_string());
    }
    pub fn err(self, error: impl Into<String>) {
        if self.answered.swap(true, Ordering::SeqCst) {
            return;
        }
        let _ = self
            .tx
            .send(json!({"id": self.id, "ok": false, "error": error.into()}).to_string());
    }
    pub fn done(self, r: Result<Value, String>) {
        match r {
            Ok(v) => self.ok(v),
            Err(e) => self.err(e),
        }
    }
    pub fn conn(&self) -> u64 {
        self.conn
    }
    pub fn sender(&self) -> Sender<String> {
        self.tx.clone()
    }
}

#[derive(Clone, Copy, PartialEq)]
pub enum On {
    /// On the connection's thread.
    Any,
    /// On the game's main thread, between frames.
    Main,
}

pub struct Command {
    pub name: &'static str,
    pub on: On,
    pub help: &'static str,
    pub run: fn(&Value, Reply),
}

pub static COMMANDS: &[Command] = &[
    Command { name: "ping", on: On::Any, help: "-> \"pong\"", run: |_, r| r.ok(json!("pong")) },
    Command { name: "help", on: On::Any, help: "-> every command with its help", run: help },
    Command { name: "status", on: On::Any, help: "-> frame, time, dt, fixed dt, paused, input gate, presents, capture; stalled_s (seconds since the frame counter last moved) and hung (stalled > 5 s while not paused)", run: status },
    Command { name: "lua", on: On::Main, help: "{code} runs Lua on the main state (pcall); -> the returned values as JSON", run: lua_cmd },
    Command { name: "lua.thread", on: On::Main, help: "{code} runs Lua as the game's DoString does (a ScriptThread: Yield/Sleep/*AndWait work); -> its returned values as strings", run: lua_thread },
    Command { name: "h", on: On::Main, help: "{fn, args?} calls H.<fn>(args...) of harness.lua (state, scenes, agents, chores, dialog, choose, debug_buttons, debug_press, ...)", run: h_cmd },
    Command { name: "every", on: On::Main, help: "{code?} runs this Lua on the main state after every frame, across state resets (no code: stop); -> the code", run: game::every },
    Command { name: "pause", on: On::Main, help: "holds the game before its next frame; -> frame", run: game::pause },
    Command { name: "resume", on: On::Main, help: "{dt?} lets frames run again (dt sets the fixed dt; 0 = wall clock)", run: game::resume },
    Command { name: "step", on: On::Main, help: "{n=1, dt?} runs n frames (at the fixed dt if given) and holds; answers after the n-th frame (and its capture) is done", run: game::step },
    Command { name: "dt", on: On::Main, help: "{value} sets the fixed frame dt (0 = wall clock); -> the old value", run: game::set_dt },
    Command { name: "wait", on: On::Main, help: "{lua?, frames?, timeout=60} answers once the Lua expression is truthy (checked after each frame) or n frames ran; error on timeout (wall seconds)", run: game::wait },
    Command { name: "capture", on: On::Main, help: "{dir, every=1, count?, prefix=\"f\", append=false, meta?, renders=2} saves the back buffer at Present as <dir>/<prefix><frame>.png (+ frames.jsonl, with meta = the values of that Lua run at each saved frame); count ends it; the image is the renders-th Present begun after the frame (2: the first can still show the previous frame)", run: capture::start },
    Command { name: "capture.stop", on: On::Main, help: "stops a capture; -> frames written", run: capture::stop },
    Command { name: "capture.flush", on: On::Main, help: "answers when every queued PNG is on disk", run: capture::flush },
    Command { name: "shot", on: On::Main, help: "{path} saves the next presented frame; answers when the PNG is written (the game must be running or stepping)", run: capture::shot },
    Command { name: "input", on: On::Main, help: "{key|code, action=press|down|up, x?, y?} queues an input event the way the window's handlers do (keys by VK through the exe's VK map, mouse left 0x1080 / right 0x1081, code = a raw input code)", run: input::input },
    Command { name: "pointer", on: On::Main, help: "{action=move|down|up|press, button=left|right|middle, x?, y?} the mouse as the game window gets it: the system cursor put at client pixel (x, y) if given, then the window procedure sent the move or button message at the cursor, so the exe's own handlers read the position and the agent under it; -> the cursor's client pixel and the game's CursorGetPos", run: crate::pointer::pointer },
    Command { name: "gate", on: On::Main, help: "{open?: bool} reads or sets the input gate (the window-active flag; closed = key input dropped)", run: input::gate },
    Command { name: "seed", on: On::Any, help: "{value?} pins the clock seed RandomSeed(0) uses at every boot (0 = time() again); -> pinned, last seed used, the Lua generator's state", run: seed::seed },
    Command { name: "luaseed", on: On::Any, help: "{value?} pins the Lua string-hash seed of every state made from now on (a u32, or \"off\" for makeseed's clock seed); -> the pin. Each new state emits a `lua_seed` event", run: crate::lua_seed::luaseed },
    Command { name: "rng", on: On::Any, help: "{trace?: bool, clear?: bool} counts the engine generators' draws by (generator, caller) while tracing; -> the counts and the Lua/engine generators' states", run: seed::rng },
    Command { name: "fmod", on: On::Main, help: "{on?: bool} hooks the exe's FMOD Studio imports for `sound` events (getEventByID names the GUID; start/stop), or unhooks them; off by default (on from the launch they shifted a load-timing race in the treasure room)", run: events::fmod },
    Command { name: "probe", on: On::Main, help: "{name, addr, reg?} hooks a main-thread function entry: each call emits a `probe` event (with the register's value; and the thread and frame timing that sound events carry)", run: crate::probe::probe },
    Command { name: "trace", on: On::Any, help: "-> and clears the last marks (frame begin/end, Present + thread id)", run: crate::trace::take },
    Command { name: "mem.read", on: On::Any, help: "{addr, len<=65536} -> hex (addresses as \"0x...\" strings: JSON numbers lose bits above 2^53)", run: mem_read },
    Command { name: "mem.write", on: On::Main, help: "{addr, hex} writes bytes between frames", run: mem_write },
    Command { name: "events.subscribe", on: On::Any, help: "streams {\"ev\":{...}} lines on this connection", run: events::subscribe },
    Command { name: "events.unsubscribe", on: On::Any, help: "stops the stream on this connection", run: events::unsubscribe_cmd },
    Command { name: "events.log", on: On::Any, help: "{path?} also appends events to a file in the VM (no path: stop)", run: events::log_cmd },
];

pub fn names() -> Vec<&'static str> {
    COMMANDS.iter().map(|c| c.name).collect()
}

pub fn dispatch(req: Value, reply: Reply) {
    let name = req.get("cmd").and_then(Value::as_str).unwrap_or("");
    let Some(c) = COMMANDS.iter().find(|c| c.name == name) else {
        return reply.err(format!("unknown command {name:?} (try help)"));
    };
    match c.on {
        On::Any => (c.run)(&req, reply),
        On::Main => {
            if !game::hooked() {
                return reply.err(format!(
                    "exe hooks are off ({}): main-thread commands can't run",
                    exe::off_reason()
                ));
            }
            game::queue(c.run, req, reply);
        }
    }
}

fn help(_: &Value, r: Reply) {
    let list: Vec<Value> = COMMANDS
        .iter()
        .map(|c| json!({"cmd": c.name, "main": c.on == On::Main, "help": c.help}))
        .collect();
    r.ok(json!({"build": VERSION, "protocol": PROTOCOL, "commands": list}))
}

fn status(_: &Value, r: Reply) {
    r.ok(json!({
        "frame": exe::frame(),
        "time": exe::read_f32(exe::a().total_time),
        "dt": exe::read_f32(exe::a().frame_dt),
        "fixed_dt": exe::read_f32(exe::a().fixed_dt),
        "gate": exe::read(exe::a().input_gate, 1).map(|b| b[0] != 0),
        "season": 2,
        "hooked": game::hooked(),
        "paused": game::paused(),
        "presents": d3d::presents(),
        "capture": capture::status_value(),
        "stalled_s": game::stalled_s(),
        "hung": game::hung(),
    }))
}

fn lua_cmd(req: &Value, r: Reply) {
    let Some(code) = req.get("code").and_then(Value::as_str) else {
        return r.err("lua: missing code");
    };
    r.done(lua::eval(code));
}

fn lua_thread(req: &Value, r: Reply) {
    let Some(code) = req.get("code").and_then(Value::as_str) else {
        return r.err("lua.thread: missing code");
    };
    r.done(lua::call_h("dostring", &[json!(code)]));
}

fn h_cmd(req: &Value, r: Reply) {
    let Some(f) = req.get("fn").and_then(Value::as_str) else {
        return r.err("h: missing fn");
    };
    let args: Vec<Value> = match req.get("args") {
        Some(Value::Array(a)) => a.clone(),
        Some(Value::Null) | None => vec![],
        Some(v) => vec![v.clone()],
    };
    r.done(lua::call_h(f, &args));
}

pub fn arg_usize(req: &Value, k: &str) -> Option<usize> {
    match req.get(k)? {
        Value::Number(n) => n.as_u64().map(|v| v as usize),
        Value::String(s) => {
            let s = s.trim();
            if let Some(h) = s.strip_prefix("0x") {
                usize::from_str_radix(h, 16).ok()
            } else {
                s.parse().ok()
            }
        }
        _ => None,
    }
}

fn mem_read(req: &Value, r: Reply) {
    let (Some(addr), Some(len)) = (arg_usize(req, "addr"), arg_usize(req, "len")) else {
        return r.err("mem.read: addr and len");
    };
    if len > 65536 {
        return r.err("mem.read: len > 65536");
    }
    match exe::read(addr, len) {
        Some(b) => r.ok(json!(b
            .iter()
            .map(|x| format!("{x:02x}"))
            .collect::<String>())),
        None => r.err(format!("mem.read: {addr:#x}+{len} unreadable")),
    }
}

fn mem_write(req: &Value, r: Reply) {
    let Some(addr) = arg_usize(req, "addr") else {
        return r.err("mem.write: addr");
    };
    let Some(hex) = req.get("hex").and_then(Value::as_str) else {
        return r.err("mem.write: hex");
    };
    let hex: String = hex.chars().filter(|c| !c.is_whitespace()).collect();
    if hex.len() % 2 != 0 {
        return r.err("mem.write: odd hex");
    }
    let bytes: Result<Vec<u8>, _> = (0..hex.len())
        .step_by(2)
        .map(|i| u8::from_str_radix(&hex[i..i + 2], 16))
        .collect();
    match bytes {
        Ok(b) if exe::write(addr, &b) => r.ok(json!(b.len())),
        Ok(_) => r.err(format!("mem.write: {addr:#x} not writable")),
        Err(e) => r.err(format!("mem.write: {e}")),
    }
}
