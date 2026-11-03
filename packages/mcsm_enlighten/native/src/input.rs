//! The input lighting job (EnlightenInputLightingJob 0x1401f8ba0):
//! DoDirectInputLighting (0x1401e5d20) lights every input point group and
//! averages the groups of each cluster into the incident lighting buffer;
//! the bounce add (0x1401ef900 → 0x1401e8050) turns incident lighting,
//! materials and the last solve's bounce into the input lighting buffer,
//! whose tree entries 0x140b14e50 then fills. Traced in
//! docs/formats/enlighten.md "Input lighting". Plain IEEE float maths
//! (docs/memory/feedback-middleware-math.md); the exe's light culling
//! (cluster-group and cluster boxes, normal cones) only skips lights whose
//! contribution is zero and is not reproduced.
//!
//! InputWorkspacePrecomp tables used: +0x30 point groups (16 bytes: four
//! dwords, dword k = point k's x, y, z bytes in its cluster's box and byte 3
//! = the group normal's component k, n = 1 − b/127); +0x34 cluster boxes
//! (min float4, max float4; the w words hold the packed normal bytes, equal
//! when every group of the cluster has the same normal); +0x40 the first
//! point group of each cluster (C + 1 u32); `GEDG` the tree of the input
//! lighting buffer's extra entries.

use crate::enl::{f32_at, i32_at, u32_at, InputWorkspace};

const INV_255: f32 = f32::from_bits(0x3b80_8081);
const NEG_INV_127: f32 = f32::from_bits(0xbc01_0204);
const FALLOFF_A: f32 = f32::from_bits(0x3d92_4925); // 1/14
const FALLOFF_B: f32 = f32::from_bits(0x3f89_2492); // 15/14

/// An Enlighten light as 0x1401eeff0 makes it (the SDK struct the input job
/// gets), in the types the shipped scenes feed.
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

/// GenerateUnrealCompatibleLightFalloffTable (0x140b15270): entry i =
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

/// One light with its visibility (0x1401e4181's copy: for a directional
/// light one byte per cluster, 0..255; for others one bit per point; None =
/// fully visible).
pub struct LitLight<'a> {
    pub light: &'a Light,
    pub vis: Option<&'a [u8]>,
}

/// A spot light as the input job prepares it (0x1401ebef0): the distance
/// falloff as a point light's, and a 33-entry table of the cone (entry 0
/// zero, entry i the value at cos = outer + (i − 1)·step, step = (1 −
/// outer)/31: ((x − outer)/(inner − outer))² inside the inner cone's edge,
/// else 1), indexed without interpolation.
struct SpotPrep {
    k: f32,
    table: [[f32; 2]; 17],
    cone: [f32; 33],
    inv_step: f32,
    bias: f32,
}

fn prep_spot(r0: f32, radius: f32, outer: f32, inner: f32, falloff: &[f32; 16]) -> SpotPrep {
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
fn eval_spot(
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

struct Group {
    x: [f32; 4],
    y: [f32; 4],
    z: [f32; 4],
    n: [f32; 3],
    index: usize,
    cluster: usize,
}

fn eval_directional(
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
fn eval_point(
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

/// DoDirectInputLighting into `incident` (one float4 per cluster).
pub fn direct_input_lighting(iw: &InputWorkspace, lights: &[LitLight], incident: &mut [[f32; 4]]) {
    let d = iw.precomp();
    let c_count = iw.clusters();
    let o_groups = u32_at(d, 0x30) as usize;
    let o_boxes = u32_at(d, 0x34) as usize;
    let o_first = u32_at(d, 0x40) as usize;
    // per point light: k = 1/(R − r0) and the table as the exe expands it
    // (entry i = (t_i, t_i+1); 15 and 16 = (t_15, t_15))
    let prepared: Vec<Option<(f32, [[f32; 2]; 17])>> = lights
        .iter()
        .map(|l| match l.light {
            Light::Point {
                r0,
                radius,
                falloff,
                ..
            } => {
                let k = if *radius > *r0 {
                    1.0 / (radius - r0)
                } else {
                    1.0
                };
                let mut t = [[0f32; 2]; 17];
                for i in 0..15 {
                    t[i] = [falloff[i], falloff[i + 1]];
                }
                t[15] = [falloff[15], falloff[15]];
                t[16] = [falloff[15], falloff[15]];
                Some((k, t))
            }
            _ => None,
        })
        .collect();
    let spots: Vec<Option<SpotPrep>> = lights
        .iter()
        .map(|l| match l.light {
            Light::Spot {
                r0,
                radius,
                outer,
                inner,
                falloff,
                ..
            } => Some(prep_spot(*r0, *radius, *outer, *inner, falloff)),
            _ => None,
        })
        .collect();
    let only_dir = lights
        .iter()
        .all(|l| matches!(l.light, Light::Directional { .. }));
    for (c, out) in incident.iter_mut().enumerate().take(c_count) {
        let bx = o_boxes + 32 * c;
        let mn = [f32_at(d, bx), f32_at(d, bx + 4), f32_at(d, bx + 8)];
        let mx = [f32_at(d, bx + 16), f32_at(d, bx + 20), f32_at(d, bx + 24)];
        let uniform = u32_at(d, bx + 12) == u32_at(d, bx + 28);
        let sc = [
            (mx[0] - mn[0]) * INV_255,
            (mx[1] - mn[1]) * INV_255,
            (mx[2] - mn[2]) * INV_255,
        ];
        let g0 = i32_at(d, o_first + 4 * c) as usize;
        let g1 = i32_at(d, o_first + 4 * c + 4) as usize;
        let count = g1 - g0;
        let group = |gi: usize| -> Group {
            let r = o_groups + 16 * gi;
            let b = |k: usize, byte: usize| d[r + 4 * k + byte] as f32;
            Group {
                x: std::array::from_fn(|k| sc[0] * b(k, 0) + mn[0]),
                y: std::array::from_fn(|k| sc[1] * b(k, 1) + mn[1]),
                z: std::array::from_fn(|k| sc[2] * b(k, 2) + mn[2]),
                n: std::array::from_fn(|k| b(k, 3) * NEG_INV_127 + 1.0),
                index: gi,
                cluster: c,
            }
        };
        let mut sum = [0f32; 4];
        let dir_once = uniform && count > 0;
        if dir_once {
            let g = group(g0);
            let mut a = [0f32; 4];
            for l in lights {
                if let Light::Directional {
                    dir,
                    colour,
                    per_cluster_vis,
                } = l.light
                {
                    eval_directional(l, dir, colour, *per_cluster_vis, &g, &mut a);
                }
            }
            if only_dir {
                *out = a;
                continue;
            }
            let n = count as f32;
            sum = [n * a[0], n * a[1], n * a[2], n * a[3]];
        }
        for gi in g0..g1 {
            let g = group(gi);
            let mut a = [0f32; 4];
            if !dir_once {
                for l in lights {
                    if let Light::Directional {
                        dir,
                        colour,
                        per_cluster_vis,
                    } = l.light
                    {
                        eval_directional(l, dir, colour, *per_cluster_vis, &g, &mut a);
                    }
                }
            }
            for (l, p) in lights.iter().zip(&prepared) {
                if let (
                    Light::Point {
                        pos, colour, r0, ..
                    },
                    Some((k, t)),
                ) = (l.light, p)
                {
                    eval_point(l, pos, colour, *r0, *k, t, &g, &mut a);
                }
            }
            // spot lights last (0x1401f7380 after the point lights' 0x1401f3d90)
            for (l, sp) in lights.iter().zip(&spots) {
                if let (
                    Light::Spot {
                        pos,
                        dir,
                        colour,
                        r0,
                        ..
                    },
                    Some(sp),
                ) = (l.light, sp)
                {
                    eval_spot(l, pos, dir, colour, *r0, sp, &g, &mut a);
                }
            }
            for i in 0..4 {
                sum[i] += a[i];
            }
        }
        let n = count.max(1) as f32;
        *out = sum.map(|x| x / n);
    }
}

/// IEEE half → f32 (the emissive buffer's channels).
fn half(h: u16) -> f32 {
    let s = ((h >> 15) as u32) << 31;
    let e = ((h >> 10) & 0x1f) as u32;
    let m = (h & 0x3ff) as u32;
    let bits = match e {
        0 if m == 0 => s,
        0 => {
            let v = m as f32 * f32::from_bits(0x3380_0000); // 2^-24
            return if s != 0 { -v } else { v };
        }
        31 => s | 0x7f80_0000 | (m << 13),
        _ => s | ((e + 112) << 23) | (m << 13),
    };
    f32::from_bits(bits)
}

/// The material buffers the bounce add reads (the dynamic material
/// workspace's output, 0x140b0bfe0/0x140b0c090/0x140b0c440): per cluster
/// albedo RGBA8 (colour squared on read, alpha linear), emissive 4 × f16.
pub struct Materials<'a> {
    pub albedo: &'a [u8],
    pub emissive: &'a [u8],
}

/// The bounce add (0x1401e8050) and the tree fill (0x140b14e50): the input
/// lighting buffer's entries from incident lighting, materials and the
/// bounce (`bounce_scale` 0.9 as the job passes it). `ilb` holds last
/// frame's values on entry: lane 3 of each cluster becomes the mean
/// absolute RGB change.
pub fn input_lighting(
    iw: &InputWorkspace,
    incident: &[[f32; 4]],
    mats: &Materials,
    bounce: &[[f32; 4]],
    bounce_scale: f32,
    ilb: &mut [[f32; 4]],
) {
    let c_count = iw.clusters();
    for c in 0..c_count {
        let a = &mats.albedo[4 * c..4 * c + 4];
        let al = [
            a[0] as f32 * INV_255,
            a[1] as f32 * INV_255,
            a[2] as f32 * INV_255,
            a[3] as f32 * INV_255,
        ];
        let alb = [al[0] * al[0], al[1] * al[1], al[2] * al[2], al[3]];
        let e = &mats.emissive[8 * c..8 * c + 8];
        let em: [f32; 4] =
            std::array::from_fn(|i| half(u16::from_le_bytes([e[2 * i], e[2 * i + 1]])));
        let mut v = [0f32; 4];
        for i in 0..4 {
            v[i] = ((bounce[c][i] + 0.0) * bounce_scale + incident[c][i]) * alb[i] + em[i] - 0.0;
        }
        let old = ilb[c];
        let ch: [f32; 4] = std::array::from_fn(|i| {
            if i < 3 {
                (old[i] - v[i]).abs() * (1.0 / 3.0)
            } else {
                0.0
            }
        });
        let change = (ch[1] + ch[3]) + (ch[0] + ch[2]);
        ilb[c] = [v[0], v[1], v[2], change];
    }
    // GEDG: K tree entries after the clusters, each (1/255) Σ child × byte
    // weight over consecutive earlier entries; the last entry is zero.
    let t = iw.gedg();
    let k = u32_at(t, 12) as usize;
    let counts = 0x10 + c_count;
    let mut wpos = counts + k;
    let mut src = 0usize;
    for n in 0..k {
        let cnt = t[counts + n] as usize;
        let mut acc = [0f32; 4];
        for _ in 0..cnt {
            let w = t[wpos] as f32;
            wpos += 1;
            let e = ilb[src];
            src += 1;
            for i in 0..4 {
                acc[i] += e[i] * w;
            }
        }
        ilb[c_count + n] = acc.map(|x| x * INV_255);
    }
    if let Some(last) = ilb.get_mut(c_count + k) {
        *last = [0.0; 4];
    }
}
