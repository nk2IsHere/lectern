//! The bounce add and the tree fill (formats/s2/enlighten.md "The bounce add
//! and the tree entries"): incident lighting, materials and the last solve's
//! bounce into the input lighting buffer.

use super::INV_255;
use crate::enl::{u32_at, InputWorkspace};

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
/// workspace's output buffers): per cluster albedo RGBA8 (colour squared on
/// read, alpha linear), emissive 4 × f16.
pub struct Materials<'a> {
    pub albedo: &'a [u8],
    pub emissive: &'a [u8],
}

/// The bounce add and the tree fill: the input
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
