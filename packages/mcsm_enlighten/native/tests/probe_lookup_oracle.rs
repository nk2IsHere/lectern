//! Probe-lit meshes' probe lookups against the S2 oracle: for each mesh the
//! oracle's draws logged in Cave Wonders (test/fixtures/
//! probe_lookups_cavewonders.txt), the sample point fed to the walk from the
//! mesh's previous tetrahedron (none at its first draw) gives the exe's
//! tetrahedron, weights and corners bit for bit.
use mcsm_enlighten::probe_mesh::ProbeLookup;
use mcsm_enlighten::slice::SliceScene;
use mcsm_enlighten::testdata::scene_path;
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
    let Some(dir) = scene_path("adv_caveWonders") else {
        eprintln!("skipped: no game folder with adv_caveWonders's Enlighten data");
        return;
    };
    let log = std::fs::read_to_string(
        std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("../test/fixtures/probe_lookups_cavewonders.txt"),
    )
    .unwrap();
    let sl = SliceScene::load(&dir).unwrap();
    let mesh = sl.probe_mesh.expect("probe mesh");
    let mut state: HashMap<String, ProbeLookup> = HashMap::new();
    let mut n = 0;
    for line in log.lines() {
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
    assert_eq!(n, 40);
    eprintln!("adv_caveWonders: {n} lookups equal");
}
