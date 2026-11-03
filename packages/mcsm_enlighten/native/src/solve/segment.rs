//! One worker's share of a solve: its segments' gather and pixel rows
//! (formats/s2/enlighten.md "The irradiance solve").

use super::kernel::{hsum, rgbm4, row_dot, rows2_dot, rows4_dot, Sums};
use super::{
    a16, a4, Precomp, SolveError, SolveParams, GATHER_SCALE, INV_127_5, LUM_B, LUM_G, LUM_R,
    MIN_LUM,
};
use crate::enl::{i32_at, u16_at};
use crate::exe_tables::DirTable;
use crate::sse::max;
use wide::f32x4;

/// What every worker of one solve reads.
pub(super) struct SegCtx<'a> {
    pub(super) p: &'a Precomp<'a>,
    pub(super) inputs: &'a [Option<&'a [[f32; 4]]>],
    pub(super) dirs: &'a DirTable,
    pub(super) prm: SolveParams,
    pub(super) pitch: usize,
    pub(super) bw: usize,
    pub(super) nblocks: usize,
}

/// One worker's scratch and the results it hands back for the in-order
/// merge.
#[derive(Default)]
pub(super) struct Worker {
    soa: Vec<f32x4>,
    sums: Vec<Sums>,
    pad: Vec<u8>,
    dpad: Vec<u8>,
    /// (byte offset in the irradiance slice, RGBM texel)
    pub(super) pixels: Vec<(u32, [u8; 4])>,
    /// (2×2 block index, directional value), in segment order
    pub(super) blocks: Vec<(u32, [f32; 4])>,
    pub(super) err: Option<SolveError>,
}

/// Where a segment's per-row tables start in `GESG`.
struct Rows {
    nib: usize,
    dirb: usize,
    row_nib: usize,
    ne: usize,
    xs: usize,
    ys: usize,
    normals: usize,
}

impl Worker {
    pub(super) fn run(&mut self, cx: &SegCtx, first: usize, end: usize) {
        self.pixels.clear();
        self.blocks.clear();
        self.err = None;
        for seg in first..end {
            if let Err(e) = self.segment(cx, seg) {
                self.err = Some(e);
                return;
            }
        }
    }

    fn segment(&mut self, cx: &SegCtx, seg: usize) -> Result<(), SolveError> {
        let g = cx.p.g;
        let d = 0x20 + 32 * seg;
        let na = u16_at(g, d) as usize;
        let nb = u16_at(g, d + 2) as usize;
        let nc = u16_at(g, d + 4) as usize;
        let nd = u16_at(g, d + 6) as usize;
        let ne = u16_at(g, d + 8) as usize;
        let shift = g[d + 0xa] as usize;
        let nf = u16_at(g, d + 0xc) as usize;
        if nc != 0 || nd != 0 {
            return Err(SolveError::Unsupported("segment with C or D rows"));
        }
        let base = (d as isize + i32_at(g, d + 0x10) as isize) as usize;
        let idx = a4(base + 2 * ne);
        let dirb = a16(idx + 4 * (ne + nf));
        let nib = dirb + nb * ne;
        let coords = a4(nib + ((na * ne) >> shift));
        let rows = Rows {
            nib,
            dirb,
            row_nib: ne.div_ceil(2),
            ne,
            xs: coords,
            ys: coords + 2 * na,
            normals: coords + 4 * na,
        };
        self.gather(cx, base, idx, ne);
        self.sum_rows(cx, &rows, na, nb);
        self.finish(cx, &rows, na, nb);
        Ok(())
    }

    /// The gather straight into the kernel's layout: G[k] = ILB_j[idx[k]] ×
    /// w16[k] × scale, padded to 16 with zeros; per group of 8 entries the
    /// even entries' R, G, B, luminance, then the odd entries'.
    fn gather(&mut self, cx: &SegCtx, w16: usize, idx: usize, ne: usize) {
        let g = cx.p.g;
        let wsc = idx + 4 * ne;
        self.soa.clear();
        self.soa.resize(a16(ne), f32x4::ZERO);
        let wts = &g[w16..w16 + 2 * ne];
        let ids = &g[idx..idx + 4 * ne];
        let mut k = 0usize;
        for (j, inp) in cx.inputs.iter().enumerate() {
            let cnt = u16_at(g, wsc + 2 * j) as usize;
            if let Some(e) = inp {
                let ws = wts[2 * k..2 * (k + cnt)].chunks_exact(2);
                let is = ids[4 * k..4 * (k + cnt)].chunks_exact(4);
                for (kk, (w, i)) in (k..k + cnt).zip(ws.zip(is)) {
                    let w = u16::from_le_bytes([w[0], w[1]]) as f32 * GATHER_SCALE;
                    let i = u32::from_le_bytes([i[0], i[1], i[2], i[3]]) as usize;
                    let v = e.get(i).copied().unwrap_or([0.0; 4]);
                    let x = [w * v[0], w * v[1], w * v[2]];
                    let lum = (x[1] * LUM_G + x[0] * LUM_R) + x[2] * LUM_B;
                    let at = (kk & !7) + 4 * (kk & 1);
                    let lane = (kk & 7) >> 1;
                    self.soa[at].as_array_mut()[lane] = x[0];
                    self.soa[at + 1].as_array_mut()[lane] = x[1];
                    self.soa[at + 2].as_array_mut()[lane] = x[2];
                    self.soa[at + 3].as_array_mut()[lane] = lum;
                }
            }
            k += cnt;
        }
    }

    /// Every row's sums, four plain rows or two directional rows at a time
    /// (as many accumulators as stay in registers) where their bytes lie
    /// inside the block.
    fn sum_rows(&mut self, cx: &SegCtx, rows: &Rows, na: usize, nb: usize) {
        let g = cx.p.g;
        let nchunks = self.soa.len() / 16;
        let (nlen, dlen) = (8 * nchunks, 16 * nchunks);
        let nib = |r: usize| &g[rows.nib + r * rows.row_nib..][..nlen];
        let dirb = |r: usize| &g[rows.dirb + r * rows.ne..][..dlen];
        self.sums.clear();
        let mut r = 0;
        while r < na {
            let with_dir = r < nb;
            let (end, n) = if with_dir { (nb, 2) } else { (na, 4) };
            let last = r + n - 1;
            let fits = last < end
                && rows.nib + last * rows.row_nib + nlen <= g.len()
                && (!with_dir || rows.dirb + last * rows.ne + dlen <= g.len());
            if !fits {
                let s = self.padded_row(cx, rows, r, with_dir, nlen, dlen);
                self.sums.push(s);
                r += 1;
            } else if with_dir {
                let s = rows2_dot(
                    [nib(r), nib(r + 1)],
                    [dirb(r), dirb(r + 1)],
                    &self.soa,
                    cx.dirs,
                );
                self.sums.extend_from_slice(&s);
                r += 2;
            } else {
                let s = rows4_dot([nib(r), nib(r + 1), nib(r + 2), nib(r + 3)], &self.soa);
                self.sums.extend_from_slice(&s);
                r += 4;
            }
        }
    }

    /// One row whose bytes run past the block: the bytes past the row belong
    /// to the next row (or past the block's end, zero); they only ever weight
    /// zero padding.
    fn padded_row(
        &mut self,
        cx: &SegCtx,
        rows: &Rows,
        r: usize,
        with_dir: bool,
        nlen: usize,
        dlen: usize,
    ) -> Sums {
        let g = cx.p.g;
        let pad = |buf: &mut Vec<u8>, o: usize, len: usize| {
            buf.clear();
            buf.extend_from_slice(&g[o.min(g.len())..(o + len).min(g.len())]);
            buf.resize(len, 0);
        };
        pad(&mut self.pad, rows.nib + r * rows.row_nib, nlen);
        if with_dir {
            pad(&mut self.dpad, rows.dirb + r * rows.ne, dlen);
            row_dot(&self.pad, Some((&self.dpad, cx.dirs)), &self.soa)
        } else {
            row_dot(&self.pad, None, &self.soa)
        }
    }

    /// The rows' texels, four at a time, and the directional rows' 2×2
    /// block values.
    fn finish(&mut self, cx: &SegCtx, rows: &Rows, na: usize, nb: usize) {
        let g = cx.p.g;
        let scale = cx.prm.scale;
        let at = |r: usize| {
            let x = u16_at(g, rows.xs + 2 * r) as usize;
            let y = u16_at(g, rows.ys + 2 * r) as usize;
            (x, y)
        };
        for (q, quad) in self.sums.chunks(4).enumerate() {
            let v: [f32x4; 3] = std::array::from_fn(|c| {
                f32x4::from(std::array::from_fn::<f32, 4, _>(|k| {
                    quad.get(k).map_or(0.0, |s| max(0.0, hsum(s.0[c])) * scale)
                }))
            });
            let texels = rgbm4(v);
            for (k, t) in texels.iter().take(quad.len()).enumerate() {
                let (x, y) = at(4 * q + k);
                self.pixels.push(((4 * (y * cx.pitch + x)) as u32, *t));
            }
        }
        for r in 0..nb.min(na) {
            let (x, y) = at(r);
            let dacc = self.sums[r].1;
            let nn = rows.normals + 4 * r;
            let n = [
                g[nn] as f32 * INV_127_5 - 1.0,
                g[nn + 1] as f32 * INV_127_5 - 1.0,
                g[nn + 2] as f32 * INV_127_5 - 1.0,
            ];
            let d3 = if dacc[3] >= MIN_LUM { dacc[3] } else { MIN_LUM };
            let inv = 1.0 / d3;
            let q = [inv * dacc[0], inv * dacc[1], inv * dacc[2], inv * dacc[3]];
            let pr = [n[0] * q[0], n[1] * q[1], n[2] * q[2], 0.0 * q[3]];
            let dot = hsum(pr);
            let mut wv = (dot + 1.0) * 0.5;
            if !(cx.prm.min_dir_weight < wv || wv.is_nan()) {
                wv = cx.prm.min_dir_weight;
            }
            let bi = (y >> 1) * cx.bw + (x >> 1);
            if bi < cx.nblocks {
                self.blocks.push((
                    bi as u32,
                    [q[0] * 0.5 + 0.5, q[1] * 0.5 + 0.5, q[2] * 0.5 + 0.5, wv],
                ));
            }
        }
    }
}
