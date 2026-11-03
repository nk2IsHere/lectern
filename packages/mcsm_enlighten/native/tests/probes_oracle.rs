//! The probe stage: the oracle's input lighting buffers of a frame → our L1
//! probe SH vs the probe set output the exe's job wrote that frame
//! (adv_caveWonders: P0 as loaded, P1 with every Moveable light's Enlighten
//! Intensity set to 1).
use mcsm_enlighten::enl::EnlightenData;
use mcsm_enlighten::exe_tables::ShTable;
use mcsm_enlighten::probes::{probe_input_list, solve_probes};
use mcsm_enlighten::testdata::{enl, exe, ilb_from_dump, oracle};

#[test]
fn cavewonders_probes_match_oracle() {
    let (Some(f), Some(x)) = (enl("adv_caveWonders"), exe()) else {
        return;
    };
    let Some(_) = oracle("P0", "prb_f1_0.bin") else {
        return;
    };
    let e = EnlightenData::parse(&f).unwrap();
    let sh = ShTable::from_exe(&x).unwrap();
    for (run, fr) in [("P0", 1), ("P0", 2), ("P1", 1), ("P1", 2), ("P1", 3)] {
        let Some(want) = oracle(run, &format!("prb_f{fr}_0.bin")) else {
            continue;
        };
        let ilbs: Vec<_> = (0..e.systems.len())
            .map(|k| ilb_from_dump(&oracle(run, &format!("ilb_f{fr}_{k}.bin")).unwrap()))
            .collect();
        let refs: Vec<_> = ilbs.iter().collect();
        let p = &e.probes[0];
        let mut out = vec![0f32; 12 * p.core.probes_output()];
        solve_probes(&p.core, &probe_input_list(&p.core, &refs), &sh, &mut out);
        let want: Vec<f32> = want
            .chunks_exact(4)
            .map(|c| f32::from_le_bytes(c.try_into().unwrap()))
            .collect();
        let (mut eq, mut md, mut mv) = (0, 0f32, 0f32);
        for (a, b) in out.iter().zip(&want) {
            if a.to_bits() == b.to_bits() {
                eq += 1;
            }
            md = md.max((a - b).abs());
            mv = mv.max(b.abs());
        }
        println!(
            "{run} f{fr}: {eq}/{} floats bit-equal, max |d| {md:e} of {mv}",
            want.len()
        );
        assert!(md <= 1e-5 * mv.max(1e-3));
    }
}
