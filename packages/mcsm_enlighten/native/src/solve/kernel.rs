//! The solve kernel's per-pixel sums and its RGBM encode
//! (formats/s2/enlighten.md "The irradiance solve", "RGBM output").

use super::{INV_255, RGBM_FLOOR};
use crate::exe_tables::DirTable;
#[cfg(test)]
use crate::sse::{cvtps2dq, max, sat_u8};
use crate::sse::{cvtps2dq4, max4, sat_u8x4};
use wide::{f32x4, i32x4};

/// One pixel's sums: the R, G and B accumulators and the directional one,
/// each four lanes before the end-of-row reduction.
pub(super) type Sums = ([[f32; 4]; 3], [f32; 4]);

/// RGBM ×(1/scale) encode of one RGB value, as output format 6.
#[cfg(test)]
fn rgbm(v: [f32; 3]) -> [u8; 4] {
    let m = max(max(v[0], v[1]), max(v[2], RGBM_FLOOR)) * 255.0;
    let t = m + m;
    let k = cvtps2dq(-0.5 - t) >> 1; // ceil(m) by the round-down trick
    let a = -(k as f32) * INV_255;
    let r = 1.0 / a;
    [
        sat_u8(cvtps2dq(r * v[0] * 255.0)),
        sat_u8(cvtps2dq(r * v[1] * 255.0)),
        sat_u8(cvtps2dq(r * v[2] * 255.0)),
        sat_u8(cvtps2dq(a * 255.0)),
    ]
}

/// `rgbm` of four values at once, one per lane: the same bits as four calls,
/// with one dependency chain instead of four.
#[inline]
pub(super) fn rgbm4(v: [f32x4; 3]) -> [[u8; 4]; 4] {
    const K255: f32x4 = f32x4::new([255.0; 4]);
    const FLOOR: f32x4 = f32x4::new([RGBM_FLOOR; 4]);
    const NEG_HALF: f32x4 = f32x4::new([-0.5; 4]);
    const INV: f32x4 = f32x4::new([INV_255; 4]);
    const ONE: f32x4 = f32x4::new([1.0; 4]);
    let k255 = K255;
    let m = max4(max4(v[0], v[1]), max4(v[2], FLOOR)) * k255;
    let t = m + m;
    let k: i32x4 = cvtps2dq4(NEG_HALF - t) >> 1;
    let a = -k.round_float() * INV;
    let r = ONE / a;
    let c = [
        sat_u8x4(cvtps2dq4(r * v[0] * k255)),
        sat_u8x4(cvtps2dq4(r * v[1] * k255)),
        sat_u8x4(cvtps2dq4(r * v[2] * k255)),
        sat_u8x4(cvtps2dq4(a * k255)),
    ];
    std::array::from_fn(|p| [c[0][p], c[1][p], c[2][p], c[3][p]])
}

/// The end-of-row reduction of a 4-lane accumulator (shufps 0x4e then
/// 0xb1): (x1 + x3) + (x0 + x2).
#[inline(always)]
pub(super) fn hsum(x: [f32; 4]) -> f32 {
    (x[1] + x[3]) + (x[0] + x[2])
}

/// The four lanes' weights of one chunk of 16 inputs: the squared low and
/// high nibbles of bytes 0..3, then of bytes 4..7 (arithmetic shifts: the
/// mask drops the sign bits).
#[inline(always)]
fn weights(bytes: &[u8]) -> [f32x4; 4] {
    const LO: i32x4 = i32x4::new([0, 8, 16, 24]);
    const HI: i32x4 = i32x4::new([4, 12, 20, 28]);
    const M15: i32x4 = i32x4::new([15; 4]);
    let (lo, hi, m15) = (LO, HI, M15);
    let v0 = i32x4::splat(i32::from_le_bytes([bytes[0], bytes[1], bytes[2], bytes[3]]));
    let v1 = i32x4::splat(i32::from_le_bytes([bytes[4], bytes[5], bytes[6], bytes[7]]));
    let n = [
        (v0 >> lo) & m15,
        (v0 >> hi) & m15,
        (v1 >> lo) & m15,
        (v1 >> hi) & m15,
    ];
    n.map(|x| (x * x).round_float())
}

/// One row's four accumulators.
#[derive(Clone, Copy)]
struct Acc {
    rgb: [f32x4; 3],
    d: f32x4,
}

impl Acc {
    const ZERO: Acc = Acc {
        rgb: [f32x4::ZERO; 3],
        d: f32x4::ZERO,
    };

    fn sums(self) -> Sums {
        (self.rgb.map(|v| v.to_array()), self.d.to_array())
    }
}

/// Chunk `c` of one row: its 16 inputs (`sc`) weighted by the row's
/// nibbles, in the kernel's order of additions; returns the weights.
#[inline(always)]
fn step(a: &mut Acc, nib: &[u8], c: usize, sc: &[f32x4]) -> [f32x4; 4] {
    let w = weights(&nib[8 * c..8 * c + 8]);
    let x = &mut a.rgb;
    x[0] = x[0] + sc[0] * w[0] + sc[4] * w[1] + sc[8] * w[2] + sc[12] * w[3];
    x[1] = x[1] + sc[1] * w[0] + sc[5] * w[1] + sc[9] * w[2] + sc[13] * w[3];
    x[2] = x[2] + sc[2] * w[0] + sc[6] * w[1] + sc[10] * w[2] + sc[14] * w[3];
    w
}

/// The directional part of chunk `c`: the weighted luminances by the basis
/// rows the row's direction bytes pick, in the kernel's order.
#[inline(always)]
fn step_dir(a: &mut Acc, w: [f32x4; 4], dirb: &[u8], c: usize, sc: &[f32x4], dirs: &DirTable) {
    // entry (q, lane l) of the chunk is input 8·(q/2) + 2·l + q%2
    let db = &dirb[16 * c..16 * c + 16];
    for q in 0..4 {
        let lw = (sc[3 + 4 * q] * w[q]).to_array();
        for l in 0..4 {
            let t = &dirs.0[db[(q >> 1) * 8 + 2 * l + (q & 1)] as usize];
            a.d += f32x4::splat(lw[l]) * f32x4::from(*t);
        }
    }
}

/// The sums of one pixel row of a segment over its gathered inputs (`soa`:
/// per chunk of 16 inputs the even entries' R, G, B, luminance, then the odd
/// entries'). `nib` holds the row's nibble bytes (8 per chunk); a
/// directional row passes its direction bytes (16 per chunk) in `dir`.
#[inline(always)]
pub(super) fn row_dot(nib: &[u8], dir: Option<(&[u8], &DirTable)>, soa: &[f32x4]) -> Sums {
    let mut a = Acc::ZERO;
    for (c, sc) in soa.chunks_exact(16).enumerate() {
        let w = step(&mut a, nib, c, sc);
        if let Some((dirb, dirs)) = dir {
            step_dir(&mut a, w, dirb, c, sc, dirs);
        }
    }
    a.sums()
}

/// `row_dot` of two directional rows at once, and of four plain rows
/// below: each row keeps its own order of additions, so its sums are the
/// same bits as alone, but the accumulator chains run side by side and share
/// the inputs' loads. The accumulators are separate locals (as many as stay
/// in registers).
#[inline(always)]
pub(super) fn rows2_dot(
    nib: [&[u8]; 2],
    dirb: [&[u8]; 2],
    soa: &[f32x4],
    dirs: &DirTable,
) -> [Sums; 2] {
    let (mut a0, mut a1) = (Acc::ZERO, Acc::ZERO);
    for (c, sc) in soa.chunks_exact(16).enumerate() {
        let w0 = step(&mut a0, nib[0], c, sc);
        let w1 = step(&mut a1, nib[1], c, sc);
        step_dir(&mut a0, w0, dirb[0], c, sc, dirs);
        step_dir(&mut a1, w1, dirb[1], c, sc, dirs);
    }
    [a0.sums(), a1.sums()]
}

#[inline(always)]
pub(super) fn rows4_dot(nib: [&[u8]; 4], soa: &[f32x4]) -> [Sums; 4] {
    let (mut a0, mut a1, mut a2, mut a3) = (Acc::ZERO, Acc::ZERO, Acc::ZERO, Acc::ZERO);
    for (c, sc) in soa.chunks_exact(16).enumerate() {
        step(&mut a0, nib[0], c, sc);
        step(&mut a1, nib[1], c, sc);
        step(&mut a2, nib[2], c, sc);
        step(&mut a3, nib[3], c, sc);
    }
    [a0.sums(), a1.sums(), a2.sums(), a3.sums()]
}

#[cfg(test)]
mod tests {
    use super::*;

    // Safe SIMD maths, no unsafe of ours to check; Miri can't run the
    // vector rounding intrinsic it uses on every target.
    #[test]
    #[cfg_attr(miri, ignore)]
    fn rgbm4_matches_rgbm() {
        let mut seed = 0x1234_5678u32;
        let mut next = || {
            seed ^= seed << 13;
            seed ^= seed >> 17;
            seed ^= seed << 5;
            seed
        };
        let edge = [
            0.0,
            -0.0,
            1e-7,
            1.0,
            7.99,
            8.0,
            31.9,
            1e30,
            f32::NAN,
            f32::INFINITY,
        ];
        for i in 0..20000 {
            let v: [[f32; 3]; 4] = std::array::from_fn(|p| {
                std::array::from_fn(|c| {
                    let r = next();
                    if i < 100 {
                        edge[(r as usize + p + c) % edge.len()]
                    } else {
                        (r >> 8) as f32 / (1 << 24) as f32 * 2.0
                    }
                })
            });
            let lanes: [f32x4; 3] =
                std::array::from_fn(|c| f32x4::from(std::array::from_fn(|p| v[p][c])));
            let got = rgbm4(lanes);
            for p in 0..4 {
                assert_eq!(got[p], rgbm(v[p]), "{:?}", v[p]);
            }
        }
    }
}
