//! T2 solve stage: the oracle's input lighting buffers of frame N → our
//! RGBM output vs the oracle's output texture of frame N (adv_rivalTown).
use mcsm_enlighten::enl::EnlightenData;
use mcsm_enlighten::solve::{input_list, solve, DirTable, Scratch, SolveParams};
use mcsm_enlighten::testdata::{enl, exe, ilb_from_dump, oracle};

pub fn compare(ours: &[u8], exe: &[u8]) -> (usize, u8, usize) {
    let mut diff = 0;
    let mut maxd = 0u8;
    let mut over2 = 0;
    for (a, b) in ours.iter().zip(exe) {
        let d = a.abs_diff(*b);
        if d > 0 {
            diff += 1;
        }
        if d > 2 {
            over2 += 1;
        }
        maxd = maxd.max(d);
    }
    (diff, maxd, over2)
}

#[test]
fn rivaltown_solve_matches_oracle() {
    let (Some(f), Some(x)) = (enl("adv_rivalTown"), exe()) else { return };
    let Some(_) = oracle("A", "ilb_f1_0.bin") else { return };
    let e = EnlightenData::parse(&f).unwrap();
    let dirs = DirTable::from_exe(&x).unwrap();
    for run_frame in [("A", 1), ("A", 2), ("B", 1), ("B", 2), ("B", 3), ("B", 5), ("B", 8), ("C", 1), ("C", 2)] {
        let (run, fr) = run_frame;
        let ilbs: Vec<_> = (0..3).map(|k| ilb_from_dump(&oracle(run, &format!("ilb_f{fr}_{k}.bin")).unwrap())).collect();
        let refs: Vec<_> = ilbs.iter().collect();
        for (k, s) in e.systems.iter().enumerate() {
            let w = s.core.width() as usize;
            let h = s.core.height() as usize;
            let mut irr = vec![0u8; w * h * 4];
            let mut dir = vec![0u8; w * h * 4];
            let list = input_list(&s.core, &refs);
            solve(&s.core, &list, &dirs, SolveParams::default(), &mut Scratch::default(), &mut irr, &mut dir, w).unwrap();
            let want = oracle(run, &format!("out_f{fr}_{k}.bin")).unwrap();
            // The dump is taken at the next frame's update; the biggest
            // system's job can still be running then (its directional slice,
            // written last, is still the job's clear): no reference.
            if want[w * h * 4..].iter().all(|&b| b == 0) && dir.iter().any(|&b| b != 0) {
                println!("{run} f{fr} sys{k}: oracle job unfinished at dump time, skipped");
                continue;
            }
            let (d0, m0, o0) = compare(&irr, &want[..w * h * 4]);
            let (d1, m1, o1) = compare(&dir, &want[w * h * 4..]);
            println!("{run} f{fr} sys{k} {w}x{h}: irradiance {d0} bytes differ (max {m0}, >2: {o0}); directional {d1} (max {m1}, >2: {o1})");
            // within tolerance: a few 8-bit levels, a tiny share of bytes
            assert!(m0 <= 3 && m1 <= 3, "{run} f{fr} sys{k}: max difference {m0}/{m1}");
            assert!(d0 + d1 <= w * h / 100, "{run} f{fr} sys{k}: {d0}+{d1} bytes differ");
        }
    }
}
