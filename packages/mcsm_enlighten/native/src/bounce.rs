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

/// Clusters per parallel task of the bounce update.
const CHUNK: usize = 1024;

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
    resample_bounce_in(core, irr, pitch, scale, bounce, false);
}

/// The same, split into tasks of `CHUNK` clusters on the current rayon pool
/// when `par`: clusters are independent, so the bits don't change.
pub(crate) fn resample_bounce_in(
    core: &RadSystemCore,
    irr: &[u8],
    pitch: usize,
    scale: f32,
    bounce: &mut [[f32; 4]],
    par: bool,
) {
    use rayon::prelude::*;
    let g = core.gerd();
    if g.is_empty() {
        return;
    }
    let c = (u32_at(g, 8) as usize).min(bounce.len());
    let out = &mut bounce[..c];
    let first_sample = 0x20 + 2 * ((u32_at(g, 8) as usize + 7) & !7);
    if !par {
        resample_clusters(g, 0, first_sample, irr, pitch, scale, out);
        return;
    }
    // each task's first sample: the counts of the clusters before it
    let mut starts = Vec::with_capacity(c.div_ceil(CHUNK));
    let mut s = first_sample;
    for i in 0..c {
        if i % CHUNK == 0 {
            starts.push(s);
        }
        s += 8 * u16_at(g, 0x20 + 2 * i) as usize;
    }
    out.par_chunks_mut(CHUNK)
        .zip(starts)
        .enumerate()
        .for_each(|(k, (ch, s))| resample_clusters(g, k * CHUNK, s, irr, pitch, scale, ch));
}

/// Clusters `first..first + out.len()`, whose samples start at byte `s`.
fn resample_clusters(
    g: &[u8],
    first: usize,
    mut s: usize,
    irr: &[u8],
    pitch: usize,
    scale: f32,
    out: &mut [[f32; 4]],
) {
    let range = 1.0 / scale;
    for (i, out) in (first..).zip(out.iter_mut()) {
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
