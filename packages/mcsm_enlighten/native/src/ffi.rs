//! The C ABI the Dart package binds (lib/src/native.dart). A scene is built
//! from an `.enl` file's bytes and the solver's direction table; each frame
//! the caller sets every system's lights and materials and runs the chain;
//! the two-slice RGBA8 output of each system is read in place. The only
//! unsafe code of the crate is here, turning the caller's pointers into
//! slices.
use crate::enl::EnlightenData;
use crate::exe_tables::{pe_bytes, DirTable};
use crate::input::{falloff_table, Light, LitLight, Materials};
use crate::scene::{Scene, SystemFrame};

/// A light as the caller passes it: kind 0 = spot, 1 = point, 2 =
/// directional. `shadowed`: a directional light that casts shadows gets its
/// per-cluster visibility from `GEVS` each frame, as the update computes it;
/// spot and point shadows (the GPU duster pass) are not modelled yet.
#[repr(C)]
pub struct EnlLight {
    pub kind: u32,
    pub shadowed: u32,
    pub pos_or_dir: [f32; 3],
    pub colour: [f32; 4],
    pub r0: f32,
    pub radius: f32,
    pub falloff_exponent: f32,
    /// Spot only: direction and the full outer/inner cone angles (radians).
    pub spot_dir: [f32; 3],
    pub outer: f32,
    pub inner: f32,
}

/// The scene and the per-system inputs the next frame uses.
pub struct EnlScene {
    scene: Scene,
    lights: Vec<Vec<Light>>,
    shadowed: Vec<Vec<bool>>,
    vis: Vec<Vec<Vec<u8>>>,
    vis_cache: Vec<crate::vis::VisCache>,
    albedo: Vec<Vec<u8>>,
    emissive: Vec<Vec<u8>>,
}

/// Builds a scene; null when the bytes don't load.
///
/// # Safety
/// `enl` points to `enl_len` readable bytes, `dirs` to 4096.
#[no_mangle]
pub unsafe extern "C" fn mcsm_enl_scene_new(
    enl: *const u8,
    enl_len: usize,
    dirs: *const u8,
    threads: u32,
) -> *mut EnlScene {
    if enl.is_null() || dirs.is_null() {
        return std::ptr::null_mut();
    }
    // SAFETY: the caller guarantees the lengths.
    let (enl, dirs) = unsafe {
        (
            std::slice::from_raw_parts(enl, enl_len),
            std::slice::from_raw_parts(dirs, 4096),
        )
    };
    let (Ok(data), Some(dirs)) = (EnlightenData::parse(enl), DirTable::from_bytes(dirs)) else {
        return std::ptr::null_mut();
    };
    // Defaults as RenderEnlightenSystem's constructor leaves them (the
    // oracle's buffers): albedo 0xba per channel with alpha 0xff, emissive 0.
    let albedo = data
        .systems
        .iter()
        .map(|s| [0xba, 0xba, 0xba, 0xff].repeat(s.iw.clusters()))
        .collect();
    let emissive = data
        .systems
        .iter()
        .map(|s| vec![0u8; 8 * s.iw.clusters()])
        .collect();
    let n = data.systems.len();
    Box::into_raw(Box::new(EnlScene {
        scene: Scene::with_threads(data, dirs, threads as usize),
        lights: vec![Vec::new(); n],
        shadowed: vec![Vec::new(); n],
        vis: vec![Vec::new(); n],
        vis_cache: (0..n).map(|_| Default::default()).collect(),
        albedo,
        emissive,
    }))
}

/// # Safety
/// `s` came from `mcsm_enl_scene_new` and is not used afterwards.
#[no_mangle]
pub unsafe extern "C" fn mcsm_enl_scene_free(s: *mut EnlScene) {
    if !s.is_null() {
        // SAFETY: owned by the caller until now.
        drop(unsafe { Box::from_raw(s) });
    }
}

/// # Safety
/// `s` is a live scene.
#[no_mangle]
pub unsafe extern "C" fn mcsm_enl_system_count(s: *const EnlScene) -> u32 {
    // SAFETY: live scene.
    unsafe { (*s).scene.data.systems.len() as u32 }
}

/// Width, height and cluster count of system `i` (0 if out of range).
///
/// # Safety
/// `s` is a live scene; `out` points to 3 writable u32.
#[no_mangle]
pub unsafe extern "C" fn mcsm_enl_system_info(s: *const EnlScene, i: u32, out: *mut u32) {
    // SAFETY: live scene, 3 writable words.
    let (s, out) = unsafe { (&*s, std::slice::from_raw_parts_mut(out, 3)) };
    match s.scene.data.systems.get(i as usize) {
        Some(sys) => {
            out[0] = sys.core.width();
            out[1] = sys.core.height();
            out[2] = sys.iw.clusters() as u32;
        }
        None => out.fill(0),
    }
}

/// Sets system `i`'s lights for the next frames (fully visible).
///
/// # Safety
/// `s` is a live scene; `lights` points to `n` readable `EnlLight`.
#[no_mangle]
pub unsafe extern "C" fn mcsm_enl_set_lights(
    s: *mut EnlScene,
    i: u32,
    lights: *const EnlLight,
    n: u32,
) {
    // SAFETY: live scene, n readable lights.
    let (s, ls) = unsafe {
        (
            &mut *s,
            if n == 0 {
                &[][..]
            } else {
                std::slice::from_raw_parts(lights, n as usize)
            },
        )
    };
    let i = i as usize;
    if i >= s.lights.len() {
        return;
    }
    s.lights[i].clear();
    s.shadowed[i].clear();
    for l in ls {
        let p = l.pos_or_dir;
        let light = match l.kind {
            0 => Light::Spot {
                pos: p,
                dir: l.spot_dir,
                colour: l.colour,
                r0: l.r0,
                radius: l.radius,
                outer: l.outer,
                inner: l.inner,
                falloff: falloff_table(l.falloff_exponent),
            },
            1 => Light::Point {
                pos: p,
                colour: l.colour,
                r0: l.r0,
                radius: l.radius,
                falloff: falloff_table(l.falloff_exponent),
            },
            2 => Light::Directional {
                dir: p,
                colour: l.colour,
                per_cluster_vis: true,
            },
            _ => continue,
        };
        s.lights[i].push(light);
        s.shadowed[i].push(l.kind == 2 && l.shadowed != 0);
    }
}

/// Replaces system `i`'s material buffers (per cluster: albedo RGBA8,
/// emissive 4 × f16).
///
/// # Safety
/// `s` is a live scene; `albedo` has 4 and `emissive` 8 readable bytes per
/// cluster.
#[no_mangle]
pub unsafe extern "C" fn mcsm_enl_set_materials(
    s: *mut EnlScene,
    i: u32,
    albedo: *const u8,
    emissive: *const u8,
) {
    // SAFETY: live scene.
    let s = unsafe { &mut *s };
    let Some(sys) = s.scene.data.systems.get(i as usize) else {
        return;
    };
    let c = sys.iw.clusters();
    // SAFETY: the caller guarantees the lengths.
    let (a, e) = unsafe {
        (
            std::slice::from_raw_parts(albedo, 4 * c),
            std::slice::from_raw_parts(emissive, 8 * c),
        )
    };
    s.albedo[i as usize].copy_from_slice(a);
    s.emissive[i as usize].copy_from_slice(e);
}

/// Runs one frame (every input job, then every solve and bounce job).
///
/// # Safety
/// `s` is a live scene.
#[no_mangle]
pub unsafe extern "C" fn mcsm_enl_frame(s: *mut EnlScene) {
    // SAFETY: live scene.
    let s = unsafe { &mut *s };
    for i in 0..s.lights.len() {
        let sys = &s.scene.data.systems[i];
        let c = sys.iw.clusters();
        s.vis[i].resize(s.lights[i].len(), Vec::new());
        for (j, l) in s.lights[i].iter().enumerate() {
            if let (true, Light::Directional { dir, .. }) = (s.shadowed[i][j], l) {
                s.vis[i][j].resize(c, 0);
                crate::vis::directional_visibility(
                    &sys.vis,
                    c,
                    *dir,
                    &mut s.vis_cache[i],
                    &mut s.vis[i][j],
                );
            }
        }
    }
    let frames: Vec<SystemFrame> = (0..s.lights.len())
        .map(|i| SystemFrame {
            lights: s.lights[i]
                .iter()
                .enumerate()
                .map(|(j, l)| LitLight {
                    light: l,
                    vis: if s.shadowed[i][j] {
                        Some(s.vis[i][j].as_slice())
                    } else {
                        None
                    },
                })
                .collect(),
            materials: Materials {
                albedo: &s.albedo[i],
                emissive: &s.emissive[i],
            },
        })
        .collect();
    s.scene.frame(&frames);
}

/// System `i`'s output (irradiance slice then directional slice, RGBA8,
/// width × height each), valid until the next frame; null if out of range.
///
/// # Safety
/// `s` is a live scene.
#[no_mangle]
pub unsafe extern "C" fn mcsm_enl_output(s: *const EnlScene, i: u32) -> *const u8 {
    // SAFETY: live scene.
    let s = unsafe { &*s };
    s.scene
        .state
        .get(i as usize)
        .map_or(std::ptr::null(), |st| st.output.as_ptr())
}

/// Copies Minecraft2.exe's direction table (4096 bytes) out of the exe's
/// bytes into `out`; false if not found.
///
/// # Safety
/// `exe` points to `len` readable bytes, `out` to 4096 writable.
#[no_mangle]
pub unsafe extern "C" fn mcsm_enl_dir_table_from_exe(
    exe: *const u8,
    len: usize,
    out: *mut u8,
) -> bool {
    // SAFETY: the caller guarantees the lengths.
    let (exe, out) = unsafe {
        (
            std::slice::from_raw_parts(exe, len),
            std::slice::from_raw_parts_mut(out, 4096),
        )
    };
    match pe_bytes(exe, DirTable::EXE_VA, 4096) {
        Some(b) => {
            out.copy_from_slice(b);
            true
        }
        None => false,
    }
}
