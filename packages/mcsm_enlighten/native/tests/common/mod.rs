//! Shared tolerance for RGBM output comparisons.

/// Compares two RGBM ×8 slices texel by texel in decoded values: a texel
/// passes when each channel is within `levels` 8-bit steps of the coarser of
/// the two encodings (alpha flips at a boundary, 128·2 vs 255·1, decode to
/// the same light). Returns (texels failing, worst difference in steps).
pub fn rgbm_compare(ours: &[u8], exe: &[u8], levels: f32) -> (usize, f32) {
    let mut bad = 0;
    let mut worst = 0f32;
    for (a, b) in ours.chunks_exact(4).zip(exe.chunks_exact(4)) {
        let step = (a[3].max(b[3]).max(1)) as f32;
        let mut t = 0f32;
        for c in 0..3 {
            let va = a[c] as f32 * a[3] as f32;
            let vb = b[c] as f32 * b[3] as f32;
            t = t.max((va - vb).abs() / step);
        }
        worst = worst.max(t);
        if t > levels {
            bad += 1;
        }
    }
    (bad, worst)
}

/// Byte comparison: (bytes differing, max difference).
pub fn byte_compare(ours: &[u8], exe: &[u8]) -> (usize, u8) {
    let mut d = 0;
    let mut m = 0u8;
    for (a, b) in ours.iter().zip(exe) {
        let x = a.abs_diff(*b);
        if x > 0 {
            d += 1;
        }
        m = m.max(x);
    }
    (d, m)
}
