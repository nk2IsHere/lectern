//! Traced addresses in S1 GOG GameApp.exe (101 2015-RC 2016.05.17) loaded at
//! its preferred base 0x400000 (the VM copy has ASLR cleared, vm/noaslr.ps1),
//! and thin wrappers to call into it. Sources: docs/formats/engine-api.md,
//! research/2026-10-12/sp4d/REPORT-engine.md and names.tsv, REPORT-input.md.

use std::ffi::{c_char, c_int, c_void};

use windows::Win32::System::Diagnostics::Debug::{ReadProcessMemory, WriteProcessMemory};
use windows::Win32::System::LibraryLoader::GetModuleHandleW;
use windows::Win32::System::Memory::{
    VirtualProtect, PAGE_EXECUTE_READWRITE, PAGE_PROTECTION_FLAGS,
};
use windows::Win32::System::Threading::GetCurrentProcess;

/// `lua_State*` of the main state (0x5119d0 returns it); replaced on every
/// ResetGame / LoadScript (ScriptManager_Init 0x51bfd0).
pub const MAIN_STATE: usize = 0xdf5598;
/// The coroutine being resumed by the engine, 0 outside script threads.
pub const CUR_COROUTINE: usize = 0xdd3d34;
/// Frame counter, incremented by the frame tick 0x5ab110.
pub const FRAME_COUNTER: usize = 0xdd3ce8;
/// This frame's dt (float), written only by the tick.
pub const FRAME_DT: usize = 0xdd3cec;
/// Total game time (float; CreateEventLogEvent's "Time").
pub const TOTAL_TIME: usize = 0xdd3cf8;
/// Fixed dt (float): when > 0 the tick uses it instead of the wall time
/// [EXE 0x5ab335], also over the "window inactive → 0" test.
pub const FIXED_DT: usize = 0xdd3d00;
/// Input gate (byte): set by window activation; enqueue drops events while 0.
pub const INPUT_GATE: usize = 0xdd3d3f;

/// The frame (cdecl, no arguments, returns a bool in al), called by the main
/// loop 0x443bf0 at 0x443c4c and by 0x4439a0.
pub const FRAME_FN: usize = 0x655f90;
/// The message pump (PeekMessage loop), called once per main-loop turn after
/// the frame [EXE 0x443e04].
pub const PUMP_FN: usize = 0x4438c0;

/// Expected first bytes at the hook sites, checked before patching.
const FRAME_FN_BYTES: [u8; 10] = [0x55, 0x8b, 0xec, 0x6a, 0xff, 0x68, 0x03, 0x45, 0xbb, 0x00];
const PUMP_FN_BYTES: [u8; 6] = [0x55, 0x8b, 0xec, 0x83, 0xec, 0x1c];

/// Checks that this is the traced exe at its preferred base, so the hooks
/// land where the disassembly says.
pub fn check() -> Result<(), String> {
    // SAFETY: GetModuleHandleW(None) returns the exe's own module handle.
    let base = unsafe { GetModuleHandleW(None) }
        .map_err(|e| e.to_string())?
        .0 as usize;
    if base != 0x400000 {
        return Err(format!(
            "GameApp.exe loaded at {base:#x}, not 0x400000 (ASLR not cleared?)"
        ));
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
    read_u32(FRAME_COUNTER).unwrap_or(0)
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

/// An Agent's name (MSVC string at agent + 0x28) [EXE; engine-api "Agent and Node layout"].
pub fn agent_name(agent: usize) -> Option<String> {
    msvc_string(agent + 0x28)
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
        /// Calls into GameApp.exe; only on the main thread with a live state.
        pub unsafe fn $name($($a: $t),*) $(-> $r)? {
            // SAFETY: the address is the traced cdecl function with this signature.
            let a: usize = $addr;
            // SAFETY: as above.
            let f: unsafe extern "C" fn($($t),*) $(-> $r)? = unsafe { std::mem::transmute::<usize, unsafe extern "C" fn($($t),*) $(-> $r)?>(a) };
            // SAFETY: the caller upholds the function's contract.
            unsafe { f($($a),*) }
        }
    };
}

exe_fn!(lua_gettop @ 0xa0b860: fn(l: LuaState) -> c_int);
exe_fn!(lua_settop @ 0xa0b880: fn(l: LuaState, idx: c_int));
exe_fn!(lua_type @ 0xa0bbd0: fn(l: LuaState, idx: c_int) -> c_int);
exe_fn!(lua_tolstring @ 0xa0c310: fn(l: LuaState, idx: c_int, len: *mut usize) -> *const c_char);
exe_fn!(lua_getfield @ 0xa0ca20: fn(l: LuaState, idx: c_int, k: *const c_char));
exe_fn!(lua_setfield @ 0xa0ceb0: fn(l: LuaState, idx: c_int, k: *const c_char));
exe_fn!(lua_pushlstring @ 0xa0c740: fn(l: LuaState, s: *const c_char, len: usize) -> *const c_char);
exe_fn!(lua_pcallk @ 0xa0d3b0: fn(l: LuaState, nargs: c_int, nresults: c_int, errfunc: c_int, ctx: c_int, k: *const c_void) -> c_int);
exe_fn!(lual_loadbufferx @ 0xa0ebb0: fn(l: LuaState, buf: *const c_char, size: usize, name: *const c_char, mode: *const c_char) -> c_int);

exe_fn!(
    /// Input enqueue 0x56f820 (cdecl: code, type, x, y, agent*, controller, targets)
    /// as the WndProc 0x9f1b50 calls it; the last argument is a
    /// by-value one-dword target list the callee destroys (0 = none).
    input_enqueue @ 0x56f820: fn(code: u32, kind: u32, x: f32, y: f32, agent: usize, controller: i32, targets: usize)
);
