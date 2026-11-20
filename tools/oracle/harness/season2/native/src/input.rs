//! Input through the engine's own queue: the enqueue the window's key
//! handlers call, on the main thread between frames, so the events are
//! dispatched by the next frame's input step. Keys go through the handlers'
//! own VK → code map (formats/s2/exe.md "Key handlers").

use std::sync::atomic::Ordering;

use serde_json::{json, Value};
use windows::Win32::Foundation::{HWND, LPARAM, POINT, RECT, WPARAM};
use windows::Win32::Graphics::Gdi::{ClientToScreen, ScreenToClient};
use windows::Win32::UI::WindowsAndMessaging::{
    GetClientRect, GetCursorPos, SendMessageW, SetCursorPos, WM_LBUTTONDOWN, WM_LBUTTONUP,
    WM_MBUTTONDOWN, WM_MBUTTONUP, WM_MOUSEMOVE, WM_RBUTTONDOWN, WM_RBUTTONUP,
};

use crate::commands::Reply;
use crate::d3d::GAME_HWND;
use crate::exe;

/// A key's VK, or a mouse button's input code (left 0x1080, right 0x1081 as
/// the button handlers send them; middle 0x302).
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
    // Keys are VKs, mapped as the key handlers map them;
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

// The mouse as the game window gets it: the system cursor, and the move and
// button messages sent to the window procedure on the main thread, so the
// exe's own mouse handlers run (formats/s2/exe.md, the mouse handlers): they
// read the cursor's position and pick the agent under it themselves, which
// `input`'s queued buttons (no agent, at 0, 0) cannot stand in for.

// wParam's held-button bits (MK_LBUTTON, MK_RBUTTON, MK_MBUTTON).
const MK_LBUTTON: usize = 0x1;
const MK_RBUTTON: usize = 0x2;
const MK_MBUTTON: usize = 0x10;

fn cursor_in_client(hwnd: HWND) -> Option<POINT> {
    let mut p = POINT::default();
    // SAFETY: plain user32 calls with a live window and a local point.
    unsafe {
        GetCursorPos(&mut p).ok()?;
        ScreenToClient(hwnd, &mut p).as_bool().then_some(p)
    }
}

pub fn pointer(req: &Value, r: Reply) {
    let hwnd = HWND(GAME_HWND.load(Ordering::SeqCst) as *mut _);
    if hwnd.0.is_null() {
        return r.err("pointer: no game window yet");
    }
    let action = req.get("action").and_then(Value::as_str).unwrap_or("press");
    let button = req.get("button").and_then(Value::as_str).unwrap_or("left");
    let (down, up, held) = match button {
        "left" => (WM_LBUTTONDOWN, WM_LBUTTONUP, MK_LBUTTON),
        "right" => (WM_RBUTTONDOWN, WM_RBUTTONUP, MK_RBUTTON),
        "middle" => (WM_MBUTTONDOWN, WM_MBUTTONUP, MK_MBUTTON),
        _ => return r.err("pointer: button left|right|middle"),
    };
    let msgs: &[(u32, usize)] = match action {
        "move" => &[(WM_MOUSEMOVE, 0)],
        "down" => &[(down, held)],
        "up" => &[(up, 0)],
        "press" => &[(down, held), (up, 0)],
        _ => return r.err("pointer: action move|down|up|press"),
    };
    let px = req.get("x").and_then(Value::as_i64);
    let py = req.get("y").and_then(Value::as_i64);
    if let (Some(x), Some(y)) = (px, py) {
        let mut p = POINT {
            x: x as i32,
            y: y as i32,
        };
        // SAFETY: user32 calls with a live window and a local point.
        let ok =
            unsafe { ClientToScreen(hwnd, &mut p).as_bool() && SetCursorPos(p.x, p.y).is_ok() };
        if !ok {
            return r.err("pointer: SetCursorPos failed");
        }
    }
    let Some(at) = cursor_in_client(hwnd) else {
        return r.err("pointer: GetCursorPos failed");
    };
    // A message's lParam holds the client point as two signed 16-bit halves.
    let lp = LPARAM((((at.y as u16 as u32) << 16) | at.x as u16 as u32) as isize);
    for &(msg, keys) in msgs {
        // SAFETY: the main thread, between frames; SendMessageW runs the
        // window procedure here, as the pump would dispatch the message.
        unsafe { SendMessageW(hwnd, msg, Some(WPARAM(keys)), Some(lp)) };
    }
    let mut rc = RECT::default();
    // SAFETY: a live window and a local rect.
    let _ = unsafe { GetClientRect(hwnd, &mut rc) };
    r.ok(json!({"action": action, "button": button, "x": at.x, "y": at.y, "client": [rc.right - rc.left, rc.bottom - rc.top]}));
}
