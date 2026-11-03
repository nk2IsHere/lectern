//! SolveIrradianceTask (0x140b17230) with the kernel the shipped data takes
//! (0x140b25540 → 0x140b18600: directional output, RadiosityPrecomp flag 1,
//! the plain SSE path), its RGBM output (format 6,
//! scale 0.125) and the directional block writer (0x140b18400 →
//! 0x140b17710). Traced in docs/formats/enlighten.md "The irradiance
//! solve". Plain IEEE float maths with exact divisions, in the kernel's
//! operation order (docs/memory/feedback-middleware-math.md).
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

use crate::enl::{i32_at, u16_at, u32_at, RadSystemCore};
use crate::sse::{cvtps2dq, cvttss2si64, max, min, sat_u8};

const GATHER_SCALE: f32 = f32::from_bits(0x3391_a345); // 6.7817872e-08 (0x140da6be4)
const LUM_R: f32 = f32::from_bits(0x3e59_b3d0); // 0.2126
const LUM_G: f32 = f32::from_bits(0x3f37_1759); // 0.7152
const LUM_B: f32 = f32::from_bits(0x3d93_dd98); // 0.0722
const INV_127_5: f32 = f32::from_bits(0x3c00_8081);
const INV_255: f32 = f32::from_bits(0x3b80_8081);
const MIN_LUM: f32 = f32::from_bits(0x3a83_126f); // 0.001
const RGBM_FLOOR: f32 = f32::from_bits(0x3586_37bd); // 1e-6

/// The solver's direction basis: 256 float4 at 0x140daae00 in
/// Minecraft2.exe's .rdata (entry 0 is (0, 0, 0, 1)). Read from the exe by
/// the slicer, never stored in git.
pub struct DirTable(pub [[f32; 4]; 256]);

impl DirTable {
    pub const EXE_VA: u64 = 0x1_40da_ae00;

    /// From the raw table bytes (4096, little-endian f32).
    pub fn from_bytes(b: &[u8]) -> Option<DirTable> {
        if b.len() < 4096 {
            return None;
        }
        let mut t = [[0f32; 4]; 256];
        for (i, e) in t.iter_mut().enumerate() {
            for (c, v) in e.iter_mut().enumerate() {
                *v = f32::from_le_bytes(b[16 * i + 4 * c..16 * i + 4 * c + 4].try_into().unwrap());
            }
        }
        Some(DirTable(t))
    }

    /// From Minecraft2.exe's bytes: maps the VA through the PE section table.
    pub fn from_exe(exe: &[u8]) -> Option<DirTable> {
        pe_bytes(exe, Self::EXE_VA, 4096).and_then(Self::from_bytes)
    }
}

/// `len` bytes at virtual address `va` of a PE32+ image (file bytes).
pub fn pe_bytes(exe: &[u8], va: u64, len: usize) -> Option<&[u8]> {
    if exe.len() < 0x40 || &exe[..2] != b"MZ" {
        return None;
    }
    let pe = u32_at(exe, 0x3c) as usize;
    let nsec = u16_at(exe, pe + 6) as usize;
    let opt = u16_at(exe, pe + 20) as usize;
    let base = u64::from_le_bytes(exe[pe + 24 + 24..pe + 24 + 32].try_into().ok()?);
    let rva = va.checked_sub(base)? as usize;
    let st = pe + 24 + opt;
    for i in 0..nsec {
        let s = st + 40 * i;
        let vsize = u32_at(exe, s + 8) as usize;
        let vaddr = u32_at(exe, s + 12) as usize;
        let rawsize = u32_at(exe, s + 16) as usize;
        let rawptr = u32_at(exe, s + 20) as usize;
        if rva >= vaddr && rva + len <= vaddr + vsize.max(rawsize) && rva + len <= vaddr + rawsize {
            let o = rawptr + rva - vaddr;
            return exe.get(o..o + len);
        }
    }
    None
}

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

/// PrepareInputLightingList (0x140b182d0) with the validation of
/// 0x140b13a50/0x140b17410: per input workspace the buffer whose GUID
/// matches, or none; a buffer whose entry count is not the precompute's + 1
/// counts as none.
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

/// What the job passes besides the system (0x1401f9040 and 0x140b13f00).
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

/// RGBM ×(1/scale) encode of one RGB value, as format 6 (0x140b1b9cc).
#[inline]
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

/// The end-of-row reduction of a 4-lane accumulator (shufps 0x4e then
/// 0xb1): (x1 + x3) + (x0 + x2).
#[inline(always)]
fn hsum(x: [f32; 4]) -> f32 {
    (x[1] + x[3]) + (x[0] + x[2])
}

/// Solves one system: writes the irradiance slice and the directional slice
/// (each width × height RGBA8, row pitch `pitch` pixels). The caller
/// clears both slices first, as the job does (0x1401f914d).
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

        // Gather (0x140b189b4): G[k] = ILB_j[idx[k]] × w16[k] × scale.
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
        // AoS → SoA in groups of 8 (0x140b18e60): even entries' R, G, B,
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

#[inline]
fn row_dot<const DIR: bool>(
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

/// 0x140b17710: each solved 2×2 block's directional value upsampled to its
/// four texels with weights 9/16, 3/16, 3/16, 1/16 from its neighbours
/// (missing ones extrapolated), clamped to [0, 1], ×255, truncated.
fn write_directional(
    p: &Precomp,
    flags: &[u8],
    blocks: &[[f32; 4]],
    bw: usize,
    bh: usize,
    out: &mut [u8],
    pitch: usize,
) {
    use wide::f32x4;
    let nbr = p.neighbours();
    let g = p.g;
    let k255 = f32x4::splat(255.0);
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
        f32x4::splat(0.5625),
        f32x4::splat(0.1875),
        f32x4::splat(0.0625),
    );
    for by in 0..bh {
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
            put(out, 2 * bx, 2 * by, (u3 + lc) + ul * c1);
            put(out, 2 * bx, 2 * by + 1, (d3 + lc) + dl * c1);
            put(out, 2 * bx + 1, 2 * by, (rc + u3) + ur * c1);
            put(out, 2 * bx + 1, 2 * by + 1, (rc + d3) + dr * c1);
        }
    }
}
