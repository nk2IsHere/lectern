//! The C ABI the Dart package binds (lib/src/native.dart): a scene opened
//! from a slice's Enlighten directory, its lights and materials handed over
//! between frames, frames begun on the driver thread and waited for, the
//! two-slice RGBA8 outputs read in place, and the state a snapshot keeps.
//! The only unsafe code of the crate is here, turning the caller's pointers
//! into slices.
use crate::materials::{MaterialChange, MaterialKind};
use crate::runtime::{EnlLight, Runtime};

/// Opens `<slice>/enlighten/<scene>` (its path as UTF-8 bytes) with
/// `threads` workers; null when it doesn't load.
///
/// # Safety
/// `path` points to `len` readable bytes.
#[no_mangle]
pub unsafe extern "C" fn mcsm_enl_open(path: *const u8, len: usize, threads: u32) -> *mut Runtime {
    if path.is_null() {
        return std::ptr::null_mut();
    }
    // SAFETY: the caller guarantees the length.
    let p = unsafe { std::slice::from_raw_parts(path, len) };
    let Ok(p) = std::str::from_utf8(p) else {
        return std::ptr::null_mut();
    };
    match Runtime::open(std::path::Path::new(p), threads.max(1) as usize) {
        Ok(r) => Box::into_raw(Box::new(r)),
        Err(_) => std::ptr::null_mut(),
    }
}

/// # Safety
/// `s` came from `mcsm_enl_open` and is not used afterwards.
#[no_mangle]
pub unsafe extern "C" fn mcsm_enl_free(s: *mut Runtime) {
    if !s.is_null() {
        // SAFETY: owned by the caller until now.
        drop(unsafe { Box::from_raw(s) });
    }
}

/// # Safety
/// `s` is a live scene.
#[no_mangle]
pub unsafe extern "C" fn mcsm_enl_system_count(s: *const Runtime) -> u32 {
    // SAFETY: live scene.
    unsafe { &*s }.with(|f| f.scene.data.systems.len() as u32)
}

/// Width, height and cluster count of system `i` (0 if out of range).
///
/// # Safety
/// `s` is a live scene; `out` points to 3 writable u32.
#[no_mangle]
pub unsafe extern "C" fn mcsm_enl_system_info(s: *const Runtime, i: u32, out: *mut u32) {
    // SAFETY: live scene, 3 writable words.
    let (s, out) = unsafe { (&*s, std::slice::from_raw_parts_mut(out, 3)) };
    s.with(|f| match f.scene.data.systems.get(i as usize) {
        Some(sys) => {
            out[0] = sys.core.width();
            out[1] = sys.core.height();
            out[2] = sys.iw.clusters() as u32;
        }
        None => out.fill(0),
    });
}

/// Sets the lights of the next frames (every system's input job takes
/// them all).
///
/// # Safety
/// `s` is a live scene; `lights` points to `n` readable `EnlLight`.
#[no_mangle]
pub unsafe extern "C" fn mcsm_enl_set_lights(s: *const Runtime, lights: *const EnlLight, n: u32) {
    // SAFETY: live scene, n readable lights.
    let (s, ls) = unsafe {
        (
            &*s,
            if n == 0 || lights.is_null() {
                &[][..]
            } else {
                std::slice::from_raw_parts(lights, n as usize)
            },
        )
    };
    s.with(|f| f.set_lights(ls));
}

/// Queues a material change for the next frame (kind 0 albedo, 1
/// emissive, 2 transparency; the instance and material Symbols; the value
/// colour × intensity with w = 1, or the transparency in lane 0).
///
/// # Safety
/// `s` is a live scene; `v` points to 4 readable floats.
#[no_mangle]
pub unsafe extern "C" fn mcsm_enl_queue_material(
    s: *const Runtime,
    kind: u32,
    instance: u64,
    material: u64,
    v: *const f32,
) {
    // SAFETY: live scene, 4 readable floats.
    let (s, v) = unsafe { (&*s, std::slice::from_raw_parts(v, 4)) };
    let Some(kind) = MaterialKind::from_u32(kind) else {
        return;
    };
    let value = [v[0], v[1], v[2], v[3]];
    s.with(|f| {
        f.queued.push(MaterialChange {
            kind,
            instance,
            material,
            value,
        })
    });
}

/// System `i`'s material buffer `which` (0 albedo RGBA8, 1 emissive 4 ×
/// f16, 2 transparency u8, per cluster) as of the last frame; null if out
/// of range. Valid until the next frame begins.
///
/// # Safety
/// `s` is a live scene.
#[no_mangle]
pub unsafe extern "C" fn mcsm_enl_material_buffer(
    s: *const Runtime,
    i: u32,
    which: u32,
) -> *const u8 {
    // SAFETY: live scene.
    unsafe { &*s }.with(|f| {
        f.materials
            .get(i as usize)
            .and_then(|m| match which {
                0 => Some(m.albedo.as_ptr()),
                1 => Some(m.emissive.as_ptr()),
                2 => Some(m.transparency.as_ptr()),
                _ => None,
            })
            .unwrap_or(std::ptr::null())
    })
}

/// Starts a frame (every input job, then every solve and bounce job) on
/// the driver thread and returns.
///
/// # Safety
/// `s` is a live scene.
#[no_mangle]
pub unsafe extern "C" fn mcsm_enl_begin(s: *const Runtime) {
    // SAFETY: live scene.
    unsafe { &*s }.begin();
}

/// Waits for the frame begun last; returns the number of frames run.
///
/// # Safety
/// `s` is a live scene.
#[no_mangle]
pub unsafe extern "C" fn mcsm_enl_wait(s: *const Runtime) -> u64 {
    // SAFETY: live scene.
    unsafe { &*s }.with(|f| f.scene.frames)
}

/// The last frame's wall time on the driver thread, in nanoseconds.
///
/// # Safety
/// `s` is a live scene.
#[no_mangle]
pub unsafe extern "C" fn mcsm_enl_last_frame_ns(s: *const Runtime) -> u64 {
    // SAFETY: live scene.
    unsafe { &*s }.last_frame_ns()
}

/// System `i`'s output buffer `which` (0 or 1; frame n writes n & 1):
/// irradiance slice then directional slice, RGBA8, width × height each.
/// The pointer stays valid while the scene lives; the bytes are frame n's
/// from its end until frame n + 2 begins. Null if out of range.
///
/// # Safety
/// `s` is a live scene.
#[no_mangle]
pub unsafe extern "C" fn mcsm_enl_output(s: *const Runtime, i: u32, which: u32) -> *const u8 {
    // SAFETY: live scene.
    unsafe { &*s }.with(|f| {
        f.scene
            .state
            .get(i as usize)
            .map_or(std::ptr::null(), |st| {
                st.outputs[(which & 1) as usize].as_ptr()
            })
    })
}

/// Writes the state a snapshot keeps (Frame::save_state) into `out` if it
/// has room; returns its length either way.
///
/// # Safety
/// `s` is a live scene; `out` points to `cap` writable bytes (or is null
/// with `cap` 0).
#[no_mangle]
pub unsafe extern "C" fn mcsm_enl_state_save(s: *const Runtime, out: *mut u8, cap: usize) -> usize {
    // SAFETY: live scene.
    let s = unsafe { &*s };
    s.with(|f| {
        let mut v = Vec::new();
        f.save_state(&mut v);
        if !out.is_null() && v.len() <= cap {
            // SAFETY: the caller guarantees `cap` writable bytes.
            unsafe { std::slice::from_raw_parts_mut(out, v.len()) }.copy_from_slice(&v);
        }
        v.len()
    })
}

/// Restores a saved state; false when it doesn't fit this scene.
///
/// # Safety
/// `s` is a live scene; `b` points to `len` readable bytes.
#[no_mangle]
pub unsafe extern "C" fn mcsm_enl_state_load(s: *const Runtime, b: *const u8, len: usize) -> bool {
    // SAFETY: live scene, `len` readable bytes.
    let (s, b) = unsafe { (&*s, std::slice::from_raw_parts(b, len)) };
    s.with(|f| f.load_state(b))
}
