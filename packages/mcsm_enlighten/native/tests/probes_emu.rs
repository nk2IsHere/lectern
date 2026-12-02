//! The probe solve against Minecraft2.exe's own SolveEntireProbeSetTask run
//! in the emulator on random input lighting (research `probe_vectors.py`):
//! test/fixtures/enlighten_emu.json holds the hash of each probe set's SH,
//! the input lighting comes from the same generator here and the scenes from
//! the game folder. Bit-equal, the threaded solve included.
use mcsm_enlighten::probes::{probe_input_list, solve_probes, solve_probes_in, ProbeScratch};
use mcsm_enlighten::solve::InputLighting;
use mcsm_enlighten::testdata::slice;
mod common;

#[test]
fn probes_match_the_exe_code() {
    let fixture = common::fixture("enlighten_emu.json");
    let pool = rayon::ThreadPoolBuilder::new()
        .num_threads(2)
        .build()
        .unwrap();
    let mut checked = 0;
    for (scene, sets) in fixture["probes"].as_object().unwrap() {
        let Some(sl) = slice(scene) else {
            eprintln!("{scene}: no game folder with its Enlighten data, skipped");
            continue;
        };
        // probe_vectors.py's draws: per system, each entry's four lanes.
        let mut rng = common::Rng(1);
        let ilbs: Vec<InputLighting> = sl
            .data
            .systems
            .iter()
            .map(|s| InputLighting {
                guid: s.iw.obj.guid(),
                entries: (0..s.iw.input_lighting_entries())
                    .map(|_| {
                        std::array::from_fn(|_| match rng.below(3) {
                            0 => 0.0,
                            1 => rng.unit() as f32,
                            _ => (rng.unit() * 8.0) as f32,
                        })
                    })
                    .collect(),
            })
            .collect();
        let refs: Vec<_> = ilbs.iter().collect();
        for (i, p) in sl.data.probes.iter().enumerate() {
            let want = &sets[i];
            let list = probe_input_list(&p.core, &refs);
            let mut out = vec![0f32; 12 * p.core.probes_output()];
            solve_probes(&p.core, &list, &sl.sh, &mut out);
            let mut par = vec![0f32; out.len()];
            pool.install(|| {
                solve_probes_in(
                    &p.core,
                    &list,
                    &sl.sh,
                    &mut ProbeScratch::default(),
                    &mut par,
                    true,
                )
            });
            let bytes: Vec<u8> = out.iter().flat_map(|x| x.to_le_bytes()).collect();
            assert_eq!(
                out.len() / 12,
                want["probes"].as_u64().unwrap() as usize,
                "{scene} probe set {i}"
            );
            assert_eq!(
                common::fnv1a64(&bytes),
                want["hash"].as_str().unwrap(),
                "{scene} probe set {i}"
            );
            assert!(out == par, "{scene} probe set {i} threaded");
            eprintln!("{scene} probe set {i}: {} probes bit-equal", out.len() / 12);
            checked += 1;
        }
    }
    eprintln!("{checked} probe sets");
}
