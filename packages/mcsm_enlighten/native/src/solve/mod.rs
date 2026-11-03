//! SolveIrradianceTask with the kernel the shipped data takes (directional
//! output, RadiosityPrecomp flag 1, the plain SSE path), its RGBM output
//! (format 6, scale 0.125) and the directional block writer
//! (formats/s2/enlighten.md "The irradiance solve", "RGBM output",
//! "Directional output"). Each pixel's sums run in the kernel's operation
//! order; exact divisions stand for the exe's estimates.
//!
//! RadiosityPrecomp (`GESG`) layout used:
//! - +0x08 N segments, +0x0c M input workspaces, u16 +0x10/+0x12 width/height;
//! - +0x20 + 32·i: segment i = u16 A (output pixels), u16 B (pixels with
//!   directional output, the first B), u16 C, u16 D (0 in all shipped
//!   data), u16 E (inputs gathered), u8 shift (nibble packing), u16 F,
//!   i32 offset of its data from the descriptor;
//! - +0x20 + 32·N: M input workspace GUIDs, then M u32 entry counts (the
//!   input lighting buffer's entries − 1) padded to a multiple of 4, then
//!   one neighbour mask byte per 2×2 output block.

mod directional;
mod kernel;

use crate::enl::{i32_at, u16_at, u32_at, RadSystemCore};
use crate::exe_tables::DirTable;
use crate::sse::max;
use directional::write_directional;
use kernel::{hsum, rgbm, row_dot};

const GATHER_SCALE: f32 = f32::from_bits(0x3391_a345); // 6.7817872e-08, the exe's constant
const LUM_R: f32 = f32::from_bits(0x3e59_b3d0); // 0.2126
const LUM_G: f32 = f32::from_bits(0x3f37_1759); // 0.7152
const LUM_B: f32 = f32::from_bits(0x3d93_dd98); // 0.0722
const INV_127_5: f32 = f32::from_bits(0x3c00_8081);
const INV_255: f32 = f32::from_bits(0x3b80_8081);
const MIN_LUM: f32 = f32::from_bits(0x3a83_126f); // 0.001
const RGBM_FLOOR: f32 = f32::from_bits(0x3586_37bd); // 1e-6

/// One system's input lighting buffer (CreateInputLightingBuffer, fp32):
/// its workspace GUID and clusters + 1 + K float4 entries.
#[derive(Clone)]
pub struct InputLighting {
    pub guid: (u64, u64),
    pub entries: Vec<[f32; 4]>,
}

/// GESG facts the solve reads.
pub struct Precomp<'a> {
    pub g: &'a [u8],
    pub n: usize,
    pub m: usize,
    pub width: usize,
    pub height: usize,
}

impl<'a> Precomp<'a> {
    pub fn new(core: &'a RadSystemCore) -> Self {
        let g = core.gesg();
        Precomp {
            g,
            n: u32_at(g, 8) as usize,
            m: u32_at(g, 12) as usize,
            width: u16_at(g, 0x10) as usize,
            height: u16_at(g, 0x12) as usize,
        }
    }

    pub fn workspace_guid(&self, j: usize) -> (u64, u64) {
        let o = 32 * (self.n + 1) + 16 * j;
        (
            crate::enl::u64_at(self.g, o),
            crate::enl::u64_at(self.g, o + 8),
        )
    }

    /// The entry count an input lighting buffer must have, minus one.
    pub fn workspace_count(&self, j: usize) -> usize {
        u32_at(self.g, 32 * (self.n + 1) + 16 * self.m + 4 * j) as usize
    }

    fn neighbours(&self) -> usize {
        32 * (self.n + 1) + 16 * self.m + 4 * a4(self.m)
    }
}

/// PrepareInputLightingList with its validation: per input workspace the
/// buffer whose GUID matches, or none; a buffer whose entry count is not the
/// precompute's + 1 counts as none.
pub fn input_list<'a>(
    core: &RadSystemCore,
    buffers: &[&'a InputLighting],
) -> Vec<Option<&'a [[f32; 4]]>> {
    let p = Precomp::new(core);
    (0..p.m)
        .map(|j| {
            let g = p.workspace_guid(j);
            buffers
                .iter()
                .find(|b| b.guid == g)
                .filter(|b| b.entries.len() == p.workspace_count(j) + 1)
                .map(|b| b.entries.as_slice())
        })
        .collect()
}

/// One worker's share of a solve: its scratch and the results it hands
/// back for the in-order merge.
#[derive(Default)]
struct Worker {
    soa: Vec<wide::f32x4>,
    gather: Vec<[f32; 4]>,
    pad: Vec<u8>,
    dpad: Vec<u8>,
    /// (byte offset in the irradiance slice, RGBM texel)
    pixels: Vec<(u32, [u8; 4])>,
    /// (2×2 block index, directional value), in segment order
    blocks: Vec<(u32, [f32; 4])>,
    err: Option<SolveError>,
}

/// Scratch the solve reuses between frames (the job's workspace), and how
/// many worker threads it splits a system's segments over (rayon's pool;
/// 1 = on the calling thread, as the exe's one job per system).
pub struct Scratch {
    threads: usize,
    workers: Vec<Worker>,
    flags: Vec<u8>,
    blocks: Vec<[f32; 4]>,
}

impl Default for Scratch {
    fn default() -> Self {
        Scratch::with_threads(1)
    }
}

impl Scratch {
    pub fn with_threads(threads: usize) -> Self {
        let threads = threads.max(1);
        Scratch {
            threads,
            workers: (0..threads).map(|_| Worker::default()).collect(),
            flags: Vec::new(),
            blocks: Vec::new(),
        }
    }
}

/// What the solve job passes besides the system (formats/s2/enlighten.md
/// "Jobs").
#[derive(Clone, Copy)]
pub struct SolveParams {
    /// RGBM scale (+0x2c): 0.125, i.e. range 8.
    pub scale: f32,
    /// The lowest directional weight: 0.5 when +0x68 is set (as the job
    /// leaves it), else 1.0.
    pub min_dir_weight: f32,
}

impl Default for SolveParams {
    fn default() -> Self {
        SolveParams {
            scale: 0.125,
            min_dir_weight: 0.5,
        }
    }
}

#[derive(Debug, Clone)]
pub enum SolveError {
    InputCount,
    Unsupported(&'static str),
}

#[inline(always)]
fn a4(x: usize) -> usize {
    (x + 3) & !3
}

#[inline(always)]
fn a16(x: usize) -> usize {
    (x + 15) & !15
}

/// Solves one system: writes the irradiance slice and the directional slice
/// (each width × height RGBA8, row pitch `pitch` pixels). The caller
/// clears both slices first, as the job does.
#[allow(clippy::too_many_arguments)]
pub fn solve(
    core: &RadSystemCore,
    inputs: &[Option<&[[f32; 4]]>],
    dirs: &DirTable,
    prm: SolveParams,
    s: &mut Scratch,
    irr: &mut [u8],
    dir: &mut [u8],
    pitch: usize,
) -> Result<(), SolveError> {
    let p = Precomp::new(core);
    if inputs.len() != p.m {
        return Err(SolveError::InputCount);
    }
    let bw = p.width / 2;
    let bh = p.height / 2;
    let nblocks = bw * bh;
    // split the segments into ranges of about equal work (Σ A·E)
    let g = p.g;
    let work: Vec<u64> = (0..p.n)
        .map(|i| u16_at(g, 0x20 + 32 * i) as u64 * (u16_at(g, 0x28 + 32 * i) as u64 + 16))
        .collect();
    let total: u64 = work.iter().sum();
    let t = s.threads.min(p.n.max(1));
    let mut bounds = vec![0usize];
    let mut acc = 0u64;
    for (i, w) in work.iter().enumerate() {
        acc += w;
        if bounds.len() < t && acc * t as u64 >= total * bounds.len() as u64 {
            bounds.push(i + 1);
        }
    }
    while bounds.len() <= t {
        bounds.push(p.n);
    }
    *bounds.last_mut().unwrap() = p.n;
    let ctx = SegCtx {
        p: &p,
        inputs,
        dirs,
        prm,
        pitch,
        bw,
        nblocks,
    };
    if t == 1 {
        s.workers[0].run(&ctx, 0, p.n);
    } else {
        use rayon::prelude::*;
        s.workers[..t]
            .par_iter_mut()
            .enumerate()
            .for_each(|(i, w)| w.run(&ctx, bounds[i], bounds[i + 1]));
    }
    s.flags.clear();
    s.flags.resize(nblocks, 0xff);
    s.blocks.resize(nblocks, [0.0; 4]);
    for w in &s.workers[..t] {
        if let Some(e) = &w.err {
            return Err(e.clone());
        }
        for &(o, px) in &w.pixels {
            let o = o as usize;
            if o + 4 <= irr.len() {
                irr[o..o + 4].copy_from_slice(&px);
            }
        }
        for &(bi, v) in &w.blocks {
            s.blocks[bi as usize] = v;
            s.flags[bi as usize] = 0;
        }
    }
    write_directional(&p, &s.flags, &s.blocks, bw, bh, dir, pitch);
    Ok(())
}

struct SegCtx<'a> {
    p: &'a Precomp<'a>,
    inputs: &'a [Option<&'a [[f32; 4]]>],
    dirs: &'a DirTable,
    prm: SolveParams,
    pitch: usize,
    bw: usize,
    nblocks: usize,
}

impl Worker {
    fn run(&mut self, cx: &SegCtx, first: usize, end: usize) {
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
        let w16 = base;
        let idx = a4(base + 2 * ne);
        let wsc = idx + 4 * ne;
        let dirb = a16(idx + 4 * (ne + nf));
        let nib = dirb + nb * ne;
        let coords = a4(nib + ((na * ne) >> shift));
        let xs = coords;
        let ys = coords + 2 * na;
        let normals = coords + 4 * na;

        // Gather: G[k] = ILB_j[idx[k]] × w16[k] × scale.
        let ne16 = a16(ne);
        self.gather.clear();
        self.gather.resize(ne16, [0.0; 4]);
        let mut k = 0usize;
        for (j, inp) in cx.inputs.iter().enumerate() {
            let cnt = u16_at(g, wsc + 2 * j) as usize;
            if let Some(e) = inp {
                for kk in k..k + cnt {
                    let w = u16_at(g, w16 + 2 * kk) as f32 * GATHER_SCALE;
                    let i = u32_at(g, idx + 4 * kk) as usize;
                    let v = e.get(i).copied().unwrap_or([0.0; 4]);
                    self.gather[kk] = [w * v[0], w * v[1], w * v[2], w * v[3]];
                }
            }
            k += cnt;
        }
        // AoS → SoA in groups of 8: even entries' R, G, B,
        // luminance, then the odd entries'.
        self.soa.clear();
        for grp in 0..ne16 / 8 {
            for half in 0..2 {
                let e: [[f32; 4]; 4] = std::array::from_fn(|l| self.gather[8 * grp + 2 * l + half]);
                self.soa
                    .push(wide::f32x4::from([e[0][0], e[1][0], e[2][0], e[3][0]]));
                self.soa
                    .push(wide::f32x4::from([e[0][1], e[1][1], e[2][1], e[3][1]]));
                self.soa
                    .push(wide::f32x4::from([e[0][2], e[1][2], e[2][2], e[3][2]]));
                self.soa.push(wide::f32x4::from(
                    e.map(|v| (v[1] * LUM_G + v[0] * LUM_R) + v[2] * LUM_B),
                ));
            }
        }
        let nchunks = ne16 / 16;
        let row_nib = ne.div_ceil(2);
        let scale = cx.prm.scale;
        for r in 0..na {
            let with_dir = r < nb;
            let nrow = nib + r * row_nib;
            let drow = dirb + r * ne;
            // bytes past the row belong to the next row (or past the
            // block's end: zero); they only ever weight zero padding
            let nlen = 8 * nchunks;
            let nb_bytes: &[u8] = if nrow + nlen <= g.len() {
                &g[nrow..nrow + nlen]
            } else {
                self.pad.clear();
                self.pad.extend_from_slice(&g[nrow.min(g.len())..]);
                self.pad.resize(nlen, 0);
                &self.pad
            };
            let (acc, dacc) = if with_dir {
                let dlen = 16 * nchunks;
                let db: &[u8] = if drow + dlen <= g.len() {
                    &g[drow..drow + dlen]
                } else {
                    self.dpad.clear();
                    self.dpad.extend_from_slice(&g[drow.min(g.len())..]);
                    self.dpad.resize(dlen, 0);
                    &self.dpad
                };
                row_dot::<true>(nb_bytes, db, &self.soa, cx.dirs)
            } else {
                row_dot::<false>(nb_bytes, &[], &self.soa, cx.dirs)
            };
            let x = u16_at(g, xs + 2 * r) as usize;
            let y = u16_at(g, ys + 2 * r) as usize;
            let v = [
                max(0.0, hsum(acc[0])) * scale,
                max(0.0, hsum(acc[1])) * scale,
                max(0.0, hsum(acc[2])) * scale,
            ];
            self.pixels.push(((4 * (y * cx.pitch + x)) as u32, rgbm(v)));
            if with_dir {
                let nn = normals + 4 * r;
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
        Ok(())
    }
}
