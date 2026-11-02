//! The render: mcsm_audio's AudioEngine (engine.dart), EventPlayer
//! (player.dart), EventInstance and its sounds (instance.dart), SourceReader
//! (voice.dart), BusStrip (strip.dart), MixerGraph (graph.dart),
//! SnapshotInstance (snapshot.dart), Curve/PiecewiseMap (curve.dart) and Rng
//! (rng.dart), function for function and in the same float order. Runs on
//! one thread at a time (the device's in real time, the caller's in
//! lockstep).

use std::fmt::Write as _;
use std::sync::atomic::Ordering;

use crate::dmath::*;
use crate::dsp::{Dsp, Keys};
use crate::model::*;
use crate::source::{Kind, Src, SrcRef};
use crossbeam_queue::ArrayQueue;
use crossbeam_utils::CachePadded;

use basedrop::Owned;

// ---------------------------------------------------------------- commands

pub const OP_START: i32 = 1;
pub const OP_SET_PARAM: i32 = 2;
pub const OP_SET_VOLUME: i32 = 3;
pub const OP_STOP_CHANNEL: i32 = 4;
pub const OP_SET_PAUSED: i32 = 5;
pub const OP_STOP_EVENT: i32 = 6;
pub const OP_START_SNAPSHOT: i32 = 7;
pub const OP_SET_SNAP_PARAM: i32 = 8;
pub const OP_STOP_SNAPSHOT: i32 = 9;
pub const OP_FORGET: i32 = 10;
/// A waveform's source for its slot ([Cmd::id] the waveform), bound by the
/// poster (spec R4).
pub const OP_BIND: i32 = 11;
/// The event's position relative to the listener: [Cmd::value] azimuth
/// (degrees), [Cmd::seek] distance (mcsm_audio `SetSpatial`).
pub const OP_SET_SPATIAL: i32 = 12;

pub const NAME: usize = 160;

// ---------------------------------------------------------------- limits

// The render never allocates or frees (spec R3): what it uses is built
// before it runs, FMOD-style — the mixer's buses and pools with the
// engine, an event instance (its buses, effects, sound slots and the nested
// events it can start) by the thread that posts its start. A full pool
// refuses and reports a problem; nothing is allocated to make room. What
// the render lets go goes to the collector (basedrop).

/// Frames per pass: FMOD 1.06 mixes in blocks of 1024 samples (its default
/// DSP buffer); a longer render call is split.
pub const BLOCK: usize = 1024;
/// Event instances playing at once (with their command ids).
pub const MAX_INSTANCES: usize = 256;
/// Snapshot instances at once.
pub const MAX_SNAPSHOTS: usize = 64;
/// Sounds (voices, nested events, scatterers) one event instance plays at
/// once.
pub const MAX_SOUNDS: usize = 64;
/// Instances of a nested event built per event instrument: one playing and
/// one retriggered while it plays out; a scatterer's, its spawn polyphony.
pub const NESTED_POOL: usize = 2;
/// A scatterer without a spawn polyphony limit: its nested events' pool.
pub const SPAWN_POOL: usize = 8;
/// Samples a voice reads from its source at once (a longer read goes in
/// pieces; the samples are the same).
const CHUNK: usize = 1 << 16;

pub struct Cmd {
    pub op: i32,
    pub id: i32,
    /// The frame it applies at; < 0: when it arrives.
    pub at: i64,
    pub value: f64,
    pub seek: f64,
    pub resync: f64,
    pub has_resync: bool,
    pub flag: bool,
    /// Event or snapshot table index (−1 unknown); a parameter name's
    /// string id.
    pub event: i32,
    pub name_id: i32,
    /// START: the voice line; BIND: the source.
    pub src: Option<SrcRef>,
    /// START: the instance, built by the poster.
    pub inst: Option<Owned<Inst>>,
    /// START_SNAPSHOT: the snapshot instance, built by the poster.
    pub snap: Option<Owned<Snap>>,
    pub gen: i64,
    /// For problem texts (an unknown event's or snapshot's path).
    pub name: [u8; NAME],
}

impl Cmd {
    pub fn new(op: i32, id: i32, at: i64) -> Cmd {
        Cmd {
            op,
            id,
            at,
            value: 0.0,
            seek: 0.0,
            resync: 0.0,
            has_resync: false,
            flag: false,
            event: -1,
            name_id: -1,
            src: None,
            inst: None,
            snap: None,
            gen: 0,
            name: [0; NAME],
        }
    }
    pub fn set_name(&mut self, s: &str) {
        let b = s.as_bytes();
        let n = b.len().min(NAME - 1);
        self.name[..n].copy_from_slice(&b[..n]);
        self.name[n] = 0;
    }
    fn name_str(&self) -> &str {
        let n = self.name.iter().position(|&c| c == 0).unwrap_or(NAME);
        std::str::from_utf8(&self.name[..n]).unwrap_or("?")
    }
}

// ---------------------------------------------------------------- shared

pub const PROBLEM_LEN: usize = 256;

#[derive(Clone, Copy)]
pub struct Stat {
    pub wall_us: i64,
    pub frames: i64,
    pub render_us: i64,
    pub gap_us: i64,
}

/// What every thread may touch (atomics, lock-free rings, the posters'
/// lock).
pub struct Shared {
    pub m: &'static Model,
    /// Real time: streamed waveforms stream; failed decodes play silence.
    pub streaming: bool,
    /// Real time: a streamed sound starts once its stream holds its start
    /// position (`stream_ready_at`); `MCSM_STREAM_HOLD=off` reads silence
    /// until the feeder gets there, as before (A/B).
    pub hold_streams: bool,
    /// Commands from any thread to the render thread.
    pub ring: ArrayQueue<Cmd>,
    /// Written by the posters (one per instance start).
    pub gen: CachePadded<std::sync::atomic::AtomicI64>,
    /// Sources are made with this handle: their last drop queues them for
    /// the engine's collector (source.rs).
    pub garbage: basedrop::Handle,
    /// Drops the queued sources (the service thread, the lockstep caller
    /// after a render, the teardown; never the render thread).
    pub collector: std::sync::Mutex<basedrop::Collector>,
    /// Stream taps for the service thread to open: (source, tap).
    pub requests: ArrayQueue<(SrcRef, usize)>,
    pub problems: ArrayQueue<[u8; PROBLEM_LEN]>,
    pub stats: ArrayQueue<Stat>,
    /// Written by the render thread each callback, read by the Dart side:
    /// a line of their own, apart from what the other threads write.
    pub position: CachePadded<std::sync::atomic::AtomicI64>,
    pub consumed: CachePadded<std::sync::atomic::AtomicI64>,
    /// Written by the Dart side, read by the render thread.
    pub paused: CachePadded<std::sync::atomic::AtomicBool>,
    pub muted: CachePadded<std::sync::atomic::AtomicBool>,
}

/// What the render code reaches besides the object it works on.
pub struct Cx<'a> {
    pub m: &'static Model,
    pub sh: &'a Shared,
    seen: &'a mut [u32],
    /// The waveforms' bound sources (the render thread's own table).
    slots: &'a mut Vec<Option<SrcRef>>,
    /// Where voices read their sources' samples.
    chunk: &'a mut [f32],
    /// The last key given to a snapshot an event instrument started.
    snap_key: &'a mut i64,
}

impl Cx<'_> {
    fn problem(&mut self, args: std::fmt::Arguments) {
        struct W {
            b: [u8; PROBLEM_LEN],
            n: usize,
        }
        impl std::fmt::Write for W {
            fn write_str(&mut self, s: &str) -> std::fmt::Result {
                for &c in s.as_bytes() {
                    if self.n + 1 < PROBLEM_LEN {
                        self.b[self.n] = c;
                        self.n += 1;
                    }
                }
                Ok(())
            }
        }
        let mut w = W {
            b: [0; PROBLEM_LEN],
            n: 0,
        };
        let _ = w.write_fmt(args);
        let mut h: u32 = 2166136261;
        for &c in &w.b[..w.n] {
            h = (h ^ c as u32).wrapping_mul(16777619);
        }
        h |= 1;
        let cap = self.seen.len();
        let mut k = h as usize & (cap - 1);
        for _ in 0..cap {
            if self.seen[k] == h {
                return;
            }
            if self.seen[k] == 0 {
                self.seen[k] = h;
                break;
            }
            k = (k + 1) & (cap - 1);
        }
        let _ = self.sh.problems.push(w.b);
    }
    fn s(&self, id: i32) -> &'static str {
        self.m.str(id)
    }
}

macro_rules! problem {
    ($cx:expr, $($t:tt)*) => { $cx.problem(format_args!($($t)*)) };
}

// ---------------------------------------------------------------- Rng

#[derive(Clone, Copy)]
pub struct Rng(u32);

impl Rng {
    fn new(seed: i64) -> Rng {
        Rng(seed as u32)
    }
    fn next(&mut self) -> f64 {
        self.0 = self.0.wrapping_add(0x6d2b79f5);
        let mut t = self.0;
        t = (t ^ (t >> 15)).wrapping_mul(t | 1);
        t ^= t.wrapping_add((t ^ (t >> 7)).wrapping_mul(t | 61));
        (t ^ (t >> 14)) as f64 / 4294967296.0
    }
    fn range(&mut self, lo: f64, hi: f64) -> f64 {
        lo + (hi - lo) * self.next()
    }
}

// ---------------------------------------------------------------- curves

fn shape(t: f64, s: f64) -> f64 {
    let k = 7.0 * s;
    if k.abs() < 1e-6 {
        return t;
    }
    (exp(k * t) - 1.0) / (exp(k) - 1.0)
}

fn curve_at(c: &Curve, x: f64) -> f64 {
    let n = c.x.len();
    if n == 0 {
        return 0.0;
    }
    if x <= c.x[0] {
        return c.y[0];
    }
    if x >= c.x[n - 1] {
        return c.y[n - 1];
    }
    let mut i = 0;
    while c.x[i + 1] <= x {
        i += 1;
    }
    let (x0, y0, s) = (c.x[i], c.y[i], c.s[i]);
    let (x1, y1) = (c.x[i + 1], c.y[i + 1]);
    let t = if x1 > x0 { (x - x0) / (x1 - x0) } else { 1.0 };
    y0 + (y1 - y0) * shape(t, s)
}

fn map_map(m: &PMap, x: f64) -> f64 {
    let n = m.x.len();
    if n == 0 {
        return x;
    }
    if x <= m.x[0] {
        return m.y[0];
    }
    if x >= m.x[n - 1] {
        return m.y[n - 1];
    }
    let mut i = 0;
    while m.x[i + 1] <= x {
        i += 1;
    }
    let (x0, y0, x1, y1) = (m.x[i], m.y[i], m.x[i + 1], m.y[i + 1]);
    y0 + (y1 - y0) * (x - x0) / (x1 - x0)
}

fn map_unmap(m: &PMap, y: f64) -> f64 {
    let n = m.x.len();
    if n == 0 {
        return y;
    }
    let up = m.y[n - 1] >= m.y[0];
    for i in 0..n - 1 {
        let (x0, y0, x1, y1) = (m.x[i], m.y[i], m.x[i + 1], m.y[i + 1]);
        let inside = if up {
            y >= y0 && y <= y1
        } else {
            y <= y0 && y >= y1
        };
        if inside {
            return if y1 == y0 {
                x0
            } else {
                x0 + (x1 - x0) * (y - y0) / (y1 - y0)
            };
        }
    }
    let below = if up { y < m.y[0] } else { y > m.y[0] };
    if below {
        m.x[0]
    } else {
        m.x[n - 1]
    }
}

fn map_span(m: &PMap) -> f64 {
    if m.x.is_empty() {
        0.0
    } else {
        m.x[m.x.len() - 1] - m.x[0]
    }
}

fn mapped(p: &Prop, ui: f64) -> f64 {
    match &p.map {
        Some(m) => map_map(m, ui),
        None => ui,
    }
}

// ---------------------------------------------------------------- buffers

/// Map<key, Float32List> in insertion order, over buffers made with it;
/// clearing keeps them.
#[derive(Default)]
pub struct OutMap {
    e: Vec<(i32, Vec<f32>, usize)>,
    n: usize,
}

impl OutMap {
    /// Room for [keys] keys of up to [len] floats.
    fn with(keys: usize, len: usize) -> OutMap {
        OutMap {
            e: (0..keys).map(|_| (-1, vec![0.0; len], 0)).collect(),
            n: 0,
        }
    }
    fn clear(&mut self) {
        self.n = 0;
    }
    /// putIfAbsent(key, () => Float32List(len)); None when it has no room
    /// for another key or for [len].
    fn put(&mut self, key: i32, len: usize) -> Option<&mut [f32]> {
        if let Some(i) = self.e[..self.n].iter().position(|e| e.0 == key) {
            let e = &mut self.e[i];
            return Some(&mut e.1[..e.2]);
        }
        if self.n == self.e.len() || self.e[self.n].1.len() < len {
            return None;
        }
        let e = &mut self.e[self.n];
        self.n += 1;
        e.0 = key;
        e.1[..len].fill(0.0);
        e.2 = len;
        Some(&mut e.1[..len])
    }
    fn iter(&self) -> impl Iterator<Item = (i32, &[f32])> {
        self.e[..self.n].iter().map(|e| (e.0, &e.1[..e.2]))
    }
}

// ---------------------------------------------------------------- strips

trait Sink {
    fn prop(&mut self, owner: i32, index: i64) -> Option<f64>;
    fn send(&mut self, fx: &'static Fx, buf: &[f32], mono: bool);
    fn sidechain(&mut self, targets: &[i32], buf: &[f32], keys: &mut Keys);
    /// An echo was asked for a longer delay than it was built for.
    fn refused(&mut self, fx: &'static Fx);
}

enum Stage {
    Fader,
    Effect {
        fx: &'static Fx,
        dsp: Dsp,
        key: Option<usize>,
    },
    Send(&'static Fx),
    Tap(&'static Fx),
}

static NO_BUS: Bus = Bus {
    guid: -1,
    kind: -1,
    output: -1,
    output_path: -1,
    path: -1,
    volume: 0.0,
    layout: 3,
    fx: Vec::new(),
    props: Vec::new(),
};

/// What building needs: the model, and the collector instances' pools are
/// handed to.
pub struct Build<'a> {
    pub m: &'static Model,
    pub garbage: &'a basedrop::Handle,
}

pub struct Strip {
    def: &'static Bus,
    mono: bool,
    st: Vec<Stage>,
    input: Vec<f32>,
    output: Vec<f32>,
    out_mono: bool,
    gain: Option<f64>,
    /// Dart's BusStrip.faderFrom/To: a gain ramp the owner applies at the
    /// fader this pass (an event's master track: the instance volume).
    fader_from: f64,
    fader_to: f64,
    last_peak: f64,
    end_peak: f64,
}

/// The largest value automation, modulators or snapshots can give a
/// property (an upper bound): a mapped property's map ends there; else the
/// curves' and the modulators' largest values add to [base].
fn prop_max(p: &Prop, base: f64) -> f64 {
    if let Some(m) = &p.map {
        return m.y.iter().copied().fold(base, f64::max);
    }
    let mut v = base;
    for a in &p.autos {
        v += a.curve.y.iter().copied().fold(0.0, f64::max);
    }
    for m in &p.mods {
        v += m.min.abs().max(m.max.abs()) / 100.0;
    }
    v
}

/// The longest delay (frames) an echo can be asked for: its stored or
/// default delay, its automation and modulators, snapshots of it.
fn echo_room(m: &Model, fx: &Fx, keys: &[(i32, i64, Prop)]) -> i64 {
    let mut ms: f64 = 500.0;
    if let Some(p) = fx.params.first() {
        if p.has_num {
            ms = ms.max(p.value);
        }
    }
    let base = ms;
    for p in fx
        .props
        .iter()
        .chain(keys.iter().filter(|k| k.0 == fx.guid).map(|k| &k.2))
    {
        if p.index == 1000 {
            ms = ms.max(prop_max(p, base));
        }
    }
    for d in &m.snaps {
        for en in &d.snap {
            if en.target == fx.guid && en.prop == 1000 {
                ms = ms.max(en.value);
            }
        }
    }
    dround(ms * RATE_F / 1000.0).max(1)
}

fn create_dsp(b: &Build, fx: &'static Fx, keys: &[(i32, i64, Prop)]) -> Option<Dsp> {
    if fx.dsp < 0 {
        return None;
    }
    let echo = if fx.dsp == crate::dsp::ECHO {
        echo_room(b.m, fx, keys)
    } else {
        0
    };
    let mut d = Dsp::new(fx.dsp, &b.m.taps, echo)?;
    fx_params(&mut d, fx);
    Some(d)
}

/// The effect's stored parameters, as a new DSP takes them.
fn fx_params(d: &mut Dsp, fx: &'static Fx) {
    for (i, p) in fx.params.iter().enumerate() {
        match p.ty {
            0 | 1 => d.set(i, p.value),
            2 => d.set(i, if p.bool_value { 1.0 } else { 0.0 }),
            3 => {
                if d.is_compressor() && i == 5 {
                    d.set_use_sidechain(p.sc_enable);
                }
            }
            _ => {}
        }
    }
}

impl Strip {
    fn empty() -> Strip {
        Strip {
            def: &NO_BUS,
            mono: false,
            st: Vec::new(),
            input: Vec::new(),
            output: Vec::new(),
            out_mono: false,
            gain: None,
            fader_from: 1.0,
            fader_to: 1.0,
            last_peak: 0.0,
            end_peak: 0.0,
        }
    }

    /// The strip of bus [def] for passes of up to [frames] frames; effects
    /// the mixer doesn't have go to [unsupported]. [keys]: the automation
    /// its effects can be given (an instance's).
    fn build(
        b: &Build,
        def: &'static Bus,
        frames: usize,
        keys: &[(i32, i64, Prop)],
        unsupported: &mut Vec<&'static Fx>,
    ) -> Strip {
        let mut pre = Vec::new();
        let mut post = Vec::new();
        for fx in &def.fx {
            if fx.bypass {
                continue;
            }
            let stage = match fx.kind {
                FX_SEND => Stage::Send(fx),
                FX_SIDECHAIN => {
                    if fx.inactive {
                        continue;
                    }
                    Stage::Tap(fx)
                }
                FX_BUILTIN | FX_PLUGIN => match create_dsp(b, fx, keys) {
                    Some(dsp) => Stage::Effect { fx, dsp, key: None },
                    None => {
                        unsupported.push(fx);
                        continue;
                    }
                },
                _ => continue,
            };
            if fx.prefader {
                pre.push(stage);
            } else {
                post.push(stage);
            }
        }
        pre.push(Stage::Fader);
        pre.extend(post);
        Strip {
            def,
            mono: def.layout == 2,
            st: pre,
            input: vec![0.0; frames * 2],
            output: vec![0.0; frames * 2],
            out_mono: false,
            gain: None,
            fader_from: 1.0,
            fader_to: 1.0,
            last_peak: 0.0,
            end_peak: 0.0,
        }
    }

    /// As built (Dart's new strip), in the memory it has.
    fn reset(&mut self) {
        self.out_mono = false;
        self.gain = None;
        self.fader_from = 1.0;
        self.fader_to = 1.0;
        self.last_peak = 0.0;
        self.end_peak = 0.0;
        for s in self.st.iter_mut() {
            if let Stage::Effect { fx, dsp, .. } = s {
                dsp.reset();
                fx_params(dsp, fx);
            }
        }
    }

    /// The PAN DSPs here take the event's 3D position.
    fn set_spatial(&mut self, azimuth: f64, distance: f64) {
        for s in self.st.iter_mut() {
            if let Stage::Effect { dsp, .. } = s {
                if dsp.kind == crate::dsp::PAN {
                    dsp.set_spatial(azimuth, distance);
                }
            }
        }
    }

    fn effect(&mut self, guid: i32) -> Option<&mut Dsp> {
        for s in self.st.iter_mut() {
            if let Stage::Effect { fx, dsp, .. } = s {
                if fx.guid == guid {
                    return Some(dsp);
                }
            }
        }
        None
    }

    /// A pass of [frames] (no more than the strip was built for).
    fn begin(&mut self, frames: usize) {
        self.input[..frames * 2].fill(0.0);
    }

    fn add(&mut self, buf: &[f32], frames: usize, src_mono: bool) {
        // A strip taken out while it processes (a send into itself).
        if self.input.len() < frames * 2 {
            return;
        }
        let inp = &mut self.input;
        if src_mono == self.mono {
            for i in 0..frames * 2 {
                inp[i] = (inp[i] as f64 + buf[i] as f64) as f32;
            }
        } else if src_mono {
            for i in 0..frames * 2 {
                inp[i] = (inp[i] as f64 + buf[i] as f64 * UPMIX) as f32;
            }
        } else {
            for i in 0..frames {
                let m = (buf[i * 2] as f64 + buf[i * 2 + 1] as f64) * UPMIX;
                inp[i * 2] = (inp[i * 2] as f64 + m) as f32;
                inp[i * 2 + 1] = (inp[i * 2 + 1] as f64 + m) as f32;
            }
        }
    }

    fn keyed(&self, keys: &Keys) -> bool {
        for s in &self.st {
            if let Stage::Effect { dsp, key, .. } = s {
                if dsp.is_compressor()
                    && dsp.use_sidechain()
                    && key.is_some_and(|k| keys.slot[k].is_some())
                {
                    return true;
                }
            }
        }
        for s in &self.st {
            if let Stage::Effect { dsp, .. } = s {
                if dsp.ringing() {
                    return true;
                }
            }
        }
        false
    }

    fn quiet(&self, keys: &Keys) -> bool {
        self.end_peak < 1e-7 && !self.keyed(keys)
    }

    fn process(
        &mut self,
        frames: usize,
        sink: &mut dyn Sink,
        keys: &mut Keys,
        scratch: &mut [f32],
    ) {
        let n2 = frames * 2;
        let mut in_peak = 0.0f64;
        for i in 0..n2 {
            let a = (self.input[i] as f64).abs();
            if a > in_peak {
                in_peak = a;
            }
        }
        if in_peak == 0.0 && self.last_peak < 1e-7 && !self.keyed(keys) {
            let guid = self.def.guid;
            let vol = self.def.volume;
            for k in 0..self.st.len() {
                match &mut self.st[k] {
                    Stage::Fader => {
                        self.gain = Some(db_gain(sink.prop(guid, 0).unwrap_or(vol)));
                    }
                    Stage::Effect { dsp, key, .. } => {
                        let keyed = key.is_some_and(|k| keys.slot[k].is_some());
                        if dsp.idle(frames as i64, keyed) {
                            if let Some(k) = *key {
                                keys.slot[k] = None;
                            }
                        }
                    }
                    _ => {}
                }
            }
            self.output[..n2].fill(0.0);
            self.out_mono = self.mono;
            self.end_peak = 0.0;
            return;
        }
        self.output[..n2].copy_from_slice(&self.input[..n2]);
        let mut m = self.mono;
        for k in 0..self.st.len() {
            match &mut self.st[k] {
                Stage::Fader => {
                    let g = db_gain(sink.prop(self.def.guid, 0).unwrap_or(self.def.volume));
                    let g0 = self.gain.unwrap_or(g);
                    self.gain = Some(g);
                    let (e0, e1) = (self.fader_from, self.fader_to);
                    let out = &mut self.output;
                    for i in 0..frames {
                        let kk = (g0 + (g - g0) * (i as f64 / frames as f64))
                            * (e0 + (e1 - e0) * (i as f64 / frames as f64));
                        out[i * 2] = (out[i * 2] as f64 * kk) as f32;
                        out[i * 2 + 1] = (out[i * 2 + 1] as f64 * kk) as f32;
                    }
                }
                Stage::Effect { fx, dsp, key } => {
                    for i in 0..dsp.nparams() {
                        if let Some(v) = sink.prop(fx.guid, 1000 + i as i64) {
                            dsp.set(i, v);
                        }
                    }
                    {
                        let kk = key.and_then(|k| keys.slot[k]).map(|i| &keys.pool[i][..]);
                        m = dsp.process(&mut self.output, frames, m, kk);
                    }
                    if dsp.take_refused() {
                        sink.refused(fx);
                    }
                    if dsp.is_compressor() {
                        if let Some(k) = *key {
                            keys.slot[k] = None;
                        }
                    }
                }
                Stage::Send(fx) => {
                    let fx = *fx;
                    let g = db_gain(sink.prop(fx.guid, 0).unwrap_or(fx.level));
                    if g == 0.0 {
                        continue;
                    }
                    for i in 0..n2 {
                        scratch[i] = (self.output[i] as f64 * g) as f32;
                    }
                    sink.send(fx, &scratch[..n2], m);
                }
                Stage::Tap(fx) => {
                    let fx = *fx;
                    sink.sidechain(&fx.targets, &self.output[..n2], keys);
                }
            }
        }
        self.out_mono = m;
        let (mut out_peak, mut end_peak) = (0.0f64, 0.0f64);
        let end = frames.saturating_sub(64) * 2;
        for i in 0..n2 {
            let a = (self.output[i] as f64).abs();
            if a > out_peak {
                out_peak = a;
            }
            if i >= end && a > end_peak {
                end_peak = a;
            }
        }
        self.last_peak = out_peak;
        self.end_peak = end_peak;
    }
}

// ---------------------------------------------------------------- sources

/// SourceReader (its chunk is the render's, [Cx::chunk]).
struct Reader {
    src: SrcRef,
    one: [f32; 16],
    /// Real time, a stream: the tap this reader reads ([NO_TAP] until its
    /// first read), and its id for the tap's owner mark.
    tap: usize,
    id: i64,
}

const NO_TAP: usize = usize::MAX;

impl Reader {
    fn new(src: SrcRef) -> Reader {
        Reader {
            src,
            one: [0.0; 16],
            tap: NO_TAP,
            id: 0,
        }
    }
}

impl Drop for Reader {
    /// Gives its tap back (atomics only: the render thread drops readers).
    fn drop(&mut self) {
        if self.tap < crate::source::TAPS {
            let _ = self.src.view.towner[self.tap].compare_exchange(
                self.id,
                0,
                Ordering::Relaxed,
                Ordering::Relaxed,
            );
        }
    }
}

/// The tap reader [rd] reads at [frame] (a stream). A playing sound keeps a
/// tap of its own, as each FMOD stream instance has its own decoder: several
/// sounds of one streamed waveform (a walla's layers, each at its own random
/// start) shared taps by position and seeked each other's rings away, so all
/// of them read silence for half a second (run 20261027-213511 at 3586.8 s:
/// four layers of `townfairhall_crowd quiet confused murmuring_loop_mix`
/// around 29.8 s). A jump the engine cued (stream_cue) moves the reader to
/// the cued tap; with every tap owned, readers share by position as before.
fn reader_tap(sh: &Shared, rd: &mut Reader, frame: i64) -> usize {
    let s = &rd.src;
    let v = &s.view;
    let g = |a: &std::sync::atomic::AtomicI64| a.load(Ordering::Relaxed);
    let n = v.ntaps.load(Ordering::Relaxed);
    if rd.id == 0 {
        rd.id = v.readers.fetch_add(1, Ordering::Relaxed) + 1;
    }
    let mine = rd.tap < n && g(&v.towner[rd.tap]) == rd.id;
    let covers = |i: usize| frame >= g(&v.tstart[i]) - 2 && frame <= g(&v.tend[i]) + 4096;
    if mine && covers(rd.tap) {
        return rd.tap;
    }
    // A free tap whose window holds the frame (a cue made for this jump, or
    // one another reader let go), else any free tap, else a new one.
    let mut pick = None;
    for i in 0..n {
        if g(&v.towner[i]) == 0 && covers(i) {
            pick = Some(i);
            break;
        }
    }
    if pick.is_none() && mine {
        // Its own tap, moved (a jump nothing cued).
        return rd.tap;
    }
    if pick.is_none() {
        pick = (0..n).find(|&i| g(&v.towner[i]) == 0);
        if let Some(i) = pick {
            if let Some(st) = s.taps[i].get() {
                st.prefetch(frame);
            }
        }
    }
    if pick.is_none() && n < crate::source::TAPS {
        v.tcue[n].store(if frame > 0 { frame } else { 0 }, Ordering::Relaxed);
        if sh.requests.push((s.clone(), n)).is_ok() {
            v.ntaps.store(n + 1, Ordering::Relaxed);
            v.tstart[n].store(frame, Ordering::Relaxed);
            v.tend[n].store(frame, Ordering::Relaxed);
            pick = Some(n);
        }
    }
    let Some(t) = pick else {
        // Every tap is some reader's: share by position.
        return stream_tap(sh, s, frame);
    };
    if mine {
        v.towner[rd.tap].store(0, Ordering::Relaxed);
    }
    v.towner[t].store(rd.id, Ordering::Relaxed);
    rd.tap = t;
    t
}

fn stream_tap(sh: &Shared, s: &SrcRef, frame: i64) -> usize {
    let v = &s.view;
    let g = |a: &std::sync::atomic::AtomicI64| a.load(Ordering::Relaxed);
    let n = v.ntaps.load(Ordering::Relaxed);
    if (frame as f64) < 0.5 * s.rate() as f64 {
        let mut best = 0;
        for i in 0..n {
            if g(&v.tused[i]) > g(&v.tused[best]) {
                best = i;
            }
        }
        if frame >= g(&v.tend[best]) || frame < g(&v.tstart[best]) - 2 {
            return best;
        }
    }
    for i in 0..n {
        if frame >= g(&v.tstart[i]) - 2 && frame <= g(&v.tend[i]) + 4096 {
            return i;
        }
    }
    if n < crate::source::TAPS {
        // Opened by the service thread; it reads silence until then, as a
        // stream that is still opening does.
        let _ = sh.requests.push((s.clone(), n));
        v.ntaps.store(n + 1, Ordering::Relaxed);
        return n;
    }
    let mut least = 0;
    for i in 1..n {
        if g(&v.tused[i]) < g(&v.tused[least]) {
            least = i;
        }
    }
    least
}

/// Real time: a jump about to land at source frame [frame] of stream [s]
/// gets a tap of its own with the ring there, so the read after the jump
/// finds it decoded (FMOD prepares a transition's destination over its
/// 0.48 s lookahead and plays the jump without a gap; the port's tap seeked
/// at the jump and read ~1,026 frames of silence: run 20261023-230126 dump
/// 1, the biome montage's music section change). Takes no allocation: the
/// tap is opened by the service thread.
fn stream_cue(sh: &Shared, s: &SrcRef, frame: i64) {
    if s.kind != Kind::Stream || (frame as f64) < 0.5 * s.rate() as f64 || frame >= s.frames() {
        return;
    }
    let v = &s.view;
    let g = |a: &std::sync::atomic::AtomicI64| a.load(Ordering::Relaxed);
    let n = v.ntaps.load(Ordering::Relaxed);
    // A tap no reader owns already there (another reader's own tap isn't
    // one the jumping reader will read).
    for i in 0..n {
        if g(&v.towner[i]) == 0 && frame >= g(&v.tstart[i]) - 2 && frame <= g(&v.tend[i]) + 4096 {
            return;
        }
    }
    // The tap read last plays now; take another.
    let mut now = 0;
    for i in 0..n {
        if g(&v.tused[i]) > g(&v.tused[now]) {
            now = i;
        }
    }
    let t = if n < crate::source::TAPS {
        v.tcue[n].store(frame, Ordering::Relaxed);
        if sh.requests.push((s.clone(), n)).is_err() {
            return;
        }
        v.ntaps.store(n + 1, Ordering::Relaxed);
        n
    } else {
        let mut least = usize::MAX;
        for i in 0..n {
            if i != now
                && g(&v.towner[i]) == 0
                && (least == usize::MAX || g(&v.tused[i]) < g(&v.tused[least]))
            {
                least = i;
            }
        }
        if least == usize::MAX {
            return;
        }
        if let Some(st) = s.taps[least].get() {
            st.prefetch(frame);
        }
        least
    };
    v.tstart[t].store(frame, Ordering::Relaxed);
    v.tend[t].store(frame, Ordering::Relaxed);
    v.tused[t].store(g(&v.clock), Ordering::Relaxed);
}

/// Real time: whether stream source [s] can serve [frame] (and the block
/// after it) now; when it can't, a tap is cued there (stream_cue) so it soon
/// can. A sound that starts in a stream waits for this: FMOD 1.06 holds a
/// stream that isn't ready (the oracle's streamed stinger: the timeline held
/// ~0.2 s at its start, then the audio from its first sample), and a start
/// offset past the stream's head (a loop's random start) read ~0.4 s of
/// silence while the feeder sought there (run 20261027-213511: bursts of
/// "audio stream underrun" as walla and ambience loops started).
fn stream_ready_at(sh: &Shared, rd: &mut Reader, frame: i64) -> bool {
    if rd.src.kind != Kind::Stream || !sh.hold_streams {
        return true;
    }
    let t = reader_tap(sh, rd, frame);
    rd.src.taps[t]
        .get()
        .is_some_and(|st| st.ready() == 1 && st.has(frame))
}

/// PcmSource.read.
fn src_read(sh: &Shared, rd: &mut Reader, out: Option<&mut [f32]>, frame: i64, count: i64) -> i64 {
    let ch = rd.src.channels();
    let frames = rd.src.frames();
    if frame < 0 || frame >= frames {
        return 0;
    }
    let stream = rd.src.kind == Kind::Stream;
    if stream && count <= 0 {
        return 0;
    }
    let n = (frames - frame).clamp(0, count);
    let len = (n * ch) as usize;
    let tap = if stream { reader_tap(sh, rd, frame) } else { 0 };
    let Reader { src: s, one, .. } = rd;
    let out: &mut [f32] = match out {
        Some(o) => o,
        None => &mut one[..],
    };
    if stream {
        let t = tap;
        let v = &s.view;
        v.tstart[t].store(frame, Ordering::Relaxed);
        v.tend[t].store(frame + n, Ordering::Relaxed);
        let clock = v.clock.load(Ordering::Relaxed) + 1;
        v.clock.store(clock, Ordering::Relaxed);
        v.tused[t].store(clock, Ordering::Relaxed);
        match s.taps[t].get() {
            Some(st) if st.ready() == 1 => {
                st.read(&mut out[..len], frame, n);
            }
            _ => out[..len].fill(0.0),
        }
        return n;
    }
    match s.data() {
        None => out[..len].fill(0.0),
        Some(d) => {
            let at = (frame * ch) as usize;
            out[..len].copy_from_slice(&d[at..at + len]);
        }
    }
    n
}

#[allow(clippy::too_many_arguments)]
/// SourceReader.addInto: false once the source has ended.
fn reader_add(
    sh: &Shared,
    chunk: &mut [f32],
    rd: &mut Reader,
    out: &mut [f32],
    at: i64,
    n: i64,
    posp: &mut f64,
    rate: f64,
    g0: f64,
    g1: f64,
    gains: Option<&[f32]>,
    lp: bool,
    downmix: bool,
    pan_l: f64,
    pan_r: f64,
) -> bool {
    let frames = rd.src.frames();
    if frames <= 0 {
        return false;
    }
    let ch = rd.src.channels();
    let mut pos = *posp;
    let first = if pos < 0.0 { 0 } else { dfloor(pos) };
    let last = dfloor(pos + n as f64 * rate) + 1;
    let end = if last < frames { last } else { frames - 1 };
    let span = if lp { 0 } else { end - first + 1 };
    // The frames in the chunk: [base, base + have). Dart reads the span at
    // once; a span longer than the chunk is read in pieces (the same
    // samples).
    let room = (chunk.len() as i64 / ch).max(2);
    let (mut base, mut have) = (first, 0i64);
    if span > 0 {
        have = span.min(room);
        src_read(sh, rd, Some(&mut *chunk), first, have);
    }
    for i in 0..n {
        if pos >= frames as f64 {
            if !lp {
                return false;
            }
            pos = dmod(pos, frames as f64);
        }
        if pos < 0.0 {
            pos += rate;
            continue;
        }
        let f = dfloor(pos);
        let frac = pos - f as f64;
        let mut g = g0 + (g1 - g0) * (i as f64 / n as f64);
        if let Some(gs) = gains {
            g *= gs[i as usize] as f64;
        }
        let (l0, r0, l1, r1);
        if lp {
            src_read(sh, rd, None, f, 1);
            l0 = rd.one[0] as f64;
            r0 = if ch > 1 { rd.one[1] as f64 } else { l0 };
            src_read(sh, rd, None, if f + 1 < frames { f + 1 } else { 0 }, 1);
            l1 = rd.one[0] as f64;
            r1 = if ch > 1 { rd.one[1] as f64 } else { l1 };
        } else {
            let hi = if f + 1 < frames { f + 1 } else { f };
            if f < base || hi >= base + have {
                base = f;
                have = (end - f + 1).min(room);
                src_read(sh, rd, Some(&mut *chunk), f, have);
            }
            let k = ((f - base) * ch) as usize;
            l0 = chunk[k] as f64;
            r0 = if ch > 1 { chunk[k + 1] as f64 } else { l0 };
            if f + 1 < frames {
                l1 = chunk[k + ch as usize] as f64;
                r1 = if ch > 1 {
                    chunk[k + ch as usize + 1] as f64
                } else {
                    l1
                };
            } else {
                l1 = l0;
                r1 = r0;
            }
        }
        let o = ((at + i) * 2) as usize;
        let mut l = (l0 + (l1 - l0) * frac) * g;
        let mut r = (r0 + (r1 - r0) * frac) * g;
        if downmix {
            l = (l + r) * UPMIX;
            r = l;
        }
        out[o] = (out[o] as f64 + l * pan_l) as f32;
        out[o + 1] = (out[o + 1] as f64 + r * pan_r) as f32;
        pos += rate;
    }
    *posp = pos;
    !(pos >= frames as f64 && !lp)
}

/// _format: (gain, downmix).
fn src_format(src: &Src, bus_mono: bool) -> (f64, bool) {
    let mono = src.channels() == 1;
    if mono && !bus_mono {
        return (UPMIX, false);
    }
    if !mono && bus_mono {
        return (1.0, true);
    }
    (1.0, false)
}

// ---------------------------------------------------------------- instances

enum Body {
    /// A slot's stand-in while its sound renders.
    Empty,
    /// [fade_from]: a stolen voice's declick starts at this pass frame (then
    /// at 0 in later passes); [faded]: frames of it done.
    /// [bend]: semitones on top of [rate] this block (a scatterer's pitch
    /// envelope moving its spawn).
    /// [armed]: not rendered yet (a stream's start hold applies).
    Voice {
        reader: Reader,
        rate: f64,
        gain: f64,
        lp: bool,
        pos: f64,
        pan: Option<(f64, f64)>,
        fade_from: Option<i64>,
        faded: i64,
        bend: f64,
        armed: bool,
    },
    /// A nested event: an instance from its instrument's pool, back there
    /// when the sound goes.
    Nested {
        event: Owned<Inst>,
        inst: &'static crate::model::Inst,
    },
    /// Its live spawns are the sounds it owns ([spawn_owner]) that haven't
    /// ended.
    Scatter {
        inst: &'static crate::model::Inst,
        spawned: i64,
        stopped: bool,
        env: Option<ScatEnv>,
    },
    /// An event instrument on a snapshot (Dart `_SnapshotSound`): [key]
    /// names its snapshot in the mixer once started; [at] the instance's
    /// 3D position change it last sent (Inst::spatial_gen).
    Snapshot {
        inst: &'static crate::model::Inst,
        key: i64,
        at: u64,
    },
}

/// A scatterer's pitch AHDSR (Dart `_Scatter.env` and its state): the
/// pitch it was played at, seconds since it started and into its release
/// (−1: not releasing), the release's starting level, and scatterer-time
/// frames to the next spawn (−1: not started).
#[derive(Clone, Copy)]
struct ScatEnv {
    m: &'static crate::model::Mod,
    prop: &'static Prop,
    s0: f64,
    age: f64,
    released: f64,
    from: f64,
    clock: f64,
}

impl ScatEnv {
    fn level(&self) -> f64 {
        if self.released < 0.0 {
            env_level(self.m, self.age)
        } else {
            self.from * (1.0 - self.released / self.m.release)
        }
    }

    /// Leaving its region: true when it stops now (no release).
    fn untrigger(&mut self) -> bool {
        if self.m.release > 0.0 {
            if self.released < 0.0 {
                self.from = self.level();
                self.released = 0.0;
            }
            return false;
        }
        true
    }
}

/// What an instance's snapshot instruments ask of the mixer's snapshots,
/// applied after the instance renders (in order).
pub enum SnapOp {
    Start(Owned<Snap>),
    Set { key: i64, guid: i32, value: f64 },
    Auto { key: i64, dist: f64, cone: f64 },
    Stop(i64),
}

/// Snapshot instances an instance's snapshot instruments can start: two
/// each, built with it.
struct SnapPool {
    inst: &'static crate::model::Inst,
    free: Vec<Owned<Snap>>,
}

const SNAP_POOL: usize = 2;
const SNAP_OPS: usize = 32;

struct Sound {
    /// The instance's count of sounds when it started (names a scatterer's
    /// spawns).
    serial: usize,
    owner: usize,
    cutoff: bool,
    ended: bool,
    bus: usize,
    delay: i64,
    body: Body,
    via: Via,
    /// Stopped by a polyphony limit (no longer counted), and the raw pass it
    /// last rendered in.
    stolen: bool,
    pass: u64,
}

const EMPTY: Sound = Sound {
    serial: 0,
    owner: 0,
    cutoff: false,
    ended: true,
    bus: 0,
    delay: 0,
    body: Body::Empty,
    via: NO_VIA,
    stolen: false,
    pass: 0,
};

/// The owner of a scatterer's spawns (placements and sheets own theirs by
/// address, which never has the top bit set).
fn spawn_owner(serial: usize) -> usize {
    (1 << (usize::BITS - 1)) | serial
}

struct Locked {
    reader: Reader,
    bus: usize,
    rate: f64,
    gain: f64,
    /// The start offset in source frames (property 9).
    seek: f64,
    /// It has rendered (a stream's start hold is over).
    started: bool,
}

/// A pitched instance's resampler, built with the instance (when its pitch
/// can move) and started at its first pitched pass.
struct Pitched {
    ratio: f64,
    pos: f64,
    count: i64,
    held: Vec<(i32, Vec<f32>)>,
    /// Buffers for [held] (each room for a raw pass and what is left over).
    spare: Vec<Vec<f32>>,
    main: Vec<f32>,
    sends: OutMap,
}

/// Instances of a nested event, built for one event instrument.
struct Pool {
    inst: &'static crate::model::Inst,
    free: Vec<Owned<Inst>>,
}

/// The most an instrument (and the multis it is picked from) raises a
/// nested event's pitch, in semitones: its pitch and pitch modulators.
fn inst_pitch(i: &crate::model::Inst) -> f64 {
    let mut b = i.pitch.abs();
    if let Some(p) = i.prop(1) {
        for m in &p.mods {
            b += m.min.abs().max(m.max.abs()) / 100.0 * 48.0;
        }
    }
    b
}

/// The most an event's own pitch modulators move it (semitones).
fn own_pitch(def: &Event) -> f64 {
    let mut b = 0.0;
    for p in &def.master.props {
        if p.index != 1 {
            continue;
        }
        for m in &p.mods {
            if m.kind == MOD_RANDOM {
                b += match &p.map {
                    Some(mp) => {
                        let (lo, hi) =
                            mp.y.iter()
                                .fold((f64::MAX, f64::MIN), |(a, b), &y| (a.min(y), b.max(y)));
                        (hi - lo).max(0.0)
                    }
                    None => m.min.abs().max(m.max.abs()),
                };
            }
        }
    }
    b
}

/// Counts the multis and scatterers (their playlists) in [i].
fn count_multis(i: &crate::model::Inst, n: &mut usize) {
    if i.kind == INST_MULTI || i.kind == INST_SCATTERER {
        *n += 1;
    }
    for (_, e) in &i.entries {
        count_multis(e, n);
    }
}

/// Calls [f] for every nested-event instrument [i] can play, with the
/// pitch it can add on the way and how many can play at once.
fn nested_insts(
    i: &'static crate::model::Inst,
    pitch: f64,
    poly: usize,
    f: &mut impl FnMut(&'static crate::model::Inst, f64, usize),
) {
    let pitch = pitch + inst_pitch(i);
    match i.kind {
        INST_EVENT => f(i, pitch, poly),
        INST_MULTI => {
            for (_, e) in &i.entries {
                nested_insts(e, pitch, poly, f);
            }
        }
        INST_SCATTERER => {
            let poly = if i.max_poly > 0 {
                i.max_poly as usize
            } else {
                SPAWN_POOL
            };
            for (_, e) in &i.entries {
                nested_insts(e, pitch, poly.min(MAX_SOUNDS), f);
            }
        }
        _ => {}
    }
}

const KEY_MAIN: i32 = -2;

/// A stolen instance plays on for one FMOD mix block, then is cut
/// (Dart `_stealDelay`).
const STEAL_DELAY: i64 = 1024;

/// The instruments a sound was played through (a multi, then its entry…),
/// by address, for their polyphony (Dart `_Sound.via`).
#[derive(Clone, Copy)]
struct Via {
    a: [usize; 4],
    n: usize,
}

const NO_VIA: Via = Via { a: [0; 4], n: 0 };

impl Via {
    fn with(mut self, inst: &crate::model::Inst) -> Via {
        if self.n < self.a.len() {
            self.a[self.n] = std::ptr::from_ref(inst) as usize;
            self.n += 1;
        }
        self
    }
    fn has(&self, inst: &crate::model::Inst) -> bool {
        let k = std::ptr::from_ref(inst) as usize;
        self.a[..self.n].contains(&k)
    }
}

pub struct Inst {
    def: &'static Event,
    rng: Rng,
    /// A voice line (a programmer instrument's sound).
    programmer: Option<SrcRef>,
    /// The start that made it (the player's handle).
    serial: i64,
    paused: bool,
    stopping: bool,
    done: bool,
    /// Cut by its event's polyphony.
    stolen: bool,
    releasing: bool,
    cursor: i64,
    /// Frames into the declick (negative: frames before it starts).
    stop_at: i64,
    /// Raw passes rendered.
    pass: u64,
    pending: Option<(&'static Trans, i64)>,
    values: Vec<f64>,
    slot: Vec<usize>,
    strips: Vec<Strip>,
    strip_guid: Vec<i32>,
    order: Vec<usize>,
    master: usize,
    input_bus: Option<Strip>,
    send_out: OutMap,
    voices: Vec<Sound>,
    /// Sounds started so far.
    sounds: usize,
    base_db: f64,
    pitch: f64,
    env: Option<&'static Mod>,
    env_map: Option<&'static PMap>,
    age: f64,
    released: f64,
    release_from: f64,
    pitched: Option<Box<Pitched>>,
    /// The resampler is running (Dart: `_pitched != null`).
    pitched_on: bool,
    async_inside: Vec<bool>,
    sheet_inside: Vec<bool>,
    locked: Vec<Option<Locked>>,
    playlists: Vec<(i32, i64)>,
    volume: f64,
    vol_prev: Option<f64>,
    programmer_started: bool,
    /// The relative position (azimuth, distance, cone angle), once set, and
    /// how many times it was set.
    spatial: Option<(f64, f64, f64)>,
    spatial_gen: u64,
    /// The most frames one render() is asked for, and one raw pass (more
    /// when its pitch can rise).
    outer: usize,
    cap: usize,
    /// The nested events it can start.
    nested: Vec<Pool>,
    /// The snapshots its snapshot instruments can start, and their asks
    /// this pass (its nested events' come up into it).
    snaps: Vec<SnapPool>,
    snap_out: Vec<SnapOp>,
    /// Effects the mixer doesn't have (reported when it starts).
    unsupported: Vec<&'static Fx>,
    /// A pass's send scratch, fade gains, and (as a nested event) the
    /// buffer its parent renders it into.
    scratch: Vec<f32>,
    gains: Vec<f32>,
    nest_buf: Vec<f32>,
}

/// The parameter values an instance's automation reads.
struct Vals<'a> {
    def: &'static Event,
    values: &'a [f64],
    slot: &'a [usize],
    cursor: i64,
}

impl Vals<'_> {
    fn slot_by_guid(&self, guid: i32) -> Option<usize> {
        if guid < 0 {
            return None;
        }
        self.def
            .params
            .iter()
            .position(|p| p.guid == guid)
            .map(|i| self.slot[i])
    }
    fn by_name(&self, name: i32) -> Option<usize> {
        if name < 0 {
            return None;
        }
        self.def.params.iter().rposition(|p| p.name == name)
    }
    fn input(&self, a: &Auto) -> f64 {
        if a.timeline {
            return self.cursor as f64;
        }
        if let Some(s) = self.slot_by_guid(a.guid) {
            return self.values[s];
        }
        if let Some(p) = self.by_name(a.name) {
            return self.values[self.slot[p]];
        }
        0.0
    }
    /// _automated; [xt] replaces the cursor for timeline automation.
    fn automated(&self, p: Option<&Prop>, xt: Option<f64>) -> Option<f64> {
        let p = p?;
        if p.autos.is_empty() {
            return None;
        }
        let mut r: Option<f64> = None;
        for a in &p.autos {
            let x = match (a.timeline, xt) {
                (true, Some(x)) => x,
                _ => self.input(a),
            };
            let v = mapped(p, curve_at(&a.curve, x));
            r = Some(match r {
                None => v,
                Some(r) => {
                    if p.ty == 1 {
                        r + v
                    } else if p.index == 4 {
                        r * v
                    } else {
                        v
                    }
                }
            });
        }
        r
    }
    fn holds(&self, guid: i32, lo: f64, hi: f64) -> bool {
        if guid < 0 {
            return true;
        }
        match self.slot_by_guid(guid) {
            None => false,
            Some(s) => {
                let v = self.values[s];
                v >= lo && v <= hi
            }
        }
    }
}

/// A start offset of [ms] into [src], in its frames: past the end wraps
/// (EventInstance `_seekFrames`).
fn seek_frames(src: &SrcRef, ms: f64) -> f64 {
    let frames = src.frames();
    if ms <= 0.0 || frames <= 0 {
        return 0.0;
    }
    dmod(ms * src.rate() as f64 / 1000.0, frames as f64)
}

fn ui_offset(p: &Prop, pct: f64) -> f64 {
    match &p.map {
        None => pct,
        Some(m) => {
            map_map(m, map_unmap(m, 0.0) + pct / 100.0 * map_span(m))
                - map_map(m, map_unmap(m, 0.0))
        }
    }
}

fn env_level(m: &Mod, mut t: f64) -> f64 {
    if t < m.attack {
        return m.initial + (m.peak - m.initial) * t / m.attack;
    }
    t -= m.attack;
    if t < m.hold {
        return m.peak;
    }
    t -= m.hold;
    if t < m.decay {
        return m.peak + (m.sustain - m.peak) * t / m.decay;
    }
    m.sustain
}

struct InstSink<'a, 'b> {
    vals: Vals<'a>,
    keys: &'static [(i32, i64, Prop)],
    strips: &'a mut Vec<Strip>,
    guids: &'a [i32],
    send_out: &'a mut OutMap,
    cx: &'a mut Cx<'b>,
    path: i32,
}

impl Sink for InstSink<'_, '_> {
    fn prop(&mut self, owner: i32, index: i64) -> Option<f64> {
        for k in self.keys {
            if k.0 == owner && k.1 == index {
                return self.vals.automated(Some(&k.2), None);
            }
        }
        None
    }
    fn send(&mut self, fx: &'static Fx, buf: &[f32], mono: bool) {
        if let Some(i) = self
            .guids
            .iter()
            .position(|&g| g == fx.return_bus && g >= 0)
        {
            self.strips[i].add(buf, buf.len() / 2, mono);
            return;
        }
        let key = if fx.return_path >= 0 {
            fx.return_path
        } else {
            fx.return_bus
        };
        let Some(o) = self.send_out.put(key, buf.len()) else {
            let (k, p) = (self.cx.s(key), self.cx.s(self.path));
            problem!(self.cx, "no room for send {} in {}", k, p);
            return;
        };
        let k = if mono { UPMIX } else { 1.0 };
        for i in 0..buf.len() {
            o[i] = (o[i] as f64 + buf[i] as f64 * k) as f32;
        }
    }
    fn sidechain(&mut self, _targets: &[i32], _buf: &[f32], _keys: &mut Keys) {
        let p = self.cx.s(self.path);
        problem!(self.cx, "sidechain inside an event: {}", p);
    }
    fn refused(&mut self, fx: &'static Fx) {
        let (l, p) = (self.cx.s(fx.label), self.cx.s(self.path));
        problem!(
            self.cx,
            "echo {} in {}: delay over the room it was built with",
            l,
            p
        );
    }
}

impl Inst {
    /// Builds an instance of [def] for render calls of up to [outer]
    /// frames, with everything it can use while it plays; [pitch]: the most
    /// a parent's instrument raises its pitch (semitones). Not on the
    /// render thread: the poster builds a start's instance, an instance its
    /// nested events'.
    pub fn build(b: &Build, def: &'static Event, outer: usize, pitch: f64) -> Inst {
        let np = def.params.len();
        let mut slot = vec![0usize; np];
        for (i, s) in slot.iter_mut().enumerate() {
            *s = def.params[..i]
                .iter()
                .position(|q| q.guid == def.params[i].guid)
                .unwrap_or(i);
        }
        let rise = pitch + own_pitch(def);
        let cap = if rise > 0.0 {
            (outer as f64 * dpow(2.0, rise / 12.0)).ceil() as usize + 4
        } else {
            outer
        };
        let mut unsupported = Vec::new();
        let mut strips: Vec<Strip> = Vec::new();
        let mut strip_guid: Vec<i32> = Vec::new();
        for bi in 0..def.nbuses() {
            let bus = def.bus(bi);
            let s = Strip::build(b, bus, cap, &def.keys, &mut unsupported);
            match strip_guid.iter().position(|&g| g == bus.guid) {
                Some(k) => strips[k] = s,
                None => {
                    strips.push(s);
                    strip_guid.push(bus.guid);
                }
            }
        }
        let master = strip_guid
            .iter()
            .position(|&g| g == def.master.guid)
            .unwrap_or(0);
        let order = (0..def.nbuses())
            .map(|bi| {
                strip_guid
                    .iter()
                    .position(|&g| g == def.bus(bi).guid)
                    .unwrap_or(master)
            })
            .collect();
        let input_bus = def
            .input_bus
            .as_ref()
            .map(|bus| Strip::build(b, bus, cap, &def.keys, &mut unsupported));
        // The nested events it can start, each instrument's pool built.
        let mut nested: Vec<Pool> = Vec::new();
        let mut snaps: Vec<SnapPool> = Vec::new();
        let mut multis = 0;
        {
            let mut add = |i: &'static crate::model::Inst, p: f64, n: usize| {
                let Some(d) = i.nested.as_deref() else { return };
                if d.snapshot {
                    if !snaps.iter().any(|q| std::ptr::eq(q.inst, i)) {
                        let free = (0..SNAP_POOL)
                            .map(|_| Owned::new(b.garbage, Snap::build(d)))
                            .collect();
                        snaps.push(SnapPool { inst: i, free });
                    }
                    return;
                }
                if nested.iter().any(|q| std::ptr::eq(q.inst, i)) {
                    return;
                }
                let free = (0..n)
                    .map(|_| Owned::new(b.garbage, Inst::build(b, d, cap, p)))
                    .collect();
                nested.push(Pool { inst: i, free });
            };
            let mut walk = |i: &'static crate::model::Inst| {
                nested_insts(i, 0.0, NESTED_POOL, &mut add);
                count_multis(i, &mut multis);
            };
            for p in &def.place {
                walk(&p.inst);
            }
            for pd in &def.params {
                for sh in &pd.sheets {
                    walk(&sh.inst);
                }
            }
        }
        // Its sends' keys, and its nested events' (theirs come up into it).
        let sends = (0..def.nbuses())
            .map(|bi| def.bus(bi))
            .chain(def.input_bus.iter())
            .flat_map(|bus| bus.fx.iter())
            .filter(|fx| fx.kind == FX_SEND)
            .count();
        let keys = sends
            + nested
                .iter()
                .map(|q| q.free.first().map_or(0, |c| c.send_out.e.len()))
                .sum::<usize>();
        let pitched = (rise > 0.0).then(|| {
            let room = (cap + 8) * 2;
            Box::new(Pitched {
                ratio: 1.0,
                pos: 0.0,
                count: 0,
                held: Vec::with_capacity(keys + 1),
                spare: (0..keys + 1).map(|_| Vec::with_capacity(room)).collect(),
                main: vec![0.0; cap * 2],
                sends: OutMap::with(keys, outer * 2),
            })
        });
        // Room for its snapshot asks and its nested events' (theirs come up).
        let nested_asks = nested
            .iter()
            .any(|p| p.free.first().is_some_and(|c| c.snap_out.capacity() > 0));
        let snap_room = if snaps.is_empty() && !nested_asks {
            0
        } else {
            SNAP_OPS
        };
        Inst {
            def,
            rng: Rng(0),
            programmer: None,
            serial: 0,
            paused: false,
            stopping: false,
            done: false,
            stolen: false,
            releasing: false,
            cursor: 0,
            stop_at: 0,
            pass: 0,
            pending: None,
            values: vec![0.0; np],
            slot,
            strips,
            strip_guid,
            order,
            master,
            input_bus,
            send_out: OutMap::with(keys, cap * 2),
            voices: Vec::with_capacity(MAX_SOUNDS),
            sounds: 0,
            base_db: 0.0,
            pitch: 0.0,
            env: None,
            env_map: None,
            age: 0.0,
            released: 0.0,
            release_from: 0.0,
            pitched,
            pitched_on: false,
            async_inside: vec![false; def.place.len()],
            sheet_inside: vec![false; def.nsheets],
            locked: (0..def.place.len()).map(|_| None).collect(),
            playlists: Vec::with_capacity(multis),
            volume: 1.0,
            vol_prev: None,
            programmer_started: false,
            spatial: None,
            spatial_gen: 0,
            outer,
            cap,
            nested,
            snap_out: Vec::with_capacity(snap_room),
            snaps,
            unsupported,
            scratch: vec![0.0; cap * 2],
            gains: vec![0.0; cap],
            nest_buf: vec![0.0; outer * 2],
        }
    }

    /// Starts it as new (Dart's EventInstance constructor), in the memory it
    /// was built with: a start's instance, or a nested event from its pool.
    fn init(&mut self, cx: &mut Cx, rng: Rng, programmer: Option<SrcRef>, seek: f64) {
        let def = self.def;
        self.clear_sounds();
        self.rng = rng;
        self.programmer = programmer;
        self.serial = 0;
        self.paused = false;
        self.stopping = false;
        self.done = false;
        self.stolen = false;
        self.releasing = false;
        self.cursor = dround(dmax(0.0, seek) * RATE_F);
        self.stop_at = 0;
        self.pass = 0;
        self.pending = None;
        self.values.fill(0.0);
        for i in 0..def.params.len() {
            let p = &def.params[i];
            self.values[self.slot[i]] = dclamp(p.def, p.min, p.max);
        }
        for fx in &self.unsupported {
            problem!(cx, "unsupported effect {}", cx.s(fx.label));
        }
        for s in self.strips.iter_mut().chain(self.input_bus.iter_mut()) {
            s.reset();
        }
        self.send_out.clear();
        self.sounds = 0;
        self.base_db = 0.0;
        self.pitch = 0.0;
        self.env = None;
        self.env_map = None;
        self.age = 0.0;
        self.released = 0.0;
        self.release_from = 0.0;
        self.pitched_on = false;
        self.async_inside.fill(false);
        self.sheet_inside.fill(false);
        self.locked.fill_with(|| None);
        self.playlists.clear();
        self.volume = 1.0;
        self.vol_prev = None;
        self.programmer_started = false;
        self.spatial = None;
        self.modulate(cx);
    }

    fn vals(&self) -> Vals<'_> {
        Vals {
            def: self.def,
            values: &self.values,
            slot: &self.slot,
            cursor: self.cursor,
        }
    }

    fn strip_of(&self, guid: i32) -> Option<usize> {
        if guid < 0 {
            return None;
        }
        self.strip_guid.iter().position(|&g| g == guid)
    }

    fn modulate(&mut self, cx: &mut Cx) {
        let def = self.def;
        for p in &def.master.props {
            for m in &p.mods {
                if p.index == 0 && m.kind == MOD_RANDOM {
                    self.base_db += self.rng.range(m.min, m.max);
                } else if p.index == 1 && m.kind == MOD_RANDOM {
                    let r = self.rng.range(m.min, m.max);
                    self.pitch += ui_offset(p, r);
                } else if p.index == 0 && m.kind == MOD_AHDSR {
                    self.env = Some(m);
                    self.env_map = p.map.as_ref();
                } else {
                    problem!(
                        cx,
                        "unsupported {} modulator on bus property {} in {}",
                        cx.s(m.type_str),
                        p.index,
                        cx.s(def.path)
                    );
                }
            }
        }
        let n = def.nbuses() + if def.input_bus.is_some() { 1 } else { 0 };
        for bi in 0..n {
            let b = if bi < def.nbuses() {
                def.bus(bi)
            } else {
                def.input_bus.as_ref().unwrap()
            };
            for fx in &b.fx {
                for p in &fx.props {
                    let k = p.index - 1000;
                    if p.mods.is_empty() || k < 0 || k >= fx.params.len() as i64 {
                        continue;
                    }
                    let stored = &fx.params[k as usize];
                    if !stored.has_num {
                        continue;
                    }
                    let mut ui = match &p.map {
                        Some(m) => map_unmap(m, stored.value),
                        None => stored.value,
                    };
                    for m in &p.mods {
                        if m.kind != MOD_RANDOM {
                            problem!(
                                cx,
                                "unsupported {} modulator on an effect in {}",
                                cx.s(m.type_str),
                                cx.s(def.path)
                            );
                            continue;
                        }
                        let span = p.map.as_ref().map_or(1.0, map_span);
                        ui += self.rng.range(m.min, m.max) / 100.0 * span;
                    }
                    let v = mapped(p, ui);
                    let strip = match self.strip_of(b.guid) {
                        Some(i) => Some(&mut self.strips[i]),
                        None => self.input_bus.as_mut(),
                    };
                    if let Some(d) = strip.and_then(|s| s.effect(fx.guid)) {
                        d.set(k as usize, v);
                    }
                }
            }
        }
    }

    fn param_by_name(&self, name: i32) -> Option<usize> {
        self.vals().by_name(name)
    }

    pub fn set_param(&mut self, name: i32, value: f64) -> bool {
        match self.param_by_name(name) {
            None => false,
            Some(p) => {
                let d = &self.def.params[p];
                self.values[self.slot[p]] = dclamp(value, d.min, d.max);
                true
            }
        }
    }

    /// FMOD Studio's 3D attributes as the relative position (mcsm_audio
    /// `EventInstance.setSpatial`): automatic distance parameters, PAN
    /// DSPs, nested events.
    pub fn set_spatial(&mut self, azimuth: f64, distance: f64, cone: f64) {
        self.spatial = Some((azimuth, distance, cone));
        self.spatial_gen += 1;
        for (i, p) in self.def.params.iter().enumerate() {
            if p.kind == 1 {
                self.values[self.slot[i]] = dclamp(distance, p.min, p.max);
            } else if p.kind == 2 {
                self.values[self.slot[i]] = dclamp(cone, p.min, p.max);
            }
        }
        for &o in &self.order {
            self.strips[o].set_spatial(azimuth, distance);
        }
        if let Some(ib) = self.input_bus.as_mut() {
            ib.set_spatial(azimuth, distance);
        }
        for v in self.voices.iter_mut() {
            if let Body::Nested { event, .. } = &mut v.body {
                event.set_spatial(azimuth, distance, cone);
            }
        }
    }

    fn set_param_guid(&mut self, guid: i32, value: f64) {
        if let Some(i) = self.def.params.iter().position(|p| p.guid == guid) {
            let d = &self.def.params[i];
            self.values[self.slot[i]] = dclamp(value, d.min, d.max);
        }
    }

    pub fn stop(&mut self, fade: bool) {
        if self.stopping || self.done || self.releasing {
            return;
        }
        if let Some(env) = self.env {
            if fade && env.release > 0.0 {
                self.release_from = env_level(env, self.age);
                self.released = 0.0;
                self.releasing = true;
                return;
            }
        }
        self.stopping = true;
        self.stop_at = 0;
    }

    /// Stopped by a newer instance past its event's polyphony: one mix block
    /// later it is cut with the declick (Dart `steal`).
    fn steal(&mut self) {
        if self.done || self.stolen {
            return;
        }
        self.stolen = true;
        if self.stopping {
            return;
        }
        self.stopping = true;
        self.stop_at = -STEAL_DELAY;
    }

    fn env_gain(&self, dt: f64) -> f64 {
        let Some(m) = self.env else { return 1.0 };
        let ui = if !self.releasing {
            env_level(m, self.age + dt)
        } else {
            let r = self.released;
            if r + dt >= m.release {
                m.initial
            } else {
                self.release_from + (m.initial - self.release_from) * (r + dt) / m.release
            }
        };
        db_gain(match self.env_map {
            Some(mp) => map_map(mp, ui),
            None => ui,
        })
    }

    /// The channel's length minus its position as FMOD reports it, one mix
    /// block behind the game's start (engine.dart `_left`, `fmodStartLag`).
    fn left(&self) -> f64 {
        self.programmer_left()
            .unwrap_or((self.def.tl_length - self.cursor) as f64 / RATE_F)
            + 1024.0 / 48000.0
    }

    /// programmerLeft.
    fn programmer_left(&self) -> Option<f64> {
        let prog = self.programmer.as_ref()?;
        let (frames, rate) = (prog.frames(), prog.rate());
        for v in &self.voices {
            if let Body::Voice { reader, pos, .. } = &v.body {
                if SrcRef::ptr_eq(&reader.src, prog) {
                    return Some(dmax(0.0, frames as f64 - *pos) / rate as f64);
                }
            }
        }
        Some(if self.programmer_started {
            0.0
        } else {
            frames as f64 / rate as f64
        })
    }

    fn finish(&mut self) {
        self.done = true;
        self.clear_sounds();
    }

    /// A sound that goes: a nested event's instance back to its pool (its
    /// own sounds let go), anything else to the collector.
    fn release(&mut self, s: Sound) {
        if let Body::Snapshot { key, .. } = s.body {
            if key >= 0 {
                self.snap_ask(SnapOp::Stop(key));
            }
        }
        if let Body::Nested { mut event, inst } = s.body {
            event.clear_sounds();
            self.snap_up(&mut event);
            event.programmer = None;
            event.locked.fill_with(|| None);
            if let Some(p) = self.nested.iter_mut().find(|p| std::ptr::eq(p.inst, inst)) {
                if p.free.len() < p.free.capacity() {
                    p.free.push(event);
                }
            }
        }
    }

    fn clear_sounds(&mut self) {
        while let Some(s) = self.voices.pop() {
            self.release(s);
        }
    }

    /// Removes the ended sounds (in order).
    fn sweep(&mut self) {
        let mut k = 0;
        while k < self.voices.len() {
            if self.voices[k].ended {
                let s = self.voices.remove(k);
                self.release(s);
            } else {
                k += 1;
            }
        }
    }

    /// Starts sound [body]; refused (a problem) when the instance plays its
    /// most sounds already.
    #[allow(clippy::too_many_arguments)]
    fn add_sound(
        &mut self,
        cx: &mut Cx,
        owner: usize,
        cutoff: bool,
        bus: usize,
        delay: i64,
        body: Body,
        via: Via,
    ) {
        if self.voices.len() == self.voices.capacity() {
            problem!(
                cx,
                "more than {} sounds at once in {}: one refused",
                MAX_SOUNDS,
                cx.s(self.def.path)
            );
            self.release(Sound { body, ..EMPTY });
            return;
        }
        self.sounds += 1;
        self.voices.push(Sound {
            serial: self.sounds,
            owner,
            cutoff,
            ended: false,
            bus,
            delay,
            body,
            via,
            stolen: false,
            pass: 0,
        });
    }

    /// Stops sound [k] for a polyphony limit at block frame [at] (Dart
    /// `_Sound.steal`): a voice fades out (one not started yet never
    /// sounds), a nested event stops at once, a scatterer stops spawning.
    fn steal_sound(&mut self, k: usize, at: i64) {
        let pass = self.pass;
        let s = &mut self.voices[k];
        s.stolen = true;
        let rendered = s.pass == pass;
        match &mut s.body {
            Body::Voice {
                reader, fade_from, ..
            } => {
                if s.delay > at || !reader.src.ready() {
                    s.ended = true;
                } else {
                    *fade_from = Some(if rendered { 0 } else { at });
                }
            }
            Body::Nested { event, .. } => event.stop(false),
            Body::Scatter { stopped, .. } => *stopped = true,
            Body::Empty | Body::Snapshot { .. } => s.ended = true,
        }
    }

    /// FMOD's instrument polyphony per event instance (Dart `_admit`):
    /// false when [inst] may not play now.
    fn admit(&mut self, cx: &mut Cx, inst: &'static crate::model::Inst, at: i64) -> bool {
        let mut oldest = None;
        let mut live = 0;
        for (k, v) in self.voices.iter().enumerate() {
            if v.ended || v.stolen || !v.via.has(inst) {
                continue;
            }
            if oldest.is_none() {
                oldest = Some(k);
            }
            live += 1;
        }
        if live < inst.poly {
            return true;
        }
        match inst.poly_behavior {
            0 => false,
            2 => {
                if let Some(k) = oldest {
                    self.steal_sound(k, at);
                }
                true
            }
            b => {
                problem!(
                    cx,
                    "unsupported polyphony behaviour {} in {}",
                    b,
                    cx.s(self.def.path)
                );
                true
            }
        }
    }

    fn cut(&mut self, owner: usize) {
        for s in self.voices.iter_mut() {
            if s.owner != owner {
                continue;
            }
            let cutoff = s.cutoff;
            match &mut s.body {
                Body::Nested { event, .. } => {
                    if cutoff {
                        event.stop(true);
                    }
                }
                Body::Scatter { stopped, env, .. } => {
                    if env.as_mut().is_none_or(|e| e.untrigger()) {
                        *stopped = true;
                    }
                }
                Body::Voice { .. } | Body::Snapshot { .. } => {
                    if cutoff {
                        s.ended = true;
                    }
                }
                Body::Empty => {}
            }
        }
        self.sweep();
    }

    fn modulation(&mut self, cx: &mut Cx, inst: &'static crate::model::Inst, index: i64) -> f64 {
        let Some(p) = inst.prop(index) else {
            return 0.0;
        };
        let mut sum = 0.0;
        for m in &p.mods {
            if m.kind == MOD_AHDSR && index == 1 && inst.kind == INST_SCATTERER {
                continue; // render_scatter_env plays it
            }
            if m.kind != MOD_RANDOM {
                problem!(
                    cx,
                    "unsupported modulator {} in {}",
                    cx.s(m.type_str),
                    cx.s(self.def.path)
                );
                continue;
            }
            let u = self.rng.range(m.min, m.max);
            sum += if index == 0 { u } else { u / 100.0 * 48.0 };
        }
        sum
    }

    /// The start offset (property 9) of [inst] in ms (EventInstance
    /// `_startOffset`).
    fn start_offset(&mut self, cx: &mut Cx, inst: &'static crate::model::Inst) -> f64 {
        let base = inst.seek;
        let Some(p) = inst.prop(9) else { return base };
        if p.mods.is_empty() {
            return base;
        }
        let mut ui = match &p.map {
            Some(m) => map_unmap(m, base),
            None => base,
        };
        for m in &p.mods {
            if m.kind != MOD_RANDOM {
                problem!(
                    cx,
                    "unsupported modulator {} in {}",
                    cx.s(m.type_str),
                    cx.s(self.def.path)
                );
                continue;
            }
            ui += self.rng.range(m.min, m.max) / 100.0 * p.map.as_ref().map_or(1.0, map_span);
        }
        match &p.map {
            Some(m) => map_map(m, ui),
            None => dmax(0.0, ui),
        }
    }

    fn pick(&mut self, multi: &'static crate::model::Inst) -> Option<&'static crate::model::Inst> {
        let n = multi.entries.len();
        if n == 0 {
            return None;
        }
        let pl = self.playlists.iter().position(|p| p.0 == multi.guid);
        let last = pl.map(|i| self.playlists[i].1);
        let in_pool = |i: usize| n == 1 || Some(i as i64) != last;
        let pick = if multi.play_mode == 2 {
            let mut total = 0.0;
            let mut pool_last = 0;
            for i in 0..n {
                if in_pool(i) {
                    total += multi.entries[i].0;
                    pool_last = i;
                }
            }
            let mut r = self.rng.next() * total;
            let mut pk = pool_last;
            for i in 0..n {
                if !in_pool(i) {
                    continue;
                }
                r -= multi.entries[i].0;
                if r < 0.0 {
                    pk = i;
                    break;
                }
            }
            pk
        } else {
            match last {
                None => 0,
                Some(l) => ((l + 1) % n as i64) as usize,
            }
        };
        match pl {
            Some(i) => self.playlists[i].1 = pick as i64,
            None => self.playlists.push((multi.guid, pick as i64)),
        }
        Some(&multi.entries[pick].1)
    }

    fn trigger(
        &mut self,
        cx: &mut Cx,
        inst: &'static crate::model::Inst,
        mut at: i64,
        owner: usize,
    ) {
        if inst.chance < 100.0 && self.rng.next() * 100.0 >= inst.chance {
            return;
        }
        if inst.delay_max > 0.0 || inst.delay_min > 0.0 {
            let ms = self.rng.range(inst.delay_min, inst.delay_max);
            at += dround(ms * RATE_F / 1000.0);
        }
        let bus = self.strip_of(inst.output_bus).unwrap_or(self.master);
        self.play(
            cx,
            inst,
            at,
            owner,
            bus,
            inst.flags & 1 != 0,
            0.0,
            0.0,
            None,
            false,
            0.0,
            NO_VIA,
        );
    }

    #[allow(clippy::too_many_arguments)]
    fn play(
        &mut self,
        cx: &mut Cx,
        inst: &'static crate::model::Inst,
        at: i64,
        owner: usize,
        bus: usize,
        cutoff: bool,
        mut volume: f64,
        mut pitch: f64,
        pan: Option<(f64, f64)>,
        lp: bool,
        mut seek_ms: f64,
        via: Via,
    ) {
        if inst.poly > 0 && !self.admit(cx, inst, at) {
            return;
        }
        let via = via.with(inst);
        volume += inst.volume + self.modulation(cx, inst, 0);
        pitch += inst.pitch + self.modulation(cx, inst, 1);
        seek_ms += self.start_offset(cx, inst);
        let lp = lp || inst.loop_count == -1;
        match inst.kind {
            INST_MULTI => {
                if let Some(e) = self.pick(inst) {
                    self.play(
                        cx, e, at, owner, bus, cutoff, volume, pitch, pan, lp, seek_ms, via,
                    );
                }
                return;
            }
            INST_SCATTERER => {
                let mut env = None;
                if let Some(pp) = inst.prop(1) {
                    for m in &pp.mods {
                        if m.kind == MOD_AHDSR {
                            env = Some(ScatEnv {
                                m,
                                prop: pp,
                                s0: pitch,
                                age: 0.0,
                                released: -1.0,
                                from: 0.0,
                                clock: -1.0,
                            });
                        }
                    }
                }
                self.add_sound(
                    cx,
                    owner,
                    false,
                    bus,
                    at,
                    Body::Scatter {
                        inst,
                        spawned: 0,
                        stopped: false,
                        env,
                    },
                    via,
                );
                return;
            }
            INST_EVENT => {
                let Some(nd) = inst.nested.as_deref() else {
                    return;
                };
                if nd.snapshot {
                    self.add_sound(
                        cx,
                        owner,
                        cutoff,
                        bus,
                        at,
                        Body::Snapshot {
                            inst,
                            key: -1,
                            at: 0,
                        },
                        via,
                    );
                    return;
                }
                let rng = Rng::new(dfloor(self.rng.next() * 4294967296.0));
                let child = self
                    .nested
                    .iter_mut()
                    .find(|p| std::ptr::eq(p.inst, inst))
                    .and_then(|p| p.free.pop());
                let Some(mut child) = child else {
                    problem!(
                        cx,
                        "nested event pool of {} empty: one refused",
                        cx.s(self.def.path)
                    );
                    return;
                };
                child.init(cx, rng, None, 0.0);
                child.volume = db_gain(volume);
                child.pitch += pitch;
                for st in &inst.stubs {
                    child.set_param_guid(st.guid, st.initial);
                }
                if let Some((a, d, c)) = self.spatial {
                    child.set_spatial(a, d, c);
                }
                self.add_sound(
                    cx,
                    owner,
                    cutoff,
                    bus,
                    at,
                    Body::Nested { event: child, inst },
                    via,
                );
                return;
            }
            INST_SINGLE | INST_PROGRAMMER => {}
            _ => {
                problem!(
                    cx,
                    "unsupported instrument {} in {}",
                    cx.s(inst.kind_str),
                    cx.s(self.def.path)
                );
                return;
            }
        }
        let src = if inst.kind == INST_PROGRAMMER {
            let Some(prog) = &self.programmer else { return };
            self.programmer_started = true;
            prog.clone()
        } else {
            if inst.wave < 0 {
                return;
            }
            match sample(cx, inst.wave) {
                Some(s) => s,
                None => return,
            }
        };
        let rate = src.rate() as f64 / RATE_F * dpow(2.0, pitch / 12.0);
        let pos = seek_frames(&src, seek_ms);
        let body = Body::Voice {
            reader: Reader::new(src),
            rate,
            gain: db_gain(volume),
            lp,
            pos,
            pan,
            fade_from: None,
            faded: 0,
            bend: 0.0,
            armed: true,
        };
        self.add_sound(cx, owner, cutoff, bus, at, body, via);
    }

    fn position(&mut self, inst: &crate::model::Inst) -> Option<(f64, f64)> {
        let ps = [inst.prop(5), inst.prop(6), inst.prop(7)];
        if ps.iter().all(|p| p.is_none()) && inst.offset3d == 0.0 {
            return None;
        }
        let mut draws = [0.0; 3];
        for k in 0..3 {
            let mut pct = 0.0;
            if let Some(p) = ps[k] {
                for m in &p.mods {
                    if m.kind == MOD_RANDOM {
                        pct += self.rng.range(m.min, m.max);
                    }
                }
            }
            draws[k] = pct / 100.0;
        }
        let dir = draws[0] * 360.0;
        let dist = inst.offset3d * (1.0 + draws[2]);
        let mut a = dmod(dir, 360.0);
        if a > 180.0 {
            a -= 360.0;
        }
        let p = (if a.abs() <= 90.0 {
            a
        } else if a > 0.0 {
            180.0 - a
        } else {
            -180.0 - a
        }) / 90.0;
        let g = 0.5
            * (if dist <= 1.0 {
                1.0
            } else {
                1.0 / dmin(dist, 20.0)
            });
        let th = (p + 1.0) * PI / 4.0;
        Some((cos(th) * g, sin(th) * g))
    }

    /// A scatterer's spawn, owned by [owner] (its live spawns are the
    /// owner's sounds that haven't ended).
    fn spawn(
        &mut self,
        cx: &mut Cx,
        sc_inst: &'static crate::model::Inst,
        owner: usize,
        sc_bus: usize,
        at: i64,
    ) {
        let Some(e) = self.pick(sc_inst) else { return };
        let vol = sc_inst.volume + self.modulation(cx, sc_inst, 0);
        let pit = sc_inst.pitch + self.modulation(cx, sc_inst, 1);
        let pan = self.position(e);
        self.play(
            cx, e, at, owner, sc_bus, false, vol, pit, pan, false, 0.0, NO_VIA,
        );
    }

    // --- sounds ------------------------------------------------------------

    /// Renders sound [s] (taken out of its slot): false once it has ended.
    fn render_sound(&mut self, cx: &mut Cx, s: &mut Sound, frames: i64) -> bool {
        if s.ended {
            return false;
        }
        match s.body {
            Body::Empty => false,
            Body::Voice { .. } => self.render_voice(cx, s, frames),
            Body::Nested { .. } => self.render_nested(cx, s, frames),
            Body::Snapshot { .. } => self.render_snapshot(cx, s, frames),
            Body::Scatter { env: Some(_), .. } => self.render_scatter_env(cx, s, frames),
            Body::Scatter {
                inst,
                spawned,
                stopped,
                env: None,
            } => {
                // The scatterer spawns into this instance while it renders.
                let owner = spawn_owner(s.serial);
                let (mut spawned, mut delay) = (spawned, s.delay);
                let mut stop = stopped;
                let mut alive = !stop;
                if alive {
                    while delay < frames {
                        if inst.spawn_count > 0 && spawned >= inst.spawn_count {
                            stop = true;
                            alive = false;
                            break;
                        }
                        let mut live = self
                            .voices
                            .iter()
                            .filter(|v| v.owner == owner && !v.ended && !v.stolen)
                            .count() as i64;
                        let max = inst.max_poly;
                        if max > 0 && live >= max && inst.spawn_behavior == 2 {
                            // The oldest live spawn is stopped (Dart: O).
                            if let Some(k) = self
                                .voices
                                .iter()
                                .position(|v| v.owner == owner && !v.ended && !v.stolen)
                            {
                                self.steal_sound(k, delay);
                                live -= 1;
                            }
                        }
                        if max <= 0 || live < max {
                            spawned += 1;
                            self.spawn(cx, inst, owner, s.bus, delay);
                        }
                        let sec = self.rng.range(inst.spawn_min, inst.spawn_max);
                        delay += dround(sec * RATE_F).max(1);
                    }
                    if alive {
                        delay -= frames;
                    }
                }
                s.delay = delay;
                s.body = Body::Scatter {
                    inst,
                    spawned,
                    stopped: stop,
                    env: None,
                };
                alive
            }
        }
    }

    /// A snapshot ask (dropped, with a problem later, when full: the pool
    /// is sized for S1's few snapshot instruments).
    fn snap_ask(&mut self, op: SnapOp) {
        if self.snap_out.len() < self.snap_out.capacity() {
            self.snap_out.push(op);
        }
    }

    /// A nested event's snapshot asks, up into this instance's.
    fn snap_up(&mut self, event: &mut Inst) {
        let mut out = std::mem::take(&mut event.snap_out);
        for op in out.drain(..) {
            self.snap_ask(op);
        }
        event.snap_out = out;
    }

    /// An event instrument on a snapshot (Dart `_SnapshotSound.render`).
    fn render_snapshot(&mut self, cx: &mut Cx, s: &mut Sound, frames: i64) -> bool {
        if s.delay >= frames {
            s.delay -= frames;
            return true;
        }
        s.delay = 0;
        let Body::Snapshot { inst, key, at } = &mut s.body else {
            unreachable!()
        };
        let inst: &'static crate::model::Inst = inst;
        if *key < 0 {
            let snap = self
                .snaps
                .iter_mut()
                .find(|p| std::ptr::eq(p.inst, inst))
                .and_then(|p| p.free.pop());
            let Some(mut snap) = snap else {
                problem!(
                    cx,
                    "snapshot instrument pool of {} empty: one refused",
                    cx.s(self.def.path)
                );
                return false;
            };
            *cx.snap_key += 1;
            *key = *cx.snap_key;
            snap.key = *key;
            snap.scale = inst.snap_intensity / 100.0;
            for st in &inst.stubs {
                snap.set_guid(st.guid, st.initial);
            }
            if let Some((_, d, c)) = self.spatial {
                snap.set_auto(d, c);
            }
            *at = self.spatial_gen;
            let k = *key;
            self.snap_ask(SnapOp::Start(snap));
            self.snap_stubs(inst, k);
            return true;
        }
        let k = *key;
        if let Some((_, d, c)) = self.spatial {
            if *at != self.spatial_gen {
                *at = self.spatial_gen;
                self.snap_ask(SnapOp::Auto {
                    key: k,
                    dist: d,
                    cone: c,
                });
            }
        }
        self.snap_stubs(inst, k);
        true
    }

    /// The stubs' automation onto snapshot [key].
    fn snap_stubs(&mut self, inst: &'static crate::model::Inst, key: i64) {
        for st in &inst.stubs {
            if let Some(v) = self.vals().automated(inst.prop(st.index), None) {
                self.snap_ask(SnapOp::Set {
                    key,
                    guid: st.guid,
                    value: v,
                });
            }
        }
    }

    /// A scatterer with a pitch AHDSR (Dart `_Scatter._renderEnv`).
    fn render_scatter_env(&mut self, cx: &mut Cx, s: &mut Sound, frames: i64) -> bool {
        let Body::Scatter {
            inst,
            mut spawned,
            stopped,
            env: Some(mut e),
        } = s.body
        else {
            unreachable!()
        };
        if stopped {
            return false;
        }
        let owner = spawn_owner(s.serial);
        let stop = |s: &mut Sound, spawned: i64, e: ScatEnv| {
            s.body = Body::Scatter {
                inst,
                spawned,
                stopped: true,
                env: Some(e),
            };
            false
        };
        if e.released >= 0.0 && e.released >= e.m.release {
            return stop(s, spawned, e);
        }
        let p = e.prop;
        let mut st = e.s0 + ui_offset(p, e.level());
        if let Some(m) = &p.map {
            if !m.y.is_empty() {
                st = dclamp(st, m.y[0], m.y[m.y.len() - 1]);
            }
        }
        let bend = st - e.s0;
        let rate = dpow(2.0, st / 12.0);
        if s.delay >= frames && e.clock < 0.0 {
            s.delay -= frames;
            return true;
        }
        let mut c = if e.clock < 0.0 {
            s.delay as f64 * rate
        } else {
            e.clock
        };
        let avail = frames as f64 * rate;
        while c < avail {
            if inst.spawn_count > 0 && spawned >= inst.spawn_count {
                return stop(s, spawned, e);
            }
            let at = dfloor(c / rate);
            let mut live = self
                .voices
                .iter()
                .filter(|v| v.owner == owner && !v.ended && !v.stolen)
                .count() as i64;
            let max = inst.max_poly;
            if max > 0 && live >= max && inst.spawn_behavior == 2 {
                if let Some(k) = self
                    .voices
                    .iter()
                    .position(|v| v.owner == owner && !v.ended && !v.stolen)
                {
                    self.steal_sound(k, at);
                    live -= 1;
                }
            }
            if max <= 0 || live < max {
                spawned += 1;
                self.spawn(cx, inst, owner, s.bus, at);
            }
            let sec = self.rng.range(inst.spawn_min, inst.spawn_max);
            c += dround(sec * RATE_F).max(1) as f64;
        }
        e.clock = c - avail;
        for v in self.voices.iter_mut() {
            if v.owner == owner && !v.ended {
                if let Body::Voice { bend: b, .. } = &mut v.body {
                    *b = bend;
                }
            }
        }
        if e.released < 0.0 {
            e.age += frames as f64 / RATE_F;
        } else {
            e.released += frames as f64 / RATE_F;
        }
        s.body = Body::Scatter {
            inst,
            spawned,
            stopped: false,
            env: Some(e),
        };
        true
    }

    fn render_voice(&mut self, cx: &mut Cx, s: &mut Sound, frames: i64) -> bool {
        let bus = s.bus;
        let Sound { delay, body, .. } = s;
        let Body::Voice {
            reader,
            rate,
            gain,
            lp,
            pos,
            pan,
            fade_from,
            faded,
            bend,
            armed,
        } = body
        else {
            unreachable!()
        };
        if !reader.src.ready()
            || (*armed && !stream_ready_at(cx.sh, reader, dfloor(dmax(*pos, 0.0))))
        {
            *delay = (*delay - frames).max(0);
            return true;
        }
        *armed = false;
        let src = &reader.src;
        let at = *delay;
        *delay = 0;
        if at >= frames {
            *delay = at - frames;
            return true;
        }
        let r = if *bend == 0.0 {
            *rate
        } else {
            *rate * dpow(2.0, *bend / 12.0)
        };
        let bus_mono = self.strips[bus].mono;
        let (mut k, down) = src_format(src, bus_mono);
        let (mut gl, mut gr) = (1.0, 1.0);
        if let Some((l, r)) = *pan {
            if bus_mono {
                k *= (l * l + r * r).sqrt();
            } else {
                let sc = if src.channels() == 1 { 1.0 } else { SQRT2 };
                k = 1.0;
                gl = l * sc;
                gr = r * sc;
            }
        }
        let mut p = *pos;
        if let Some(from) = *fade_from {
            // A stolen voice: full gain up to the fade, then 64 frames down
            // to silence (Dart `_Voice.render`).
            let f0 = at.max(from);
            if f0 > at {
                let more = reader_add(
                    cx.sh,
                    &mut *cx.chunk,
                    reader,
                    &mut self.strips[bus].input,
                    at,
                    f0 - at,
                    &mut p,
                    r,
                    *gain * k,
                    *gain * k,
                    None,
                    *lp,
                    down,
                    gl,
                    gr,
                );
                if !more {
                    return false;
                }
            }
            let n = (frames - f0).min(64 - *faded);
            let g0 = *gain * k * (1.0 - *faded as f64 / 64.0);
            let g1 = *gain * k * (1.0 - (*faded + n) as f64 / 64.0);
            let more = reader_add(
                cx.sh,
                &mut *cx.chunk,
                reader,
                &mut self.strips[bus].input,
                f0,
                n,
                &mut p,
                r,
                g0,
                g1,
                None,
                *lp,
                down,
                gl,
                gr,
            );
            *faded += n;
            *fade_from = Some(0);
            if !more || *faded >= 64 {
                return false;
            }
            *pos = p;
            return true;
        }
        let more = reader_add(
            cx.sh,
            &mut *cx.chunk,
            reader,
            &mut self.strips[bus].input,
            at,
            frames - at,
            &mut p,
            r,
            *gain * k,
            *gain * k,
            None,
            *lp,
            down,
            gl,
            gr,
        );
        if !more {
            return false;
        }
        *pos = p;
        true
    }

    fn render_nested(&mut self, cx: &mut Cx, s: &mut Sound, frames: i64) -> bool {
        let bus = s.bus;
        if s.delay >= frames {
            s.delay -= frames;
            return true;
        }
        let at = s.delay;
        s.delay = 0;
        let Body::Nested { event, inst } = &mut s.body else {
            unreachable!()
        };
        for st in &inst.stubs {
            if let Some(v) = self.vals().automated(inst.prop(st.index), None) {
                event.set_param_guid(st.guid, v);
            }
        }
        let n = (frames - at) as usize;
        let mut whole = std::mem::take(&mut event.nest_buf);
        if whole.len() < n * 2 {
            problem!(
                cx,
                "nested event pass of {} frames in {}: over its room",
                n,
                cx.s(self.def.path)
            );
            event.nest_buf = whole;
            return true;
        }
        let buf = &mut whole[..n * 2];
        buf.fill(0.0);
        event.render(cx, buf, n as i64);
        if !event.snap_out.is_empty() {
            let mut out = std::mem::take(&mut event.snap_out);
            for op in out.drain(..) {
                if self.snap_out.len() < self.snap_out.capacity() {
                    self.snap_out.push(op);
                }
            }
            event.snap_out = out;
        }
        let at = at as usize;
        let strip = &mut self.strips[bus];
        let input = &mut strip.input;
        if strip.mono {
            for f in 0..n {
                let m = (buf[f * 2] as f64 + buf[f * 2 + 1] as f64) * UPMIX;
                input[(at + f) * 2] = (input[(at + f) * 2] as f64 + m) as f32;
                input[(at + f) * 2 + 1] = (input[(at + f) * 2 + 1] as f64 + m) as f32;
            }
        } else {
            for f in 0..n * 2 {
                input[at * 2 + f] = (input[at * 2 + f] as f64 + buf[f] as f64) as f32;
            }
        }
        event.nest_buf = whole;
        for (key, val) in event.send_out.iter() {
            let Some(o) = self.send_out.put(key, frames as usize * 2) else {
                problem!(
                    cx,
                    "no room for send {} in {}",
                    cx.s(key),
                    cx.s(self.def.path)
                );
                continue;
            };
            for f in 0..val.len() {
                o[at * 2 + f] = (o[at * 2 + f] as f64 + val[f] as f64) as f32;
            }
        }
        !event.done
    }

    // --- the timeline ----------------------------------------------------

    fn lock(&mut self, cx: &mut Cx, p: &'static Placement) -> Option<Locked> {
        let inst = &p.inst;
        if inst.kind != INST_SINGLE {
            problem!(
                cx,
                "unsupported timelocked {} in {}",
                cx.s(inst.kind_str),
                cx.s(self.def.path)
            );
            return None;
        }
        if inst.wave < 0 {
            return None;
        }
        let src = sample(cx, inst.wave)?;
        let pitch = inst.pitch + self.modulation(cx, inst, 1);
        let volume = self
            .vals()
            .automated(inst.prop(0), None)
            .unwrap_or(inst.volume);
        let bus = self.strip_of(inst.output_bus).unwrap_or(self.master);
        let rate = src.rate() as f64 / RATE_F * dpow(2.0, pitch / 12.0);
        let reader = Reader::new(src);
        let gain = db_gain(volume + self.modulation(cx, inst, 0));
        let seek = seek_frames(&reader.src, self.start_offset(cx, inst));
        Some(Locked {
            reader,
            bus,
            rate,
            gain,
            seek,
            started: false,
        })
    }

    fn grid(&self, t: &Trans, x: f64) -> i64 {
        let d = self.def;
        let dflt = Tempo {
            position: 0,
            tempo: 120.0,
            beats_per_bar: 4,
            beat_unit: 4,
        };
        let m = d
            .tempo
            .iter()
            .rev()
            .find(|m| m.position as f64 <= x)
            .unwrap_or(if d.tempo.is_empty() {
                &dflt
            } else {
                &d.tempo[0]
            });
        let quarter = 60.0 / m.tempo * RATE_F;
        let unit = match t.unit {
            1 => quarter * 4.0 / m.beat_unit as f64 * m.beats_per_bar as f64,
            2 => quarter / 2.0,
            _ => quarter,
        };
        let step = unit * t.multiplier.max(1) as f64;
        let k = dceil((x - m.position as f64) / step - 1e-9);
        dround(m.position as f64 + k as f64 * step)
    }

    fn evaluate_regions(&mut self) {
        let c = self.cursor;
        if let Some((t, _)) = self.pending {
            if !self.vals().holds(t.cond, t.cond_min, t.cond_max) {
                self.pending = None;
            }
        }
        if self.pending.is_some() {
            return;
        }
        let d = self.def;
        for t in &d.trans {
            if t.is_loop || t.is_marker {
                continue;
            }
            if c < t.start || c >= t.end {
                continue;
            }
            if !self.vals().holds(t.cond, t.cond_min, t.cond_max) {
                continue;
            }
            let at = if t.unit == 0 {
                c
            } else {
                self.grid(t, c as f64 + 0.48 * RATE_F)
            };
            if at < t.end {
                self.pending = Some((t, at));
                return;
            }
        }
    }

    /// Real time: the timelocked streams a jump in the next 0.5 s lands in
    /// (a latched transition, a loop end, a transition marker) decode its
    /// destination now (stream_cue). Reading only: the render is unchanged.
    fn cue_jumps(&self, cx: &mut Cx) {
        let d = self.def;
        let c = self.cursor;
        let ahead = c + (0.5 * RATE_F) as i64;
        let cue = |cx: &mut Cx, dest: i64| {
            for (k, p) in d.place.iter().enumerate() {
                if !p.timelocked || dest < p.start || dest >= p.start + p.length {
                    continue;
                }
                if let Some(s) = &self.locked[k] {
                    let len = s.reader.src.frames();
                    if len <= 0 {
                        continue;
                    }
                    let mut pos = (dest - p.start) as f64 * s.rate + s.seek;
                    if pos >= len as f64 {
                        pos = dmod(pos, len as f64);
                    }
                    stream_cue(cx.sh, &s.reader.src, dfloor(pos));
                    continue;
                }
                // A sound not entered yet (a new region or section the jump
                // or the cursor reaches): its stream at the instrument's own
                // start (one with a random start offset can't be foreseen).
                // It had read ~1,000 frames of silence when the region began
                // mid-file (the run's music section changes at 3199 s and
                // 3381 s, ActionSus_139_C at 55.25 s and Milo_126_G at 60.95 s).
                let inst = &p.inst;
                if inst.kind != INST_SINGLE
                    || inst.wave < 0
                    || inst.prop(9).is_some_and(|q| !q.mods.is_empty())
                {
                    continue;
                }
                let Some(Some(src)) = cx.slots.get(inst.wave as usize).cloned() else {
                    continue;
                };
                let len = src.frames();
                if src.kind != Kind::Stream || len <= 0 {
                    continue;
                }
                let rate = src.rate() as f64 / RATE_F * dpow(2.0, inst.pitch / 12.0);
                let mut pos = (dest - p.start) as f64 * rate + seek_frames(&src, inst.seek);
                if pos >= len as f64 {
                    pos = dmod(pos, len as f64);
                }
                stream_cue(cx.sh, &src, dfloor(pos));
            }
        };
        if let Some((t, _)) = self.pending {
            cue(cx, t.dest);
        }
        // Regions the cursor reaches by itself within the lookahead.
        for p in d.place.iter() {
            if p.timelocked && c < p.start && p.start <= ahead {
                cue(cx, p.start);
            }
        }
        for t in &d.trans {
            let near = if t.is_loop {
                c < t.end && t.end <= ahead
            } else {
                t.is_marker && t.start >= c && t.start <= ahead
            };
            if near && self.vals().holds(t.cond, t.cond_min, t.cond_max) {
                cue(cx, t.dest);
            }
        }
    }

    fn enter_async(&mut self, cx: &mut Cx, c: i64, run: i64, at: i64) {
        let d = self.def;
        for (k, p) in d.place.iter().enumerate() {
            if p.timelocked {
                continue;
            }
            let inside = c >= p.start && c < p.start + p.length;
            let owner = p as *const Placement as usize;
            if inside && !self.async_inside[k] {
                self.async_inside[k] = true;
                self.trigger(cx, &p.inst, at, owner);
            } else if !inside && p.start > c && p.start < c + run {
                self.async_inside[k] = true;
                self.trigger(cx, &p.inst, at + p.start - c, owner);
            }
        }
    }

    fn leave_async(&mut self, from: i64, to: i64) {
        let d = self.def;
        for (k, p) in d.place.iter().enumerate() {
            if p.timelocked || !self.async_inside[k] {
                continue;
            }
            let end = p.start + p.length;
            if to >= p.start && to < end && from <= end {
                continue;
            }
            self.async_inside[k] = false;
            self.cut(p as *const Placement as usize);
        }
    }

    fn render_locked(&mut self, cx: &mut Cx, c: i64, run: i64, at: i64, gains: &mut [f32]) {
        if run <= 0 {
            return;
        }
        let d = self.def;
        for (k, p) in d.place.iter().enumerate() {
            if !p.timelocked {
                continue;
            }
            let end = p.start + p.length;
            let lo = c.max(p.start);
            let hi = (c + run).min(end);
            if lo >= hi {
                if c >= end || c + run <= p.start {
                    self.locked[k] = None;
                }
                continue;
            }
            if self.locked[k].is_none() {
                self.locked[k] = self.lock(cx, p);
            }
            let Some(mut s) = self.locked[k].take() else {
                continue;
            };
            let n = hi - lo;
            let mut has_gains = false;
            if let Some(fade) = p.inst.prop(4) {
                if !fade.autos.is_empty() {
                    for i in 0..n {
                        let x = (lo + i) as f64;
                        gains[i as usize] =
                            self.vals().automated(Some(fade), Some(x)).unwrap_or(0.0) as f32;
                    }
                    has_gains = true;
                }
            }
            let bus_mono = self.strips[s.bus].mono;
            let (fk, down) = src_format(&s.reader.src, bus_mono);
            let mut pos = (lo - p.start) as f64 * s.rate + s.seek;
            let (rate, g) = (s.rate, s.gain * fk);
            let bus = s.bus;
            // The waveform repeats to fill its box (Dart's _renderLocked).
            let len = s.reader.src.frames();
            let mut done = 0i64;
            while done < n {
                let mut m = n - done;
                if len > 0 {
                    if pos >= len as f64 {
                        pos = dmod(pos, len as f64);
                    }
                    let fit = dceil((len as f64 - pos) / rate);
                    if fit < m {
                        m = fit;
                    }
                }
                let mut at_pos = pos;
                reader_add(
                    cx.sh,
                    &mut *cx.chunk,
                    &mut s.reader,
                    &mut self.strips[bus].input,
                    at + lo - c + done,
                    m,
                    &mut at_pos,
                    rate,
                    g,
                    g,
                    if has_gains {
                        Some(&gains[done as usize..(done + m) as usize])
                    } else {
                        None
                    },
                    false,
                    down,
                    1.0,
                    1.0,
                );
                pos += m as f64 * rate;
                done += m;
            }
            s.started = true;
            self.locked[k] = Some(s);
        }
    }

    fn timeline(&mut self, cx: &mut Cx, frames: i64, gains: &mut [f32]) {
        let d = self.def;
        for (k, p) in d.place.iter().enumerate() {
            if !p.timelocked || self.cursor < p.start || self.cursor >= p.start + p.length {
                continue;
            }
            if self.locked[k].is_none() {
                self.locked[k] = self.lock(cx, p);
            }
            let first = !self.locked.iter().flatten().any(|l| l.started);
            if let Some(s) = &mut self.locked[k] {
                if !s.reader.src.ready() {
                    return;
                }
                // Before the event's first timelocked sound plays, a stream
                // that can't serve its start position holds the timeline
                // (as its opening does); later ones read what is there.
                if !s.started && first {
                    let len = s.reader.src.frames();
                    let mut pos = (self.cursor - p.start) as f64 * s.rate + s.seek;
                    if len > 0 && pos >= len as f64 {
                        pos = dmod(pos, len as f64);
                    }
                    if !stream_ready_at(cx.sh, &mut s.reader, dfloor(pos)) {
                        return;
                    }
                }
            }
        }
        self.evaluate_regions();
        if cx.sh.streaming {
            self.cue_jumps(cx);
        }
        let mut f = 0i64;
        let mut jumps = 0;
        let mut arrived = true;
        let length = d.tl_length;
        while f < frames {
            let c = self.cursor;
            if c >= length && self.pending.is_none() {
                self.enter_async(cx, c, 0, f);
                break;
            }
            let mut m = frames - f;
            let mut jump: Option<(i64, i64)> = None;
            if jumps < 8 {
                let consider = |off: i64, to: i64, m: i64, jump: &mut Option<(i64, i64)>| {
                    if off >= 0 && off <= m && jump.is_none_or(|j| off < j.0) {
                        *jump = Some((off, to));
                    }
                };
                for t in &d.trans {
                    if t.is_loop {
                        if c < t.end
                            && t.end <= c + m
                            && self.vals().holds(t.cond, t.cond_min, t.cond_max)
                        {
                            consider(t.end - c, t.dest, m, &mut jump);
                        }
                    } else if t.is_marker
                        && t.start >= c
                        && t.start < c + m
                        && !(arrived && jumps > 0 && t.start == c)
                        && self.vals().holds(t.cond, t.cond_min, t.cond_max)
                    {
                        consider(t.start - c, t.dest, m, &mut jump);
                    }
                }
                if let Some((t, at)) = self.pending {
                    if at >= c && at < c + m {
                        consider(at - c, t.dest, m, &mut jump);
                    }
                }
            }
            if c + m > length && jump.is_none() {
                m = length - c;
            }
            let run = jump.map_or(m, |j| j.0);
            self.enter_async(cx, c, run, f);
            self.render_locked(cx, c, run, f, gains);
            f += run;
            if let Some((_, dest)) = jump {
                self.leave_async(c + run, dest);
                self.cursor = dest;
                if self.pending.is_some_and(|(t, _)| t.dest == dest) {
                    self.pending = None;
                }
                jumps += 1;
                arrived = true;
            } else {
                self.cursor = c + run;
                arrived = false;
                if run == 0 {
                    break;
                }
            }
        }
        for (k, p) in d.place.iter().enumerate() {
            if !p.timelocked
                && self.async_inside[k]
                && !(self.cursor >= p.start && self.cursor < p.start + p.length)
            {
                self.async_inside[k] = false;
                self.cut(p as *const Placement as usize);
            }
        }
    }

    fn trigger_sheets(&mut self, cx: &mut Cx) {
        let d = self.def;
        let mut flat = 0;
        for (i, p) in d.params.iter().enumerate() {
            let v = self.values[self.slot[i]];
            for s in &p.sheets {
                let inside = v >= s.start && v < s.start + s.length;
                let was = self.sheet_inside[flat];
                let owner = s as *const Sheet as usize;
                if inside && !was {
                    self.sheet_inside[flat] = true;
                    self.trigger(cx, &s.inst, 0, owner);
                } else if !inside && was {
                    self.sheet_inside[flat] = false;
                    self.cut(owner);
                }
                flat += 1;
            }
        }
    }

    // --- rendering -----------------------------------------------------

    fn process_strip(
        &mut self,
        cx: &mut Cx,
        idx: Option<usize>,
        frames: usize,
        scratch: &mut [f32],
    ) {
        let mut s = match idx {
            Some(i) => std::mem::replace(&mut self.strips[i], Strip::empty()),
            None => match self.input_bus.take() {
                Some(s) => s,
                None => return,
            },
        };
        {
            let mut sink = InstSink {
                vals: Vals {
                    def: self.def,
                    values: &self.values,
                    slot: &self.slot,
                    cursor: self.cursor,
                },
                keys: &self.def.keys,
                strips: &mut self.strips,
                guids: &self.strip_guid,
                send_out: &mut self.send_out,
                cx,
                path: self.def.path,
            };
            s.process(frames, &mut sink, &mut Keys::default(), scratch);
        }
        match idx {
            Some(i) => self.strips[i] = s,
            None => self.input_bus = Some(s),
        }
    }

    fn render_raw(&mut self, cx: &mut Cx, out: &mut [f32], frames: i64) {
        self.send_out.clear();
        if self.done {
            return;
        }
        self.pass += 1;
        let fu = frames as usize;
        if fu > self.cap {
            problem!(
                cx,
                "audio pass of {} frames in {}: built for {}",
                fu,
                cx.s(self.def.path),
                self.cap
            );
            return;
        }
        for s in self.strips.iter_mut() {
            s.begin(fu);
        }
        if let Some(ib) = self.input_bus.as_mut() {
            ib.begin(fu);
        }
        let mut gains = std::mem::take(&mut self.gains);
        self.trigger_sheets(cx);
        self.timeline(cx, frames, &mut gains);
        self.gains = gains;
        let mut k = 0;
        while k < self.voices.len() {
            let mut s = std::mem::replace(&mut self.voices[k], EMPTY);
            s.pass = self.pass;
            if !self.render_sound(cx, &mut s, frames) {
                s.ended = true;
            }
            self.voices[k] = s;
            k += 1;
        }
        self.sweep();
        // The instance volume (with the master's random volume and AHDSR) is
        // the master track's fader gain (Strip.fader_from/to).
        let base = db_gain(self.base_db);
        let v0 = self.vol_prev.unwrap_or(self.volume) * base * self.env_gain(0.0);
        let v1 = self.volume * base * self.env_gain(frames as f64 / RATE_F);
        self.vol_prev = Some(self.volume);
        let master = self.master;
        self.strips[master].fader_from = v0;
        self.strips[master].fader_to = v1;
        let mut scratch = std::mem::take(&mut self.scratch);
        for oi in 0..self.order.len() {
            let i = self.order[oi];
            self.process_strip(cx, Some(i), fu, &mut scratch);
            if i == self.master {
                break;
            }
            let to = self
                .strip_of(self.strips[i].def.output)
                .unwrap_or(self.master);
            let (src, mono) = (
                std::mem::take(&mut self.strips[i].output),
                self.strips[i].out_mono,
            );
            self.strips[to].add(&src, fu, mono);
            self.strips[i].output = src;
        }
        if self.input_bus.is_some() {
            let (src, mono) = (
                std::mem::take(&mut self.strips[master].output),
                self.strips[master].out_mono,
            );
            self.input_bus.as_mut().unwrap().add(&src, fu, mono);
            self.strips[master].output = src;
            self.process_strip(cx, None, fu, &mut scratch);
        }
        self.scratch = scratch;
        let last: &Strip = match &self.input_bus {
            Some(ib) => ib,
            None => &self.strips[master],
        };
        let up = if last.out_mono { UPMIX } else { 1.0 };
        let m = &last.output;
        for i in 0..fu {
            let mut kk = up;
            if self.stopping {
                let left = 64 - self.stop_at - i as i64;
                kk *= if left <= 0 {
                    0.0
                } else if left >= 64 {
                    1.0
                } else {
                    left as f64 / 64.0
                };
            }
            out[i * 2] = (out[i * 2] as f64 + m[i * 2] as f64 * kk) as f32;
            out[i * 2 + 1] = (out[i * 2 + 1] as f64 + m[i * 2 + 1] as f64 * kk) as f32;
        }
        self.age += frames as f64 / RATE_F;
        if self.stopping {
            self.stop_at += frames;
            if self.stop_at >= 64 {
                self.finish();
            }
            return;
        }
        if self.releasing {
            self.released += frames as f64 / RATE_F;
            if self.released >= self.env.unwrap().release {
                self.finish();
            }
            return;
        }
        if self.cursor >= self.def.tl_length && self.voices.is_empty() && self.pending.is_none() {
            let none = Keys::default();
            let quiet = self.order.iter().all(|&i| self.strips[i].quiet(&none))
                && self.input_bus.as_ref().is_none_or(|ib| ib.quiet(&none));
            if quiet {
                self.finish();
            }
        }
    }

    fn render_pitched(&mut self, cx: &mut Cx, out: &mut [f32], frames: i64) {
        let mut pt = self.pitched.take().unwrap();
        let need = dfloor(pt.pos + (frames - 1) as f64 * pt.ratio) + 2;
        if need > pt.count {
            let n = need - pt.count;
            let n2 = (n * 2) as usize;
            if n as usize > self.cap {
                problem!(
                    cx,
                    "pitched pass of {} frames in {}: built for {}",
                    n,
                    cx.s(self.def.path),
                    self.cap
                );
                self.pitched = Some(pt);
                return;
            }
            let mut main = std::mem::take(&mut pt.main);
            main[..n2].fill(0.0);
            self.render_raw(cx, &mut main[..n2], n);
            let count = pt.count;
            // The held buffer of [key] (Dart: putIfAbsent, zeros up to the
            // frames held so far); None when it has no room.
            let held_of = |pt: &mut Pitched, key: i32| -> Option<usize> {
                if let Some(i) = pt.held.iter().position(|h| h.0 == key) {
                    return Some(i);
                }
                let mut v = pt.spare.pop()?;
                v.clear();
                v.resize((count * 2) as usize, 0.0);
                pt.held.push((key, v));
                Some(pt.held.len() - 1)
            };
            let room = |v: &Vec<f32>, add: usize| v.len() + add <= v.capacity();
            let mut full = false;
            match held_of(pt.as_mut(), KEY_MAIN) {
                Some(i) if room(&pt.held[i].1, n2) => pt.held[i].1.extend_from_slice(&main[..n2]),
                _ => full = true,
            }
            for (key, val) in self.send_out.iter() {
                match held_of(pt.as_mut(), key) {
                    Some(i) if room(&pt.held[i].1, n2) => {
                        pt.held[i].1.extend_from_slice(&val[..n2])
                    }
                    _ => full = true,
                }
            }
            for h in pt.held.iter_mut() {
                if (h.1.len() as i64) < (count + n) * 2 {
                    if room(&h.1, n2) {
                        h.1.resize(h.1.len() + n2, 0.0);
                    } else {
                        full = true;
                    }
                }
            }
            if full {
                problem!(cx, "pitched buffers of {} full", cx.s(self.def.path));
            }
            pt.count += n;
            pt.main = main;
        }
        pt.sends.clear();
        let fu = frames as usize;
        for hi in 0..pt.held.len() {
            let (key, ratio, pos0) = (pt.held[hi].0, pt.ratio, pt.pos);
            let mut tmp = std::mem::take(&mut pt.held[hi].1);
            {
                let o: &mut [f32] = if key == KEY_MAIN {
                    &mut out[..]
                } else {
                    match pt.sends.put(key, fu * 2) {
                        Some(o) => o,
                        None => {
                            std::mem::swap(&mut pt.held[hi].1, &mut tmp);
                            problem!(
                                cx,
                                "no room for pitched send {} in {}",
                                cx.s(key),
                                cx.s(self.def.path)
                            );
                            continue;
                        }
                    }
                };
                let mut p = pos0;
                for f in 0..fu {
                    let k = dfloor(p) as usize;
                    let fr = p - k as f64;
                    for c in 0..2 {
                        let a = tmp[k * 2 + c] as f64;
                        let b = tmp[(k + 1) * 2 + c] as f64;
                        o[f * 2 + c] = (o[f * 2 + c] as f64 + (a + (b - a) * fr)) as f32;
                    }
                    p += ratio;
                }
            }
            std::mem::swap(&mut pt.held[hi].1, &mut tmp);
        }
        self.send_out.clear();
        for (key, val) in pt.sends.iter() {
            match self.send_out.put(key, val.len()) {
                Some(o) => o.copy_from_slice(val),
                None => problem!(
                    cx,
                    "no room for send {} in {}",
                    cx.s(key),
                    cx.s(self.def.path)
                ),
            }
        }
        let end = pt.pos + frames as f64 * pt.ratio;
        let drop = dfloor(end).min(pt.count);
        for h in pt.held.iter_mut() {
            h.1.drain(..(drop * 2) as usize);
        }
        pt.count -= drop;
        pt.pos = end - drop as f64;
        self.pitched = Some(pt);
    }

    fn render(&mut self, cx: &mut Cx, out: &mut [f32], frames: i64) {
        self.send_out.clear();
        if self.done || self.paused {
            return;
        }
        if frames as usize > self.outer {
            problem!(
                cx,
                "audio pass of {} frames in {}: built for {}",
                frames,
                cx.s(self.def.path),
                self.outer
            );
            return;
        }
        if self.pitch == 0.0 && !self.pitched_on {
            self.render_raw(cx, out, frames);
            return;
        }
        if !self.pitched_on {
            let Some(pt) = self.pitched.as_mut() else {
                problem!(
                    cx,
                    "pitch {} of {} out of its built range",
                    self.pitch,
                    cx.s(self.def.path)
                );
                return;
            };
            pt.ratio = dpow(2.0, self.pitch / 12.0);
            pt.pos = 0.0;
            pt.count = 0;
            while let Some((_, v)) = pt.held.pop() {
                pt.spare.push(v);
            }
            pt.sends.clear();
            self.pitched_on = true;
        }
        self.render_pitched(cx, out, frames);
    }
}

/// player.sample: the bound source of waveform [w], or a problem.
fn sample(cx: &mut Cx, w: i32) -> Option<SrcRef> {
    match cx.slots.get(w as usize)? {
        Some(s) if s.kind != Kind::Failed => Some(s.clone()),
        _ => {
            let wv = &cx.m.waves[w as usize];
            problem!(cx, "no sample {} ({})", cx.s(wv.label), cx.s(wv.bank_name));
            None
        }
    }
}

// ---------------------------------------------------------------- the mixer

pub struct Snap {
    def: &'static Event,
    order: i64,
    priority: i64,
    stopped: bool,
    values: Vec<f64>,
    /// Started by an event instrument: its snapshot intensity (0–1), and
    /// the key its asks use (−1 for a game's snapshot).
    scale: f64,
    key: i64,
}

impl Snap {
    /// A snapshot instance of [def] (built by the poster; the render gives
    /// it its order).
    pub fn build(def: &'static Event) -> Snap {
        Snap {
            def,
            order: 0,
            priority: def.priority,
            stopped: false,
            values: def
                .snap_params
                .iter()
                .map(|sp| def.params[sp.1].def)
                .collect(),
            scale: 1.0,
            key: -1,
        }
    }

    /// SnapshotInstance.setParameterGuid.
    fn set_guid(&mut self, guid: i32, value: f64) {
        let d = self.def;
        if let Some(i) = d
            .snap_params
            .iter()
            .position(|sp| d.params[sp.1].guid == guid)
        {
            let p = &d.params[d.snap_params[i].1];
            self.values[i] = dclamp(value, p.min, p.max);
        }
    }

    /// SnapshotInstance.setAuto.
    fn set_auto(&mut self, dist: f64, cone: f64) {
        let d = self.def;
        for (i, sp) in d.snap_params.iter().enumerate() {
            let p = &d.params[sp.1];
            if p.kind == 1 {
                self.values[i] = dclamp(dist, p.min, p.max);
            } else if p.kind == 2 {
                self.values[i] = dclamp(cone, p.min, p.max);
            }
        }
    }

    fn intensity(&self) -> f64 {
        let d = self.def;
        let mut v = 1.0;
        if let Some(p) = &d.intensity_prop {
            if let Some(a) = p.autos.first() {
                let hit = d
                    .snap_params
                    .iter()
                    .position(|sp| a.name >= 0 && sp.0 == a.name);
                let x = match hit {
                    Some(i) => self.values[i],
                    None => self.values.first().copied().unwrap_or(0.0),
                };
                v = curve_at(&a.curve, x);
            }
        }
        dclamp(v * d.intensity * self.scale, 0.0, 1.0)
    }
}

struct PropSlot {
    owner: i32,
    index: i64,
    base: Option<f64>,
    volume_type: bool,
    gain_type: bool,
    block: i64,
    value: Option<f64>,
}

struct Graph {
    buses: Vec<Strip>,
    by_guid: Vec<i32>,
    by_path: Vec<i32>,
    unique: Vec<usize>,
    order: Vec<usize>,
    master: Option<usize>,
    /// Compressors by effect GUID: (guid, bus, key).
    comps: Vec<(i32, usize, usize)>,
    keys: Keys,
    pkeys: Vec<PropSlot>,
    active: Vec<Owned<Snap>>,
    block: i64,
}

struct GraphSink<'a, 'b> {
    cx: &'a mut Cx<'b>,
    buses: &'a mut Vec<Strip>,
    by_guid: &'a [i32],
    by_path: &'a [i32],
    comps: &'a [(i32, usize, usize)],
    pkeys: &'a mut Vec<PropSlot>,
    active: &'a [Owned<Snap>],
    block: i64,
}

fn lookup(v: &[i32], id: i32) -> Option<usize> {
    if id < 0 || id as usize >= v.len() {
        return None;
    }
    let i = v[id as usize];
    if i < 0 {
        None
    } else {
        Some(i as usize)
    }
}

impl Sink for GraphSink<'_, '_> {
    fn prop(&mut self, owner: i32, index: i64) -> Option<f64> {
        let ps = self
            .pkeys
            .iter_mut()
            .find(|p| p.owner == owner && p.index == index)?;
        if ps.block == self.block {
            return ps.value;
        }
        let mut v: Option<f64> = None;
        for s in self.active {
            let k = s.intensity();
            if k <= 0.0 {
                continue;
            }
            for en in &s.def.snap {
                if en.target != owner || en.prop != index {
                    continue;
                }
                let from = v.or(ps.base).unwrap_or(en.value);
                if (index == 0 && ps.volume_type) || ps.gain_type {
                    let g = db_gain(from) + (db_gain(en.value) - db_gain(from)) * k;
                    v = Some(if g <= 0.0 {
                        -80.0
                    } else {
                        20.0 * log(g) / LN10
                    });
                } else {
                    v = Some(from + (en.value - from) * k);
                }
            }
        }
        ps.block = self.block;
        ps.value = v;
        v
    }
    fn send(&mut self, fx: &'static Fx, buf: &[f32], mono: bool) {
        let r = lookup(self.by_guid, fx.return_bus).or_else(|| {
            if fx.return_path >= 0 {
                lookup(self.by_path, fx.return_path)
            } else {
                None
            }
        });
        match r {
            None => {
                let s = self.cx.s(fx.return_bus);
                problem!(self.cx, "send to unknown return {}", s);
            }
            Some(r) => self.buses[r].add(buf, buf.len() / 2, mono),
        }
    }
    fn refused(&mut self, fx: &'static Fx) {
        let l = self.cx.s(fx.label);
        problem!(self.cx, "echo {}: delay over the room it was built with", l);
    }
    fn sidechain(&mut self, targets: &[i32], buf: &[f32], keys: &mut Keys) {
        // This tap's buffer, handed to every target without a key.
        let mut shared: Option<usize> = None;
        for &t in targets {
            let Some(c) = self.comps.iter().rev().find(|c| c.0 == t) else {
                continue;
            };
            match keys.slot[c.2] {
                None => {
                    let i = match shared {
                        Some(i) => i,
                        None => {
                            let Some(i) = keys.alloc(buf) else {
                                problem!(self.cx, "no room for a sidechain key");
                                continue;
                            };
                            shared = Some(i);
                            i
                        }
                    };
                    keys.slot[c.2] = Some(i);
                }
                Some(cur) => {
                    let kb = &mut keys.pool[cur];
                    let n = kb.len().min(buf.len());
                    for i in 0..n {
                        kb[i] = (kb[i] as f64 + buf[i] as f64) as f32;
                    }
                }
            }
        }
    }
}

impl Graph {
    fn new(cx: &mut Cx) -> Graph {
        let m = cx.m;
        let ns = m.strings.len();
        let mut g = Graph {
            buses: Vec::new(),
            by_guid: vec![-1; ns],
            by_path: vec![-1; ns],
            unique: Vec::new(),
            order: Vec::new(),
            master: None,
            comps: Vec::new(),
            keys: Keys::default(),
            pkeys: Vec::new(),
            active: Vec::with_capacity(MAX_SNAPSHOTS),
            block: 0,
        };
        let garbage = cx.sh.garbage.clone();
        let build = Build {
            m,
            garbage: &garbage,
        };
        let mut unsupported = Vec::new();
        for (i, b) in m.buses.iter().enumerate() {
            let mut s = Strip::build(&build, b, BLOCK, &[], &mut unsupported);
            for fx in unsupported.drain(..) {
                problem!(cx, "unsupported effect {}", cx.s(fx.label));
            }
            let prev = lookup(&g.by_guid, b.guid);
            match prev {
                None => g.unique.push(i),
                Some(p) => {
                    for u in g.unique.iter_mut() {
                        if *u == p {
                            *u = i;
                        }
                    }
                }
            }
            if b.guid >= 0 {
                g.by_guid[b.guid as usize] = i as i32;
            }
            if b.path >= 0 {
                g.by_path[b.path as usize] = i as i32;
            }
            if b.kind == m.s_mbus && g.master.is_none() {
                g.master = Some(i);
            }
            for st in s.st.iter_mut() {
                if let Stage::Effect { fx, dsp, key } = st {
                    if dsp.is_compressor() {
                        let k = g.keys.slot.len();
                        g.keys.slot.push(None);
                        *key = Some(k);
                        match g.comps.iter().position(|c| c.0 == fx.guid) {
                            Some(c) => g.comps[c] = (fx.guid, i, k),
                            None => g.comps.push((fx.guid, i, k)),
                        }
                    }
                }
            }
            g.buses.push(s);
        }
        g.keys = Keys::with(g.keys.slot.len(), BLOCK * 2);
        // Kahn's order: children before parents, senders before returns,
        // sidechain sources before their compressors' buses.
        let nb = g.buses.len();
        let mut after: Vec<Vec<usize>> = vec![Vec::new(); nb];
        let mut need = vec![0usize; nb];
        let mut edge = |a: usize, b: Option<usize>, after: &mut Vec<Vec<usize>>| {
            if let Some(b) = b {
                if a != b && !after[a].contains(&b) {
                    after[a].push(b);
                    need[b] += 1;
                }
            }
        };
        for &i in &g.unique {
            let b = g.buses[i].def;
            edge(i, lookup(&g.by_guid, b.output), &mut after);
            for fx in &b.fx {
                if fx.kind == FX_SEND {
                    edge(i, lookup(&g.by_guid, fx.return_bus), &mut after);
                } else if fx.kind == FX_SIDECHAIN {
                    for &t in &fx.targets {
                        let sb = g.comps.iter().find(|c| c.0 == t).map(|c| c.1);
                        edge(i, sb, &mut after);
                    }
                }
            }
        }
        let mut ready: Vec<usize> = g.unique.iter().copied().filter(|&i| need[i] == 0).collect();
        let mut head = 0;
        let mut placed = vec![false; nb];
        while head < ready.len() {
            let s = ready[head];
            head += 1;
            g.order.push(s);
            placed[s] = true;
            for &b in &after[s] {
                need[b] -= 1;
                if need[b] == 0 {
                    ready.push(b);
                }
            }
        }
        for &u in &g.unique {
            if !placed[u] {
                g.order.push(u);
            }
        }
        // The properties snapshots address: their stored values and kinds.
        const GAIN: [(i64, &[usize]); 4] = [
            (11, &[1, 2]),
            (18, &[0, 4]),
            (19, &[8, 11, 12]),
            (28, &[0, 1, 2]),
        ];
        for d in &m.snaps {
            for en in &d.snap {
                if g.pkeys
                    .iter()
                    .any(|p| p.owner == en.target && p.index == en.prop)
                {
                    continue;
                }
                let (owner, index) = (en.target, en.prop);
                let mut ps = PropSlot {
                    owner,
                    index,
                    base: None,
                    volume_type: false,
                    gain_type: false,
                    block: -1,
                    value: None,
                };
                for b in &m.buses {
                    if b.guid == owner {
                        ps.volume_type = true;
                        if index == 0 {
                            ps.base = Some(b.volume);
                        }
                    }
                    for fx in &b.fx {
                        if fx.guid != owner {
                            continue;
                        }
                        if fx.kind == FX_SEND {
                            ps.volume_type = true;
                            if index == 0 {
                                ps.base = Some(fx.level);
                            }
                        }
                        for (p, prm) in fx.params.iter().enumerate() {
                            if 1000 + p as i64 != index {
                                continue;
                            }
                            if prm.has_num {
                                ps.base = Some(prm.value);
                            }
                            if GAIN
                                .iter()
                                .any(|(t, ix)| *t == fx.dsp_type && ix.contains(&p))
                            {
                                ps.gain_type = true;
                            }
                        }
                    }
                }
                g.pkeys.push(ps);
            }
        }
        g
    }

    fn render(&mut self, cx: &mut Cx, inputs: &OutMap, frames: usize, scratch: &mut [f32]) {
        self.active.retain(|s| !s.stopped);
        self.active
            .sort_unstable_by(|a, b| a.priority.cmp(&b.priority).then(a.order.cmp(&b.order)));
        self.block += 1;
        for &u in &self.unique {
            self.buses[u].begin(frames);
        }
        for (path, buf) in inputs.iter() {
            let b = lookup(&self.by_path, path);
            if b.is_none() {
                problem!(cx, "no mixer bus {} (into the master)", cx.s(path));
            }
            if let Some(s) = b.or(self.master) {
                self.buses[s].add(buf, frames, false);
            }
        }
        for oi in 0..self.order.len() {
            let i = self.order[oi];
            let mut s = std::mem::replace(&mut self.buses[i], Strip::empty());
            {
                let mut sink = GraphSink {
                    cx,
                    buses: &mut self.buses,
                    by_guid: &self.by_guid,
                    by_path: &self.by_path,
                    comps: &self.comps,
                    pkeys: &mut self.pkeys,
                    active: &self.active,
                    block: self.block,
                };
                s.process(frames, &mut sink, &mut self.keys, scratch);
            }
            if let Some(p) = lookup(&self.by_guid, s.def.output) {
                if p != i {
                    self.buses[p].add(&s.output, frames, s.out_mono);
                }
            }
            self.buses[i] = s;
        }
    }
}

// ---------------------------------------------------------------- the engine

const ENDED: usize = 1 << 16;
pub const QUEUE: usize = 8192;

pub struct Core {
    m: &'static Model,
    seed: i64,
    started: i64,
    snap_started: i64,
    snap_key: i64,
    insts: Vec<Owned<Inst>>,
    /// Command ids → the instance's serial.
    live: Vec<(i32, i64)>,
    ended: Vec<i64>,
    nended: usize,
    /// Snapshot ids → the snapshot's order.
    snaplive: Vec<(i32, i64)>,
    /// The waveforms' bound sources.
    slots: Vec<Option<SrcRef>>,
    graph: Graph,
    inputs: OutMap,
    queue: Vec<Cmd>,
    scratch: Vec<f32>,
    chunk: Vec<f32>,
    pub position: i64,
    seen: Vec<u32>,
    /// A scene change's marks: the waveforms still wanted (forget).
    keep: Vec<bool>,
}

/// The keys instances' outputs reach the mixer by: the root bus, input
/// buses' outputs and every event's (and nested event's) sends.
fn input_keys(m: &Model) -> usize {
    fn add(k: &mut Vec<i32>, v: i32) {
        if !k.contains(&v) {
            k.push(v);
        }
    }
    fn event(k: &mut Vec<i32>, e: &Event) {
        if let Some(b) = &e.input_bus {
            if b.output_path >= 0 {
                add(k, b.output_path);
            }
        }
        for bus in (0..e.nbuses())
            .map(|bi| e.bus(bi))
            .chain(e.input_bus.iter())
        {
            for fx in bus.fx.iter().filter(|fx| fx.kind == FX_SEND) {
                add(
                    k,
                    if fx.return_path >= 0 {
                        fx.return_path
                    } else {
                        fx.return_bus
                    },
                );
            }
        }
        let mut sub = |i: &crate::model::Inst| nested_insts_of(i, &mut |e| event(k, e));
        for p in &e.place {
            sub(&p.inst);
        }
        for pd in &e.params {
            for s in &pd.sheets {
                sub(&s.inst);
            }
        }
    }
    fn nested_insts_of(i: &crate::model::Inst, f: &mut dyn FnMut(&Event)) {
        if let Some(n) = i.nested.as_deref() {
            f(n);
        }
        for (_, e) in &i.entries {
            nested_insts_of(e, f);
        }
    }
    let mut k = vec![m.s_bus_root];
    for e in &m.events {
        event(&mut k, e);
    }
    k.len()
}

/// An instance's snapshot ask, onto the mixer's snapshots (Dart: the
/// SnapshotInstance an event instrument holds).
fn snap_op(graph: &mut Graph, started: &mut i64, cx: &mut Cx, op: SnapOp) {
    fn find(g: &mut Graph, key: i64) -> Option<&mut Snap> {
        g.active
            .iter_mut()
            .find(|s| s.key == key && !s.stopped)
            .map(|s| &mut **s)
    }
    match op {
        SnapOp::Start(mut s) => {
            if graph.active.len() == graph.active.capacity() {
                problem!(
                    cx,
                    "more than {} snapshots: {} refused",
                    MAX_SNAPSHOTS,
                    cx.s(s.def.path)
                );
                return;
            }
            s.order = *started;
            *started += 1;
            graph.active.push(s);
        }
        SnapOp::Set { key, guid, value } => {
            if let Some(s) = find(graph, key) {
                s.set_guid(guid, value);
            }
        }
        SnapOp::Auto { key, dist, cone } => {
            if let Some(s) = find(graph, key) {
                s.set_auto(dist, cone);
            }
        }
        SnapOp::Stop(key) => {
            if let Some(s) = find(graph, key) {
                s.stopped = true;
            }
        }
    }
}

impl Core {
    pub fn new(sh: &Shared, seed: i64) -> Core {
        let mut seen = vec![0u32; 4096];
        let mut slots: Vec<Option<SrcRef>> = (0..sh.m.waves.len()).map(|_| None).collect();
        let mut chunk = vec![0.0; CHUNK];
        let mut snap_key = 0;
        let mut cx = Cx {
            m: sh.m,
            sh,
            seen: &mut seen,
            slots: &mut slots,
            chunk: &mut chunk,
            snap_key: &mut snap_key,
        };
        let graph = Graph::new(&mut cx);
        Core {
            m: sh.m,
            seed,
            started: 0,
            snap_started: 0,
            snap_key: 0,
            insts: Vec::with_capacity(MAX_INSTANCES),
            live: Vec::with_capacity(MAX_INSTANCES),
            ended: vec![i64::MIN; ENDED],
            nended: 0,
            snaplive: Vec::with_capacity(MAX_SNAPSHOTS),
            slots,
            graph,
            inputs: OutMap::with(input_keys(sh.m), BLOCK * 2),
            queue: Vec::with_capacity(QUEUE),
            scratch: vec![0.0; BLOCK * 2],
            chunk,
            position: 0,
            seen,
            keep: vec![false; sh.m.waves.len()],
        }
    }

    fn ended_has(&self, id: i32) -> bool {
        let mut k = (id as u32).wrapping_mul(2654435761) as usize & (ENDED - 1);
        for _ in 0..ENDED {
            let v = self.ended[k];
            if v == id as i64 {
                return true;
            }
            if v == i64::MIN {
                return false;
            }
            k = (k + 1) & (ENDED - 1);
        }
        false
    }

    fn ended_add(&mut self, id: i32) {
        if self.nended * 2 >= ENDED || self.ended_has(id) {
            return;
        }
        let mut k = (id as u32).wrapping_mul(2654435761) as usize & (ENDED - 1);
        while self.ended[k] != i64::MIN {
            k = (k + 1) & (ENDED - 1);
        }
        self.ended[k] = id as i64;
        self.nended += 1;
    }

    fn event(&mut self, cx: &mut Cx, id: i32, report: bool) -> Option<&mut Inst> {
        if let Some(&(_, serial)) = self.live.iter().find(|l| l.0 == id) {
            return self
                .insts
                .iter_mut()
                .find(|e| e.serial == serial)
                .map(|e| &mut **e);
        }
        if report && !self.ended_has(id) {
            problem!(cx, "no event instance {}", id);
        }
        None
    }

    fn snap(&mut self, cx: &mut Cx, id: i32) -> Option<&mut Snap> {
        if let Some(&(_, order)) = self.snaplive.iter().find(|l| l.0 == id) {
            return self
                .graph
                .active
                .iter_mut()
                .find(|s| s.order == order)
                .map(|s| &mut **s);
        }
        problem!(cx, "no snapshot instance {}", id);
        None
    }

    fn start(&mut self, cx: &mut Cx, mut c: Cmd) {
        let prog = c.src.take();
        let Some(mut e) = c.inst.take().filter(|_| c.event >= 0) else {
            problem!(cx, "unknown event {}", c.name_str());
            return;
        };
        let def: &'static Event = e.def;
        let mut seek = c.seek;
        if c.has_resync {
            let len = match &prog {
                Some(p) => ((p.frames() * 1000) / p.rate()) as f64 / 1000.0,
                None => def.tl_length as f64 / RATE_F,
            };
            let past = if seek > 0.0 && seek > c.resync {
                seek
            } else {
                -1.0
            };
            if len > 0.0 && past > len {
                return;
            }
            seek = if c.resync >= len || 0.1 >= seek {
                0.0
            } else {
                dmax(past, 0.0)
            };
        }
        if def.poly > 0 && !self.admit(cx, def) {
            // Refused by its polyphony: it plays nothing, quietly.
            self.ended_add(c.id);
            return;
        }
        self.started += 1;
        let rng = Rng::new(
            self.seed
                .wrapping_mul(0x9e3779b1)
                .wrapping_add(self.started),
        );
        if self.insts.len() == self.insts.capacity() {
            problem!(
                cx,
                "more than {} event instances: {} refused",
                MAX_INSTANCES,
                cx.s(def.path)
            );
            return;
        }
        e.init(cx, rng, prog, seek);
        let serial = self.started;
        e.serial = serial;
        self.insts.push(e);
        if let Some(l) = self.live.iter_mut().find(|l| l.0 == c.id) {
            l.1 = serial;
        } else if self.live.len() < self.live.capacity() {
            self.live.push((c.id, serial));
        } else {
            problem!(cx, "more than {} event ids", MAX_INSTANCES);
        }
    }

    /// FMOD's event polyphony (Dart `EventPlayer._admit`): with [Event::poly]
    /// instances live, a start fails (0) or stops the oldest (2).
    fn admit(&mut self, cx: &mut Cx, def: &'static Event) -> bool {
        let mut oldest = None;
        let mut live = 0;
        for (k, e) in self.insts.iter().enumerate() {
            if !std::ptr::eq(e.def, def) || e.done || e.stolen {
                continue;
            }
            if oldest.is_none() {
                oldest = Some(k);
            }
            live += 1;
        }
        if live < def.poly {
            return true;
        }
        match def.poly_behavior {
            0 => false,
            2 => {
                if let Some(k) = oldest {
                    self.insts[k].steal();
                }
                true
            }
            b => {
                problem!(
                    cx,
                    "unsupported polyphony behaviour {} in {}",
                    b,
                    cx.s(def.path)
                );
                true
            }
        }
    }

    fn apply(&mut self, cx: &mut Cx, mut c: Cmd) {
        match c.op {
            OP_START => self.start(cx, c),
            OP_SET_PARAM => {
                if let Some(e) = self.event(cx, c.id, true) {
                    e.set_param(c.name_id, c.value);
                }
            }
            OP_SET_VOLUME => {
                if let Some(e) = self.event(cx, c.id, true) {
                    // 0x9e234b: a zero volume for a one-shot with less than
                    // the tolerance left is dropped (engine.dart SetVolume);
                    // before its first render a volume is the start volume
                    // (0x9dab80 sets it before start()), never dropped.
                    if c.value.abs() <= 1e-6
                        && e.def.oneshot
                        && e.vol_prev.is_some()
                        && e.left() < 0.5
                    {
                        return;
                    }
                    e.volume = c.value;
                }
            }
            OP_STOP_CHANNEL => {
                let st = self.m.s_stop_trigger;
                if let Some(e) = self.event(cx, c.id, false) {
                    if e.done {
                        return;
                    }
                    if e.def.oneshot && e.left() < 0.5 {
                        return;
                    }
                    if !e.set_param(st, 1.0) {
                        e.stop(true);
                    }
                }
            }
            OP_SET_PAUSED => {
                if let Some(e) = self.event(cx, c.id, true) {
                    e.paused = c.flag;
                }
            }
            OP_SET_SPATIAL => {
                if let Some(e) = self.event(cx, c.id, true) {
                    e.set_spatial(c.value, c.seek, c.resync);
                }
            }
            OP_STOP_EVENT => {
                if let Some(e) = self.event(cx, c.id, true) {
                    e.stop(c.flag);
                }
            }
            OP_START_SNAPSHOT => {
                if c.event < 0 {
                    problem!(cx, "unknown snapshot {}", c.name_str());
                    return;
                }
                let Some(mut s) = c.snap.take() else { return };
                let order = self.snap_started;
                self.snap_started += 1;
                if self.graph.active.len() == self.graph.active.capacity()
                    || (self.snaplive.len() == self.snaplive.capacity()
                        && !self.snaplive.iter().any(|l| l.0 == c.id))
                {
                    problem!(
                        cx,
                        "more than {} snapshots: {} refused",
                        MAX_SNAPSHOTS,
                        cx.s(s.def.path)
                    );
                    return;
                }
                s.order = order;
                self.graph.active.push(s);
                match self.snaplive.iter_mut().find(|l| l.0 == c.id) {
                    Some(l) => l.1 = order,
                    None => self.snaplive.push((c.id, order)),
                }
            }
            OP_SET_SNAP_PARAM => {
                if let Some(s) = self.snap(cx, c.id) {
                    let d = s.def;
                    for (i, sp) in d.snap_params.iter().enumerate() {
                        if c.name_id >= 0 && sp.0 == c.name_id {
                            let p = &d.params[sp.1];
                            s.values[i] = dclamp(c.value, p.min, p.max);
                        }
                    }
                }
            }
            OP_STOP_SNAPSHOT => {
                if let Some(s) = self.snap(cx, c.id) {
                    s.stopped = true;
                    self.snaplive.retain(|l| l.0 != c.id);
                }
            }
            OP_FORGET => self.forget(cx, c.gen),
            OP_BIND => {
                // The binding it replaces goes when no voice reads it.
                if let Some(slot) = cx.slots.get_mut(c.id as usize) {
                    *slot = c.src.take();
                }
            }
            _ => {}
        }
    }

    /// A scene change (OP_FORGET, applied when it arrives): the slots bound
    /// for an older generation let go of their sources, except those a live
    /// instance or a queued start can still play. Their sounds take
    /// waveforms as they go (a multi's next entry, a scatterer's spawn, a
    /// loop's next pass), and a start's sources are bound when it is posted,
    /// up to 4,096 frames before it plays: a sound started in the last
    /// frames before a scene change played with no samples (run
    /// 20261023-230126: `no sample horse_gallop_steady_3` at the maze
    /// exterior's open; footsteps, an enderman scream, a spider in other
    /// runs). Streams stay bound.
    fn forget(&mut self, cx: &mut Cx, gen: i64) {
        let keep = &mut self.keep;
        keep.fill(false);
        let mut mark = |e: &Event| {
            for &w in &e.waves {
                if let Some(k) = keep.get_mut(w as usize) {
                    *k = true;
                }
            }
        };
        for e in &self.insts {
            if !e.done {
                mark(e.def);
            }
        }
        for c in &self.queue {
            if c.op == OP_START && c.event >= 0 {
                mark(&cx.m.events[c.event as usize]);
            }
        }
        for (w, slot) in cx.slots.iter_mut().enumerate() {
            if !keep.get(w).copied().unwrap_or(false)
                && slot
                    .as_ref()
                    .is_some_and(|s| s.kind != Kind::Stream && s.gen < gen)
            {
                *slot = None;
            }
        }
    }

    fn queue_add(&mut self, cx: &mut Cx, c: Cmd) {
        if self.queue.len() >= QUEUE {
            problem!(cx, "audio command queue full");
            return;
        }
        let i = self.queue.partition_point(|q| q.at <= c.at);
        self.queue.insert(i, c);
    }

    fn player_render(&mut self, cx: &mut Cx, frames: i64) {
        let mut inputs = std::mem::take(&mut self.inputs);
        inputs.clear();
        let fu = frames as usize;
        for i in 0..self.insts.len() {
            let e = &mut self.insts[i];
            let d = e.def;
            let path = match &d.input_bus {
                Some(b) if b.output_path >= 0 => b.output_path,
                _ => self.m.s_bus_root,
            };
            let Some(buf) = inputs.put(path, fu * 2) else {
                problem!(cx, "no room for mixer input {}", cx.s(path));
                continue;
            };
            e.render(cx, buf, frames);
            if !e.snap_out.is_empty() {
                let mut out = std::mem::take(&mut e.snap_out);
                for op in out.drain(..) {
                    snap_op(&mut self.graph, &mut self.snap_started, cx, op);
                }
                self.insts[i].snap_out = out;
            }
            let e = &mut self.insts[i];
            for k in 0..e.send_out.n {
                let (key, len) = (e.send_out.e[k].0, e.send_out.e[k].2);
                let Some(o) = inputs.put(key, fu * 2) else {
                    problem!(cx, "no room for mixer input {}", cx.s(key));
                    continue;
                };
                let v = &e.send_out.e[k].1;
                for f in 0..len {
                    o[f] = (o[f] as f64 + v[f] as f64) as f32;
                }
            }
        }
        self.inputs = inputs;
    }

    pub fn render(&mut self, sh: &Shared, out: &mut [f32]) {
        let frames = (out.len() / 2) as i64;
        let mut seen = std::mem::take(&mut self.seen);
        let mut slots = std::mem::take(&mut self.slots);
        let mut chunk = std::mem::take(&mut self.chunk);
        let mut snap_key = self.snap_key;
        let mut cx = Cx {
            m: self.m,
            sh,
            seen: &mut seen,
            slots: &mut slots,
            chunk: &mut chunk,
            snap_key: &mut snap_key,
        };
        while let Some(c) = sh.ring.pop() {
            if c.at < 0 || c.op == OP_FORGET || c.op == OP_BIND {
                self.apply(&mut cx, c);
            } else {
                self.queue_add(&mut cx, c);
            }
        }
        let mut done = 0i64;
        let mut scratch = std::mem::take(&mut self.scratch);
        while done < frames {
            while !self.queue.is_empty() && self.queue[0].at <= self.position {
                let c = self.queue.remove(0);
                self.apply(&mut cx, c);
            }
            let mut n = (frames - done).min(BLOCK as i64);
            if let Some(q) = self.queue.first() {
                n = n.min(q.at - self.position);
            }
            self.player_render(&mut cx, n);
            let inputs = std::mem::take(&mut self.inputs);
            self.graph
                .render(&mut cx, &inputs, n as usize, &mut scratch);
            self.inputs = inputs;
            let dst = &mut out[(done * 2) as usize..((done + n) * 2) as usize];
            match self.graph.master {
                None => dst.fill(0.0),
                Some(mi) => {
                    let m = &mut self.graph.buses[mi];
                    if m.out_mono {
                        for v in m.output[..(n * 2) as usize].iter_mut() {
                            *v = (*v as f64 * UPMIX) as f32;
                        }
                    }
                    dst.copy_from_slice(&m.output[..(n * 2) as usize]);
                }
            }
            done += n;
            self.position += n;
            // Ended ids; finished instances leave the player.
            let mut k = 0;
            while k < self.live.len() {
                let (id, serial) = self.live[k];
                if self
                    .insts
                    .iter()
                    .find(|e| e.serial == serial)
                    .is_none_or(|e| e.done)
                {
                    self.ended_add(id);
                    self.live.remove(k);
                } else {
                    k += 1;
                }
            }
            self.insts.retain(|e| !e.done);
        }
        self.scratch = scratch;
        self.chunk = chunk;
        self.seen = seen;
        self.slots = slots;
        self.snap_key = snap_key;
        sh.position.store(self.position, Ordering::Release);
    }
}
