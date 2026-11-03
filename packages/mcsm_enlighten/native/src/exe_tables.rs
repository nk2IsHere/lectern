//! The basis tables the solve and the probe solve read from Minecraft2.exe's
//! constant data (formats/s2/enlighten.md "The irradiance solve", "The probe
//! solve"): the slicer finds them in the exe and copies them into the slice
//! (`enlighten/basis_solve.bin`, `basis_probe.bin`); they never go into git.

fn float4s(b: &[u8]) -> Option<[[f32; 4]; 256]> {
    if b.len() < 4096 {
        return None;
    }
    Some(std::array::from_fn(|i| {
        std::array::from_fn(|c| {
            f32::from_le_bytes(b[16 * i + 4 * c..16 * i + 4 * c + 4].try_into().unwrap())
        })
    }))
}

/// The solver's direction basis: 256 float4, entry 0 (0, 0, 0, 1), then
/// unit directions with w = 1.
pub struct DirTable(pub [[f32; 4]; 256]);

impl DirTable {
    /// From the raw table bytes (4096, little-endian f32).
    pub fn from_bytes(b: &[u8]) -> Option<DirTable> {
        float4s(b).map(DirTable)
    }
}

/// The probe solve's SH basis: 256 float4, the same directions as
/// (1, x, y, z) after entry 0 (1, 0, 0, 0).
pub struct ShTable(pub [[f32; 4]; 256]);

impl ShTable {
    pub fn from_bytes(b: &[u8]) -> Option<ShTable> {
        float4s(b).map(ShTable)
    }
}
