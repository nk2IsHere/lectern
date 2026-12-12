//! The C ABI the Dart package binds (lib/src/native.dart): a scene opened
//! from the files of a slice's Enlighten directory, its lights and materials handed over
//! between frames, frames begun on the driver thread and waited for, the
//! two-slice RGBA8 outputs read in place, and the state a snapshot keeps.
//! The only unsafe code of the crate is here, turning the caller's pointers
//! into slices.
use crate::materials::{MaterialChange, MaterialKind};
use crate::probe_mesh::{probe_sh, ProbeLookup};
use crate::runtime::{EnlLight, Runtime};

/// Opens a scene from `count` files in memory. `names` holds their paths,
/// each ended by a zero byte, in the order of `data` and `lens`. The paths
/// are `manifest.json` and the paths the manifest lists. Returns null when
/// the scene doesn't load.
///
/// # Safety
/// `names` points to `names_len` readable bytes, `data` and `lens` to
/// `count` entries each, and each `data[i]` to `lens[i]` readable bytes.
#[no_mangle]
pub unsafe extern "C" fn mcsm_enl_open_files(
    names: *const u8,
    names_len: usize,
    data: *const *const u8,
    lens: *const usize,
    count: usize,
    threads: u32,
) -> *mut Runtime {
    if names.is_null() || data.is_null() || lens.is_null() {
        return std::ptr::null_mut();
    }
    // SAFETY: the caller guarantees the lengths.
    let (names, data, lens) = unsafe {
        (
            std::slice::from_raw_parts(names, names_len),
            std::slice::from_raw_parts(data, count),
            std::slice::from_raw_parts(lens, count),
        )
    };
    let mut files = std::collections::HashMap::new();
    for (i, name) in names.split(|&b| b == 0).take(count).enumerate() {
        let Ok(name) = std::str::from_utf8(name) else {
            return std::ptr::null_mut();
        };
        if data[i].is_null() {
            return std::ptr::null_mut();
        }
        // SAFETY: the caller guarantees each buffer's length.
        let bytes = unsafe { std::slice::from_raw_parts(data[i], lens[i]) };
        files.insert(name.to_string(), bytes);
    }
    let read = |rel: &str| -> crate::enl::Result<Vec<u8>> {
        files
            .get(rel)
            .map(|b| b.to_vec())
            .ok_or_else(|| crate::enl::EnlError(format!("{rel}: not given")))
    };
    // The probe mesh, the largest part of a scene, is set at the scene's
    // first probe lookup (mcsm_enl_probe_mesh): a scene opened hidden that
    // the game does not show holds none.
    match Runtime::open_without_probe_mesh(&read, threads.max(1) as usize) {
        Ok(r) => Box::into_raw(Box::new(r)),
        Err(_) => std::ptr::null_mut(),
    }
}

/// # Safety
/// `s` came from `mcsm_enl_open_files` and is not used afterwards.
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

/// Hands over handed-over light `light`'s duster visibility in system
/// `system` (the GPU pass's read-back words, 4·ceil(points/32) bytes); it
/// stays until replaced or the light list changes. False when out of range.
///
/// # Safety
/// `s` is a live scene; `bits` points to `len` readable bytes.
#[no_mangle]
pub unsafe extern "C" fn mcsm_enl_set_dust(
    s: *const Runtime,
    light: u32,
    system: u32,
    bits: *const u8,
    len: usize,
) -> bool {
    // SAFETY: live scene, len readable bytes.
    let (s, b) = unsafe {
        (
            &*s,
            if len == 0 || bits.is_null() {
                &[][..]
            } else {
                std::slice::from_raw_parts(bits, len)
            },
        )
    };
    s.with(|f| f.set_dust(light as usize, system as usize, b))
}

/// System `i`'s input points as the GPU duster pass reads them (8 floats
/// per point: position with w = 1, normal with w = 0) and their count in
/// `count`; null if out of range. Valid while the scene lives.
///
/// # Safety
/// `s` is a live scene; `count` points to a writable u32.
#[no_mangle]
pub unsafe extern "C" fn mcsm_enl_duster_points(
    s: *const Runtime,
    i: u32,
    count: *mut u32,
) -> *const f32 {
    // SAFETY: live scene, one writable word.
    let (s, count) = unsafe { (&*s, &mut *count) };
    s.with(|f| match f.duster_points(i as usize) {
        Some(p) => {
            *count = (p.len() / 8) as u32;
            p.as_ptr()
        }
        None => {
            *count = 0;
            std::ptr::null()
        }
    })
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

/// Probe set `i`'s SH of the last frame (probes_output × 12 floats) and
/// its probe count in `count`; null if out of range. Valid until the next
/// frame begins.
///
/// # Safety
/// `s` is a live scene; `count` points to a writable u32.
#[no_mangle]
pub unsafe extern "C" fn mcsm_enl_probe_output(
    s: *const Runtime,
    i: u32,
    count: *mut u32,
) -> *const f32 {
    // SAFETY: live scene, one writable word.
    let (s, count) = unsafe { (&*s, &mut *count) };
    s.with(|f| {
        match (
            f.scene.probe_out.get(i as usize),
            f.scene.data.probes.get(i as usize),
        ) {
            (Some(o), Some(p)) => {
                *count = p.core.probes() as u32;
                o.as_ptr()
            }
            _ => {
                *count = 0;
                std::ptr::null()
            }
        }
    })
}

/// Locates `point` (in the probe mesh's frame) for a probe-lit mesh whose
/// lookup is `l` (ProbeLookup: i32 tetra, 4 f32 weights, 4 u32 corners, u32
/// count); true when the lookup changed. False without a probe mesh.
///
/// # Safety
/// `s` is a live scene; `l` points to a ProbeLookup, `point` to 3 floats.
#[no_mangle]
pub unsafe extern "C" fn mcsm_enl_probe_locate(
    s: *const Runtime,
    l: *mut ProbeLookup,
    point: *const f32,
) -> bool {
    // SAFETY: live scene, a ProbeLookup and 3 readable floats.
    let (s, l, p) = unsafe { (&*s, &mut *l, std::slice::from_raw_parts(point, 3)) };
    s.with(|f| match &f.scene.probe_mesh {
        Some(m) => l.update(m, [p[0], p[1], p[2]]),
        None => false,
    })
}

/// Sets the scene's probe mesh from the bytes of its `probe_mesh.bin`; false
/// when they do not hold one.
///
/// # Safety
/// `s` is a live scene; `data` points to `len` readable bytes.
#[no_mangle]
pub unsafe extern "C" fn mcsm_enl_probe_mesh(
    s: *const Runtime,
    data: *const u8,
    len: usize,
) -> bool {
    if data.is_null() {
        return false;
    }
    // SAFETY: live scene and `len` readable bytes.
    let (s, b) = unsafe { (&*s, std::slice::from_raw_parts(data, len)) };
    let Some(m) = crate::probe_mesh::ProbeMesh::from_bytes(b) else {
        return false;
    };
    s.with(|f| f.scene.probe_mesh = Some(m));
    true
}

/// The interpolated SH (12 floats) of probe set `i` for lookup `l`, from the
/// last frame's probe output; zeros if out of range.
///
/// # Safety
/// `s` is a live scene; `l` points to a ProbeLookup, `out` to 12 writable
/// floats.
#[no_mangle]
pub unsafe extern "C" fn mcsm_enl_probe_sh(
    s: *const Runtime,
    i: u32,
    l: *const ProbeLookup,
    out: *mut f32,
) {
    // SAFETY: live scene, a ProbeLookup and 12 writable floats.
    let (s, l, out) = unsafe { (&*s, &*l, std::slice::from_raw_parts_mut(out, 12)) };
    let v = s.with(|f| {
        match (
            f.scene.probe_out.get(i as usize),
            f.scene.data.probes.get(i as usize),
        ) {
            (Some(o), Some(p)) => probe_sh(o, p.core.probes(), l),
            _ => [0.0; 12],
        }
    });
    out.copy_from_slice(&v);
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

/// True when system `i`'s last output holds the same bytes as the output
/// before it. False if out of range.
///
/// # Safety
/// `s` is a live scene.
#[no_mangle]
pub unsafe extern "C" fn mcsm_enl_output_same(s: *const Runtime, i: u32) -> bool {
    // SAFETY: live scene.
    unsafe { &*s }.with(|f| f.scene.state.get(i as usize).is_some_and(|st| st.same))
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
