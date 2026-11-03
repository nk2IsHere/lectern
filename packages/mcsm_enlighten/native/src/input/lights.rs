//! The lights the input job evaluates per point group (formats/s2/enlighten.md
//! "Lights as the input job takes them", "Input lighting"): their SDK
//! structs, the falloff and cone tables, and each kind's four-point term.

use super::{FALLOFF_A, FALLOFF_B, INV_255};
use crate::enl::{f32_at, u32_at};

/// An Enlighten light as the update makes it (the SDK struct the input job
/// gets; formats/s2/enlighten.md "Lights as the input job takes them"), in
/// the types the shipped scenes feed.
#[derive(Clone, Debug)]
pub enum Light {
    /// SDK type 1 (Telltale point): position, linear colour (w 1), inner
    /// radius (+0x30), radius (+0x34) and the 16-entry falloff table (+0x38).
    Point {
        pos: [f32; 3],
        colour: [f32; 4],
        r0: f32,
        radius: f32,
        falloff: [f32; 16],
    },
    /// SDK type 2 (Telltale directional): the direction as stored (+0x10,
    /// already pointing away from the light), linear colour (+0x20) and the
    /// flag word at +0x30 (all ones: the visibility is one byte per cluster).
    Directional {
        dir: [f32; 3],
        colour: [f32; 4],
        per_cluster_vis: bool,
    },
    /// SDK type 0 (Telltale spot): position (+0x10), direction (+0x20),
    /// colour (+0x30), inner radius (+0x40), radius (+0x44), the full outer
    /// and inner cone angles in radians (+0x48, +0x4c), falloff table
    /// (+0x50).
    Spot {
        pos: [f32; 3],
        dir: [f32; 3],
        colour: [f32; 4],
        r0: f32,
        radius: f32,
        outer: f32,
        inner: f32,
        falloff: [f32; 16],
    },
}

impl Light {
    /// From the SDK struct (0x40 bytes, 0x60 for a spot, as the oracle
    /// dumps it); `falloff` is the table its pointer points at (point +0x38,
    /// spot +0x50).
    pub fn from_sdk(b: &[u8], falloff: Option<[f32; 16]>) -> Option<Light> {
        let f = |o: usize| f32_at(b, o);
        match u32_at(b, 0) {
            1 => Some(Light::Point {
                pos: [f(0x10), f(0x14), f(0x18)],
                colour: [f(0x20), f(0x24), f(0x28), f(0x2c)],
                r0: f(0x30),
                radius: f(0x34),
                falloff: falloff?,
            }),
            0 if b.len() >= 0x50 => Some(Light::Spot {
                pos: [f(0x10), f(0x14), f(0x18)],
                dir: [f(0x20), f(0x24), f(0x28)],
                colour: [f(0x30), f(0x34), f(0x38), f(0x3c)],
                r0: f(0x40),
                radius: f(0x44),
                outer: f(0x48),
                inner: f(0x4c),
                falloff: falloff?,
            }),
            2 => Some(Light::Directional {
                dir: [f(0x10), f(0x14), f(0x18)],
                colour: [f(0x20), f(0x24), f(0x28), f(0x2c)],
                per_cluster_vis: u32_at(b, 0x30) != 0,
            }),
            _ => None,
        }
    }
}

/// GenerateUnrealCompatibleLightFalloffTable: entry i =
/// (1 − min(x_i², 1))^e with x_i² = (15 − i)/(14 i) (x_0 = x_1 = 1; the exe
/// keeps the x_i as a constant table) and e = `EnvLight - Distance Falloff`.
pub fn falloff_table(exponent: f32) -> [f32; 16] {
    let mut t = [0f32; 16];
    for (i, v) in t.iter_mut().enumerate() {
        let x = if i < 2 {
            1.0f32
        } else {
            ((15 - i) as f64 / (14 * i) as f64).sqrt() as f32
        };
        let x2 = x * x;
        let base = 1.0 - if x2 >= 1.0 { 1.0 } else { x2 };
        *v = if exponent == 2.0 {
            base * base
        } else if exponent == 1.0 {
            base
        } else {
            libm::powf(base, exponent)
        };
    }
    t
}

/// One light with the visibility the update copies for it (for a
/// directional light one byte per cluster, 0..255; for others one bit per
/// point; None = fully visible).
pub struct LitLight<'a> {
    pub light: &'a Light,
    pub vis: Option<&'a [u8]>,
}

/// A spot light as the input job prepares it: the distance
/// falloff as a point light's, and a 33-entry table of the cone (entry 0
/// zero, entry i the value at cos = outer + (i − 1)·step, step = (1 −
/// outer)/31: ((x − outer)/(inner − outer))² inside the inner cone's edge,
/// else 1), indexed without interpolation.
pub(super) struct SpotPrep {
    k: f32,
    table: [[f32; 2]; 17],
    cone: [f32; 33],
    inv_step: f32,
    bias: f32,
}

pub(super) fn prep_spot(
    r0: f32,
    radius: f32,
    outer: f32,
    inner: f32,
    falloff: &[f32; 16],
) -> SpotPrep {
    let co = libm::cosf(outer * 0.5);
    let ci = libm::cosf(inner * 0.5);
    let step = crate::sse::max((1.0 - co) * (1.0 / 31.0), 0.001);
    let inv_range = 1.0 / crate::sse::max(ci - co, 0.001);
    let inv_step = 1.0 / step;
    let mut cone = [0f32; 33];
    let mut x = co;
    for c in cone.iter_mut().skip(1) {
        *c = if x < ci {
            let t = (-co + x) * inv_range;
            t * t
        } else {
            1.0
        };
        x += step;
    }
    let mut table = [[0f32; 2]; 17];
    for i in 0..15 {
        table[i] = [falloff[i], falloff[i + 1]];
    }
    table[15] = [falloff[15], falloff[15]];
    table[16] = [falloff[15], falloff[15]];
    SpotPrep {
        k: if radius > r0 {
            1.0 / (radius - r0)
        } else {
            1.0
        },
        table,
        cone,
        inv_step,
        bias: inv_step * -co + 1.0,
    }
}

#[allow(clippy::too_many_arguments)]
pub(super) fn eval_spot(
    l: &LitLight,
    pos: &[f32; 3],
    dir: &[f32; 3],
    colour: &[f32; 4],
    r0: f32,
    sp: &SpotPrep,
    g: &Group,
    acc: &mut [f32; 4],
) {
    let nib = match l.vis {
        Some(v) => v.get(g.index >> 1).copied().unwrap_or(0xff) >> (4 * (g.index & 1)),
        None => 0xff,
    };
    let sd = [
        dir[0] * sp.inv_step,
        dir[1] * sp.inv_step,
        dir[2] * sp.inv_step,
    ];
    let mut lane = [0f32; 4];
    for p in 0..4 {
        let dx = g.x[p] - pos[0];
        let dy = g.y[p] - pos[1];
        let dz = g.z[p] - pos[2];
        let d2 = (dy * dy + dx * dx) + dz * dz;
        let inv = 1.0 / d2.sqrt();
        let a = ((sd[1] * dy + sd[0] * dx) + sd[2] * dz) * inv + sp.bias;
        let ai = crate::sse::min(32.0, crate::sse::max(0.0, a)) as i32;
        let cone = sp.cone[ai.clamp(0, 32) as usize];
        let u = crate::sse::max(0.0, inv * d2 - r0) * sp.k;
        let f = crate::sse::max(crate::sse::min(FALLOFF_B / (u * u + FALLOFF_A), 16.0), 0.0);
        let i = (f as i32).clamp(0, 16) as usize;
        let t = sp.table[i];
        let fall = (t[1] - t[0]) * (f - i as f32) + t[0];
        let ndl = crate::sse::max(((g.n[1] * dy + g.n[0] * dx) + g.n[2] * dz) * inv, 0.0);
        lane[p] = if nib & (1 << p) != 0 {
            ndl * cone * fall
        } else {
            0.0
        };
    }
    let s = lanes_sum_quarter(lane);
    for c in 0..4 {
        acc[c] += s * colour[c];
    }
}

fn lanes_sum_quarter(v: [f32; 4]) -> f32 {
    let q = [v[0] * 0.25, v[1] * 0.25, v[2] * 0.25, v[3] * 0.25];
    (q[1] + q[3]) + (q[0] + q[2])
}

pub(super) struct Group {
    pub(super) x: [f32; 4],
    pub(super) y: [f32; 4],
    pub(super) z: [f32; 4],
    pub(super) n: [f32; 3],
    pub(super) index: usize,
    pub(super) cluster: usize,
}

pub(super) fn eval_directional(
    l: &LitLight,
    dir: &[f32; 3],
    colour: &[f32; 4],
    per_cluster: bool,
    g: &Group,
    acc: &mut [f32; 4],
) {
    let d = (dir[1] * g.n[1] + dir[0] * g.n[0]) + dir[2] * g.n[2];
    let mut lane = [d; 4];
    if let (Some(v), false) = (l.vis, per_cluster) {
        let nib = v.get(g.index >> 1).copied().unwrap_or(0xff) >> (4 * (g.index & 1));
        for (k, x) in lane.iter_mut().enumerate() {
            if nib & (1 << k) == 0 {
                *x = 0.0;
            }
        }
    }
    let vis = match (l.vis, per_cluster) {
        (Some(v), true) => v.get(g.cluster).copied().unwrap_or(255) as f32 * INV_255,
        _ => 1.0,
    };
    let s = lanes_sum_quarter(lane.map(|x| crate::sse::max(x, 0.0) * vis));
    for c in 0..4 {
        acc[c] += s * colour[c];
    }
}

#[allow(clippy::too_many_arguments)]
pub(super) fn eval_point(
    l: &LitLight,
    pos: &[f32; 3],
    colour: &[f32; 4],
    r0: f32,
    k: f32,
    table: &[[f32; 2]; 17],
    g: &Group,
    acc: &mut [f32; 4],
) {
    let mut lane = [0f32; 4];
    let nib = match l.vis {
        Some(v) => v.get(g.index >> 1).copied().unwrap_or(0xff) >> (4 * (g.index & 1)),
        None => 0xff,
    };
    for p in 0..4 {
        let dx = g.x[p] - pos[0];
        let dy = g.y[p] - pos[1];
        let dz = g.z[p] - pos[2];
        let d2 = (dy * dy + dx * dx) + dz * dz;
        let inv = 1.0 / d2.sqrt();
        let dist = inv * d2;
        let u = crate::sse::max(0.0, dist - r0) * k;
        let f = FALLOFF_B / (u * u + FALLOFF_A);
        let f = crate::sse::max(crate::sse::min(f, 16.0), 0.0);
        let i = (f as i32).clamp(0, 16) as usize;
        let frac = f - i as f32;
        let t = table[i];
        let fall = (t[1] - t[0]) * frac + t[0];
        let ndl = crate::sse::max(((g.n[1] * dy + g.n[0] * dx) + g.n[2] * dz) * inv, 0.0);
        lane[p] = if nib & (1 << p) != 0 { ndl * fall } else { 0.0 };
    }
    let s = lanes_sum_quarter(lane);
    for c in 0..4 {
        acc[c] += s * colour[c];
    }
}
