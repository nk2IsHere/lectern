//! The S2 exe harness: a `d3d11.dll` proxy that S2 Minecraft2.exe (x64) loads
//! from its own folder under Wine. It forwards Direct3D 11 to DXVK's d3d11
//! (loaded by full path under another name) and, inside the game, runs Lua on
//! the main thread, pauses and steps frames at a fixed dt, saves the back
//! buffer, sends input and streams events, all over the same JSON-lines
//! socket protocol as S1's harness (tools/oracle/harness/README.md).
//!
//! Only for the x64 Windows target; the exe's addresses come from its data
//! file (exe_data.rs).
#![cfg(all(windows, target_arch = "x86_64"))]

mod capture;
mod clock;
mod commands;
mod d3d;
mod events;
mod exe;
#[path = "../../../native/src/exe_data.rs"]
mod exe_data;
mod fmod_values;
mod game;
mod input;
#[path = "../../../native/src/log.rs"]
mod log;
mod lua;
mod lua_seed;
mod pointer;
mod probe;
mod seed;
#[path = "../../../native/src/server.rs"]
mod server;
#[path = "../../../native/src/trace.rs"]
mod trace;

use std::ffi::c_void;
use std::sync::Once;

pub(crate) const VERSION: &str = concat!(
    env!("CARGO_PKG_VERSION"),
    "+",
    env!("MCSM_HARNESS_BUILD"),
    "-s2"
);
pub(crate) const PROTOCOL: u32 = 1;

static INIT: Once = Once::new();

/// Sets the harness up once, from DllMain while the loader resolves the
/// exe's imports: the exe is mapped but its entry point hasn't run, so the
/// main-thread code can be patched with no thread inside it. (D3D11CreateDevice
/// comes later and maybe on another thread.) The watchdog and server threads
/// start running once the loader lock is released.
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
                seed::install();
                seed::install_step();
                lua_seed::install();
            }
            Err(e) => {
                log::line(&format!("exe hooks off: {e}"));
                exe::set_off_reason(e);
            }
        }
        game::start_watchdog();
        server::start();
    });
}

/// DLL_PROCESS_ATTACH runs the setup.
///
/// # Safety
/// Called by the loader.
#[no_mangle]
pub unsafe extern "system" fn DllMain(
    _module: *mut c_void,
    reason: u32,
    _reserved: *mut c_void,
) -> i32 {
    if reason == 1 {
        init();
    }
    1
}

/// `D3D11CreateDevice` (the one d3d11 import of Minecraft2.exe).
///
/// # Safety
/// As the system export.
#[no_mangle]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "system" fn D3D11CreateDevice(
    adapter: *mut c_void,
    driver: i32,
    software: isize,
    flags: u32,
    levels: *const i32,
    nlevels: u32,
    sdk: u32,
    out: *mut *mut c_void,
    level: *mut i32,
    ctx: *mut *mut c_void,
) -> i32 {
    init();
    // SAFETY: forwards to DXVK's d3d11 with the caller's arguments.
    unsafe {
        d3d::create_device(
            adapter, driver, software, flags, levels, nlevels, sdk, out, level, ctx,
        )
    }
}

/// `D3D11CreateDeviceAndSwapChain`, forwarded (for anything that looks it up
/// in the module the game loaded as d3d11.dll).
///
/// # Safety
/// As the system export.
#[no_mangle]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "system" fn D3D11CreateDeviceAndSwapChain(
    adapter: *mut c_void,
    driver: i32,
    software: isize,
    flags: u32,
    levels: *const i32,
    nlevels: u32,
    sdk: u32,
    desc: *const c_void,
    swap: *mut *mut c_void,
    out: *mut *mut c_void,
    level: *mut i32,
    ctx: *mut *mut c_void,
) -> i32 {
    init();
    // SAFETY: forwards to DXVK's d3d11 with the caller's arguments.
    unsafe {
        d3d::create_device_and_swap_chain(
            adapter, driver, software, flags, levels, nlevels, sdk, desc, swap, out, level, ctx,
        )
    }
}
