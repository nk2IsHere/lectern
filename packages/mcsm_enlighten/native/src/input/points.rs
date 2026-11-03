//! The input points as the GPU duster pass reads them: RenderEnlightenSystem's
//! point buffer, 32 bytes per point (position with w = 1, then the group's
//! normal), point 4·group + lane in the workspace's group order, decoded
//! from the quantised groups as the input job decodes them
//! (formats/s2/enlighten.md "Visibility").

use super::INV_255;

/// GetInputWorkspaceNormalArray's decode of a normal byte, b · 2/255 − 1
/// (the input job reads the same bytes as 1 − b/127).
const TWO_255: f32 = 2.0 / 255.0;
use crate::enl::{f32_at, i32_at, u32_at, InputWorkspace};

/// Eight floats per point: x, y, z, 1, then the normal and 0 (the exe's
/// position w holds leftover bytes; the program reads only x, y, z).
pub fn duster_points(iw: &InputWorkspace) -> Vec<f32> {
    let d = iw.precomp();
    let n = iw.points();
    let o_groups = u32_at(d, 0x30) as usize;
    let o_boxes = u32_at(d, 0x34) as usize;
    let o_first = u32_at(d, 0x40) as usize;
    let mut out = vec![0f32; 8 * n];
    for c in 0..iw.clusters() {
        let bx = o_boxes + 32 * c;
        let mn = [f32_at(d, bx), f32_at(d, bx + 4), f32_at(d, bx + 8)];
        let mx = [f32_at(d, bx + 16), f32_at(d, bx + 20), f32_at(d, bx + 24)];
        let sc = [
            (mx[0] - mn[0]) * INV_255,
            (mx[1] - mn[1]) * INV_255,
            (mx[2] - mn[2]) * INV_255,
        ];
        let g0 = i32_at(d, o_first + 4 * c) as usize;
        let g1 = i32_at(d, o_first + 4 * c + 4) as usize;
        for g in g0..g1 {
            let r = o_groups + 16 * g;
            let normal: [f32; 3] = std::array::from_fn(|k| d[r + 4 * k + 3] as f32 * TWO_255 - 1.0);
            for lane in 0..4 {
                let p = 4 * g + lane;
                if p >= n {
                    continue;
                }
                let o = &mut out[8 * p..8 * p + 8];
                for a in 0..3 {
                    o[a] = sc[a] * d[r + 4 * lane + a] as f32 + mn[a];
                    o[4 + a] = normal[a];
                }
                o[3] = 1.0;
            }
        }
    }
    out
}
