//! Traced addresses in S2 GOG Minecraft2.exe (x64, FileVersion 2017.6.29.321,
//! sha256 cbd6cc97…12c4ba) loaded at its preferred base 0x140000000, where
//! Wine maps it, and thin wrappers to call into it. Sources:
//! docs/formats/engine-api.md "S2 exe (Minecraft2.exe x64)" and
//! docs/superpowers/specs/2026-11-02-s2-harness-design.md.

use std::ffi::{c_char, c_int, c_void};

use windows::Win32::System::Diagnostics::Debug::{ReadProcessMemory, WriteProcessMemory};
use windows::Win32::System::LibraryLoader::GetModuleHandleW;
use windows::Win32::System::Memory::{
    VirtualProtect, PAGE_EXECUTE_READWRITE, PAGE_PROTECTION_FLAGS,
};
use windows::Win32::System::Threading::GetCurrentProcess;

pub const BASE: usize = 0x1_4000_0000;

/// `lua_State*` of the main state, written by ScriptManager init after
/// `lua_newstate` [EXE 0x140158f5f]; replaced on every reset.
pub const MAIN_STATE: usize = 0x1_410d_c7e8;
/// Frame counter (int), incremented by the frame tick 0x14011c500 [EXE
/// 0x14011c513]; GetFrameNumber returns it [EXE 0x1404c2338].
pub const FRAME_COUNTER: usize = 0x1_410b_4604;
/// This frame's dt (float), written only by the tick [EXE 0x14011c6fb];
/// GetFrameTime returns it.
pub const FRAME_DT: usize = 0x1_410b_4610;
/// Total game time (float); GetTotalTime returns it [EXE 0x1404c23f8].
pub const TOTAL_TIME: usize = 0x1_410b_462c;
/// Fixed dt (float): when > 0 the tick uses it instead of the wall time,
/// after the "app inactive → 0" test [EXE 0x14011c6e9].
pub const FIXED_DT: usize = 0x1_410b_4634;
/// Input gate (byte): set by window activation (0x140292800); the enqueue
/// drops keyboard events while 0 [EXE 0x14029288c].
pub const INPUT_GATE: usize = 0x1_410b_4599;

/// The frame (no arguments, returns a bool in al; false quits the main
/// loop), called by the main loop at 0x140253190.
pub const FRAME_FN: usize = 0x1_4012_71f0;
/// The message pump (PeekMessageW loop), called once per main-loop turn
/// after the frame [EXE 0x140253344].
pub const PUMP_FN: usize = 0x1_4025_3400;

/// Expected first bytes at the hook sites, checked before patching.
const FRAME_FN_BYTES: [u8; 13] = [
    0x48, 0x8b, 0xc4, 0x53, 0x56, 0x57, 0x48, 0x81, 0xec, 0xa0, 0x00, 0x00, 0x00,
];
const PUMP_FN_BYTES: [u8; 6] = [0x40, 0x57, 0x48, 0x83, 0xec, 0x70];

/// Checks that this is the traced exe at its preferred base, so the hooks
/// land where the disassembly says.
pub fn check() -> Result<(), String> {
    // SAFETY: GetModuleHandleW(None) returns the exe's own module handle.
    let base = unsafe { GetModuleHandleW(None) }
        .map_err(|e| e.to_string())?
        .0 as usize;
    if base != BASE {
        return Err(format!("Minecraft2.exe loaded at {base:#x}, not {BASE:#x}"));
    }
    let f = read(FRAME_FN, FRAME_FN_BYTES.len()).ok_or("frame fn unreadable")?;
    if f != FRAME_FN_BYTES {
        return Err(format!("unexpected bytes at frame fn: {f:02x?}"));
    }
    let p = read(PUMP_FN, PUMP_FN_BYTES.len()).ok_or("pump fn unreadable")?;
    if p != PUMP_FN_BYTES {
        return Err(format!("unexpected bytes at pump fn: {p:02x?}"));
    }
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
    read_u32(FRAME_COUNTER).unwrap_or(0)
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
    ($(#[$m:meta])* $name:ident @ $addr:literal : fn($($a:ident: $t:ty),*) $(-> $r:ty)?) => {
        $(#[$m])*
        /// # Safety
        /// Calls into Minecraft2.exe; only on the main thread with a live state.
        pub unsafe fn $name($($a: $t),*) $(-> $r)? {
            let a: usize = $addr;
            // SAFETY: the address is the traced function with this signature
            // (x64 Microsoft calling convention).
            let f: unsafe extern "C" fn($($t),*) $(-> $r)? = unsafe { std::mem::transmute::<usize, unsafe extern "C" fn($($t),*) $(-> $r)?>(a) };
            // SAFETY: the caller upholds the function's contract.
            unsafe { f($($a),*) }
        }
    };
}

// The statically linked Lua 5.2.3 (float32 lua_Number) [EXE; lapi order, from
// the base library's luaL_Reg table at 0x140d3c950 and luaL_requiref].
exe_fn!(lua_gettop @ 0x1_4095_b860: fn(l: LuaState) -> c_int);
exe_fn!(lua_settop @ 0x1_4095_b880: fn(l: LuaState, idx: c_int));
exe_fn!(lua_insert @ 0x1_4095_ba20: fn(l: LuaState, idx: c_int));
exe_fn!(lua_type @ 0x1_4095_bf00: fn(l: LuaState, idx: c_int) -> c_int);
exe_fn!(lua_tolstring @ 0x1_4095_c2e0: fn(l: LuaState, idx: c_int, len: *mut usize) -> *const c_char);
exe_fn!(lua_getfield @ 0x1_4095_cf70: fn(l: LuaState, idx: c_int, k: *const c_char));
exe_fn!(lua_setfield @ 0x1_4095_d610: fn(l: LuaState, idx: c_int, k: *const c_char));
exe_fn!(lua_pushlstring @ 0x1_4095_cb50: fn(l: LuaState, s: *const c_char, len: usize) -> *const c_char);
exe_fn!(lua_pcallk @ 0x1_4095_dc80: fn(l: LuaState, nargs: c_int, nresults: c_int, errfunc: c_int, ctx: c_int, k: *const c_void) -> c_int);
exe_fn!(lual_loadbufferx @ 0x1_4095_fc00: fn(l: LuaState, buf: *const c_char, size: usize, name: *const c_char, mode: *const c_char) -> c_int);

exe_fn!(
    /// Input enqueue 0x140292810 (code, type, x, y, agent*, controller,
    /// targets*) as the window's key handlers call it [EXE 0x14093f5e0]; the
    /// last argument points at a one-qword target list the callee clears.
    input_enqueue @ 0x1_4029_2810: fn(code: u32, kind: u32, x: f32, y: f32, agent: usize, controller: i32, targets: *mut u64)
);
exe_fn!(
    /// The key handlers' VK → input code map [EXE 0x1404783a0].
    vk_to_code @ 0x1_4047_83a0: fn(vk: u32) -> u32
);
