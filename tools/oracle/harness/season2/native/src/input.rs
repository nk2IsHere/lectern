//! Input through the engine's own queue (S2 design R6): the enqueue
//! 0x140292810 the window's key handlers call, on the main thread between
//! frames, so the events are dispatched by the next frame's input step. Keys
//! go through the handlers' own VK → code map 0x1404783a0.

use serde_json::{json, Value};

use crate::commands::Reply;
use crate::exe;

/// A key's VK, or a mouse button's input code (left 0x1080, right 0x1081 as
/// the button handlers send them [EXE 0x14093f771]; middle 0x302).
fn code_of(name: &str) -> Option<u32> {
    let n = name.to_ascii_lowercase();
    let named = match n.as_str() {
        "space" => 0x20,
        "enter" | "return" => 0x0d,
        "esc" | "escape" => 0x1b,
        "tab" => 0x09,
        "backspace" => 0x08,
        "shift" => 0x10,
        "ctrl" | "control" => 0x11,
        "alt" => 0x12,
        "left" => 0x25,
        "up" => 0x26,
        "right" => 0x27,
        "down" => 0x28,
        "mouse" | "lmb" | "mouse1" => 0x1080,
        "rmb" | "mouse2" => 0x1081,
        "mmb" | "mouse3" => 0x302,
        _ => 0,
    };
    if named != 0 {
        return Some(named);
    }
    if let Some(f) = n.strip_prefix('f') {
        if let Ok(k) = f.parse::<u32>() {
            if (1..=12).contains(&k) {
                return Some(0x6f + k);
            }
        }
    }
    if n.len() == 1 {
        let c = n.as_bytes()[0].to_ascii_uppercase();
        if c.is_ascii_alphanumeric() {
            return Some(c as u32);
        }
    }
    if let Some(h) = n.strip_prefix("0x") {
        return u32::from_str_radix(h, 16).ok();
    }
    None
}

fn gate_open() -> bool {
    exe::read(exe::a().input_gate, 1)
        .map(|b| b[0] != 0)
        .unwrap_or(false)
}

pub fn input(req: &Value, r: Reply) {
    let code = match (req.get("code"), req.get("key").and_then(Value::as_str)) {
        (Some(c), _) if c.is_u64() => c.as_u64().map(|c| c as u32),
        (_, Some(k)) => code_of(k),
        _ => None,
    };
    let Some(code) = code else {
        return r.err("input: key (name, VK hex 0x..) or code");
    };
    let action = req.get("action").and_then(Value::as_str).unwrap_or("press");
    let x = req.get("x").and_then(Value::as_f64).unwrap_or(0.0) as f32;
    let y = req.get("y").and_then(Value::as_f64).unwrap_or(0.0) as f32;
    let kinds: &[u32] = match action {
        "press" => &[0, 1],
        "down" => &[0],
        "up" => &[1],
        _ => return r.err("input: action press|down|up"),
    };
    let gate = gate_open();
    // Keys are VKs, mapped as the key handlers map them [EXE 0x14093f60a];
    // mouse codes (0x1000 bit) and raw codes (`code`) go in as given.
    let raw = req.get("code").is_some() || code & 0x1000 != 0;
    let code = if raw {
        code
    } else {
        // SAFETY: the map is a pure switch over the VK.
        unsafe { exe::vk_to_code(code) }
    };
    for &kind in kinds {
        let mut targets: u64 = 0;
        // SAFETY: main thread between frames; the arguments are those the
        // key handlers pass (no agent, controller −1, an empty target list).
        unsafe { exe::input_enqueue(code, kind, x, y, 0, -1, &mut targets) };
    }
    r.ok(json!({"code": code, "action": action, "gate": gate, "dropped": !gate && code & 0x1000 == 0}));
}

pub fn gate(req: &Value, r: Reply) {
    if let Some(open) = req.get("open").and_then(Value::as_bool) {
        if !exe::write(exe::a().input_gate, &[open as u8]) {
            return r.err("gate: write failed");
        }
    }
    r.ok(json!({"open": gate_open()}));
}
