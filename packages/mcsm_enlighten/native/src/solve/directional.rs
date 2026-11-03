//! The directional slice's writer (formats/s2/enlighten.md "Directional
//! output").

use super::Precomp;
use crate::sse::{cvttss2si64, max, min};

/// The directional writer: each solved 2×2 block's value upsampled to its
/// four texels with weights 9/16, 3/16, 3/16, 1/16 from its neighbours
/// (missing ones extrapolated), clamped to [0, 1], ×255, truncated.
/// With `par`, the block rows (two texel rows each) are tasks on the current
/// rayon pool; each writes only its own rows, so the bits don't change.
#[allow(clippy::too_many_arguments)]
pub(super) fn write_directional(
    p: &Precomp,
    flags: &[u8],
    blocks: &[[f32; 4]],
    bw: usize,
    bh: usize,
    out: &mut [u8],
    pitch: usize,
    par: bool,
) {
    use rayon::prelude::*;
    let rows = 8 * pitch;
    if par {
        out.par_chunks_mut(rows)
            .take(bh)
            .enumerate()
            .for_each(|(by, o)| block_row(p, flags, blocks, bw, by, o, pitch));
    } else {
        for (by, o) in out.chunks_mut(rows).take(bh).enumerate() {
            block_row(p, flags, blocks, bw, by, o, pitch);
        }
    }
}

/// Block row `by` into `out`, its two texel rows.
fn block_row(
    p: &Precomp,
    flags: &[u8],
    blocks: &[[f32; 4]],
    bw: usize,
    by: usize,
    out: &mut [u8],
    pitch: usize,
) {
    use wide::f32x4;
    let nbr = p.neighbours();
    let g = p.g;
    const K255: f32x4 = f32x4::new([255.0; 4]);
    let k255 = K255;
    let put = |out: &mut [u8], x: usize, y: usize, v: f32x4| {
        let o = 4 * (y * pitch + x);
        if o + 4 > out.len() {
            return;
        }
        // minps(1, v) then maxps(0, ·): NaN passes through both
        let m = v.to_array().map(|c| max(0.0, min(1.0, c)));
        let t = (f32x4::from(m) * k255).to_array();
        for c in 0..4 {
            out[o + c] = cvttss2si64(t[c]) as u8;
        }
    };
    let (c9, c3, c1) = (
        f32x4::new([0.5625; 4]),
        f32x4::new([0.1875; 4]),
        f32x4::new([0.0625; 4]),
    );
    for bx in 0..bw {
        let i = by * bw + bx;
        if flags[i] != 0 {
            continue;
        }
        let at = |j: usize| f32x4::from(blocks[j]);
        let c = at(i);
        let mk = g.get(nbr + i).copied().unwrap_or(0);
        let l = if mk & 1 != 0 { at(i - 1) } else { c };
        let r = if mk & 2 != 0 { at(i + 1) } else { c };
        let u = if mk & 4 != 0 { at(i - bw) } else { c };
        let dn = if mk & 8 != 0 { at(i + bw) } else { c };
        let ul = if mk & 0x10 != 0 {
            at(i - bw - 1)
        } else {
            (u + l) - c
        };
        let dl = if mk & 0x20 != 0 {
            at(i + bw - 1)
        } else {
            (dn + l) - c
        };
        let ur = if mk & 0x40 != 0 {
            at(i - bw + 1)
        } else {
            (u + r) - c
        };
        let dr = if mk & 0x80 != 0 {
            at(i + bw + 1)
        } else {
            (dn + r) - c
        };
        let cc = c * c9;
        let (u3, l3, d3, r3) = (u * c3, l * c3, dn * c3, r * c3);
        let lc = l3 + cc;
        let rc = r3 + cc;
        put(out, 2 * bx, 0, (u3 + lc) + ul * c1);
        put(out, 2 * bx, 1, (d3 + lc) + dl * c1);
        put(out, 2 * bx + 1, 0, (rc + u3) + ur * c1);
        put(out, 2 * bx + 1, 1, (rc + d3) + dr * c1);
    }
}
