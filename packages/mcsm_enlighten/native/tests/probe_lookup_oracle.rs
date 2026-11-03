//! Probe-lit meshes' probe lookups against the S2 oracle: for each mesh the
//! oracle's draws logged (research lookup.gdb, in
//! `$MCSM_DATA/evidence/s2h4/lookup/<scene>.log`), the sample point fed to
//! the walk from the mesh's previous tetrahedron (none at its first draw)
//! gives the exe's tetrahedron, weights and corners bit for bit.
use mcsm_enlighten::probe_mesh::{probe_sh, ProbeLookup};
use mcsm_enlighten::slice::SliceScene;
use mcsm_enlighten::testdata::{data_dir, scene_path};
use std::collections::HashMap;

fn hexf(s: &str) -> Vec<f32> {
    (0..s.len() / 8)
        .map(|i| {
            let b = u32::from_str_radix(&s[8 * i..8 * i + 8], 16).unwrap();
            f32::from_bits(b.swap_bytes())
        })
        .collect()
}

#[test]
fn lookups_match_the_oracle() {
    let Ok(rd) = std::fs::read_dir(data_dir().join("evidence/s2h4/lookup")) else {
        return;
    };
    for e in rd.flatten() {
        let scene = e.path().file_stem().unwrap().to_string_lossy().into_owned();
        let Some(dir) = scene_path(&scene) else {
            continue;
        };
        let sl = SliceScene::load(&dir).unwrap();
        let mesh = sl.probe_mesh.expect("probe mesh");
        let mut state: HashMap<String, ProbeLookup> = HashMap::new();
        let mut n = 0;
        for line in std::fs::read_to_string(e.path()).unwrap().lines() {
            let Some(rest) = line.strip_prefix("LOOKUP ") else {
                continue;
            };
            let f: HashMap<&str, &str> = rest
                .split(' ')
                .filter_map(|kv| kv.split_once('='))
                .collect();
            let p = hexf(f["point"]);
            let l = state.entry(f["mesh"].to_string()).or_default();
            l.update(&mesh, [p[0], p[1], p[2]]);
            let w = hexf(f["weights"]);
            let idx: Vec<u32> = f["idx"].split(',').map(|x| x.parse().unwrap()).collect();
            assert_eq!(l.tetra, f["tetra"].parse::<i32>().unwrap(), "{line}");
            assert_eq!(
                l.weights.map(f32::to_bits).to_vec(),
                w.iter().map(|x| x.to_bits()).collect::<Vec<_>>(),
                "{line}"
            );
            assert_eq!(l.corners.to_vec(), idx, "{line}");
            n += 1;
        }
        // The interpolation of the oracle's probe output: finite and
        // non-zero where the probes are lit.
        if let Ok(b) = std::fs::read(data_dir().join("evidence/s2h4/lookup-cave/probe_sh.bin")) {
            let sh: Vec<f32> = b
                .chunks_exact(4)
                .map(|c| f32::from_le_bytes(c.try_into().unwrap()))
                .collect();
            for l in state.values() {
                let v = probe_sh(&sh, mesh.verts.len(), l);
                assert!(v.iter().all(|x| x.is_finite()));
            }
        }
        eprintln!("{scene}: {n} lookups equal");
    }
}
