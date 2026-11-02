//! Frames from the game's own back buffer (spec R6).
//!
//! The game renders on its own render thread, which presents on its own
//! clock (about 16 times a second under WARP, also while the main thread is
//! held), not once per game frame [ORACLE harness present rate]. So a frame is
//! saved like this: when game frame N ends (main thread), the harness asks for
//! a Present whose rendering *began* after that moment (the render thread's
//! first BeginScene after its previous Present) and waits for it; that image
//! is frame N's, because frame N+1 hasn't run yet. The PNG is encoded by
//! writer threads.

use std::fs::{self, OpenOptions};
use std::io::{BufWriter, Write};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU64, Ordering};
use std::sync::{Condvar, Mutex, MutexGuard, OnceLock};
use std::time::{Duration, Instant};

use crossbeam_channel::{unbounded, Sender};
use serde_json::{json, Value};
use windows::core::Interface;
use windows::Win32::Graphics::Direct3D9::{
    IDirect3DDevice9, IDirect3DSurface9, D3DBACKBUFFER_TYPE_MONO, D3DFMT_A8R8G8B8, D3DFMT_X8R8G8B8,
    D3DFORMAT, D3DLOCKED_RECT, D3DLOCK_READONLY, D3DMULTISAMPLE_NONE, D3DPOOL_SYSTEMMEM,
    D3DSURFACE_DESC, D3DTEXF_NONE,
};

use crate::commands::Reply;
use crate::{exe, log};

/// Bumped by the main thread at the end of every game frame.
static SUBMIT_SEQ: AtomicU64 = AtomicU64::new(0);
/// SUBMIT_SEQ when the render thread began its current frame.
static RENDER_SEQ: AtomicU64 = AtomicU64::new(0);
static IN_RENDER: AtomicBool = AtomicBool::new(false);

struct Capture {
    dir: PathBuf,
    prefix: String,
    every: u32,
    remaining: Option<u32>,
    taken: u32,
    /// Lua run on the main thread for each saved frame; its values go into
    /// frames.jsonl as "meta" (e.g. a chore's time).
    meta: Option<String>,
}

enum Dest {
    /// A capture frame: its path, the capture's frames.jsonl.
    File(PathBuf, PathBuf),
    /// A `shot`: answered when written.
    Shot(PathBuf, Reply),
}

struct Req {
    min_seq: u64,
    frame: u32,
    meta: Option<Value>,
    dest: Dest,
}

struct State {
    capture: Option<Capture>,
    reqs: Vec<Req>,
    /// The highest min_seq served so far.
    served: u64,
    last_error: Option<String>,
}

static STATE: Mutex<State> = Mutex::new(State {
    capture: None,
    reqs: Vec::new(),
    served: 0,
    last_error: None,
});
static SERVED: Condvar = Condvar::new();
static QUEUED: AtomicU64 = AtomicU64::new(0);
static WRITTEN: AtomicU64 = AtomicU64::new(0);
static FAILED: AtomicU32 = AtomicU32::new(0);
static TIMEOUTS: AtomicU32 = AtomicU32::new(0);

fn state() -> MutexGuard<'static, State> {
    STATE.lock().unwrap_or_else(|e| e.into_inner())
}

struct Frame {
    path: PathBuf,
    width: u32,
    height: u32,
    rgb: Vec<u8>,
    meta: Option<(PathBuf, Value)>,
    reply: Option<Reply>,
}

static WRITERS: OnceLock<Sender<Frame>> = OnceLock::new();

fn writers() -> &'static Sender<Frame> {
    WRITERS.get_or_init(|| {
        let (tx, rx) = unbounded::<Frame>();
        for i in 0..4 {
            let rx = rx.clone();
            let _ = std::thread::Builder::new()
                .name(format!("harness-png{i}"))
                .spawn(move || {
                    for f in rx {
                        let r = write_png(&f);
                        match &r {
                            Ok(()) => {
                                if let Some((index, line)) = &f.meta {
                                    append_line(index, line);
                                }
                            }
                            Err(e) => {
                                FAILED.fetch_add(1, Ordering::Relaxed);
                                log::line(&format!("png {}: {e}", f.path.display()));
                            }
                        }
                        WRITTEN.fetch_add(1, Ordering::SeqCst);
                        if let Some(reply) = f.reply {
                            match r {
                                Ok(()) => reply.ok(json!({
                                    "path": f.path.display().to_string(),
                                    "frame": f.meta.as_ref().map(|m| m.1["frame"].clone()),
                                })),
                                Err(e) => reply.err(e),
                            }
                        }
                    }
                });
        }
        tx
    })
}

static INDEX_LOCK: Mutex<()> = Mutex::new(());

fn append_line(path: &PathBuf, line: &Value) {
    let _g = INDEX_LOCK.lock();
    if let Ok(mut f) = OpenOptions::new().create(true).append(true).open(path) {
        let _ = writeln!(f, "{line}");
    }
}

fn write_png(f: &Frame) -> Result<(), String> {
    let file = fs::File::create(&f.path).map_err(|e| e.to_string())?;
    let mut enc = png::Encoder::new(BufWriter::new(file), f.width, f.height);
    enc.set_color(png::ColorType::Rgb);
    enc.set_depth(png::BitDepth::Eight);
    enc.set_compression(png::Compression::Fast);
    let mut w = enc.write_header().map_err(|e| e.to_string())?;
    w.write_image_data(&f.rgb).map_err(|e| e.to_string())?;
    w.finish().map_err(|e| e.to_string())
}

/// Waits until every queued frame is written (or the timeout).
pub fn wait_idle(timeout: Duration) {
    let end = Instant::now() + timeout;
    while WRITTEN.load(Ordering::SeqCst) < QUEUED.load(Ordering::SeqCst) && Instant::now() < end {
        std::thread::sleep(Duration::from_millis(5));
    }
}

pub fn status_value() -> Value {
    let s = state();
    json!({
        "active": s.capture.as_ref().map(|c| json!({"dir": c.dir.display().to_string(), "every": c.every, "remaining": c.remaining, "taken": c.taken})),
        "queued": QUEUED.load(Ordering::SeqCst),
        "written": WRITTEN.load(Ordering::SeqCst),
        "failed": FAILED.load(Ordering::Relaxed),
        "render_timeouts": TIMEOUTS.load(Ordering::Relaxed),
        "last_error": s.last_error,
    })
}

pub fn start(req: &Value, r: Reply) {
    let Some(dir) = req.get("dir").and_then(Value::as_str) else {
        return r.err("capture: dir");
    };
    let dir = PathBuf::from(dir);
    if let Err(e) = fs::create_dir_all(&dir) {
        return r.err(format!("capture: {}: {e}", dir.display()));
    }
    // A new capture starts a new frames.jsonl unless asked to append.
    if !req.get("append").and_then(Value::as_bool).unwrap_or(false) {
        let _ = fs::remove_file(dir.join("frames.jsonl"));
    }
    let c = Capture {
        dir: dir.clone(),
        prefix: req
            .get("prefix")
            .and_then(Value::as_str)
            .unwrap_or("f")
            .to_string(),
        every: req.get("every").and_then(Value::as_u64).unwrap_or(1).max(1) as u32,
        remaining: req.get("count").and_then(Value::as_u64).map(|n| n as u32),
        taken: 0,
        meta: req.get("meta").and_then(Value::as_str).map(str::to_string),
    };
    state().capture = Some(c);
    r.ok(json!({"dir": dir.display().to_string(), "frame": exe::frame()}));
}

pub fn stop(_: &Value, r: Reply) {
    let c = state().capture.take();
    r.ok(json!({"taken": c.map(|c| c.taken).unwrap_or(0)}));
}

pub fn flush(_: &Value, r: Reply) {
    wait_idle(Duration::from_secs(60));
    r.ok(status_value());
}

/// `shot`: the next frame the render thread begins after now (the current
/// game frame, also while held).
pub fn shot(req: &Value, r: Reply) {
    let path = req
        .get("path")
        .and_then(Value::as_str)
        .map(PathBuf::from)
        .unwrap_or_else(|| log::dir().join(format!("shot_{}.png", exe::frame())));
    if let Some(p) = path.parent() {
        let _ = fs::create_dir_all(p);
    }
    let min_seq = SUBMIT_SEQ.load(Ordering::SeqCst);
    state().reqs.push(Req {
        min_seq,
        frame: exe::frame(),
        meta: None,
        dest: Dest::Shot(path, r),
    });
}

/// Main thread, after each game frame the harness runs: when a capture wants
/// this frame, waits until the render thread has presented it.
pub fn frame_end() {
    let seq = SUBMIT_SEQ.fetch_add(1, Ordering::SeqCst) + 1;
    let frame = exe::frame();
    let want = match state().capture.as_mut() {
        Some(c) if frame % c.every == 0 && c.remaining != Some(0) => {
            c.taken += 1;
            if let Some(n) = c.remaining.as_mut() {
                *n -= 1;
            }
            let name = format!("{}{:06}.png", c.prefix, frame);
            Some((
                c.dir.join(&name),
                c.dir.join("frames.jsonl"),
                c.meta.clone(),
            ))
        }
        _ => None,
    };
    let Some((path, index, meta_code)) = want else {
        return;
    };
    // The frame's own values, read now (main thread, between frames).
    let meta =
        meta_code.map(|code| crate::lua::eval(&code).unwrap_or_else(|e| json!({"error": e})));
    let mut s = state();
    s.reqs.push(Req {
        min_seq: seq,
        frame,
        meta,
        dest: Dest::File(path, index),
    });
    let end = Instant::now() + Duration::from_secs(5);
    while s.served < seq {
        let left = end.saturating_duration_since(Instant::now());
        if left.is_zero() {
            TIMEOUTS.fetch_add(1, Ordering::Relaxed);
            s.last_error = Some(format!("frame {frame}: no Present within 5 s"));
            s.reqs.retain(|r| r.min_seq != seq);
            return;
        }
        s = SERVED
            .wait_timeout(s, left)
            .unwrap_or_else(|e| e.into_inner())
            .0;
    }
}

/// Render thread: the first BeginScene after a Present starts a frame.
pub fn on_begin_scene() {
    if !IN_RENDER.swap(true, Ordering::SeqCst) {
        RENDER_SEQ.store(SUBMIT_SEQ.load(Ordering::SeqCst), Ordering::SeqCst);
    }
}

thread_local! {
    static STAGING: std::cell::RefCell<Option<(u32, u32, D3DFORMAT, IDirect3DSurface9)>> = const { std::cell::RefCell::new(None) };
}

/// Render thread, in the Present hook before the real Present.
pub fn on_present(dev: *mut std::ffi::c_void) {
    let began = RENDER_SEQ.load(Ordering::SeqCst);
    IN_RENDER.store(false, Ordering::SeqCst);
    let due: Vec<Req> = {
        let mut s = state();
        if s.reqs.is_empty() {
            return;
        }
        let (due, rest): (Vec<Req>, Vec<Req>) = std::mem::take(&mut s.reqs)
            .into_iter()
            .partition(|r| r.min_seq <= began);
        s.reqs = rest;
        due
    };
    if due.is_empty() {
        return;
    }
    // SAFETY: `dev` is the live device being presented, used by this (render) thread.
    let grabbed = match unsafe { IDirect3DDevice9::from_raw_borrowed(&dev) } {
        Some(device) => grab(device),
        None => Err("no device".into()),
    };
    let mut top = 0;
    match grabbed {
        Ok((w, h, rgb)) => {
            for r in due {
                top = top.max(r.min_seq);
                let mut line = json!({
                    "frame": r.frame,
                    "time": exe::read_f32(exe::a().total_time),
                    "dt": exe::read_f32(exe::a().frame_dt),
                    "fixed_dt": exe::read_f32(exe::a().fixed_dt),
                });
                if let Some(m) = r.meta {
                    line["meta"] = m;
                }
                QUEUED.fetch_add(1, Ordering::SeqCst);
                let frame = match r.dest {
                    Dest::File(path, index) => {
                        line["file"] =
                            json!(path.file_name().map(|n| n.to_string_lossy().into_owned()));
                        Frame {
                            path,
                            width: w,
                            height: h,
                            rgb: rgb.clone(),
                            meta: Some((index, line)),
                            reply: None,
                        }
                    }
                    Dest::Shot(path, reply) => {
                        let index = path.with_extension("json");
                        Frame {
                            path,
                            width: w,
                            height: h,
                            rgb: rgb.clone(),
                            meta: Some((index, line)),
                            reply: Some(reply),
                        }
                    }
                };
                let _ = writers().send(frame);
            }
        }
        Err(e) => {
            for r in due {
                top = top.max(r.min_seq);
                if let Dest::Shot(_, reply) = r.dest {
                    reply.err(format!("shot: {e}"));
                }
            }
            state().last_error = Some(e);
        }
    }
    let mut s = state();
    s.served = s.served.max(top);
    SERVED.notify_all();
}

/// Copies the back buffer to system memory and converts it to RGB8.
fn grab(dev: &IDirect3DDevice9) -> Result<(u32, u32, Vec<u8>), String> {
    // SAFETY: COM calls on the live device on the thread that renders with it;
    // every out-pointer is a local, every surface is released when dropped.
    unsafe {
        let bb = dev
            .GetBackBuffer(0, 0, D3DBACKBUFFER_TYPE_MONO)
            .map_err(|e| format!("GetBackBuffer: {e}"))?;
        let mut desc = D3DSURFACE_DESC::default();
        bb.GetDesc(&mut desc).map_err(|e| format!("GetDesc: {e}"))?;
        if desc.Format != D3DFMT_X8R8G8B8 && desc.Format != D3DFMT_A8R8G8B8 {
            return Err(format!(
                "back buffer format {} not supported",
                desc.Format.0
            ));
        }
        let (w, h) = (desc.Width, desc.Height);
        // A multisampled back buffer is resolved into a plain render target first.
        let src: IDirect3DSurface9 = if desc.MultiSampleType != D3DMULTISAMPLE_NONE {
            let mut rt: Option<IDirect3DSurface9> = None;
            dev.CreateRenderTarget(
                w,
                h,
                desc.Format,
                D3DMULTISAMPLE_NONE,
                0,
                false,
                &mut rt,
                std::ptr::null_mut(),
            )
            .map_err(|e| format!("CreateRenderTarget: {e}"))?;
            let rt = rt.ok_or("CreateRenderTarget: none")?;
            dev.StretchRect(&bb, std::ptr::null(), &rt, std::ptr::null(), D3DTEXF_NONE)
                .map_err(|e| format!("StretchRect: {e}"))?;
            rt
        } else {
            bb.clone()
        };
        let staging = STAGING.with(|cell| {
            let mut c = cell.borrow_mut();
            if let Some((sw, sh, sf, s)) = c.as_ref() {
                if *sw == w && *sh == h && *sf == desc.Format {
                    return Ok(s.clone());
                }
            }
            let mut s: Option<IDirect3DSurface9> = None;
            dev.CreateOffscreenPlainSurface(
                w,
                h,
                desc.Format,
                D3DPOOL_SYSTEMMEM,
                &mut s,
                std::ptr::null_mut(),
            )
            .map_err(|e| format!("CreateOffscreenPlainSurface: {e}"))?;
            let s = s.ok_or("CreateOffscreenPlainSurface: none")?;
            *c = Some((w, h, desc.Format, s.clone()));
            Ok::<_, String>(s)
        })?;
        dev.GetRenderTargetData(&src, &staging)
            .map_err(|e| format!("GetRenderTargetData: {e}"))?;
        let mut lr = D3DLOCKED_RECT::default();
        staging
            .LockRect(&mut lr, std::ptr::null(), D3DLOCK_READONLY as u32)
            .map_err(|e| format!("LockRect: {e}"))?;
        let mut rgb = Vec::with_capacity((w * h * 3) as usize);
        for y in 0..h as usize {
            let row = std::slice::from_raw_parts(
                (lr.pBits as *const u8).add(y * lr.Pitch as usize),
                w as usize * 4,
            );
            for px in row.chunks_exact(4) {
                rgb.extend_from_slice(&[px[2], px[1], px[0]]);
            }
        }
        let _ = staging.UnlockRect();
        Ok((w, h, rgb))
    }
}
