//! A stand-in game pad for the exe's own pad poll (0x576370; docs/formats/
//! engine-api.md "Game pads"). The VM has no pad, so the exe's DirectInput
//! device pointer `[0xdf8f9c]` is null and the poll returns at once. `pad`
//! puts a small object there whose `Poll` succeeds and whose
//! `GetDeviceState` copies a DIJOYSTATE2 the harness sets, and marks the pad
//! found as an Xbox pad (`[0xdf8fa2]`, `[0xdf8fa0]`; `[0xdf8fa1]`, the
//! Logitech layout, cleared). From then on the exe's poll turns that state
//! into its events exactly as for a real pad: buttons, the hat, sticks with
//! the dead zone, the trigger axis, the double-A rule.
//!
//! Only the three methods the poll calls are real (`Acquire` +0x1c,
//! `GetDeviceState` +0x24, `Poll` +0x64); every other slot answers E_FAIL
//! with one argument (`AddRef`/`Release`/`Unacquire` take only `this`).

use std::ffi::c_void;
use std::sync::{Mutex, OnceLock};

use serde_json::{json, Value};

use crate::commands::Reply;
use crate::exe;

/// The device pointer the poll reads [EXE 0x57639e].
const DEVICE: usize = 0xdf8f9c;
/// Found an Xbox pad / the Logitech layout / found [EXE 0x577264–0x577271].
const XBOX: usize = 0xdf8fa0;
const LOGITECH: usize = 0xdf8fa1;
const FOUND: usize = 0xdf8fa2;

/// sizeof(DIJOYSTATE2): what the poll asks for (push 0x110).
const STATE_SIZE: usize = 0x110;

static STATE: Mutex<[u8; STATE_SIZE]> = Mutex::new([0; STATE_SIZE]);

/// The fake object: a COM object is a pointer to its vtable.
#[repr(C)]
struct Device {
    vtbl: *const usize,
}

// SAFETY: the object and its vtable are written once and only read after.
unsafe impl Send for Device {}
// SAFETY: as above.
unsafe impl Sync for Device {}

static OBJECT: OnceLock<(Box<[usize; 32]>, Box<Device>)> = OnceLock::new();

const E_FAIL: i32 = 0x80004005u32 as i32;

extern "stdcall" fn other(_this: *mut c_void) -> i32 {
    E_FAIL
}

extern "stdcall" fn ok(_this: *mut c_void) -> i32 {
    0
}

extern "stdcall" fn get_device_state(_this: *mut c_void, size: u32, data: *mut u8) -> i32 {
    let state = match STATE.lock() {
        Ok(s) => *s,
        Err(p) => *p.into_inner(),
    };
    let n = (size as usize).min(STATE_SIZE);
    if data.is_null() {
        return E_FAIL;
    }
    // SAFETY: the poll passes its own stack buffer of `size` (0x110) bytes;
    // we write at most that many.
    unsafe { std::ptr::copy_nonoverlapping(state.as_ptr(), data, n) };
    0
}

fn device() -> usize {
    let (_, dev) = OBJECT.get_or_init(|| {
        let mut vtbl = Box::new([other as usize; 32]);
        vtbl[0x1c / 4] = ok as usize; // Acquire
        vtbl[0x24 / 4] = get_device_state as usize;
        vtbl[0x64 / 4] = ok as usize; // Poll
        let dev = Box::new(Device {
            vtbl: vtbl.as_ptr(),
        });
        (vtbl, dev)
    });
    &**dev as *const Device as usize
}

fn put_u32(s: &mut [u8; STATE_SIZE], at: usize, v: u32) {
    s[at..at + 4].copy_from_slice(&v.to_le_bytes());
}

/// `{attach?, detach?, buttons?: mask, pov?: hundredths | -1, lx?, ly?, rx?,
/// ry?, z?: 0–65535}`: sets the pad's DIJOYSTATE2 (unset fields keep their
/// value; a fresh pad is idle: axes 32767, the hat centred, nothing
/// pressed) and, with `attach`, installs the device. `detach` puts the
/// null device back. -> the state set.
pub fn pad(req: &Value, r: Reply) {
    let mut s = match STATE.lock() {
        Ok(s) => s,
        Err(p) => p.into_inner(),
    };
    let attach = req.get("attach").and_then(Value::as_bool).unwrap_or(false);
    let fresh = exe::read_u32(DEVICE) != Some(device() as u32);
    if attach && fresh {
        *s = [0; STATE_SIZE];
        for at in [0x0, 0x4, 0x8, 0xc, 0x10, 0x14] {
            put_u32(&mut s, at, 32767);
        }
        put_u32(&mut s, 0x20, 0xffff_ffff);
    }
    for (key, at) in [
        ("lx", 0x0),
        ("ly", 0x4),
        ("z", 0x8),
        ("rx", 0xc),
        ("ry", 0x10),
    ] {
        if let Some(v) = req.get(key).and_then(Value::as_u64) {
            put_u32(&mut s, at, v.min(65535) as u32);
        }
    }
    if let Some(p) = req.get("pov").and_then(Value::as_i64) {
        put_u32(&mut s, 0x20, if p < 0 { 0xffff_ffff } else { p as u32 });
    }
    if let Some(mask) = req.get("buttons").and_then(Value::as_u64) {
        for i in 0..32 {
            s[0x30 + i] = if mask >> i & 1 != 0 { 0x80 } else { 0 };
        }
    }
    let state = *s;
    drop(s);
    if attach {
        let ok = exe::write(LOGITECH, &[0])
            && exe::write(XBOX, &[1])
            && exe::write(FOUND, &[1])
            && exe::write(DEVICE, &(device() as u32).to_le_bytes());
        if !ok {
            return r.err("pad: attach write failed");
        }
    }
    if req.get("detach").and_then(Value::as_bool).unwrap_or(false) && !exe::write(DEVICE, &[0; 4]) {
        return r.err("pad: detach write failed");
    }
    let u =
        |at: usize| u32::from_le_bytes([state[at], state[at + 1], state[at + 2], state[at + 3]]);
    let mask = (0..32)
        .filter(|i| state[0x30 + i] & 0x80 != 0)
        .fold(0u32, |m, i| m | 1 << i);
    r.ok(json!({
        "device": exe::read_u32(DEVICE),
        "found": exe::read(FOUND, 1).map(|b| b[0]),
        "lx": u(0x0), "ly": u(0x4), "z": u(0x8), "rx": u(0xc), "ry": u(0x10),
        "pov": u(0x20) as i32, "buttons": mask,
    }));
}
