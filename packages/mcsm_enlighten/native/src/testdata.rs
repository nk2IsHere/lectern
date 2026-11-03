//! Paths of the local data the tests and tools use (never in git): the
//! extracted `.enl` files, the S2 oracle dumps and Minecraft2.exe. Tests
//! skip when they are absent.
use std::path::PathBuf;

/// The repo's data dir ($MCSM_DATA or <repo>/data).
pub fn data_dir() -> PathBuf {
    if let Ok(d) = std::env::var("MCSM_DATA") {
        return PathBuf::from(d);
    }
    let mut p = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    // packages/mcsm_enlighten/native → repo root; worktrees under
    // data/work/<name> use the main repo's data.
    for _ in 0..3 {
        p.pop();
    }
    let d = p.join("data");
    if d.join("s2enl").exists() {
        return d;
    }
    PathBuf::from("/Users/nk2/Desktop/mcsm/data")
}

pub fn enl(scene: &str) -> Option<Vec<u8>> {
    std::fs::read(data_dir().join("s2enl").join(format!("{scene}.enl"))).ok()
}

pub fn oracle(run: &str, file: &str) -> Option<Vec<u8>> {
    std::fs::read(data_dir().join("evidence/s2h2/oracle").join(run).join(file)).ok()
}

/// Minecraft2.exe: $MCSM_S2_EXE or <repo>/s2/Minecraft2.exe.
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
