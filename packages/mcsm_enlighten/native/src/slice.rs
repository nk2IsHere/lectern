//! A scene's Enlighten data as the slice carries it (formats/port/slice.md
//! "Enlighten"): `enlighten/<scene>/manifest.json` naming each system's four blobs and
//! each probe set's blob, as shipped, and the two direction bases the
//! slicer copied from the exe (`enlighten/basis_*.bin`). The objects are
//! built from the blobs exactly as from the `.enl` file, so a slice loads
//! to the same bytes and the same outputs.
use crate::enl::{EnlError, EnlightenData, ProbeData, Result, SystemData};
use crate::exe_tables::{DirTable, ShTable};
use crate::probe_mesh::ProbeMesh;
use serde_json::Value;
use std::path::{Path, PathBuf};

/// A scene's data and the bases its solvers read.
pub struct SliceScene {
    pub data: EnlightenData,
    pub dirs: DirTable,
    pub sh: ShTable,
    /// The scene's LightProbeData tetrahedral mesh, when it has one.
    pub probe_mesh: Option<ProbeMesh>,
}

fn err(m: impl Into<String>) -> EnlError {
    EnlError(m.into())
}

fn hex64(v: &Value, what: &str) -> Result<u64> {
    v.as_str()
        .and_then(|s| u64::from_str_radix(s, 16).ok())
        .ok_or_else(|| err(format!("manifest: {what}")))
}

fn read(dir: &Path, rel: &Value, what: &str) -> Result<Vec<u8>> {
    let rel = rel
        .as_str()
        .ok_or_else(|| err(format!("manifest: {what}")))?;
    std::fs::read(dir.join(rel)).map_err(|e| err(format!("{rel}: {e}")))
}

/// The scene directory `<slice>/enlighten/<scene stem>`.
pub fn scene_dir(slice: &Path, scene: &str) -> PathBuf {
    let stem = scene.strip_suffix(".scene").unwrap_or(scene);
    slice.join("enlighten").join(stem)
}

impl SliceScene {
    /// Loads `dir` (a scene's Enlighten directory in a slice).
    pub fn load(dir: &Path) -> Result<SliceScene> {
        let text = std::fs::read_to_string(dir.join("manifest.json"))
            .map_err(|e| err(format!("manifest.json: {e}")))?;
        let m: Value = serde_json::from_str(&text).map_err(|e| err(e.to_string()))?;
        let sig = &m["signature"];
        let signature = (
            hex64(&sig["signature"], "signature")?,
            sig["magic"].as_u64().unwrap_or(0) as u32,
            sig["version"].as_u64().unwrap_or(0) as u32,
        );
        let mut systems = Vec::new();
        for (i, s) in m["systems"].as_array().into_iter().flatten().enumerate() {
            let f = &s["files"];
            let blobs = [
                read(dir, &f["core"], "core")?,
                read(dir, &f["iw"], "iw")?,
                read(dir, &f["caw"], "caw")?,
                read(dir, &f["vis"], "vis")?,
            ];
            systems.push(SystemData::from_blobs(
                i,
                hex64(&s["name"], "system name")?,
                hex64(&s["envTileName"], "system env tile")?,
                [&blobs[0], &blobs[1], &blobs[2], &blobs[3]],
            )?);
        }
        let mut probes = Vec::new();
        for p in m["probeSets"].as_array().into_iter().flatten() {
            let b = read(dir, &p["file"], "probe file")?;
            probes.push(ProbeData::from_blob(
                hex64(&p["envTileName"], "probe env tile")?,
                &b,
            )?);
        }
        let basis = &m["basis"];
        let dirs = DirTable::from_bytes(&read(dir, &basis["solve"], "solve basis")?)
            .ok_or_else(|| err("solve basis"))?;
        let sh = ShTable::from_bytes(&read(dir, &basis["probe"], "probe basis")?)
            .ok_or_else(|| err("probe basis"))?;
        let probe_mesh = match m["probeMesh"]["file"].as_str() {
            Some(f) => Some(
                ProbeMesh::from_bytes(&read(dir, &m["probeMesh"]["file"], "probe mesh")?)
                    .ok_or_else(|| err(format!("probe mesh {f}")))?,
            ),
            None => None,
        };
        Ok(SliceScene {
            probe_mesh,
            data: EnlightenData {
                signature,
                name: m["name"].as_str().unwrap_or_default().to_string(),
                classes: Vec::new(),
                systems,
                probes,
            },
            dirs,
            sh,
        })
    }
}
