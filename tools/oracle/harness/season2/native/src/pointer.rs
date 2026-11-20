//! The mouse as the game window gets it: the system cursor, and the move and
//! button messages sent to the window procedure on the main thread, so the
//! exe's own mouse handlers run (formats/s2/exe.md "Mouse handlers"): they
//! read the cursor's position and pick the agent under it themselves, which
//! `input`'s queued buttons (no agent, at 0, 0) cannot stand in for.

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
