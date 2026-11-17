//! What the exe sets on its FMOD event instances, beside the starts and
//! stops of events.rs: the volume, the 3D attributes, the parameter values
//! (named through getParameter, or getParameterByIndex and the parameter's
//! description), the timeline position (ms) and the listener, through the same import slots
//! (formats/s2/exe.md "FMOD Studio 1.09 imports"). Each is an `fmod` event
//! with its op, so the bridge's commands can be checked value by value.

use std::collections::HashMap;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Mutex, MutexGuard, OnceLock};

use serde_json::{json, Value};

use crate::{events, exe};

static ORIG_VOLUME: AtomicUsize = AtomicUsize::new(0);
static ORIG_3D: AtomicUsize = AtomicUsize::new(0);
static ORIG_LISTENER: AtomicUsize = AtomicUsize::new(0);
static ORIG_GET_PARAM: AtomicUsize = AtomicUsize::new(0);
static ORIG_GET_PARAM_INDEX: AtomicUsize = AtomicUsize::new(0);
static ORIG_SET_VALUE: AtomicUsize = AtomicUsize::new(0);
static ORIG_TIMELINE: AtomicUsize = AtomicUsize::new(0);

/// ParameterInstance → (its event instance, its name).
fn params() -> MutexGuard<'static, HashMap<usize, (usize, String)>> {
    static M: OnceLock<Mutex<HashMap<usize, (usize, String)>>> = OnceLock::new();
    M.get_or_init(Default::default)
        .lock()
        .unwrap_or_else(|e| e.into_inner())
}

fn emit(op: &str, inst: usize, mut extra: Value) {
    if !events::active() {
        return;
    }
    extra["type"] = json!("fmod");
    extra["op"] = json!(op);
    extra["inst"] = json!(format!("{inst:#x}"));
    if let Some(g) = events::guid_of(inst) {
        extra["guid"] = json!(g);
    }
    events::emit(extra);
}

fn floats(p: usize, n: usize) -> Vec<f32> {
    exe::read(p, 4 * n)
        .map(|b| {
            b.chunks_exact(4)
                .map(|c| f32::from_le_bytes([c[0], c[1], c[2], c[3]]))
                .collect()
        })
        .unwrap_or_default()
}

unsafe extern "system" fn set_volume(inst: usize, v: f32) -> i32 {
    emit("volume", inst, json!({"value": v}));
    // SAFETY: the stored original import has this signature.
    let f: unsafe extern "system" fn(usize, f32) -> i32 =
        unsafe { std::mem::transmute(ORIG_VOLUME.load(Ordering::SeqCst)) };
    // SAFETY: the caller's arguments, unchanged.
    unsafe { f(inst, v) }
}

unsafe extern "system" fn set_timeline(inst: usize, ms: i32) -> i32 {
    emit("timeline", inst, json!({"value": ms}));
    // SAFETY: the stored original import has this signature.
    let f: unsafe extern "system" fn(usize, i32) -> i32 =
        unsafe { std::mem::transmute(ORIG_TIMELINE.load(Ordering::SeqCst)) };
    // SAFETY: the caller's arguments, unchanged.
    unsafe { f(inst, ms) }
}

unsafe extern "system" fn set_3d(inst: usize, attrs: usize) -> i32 {
    // FMOD_3D_ATTRIBUTES: position, velocity, forward, up (4 vectors).
    emit("3d", inst, json!({"attrs": floats(attrs, 12)}));
    // SAFETY: the stored original import has this signature.
    let f: unsafe extern "system" fn(usize, usize) -> i32 =
        unsafe { std::mem::transmute(ORIG_3D.load(Ordering::SeqCst)) };
    // SAFETY: the caller's arguments, unchanged.
    unsafe { f(inst, attrs) }
}

unsafe extern "system" fn set_listener(sys: usize, index: i32, attrs: usize) -> i32 {
    if events::active() {
        events::emit(
            json!({"type": "fmod", "op": "listener", "index": index, "attrs": floats(attrs, 12)}),
        );
    }
    // SAFETY: the stored original import has this signature.
    let f: unsafe extern "system" fn(usize, i32, usize) -> i32 =
        unsafe { std::mem::transmute(ORIG_LISTENER.load(Ordering::SeqCst)) };
    // SAFETY: the caller's arguments, unchanged.
    unsafe { f(sys, index, attrs) }
}

unsafe extern "system" fn get_param(inst: usize, name: *const u8, out: *mut usize) -> i32 {
    // SAFETY: the stored original import has this signature.
    let f: unsafe extern "system" fn(usize, *const u8, *mut usize) -> i32 =
        unsafe { std::mem::transmute(ORIG_GET_PARAM.load(Ordering::SeqCst)) };
    // SAFETY: the caller's arguments, unchanged.
    let r = unsafe { f(inst, name, out) };
    if r == 0 && !out.is_null() && !name.is_null() {
        // SAFETY: FMOD gave a C string name; on FMOD_OK `out` holds the
        // parameter.
        let n = unsafe { std::ffi::CStr::from_ptr(name.cast()) }
            .to_string_lossy()
            .into_owned();
        // SAFETY: as above.
        params().insert(unsafe { *out }, (inst, n));
    }
    r
}

/// The name in a parameter's FMOD_STUDIO_PARAMETER_DESCRIPTION (its first
/// field), through the original getDescription.
fn param_name(param: usize) -> Option<String> {
    let slot = exe::a().iat_param_get_description;
    let fp = exe::read_u64(slot)? as usize;
    if fp == 0 {
        return None;
    }
    let mut desc = [0u8; 64];
    // SAFETY: the import's own function, called with a buffer larger than
    // the 1.09 description (name, index, min, max, default, type).
    let f: unsafe extern "system" fn(usize, *mut u8) -> i32 = unsafe { std::mem::transmute(fp) };
    // SAFETY: as above.
    if unsafe { f(param, desc.as_mut_ptr()) } != 0 {
        return None;
    }
    let p = usize::from_le_bytes(desc[..8].try_into().ok()?);
    let bytes = exe::read(p, 64)?;
    let end = bytes.iter().position(|&b| b == 0).unwrap_or(bytes.len());
    Some(String::from_utf8_lossy(&bytes[..end]).into_owned())
}

unsafe extern "system" fn get_param_index(inst: usize, index: i32, out: *mut usize) -> i32 {
    // SAFETY: the stored original import has this signature.
    let f: unsafe extern "system" fn(usize, i32, *mut usize) -> i32 =
        unsafe { std::mem::transmute(ORIG_GET_PARAM_INDEX.load(Ordering::SeqCst)) };
    // SAFETY: the caller's arguments, unchanged.
    let r = unsafe { f(inst, index, out) };
    if r == 0 && !out.is_null() {
        // SAFETY: on FMOD_OK `out` holds the parameter.
        let param = unsafe { *out };
        let n = param_name(param).unwrap_or_else(|| format!("#{index}"));
        params().insert(param, (inst, n));
    }
    r
}

unsafe extern "system" fn set_value(param: usize, v: f32) -> i32 {
    if events::active() {
        let known = params().get(&param).cloned();
        let (inst, name) = known.unwrap_or((0, String::new()));
        emit("param", inst, json!({"name": name, "value": v}));
    }
    // SAFETY: the stored original import has this signature.
    let f: unsafe extern "system" fn(usize, f32) -> i32 =
        unsafe { std::mem::transmute(ORIG_SET_VALUE.load(Ordering::SeqCst)) };
    // SAFETY: the caller's arguments, unchanged.
    unsafe { f(param, v) }
}

/// The slots, their wrappers and where the originals are kept, for
/// events::fmod.
pub fn slots() -> [(usize, usize, &'static AtomicUsize); 7] {
    let a = exe::a();
    [
        (a.iat_set_volume, set_volume as usize, &ORIG_VOLUME),
        (a.iat_set_3d_attributes, set_3d as usize, &ORIG_3D),
        (
            a.iat_set_listener_attributes,
            set_listener as usize,
            &ORIG_LISTENER,
        ),
        (a.iat_get_parameter, get_param as usize, &ORIG_GET_PARAM),
        (
            a.iat_get_parameter_by_index,
            get_param_index as usize,
            &ORIG_GET_PARAM_INDEX,
        ),
        (a.iat_param_set_value, set_value as usize, &ORIG_SET_VALUE),
        (
            a.iat_set_timeline_position,
            set_timeline as usize,
            &ORIG_TIMELINE,
        ),
    ]
}
