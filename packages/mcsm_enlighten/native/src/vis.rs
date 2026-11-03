//! A directional light's per-cluster visibility from PrecomputedVisibility
//! (`GEVS`), as the update computes it for a shadowed directional light
//! (formats/s2/enlighten.md "Directional visibility"): the light direction
//! picks four of the precomputed directions on a latitude/longitude grid
//! with bilinear byte weights, their run-length-coded tiles are unpacked,
//! and each cluster's 2-bit visibility levels are blended into one byte,
//! 0..255. acos and atan2 come from the libm crate, so every target gets the
//! same bytes.
//!
//! `GEVS`: +0x1c kind (4: 2 bits per cluster), +0x24 offset of the tiles'
//! u32 data offsets, +0x28 the end of the tile data, +0x2c offset of the
//! tile data, +0x30 tile count, +0x34 directions per tile; +0x38 the grid:
//! u32 rows, then at +0x40 a u16 first direction per row and at +0xc0 a u16
//! direction count per row.

use crate::enl::{u16_at, u32_at, Visibility};

/// Unpacked tiles kept between frames (the exe's visibility workspace
/// caches four; keeping eight here changes no result).
#[derive(Default)]
pub struct VisCache {
    tiles: Vec<(u32, Vec<u8>)>,
}

/// The tiles' run-length code: a byte c ≤ 0x7f copies the next c bytes;
/// c > 0x7f repeats the next byte c − 0x80 times.
fn unpack(src: &[u8], out: &mut Vec<u8>) {
    out.clear();
    let mut i = 0;
    while i < src.len() {
        let c = src[i] as usize;
        if c > 0x7f {
            let v = src.get(i + 1).copied().unwrap_or(0);
            out.extend(std::iter::repeat_n(v, c - 0x80));
            i += 2;
        } else {
            let end = (i + 1 + c).min(src.len());
            out.extend_from_slice(&src[i + 1..end]);
            i += 1 + c;
        }
    }
}

/// The four grid directions and byte weights for direction `d` (the
/// light's +0x10 vector, negated and normalised first as the exe does).
pub fn grid_weights(vis: &Visibility, d: [f32; 3]) -> ([usize; 4], [u8; 4]) {
    let g = vis.bytes();
    let len2 = d[0] * d[0] + d[1] * d[1] + d[2] * d[2];
    let s = if len2 > 1e-35 { 1.0 / len2.sqrt() } else { 1.0 };
    let n = [-(d[0] * s), -(d[1] * s), -(d[2] * s)];
    let y = n[1].clamp(-1.0, 1.0);
    let grid = 0x38;
    let rows = u32_at(g, grid) as i32;
    let t = libm::acosf(y) * ((rows as f32 - 1.0) * core::f32::consts::FRAC_1_PI);
    let r0 = (t as i32).min(rows - 1).max(0);
    let r1 = (r0 + 1).min(rows - 1).max(0);
    let fr = t - r0 as f32;
    let u = libm::atan2f(n[2], -n[0]) * (0.5 * core::f32::consts::FRAC_1_PI) + 0.5;
    let ring = |r: i32| -> (usize, i32) {
        (
            u16_at(g, grid + 8 + 2 * r as usize) as usize,
            u16_at(g, grid + 0x88 + 2 * r as usize) as i32,
        )
    };
    let (b0, n0) = ring(r0);
    let (b1, n1) = ring(r1);
    let p0 = n0 as f32 * u;
    let p1 = n1 as f32 * u;
    let c0 = (p0 as i32).min(n0 - 1).max(0);
    let c1 = (p1 as i32).min(n1 - 1).max(0);
    let c0n = if c0 + 1 < n0 { c0 + 1 } else { c0 + 1 - n0 };
    let c1n = if c1 + 1 < n1 { c1 + 1 } else { c1 + 1 - n1 };
    let f0 = p0 - c0 as f32;
    let f1 = p1 - c1 as f32;
    let w = [
        (1.0 - f0) * (1.0 - fr),
        (1.0 - fr) * f0,
        (1.0 - f1) * fr,
        f1 * fr,
    ];
    let b: [u8; 4] = std::array::from_fn(|k| crate::sse::cvttss2si64(w[k] * 255.0) as u8);
    let b0w = 255u8
        .wrapping_sub(b[3])
        .wrapping_sub(b[2])
        .wrapping_sub(b[1]);
    (
        [
            b0 + c0 as usize,
            b0 + c0n as usize,
            b1 + c1 as usize,
            b1 + c1n as usize,
        ],
        [b0w, b[1], b[2], b[3]],
    )
}

/// One byte per cluster (0 = shadowed, 255 = lit) into `out`.
pub fn directional_visibility(
    vis: &Visibility,
    clusters: usize,
    d: [f32; 3],
    cache: &mut VisCache,
    out: &mut [u8],
) {
    let g = vis.bytes();
    let kind = u32_at(g, 0x1c) as usize;
    let (bits, per_byte_log2) = match kind {
        4 => (2u32, 2u32),
        2 => (1, 3),
        _ => (8, 0),
    };
    let mask = (1u32 << bits) - 1;
    let stride = clusters.div_ceil(kind.max(1));
    let per_tile = u32_at(g, 0x34) as usize;
    let tiles = u32_at(g, 0x30) as usize;
    let offs = u32_at(g, 0x24) as usize;
    let data = u32_at(g, 0x2c) as usize;
    let (dirs, w) = grid_weights(vis, d);
    let mut ptrs = [(0usize, 0usize); 4];
    for (k, &di) in dirs.iter().enumerate() {
        let t = (di / per_tile.max(1)) as u32;
        let slot = match cache.tiles.iter().position(|(id, _)| *id == t) {
            Some(i) => i,
            None => {
                let o = u32_at(g, offs + 4 * t as usize) as usize;
                let e = if (t as usize) + 1 >= tiles {
                    u32_at(g, 0x28) as usize
                } else {
                    u32_at(g, offs + 4 * t as usize + 4) as usize
                };
                let mut buf = Vec::new();
                unpack(&g[data + o..(data + e).min(g.len())], &mut buf);
                if cache.tiles.len() >= 8 {
                    cache.tiles.remove(0);
                }
                cache.tiles.push((t, buf));
                cache.tiles.len() - 1
            }
        };
        ptrs[k] = (slot, (di % per_tile.max(1)) * stride);
    }
    let shift = 3 - per_byte_log2.min(3);
    for (i, o) in out.iter_mut().enumerate().take(clusters) {
        let bi = i >> per_byte_log2;
        let sh = ((i as u32) & ((1 << per_byte_log2) - 1)) << shift;
        let mut sum = 0u32;
        for k in 0..4 {
            let (slot, base) = ptrs[k];
            let byte = cache.tiles[slot].1.get(base + bi).copied().unwrap_or(0) as u32;
            sum += ((byte >> sh) & mask) * w[k] as u32;
        }
        *o = (sum / mask) as u8;
    }
}
