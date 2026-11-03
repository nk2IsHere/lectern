//! The bounce update after each solve (DoResampleBounce's kernel for RGBM
//! output, formats/s2/enlighten.md "The bounce"): every cluster's bounce is
//! the weighted mean of the irradiance texels ResamplingData (`GERD`) lists
//! for it, read back from the RGBM slice just written, so it carries the
//! encoding's rounding as the exe's does. The sum stops once the weights
//! passed 1.0. An exact division stands for the exe's reciprocal estimate.
//!
//! `GERD`: +0x08 cluster count C; +0x20 C u16 sample counts; at
//! +0x20 + 2·align8(C) the samples, 8 bytes each: u16 x, u16 y, f32 weight.

use crate::enl::{f32_at, u16_at, u32_at, RadSystemCore};

/// Resamples `irr` (RGBM, `pitch` bytes per row, range 1/`scale`) into the
/// bounce buffer's entries (one float4 per cluster: RGB and the weight sum
/// normalised to 1).
pub fn resample_bounce(
    core: &RadSystemCore,
    irr: &[u8],
    pitch: usize,
    scale: f32,
    bounce: &mut [[f32; 4]],
) {
    let g = core.gerd();
    if g.is_empty() {
        return;
    }
    let c = u32_at(g, 8) as usize;
    let range = 1.0 / scale;
    let mut s = 0x20 + 2 * ((c + 7) & !7);
    for (i, out) in bounce.iter_mut().enumerate().take(c) {
        let n = u16_at(g, 0x20 + 2 * i) as usize;
        let mut acc = [0f32; 4];
        let mut wsum = 0f32;
        let mut used = 0;
        while used < n {
            let x = u16_at(g, s) as usize;
            let y = u16_at(g, s + 2) as usize;
            let w = f32_at(g, s + 4);
            s += 8;
            used += 1;
            let o = 4 * ((y * pitch) as i64 / 4) as usize + 4 * x;
            let b = &irr[o..o + 4];
            let m = (b[3] as f32 * (1.0 / 255.0)) * range;
            let rgb = [
                b[0] as f32 * (1.0 / 255.0),
                b[1] as f32 * (1.0 / 255.0),
                b[2] as f32 * (1.0 / 255.0),
            ];
            let v = [rgb[0] * m, rgb[1] * m, rgb[2] * m, 1.0];
            for l in 0..4 {
                acc[l] += v[l] * w;
            }
            wsum += w;
            if wsum > 1.0 {
                break;
            }
        }
        s += 8 * (n - used);
        if wsum > 0.0 {
            let r = 1.0 / wsum;
            for a in acc.iter_mut() {
                *a *= r;
            }
        }
        *out = acc;
    }
}
