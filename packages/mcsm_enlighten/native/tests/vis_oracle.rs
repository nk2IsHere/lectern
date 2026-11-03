//! Directional visibility from GEVS vs the bytes the oracle hands the input
//! job for the Rival Town sun (runs A, B, D: the same sun direction; and
//! every frame's direction as dumped).
use mcsm_enlighten::enl::{f32_at, EnlightenData};
use mcsm_enlighten::testdata::{enl, oracle};
use mcsm_enlighten::vis::{directional_visibility, VisCache};

#[test]
fn rivaltown_sun_visibility_matches_oracle() {
    let Some(f) = enl("adv_rivalTown") else {
        return;
    };
    let Some(_) = oracle("A", "vis_f1_0_0.bin") else {
        return;
    };
    let e = EnlightenData::parse(&f).unwrap();
    for (run, fr, l) in [("A", 1, 0), ("A", 2, 0), ("B", 4, 0), ("D", 1, 1)] {
        for (k, s) in e.systems.iter().enumerate() {
            let light = oracle(run, &format!("light_f{fr}_{k}_{l}.bin")).unwrap();
            let want = oracle(run, &format!("vis_f{fr}_{k}_{l}.bin")).unwrap();
            let d = [
                f32_at(&light, 0x10),
                f32_at(&light, 0x14),
                f32_at(&light, 0x18),
            ];
            let c = s.iw.clusters();
            let mut out = vec![0u8; c];
            directional_visibility(&s.vis, c, d, &mut VisCache::default(), &mut out);
            let diff = out.iter().zip(&want[..c]).filter(|(a, b)| a != b).count();
            let maxd = out
                .iter()
                .zip(&want[..c])
                .map(|(a, b)| a.abs_diff(*b))
                .max()
                .unwrap();
            println!("{run} f{fr} sys{k}: {diff}/{c} cluster bytes differ (max {maxd})");
            assert!(maxd <= 2);
        }
    }
}
