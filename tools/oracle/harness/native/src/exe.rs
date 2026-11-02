//! S1 GameApp.exe: the addresses the harness uses, read from the exe data
//! file that matches the loaded module (`exe_data`), and thin wrappers to
//! read, write and call into it. The facts behind them are in
//! docs/formats/engine-api.md.

use std::ffi::{c_char, c_int, c_void};
use std::sync::OnceLock;

use windows::Win32::System::Diagnostics::Debug::{ReadProcessMemory, WriteProcessMemory};
use windows::Win32::System::LibraryLoader::GetModuleHandleW;
use windows::Win32::System::Memory::{
    VirtualProtect, PAGE_EXECUTE_READWRITE, PAGE_PROTECTION_FLAGS,
};
use windows::Win32::System::Threading::GetCurrentProcess;

use crate::exe_data::{self, ExeData};

include!(concat!(env!("OUT_DIR"), "/exes.rs"));

/// The addresses the harness uses, from the matching exe data file
/// (`exe_data`); all zero until [`check`] has found one, so reads before
/// that (or without one) fail instead of touching the exe.
pub struct Addrs {
    pub main_state: usize,
    pub cur_coroutine: usize,
    pub frame_counter: usize,
    pub frame_dt: usize,
    pub total_time: usize,
    pub fixed_dt: usize,
    pub input_gate: usize,
    pub frame_fn: usize,
    pub pump_fn: usize,
    pub lua_gettop: usize,
    pub lua_settop: usize,
    pub lua_type: usize,
    pub lua_tolstring: usize,
    pub lua_getfield: usize,
    pub lua_setfield: usize,
    pub lua_pushlstring: usize,
    pub lua_pcallk: usize,
    pub lual_loadbufferx: usize,
    pub input_enqueue: usize,
    pub agent_set_visible: usize,
    pub chore_play: usize,
    pub controller_stop: usize,
    pub controller_kill: usize,
    pub get_event_by_id_call: usize,
    pub stop_channel: usize,
    pub stop_channel_ring_out: usize,
    pub fmod_event_start: usize,
    pub fmod_event_stop: usize,
    pub fmod_event_set_volume: usize,
    pub fmod_event_set_paused: usize,
    pub pad_device: usize,
    pub pad_xbox: usize,
    pub pad_logitech: usize,
    pub pad_found: usize,
}

impl Addrs {
    const NONE: Addrs = Addrs {
        main_state: 0,
        cur_coroutine: 0,
        frame_counter: 0,
        frame_dt: 0,
        total_time: 0,
        fixed_dt: 0,
        input_gate: 0,
        frame_fn: 0,
        pump_fn: 0,
        lua_gettop: 0,
        lua_settop: 0,
        lua_type: 0,
        lua_tolstring: 0,
        lua_getfield: 0,
        lua_setfield: 0,
        lua_pushlstring: 0,
        lua_pcallk: 0,
        lual_loadbufferx: 0,
        input_enqueue: 0,
        agent_set_visible: 0,
        chore_play: 0,
        controller_stop: 0,
        controller_kill: 0,
        get_event_by_id_call: 0,
        stop_channel: 0,
        stop_channel_ring_out: 0,
        fmod_event_start: 0,
        fmod_event_stop: 0,
        fmod_event_set_volume: 0,
        fmod_event_set_paused: 0,
        pad_device: 0,
        pad_xbox: 0,
        pad_logitech: 0,
        pad_found: 0,
    };

    fn from(d: &ExeData) -> Result<Addrs, String> {
        Ok(Addrs {
            main_state: d.addr("main_state")?,
            cur_coroutine: d.addr("cur_coroutine")?,
            frame_counter: d.addr("frame_counter")?,
            frame_dt: d.addr("frame_dt")?,
            total_time: d.addr("total_time")?,
            fixed_dt: d.addr("fixed_dt")?,
            input_gate: d.addr("input_gate")?,
            frame_fn: d.addr("frame_fn")?,
            pump_fn: d.addr("pump_fn")?,
            lua_gettop: d.addr("lua_gettop")?,
            lua_settop: d.addr("lua_settop")?,
            lua_type: d.addr("lua_type")?,
            lua_tolstring: d.addr("lua_tolstring")?,
            lua_getfield: d.addr("lua_getfield")?,
            lua_setfield: d.addr("lua_setfield")?,
            lua_pushlstring: d.addr("lua_pushlstring")?,
            lua_pcallk: d.addr("lua_pcallk")?,
            lual_loadbufferx: d.addr("lual_loadbufferx")?,
            input_enqueue: d.addr("input_enqueue")?,
            agent_set_visible: d.addr("agent_set_visible")?,
            chore_play: d.addr("chore_play")?,
            controller_stop: d.addr("controller_stop")?,
            controller_kill: d.addr("controller_kill")?,
            get_event_by_id_call: d.addr("get_event_by_id_call")?,
            stop_channel: d.addr("stop_channel")?,
            stop_channel_ring_out: d.addr("stop_channel_ring_out")?,
            fmod_event_start: d.addr("fmod_event_start")?,
            fmod_event_stop: d.addr("fmod_event_stop")?,
            fmod_event_set_volume: d.addr("fmod_event_set_volume")?,
            fmod_event_set_paused: d.addr("fmod_event_set_paused")?,
            pad_device: d.addr("pad_device")?,
            pad_xbox: d.addr("pad_xbox")?,
            pad_logitech: d.addr("pad_logitech")?,
            pad_found: d.addr("pad_found")?,
        })
    }
}

static ADDRS: OnceLock<Addrs> = OnceLock::new();
static OFF_REASON: OnceLock<String> = OnceLock::new();

/// Why the hooks are off (no matching data file, unexpected bytes), for the
/// answer to a main-thread command.
pub fn off_reason() -> &'static str {
    OFF_REASON.get().map_or("see harness.log", String::as_str)
}

pub fn set_off_reason(e: String) {
    let _ = OFF_REASON.set(e);
}

/// This exe's addresses (all zero when no data file matched).
pub fn a() -> &'static Addrs {
    ADDRS.get().unwrap_or(&Addrs::NONE)
}

/// Finds this exe's data file by the loaded module's identity, checks the
/// hook sites' bytes and makes the addresses live; an error says why the
/// hooks stay off.
pub fn check() -> Result<(), String> {
    // SAFETY: GetModuleHandleW(None) returns the exe's own module handle.
    let base = unsafe { GetModuleHandleW(None) }
        .map_err(|e| e.to_string())?
        .0 as usize;
    let found = exe_data::identify(base, read)?;
    let data = exe_data::select(EXES, &found, "GameApp.exe")?;
    exe_data::check_sites(&data, &["frame_fn", "pump_fn"], read)?;
    let addrs = Addrs::from(&data)?;
    let _ = ADDRS.set(addrs);
    crate::log::line(&format!("exe data {}", data.id));
    Ok(())
}

/// Reads memory without faulting (ReadProcessMemory on our own process).
pub fn read(addr: usize, len: usize) -> Option<Vec<u8>> {
    let mut buf = vec![0u8; len];
    let mut got = 0usize;
    // SAFETY: the destination is our own buffer of `len` bytes; the source is
    // validated by the kernel, which fails instead of faulting.
    let ok = unsafe {
        ReadProcessMemory(
            GetCurrentProcess(),
            addr as *const c_void,
            buf.as_mut_ptr().cast(),
            len,
            Some(&mut got),
        )
    };
    (ok.is_ok() && got == len).then_some(buf)
}

/// Writes memory (WriteProcessMemory on our own process; on Windows it
/// handles read-only and code pages). Wine's WriteProcessMemory doesn't lift
/// a read-only page (DXVK's vtables in .rdata), so on failure the page is
/// made writable with VirtualProtect for the write and restored after.
/// Returns false on failure.
pub fn write(addr: usize, bytes: &[u8]) -> bool {
    let mut put = 0usize;
    // SAFETY: the source is our own slice; the kernel validates the target.
    let ok = unsafe {
        WriteProcessMemory(
            GetCurrentProcess(),
            addr as *const c_void,
            bytes.as_ptr().cast(),
            bytes.len(),
            Some(&mut put),
        )
    };
    if ok.is_ok() && put == bytes.len() {
        return true;
    }
    let mut old = PAGE_PROTECTION_FLAGS(0);
    // SAFETY: changes only the protection of the pages being written; the
    // kernel validates the range and fails on unmapped memory.
    if unsafe {
        VirtualProtect(
            addr as *const c_void,
            bytes.len(),
            PAGE_EXECUTE_READWRITE,
            &mut old,
        )
    }
    .is_err()
    {
        return false;
    }
    // SAFETY: the range is mapped (VirtualProtect succeeded) and now writable.
    unsafe { std::ptr::copy_nonoverlapping(bytes.as_ptr(), addr as *mut u8, bytes.len()) };
    let mut tmp = PAGE_PROTECTION_FLAGS(0);
    // SAFETY: restores the protection read above on the same range.
    let _ = unsafe { VirtualProtect(addr as *const c_void, bytes.len(), old, &mut tmp) };
    true
}

pub fn read_u32(addr: usize) -> Option<u32> {
    read(addr, 4).map(|b| u32::from_le_bytes([b[0], b[1], b[2], b[3]]))
}

pub fn read_f32(addr: usize) -> Option<f32> {
    read_u32(addr).map(f32::from_bits)
}

pub fn write_f32(addr: usize, v: f32) -> bool {
    write(addr, &v.to_bits().to_le_bytes())
}

pub fn frame() -> u32 {
    read_u32(a().frame_counter).unwrap_or(0)
}

/// An MSVC 2010 `std::string` at `p` (16-byte buffer or pointer, size +0x10,
/// capacity +0x14): inline when the capacity is below 16.
pub fn msvc_string(p: usize) -> Option<String> {
    let size = read_u32(p + 0x10)? as usize;
    let cap = read_u32(p + 0x14)? as usize;
    if size > 4096 || cap < size {
        return None;
    }
    let data = if cap >= 16 { read_u32(p)? as usize } else { p };
    read(data, size).map(|b| String::from_utf8_lossy(&b).into_owned())
}

/// An Agent's name (MSVC string at agent + 0x28; formats/telltale/engine-api/
/// agents.md "Agent and Node layout").
pub fn agent_name(agent: usize) -> Option<String> {
    msvc_string(agent + 0x28)
}

pub type LuaState = *mut c_void;
pub const LUA_REGISTRYINDEX: c_int = -1001000;
pub const LUA_TSTRING: c_int = 4;
pub const LUA_TTABLE: c_int = 5;
pub const LUA_TFUNCTION: c_int = 6;

macro_rules! exe_fn {
    ($(#[$m:meta])* $name:ident : fn($($a:ident: $t:ty),*) $(-> $r:ty)?) => {
        $(#[$m])*
        /// # Safety
        /// Calls into GameApp.exe; only on the main thread with a live state.
        pub unsafe fn $name($($a: $t),*) $(-> $r)? {
            let addr: usize = a().$name;
            // SAFETY: the data file's traced cdecl function with this signature;
            // only called from the hooks, which exist only once `check` found it.
            let f: unsafe extern "C" fn($($t),*) $(-> $r)? = unsafe { std::mem::transmute::<usize, unsafe extern "C" fn($($t),*) $(-> $r)?>(addr) };
            // SAFETY: the caller upholds the function's contract.
            unsafe { f($($a),*) }
        }
    };
}

exe_fn!(lua_gettop: fn(l: LuaState) -> c_int);
exe_fn!(lua_settop: fn(l: LuaState, idx: c_int));
exe_fn!(lua_type: fn(l: LuaState, idx: c_int) -> c_int);
exe_fn!(lua_tolstring: fn(l: LuaState, idx: c_int, len: *mut usize) -> *const c_char);
exe_fn!(lua_getfield: fn(l: LuaState, idx: c_int, k: *const c_char));
exe_fn!(lua_setfield: fn(l: LuaState, idx: c_int, k: *const c_char));
exe_fn!(lua_pushlstring: fn(l: LuaState, s: *const c_char, len: usize) -> *const c_char);
exe_fn!(lua_pcallk: fn(l: LuaState, nargs: c_int, nresults: c_int, errfunc: c_int, ctx: c_int, k: *const c_void) -> c_int);
exe_fn!(lual_loadbufferx: fn(l: LuaState, buf: *const c_char, size: usize, name: *const c_char, mode: *const c_char) -> c_int);

exe_fn!(
    /// The input enqueue (cdecl: code, type, x, y, agent*, controller, targets)
    /// as the WndProc calls it; the last argument is a by-value one-dword
    /// target list the callee destroys (0 = none; engine-api/input.md).
    input_enqueue: fn(code: u32, kind: u32, x: f32, y: f32, agent: usize, controller: i32, targets: usize)
);
