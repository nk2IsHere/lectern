//! Paths of the local data the tests and tools use (never in git): the game
//! folder's overlays holding Enlighten scenes and, for the check that a
//! slice solves as its `.enl` file does, the extracted `.enl` files. Tests
//! skip when they are absent.
use crate::slice::{scene_dir, SliceScene};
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

/// The slice directories searched for a scene's Enlighten data:
/// $MCSM_ENL_SLICES (slice directories, ':'-separated, or directories of
/// slices), else the game folder's overlays.
fn slice_roots() -> Vec<PathBuf> {
    match std::env::var("MCSM_ENL_SLICES") {
        Ok(v) if !v.is_empty() => v.split(':').map(PathBuf::from).collect(),
        _ => vec![data_dir().join("converted/game")],
    }
}

/// `<slice>/enlighten/<scene>` of the first slice holding the scene.
pub fn scene_path(scene: &str) -> Option<PathBuf> {
    for root in slice_roots() {
        let direct = scene_dir(&root, scene);
        if direct.join("manifest.json").is_file() {
            return Some(direct);
        }
        let Ok(rd) = std::fs::read_dir(&root) else {
            continue;
        };
        let mut slices: Vec<PathBuf> = rd.flatten().map(|e| e.path()).collect();
        slices.sort();
        for s in slices {
            let d = scene_dir(&s, scene);
            if d.join("manifest.json").is_file() {
                return Some(d);
            }
        }
    }
    None
}

/// A scene's Enlighten data from a slice.
pub fn slice(scene: &str) -> Option<SliceScene> {
    SliceScene::load(&scene_path(scene)?).ok()
}

/// An extracted `.enl` file (`$MCSM_DATA/s2enl/<scene>.enl`).
pub fn enl(scene: &str) -> Option<Vec<u8>> {
    std::fs::read(data_dir().join("s2enl").join(format!("{scene}.enl"))).ok()
}

/// A file of an oracle run's dumps for the examples, from the folder that
/// `evidence_zip.py extract` makes of `$MCSM_DATA/evidence/s2h2/oracle.zip`.
/// The tests read their fixtures.
pub fn oracle(run: &str, file: &str) -> Option<Vec<u8>> {
    std::fs::read(data_dir().join("evidence/s2h2/oracle").join(run).join(file)).ok()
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
