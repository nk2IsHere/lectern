//! The probe solve against Minecraft2.exe's own SolveEntireProbeSetTask run
//! in the emulator on random input lighting (research `probe_vectors.py`,
//! vectors in `$MCSM_DATA/evidence/s2h4/probevec/<scene>/`), scenes from
//! the extracted `.enl` files: bit-equal, the threaded solve included.
use mcsm_enlighten::enl::EnlightenData;
use mcsm_enlighten::probes::{probe_input_list, solve_probes, solve_probes_in, ProbeScratch};
use mcsm_enlighten::testdata::{data_dir, enl, ilb_from_dump, slice};

#[test]
fn probes_match_the_exe_code() {
    let root = data_dir().join("evidence/s2h4/probevec");
    let Ok(rd) = std::fs::read_dir(&root) else {
        return;
    };
    let pool = rayon::ThreadPoolBuilder::new()
        .num_threads(2)
        .build()
        .unwrap();
    for e in rd.flatten() {
        let scene = e.file_name().to_string_lossy().into_owned();
        // The SH basis comes with any slice's Enlighten folder.
        let (Some(bytes), Some(sl)) = (enl(&scene), slice("adv_caveWonders")) else {
            continue;
        };
        let data = EnlightenData::parse(&bytes).unwrap();
        let ilbs: Vec<_> = (0..data.systems.len())
            .map(|k| {
                ilb_from_dump(&std::fs::read(e.path().join(format!("emu_ilb_{k}.bin"))).unwrap())
            })
            .collect();
        let refs: Vec<_> = ilbs.iter().collect();
        for (i, p) in data.probes.iter().enumerate() {
            let want: Vec<u32> = std::fs::read(e.path().join(format!("emu_probe_{i}.bin")))
                .unwrap()
                .chunks_exact(4)
                .map(|c| u32::from_le_bytes(c.try_into().unwrap()))
                .collect();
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
            let bits: Vec<u32> = out.iter().map(|x| x.to_bits()).collect();
            assert!(bits == want, "{scene} probe set {i}");
            assert!(out == par, "{scene} probe set {i} threaded");
            eprintln!(
                "{scene} probe set {i}: {} probes bit-equal",
                want.len() / 12
            );
        }
    }
}
