//! The input lighting job (EnlightenInputLightingJob): DoDirectInputLighting
//! lights every input point group and averages the groups of each cluster
//! into the incident lighting buffer; the bounce add turns incident
//! lighting, materials and the last solve's bounce into the input lighting
//! buffer, whose tree entries it then fills (formats/s2/enlighten.md "Input
//! lighting", "The bounce add and the tree entries"). Exact divisions and
//! square roots stand for the exe's estimates. The exe's light culling
//! (cluster-group and cluster boxes, normal cones) only skips lights whose
//! contribution is zero, so it is left out.
//!
//! InputWorkspacePrecomp tables used: +0x30 point groups (16 bytes: four
//! dwords, dword k = point k's x, y, z bytes in its cluster's box and byte 3
//! = the group normal's component k, n = 1 − b/127); +0x34 cluster boxes
//! (min float4, max float4; the w words hold the packed normal bytes, equal
//! when every group of the cluster has the same normal); +0x40 the first
//! point group of each cluster (C + 1 u32); `GEDG` the tree of the input
//! lighting buffer's extra entries.

mod bounce_add;
mod lights;
mod points;

pub use bounce_add::{input_lighting, Materials};
pub use lights::{falloff_table, Light, LitLight};
pub use points::duster_points;

use crate::enl::{f32_at, i32_at, u32_at, InputWorkspace};
use lights::{eval_directional, eval_point, eval_spot, prep_spot, Group, SpotPrep};

const INV_255: f32 = f32::from_bits(0x3b80_8081);
const NEG_INV_127: f32 = f32::from_bits(0xbc01_0204);
const FALLOFF_A: f32 = f32::from_bits(0x3d92_4925); // 1/14
const FALLOFF_B: f32 = f32::from_bits(0x3f89_2492); // 15/14

/// Clusters per parallel task of the input job.
const CHUNK: usize = 512;

/// The lights' tables as the input job prepares them once per frame.
struct Prepared {
    /// Per point light: k = 1/(R − r0) and the table as the exe expands it
    /// (entry i = (t_i, t_i+1); 15 and 16 = (t_15, t_15)).
    points: Vec<Option<(f32, [[f32; 2]; 17])>>,
    spots: Vec<Option<SpotPrep>>,
    only_dir: bool,
}

impl Prepared {
    fn new(lights: &[LitLight]) -> Prepared {
        let points: Vec<Option<(f32, [[f32; 2]; 17])>> = lights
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
        Prepared {
            points,
            spots,
            only_dir,
        }
    }
}

/// DoDirectInputLighting into `incident` (one float4 per cluster).
pub fn direct_input_lighting(iw: &InputWorkspace, lights: &[LitLight], incident: &mut [[f32; 4]]) {
    direct_input_lighting_in(iw, lights, incident, false);
}

/// The same, split into tasks of `CHUNK` clusters on the current rayon pool
/// when `par`: clusters are independent, so the bits don't change.
pub(crate) fn direct_input_lighting_in(
    iw: &InputWorkspace,
    lights: &[LitLight],
    incident: &mut [[f32; 4]],
    par: bool,
) {
    use rayon::prelude::*;
    let prep = Prepared::new(lights);
    let n = iw.clusters().min(incident.len());
    let out = &mut incident[..n];
    if par {
        out.par_chunks_mut(CHUNK)
            .enumerate()
            .for_each(|(i, ch)| light_clusters(iw, lights, &prep, i * CHUNK, ch));
    } else {
        light_clusters(iw, lights, &prep, 0, out);
    }
}

/// Clusters `first..first + out.len()`.
fn light_clusters(
    iw: &InputWorkspace,
    lights: &[LitLight],
    prep: &Prepared,
    first: usize,
    out: &mut [[f32; 4]],
) {
    let d = iw.precomp();
    let o_groups = u32_at(d, 0x30) as usize;
    let o_boxes = u32_at(d, 0x34) as usize;
    let o_first = u32_at(d, 0x40) as usize;
    let (prepared, spots, only_dir) = (&prep.points, &prep.spots, prep.only_dir);
    for (c, out) in (first..).zip(out.iter_mut()) {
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
            for (l, p) in lights.iter().zip(prepared) {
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
            // spot lights last: the exe's point light pass runs before its spot pass
            for (l, sp) in lights.iter().zip(spots) {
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
