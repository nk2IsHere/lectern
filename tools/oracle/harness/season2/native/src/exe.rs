//! S2 Minecraft2.exe: the addresses the harness uses, read from the exe
//! data file that matches the loaded module (`exe_data`), and thin wrappers
//! to read, write and call into it. The facts behind them are in
//! docs/formats/engine-api.md "S2 exe (Minecraft2.exe x64)".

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
    pub frame_counter: usize,
    pub frame_dt: usize,
    pub total_time: usize,
    pub fixed_dt: usize,
    pub real_dt: usize,
    pub real_dt_site: usize,
    pub iat_qpc: usize,
    pub input_gate: usize,
    pub frame_fn: usize,
    pub pump_fn: usize,
    pub lua_gettop: usize,
    pub lua_settop: usize,
    pub lua_insert: usize,
    pub lua_type: usize,
    pub lua_tolstring: usize,
    pub lua_getfield: usize,
    pub lua_setfield: usize,
    pub lua_pushlstring: usize,
    pub lua_pcallk: usize,
    pub lual_loadbufferx: usize,
    pub input_enqueue: usize,
    pub vk_to_code: usize,
    pub chore_play: usize,
    pub controller_stop: usize,
    pub controller_kill: usize,
    pub iat_get_event_by_id: usize,
    pub iat_create_instance: usize,
    pub iat_start: usize,
    pub iat_stop: usize,
    pub iat_set_volume: usize,
    pub iat_set_3d_attributes: usize,
    pub iat_set_listener_attributes: usize,
    pub iat_get_parameter: usize,
    pub iat_get_parameter_by_index: usize,
    pub iat_param_get_description: usize,
    pub iat_param_set_value: usize,
    pub iat_set_timeline_position: usize,
    pub renderer: usize,
    pub lua_rng: usize,
    pub engine_rng: usize,
    pub rng_seed_fn: usize,
    pub rng_step_fn: usize,
    pub random_seed_return: usize,
    pub qpc_seed_emitter_return: usize,
    pub qpc_seed_emitter2_return: usize,
    pub qpc_seed_audio_return: usize,
    pub lua_seed_store: usize,
}

impl Addrs {
    const NONE: Addrs = Addrs {
        main_state: 0,
        frame_counter: 0,
        frame_dt: 0,
        total_time: 0,
        fixed_dt: 0,
        real_dt: 0,
        real_dt_site: 0,
        iat_qpc: 0,
        input_gate: 0,
        frame_fn: 0,
        pump_fn: 0,
        lua_gettop: 0,
        lua_settop: 0,
        lua_insert: 0,
        lua_type: 0,
        lua_tolstring: 0,
        lua_getfield: 0,
        lua_setfield: 0,
        lua_pushlstring: 0,
        lua_pcallk: 0,
        lual_loadbufferx: 0,
        input_enqueue: 0,
        vk_to_code: 0,
        chore_play: 0,
        controller_stop: 0,
        controller_kill: 0,
        iat_get_event_by_id: 0,
        iat_create_instance: 0,
        iat_start: 0,
        iat_stop: 0,
        iat_set_volume: 0,
        iat_set_3d_attributes: 0,
        iat_set_listener_attributes: 0,
        iat_get_parameter: 0,
        iat_get_parameter_by_index: 0,
        iat_param_get_description: 0,
        iat_param_set_value: 0,
        iat_set_timeline_position: 0,
        renderer: 0,
        lua_rng: 0,
        engine_rng: 0,
        rng_seed_fn: 0,
        rng_step_fn: 0,
        random_seed_return: 0,
        qpc_seed_emitter_return: 0,
        qpc_seed_emitter2_return: 0,
        qpc_seed_audio_return: 0,
        lua_seed_store: 0,
    };

    fn from(d: &ExeData) -> Result<Addrs, String> {
        Ok(Addrs {
            main_state: d.addr("main_state")?,
            frame_counter: d.addr("frame_counter")?,
            frame_dt: d.addr("frame_dt")?,
            total_time: d.addr("total_time")?,
            fixed_dt: d.addr("fixed_dt")?,
            real_dt: d.addr("real_dt")?,
            real_dt_site: d.addr("real_dt_site")?,
            iat_qpc: d.addr("iat_qpc")?,
            input_gate: d.addr("input_gate")?,
            frame_fn: d.addr("frame_fn")?,
            pump_fn: d.addr("pump_fn")?,
            lua_gettop: d.addr("lua_gettop")?,
            lua_settop: d.addr("lua_settop")?,
            lua_insert: d.addr("lua_insert")?,
            lua_type: d.addr("lua_type")?,
            lua_tolstring: d.addr("lua_tolstring")?,
            lua_getfield: d.addr("lua_getfield")?,
            lua_setfield: d.addr("lua_setfield")?,
            lua_pushlstring: d.addr("lua_pushlstring")?,
            lua_pcallk: d.addr("lua_pcallk")?,
            lual_loadbufferx: d.addr("lual_loadbufferx")?,
            input_enqueue: d.addr("input_enqueue")?,
            vk_to_code: d.addr("vk_to_code")?,
            chore_play: d.addr("chore_play")?,
            controller_stop: d.addr("controller_stop")?,
            controller_kill: d.addr("controller_kill")?,
            iat_get_event_by_id: d.addr("iat_get_event_by_id")?,
            iat_create_instance: d.addr("iat_create_instance")?,
            iat_start: d.addr("iat_start")?,
            iat_stop: d.addr("iat_stop")?,
            iat_set_volume: d.addr("iat_set_volume")?,
            iat_set_3d_attributes: d.addr("iat_set_3d_attributes")?,
            iat_set_listener_attributes: d.addr("iat_set_listener_attributes")?,
            iat_get_parameter: d.addr("iat_get_parameter")?,
            iat_get_parameter_by_index: d.addr("iat_get_parameter_by_index")?,
            iat_param_get_description: d.addr("iat_param_get_description")?,
            iat_param_set_value: d.addr("iat_param_set_value")?,
            iat_set_timeline_position: d.addr("iat_set_timeline_position")?,
            renderer: d.addr("renderer")?,
            lua_rng: d.addr("lua_rng")?,
            engine_rng: d.addr("engine_rng")?,
            rng_seed_fn: d.addr("rng_seed_fn")?,
            rng_step_fn: d.addr("rng_step_fn")?,
            random_seed_return: d.addr("random_seed_return")?,
            qpc_seed_emitter_return: d.addr("qpc_seed_emitter_return")?,
            qpc_seed_emitter2_return: d.addr("qpc_seed_emitter2_return")?,
            qpc_seed_audio_return: d.addr("qpc_seed_audio_return")?,
            lua_seed_store: d.addr("lua_seed_store")?,
        })
    }
}

static ADDRS: OnceLock<Addrs> = OnceLock::new();
static OFF_REASON: OnceLock<String> = OnceLock::new();

/// This exe's addresses (all zero when no data file matched).
pub fn a() -> &'static Addrs {
    ADDRS.get().unwrap_or(&Addrs::NONE)
}

/// Why the hooks are off (no matching data file, unexpected bytes), for the
/// answer to a main-thread command.
pub fn off_reason() -> &'static str {
    OFF_REASON.get().map_or("see harness.log", String::as_str)
}

pub fn set_off_reason(e: String) {
    let _ = OFF_REASON.set(e);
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
    let data = exe_data::select(EXES, &found, "Minecraft2.exe")?;
    exe_data::check_sites(
        &data,
        &["frame_fn", "pump_fn", "real_dt_site", "lua_seed_store"],
        read,
    )?;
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

/// Writes memory; on a read-only page (Wine's WriteProcessMemory doesn't
/// lift it, e.g. DXVK's vtables) the page is made writable with
/// VirtualProtect for the write and restored after. False on failure.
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

pub fn read_u64(addr: usize) -> Option<u64> {
    read(addr, 8).map(|b| u64::from_le_bytes([b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7]]))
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

/// An MSVC 2015 x64 `std::string` at `p` (16-byte buffer or pointer, size
/// +0x10, capacity +0x18): inline when the capacity is below 16.
pub fn msvc_string(p: usize) -> Option<String> {
    let size = read_u64(p + 0x10)? as usize;
    let cap = read_u64(p + 0x18)? as usize;
    if size > 4096 || cap < size {
        return None;
    }
    let data = if cap >= 16 { read_u64(p)? as usize } else { p };
    read(data, size).map(|b| String::from_utf8_lossy(&b).into_owned())
}

/// A Telltale `String` at `p`: the MSVC string layout one qword in (Telltale's
/// allocator comes first) [ORACLE: s2b, Chore::mName].
pub fn tt_string(p: usize) -> Option<String> {
    msvc_string(p + 8)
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
        /// Calls into Minecraft2.exe; only on the main thread with a live state.
        pub unsafe fn $name($($a: $t),*) $(-> $r)? {
            let addr: usize = a().$name;
            // SAFETY: the data file's traced function with this signature (x64
            // Microsoft calling convention); only called from the hooks, which
            // exist only once `check` found it.
            let f: unsafe extern "C" fn($($t),*) $(-> $r)? = unsafe { std::mem::transmute::<usize, unsafe extern "C" fn($($t),*) $(-> $r)?>(addr) };
            // SAFETY: the caller upholds the function's contract.
            unsafe { f($($a),*) }
        }
    };
}

// The statically linked Lua 5.2.3 (float32 lua_Number; formats/s2/exe.md
// "Lua 5.2.3 C API").
exe_fn!(lua_gettop: fn(l: LuaState) -> c_int);
exe_fn!(lua_settop: fn(l: LuaState, idx: c_int));
exe_fn!(lua_insert: fn(l: LuaState, idx: c_int));
exe_fn!(lua_type: fn(l: LuaState, idx: c_int) -> c_int);
exe_fn!(lua_tolstring: fn(l: LuaState, idx: c_int, len: *mut usize) -> *const c_char);
exe_fn!(lua_getfield: fn(l: LuaState, idx: c_int, k: *const c_char));
exe_fn!(lua_setfield: fn(l: LuaState, idx: c_int, k: *const c_char));
exe_fn!(lua_pushlstring: fn(l: LuaState, s: *const c_char, len: usize) -> *const c_char);
exe_fn!(lua_pcallk: fn(l: LuaState, nargs: c_int, nresults: c_int, errfunc: c_int, ctx: c_int, k: *const c_void) -> c_int);
exe_fn!(lual_loadbufferx: fn(l: LuaState, buf: *const c_char, size: usize, name: *const c_char, mode: *const c_char) -> c_int);

exe_fn!(
    /// The input enqueue (code, type, x, y, agent*, controller, targets*) as
    /// the window's key handlers call it; the last argument points at a
    /// one-qword target list the callee clears.
    input_enqueue: fn(code: u32, kind: u32, x: f32, y: f32, agent: usize, controller: i32, targets: *mut u64)
);
exe_fn!(
    /// The key handlers' VK → input code map.
    vk_to_code: fn(vk: u32) -> u32
);
