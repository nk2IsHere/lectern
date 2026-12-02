//! Directional visibility from GEVS vs the bytes the oracle hands the input
//! job for the Rival Town sun, at the fixture's picked clusters of every
//! dumped frame and system (test/fixtures/enlighten_oracle.json).
use mcsm_enlighten::enl::f32_at;
use mcsm_enlighten::testdata::slice;
use mcsm_enlighten::vis::{directional_visibility, VisCache};
mod common;

#[test]
fn rivaltown_sun_visibility_matches_oracle() {
    let Some(sl) = slice("adv_rivalTown") else {
        eprintln!("skipped: no game folder with adv_rivalTown's Enlighten data");
        return;
    };
    let oracle = common::oracle();
    let mut checked = 0;
    for (key, fr) in &oracle.frames {
        for (k, s) in sl.data.systems.iter().enumerate() {
            for (l, (light, _, vis)) in fr.lights[k].iter().enumerate() {
                let Some(want) = vis else { continue };
                let d = [
                    f32_at(light, 0x10),
                    f32_at(light, 0x14),
                    f32_at(light, 0x18),
                ];
                let c = s.iw.clusters();
                let mut out = vec![0u8; c];
                directional_visibility(&s.vis, c, d, &mut VisCache::default(), &mut out);
                let ours: Vec<u8> = oracle.clusters[k].iter().map(|&i| out[i]).collect();
                let maxd = ours
                    .iter()
                    .zip(want)
                    .map(|(a, b)| a.abs_diff(*b))
                    .max()
                    .unwrap();
                println!("{key} sys{k} light {l}: max difference {maxd}");
                assert!(maxd <= 2, "{key} sys{k} light {l}");
                checked += 1;
            }
        }
    }
    assert!(checked >= 12);
}
