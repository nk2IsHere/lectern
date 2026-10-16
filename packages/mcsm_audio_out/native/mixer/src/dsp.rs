//! FMOD's built-in DSPs as mcsm_audio rebuilt them (lib/src/mixer/dsp*.dart,
//! biquad.dart), operation for operation.

use crate::dmath::*;

pub const LOWPASS: i32 = 0;
pub const HIGHPASS: i32 = 1;
pub const ECHO: i32 = 2;
pub const FLANGE: i32 = 3;
pub const DISTORTION: i32 = 4;
pub const PARAMEQ: i32 = 5;
pub const LIMITER: i32 = 6;
pub const COMPRESSOR: i32 = 7;
pub const REVERB: i32 = 8;
pub const TREMOLO: i32 = 9;
pub const PAN: i32 = 10;
pub const THREEEQ: i32 = 11;

#[derive(Clone, Copy, Default)]
struct Biquad {
    b0: f64,
    b1: f64,
    b2: f64,
    a1: f64,
    a2: f64,
    x1: [f64; 2],
    x2: [f64; 2],
    y1: [f64; 2],
    y2: [f64; 2],
}

impl Biquad {
    fn new() -> Self {
        Biquad { b0: 1.0, ..Default::default() }
    }

    fn set(&mut self, fc: f64, q: f64, high: bool) {
        let f = dclamp(fc, 1.0, (RATE / 2) as f64 - 1.0);
        let w = 2.0 * PI * f / RATE_F;
        let c = w.cos();
        let al = w.sin() / (2.0 * q);
        let a0 = 1.0 + al;
        let b = if high { (1.0 + c) / 2.0 } else { (1.0 - c) / 2.0 };
        self.b0 = b / a0;
        self.b1 = (if high { -(1.0 + c) } else { 1.0 - c }) / a0;
        self.b2 = b / a0;
        self.a1 = -2.0 * c / a0;
        self.a2 = (1.0 - al) / a0;
    }

    fn peaking(&mut self, fc: f64, bandwidth: f64, gain_db: f64) {
        let f = dclamp(fc, 1.0, (RATE / 2) as f64 - 1.0);
        let w = 2.0 * PI * f / RATE_F;
        let c = w.cos();
        let al = w.sin() * dmax(bandwidth, 1e-3) / 2.0;
        let a = dpow(10.0, gain_db / 20.0);
        let a0 = 1.0 + al / a;
        self.b0 = (1.0 + al * a) / a0;
        self.b1 = -2.0 * c / a0;
        self.b2 = (1.0 - al * a) / a0;
        self.a1 = -2.0 * c / a0;
        self.a2 = (1.0 - al / a) / a0;
    }

    #[inline]
    fn tick(&mut self, ch: usize, x: f64) -> f64 {
        let y = self.b0 * x + self.b1 * self.x1[ch] + self.b2 * self.x2[ch] - self.a1 * self.y1[ch] - self.a2 * self.y2[ch];
        self.x2[ch] = self.x1[ch];
        self.x1[ch] = x;
        self.y2[ch] = self.y1[ch];
        self.y1[ch] = y;
        y
    }
}

fn butterworth4(k: usize) -> f64 {
    let a = if k == 0 { PI / 8.0 } else { 3.0 * PI / 8.0 };
    1.0 / (2.0 * opaque(a).cos())
}

fn comp_smooth() -> f64 {
    one_pole(opaque(2.0))
}

/// A stereo delay line (_Line).
struct Line {
    b: Vec<f32>,
    w: i64,
}

impl Line {
    fn new() -> Self {
        Line { b: vec![0.0; 2], w: 0 }
    }
    fn size(&mut self, frames: i64) {
        if self.b.len() as i64 >= (frames + 2) * 2 {
            return;
        }
        self.b = vec![0.0; ((frames + 2) * 2) as usize];
        self.w = 0;
    }
    #[inline]
    fn frames(&self) -> i64 {
        self.b.len() as i64 / 2
    }
    #[inline]
    fn write(&mut self, ch: usize, v: f64) {
        self.b[(self.w * 2) as usize + ch] = v as f32;
    }
    #[inline]
    fn read(&self, ch: usize, d: i64) -> f64 {
        let mut i = self.w - d;
        if i < 0 {
            i += self.frames();
        }
        self.b[(i * 2) as usize + ch] as f64
    }
    #[inline]
    fn advance(&mut self) {
        self.w += 1;
        if self.w == self.frames() {
            self.w = 0;
        }
    }
}

#[derive(Default, Clone, Copy)]
struct Shelf {
    b0: f64,
    b1: f64,
    b2: f64,
    a1: f64,
    a2: f64,
    x1: f64,
    x2: f64,
    y1: f64,
    y2: f64,
    flat: bool,
}

impl Shelf {
    fn set(&mut self, f: f64, db: f64) {
        self.flat = db.abs() < 1e-6;
        if self.flat {
            return;
        }
        let a = dpow(10.0, db / 40.0);
        let w = 2.0 * PI * dclamp(f, 20.0, 1000.0) / RATE_F;
        let c = w.cos();
        let al = w.sin() / 2.0 * SQRT2;
        let sq = 2.0 * a.sqrt() * al;
        let a0 = (a + 1.0) + (a - 1.0) * c + sq;
        self.b0 = a * ((a + 1.0) - (a - 1.0) * c + sq) / a0;
        self.b1 = 2.0 * a * ((a - 1.0) - (a + 1.0) * c) / a0;
        self.b2 = a * ((a + 1.0) - (a - 1.0) * c - sq) / a0;
        self.a1 = -2.0 * ((a - 1.0) + (a + 1.0) * c) / a0;
        self.a2 = ((a + 1.0) + (a - 1.0) * c - sq) / a0;
    }
    #[inline]
    fn tick(&mut self, x: f64) -> f64 {
        if self.flat {
            return x;
        }
        let y = self.b0 * x + self.b1 * self.x1 + self.b2 * self.x2 - self.a1 * self.y1 - self.a2 * self.y2;
        self.x2 = self.x1;
        self.x1 = x;
        self.y2 = self.y1;
        self.y1 = y;
        y
    }
}

const RV_LINES: usize = 8;
const RV_PRE: usize = 65536;
const RV_BASE: [i64; RV_LINES] = [1123, 1291, 1447, 1597, 1777, 1949, 2113, 2311];
const RV_DIFF: [usize; 4] = [142, 107, 379, 277];

struct Reverb {
    pre: Vec<f32>,
    pre_pos: i64,
    diff: [Vec<f32>; 4],
    diff_pos: [usize; 4],
    line: [Vec<f32>; RV_LINES],
    line_pos: [i64; RV_LINES],
    line_len: [i64; RV_LINES],
    gain: [f64; RV_LINES],
    damp: [f64; RV_LINES],
    lp: [f64; RV_LINES],
    shelf: Shelf,
    cut_state: [f64; 2],
    cut_a: f64,
    late_norm: f64,
    early_norm: f64,
    taps: &'static [f64],
}

fn rv_excess(t60: f64) -> f64 {
    const PX: [f64; 5] = [0.17, 0.5, 1.5, 3.0, 6.0];
    const PY: [f64; 5] = [0.2, 1.25, 2.15, 2.5, 2.75];
    let x = t60.ln();
    if x <= opaque(PX[0]).ln() {
        return PY[0];
    }
    for i in 1..5 {
        let x1 = opaque(PX[i]).ln();
        if x <= x1 {
            let x0 = opaque(PX[i - 1]).ln();
            return PY[i - 1] + (PY[i] - PY[i - 1]) * (x - x0) / (x1 - x0);
        }
    }
    PY[4]
}

fn rv_solve_damp(rho: f64, w: f64) -> f64 {
    if rho >= 0.9999 {
        return 0.0;
    }
    let c0 = w.cos();
    let r2 = rho * rho;
    let a = r2 - 1.0;
    let b = 2.0 - 2.0 * r2 * c0;
    let c = r2 - 1.0;
    let disc = b * b - 4.0 * a * c;
    if disc < 0.0 || a == 0.0 {
        return 0.0;
    }
    let d1 = (-b + disc.sqrt()) / (2.0 * a);
    let d2 = (-b - disc.sqrt()) / (2.0 * a);
    for d in [d1, d2] {
        if d >= 0.0 && d < 1.0 {
            return d;
        }
    }
    0.0
}

enum State {
    Lowpass([Biquad; 2]),
    ThreeEq { low: [Biquad; 2], mid: [Biquad; 4], high: [Biquad; 2] },
    One(Biquad),
    Distortion,
    /// The source's direction (degrees) and distance (the event's 3D
    /// attributes relative to the listener).
    Pan { az: f64, dist: f64 },
    Compressor { use_sidechain: bool, env: f64, gr: f64 },
    Limiter { g: [f64; 2], fresh: bool },
    Tremolo { t: f64 },
    Echo { line: Line, d: i64, quiet: i64 },
    Flange { line: Line, phase: f64, quiet: i64 },
    Reverb(Box<Reverb>),
}

pub struct Dsp {
    pub kind: i32,
    pub p: Vec<f64>,
    st: State,
}

const D_LOWPASS: &[f64] = &[5000.0, 1.0];
const D_HIGHPASS: &[f64] = &[5000.0, 1.0];
const D_ECHO: &[f64] = &[500.0, 50.0, 0.0, 0.0];
const D_FLANGE: &[f64] = &[50.0, 1.0, 0.1];
const D_DISTORTION: &[f64] = &[0.5];
const D_PARAMEQ: &[f64] = &[8000.0, 1.0, 0.0];
const D_LIMITER: &[f64] = &[10.0, 0.0, 0.0, 0.0];
const D_COMP: &[f64] = &[0.0, 2.5, 20.0, 100.0, 0.0];
const D_REVERB: &[f64] = &[1500.0, 20.0, 40.0, 5000.0, 50.0, 100.0, 100.0, 250.0, 0.0, 20000.0, 50.0, -6.0, 0.0];
const D_TREMOLO: &[f64] = &[5.0, 1.0, 0.0, 0.0, 0.5, 0.0, 0.0, 0.0];
const D_PAN: &[f64] = &[
    1.0, 0.0, 0.0, 360.0, 0.0, 0.0, 1.0, 60.0, 0.0, 255.0, 0.0, 0.0, 1.0, 20.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 3.0,
];
const D_EQ3: &[f64] = &[0.0, 0.0, 0.0, 400.0, 4000.0, 1.0];

/// Compressors' sidechain keys (MixerGraph.sidechain): each compressor's
/// key is a buffer of [pool] or none. As in Dart, one tap hands the same
/// buffer to every target that has none yet, so a later tap adds into a
/// shared buffer once per target.
#[derive(Default)]
pub struct Keys {
    pub slot: Vec<Option<usize>>,
    pub pool: Vec<Vec<f32>>,
}

impl Keys {
    /// A buffer no key holds, holding [buf].
    pub fn alloc(&mut self, buf: &[f32]) -> usize {
        let free = (0..self.pool.len()).find(|i| !self.slot.contains(&Some(*i)));
        let i = match free {
            Some(i) => i,
            None => {
                self.pool.push(Vec::new());
                self.pool.len() - 1
            }
        };
        self.pool[i].clear();
        self.pool[i].extend_from_slice(buf);
        i
    }
}

impl Dsp {
    /// A PAN DSP's source position relative to the listener.
    pub fn set_spatial(&mut self, azimuth: f64, distance: f64) {
        if let State::Pan { az, dist } = &mut self.st {
            *az = azimuth;
            *dist = distance;
        }
    }

    pub fn new(kind: i32, taps: &'static [f64]) -> Option<Dsp> {
        let (dflt, st) = match kind {
            LOWPASS => (D_LOWPASS, State::Lowpass([Biquad::new(); 2])),
            HIGHPASS => (D_HIGHPASS, State::One(Biquad::new())),
            PARAMEQ => (D_PARAMEQ, State::One(Biquad::new())),
            ECHO => (D_ECHO, State::Echo { line: Line::new(), d: 1, quiet: 1 << 30 }),
            FLANGE => {
                let mut line = Line::new();
                line.size(960 + 2);
                (D_FLANGE, State::Flange { line, phase: 0.0, quiet: 1 << 30 })
            }
            DISTORTION => (D_DISTORTION, State::Distortion),
            LIMITER => (D_LIMITER, State::Limiter { g: [1.0; 2], fresh: true }),
            COMPRESSOR => (D_COMP, State::Compressor { use_sidechain: false, env: 0.0, gr: 0.0 }),
            REVERB => (
                D_REVERB,
                State::Reverb(Box::new(Reverb {
                    pre: vec![0.0; RV_PRE],
                    pre_pos: 0,
                    diff: RV_DIFF.map(|n| vec![0.0; n]),
                    diff_pos: [0; 4],
                    line: RV_BASE.map(|n| vec![0.0; (n as f64 * 1.2).ceil() as usize + 1]),
                    line_pos: [0; RV_LINES],
                    line_len: [0; RV_LINES],
                    gain: [0.0; RV_LINES],
                    damp: [0.0; RV_LINES],
                    lp: [0.0; RV_LINES],
                    shelf: Shelf::default(),
                    cut_state: [0.0; 2],
                    cut_a: 1.0,
                    late_norm: 1.0,
                    early_norm: 1.0,
                    taps,
                })),
            ),
            TREMOLO => (D_TREMOLO, State::Tremolo { t: 0.0 }),
            PAN => (D_PAN, State::Pan { az: 0.0, dist: 0.0 }),
            THREEEQ => (
                D_EQ3,
                State::ThreeEq { low: [Biquad::new(); 2], mid: [Biquad::new(); 4], high: [Biquad::new(); 2] },
            ),
            _ => return None,
        };
        let mut d = Dsp { kind, p: dflt.to_vec(), st };
        match kind {
            LOWPASS | THREEEQ | HIGHPASS | PARAMEQ | ECHO | REVERB => d.changed(0),
            LIMITER => {
                let g = db_gain(d.p[1]);
                if let State::Limiter { g: gg, .. } = &mut d.st {
                    *gg = [g, g];
                }
            }
            _ => {}
        }
        Some(d)
    }

    pub fn nparams(&self) -> usize {
        self.p.len()
    }

    pub fn set(&mut self, index: usize, value: f64) {
        if index >= self.p.len() {
            return;
        }
        if self.p[index] == value {
            return;
        }
        self.p[index] = value;
        self.changed(index);
    }

    fn changed(&mut self, index: usize) {
        let p = &self.p;
        match &mut self.st {
            State::Lowpass(s) => {
                for (k, b) in s.iter_mut().enumerate() {
                    b.set(p[0], butterworth4(k) * p[1], false);
                }
            }
            State::ThreeEq { low, mid, high } => {
                let q = 1.0 / SQRT2;
                for b in low.iter_mut() {
                    b.set(p[3], q, false);
                }
                mid[0].set(p[3], q, true);
                mid[1].set(p[3], q, true);
                mid[2].set(p[4], q, false);
                mid[3].set(p[4], q, false);
                for b in high.iter_mut() {
                    b.set(p[4], q, true);
                }
            }
            State::One(b) => {
                if self.kind == HIGHPASS {
                    b.set(p[0], dmax(p[1], 0.01), true);
                } else {
                    b.peaking(p[0], p[1], p[2]);
                }
            }
            State::Limiter { g, fresh } => {
                if index == 1 && *fresh {
                    let v = db_gain(p[1]);
                    *g = [v, v];
                }
            }
            State::Echo { line, d, .. } => {
                if index == 0 {
                    *d = dround(p[0] * RATE_F / 1000.0).max(1);
                    line.size(*d);
                }
            }
            State::Reverb(r) => rv_update(r, p),
            _ => {}
        }
    }

    pub fn use_sidechain(&self) -> bool {
        matches!(self.st, State::Compressor { use_sidechain: true, .. })
    }
    pub fn set_use_sidechain(&mut self, on: bool) {
        if let State::Compressor { use_sidechain, .. } = &mut self.st {
            *use_sidechain = on;
        }
    }
    pub fn is_compressor(&self) -> bool {
        self.kind == COMPRESSOR
    }

    /// Sound held inside that silence would bring out.
    pub fn ringing(&self) -> bool {
        match &self.st {
            State::Echo { d, quiet, .. } => quiet < d,
            State::Flange { quiet, .. } => *quiet < 960 + 2,
            _ => false,
        }
    }

    /// [frames] of silence went by unprocessed. [keyed]: a compressor has a
    /// sidechain key. True when a compressor's key is to be dropped.
    pub fn idle(&mut self, frames: i64, keyed: bool) -> bool {
        let p = &self.p;
        match &mut self.st {
            State::Compressor { use_sidechain, env, gr } => {
                if *use_sidechain && keyed {
                    return false;
                }
                *env *= dpow(1.0 - one_pole(p[3] / 2.0), frames as f64);
                *gr *= dpow(1.0 - comp_smooth(), frames as f64);
                return true;
            }
            State::Limiter { g, fresh } => {
                *fresh = false;
                let up = (frames as f64 / (dmax(p[0], 0.01) * 1e-3 * RATE_F)).exp();
                for gg in g.iter_mut() {
                    *gg = dmin(1.0, *gg * up);
                }
            }
            State::Tremolo { t } => *t += frames as f64 / RATE_F,
            State::Echo { quiet, .. } => *quiet += frames,
            State::Flange { quiet, phase, .. } => {
                *quiet += frames;
                let inc = (p[2] / RATE_F) as f32 as f64;
                let mut ph = *phase;
                for _ in 0..frames {
                    ph = (ph + inc) as f32 as f64;
                    if ph >= 1.0 {
                        ph = (ph - 1.0) as f32 as f64;
                    }
                }
                *phase = ph;
            }
            _ => {}
        }
        false
    }

    /// Processes [frames] of [buf] (stereo, in place); [mono]: held
    /// dual-mono. Returns whether the output is still mono.
    /// [key]: a compressor's sidechain key this block. (A compressor's key is
    /// dropped by the caller afterwards.)
    pub fn process(&mut self, buf: &mut [f32], frames: usize, mono: bool, key: Option<&[f32]>) -> bool {
        let p = &self.p;
        match &mut self.st {
            State::Lowpass(s) => {
                if p[0] >= 22000.0 && p[1] <= 1.0 {
                    return mono;
                }
                for i in 0..frames {
                    for ch in 0..2 {
                        let x = buf[i * 2 + ch] as f64;
                        let y0 = s[0].tick(ch, x);
                        buf[i * 2 + ch] = s[1].tick(ch, y0) as f32;
                    }
                }
                mono
            }
            State::ThreeEq { low, mid, high } => {
                let (gl, gm, gh) = (db_gain(p[0]), db_gain(p[1]), db_gain(p[2]));
                for i in 0..frames {
                    for ch in 0..2 {
                        let x = buf[i * 2 + ch] as f64;
                        let l0 = low[0].tick(ch, x);
                        let lo = low[1].tick(ch, l0);
                        let mut m = x;
                        for b in mid.iter_mut() {
                            m = b.tick(ch, m);
                        }
                        let h0 = high[0].tick(ch, x);
                        let hi = high[1].tick(ch, h0);
                        buf[i * 2 + ch] = (gl * lo + gm * m + gh * hi) as f32;
                    }
                }
                mono
            }
            State::Pan { az, dist } => {
                let th = (dclamp(p[1], -100.0, 100.0) + 100.0) / 200.0 * PI / 2.0;
                let k = if mono { 1.0 } else { SQRT2 };
                let (l, r) = (k * th.cos(), k * th.sin());
                let blend = p[17];
                if p[0] != 2.0 || blend <= 0.0 {
                    for i in 0..frames {
                        buf[i * 2] = (buf[i * 2] as f64 * l) as f32;
                        buf[i * 2 + 1] = (buf[i * 2 + 1] as f64 * r) as f32;
                    }
                    return false;
                }
                let g = crate::spatial::gains(p, *az, *dist, mono);
                let b = if blend > 1.0 { 1.0 } else { blend };
                let d2 = 1.0 - b;
                let ll = g[0] * b + d2 * l;
                let rr = g[3] * b + d2 * r;
                let (rl, lr) = (g[1] * b, g[2] * b);
                if mono {
                    let mr = lr + d2 * r;
                    for i in 0..frames {
                        buf[i * 2] = (buf[i * 2] as f64 * ll) as f32;
                        buf[i * 2 + 1] = (buf[i * 2 + 1] as f64 * mr) as f32;
                    }
                    return false;
                }
                for i in 0..frames {
                    let (x, y) = (buf[i * 2] as f64, buf[i * 2 + 1] as f64);
                    buf[i * 2] = (x * ll + y * rl) as f32;
                    buf[i * 2 + 1] = (x * lr + y * rr) as f32;
                }
                false
            }
            State::One(b) => {
                if self.kind == PARAMEQ && p[2] == 0.0 {
                    return mono;
                }
                for i in 0..frames * 2 {
                    buf[i] = b.tick(i & 1, buf[i] as f64) as f32;
                }
                mono
            }
            State::Distortion => {
                let l = dclamp(p[0], 0.0, 0.9999);
                if l == 0.0 {
                    return mono;
                }
                let k = 2.0 * l / (1.0 - l);
                for v in buf[..frames * 2].iter_mut() {
                    let x = *v as f64;
                    *v = ((1.0 + k) * x / (1.0 + k * x.abs())) as f32;
                }
                mono
            }
            State::Compressor { use_sidechain, env, gr } => {
                let keyed = *use_sidechain;
                let aa = one_pole(p[2] / 2.0);
                let ar = one_pole(p[3] / 2.0);
                let s = 1.0 - 1.0 / dmax(1.0, p[1]);
                let (thr, makeup) = (p[0], p[4]);
                let smooth = comp_smooth();
                let kbuf: Option<&[f32]> = if keyed { key } else { None };
                let (mut e_v, mut g_v) = (*env, *gr);
                for i in 0..frames {
                    let e = if keyed {
                        match kbuf {
                            None => 0.0,
                            Some(kb) => {
                                let (l, r) = (kb[i * 2] as f64, kb[i * 2 + 1] as f64);
                                l * l + r * r
                            }
                        }
                    } else {
                        let (l, r) = (buf[i * 2] as f64, buf[i * 2 + 1] as f64);
                        if mono {
                            l * l
                        } else {
                            l * l + r * r
                        }
                    };
                    e_v += (e - e_v) * (if e > e_v { aa } else { ar });
                    let lvl = 10.0 * (e_v + 1e-30).ln() / LN10;
                    let g_r = if lvl > thr { s * (lvl - thr) } else { 0.0 };
                    g_v += (g_r - g_v) * smooth;
                    let g = dpow(10.0, (makeup - g_v) / 20.0);
                    buf[i * 2] = (buf[i * 2] as f64 * g) as f32;
                    buf[i * 2 + 1] = (buf[i * 2 + 1] as f64 * g) as f32;
                }
                *env = e_v;
                *gr = g_v;
                mono
            }
            State::Limiter { g, fresh } => {
                *fresh = false;
                let c = db_gain(p[1]);
                let up = (1.0 / (dmax(p[0], 0.01) * 1e-3 * RATE_F)).exp();
                let pre = db_gain(p[2]);
                let linked = p[3] >= 0.5;
                for i in 0..frames {
                    let mut a0 = (buf[i * 2] as f64 * pre).abs();
                    let mut a1 = (buf[i * 2 + 1] as f64 * pre).abs();
                    if linked {
                        a0 = dmax(a0, a1);
                        a1 = a0;
                    }
                    for ch in 0..2 {
                        let a = if ch == 0 { a0 } else { a1 };
                        let t = if a > c { c / a } else { 1.0 };
                        let gg = g[ch];
                        g[ch] = if t < gg { t } else { dmin(t, gg * up) };
                        buf[i * 2 + ch] = (buf[i * 2 + ch] as f64 * (pre * g[ch])) as f32;
                    }
                }
                mono
            }
            State::Tremolo { t } => {
                let f = dmax(p[0], 0.1);
                let depth = dclamp(p[1], 0.0, 1.0);
                let (ph, spread) = (p[6], p[7] / 4.0);
                for i in 0..frames {
                    let pp = *t * f + ph;
                    let gl = 1.0 - depth + depth * trem_lfo(p, pp + spread);
                    let gr = if spread == 0.0 { gl } else { 1.0 - depth + depth * trem_lfo(p, pp - spread) };
                    buf[i * 2] = (buf[i * 2] as f64 * gl) as f32;
                    buf[i * 2 + 1] = (buf[i * 2 + 1] as f64 * gr) as f32;
                    *t += 1.0 / RATE_F;
                }
                mono && spread == 0.0
            }
            State::Echo { line, d, quiet } => {
                let fb = dclamp(p[1], 0.0, 100.0) / 100.0;
                let (dry, wet) = (db_gain(p[2]), db_gain(p[3]));
                for i in 0..frames {
                    let mut loud = false;
                    for ch in 0..2 {
                        let x = buf[i * 2 + ch] as f64;
                        let out = line.read(ch, *d);
                        let w = x + fb * out;
                        line.write(ch, w);
                        if w.abs() > 1e-9 {
                            loud = true;
                        }
                        buf[i * 2 + ch] = (dry * x + wet * out) as f32;
                    }
                    line.advance();
                    *quiet = if loud { 0 } else { *quiet + 1 };
                }
                mono
            }
            State::Flange { line, phase, quiet } => {
                let mix = dclamp(p[0], 0.0, 100.0) / 100.0;
                let inc = (p[2] / RATE_F) as f32 as f64;
                let mut ph = *phase;
                for i in 0..frames {
                    let dl = (960 / 2) as f64 * (1.0 - (2.0 * PI * ph).cos());
                    let k = dfloor(dl);
                    let fr = dl - k as f64;
                    let mut loud = false;
                    for ch in 0..2 {
                        let x = buf[i * 2 + ch] as f64;
                        line.write(ch, x);
                        if x.abs() > 1e-9 {
                            loud = true;
                        }
                        let (a, b) = (line.read(ch, k), line.read(ch, k + 1));
                        buf[i * 2 + ch] = ((1.0 - mix) * x + mix * (a + (b - a) * fr)) as f32;
                    }
                    line.advance();
                    *quiet = if loud { 0 } else { *quiet + 1 };
                    ph = (ph + inc) as f32 as f64;
                    if ph >= 1.0 {
                        ph = (ph - 1.0) as f32 as f64;
                    }
                }
                *phase = ph;
                mono
            }
            State::Reverb(r) => {
                rv_process(r, p, buf, frames);
                false
            }
        }
    }
}

fn trem_lfo(p: &[f64], pp: f64) -> f64 {
    let mut p0 = dmod(pp, 1.0);
    if p0 < 0.0 {
        p0 += 1.0;
    }
    let d = dclamp(p[4], 0.01, 0.99);
    let mut v = if d >= 0.5 {
        let r = 1.0 - d;
        if p0 < r {
            p0 / r
        } else if p0 < d {
            1.0
        } else {
            (1.0 - p0) / r
        }
    } else if p0 < d {
        p0 / d
    } else if p0 < 2.0 * d {
        (2.0 * d - p0) / d
    } else {
        0.0
    };
    let sine = 0.5 - 0.5 * (PI * v).cos();
    v += (sine - v) * dclamp(p[2], 0.0, 1.0);
    let sq = dclamp(p[5], 0.0, 1.0);
    if sq > 0.0 {
        v += ((if v < 0.5 { 0.0 } else { 1.0 }) - v) * sq;
    }
    v
}

fn rv_update(r: &mut Reverb, p: &[f64]) {
    let t60 = dmax(p[0], 100.0) / 1000.0;
    let density = dclamp(p[6], 0.0, 100.0) / 100.0;
    let ratio = dclamp(p[4], 10.0, 100.0) / 100.0;
    let w = 2.0 * PI * dclamp(p[3], 20.0, 20000.0) / RATE_F;
    for i in 0..RV_LINES {
        let len = dround(RV_BASE[i] as f64 * (0.6 + 0.4 * density));
        r.line_len[i] = len;
        let g = dpow(10.0, (-3 * len) as f64 / (t60 * RATE_F));
        r.gain[i] = g;
        let g_ref = dpow(10.0, (-3 * len) as f64 / (t60 * ratio * RATE_F));
        let rho = dclamp(g_ref / g, 0.0, 1.0);
        r.damp[i] = rv_solve_damp(rho, w);
    }
    r.shelf.set(p[7], p[8]);
    r.cut_a = 1.0 - (-2.0 * PI * dclamp(p[9], 20.0, 20000.0) / RATE_F).exp();
    let mut e = 0.0;
    for g in r.gain {
        e += g * g / (1.0 - g * g) / RV_LINES as f64;
    }
    let target = dpow(10.0, opaque(0.45));
    r.late_norm = (target / e).sqrt() / db_gain(rv_excess(t60));
    let mut es = 0.0;
    for k in 0..r.taps.len() / 3 {
        let gl = r.taps[k * 3 + 1];
        es += gl * gl;
    }
    r.early_norm = (target / es).sqrt();
}

fn rv_process(r: &mut Reverb, p: &[f64], buf: &mut [f32], frames: usize) {
    let (wet, dry) = (db_gain(p[11]), db_gain(p[12]));
    let mix = dclamp(p[10], 0.0, 100.0) / 100.0;
    let ge = (mix * PI / 2.0).cos() * r.early_norm * wet;
    let gl = (mix * PI / 2.0).sin() * r.late_norm * wet;
    let early = dround(dclamp(p[1], 0.0, 300.0) * RATE_F / 1000.0);
    let shortest = *r.line_len.iter().min().unwrap();
    let late = (early + dround(dclamp(p[2], 0.0, 100.0) * RATE_F / 1000.0) - shortest).max(0);
    let diffusion = 0.7 * dclamp(p[5], 0.0, 100.0) / 100.0;
    let cut = p[9] < 20000.0;
    let s = 1.0 / (RV_LINES as f64).sqrt();
    let mask = (RV_PRE - 1) as i64;
    let mut y = [0.0f64; RV_LINES];
    let ntaps = r.taps.len() / 3;
    for i in 0..frames {
        let (l0, r0) = (buf[i * 2] as f64, buf[i * 2 + 1] as f64);
        r.pre[r.pre_pos as usize] = r.shelf.tick((l0 + r0) / 2.0) as f32;
        let (mut el, mut er) = (0.0, 0.0);
        if ge != 0.0 {
            for k in 0..ntaps {
                let (t, a, b) = (r.taps[k * 3], r.taps[k * 3 + 1], r.taps[k * 3 + 2]);
                let v = r.pre[((r.pre_pos - (early + dround(t * RATE_F / 1000.0))) & mask) as usize] as f64;
                el += a * v;
                er += b * v;
            }
        }
        let mut x = r.pre[((r.pre_pos - late) & mask) as usize] as f64;
        for k in 0..4 {
            let pp = r.diff_pos[k];
            let z = r.diff[k][pp] as f64;
            let v = x + diffusion * z;
            r.diff[k][pp] = v as f32;
            x = z - diffusion * v;
            r.diff_pos[k] = (pp + 1) % RV_DIFF[k];
        }
        let (mut ll, mut lr) = (0.0, 0.0);
        for j in 0..RV_LINES {
            let n = r.line[j].len() as i64;
            let out = r.line[j][imod(r.line_pos[j] - r.line_len[j], n) as usize] as f64;
            r.lp[j] = (1.0 - r.damp[j]) * out + r.damp[j] * r.lp[j];
            y[j] = r.lp[j] * r.gain[j];
            ll += (if j % 2 == 0 { 1.0 } else { -1.0 }) * y[j];
            lr += (if j % 4 < 2 { 1.0 } else { -1.0 }) * y[j];
        }
        let mut h = 1;
        while h < RV_LINES {
            let mut a = 0;
            while a < RV_LINES {
                for j in a..a + h {
                    let (u, v) = (y[j], y[j + h]);
                    y[j] = u + v;
                    y[j + h] = u - v;
                }
                a += h << 1;
            }
            h <<= 1;
        }
        for j in 0..RV_LINES {
            let n = r.line[j].len() as i64;
            let at = imod(r.line_pos[j], n) as usize;
            r.line[j][at] = (y[j] * s + x * (if j % 2 == 0 { 1.0 } else { -1.0 })) as f32;
            r.line_pos[j] = imod(r.line_pos[j] + 1, n);
        }
        let mut wl = ge * el + gl * ll * s;
        let mut wr = ge * er + gl * lr * s;
        if cut {
            r.cut_state[0] += (wl - r.cut_state[0]) * r.cut_a;
            wl = r.cut_state[0];
            r.cut_state[1] += (wr - r.cut_state[1]) * r.cut_a;
            wr = r.cut_state[1];
        }
        buf[i * 2] = (dry * l0 + wl) as f32;
        buf[i * 2 + 1] = (dry * r0 + wr) as f32;
        r.pre_pos = (r.pre_pos + 1) & mask;
    }
}
