//! Paths of the local data the tests and tools use (never in git): the
//! extracted `.enl` files, the S2 oracle dumps and Minecraft2.exe. Tests
//! skip when they are absent.
use std::path::PathBuf;

/// The data dir as mcsm_paths finds it: $MCSM_DATA, else the repo's
/// `data/` (a worktree sets MCSM_DATA to share the main checkout's).
pub fn data_dir() -> PathBuf {
    if let Some(d) = std::env::var_os("MCSM_DATA").filter(|d| !d.is_empty()) {
        return PathBuf::from(d);
    }
    // packages/mcsm_enlighten/native → the repo root
    let mut p = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    for _ in 0..3 {
        p.pop();
    }
    p.join("data")
}

pub fn enl(scene: &str) -> Option<Vec<u8>> {
    std::fs::read(data_dir().join("s2enl").join(format!("{scene}.enl"))).ok()
}

pub fn oracle(run: &str, file: &str) -> Option<Vec<u8>> {
    std::fs::read(data_dir().join("evidence/s2h2/oracle").join(run).join(file)).ok()
}

/// Minecraft2.exe: $MCSM_S2_EXE, else s2/Minecraft2.exe beside the data dir.
pub fn exe() -> Option<Vec<u8>> {
    if let Ok(p) = std::env::var("MCSM_S2_EXE") {
        return std::fs::read(p).ok();
    }
    let d = data_dir();
    std::fs::read(d.parent()?.join("s2/Minecraft2.exe")).ok()
}

/// An input lighting buffer dump (0x20-byte header: GUID at 0, then float4s).
pub fn ilb_from_dump(b: &[u8]) -> crate::solve::InputLighting {
    let guid = (crate::enl::u64_at(b, 0), crate::enl::u64_at(b, 8));
    let entries = b[0x20..]
        .chunks_exact(16)
        .map(|c| {
            std::array::from_fn(|i| f32::from_le_bytes(c[4 * i..4 * i + 4].try_into().unwrap()))
        })
        .collect();
    crate::solve::InputLighting { guid, entries }
}
