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
use crate::solve::pe_bytes;

const GATHER_SCALE: f32 = f32::from_bits(0x3391_a345);

/// The probe solve's SH basis: 256 float4 in Minecraft2.exe's .rdata at
/// `EXE_VA` (formats/s2/enlighten.md "The probe solve"); read from the exe,
/// never stored in git.
pub struct ShTable(pub [[f32; 4]; 256]);

impl ShTable {
    pub const EXE_VA: u64 = 0x1_40da_3280;

    pub fn from_bytes(b: &[u8]) -> Option<ShTable> {
        if b.len() < 4096 {
            return None;
        }
        Some(ShTable(std::array::from_fn(|i| {
            std::array::from_fn(|c| {
                f32::from_le_bytes(b[16 * i + 4 * c..16 * i + 4 * c + 4].try_into().unwrap())
            })
        })))
    }

    pub fn from_exe(exe: &[u8]) -> Option<ShTable> {
        pe_bytes(exe, Self::EXE_VA, 4096).and_then(Self::from_bytes)
    }
}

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

/// Solves the probe set into `out` (probes_output × 12 floats: the R, G and
/// B channels' four L1 coefficients).
pub fn solve_probes(
    core: &RadProbeSetCore,
    inputs: &[Option<&[[f32; 4]]>],
    sh: &ShTable,
    out: &mut [f32],
) {
    let g = core.gesh();
    let n = u32_at(g, 8) as usize;
    let mut gather: Vec<[f32; 4]> = Vec::new();
    for seg in 0..n {
        let d = 0x10 + 16 * seg;
        let np = u16_at(g, d) as usize;
        let ne = u16_at(g, d + 2) as usize;
        let nf = u16_at(g, d + 4) as usize;
        let base = (d as isize + i32_at(g, d + 8) as isize) as usize;
        let idx = (base + 2 * ne + 3) & !3;
        let wsc = idx + 4 * ne;
        let nib = idx + 4 * (ne + nf) + 14;
        let row_nib = ne.div_ceil(2);
        let dirb = nib + np * row_nib;
        let probes = (dirb + np * ne + 3) & !3;
        let ne16 = (ne + 15) & !15;
        gather.clear();
        gather.resize(ne16, [0.0; 4]);
        let mut k = 0;
        for (j, inp) in inputs.iter().enumerate() {
            let cnt = u16_at(g, wsc + 2 * j) as usize;
            if let Some(e) = inp {
                for kk in k..k + cnt {
                    let w = u16_at(g, base + 2 * kk) as f32 * GATHER_SCALE;
                    let v = e
                        .get(u32_at(g, idx + 4 * kk) as usize)
                        .copied()
                        .unwrap_or([0.0; 4]);
                    gather[kk] = [w * v[0], w * v[1], w * v[2], w * v[3]];
                }
            }
            k += cnt;
        }
        for p in 0..np {
            let mut acc = [[0f32; 4]; 3];
            let nrow = nib + p * row_nib;
            let drow = dirb + p * ne;
            for e in 0..ne16 {
                // entry e of its chunk: nibble e % 2 of byte e / 2 of the
                // chunk's 8; the kernel adds entries 0,2,4,6 / 1,3,5,7 /
                // 8,10,12,14 / 9,11,13,15 of each chunk in that order
                let c = e / 16;
                let q = e % 16;
                let order = [0, 2, 4, 6, 1, 3, 5, 7, 8, 10, 12, 14, 9, 11, 13, 15][q];
                let ee = 16 * c + order;
                let byte = g.get(nrow + ee / 2).copied().unwrap_or(0);
                let nibv = if ee % 2 == 0 { byte & 15 } else { byte >> 4 } as u32;
                let w = (nibv * nibv) as f32;
                let t = &sh.0[g.get(drow + ee).copied().unwrap_or(0) as usize];
                let x = [w * t[0], w * t[1], w * t[2], w * t[3]];
                let v = gather[ee];
                for l in 0..4 {
                    acc[0][l] += v[0] * x[l];
                    acc[1][l] += x[l] * v[1];
                    acc[2][l] += v[2] * x[l];
                }
            }
            let o = 12 * u32_at(g, probes + 4 * p) as usize;
            if o + 12 <= out.len() {
                for c in 0..3 {
                    out[o + 4 * c..o + 4 * c + 4].copy_from_slice(&acc[c]);
                }
            }
        }
    }
}
