//! Fixes needed only when the game runs under Wine (the Wine oracle,
//! tools/oracle/wine/README.md); nothing here runs on Windows.
//!
//! Wine 11's WoW64 breaks a debugger's break-in: DebugActiveProcess /
//! DebugBreakProcess start a thread at the 64-bit ntdll's DbgUiRemoteBreakin
//! (0x6fff_ffc1_0d6c), the 32-bit side gets the address cut to 0xffc1_0d6c,
//! and once the debugger lets the thread run (on continue or detach) it
//! faults executing there; nothing handles it and the game dies. So every
//! winedbg attach killed the game at detach (2026-10-29, WINEDEBUG=+seh:
//! `EXCEPTION_ACCESS_VIOLATION addr=FFC10D6C`, execute fault at the start
//! of the break-in thread). A vectored handler ends that thread instead.

use windows::core::{s, w};
use windows::Win32::Foundation::EXCEPTION_ACCESS_VIOLATION;
use windows::Win32::System::Diagnostics::Debug::{
    AddVectoredExceptionHandler, EXCEPTION_CONTINUE_EXECUTION, EXCEPTION_CONTINUE_SEARCH,
    EXCEPTION_POINTERS,
};
use windows::Win32::System::LibraryLoader::{GetModuleHandleW, GetProcAddress};

use crate::log;

static mut EXIT_THREAD: usize = 0;

/// Whether this process runs under Wine (ntdll exports wine_get_version).
pub fn is_wine() -> bool {
    // SAFETY: looks up a module and an export by name; no calls through it.
    unsafe {
        GetModuleHandleW(w!("ntdll.dll"))
            .map(|m| GetProcAddress(m, s!("wine_get_version")).is_some())
            .unwrap_or(false)
    }
}

pub fn install() {
    if !is_wine() {
        return;
    }
    // SAFETY: kernel32's ExitThread export, stored once before the handler
    // that reads it is registered.
    unsafe {
        let Ok(k) = GetModuleHandleW(w!("kernel32.dll")) else {
            return;
        };
        let Some(f) = GetProcAddress(k, s!("ExitThread")) else {
            return;
        };
        EXIT_THREAD = f as usize;
        AddVectoredExceptionHandler(1, Some(breakin_fault));
    }
    log::line("wine: vectored handler for the WoW64 debugger break-in thread installed");
}

/// An execute fault at the thread's own start in the 0xf000_0000+ range (the
/// cut-off 64-bit DbgUiRemoteBreakin) ends that thread with ExitThread(0).
unsafe extern "system" fn breakin_fault(ep: *mut EXCEPTION_POINTERS) -> i32 {
    // SAFETY: the system passes valid exception and context records.
    let (rec, ctx) = unsafe { (&*(*ep).ExceptionRecord, &mut *(*ep).ContextRecord) };
    let addr = rec.ExceptionAddress as usize;
    if rec.ExceptionCode != EXCEPTION_ACCESS_VIOLATION
        || rec.NumberParameters < 2
        || rec.ExceptionInformation[0] != 8
        || rec.ExceptionInformation[1] != addr
        || addr < 0xf000_0000
        || ctx.Eip as usize != addr
    {
        return EXCEPTION_CONTINUE_SEARCH;
    }
    // SAFETY: written once in install() before this handler was registered.
    let exit = unsafe { EXIT_THREAD };
    // Call ExitThread(0) as if from address 0: push the argument and a
    // return address on the faulting thread's own stack.
    let sp = ctx.Esp as usize - 8;
    // SAFETY: the faulting thread's stack, just below its stack pointer.
    unsafe {
        *(sp as *mut u32) = 0;
        *((sp + 4) as *mut u32) = 0;
    }
    ctx.Esp = sp as u32;
    ctx.Eip = exit as u32;
    log::line(&format!(
        "wine: ended a debugger break-in thread that faulted at {addr:#x}"
    ));
    EXCEPTION_CONTINUE_EXECUTION
}
