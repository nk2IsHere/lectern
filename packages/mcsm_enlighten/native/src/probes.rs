//! SolveEntireProbeSetTask as the probe set job calls it: L1 spherical
//! harmonics, 4 coefficients per channel in fp32 (formats/s2/enlighten.md
//! "The probe solve"). Each probe's SH is Σ over its gathered inputs of the
//! input's colour × the squared 4-bit weight × the SH basis row of the
//! input's direction (a 256-entry table in the exe, like the solve's), in
//! the kernel's order.
//!
//! EntireProbeSetPrecomp (`GESH`): +0x08 N segments, +0x0c M input
//! workspaces; segment i at +0x10 + 16·i: u16 P (probes), u16 E (inputs),
//! u16 F, i32 offset of its data from the descriptor. Data: E u16 gather
//! weights, then (4-aligned) E u32 input lighting entry indices, M u16
//! counts per workspace; at 4·(E + F) + 14 bytes after the indices P rows of
//! ⌈E/2⌉ nibble bytes, then P rows of E direction bytes, then (4-aligned)
//! the P probes' output indices (u32).

use crate::enl::{i32_at, u16_at, u32_at, RadProbeSetCore};
use crate::exe_tables::ShTable;

const GATHER_SCALE: f32 = f32::from_bits(0x3391_a345);

/// The probe set's input list: per input workspace (GESH's GUID list,
/// +0x10 + 16·N) the matching input lighting buffer, matched as the solve's
/// (formats/s2/enlighten.md "Jobs").
pub fn probe_input_list<'a>(
    core: &RadProbeSetCore,
    buffers: &[&'a crate::solve::InputLighting],
) -> Vec<Option<&'a [[f32; 4]]>> {
    let g = core.gesh();
    let n = u32_at(g, 8) as usize;
    let m = u32_at(g, 12) as usize;
    (0..m)
        .map(|j| {
            let o = 0x10 + 16 * n + 16 * j;
            let guid = (crate::enl::u64_at(g, o), crate::enl::u64_at(g, o + 8));
            let count = u32_at(g, 0x10 + 16 * n + 16 * m + 4 * j) as usize;
            buffers
                .iter()
                .find(|b| b.guid == guid)
                .filter(|b| b.entries.len() == count + 1)
                .map(|b| b.entries.as_slice())
        })
        .collect()
}

/// Per segment: its gathered inputs and its probes' results, kept from
/// frame to frame so a solve allocates nothing.
#[derive(Default)]
pub struct ProbeScratch {
    segs: Vec<SegScratch>,
    /// The input lighting the last solve read, per input workspace: the
    /// SH is a function of it alone, so equal inputs keep the last output.
    last: Vec<Option<Vec<[f32; 4]>>>,
    solved: bool,
}

/// A segment's gathered inputs and its probes' SH.
type SegScratch = (Vec<[f32; 4]>, Vec<[f32; 12]>);

/// One `GESH` segment's tables (offsets into the block).
struct Seg {
    np: usize,
    ne: usize,
    base: usize,
    idx: usize,
    wsc: usize,
    nib: usize,
    dirb: usize,
    probes: usize,
}

fn segment(g: &[u8], seg: usize) -> Seg {
    let d = 0x10 + 16 * seg;
    let np = u16_at(g, d) as usize;
    let ne = u16_at(g, d + 2) as usize;
    let nf = u16_at(g, d + 4) as usize;
    let base = (d as isize + i32_at(g, d + 8) as isize) as usize;
    let idx = (base + 2 * ne + 3) & !3;
    let wsc = idx + 4 * ne;
    let nib = idx + 4 * (ne + nf) + 14;
    let dirb = nib + np * ne.div_ceil(2);
    let probes = (dirb + np * ne + 3) & !3;
    Seg {
        np,
        ne,
        base,
        idx,
        wsc,
        nib,
        dirb,
        probes,
    }
}

/// The kernel's order of a chunk's 16 entries.
const ORDER: [usize; 16] = [0, 2, 4, 6, 1, 3, 5, 7, 8, 10, 12, 14, 9, 11, 13, 15];

/// One segment: gather its inputs, then each probe's three channels × four
/// coefficients, entries added in the kernel's order.
fn solve_segment(
    g: &[u8],
    s: &Seg,
    inputs: &[Option<&[[f32; 4]]>],
    sh: &ShTable,
    gather: &mut Vec<[f32; 4]>,
    res: &mut Vec<[f32; 12]>,
) {
    use wide::f32x4;
    let ne16 = (s.ne + 15) & !15;
    gather.clear();
    gather.resize(ne16, [0.0; 4]);
    let mut k = 0;
    for (j, inp) in inputs.iter().enumerate() {
        let cnt = u16_at(g, s.wsc + 2 * j) as usize;
        if let Some(e) = inp {
            for kk in k..k + cnt {
                let w = u16_at(g, s.base + 2 * kk) as f32 * GATHER_SCALE;
                let v = e
                    .get(u32_at(g, s.idx + 4 * kk) as usize)
                    .copied()
                    .unwrap_or([0.0; 4]);
                gather[kk] = [w * v[0], w * v[1], w * v[2], w * v[3]];
            }
        }
        k += cnt;
    }
    let row_nib = s.ne.div_ceil(2);
    res.clear();
    // Entries past E gather zero, so their products add nothing; the
    // kernel still runs whole chunks of 16, in its order. Probes are solved
    // four at a time, each with its own accumulators in the exe's order,
    // so the adds of different probes overlap.
    let nib_sq: [f32x4; 16] = std::array::from_fn(|n| f32x4::splat((n * n) as f32));
    let mut p = 0;
    while p < s.np {
        let n = (s.np - p).min(4);
        let mut acc = [[f32x4::ZERO; 3]; 4];
        let rows: [(usize, usize); 4] = std::array::from_fn(|k| {
            let q = p + k.min(n - 1);
            (s.nib + q * row_nib, s.dirb + q * s.ne)
        });
        let full = s.ne / 16 * 16;
        let entry = |ee: usize, acc: &mut [[f32x4; 3]; 4]| {
            let v = gather[ee];
            let (v0, v1, v2) = (f32x4::splat(v[0]), f32x4::splat(v[1]), f32x4::splat(v[2]));
            for (k, a) in acc.iter_mut().enumerate().take(n) {
                let byte = g[rows[k].0 + ee / 2];
                let nib = if ee % 2 == 0 { byte & 15 } else { byte >> 4 } as usize;
                let x = nib_sq[nib] * f32x4::from(sh.0[g[rows[k].1 + ee] as usize]);
                a[0] += v0 * x;
                a[1] += x * v1;
                a[2] += v2 * x;
            }
        };
        for c in (0..full).step_by(16) {
            for &q in &ORDER {
                entry(c + q, &mut acc);
            }
        }
        if full < s.ne {
            for &q in &ORDER {
                if full + q < s.ne {
                    entry(full + q, &mut acc);
                }
            }
        }
        for a in acc.iter().take(n) {
            let (r0, r1, r2) = (a[0].to_array(), a[1].to_array(), a[2].to_array());
            res.push(std::array::from_fn(|i| match i / 4 {
                0 => r0[i % 4],
                1 => r1[i % 4],
                _ => r2[i % 4],
            }));
        }
        p += n;
    }
}

/// A buffer's bits, for comparing inputs exactly (NaN payloads and signed
/// zeros included).
fn f32_bits(v: &[[f32; 4]]) -> impl PartialEq + '_ {
    struct Bits<'a>(&'a [[f32; 4]]);
    impl PartialEq for Bits<'_> {
        fn eq(&self, o: &Self) -> bool {
            self.0.len() == o.0.len()
                && self
                    .0
                    .iter()
                    .zip(o.0)
                    .all(|(a, b)| a.map(f32::to_bits) == b.map(f32::to_bits))
        }
    }
    Bits(v)
}

/// Solves the probe set into `out` (probes_output × 12 floats: the R, G and
/// B channels' four L1 coefficients).
pub fn solve_probes(
    core: &RadProbeSetCore,
    inputs: &[Option<&[[f32; 4]]>],
    sh: &ShTable,
    out: &mut [f32],
) {
    solve_probes_in(core, inputs, sh, &mut ProbeScratch::default(), out, false);
}

/// The same with kept scratch; with `par` the segments run as tasks on the
/// current rayon pool (each writes its own probes, so the bits don't
/// change).
pub fn solve_probes_in(
    core: &RadProbeSetCore,
    inputs: &[Option<&[[f32; 4]]>],
    sh: &ShTable,
    scratch: &mut ProbeScratch,
    out: &mut [f32],
    par: bool,
) {
    use rayon::prelude::*;
    let same = scratch.solved
        && scratch.last.len() == inputs.len()
        && scratch
            .last
            .iter()
            .zip(inputs)
            .all(|(a, b)| a.as_deref().map(f32_bits) == b.map(f32_bits));
    if same {
        return;
    }
    // Kept buffers are refilled in place; they are only made again when the
    // input list's shape changes.
    let fits = scratch.last.len() == inputs.len()
        && scratch
            .last
            .iter()
            .zip(inputs)
            .all(|(a, b)| a.as_ref().map(Vec::len) == b.map(<[_]>::len));
    if fits {
        for (a, b) in scratch.last.iter_mut().zip(inputs) {
            if let (Some(a), Some(b)) = (a, b) {
                a.copy_from_slice(b);
            }
        }
    } else {
        scratch.last.clear();
        scratch
            .last
            .extend(inputs.iter().map(|i| i.map(<[_]>::to_vec)));
    }
    scratch.solved = true;
    let g = core.gesh();
    let n = u32_at(g, 8) as usize;
    scratch.segs.resize_with(n, Default::default);
    let run = |(i, (gather, res)): (usize, &mut SegScratch)| {
        solve_segment(g, &segment(g, i), inputs, sh, gather, res);
    };
    if par {
        scratch.segs.par_iter_mut().enumerate().for_each(run);
    } else {
        scratch.segs.iter_mut().enumerate().for_each(run);
    }
    for (i, (_, res)) in scratch.segs.iter().enumerate() {
        let s = segment(g, i);
        for (p, r) in res.iter().enumerate() {
            let o = 12 * u32_at(g, s.probes + 4 * p) as usize;
            if o + 12 <= out.len() {
                out[o..o + 12].copy_from_slice(r);
            }
        }
    }
}
