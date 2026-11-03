//! The basis tables the solve and the probe solve read from Minecraft2.exe's
//! .rdata (formats/s2/enlighten.md "The irradiance solve", "The probe
//! solve"): found through the PE section table, never stored in git.

use crate::enl::{u16_at, u32_at};

/// The solver's direction basis: 256 float4 in Minecraft2.exe's .rdata at
/// `EXE_VA` (entry 0 is (0, 0, 0, 1); formats/s2/enlighten.md "The
/// irradiance solve"); read from the exe, never stored in git.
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
