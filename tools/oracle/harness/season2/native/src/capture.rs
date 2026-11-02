//! Frames from the game's own back buffer (S2 design R5).
//!
//! The game renders on its own render thread and presents through a DXGI
//! swap chain, on its own clock as well as for new frames (about 16 times a
//! second while the main thread is held). A frame is saved like this: when
//! game frame N ends (main thread), the harness waits for the `renders`-th
//! Present (default 2) whose rendering began after that moment; frame N+1
//! doesn't run meanwhile, so that image is frame N's. D3D11 has no
//! BeginScene, so a render frame begins at the render thread's first
//! immediate-context call after a Present (Draw, DrawIndexed, Map,
//! OMSetRenderTargets or ClearRenderTargetView).
//!
//! Why the second render: the render thread takes the render frames the main
//! thread queues (renderer +0x450/+0x458 [EXE 0x14018b3b1]) and otherwise
//! renders the last one again; now and then the first Present begun after
//! frame N still showed frame N−1 (two launches: 2 of 60 frames), while a
//! re-render of the held frame always shows frame N. S2's frames carry no
//! history from earlier renders (a capture equals the held frame's later
//! re-renders byte for byte [ORACLE s2b 2026-11-02]), so the second render is
//! the frame's own image. The PNG is encoded by writer threads.

use std::fs::{self, OpenOptions};
use std::io::{BufWriter, Write};
use std::path::PathBuf;
use std::sync::atomic::{AtomicU32, AtomicU64, Ordering};
use std::sync::{Condvar, Mutex, MutexGuard, OnceLock};
use std::time::{Duration, Instant};

use crossbeam_channel::{unbounded, Sender};
use serde_json::{json, Value};
use windows::core::Interface;
use windows::Win32::Graphics::Direct3D11::{
    ID3D11Texture2D, D3D11_CPU_ACCESS_READ, D3D11_MAPPED_SUBRESOURCE, D3D11_MAP_READ,
    D3D11_TEXTURE2D_DESC, D3D11_USAGE_DEFAULT, D3D11_USAGE_STAGING,
};
use windows::Win32::Graphics::Dxgi::Common::{
    DXGI_FORMAT, DXGI_FORMAT_B8G8R8A8_UNORM, DXGI_FORMAT_B8G8R8A8_UNORM_SRGB,
    DXGI_FORMAT_B8G8R8X8_UNORM, DXGI_FORMAT_R8G8B8A8_UNORM, DXGI_FORMAT_R8G8B8A8_UNORM_SRGB,
    DXGI_SAMPLE_DESC,
};
use windows::Win32::Graphics::Dxgi::IDXGISwapChain;

use crate::commands::Reply;
use crate::{exe, log};

/// Bumped by the main thread at the end of every game frame.
static SUBMIT_SEQ: AtomicU64 = AtomicU64::new(0);
/// SUBMIT_SEQ when the render thread began its current frame.
static RENDER_SEQ: AtomicU64 = AtomicU64::new(0);

struct Capture {
    dir: PathBuf,
    prefix: String,
    every: u32,
    remaining: Option<u32>,
    taken: u32,
    /// Lua run on the main thread for each saved frame; its values go into
    /// frames.jsonl as "meta" (e.g. a chore's time).
    meta: Option<String>,
    /// Which Present begun after the frame is its image (1 = the first).
    renders: u32,
}

enum Dest {
    /// A capture frame: its path, the capture's frames.jsonl.
    File(PathBuf, PathBuf),
    /// A `shot`: answered when written.
    Shot(PathBuf, Reply),
}

struct Req {
    min_seq: u64,
    /// Presents begun after `min_seq` still to come before the one saved.
    need: u32,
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
        renders: req
            .get("renders")
            .and_then(Value::as_u64)
            .unwrap_or(2)
            .clamp(1, 16) as u32,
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
        need: 1,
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
                c.renders,
            ))
        }
        _ => None,
    };
    let Some((path, index, meta_code, renders)) = want else {
        return;
    };
    // The frame's own values, read now (main thread, between frames).
    let meta =
        meta_code.map(|code| crate::lua::eval(&code).unwrap_or_else(|e| json!({"error": e})));
    let mut s = state();
    s.reqs.push(Req {
        min_seq: seq,
        need: renders,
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

/// Render thread, when its Present returned: its next render frame begins
/// at its next hooked context call.
pub fn after_present() {
    IN_RENDER.store(false, Ordering::SeqCst);
}

/// The renderer object [EXE 0x1410e2cf0: the render thread's r14, the main
/// loop's job sync 0x140189e90].
const RENDERER: usize = 0x1_410e_2cf0;

/// The id (+0xa4, one per game frame, counting up) of the render frame the
/// render thread took last (renderer +0x418 [EXE 0x14018b666]; 0 while it
/// renders the last one again), for frames.jsonl. Not a proof of the image:
/// it can name the new render frame on a Present of the previous image.
fn current_render_frame_id() -> Option<u32> {
    let r = exe::read_u64(RENDERER).filter(|&r| r != 0)? as usize;
    let rf = exe::read_u64(r + 0x418).filter(|&rf| rf != 0)? as usize;
    exe::read_u32(rf + 0xa4)
}

/// Render thread: set while it renders a frame (from its first context call
/// after a Present to the next Present).
static IN_RENDER: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);
/// The thread that presents (the game's render thread).
static RENDER_TID: AtomicU32 = AtomicU32::new(0);

/// Render thread, at each hooked immediate-context call: the first one after
/// a Present begins a render frame, which shows the game frames submitted by now.
pub fn on_render_call() {
    // Only the presenting thread's calls count (a loader thread mapping a
    // resource is not the render thread beginning a frame).
    // SAFETY: no preconditions.
    let tid = unsafe { windows::Win32::System::Threading::GetCurrentThreadId() };
    let rt = RENDER_TID.load(Ordering::Relaxed);
    if rt != 0 && rt != tid {
        return;
    }
    if !IN_RENDER.swap(true, Ordering::SeqCst) {
        RENDER_SEQ.store(SUBMIT_SEQ.load(Ordering::SeqCst), Ordering::SeqCst);
    }
}

thread_local! {
    static STAGING: std::cell::RefCell<Option<(u32, u32, DXGI_FORMAT, ID3D11Texture2D)>> = const { std::cell::RefCell::new(None) };
}

/// Render thread, in the Present hook before the real Present.
pub fn on_present(sc: *mut std::ffi::c_void) {
    // SAFETY: no preconditions.
    RENDER_TID.store(
        unsafe { windows::Win32::System::Threading::GetCurrentThreadId() },
        Ordering::Relaxed,
    );
    let began = RENDER_SEQ.load(Ordering::SeqCst);
    let rendering = current_render_frame_id();
    let due: Vec<Req> = {
        let mut s = state();
        if s.reqs.is_empty() {
            return;
        }
        let mut due = Vec::new();
        let mut rest = Vec::new();
        for mut r in std::mem::take(&mut s.reqs) {
            if r.min_seq <= began {
                r.need = r.need.saturating_sub(1);
            }
            if r.min_seq <= began && r.need == 0 {
                due.push(r);
            } else {
                rest.push(r);
            }
        }
        s.reqs = rest;
        due
    };
    if due.is_empty() {
        return;
    }
    // SAFETY: `sc` is the live swap chain being presented, used by this (render) thread.
    let grabbed = match unsafe { IDXGISwapChain::from_raw_borrowed(&sc) } {
        Some(chain) => grab(chain),
        None => Err("no swap chain".into()),
    };
    let mut top = 0;
    match grabbed {
        Ok((w, h, rgb)) => {
            for r in due {
                top = top.max(r.min_seq);
                let mut line = json!({
                    "frame": r.frame,
                    "render_frame": rendering,
                    "time": exe::read_f32(exe::TOTAL_TIME),
                    "dt": exe::read_f32(exe::FRAME_DT),
                    "fixed_dt": exe::read_f32(exe::FIXED_DT),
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

/// Copies the back buffer to a staging texture and converts it to RGB8.
fn grab(sc: &IDXGISwapChain) -> Result<(u32, u32, Vec<u8>), String> {
    // SAFETY: COM calls on the live swap chain and its device on the thread
    // that presents with them (the render thread owns the immediate context);
    // every out-pointer is a local, every object is released when dropped.
    unsafe {
        let bb: ID3D11Texture2D = sc.GetBuffer(0).map_err(|e| format!("GetBuffer: {e}"))?;
        let mut desc = D3D11_TEXTURE2D_DESC::default();
        bb.GetDesc(&mut desc);
        let bgr = match desc.Format {
            DXGI_FORMAT_B8G8R8A8_UNORM
            | DXGI_FORMAT_B8G8R8A8_UNORM_SRGB
            | DXGI_FORMAT_B8G8R8X8_UNORM => true,
            DXGI_FORMAT_R8G8B8A8_UNORM | DXGI_FORMAT_R8G8B8A8_UNORM_SRGB => false,
            f => return Err(format!("back buffer format {} not supported", f.0)),
        };
        let (w, h) = (desc.Width, desc.Height);
        let device = bb.GetDevice().map_err(|e| format!("GetDevice: {e}"))?;
        let ctx = device
            .GetImmediateContext()
            .map_err(|e| format!("GetImmediateContext: {e}"))?;
        // A multisampled back buffer is resolved into a plain texture first.
        let src: ID3D11Texture2D = if desc.SampleDesc.Count > 1 {
            let rd = D3D11_TEXTURE2D_DESC {
                Width: w,
                Height: h,
                MipLevels: 1,
                ArraySize: 1,
                Format: desc.Format,
                SampleDesc: DXGI_SAMPLE_DESC {
                    Count: 1,
                    Quality: 0,
                },
                Usage: D3D11_USAGE_DEFAULT,
                BindFlags: 0,
                CPUAccessFlags: 0,
                MiscFlags: 0,
            };
            let mut t: Option<ID3D11Texture2D> = None;
            device
                .CreateTexture2D(&rd, None, Some(&mut t))
                .map_err(|e| format!("CreateTexture2D (resolve): {e}"))?;
            let t = t.ok_or("CreateTexture2D (resolve): none")?;
            ctx.ResolveSubresource(&t, 0, &bb, 0, desc.Format);
            t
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
            let sd = D3D11_TEXTURE2D_DESC {
                Width: w,
                Height: h,
                MipLevels: 1,
                ArraySize: 1,
                Format: desc.Format,
                SampleDesc: DXGI_SAMPLE_DESC {
                    Count: 1,
                    Quality: 0,
                },
                Usage: D3D11_USAGE_STAGING,
                BindFlags: 0,
                CPUAccessFlags: D3D11_CPU_ACCESS_READ.0 as u32,
                MiscFlags: 0,
            };
            let mut s: Option<ID3D11Texture2D> = None;
            device
                .CreateTexture2D(&sd, None, Some(&mut s))
                .map_err(|e| format!("CreateTexture2D (staging): {e}"))?;
            let s = s.ok_or("CreateTexture2D (staging): none")?;
            *c = Some((w, h, desc.Format, s.clone()));
            Ok::<_, String>(s)
        })?;
        ctx.CopyResource(&staging, &src);
        let mut m = D3D11_MAPPED_SUBRESOURCE::default();
        ctx.Map(&staging, 0, D3D11_MAP_READ, 0, Some(&mut m))
            .map_err(|e| format!("Map: {e}"))?;
        let mut rgb = Vec::with_capacity((w * h * 3) as usize);
        for y in 0..h as usize {
            let row = std::slice::from_raw_parts(
                (m.pData as *const u8).add(y * m.RowPitch as usize),
                w as usize * 4,
            );
            for px in row.chunks_exact(4) {
                if bgr {
                    rgb.extend_from_slice(&[px[2], px[1], px[0]]);
                } else {
                    rgb.extend_from_slice(&[px[0], px[1], px[2]]);
                }
            }
        }
        ctx.Unmap(&staging, 0);
        Ok((w, h, rgb))
    }
}
