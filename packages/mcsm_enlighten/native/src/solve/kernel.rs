//! The solve kernel's per-pixel sums and its RGBM encode
//! (formats/s2/enlighten.md "The irradiance solve", "RGBM output").

use super::{INV_255, RGBM_FLOOR};
use crate::exe_tables::DirTable;
use crate::sse::{cvtps2dq, max, sat_u8};

/// RGBM ×(1/scale) encode of one RGB value, as output format 6.
#[inline]
pub(super) fn rgbm(v: [f32; 3]) -> [u8; 4] {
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

/// The end-of-row reduction of a 4-lane accumulator (shufps 0x4e then
/// 0xb1): (x1 + x3) + (x0 + x2).
#[inline(always)]
pub(super) fn hsum(x: [f32; 4]) -> f32 {
    (x[1] + x[3]) + (x[0] + x[2])
}

#[inline]
pub(super) fn row_dot<const DIR: bool>(
    nib: &[u8],
    dirb: &[u8],
    soa: &[wide::f32x4],
    dirs: &DirTable,
) -> ([[f32; 4]; 3], [f32; 4]) {
    use wide::{f32x4, i32x4};
    let lo = i32x4::from([0, 8, 16, 24]);
    let hi = i32x4::from([4, 12, 20, 28]);
    let m15 = i32x4::from([15, 15, 15, 15]);
    let (mut r, mut gr, mut b) = (f32x4::ZERO, f32x4::ZERO, f32x4::ZERO);
    let mut d = f32x4::ZERO;
    let nchunks = soa.len() / 16;
    for c in 0..nchunks {
        let bytes = &nib[8 * c..8 * c + 8];
        let sc = &soa[16 * c..16 * c + 16];
        // W0..W3 = the squared low/high nibbles of bytes 0..3 / 4..7 per
        // lane (arithmetic shifts: the mask drops the sign bits)
        let v0 = i32x4::splat(i32::from_le_bytes([bytes[0], bytes[1], bytes[2], bytes[3]]));
        let v1 = i32x4::splat(i32::from_le_bytes([bytes[4], bytes[5], bytes[6], bytes[7]]));
        let n0 = (v0 >> lo) & m15;
        let n1 = (v0 >> hi) & m15;
        let n2 = (v1 >> lo) & m15;
        let n3 = (v1 >> hi) & m15;
        let w0 = (n0 * n0).round_float();
        let w1 = (n1 * n1).round_float();
        let w2 = (n2 * n2).round_float();
        let w3 = (n3 * n3).round_float();
        r = r + sc[0] * w0 + sc[4] * w1 + sc[8] * w2 + sc[12] * w3;
        gr = gr + sc[1] * w0 + sc[5] * w1 + sc[9] * w2 + sc[13] * w3;
        b = b + sc[2] * w0 + sc[6] * w1 + sc[10] * w2 + sc[14] * w3;
        if DIR {
            let db = &dirb[16 * c..16 * c + 16];
            let lw = [
                (sc[3] * w0).to_array(),
                (sc[7] * w1).to_array(),
                (sc[11] * w2).to_array(),
                (sc[15] * w3).to_array(),
            ];
            for (q, lq) in lw.iter().enumerate() {
                for (l, x) in lq.iter().enumerate() {
                    let t = &dirs.0[db[(q >> 1) * 8 + 2 * l + (q & 1)] as usize];
                    d += f32x4::splat(*x) * f32x4::from(*t);
                }
            }
        }
    }
    ([r.to_array(), gr.to_array(), b.to_array()], d.to_array())
}
