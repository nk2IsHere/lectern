//! The exe harness: a `d3d9.dll` proxy that the Windows VM's copy of S1
//! GameApp.exe loads from its own folder. It forwards Direct3D 9 to the system
//! DLL and, inside the game, runs Lua on the main thread, pauses and steps
//! frames, saves the back buffer, sends input and streams events, all over a
//! JSON-lines socket on 127.0.0.1 (docs/superpowers/specs/2026-10-23-exe-harness-design.md).
//!
//! Only for the 32-bit Windows target; the game addresses are those of S1 GOG
//! GameApp.exe (101 2015-RC 2016.05.17) loaded at 0x400000.
#![cfg(all(windows, target_arch = "x86"))]

mod capture;
mod commands;
mod d3d;
mod events;
mod exe;
mod exe_data;
mod game;
mod input;
mod log;
mod lua;
mod pad;
mod server;
mod trace;
mod wine;

use std::ffi::c_void;
use std::sync::Once;

pub(crate) const VERSION: &str =
    concat!(env!("CARGO_PKG_VERSION"), "+", env!("MCSM_HARNESS_BUILD"));
pub(crate) const PROTOCOL: u32 = 1;

static INIT: Once = Once::new();

/// Sets the harness up once, on the game's main thread, at its first
/// `Direct3DCreate9` call (engine init, before the main loop).
fn init() {
    INIT.call_once(|| {
        log::init();
        log::line(&format!("mcsm harness {VERSION} protocol {PROTOCOL}"));
        // A panic aborts the game (panic = "abort"); say where first.
        std::panic::set_hook(Box::new(|info| log::line(&format!("PANIC {info}"))));
        match exe::check() {
            Ok(()) => {
                game::install();
                events::install();
            }
            Err(e) => {
                log::line(&format!("exe hooks off: {e}"));
                exe::set_off_reason(e);
            }
        }
        wine::install();
        game::start_watchdog();
        server::start();
    });
}

/// `Direct3DCreate9` (the one d3d9 import of GameApp.exe).
///
/// # Safety
/// Called by the game's loader-bound import with the SDK version.
#[no_mangle]
pub unsafe extern "system" fn Direct3DCreate9(sdk: u32) -> *mut c_void {
    init();
    // SAFETY: forwards to the system d3d9 with the caller's argument.
    unsafe { d3d::create9(sdk) }
}

/// `Direct3DCreate9Ex`, forwarded; the device it makes is hooked as the other.
///
/// # Safety
/// As the system export.
#[no_mangle]
pub unsafe extern "system" fn Direct3DCreate9Ex(sdk: u32, out: *mut *mut c_void) -> i32 {
    // The game asks for D3D9Ex first: LoadLibrary("d3d9.dll") (our module, by
    // name) + GetProcAddress("Direct3DCreate9Ex") [EXE 0x47cc40, from 0x47d7de].
    init();
    // SAFETY: forwards to the system d3d9 with the caller's arguments.
    unsafe { d3d::create9ex(sdk, out) }
}

/// The `D3DPERF_*` set, forwarded unchanged (d3dx9 and tools look them up).
///
/// # Safety
/// As the system exports.
#[no_mangle]
pub unsafe extern "system" fn D3DPERF_BeginEvent(col: u32, name: *const u16) -> i32 {
    // SAFETY: forwards to the system export with the caller's arguments.
    unsafe {
        d3d::perf()
            .and_then(|p| p.begin_event)
            .map_or(0, |f| f(col, name))
    }
}
/// # Safety
/// As the system export.
#[no_mangle]
pub unsafe extern "system" fn D3DPERF_EndEvent() -> i32 {
    // SAFETY: forwards to the system export.
    unsafe { d3d::perf().and_then(|p| p.end_event).map_or(0, |f| f()) }
}
/// # Safety
/// As the system export.
#[no_mangle]
pub unsafe extern "system" fn D3DPERF_GetStatus() -> u32 {
    // SAFETY: forwards to the system export.
    unsafe { d3d::perf().and_then(|p| p.get_status).map_or(0, |f| f()) }
}
/// # Safety
/// As the system export.
#[no_mangle]
pub unsafe extern "system" fn D3DPERF_QueryRepeatFrame() -> i32 {
    // SAFETY: forwards to the system export.
    unsafe {
        d3d::perf()
            .and_then(|p| p.query_repeat_frame)
            .map_or(0, |f| f())
    }
}
/// # Safety
/// As the system export.
#[no_mangle]
pub unsafe extern "system" fn D3DPERF_SetMarker(col: u32, name: *const u16) {
    // SAFETY: forwards to the system export with the caller's arguments.
    unsafe {
        if let Some(f) = d3d::perf().and_then(|p| p.set_marker) {
            f(col, name)
        }
    }
}
/// # Safety
/// As the system export.
#[no_mangle]
pub unsafe extern "system" fn D3DPERF_SetOptions(options: u32) {
    // SAFETY: forwards to the system export with the caller's argument.
    unsafe {
        if let Some(f) = d3d::perf().and_then(|p| p.set_options) {
            f(options)
        }
    }
}
/// # Safety
/// As the system export.
#[no_mangle]
pub unsafe extern "system" fn D3DPERF_SetRegion(col: u32, name: *const u16) {
    // SAFETY: forwards to the system export with the caller's arguments.
    unsafe {
        if let Some(f) = d3d::perf().and_then(|p| p.set_region) {
            f(col, name)
        }
    }
}

/// Homebrew's i686 MinGW unwinds with SJLJ, while Rust's prebuilt std refers
/// to DWARF's `_Unwind_Resume` in its landing pads. With `panic = "abort"`
/// nothing ever unwinds, so the symbol only has to exist for the link.
#[no_mangle]
pub extern "C" fn _Unwind_Resume() -> ! {
    std::process::abort()
}
