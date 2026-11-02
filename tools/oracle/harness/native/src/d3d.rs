//! The Direct3D 9 side of the proxy: the real system d3d9.dll behind our
//! exports, and vtable hooks on `IDirect3D9::CreateDevice` (slot 16) and
//! `IDirect3DDevice9::Present` (slot 17) / `PresentEx` (121) and `BeginScene`
//! (41), where the back buffer is read (on the game's render thread).

use std::ffi::c_void;
use std::sync::atomic::{AtomicU32, AtomicUsize, Ordering};
use std::sync::OnceLock;

use windows::core::{s, PCWSTR};
use windows::Win32::Foundation::{HMODULE, RECT};
use windows::Win32::System::LibraryLoader::{GetProcAddress, LoadLibraryW};
use windows::Win32::System::SystemInformation::GetSystemDirectoryW;

use crate::{capture, exe, log};

type Create9 = unsafe extern "system" fn(u32) -> *mut c_void;
type Create9Ex = unsafe extern "system" fn(u32, *mut *mut c_void) -> i32;

pub struct Perf {
    pub begin_event: Option<unsafe extern "system" fn(u32, *const u16) -> i32>,
    pub end_event: Option<unsafe extern "system" fn() -> i32>,
    pub get_status: Option<unsafe extern "system" fn() -> u32>,
    pub query_repeat_frame: Option<unsafe extern "system" fn() -> i32>,
    pub set_marker: Option<unsafe extern "system" fn(u32, *const u16)>,
    pub set_options: Option<unsafe extern "system" fn(u32)>,
    pub set_region: Option<unsafe extern "system" fn(u32, *const u16)>,
}

struct Real {
    create9: Option<Create9>,
    create9ex: Option<Create9Ex>,
    perf: Perf,
}

static REAL: OnceLock<Real> = OnceLock::new();

fn real() -> &'static Real {
    REAL.get_or_init(|| {
        // MCSM_HARNESS_REAL_D3D9 names the d3d9 to forward to (under Wine:
        // DXVK's, or apitrace's wrapper in front of it); otherwise the system
        // directory's: System32, which WOW64 maps to SysWOW64 for us.
        let mut path: Vec<u16> = match std::env::var("MCSM_HARNESS_REAL_D3D9") {
            Ok(p) if !p.is_empty() => p.encode_utf16().collect(),
            _ => {
                let mut buf = [0u16; 260];
                // SAFETY: the buffer is ours and its length is passed.
                let n = unsafe { GetSystemDirectoryW(Some(&mut buf)) } as usize;
                let mut path: Vec<u16> = buf[..n.min(buf.len())].to_vec();
                path.extend("\\d3d9.dll".encode_utf16());
                path
            }
        };
        path.push(0);
        // SAFETY: a NUL-terminated wide path.
        let module =
            unsafe { LoadLibraryW(PCWSTR(path.as_ptr())) }.unwrap_or(HMODULE(std::ptr::null_mut()));
        log::line(&format!(
            "real d3d9 {:?} at {:p}",
            String::from_utf16_lossy(&path[..path.len() - 1]),
            module.0
        ));
        macro_rules! sym {
            ($name:expr) => {
                // SAFETY: GetProcAddress on the loaded module; the result is
                // the export with the documented signature of that name.
                unsafe { GetProcAddress(module, $name).map(|f| std::mem::transmute::<_, _>(f)) }
            };
        }
        Real {
            create9: sym!(s!("Direct3DCreate9")),
            create9ex: sym!(s!("Direct3DCreate9Ex")),
            perf: Perf {
                begin_event: sym!(s!("D3DPERF_BeginEvent")),
                end_event: sym!(s!("D3DPERF_EndEvent")),
                get_status: sym!(s!("D3DPERF_GetStatus")),
                query_repeat_frame: sym!(s!("D3DPERF_QueryRepeatFrame")),
                set_marker: sym!(s!("D3DPERF_SetMarker")),
                set_options: sym!(s!("D3DPERF_SetOptions")),
                set_region: sym!(s!("D3DPERF_SetRegion")),
            },
        }
    })
}

/// The real DLL's `D3DPERF_*` set, or None under Wine before the game's
/// `Direct3DCreate9(Ex)` loaded it: Wine answers a later
/// `LoadLibrary("d3d9.dll")` by name with another module of that base name
/// once one is loaded (DXVK, apitrace's real DLL), so the game would skip the
/// harness. Until then the calls answer as d3d9 does with no profiler
/// attached (d3dx9 asks `D3DPERF_GetStatus` at load).
pub fn perf() -> Option<&'static Perf> {
    if REAL.get().is_none() && crate::wine::is_wine() {
        return None;
    }
    Some(&real().perf)
}

/// # Safety
/// As `Direct3DCreate9`.
pub unsafe fn create9(sdk: u32) -> *mut c_void {
    let Some(f) = real().create9 else {
        return std::ptr::null_mut();
    };
    // SAFETY: the system export with the caller's argument.
    let d3d = unsafe { f(sdk) };
    if !d3d.is_null() {
        // SAFETY: a live IDirect3D9 just returned by the system.
        unsafe { hook_d3d(d3d) };
    }
    d3d
}

/// # Safety
/// As `Direct3DCreate9Ex`.
pub unsafe fn create9ex(sdk: u32, out: *mut *mut c_void) -> i32 {
    // 0x8876086c is D3DERR_NOTAVAILABLE.
    let Some(f) = real().create9ex else {
        return 0x8876086cu32 as i32;
    };
    // SAFETY: the system export with the caller's arguments.
    let r = unsafe { f(sdk, out) };
    let d3d = if r >= 0 && !out.is_null() {
        // SAFETY: on success `out` holds a live IDirect3D9Ex.
        unsafe { *out }
    } else {
        std::ptr::null_mut()
    };
    log::line(&format!("Direct3DCreate9Ex -> {r:#x} {d3d:p}"));
    if !d3d.is_null() {
        // SAFETY: a live IDirect3D9Ex (an IDirect3D9 with CreateDeviceEx at slot 20).
        unsafe {
            hook_d3d(d3d);
            let old = patch_slot(d3d, 20, create_device_ex as usize);
            if old != 0 {
                ORIG_CREATE_DEVICE_EX.store(old, Ordering::SeqCst);
                log::line("hooked IDirect3D9Ex::CreateDeviceEx");
            }
        }
    }
    r
}

static ORIG_CREATE_DEVICE: AtomicUsize = AtomicUsize::new(0);
static ORIG_PRESENT: AtomicUsize = AtomicUsize::new(0);
static ORIG_CREATE_DEVICE_EX: AtomicUsize = AtomicUsize::new(0);
static ORIG_PRESENT_EX: AtomicUsize = AtomicUsize::new(0);
static ORIG_BEGIN_SCENE: AtomicUsize = AtomicUsize::new(0);
static PRESENTS: AtomicU32 = AtomicU32::new(0);

/// Replaces vtable entry `slot` of the COM object `obj` with `new`; returns
/// the old entry (0 if it already was `new`).
///
/// # Safety
/// `obj` must be a live COM object with at least `slot + 1` vtable entries.
unsafe fn patch_slot(obj: *mut c_void, slot: usize, new: usize) -> usize {
    // SAFETY: a COM object starts with its vtable pointer.
    let vtbl = unsafe { *(obj as *const *mut usize) };
    // SAFETY: the vtable has this slot (caller).
    let entry = unsafe { vtbl.add(slot) };
    // SAFETY: reading the live entry.
    let old = unsafe { *entry };
    if old == new {
        return 0;
    }
    if !exe::write(entry as usize, &new.to_le_bytes()) {
        log::line(&format!("vtable patch failed at {entry:p}"));
        return 0;
    }
    old
}

/// # Safety
/// `d3d` is a live IDirect3D9.
unsafe fn hook_d3d(d3d: *mut c_void) {
    // SAFETY: IDirect3D9 has CreateDevice at slot 16.
    let old = unsafe { patch_slot(d3d, 16, create_device as usize) };
    if old != 0 {
        ORIG_CREATE_DEVICE.store(old, Ordering::SeqCst);
        log::line("hooked IDirect3D9::CreateDevice");
    }
}

type CreateDeviceFn = unsafe extern "system" fn(
    *mut c_void,
    u32,
    i32,
    isize,
    u32,
    *mut c_void,
    *mut *mut c_void,
) -> i32;
type CreateDeviceExFn = unsafe extern "system" fn(
    *mut c_void,
    u32,
    i32,
    isize,
    u32,
    *mut c_void,
    *mut c_void,
    *mut *mut c_void,
) -> i32;
type PresentExFn = unsafe extern "system" fn(
    *mut c_void,
    *const RECT,
    *const RECT,
    isize,
    *const c_void,
    u32,
) -> i32;
type PresentFn =
    unsafe extern "system" fn(*mut c_void, *const RECT, *const RECT, isize, *const c_void) -> i32;

unsafe extern "system" fn create_device(
    this: *mut c_void,
    adapter: u32,
    devtype: i32,
    hwnd: isize,
    flags: u32,
    pp: *mut c_void,
    out: *mut *mut c_void,
) -> i32 {
    // SAFETY: the stored original entry has this signature.
    let orig: CreateDeviceFn =
        unsafe { std::mem::transmute(ORIG_CREATE_DEVICE.load(Ordering::SeqCst)) };
    // SAFETY: the caller's arguments, unchanged.
    let r = unsafe { orig(this, adapter, devtype, hwnd, flags, pp, out) };
    let dev = if r >= 0 && !out.is_null() {
        // SAFETY: on success `out` holds the new device.
        unsafe { *out }
    } else {
        std::ptr::null_mut()
    };
    log::line(&format!(
        "CreateDevice adapter {adapter} type {devtype} flags {flags:#x} -> {r:#x} device {dev:p}"
    ));
    if !dev.is_null() {
        // SAFETY: a live device just created.
        unsafe { hook_device(dev, false) };
    }
    r
}

#[allow(clippy::too_many_arguments)]
unsafe extern "system" fn create_device_ex(
    this: *mut c_void,
    adapter: u32,
    devtype: i32,
    hwnd: isize,
    flags: u32,
    pp: *mut c_void,
    mode: *mut c_void,
    out: *mut *mut c_void,
) -> i32 {
    // SAFETY: the stored original entry has this signature.
    let orig: CreateDeviceExFn =
        unsafe { std::mem::transmute(ORIG_CREATE_DEVICE_EX.load(Ordering::SeqCst)) };
    // SAFETY: the caller's arguments, unchanged.
    let r = unsafe { orig(this, adapter, devtype, hwnd, flags, pp, mode, out) };
    let dev = if r >= 0 && !out.is_null() {
        // SAFETY: on success `out` holds the new device.
        unsafe { *out }
    } else {
        std::ptr::null_mut()
    };
    log::line(&format!(
        "CreateDeviceEx adapter {adapter} type {devtype} flags {flags:#x} -> {r:#x} device {dev:p}"
    ));
    if !dev.is_null() {
        // SAFETY: a live IDirect3DDevice9Ex just created.
        unsafe { hook_device(dev, true) };
    }
    r
}

/// Present (slot 17) and, on a D3D9Ex device, PresentEx (slot 121).
///
/// # Safety
/// `dev` is a live device (an IDirect3DDevice9Ex when `ex`).
unsafe fn hook_device(dev: *mut c_void, ex: bool) {
    // SAFETY: IDirect3DDevice9 has BeginScene at slot 41.
    let old = unsafe { patch_slot(dev, 41, begin_scene as usize) };
    if old != 0 {
        ORIG_BEGIN_SCENE.store(old, Ordering::SeqCst);
        log::line("hooked IDirect3DDevice9::BeginScene");
    }
    // SAFETY: IDirect3DDevice9 has Present at slot 17.
    let old = unsafe { patch_slot(dev, 17, present as usize) };
    if old != 0 {
        ORIG_PRESENT.store(old, Ordering::SeqCst);
        log::line("hooked IDirect3DDevice9::Present");
    }
    if ex {
        // SAFETY: IDirect3DDevice9Ex has PresentEx at slot 121.
        let old = unsafe { patch_slot(dev, 121, present_ex as usize) };
        if old != 0 {
            ORIG_PRESENT_EX.store(old, Ordering::SeqCst);
            log::line("hooked IDirect3DDevice9Ex::PresentEx");
        }
    }
}

unsafe extern "system" fn begin_scene(dev: *mut c_void) -> i32 {
    capture::on_begin_scene();
    // SAFETY: the stored original entry has this signature.
    let orig: unsafe extern "system" fn(*mut c_void) -> i32 =
        unsafe { std::mem::transmute(ORIG_BEGIN_SCENE.load(Ordering::SeqCst)) };
    // SAFETY: the caller's argument, unchanged.
    unsafe { orig(dev) }
}

unsafe extern "system" fn present_ex(
    dev: *mut c_void,
    src: *const RECT,
    dst: *const RECT,
    hwnd: isize,
    dirty: *const c_void,
    flags: u32,
) -> i32 {
    if PRESENTS.fetch_add(1, Ordering::Relaxed) == 0 {
        log::line(&format!("first PresentEx at frame {}", exe::frame()));
    }
    crate::trace::mark("present_ex");
    capture::on_present(dev);
    // SAFETY: the stored original entry has this signature.
    let orig: PresentExFn = unsafe { std::mem::transmute(ORIG_PRESENT_EX.load(Ordering::SeqCst)) };
    // SAFETY: the caller's arguments, unchanged.
    unsafe { orig(dev, src, dst, hwnd, dirty, flags) }
}

unsafe extern "system" fn present(
    dev: *mut c_void,
    src: *const RECT,
    dst: *const RECT,
    hwnd: isize,
    dirty: *const c_void,
) -> i32 {
    if PRESENTS.fetch_add(1, Ordering::Relaxed) == 0 {
        log::line(&format!("first Present at frame {}", exe::frame()));
    }
    crate::trace::mark("present");
    capture::on_present(dev);
    // SAFETY: the stored original entry has this signature.
    let orig: PresentFn = unsafe { std::mem::transmute(ORIG_PRESENT.load(Ordering::SeqCst)) };
    // SAFETY: the caller's arguments, unchanged.
    unsafe { orig(dev, src, dst, hwnd, dirty) }
}

pub fn presents() -> u32 {
    PRESENTS.load(Ordering::Relaxed)
}
