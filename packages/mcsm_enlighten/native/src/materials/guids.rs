//! MaterialGuids: which ClusterMaterials entries a change names
//! (formats/s2/enlighten.md "Materials"). GUIDs are two u64s, a kind (0
//! instance, 2 mesh, 3 material) and a Symbol; each table is sorted and
//! searched as the SDK's lower bound does.

use crate::enl::{u16_at, u32_at, u64_at};

/// The block's tables: +4/+8 the instances (24 bytes: GUID, u32 mesh list,
/// u16 instance id at +0x14), +0x10 the instances' mesh lists (u32 count,
/// u32 first), +0x18 the meshes (32 bytes: GUID, +0x14 material count,
/// +0x18 first material, u16 mesh id at +0x1c), +0x20 the materials (24
/// bytes: GUID, u32 material id).
pub struct MaterialGuids<'a> {
    pub d: &'a [u8],
}

/// The first index in `n` entries of `stride` bytes from `base` whose GUID
/// is not below `key`.
fn lower_bound(d: &[u8], base: usize, n: usize, stride: usize, key: (u64, u64)) -> usize {
    let (mut lo, mut len) = (0usize, n);
    while len > 0 {
        let half = len / 2;
        let o = base + stride * (lo + half);
        let g = (u64_at(d, o), u64_at(d, o + 8));
        if g < key {
            lo += half + 1;
            len -= half + 1;
        } else {
            len = half;
        }
    }
    lo
}

impl<'a> MaterialGuids<'a> {
    /// The entry ids (instance id << 48 | mesh id << 32 | material id) of
    /// material `material` in every mesh of instance `instance`, the case
    /// the game's changes use (a given instance, every mesh, a given
    /// material).
    pub fn ids(&self, instance: u64, material: u64) -> Vec<u64> {
        let d = self.d;
        let (ni, oi) = (u32_at(d, 4) as usize, u32_at(d, 8) as usize);
        let key = (0, instance);
        let i = lower_bound(d, oi, ni, 24, key);
        let io = oi + 24 * i;
        if i == ni || (u64_at(d, io), u64_at(d, io + 8)) != key {
            return Vec::new();
        }
        let inst_id = u16_at(d, io + 0x14) as u64;
        let ml = u32_at(d, 0x10) as usize + 8 * u32_at(d, io + 0x10) as usize;
        let (count, first) = (u32_at(d, ml) as usize, u32_at(d, ml + 4) as usize);
        let (om, ot) = (u32_at(d, 0x18) as usize, u32_at(d, 0x20) as usize);
        let mut out = Vec::new();
        for k in 0..count {
            let mo = om + 32 * (first + k);
            let (mc, mf) = (u32_at(d, mo + 0x14) as usize, u32_at(d, mo + 0x18) as usize);
            let mesh_id = u16_at(d, mo + 0x1c) as u64;
            let base = ot + 24 * mf;
            let key = (3, material);
            let j = lower_bound(d, base, mc, 24, key);
            let to = base + 24 * j;
            if j < mc && (u64_at(d, to), u64_at(d, to + 8)) == key {
                out.push((inst_id << 48) | (mesh_id << 32) | u32_at(d, to + 0x10) as u64);
            }
        }
        out
    }

    /// Every material Symbol the system names.
    pub fn materials(&self) -> Vec<u64> {
        let d = self.d;
        let (n, o) = (u32_at(d, 0x1c) as usize, u32_at(d, 0x20) as usize);
        (0..n).map(|i| u64_at(d, o + 24 * i + 8)).collect()
    }

    /// Every instance Symbol the system names.
    pub fn instances(&self) -> Vec<u64> {
        let d = self.d;
        let (ni, oi) = (u32_at(d, 4) as usize, u32_at(d, 8) as usize);
        (0..ni).map(|i| u64_at(d, oi + 24 * i + 8)).collect()
    }
}
