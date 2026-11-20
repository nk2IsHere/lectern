//! The Direct3D 11 / DXGI side of the proxy (S2 design R1, R5): DXVK's d3d11
//! behind our `D3D11CreateDevice`, loaded by full path under another file
//! name (the Wine DLL-name trap: a second module whose base name is d3d11.dll
//! would answer the game's import instead of us), and vtable hooks on the
//! DXGI factory's swap-chain creation and the swap chain's `Present` (slot
//! 8) / `Present1` (slot 22), where the back buffer is read.

use std::ffi::c_void;
use std::sync::atomic::{AtomicIsize, AtomicU32, AtomicUsize, Ordering};
use std::sync::OnceLock;

use windows::core::{s, Interface, PCWSTR};
use windows::Win32::Foundation::HMODULE;
use windows::Win32::Graphics::Direct3D11::ID3D11Device;
use windows::Win32::Graphics::Dxgi::{IDXGIDevice, IDXGIFactory, IDXGIFactory2};
use windows::Win32::System::LibraryLoader::{GetProcAddress, LoadLibraryW};

use crate::{capture, exe, log};

type CreateDevice = unsafe extern "system" fn(
    *mut c_void,
    i32,
    isize,
    u32,
    *const i32,
    u32,
    u32,
    *mut *mut c_void,
    *mut i32,
    *mut *mut c_void,
) -> i32;
type CreateDeviceAndSwapChain = unsafe extern "system" fn(
    *mut c_void,
    i32,
    isize,
    u32,
    *const i32,
    u32,
    u32,
    *const c_void,
    *mut *mut c_void,
    *mut *mut c_void,
    *mut i32,
    *mut *mut c_void,
) -> i32;

struct Real {
    create_device: Option<CreateDevice>,
    create_device_and_swap_chain: Option<CreateDeviceAndSwapChain>,
}

static REAL: OnceLock<Real> = OnceLock::new();

fn real() -> &'static Real {
    REAL.get_or_init(|| {
        // MCSM_HARNESS_REAL_D3D11 names the d3d11 to forward to: DXVK's, under
        // another file name (wine-oracle-s2.sh); otherwise the system's.
        let mut path: Vec<u16> = match std::env::var("MCSM_HARNESS_REAL_D3D11") {
            Ok(p) if !p.is_empty() => p.encode_utf16().collect(),
            _ => r"C:\windows\system32\d3d11.dll".encode_utf16().collect(),
        };
        path.push(0);
        // SAFETY: a NUL-terminated wide path.
        let module =
            unsafe { LoadLibraryW(PCWSTR(path.as_ptr())) }.unwrap_or(HMODULE(std::ptr::null_mut()));
        log::line(&format!(
            "real d3d11 {:?} at {:p}",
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
            create_device: sym!(s!("D3D11CreateDevice")),
            create_device_and_swap_chain: sym!(s!("D3D11CreateDeviceAndSwapChain")),
        }
    })
}

/// # Safety
/// As `D3D11CreateDevice`.
#[allow(clippy::too_many_arguments)]
pub unsafe fn create_device(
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
    // 0x887a0004 is DXGI_ERROR_UNSUPPORTED.
    let Some(f) = real().create_device else {
        return 0x887a0004u32 as i32;
    };
    // SAFETY: the real export with the caller's arguments.
    let r = unsafe {
        f(
            adapter, driver, software, flags, levels, nlevels, sdk, out, level, ctx,
        )
    };
    let dev = if r >= 0 && !out.is_null() {
        // SAFETY: on success `out` (when given) holds the new device.
        unsafe { *out }
    } else {
        std::ptr::null_mut()
    };
    log::line(&format!(
        "D3D11CreateDevice driver {driver} flags {flags:#x} -> {r:#x} device {dev:p} (thread {})",
        tid()
    ));
    if !dev.is_null() {
        // SAFETY: a live device just created.
        unsafe { hook_factory(dev) };
    }
    r
}

/// # Safety
/// As `D3D11CreateDeviceAndSwapChain`.
#[allow(clippy::too_many_arguments)]
pub unsafe fn create_device_and_swap_chain(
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
    let Some(f) = real().create_device_and_swap_chain else {
        return 0x887a0004u32 as i32;
    };
    // SAFETY: the real export with the caller's arguments.
    let r = unsafe {
        f(
            adapter, driver, software, flags, levels, nlevels, sdk, desc, swap, out, level, ctx,
        )
    };
    log::line(&format!("D3D11CreateDeviceAndSwapChain -> {r:#x}"));
    if r >= 0 {
        // SAFETY: on success the out pointers (when given) hold live objects.
        unsafe {
            if !out.is_null() && !(*out).is_null() {
                hook_factory(*out);
            }
            if !swap.is_null() && !(*swap).is_null() {
                hook_swap_chain(*swap);
            }
        }
    }
    r
}

fn tid() -> u32 {
    // SAFETY: no preconditions.
    unsafe { windows::Win32::System::Threading::GetCurrentThreadId() }
}

static ORIG_CREATE_SWAP_CHAIN: AtomicUsize = AtomicUsize::new(0);
static ORIG_CREATE_SWAP_CHAIN_HWND: AtomicUsize = AtomicUsize::new(0);

/// The window the game's swap chain presents to: the game window, whose
/// procedure takes the mouse's messages (`pointer`).
pub static GAME_HWND: AtomicIsize = AtomicIsize::new(0);
static ORIG_PRESENT: AtomicUsize = AtomicUsize::new(0);
static ORIG_PRESENT1: AtomicUsize = AtomicUsize::new(0);
static PRESENTS: AtomicU32 = AtomicU32::new(0);

/// Replaces vtable entry `slot` of the COM object `obj` with `new`; returns
/// the old entry (0 if it already was `new` or the write failed).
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

/// The device's DXGI factory: `CreateSwapChain` (IDXGIFactory slot 10) and
/// `CreateSwapChainForHwnd` (IDXGIFactory2 slot 15). DXVK's factory has one
/// vtable for every interface, shared by all its factories.
///
/// # Safety
/// `dev` is a live ID3D11Device.
unsafe fn hook_factory(dev: *mut c_void) {
    // SAFETY: a live device pointer, borrowed for these calls.
    let r = (|| unsafe {
        let dev = ID3D11Device::from_raw_borrowed(&dev).ok_or("no device")?;
        let dxgi: IDXGIDevice = dev.cast().map_err(|e| format!("IDXGIDevice: {e}"))?;
        let adapter = dxgi.GetAdapter().map_err(|e| format!("GetAdapter: {e}"))?;
        let factory: IDXGIFactory = adapter.GetParent().map_err(|e| format!("GetParent: {e}"))?;
        let old = patch_slot(factory.as_raw(), 10, create_swap_chain as usize);
        if old != 0 {
            ORIG_CREATE_SWAP_CHAIN.store(old, Ordering::SeqCst);
            log::line("hooked IDXGIFactory::CreateSwapChain");
        }
        if let Ok(f2) = factory.cast::<IDXGIFactory2>() {
            let old = patch_slot(f2.as_raw(), 15, create_swap_chain_for_hwnd as usize);
            if old != 0 {
                ORIG_CREATE_SWAP_CHAIN_HWND.store(old, Ordering::SeqCst);
                log::line("hooked IDXGIFactory2::CreateSwapChainForHwnd");
            }
        }
        Ok::<(), String>(())
    })();
    if let Err(e) = r {
        log::line(&format!("factory hooks failed: {e}"));
    }
}

type CreateSwapChainFn =
    unsafe extern "system" fn(*mut c_void, *mut c_void, *const c_void, *mut *mut c_void) -> i32;
type CreateSwapChainForHwndFn = unsafe extern "system" fn(
    *mut c_void,
    *mut c_void,
    isize,
    *const c_void,
    *const c_void,
    *mut c_void,
    *mut *mut c_void,
) -> i32;
type PresentFn = unsafe extern "system" fn(*mut c_void, u32, u32) -> i32;
type Present1Fn = unsafe extern "system" fn(*mut c_void, u32, u32, *const c_void) -> i32;

unsafe extern "system" fn create_swap_chain(
    this: *mut c_void,
    dev: *mut c_void,
    desc: *const c_void,
    out: *mut *mut c_void,
) -> i32 {
    // SAFETY: the stored original entry has this signature.
    let orig: CreateSwapChainFn =
        unsafe { std::mem::transmute(ORIG_CREATE_SWAP_CHAIN.load(Ordering::SeqCst)) };
    // SAFETY: the caller's arguments, unchanged.
    let r = unsafe { orig(this, dev, desc, out) };
    let sc = if r >= 0 && !out.is_null() {
        // SAFETY: on success `out` holds the new swap chain.
        unsafe { *out }
    } else {
        std::ptr::null_mut()
    };
    log::line(&format!(
        "CreateSwapChain -> {r:#x} {sc:p} (thread {})",
        tid()
    ));
    if !sc.is_null() {
        // SAFETY: a live swap chain just created.
        unsafe { hook_swap_chain(sc) };
    }
    r
}

unsafe extern "system" fn create_swap_chain_for_hwnd(
    this: *mut c_void,
    dev: *mut c_void,
    hwnd: isize,
    desc: *const c_void,
    fs: *const c_void,
    output: *mut c_void,
    out: *mut *mut c_void,
) -> i32 {
    // SAFETY: the stored original entry has this signature.
    let orig: CreateSwapChainForHwndFn =
        unsafe { std::mem::transmute(ORIG_CREATE_SWAP_CHAIN_HWND.load(Ordering::SeqCst)) };
    // SAFETY: the caller's arguments, unchanged.
    let r = unsafe { orig(this, dev, hwnd, desc, fs, output, out) };
    let sc = if r >= 0 && !out.is_null() {
        // SAFETY: on success `out` holds the new swap chain.
        unsafe { *out }
    } else {
        std::ptr::null_mut()
    };
    if !sc.is_null() {
        GAME_HWND.store(hwnd, Ordering::SeqCst);
    }
    log::line(&format!(
        "CreateSwapChainForHwnd -> {r:#x} {sc:p} (thread {})",
        tid()
    ));
    if !sc.is_null() {
        // SAFETY: a live swap chain just created.
        unsafe { hook_swap_chain(sc) };
    }
    r
}

static ORIG_DRAW_INDEXED: AtomicUsize = AtomicUsize::new(0);
static ORIG_DRAW: AtomicUsize = AtomicUsize::new(0);
static ORIG_MAP: AtomicUsize = AtomicUsize::new(0);
static ORIG_OM_SET_RT: AtomicUsize = AtomicUsize::new(0);
static ORIG_CLEAR_RTV: AtomicUsize = AtomicUsize::new(0);

/// The immediate context's first calls of a render frame (D3D11 has no
/// BeginScene): DrawIndexed (12), Draw (13), Map (14), OMSetRenderTargets
/// (33), ClearRenderTargetView (50). The first of them after a Present marks
/// the moment the render thread began its next frame (capture::on_render_call).
///
/// # Safety
/// `sc` is a live swap chain.
unsafe fn hook_context(sc: *mut c_void) {
    // SAFETY: a live swap chain, borrowed for these calls; the context's
    // vtable (DXVK's, shared by its immediate contexts) gets the entries.
    let r = (|| unsafe {
        let chain = windows::Win32::Graphics::Dxgi::IDXGISwapChain::from_raw_borrowed(&sc)
            .ok_or("no swap chain")?;
        let dev: ID3D11Device = chain.GetDevice().map_err(|e| format!("GetDevice: {e}"))?;
        let ctx = dev
            .GetImmediateContext()
            .map_err(|e| format!("GetImmediateContext: {e}"))?;
        let raw = ctx.as_raw();
        for (slot, new, store) in [
            (12usize, ctx_draw_indexed as usize, &ORIG_DRAW_INDEXED),
            (13, ctx_draw as usize, &ORIG_DRAW),
            (14, ctx_map as usize, &ORIG_MAP),
            (33, ctx_om_set_rt as usize, &ORIG_OM_SET_RT),
            (50, ctx_clear_rtv as usize, &ORIG_CLEAR_RTV),
        ] {
            let old = patch_slot(raw, slot, new);
            if old != 0 {
                store.store(old, Ordering::SeqCst);
            }
        }
        Ok::<(), String>(())
    })();
    match r {
        Ok(()) => log::line("hooked the immediate context's DrawIndexed/Draw/Map/OMSetRenderTargets/ClearRenderTargetView"),
        Err(e) => log::line(&format!("context hooks failed: {e}")),
    }
}

unsafe extern "system" fn ctx_draw_indexed(this: *mut c_void, count: u32, start: u32, base: i32) {
    capture::on_render_call();
    // SAFETY: the stored original entry has this signature.
    let f: unsafe extern "system" fn(*mut c_void, u32, u32, i32) =
        unsafe { std::mem::transmute(ORIG_DRAW_INDEXED.load(Ordering::SeqCst)) };
    // SAFETY: the caller's arguments, unchanged.
    unsafe { f(this, count, start, base) }
}

unsafe extern "system" fn ctx_draw(this: *mut c_void, count: u32, start: u32) {
    capture::on_render_call();
    // SAFETY: the stored original entry has this signature.
    let f: unsafe extern "system" fn(*mut c_void, u32, u32) =
        unsafe { std::mem::transmute(ORIG_DRAW.load(Ordering::SeqCst)) };
    // SAFETY: the caller's arguments, unchanged.
    unsafe { f(this, count, start) }
}

unsafe extern "system" fn ctx_map(
    this: *mut c_void,
    res: *mut c_void,
    sub: u32,
    kind: u32,
    flags: u32,
    out: *mut c_void,
) -> i32 {
    capture::on_render_call();
    // SAFETY: the stored original entry has this signature.
    let f: unsafe extern "system" fn(*mut c_void, *mut c_void, u32, u32, u32, *mut c_void) -> i32 =
        unsafe { std::mem::transmute(ORIG_MAP.load(Ordering::SeqCst)) };
    // SAFETY: the caller's arguments, unchanged.
    unsafe { f(this, res, sub, kind, flags, out) }
}

unsafe extern "system" fn ctx_om_set_rt(
    this: *mut c_void,
    n: u32,
    rtvs: *const c_void,
    dsv: *mut c_void,
) {
    capture::on_render_call();
    // SAFETY: the stored original entry has this signature.
    let f: unsafe extern "system" fn(*mut c_void, u32, *const c_void, *mut c_void) =
        unsafe { std::mem::transmute(ORIG_OM_SET_RT.load(Ordering::SeqCst)) };
    // SAFETY: the caller's arguments, unchanged.
    unsafe { f(this, n, rtvs, dsv) }
}

unsafe extern "system" fn ctx_clear_rtv(this: *mut c_void, rtv: *mut c_void, color: *const f32) {
    capture::on_render_call();
    // SAFETY: the stored original entry has this signature.
    let f: unsafe extern "system" fn(*mut c_void, *mut c_void, *const f32) =
        unsafe { std::mem::transmute(ORIG_CLEAR_RTV.load(Ordering::SeqCst)) };
    // SAFETY: the caller's arguments, unchanged.
    unsafe { f(this, rtv, color) }
}

/// # Safety
/// `sc` is a live IDXGISwapChain (DXVK's implements IDXGISwapChain1+ on the
/// same vtable, so Present1 is slot 22).
unsafe fn hook_swap_chain(sc: *mut c_void) {
    // SAFETY: as this function's contract.
    unsafe { hook_context(sc) };
    // SAFETY: IDXGISwapChain has Present at slot 8.
    let old = unsafe { patch_slot(sc, 8, present as usize) };
    if old != 0 {
        ORIG_PRESENT.store(old, Ordering::SeqCst);
        log::line("hooked IDXGISwapChain::Present");
    }
    // SAFETY: only patched when the object is an IDXGISwapChain1.
    unsafe {
        let unk = windows::core::IUnknown::from_raw_borrowed(&sc);
        if let Some(Ok(_)) =
            unk.map(|u| u.cast::<windows::Win32::Graphics::Dxgi::IDXGISwapChain1>())
        {
            let old = patch_slot(sc, 22, present1 as usize);
            if old != 0 {
                ORIG_PRESENT1.store(old, Ordering::SeqCst);
                log::line("hooked IDXGISwapChain1::Present1");
            }
        }
    }
}

unsafe extern "system" fn present(sc: *mut c_void, sync: u32, flags: u32) -> i32 {
    if PRESENTS.fetch_add(1, Ordering::Relaxed) == 0 {
        log::line(&format!(
            "first Present at frame {} (thread {}, sync {sync}, flags {flags:#x})",
            exe::frame(),
            tid()
        ));
    }
    crate::trace::mark("present");
    capture::on_present(sc);
    // SAFETY: the stored original entry has this signature.
    let orig: PresentFn = unsafe { std::mem::transmute(ORIG_PRESENT.load(Ordering::SeqCst)) };
    // SAFETY: the caller's arguments, unchanged.
    let r = unsafe { orig(sc, sync, flags) };
    capture::after_present();
    r
}

unsafe extern "system" fn present1(
    sc: *mut c_void,
    sync: u32,
    flags: u32,
    params: *const c_void,
) -> i32 {
    if PRESENTS.fetch_add(1, Ordering::Relaxed) == 0 {
        log::line(&format!(
            "first Present1 at frame {} (thread {})",
            exe::frame(),
            tid()
        ));
    }
    crate::trace::mark("present1");
    capture::on_present(sc);
    // SAFETY: the stored original entry has this signature.
    let orig: Present1Fn = unsafe { std::mem::transmute(ORIG_PRESENT1.load(Ordering::SeqCst)) };
    // SAFETY: the caller's arguments, unchanged.
    let r = unsafe { orig(sc, sync, flags, params) };
    capture::after_present();
    r
}

pub fn presents() -> u32 {
    PRESENTS.load(Ordering::Relaxed)
}
