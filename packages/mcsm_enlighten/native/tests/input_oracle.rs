//! The input stage at the fixture's picked clusters
//! (test/fixtures/enlighten_oracle.json): the oracle's lights, visibility,
//! materials and bounce of frame N−1 → our incident and input lighting vs
//! the oracle's (adv_rivalTown; run A as loaded, B the sun's Enlighten
//! Intensity 1 → 0.5, C a Moveable point light added, D a Moveable spot
//! light added). A cluster's values depend on that cluster's inputs alone,
//! so the clusters not picked stay zero.
use mcsm_enlighten::input::{
    direct_input_lighting, falloff_table, input_lighting, Light, LitLight, Materials,
};
use mcsm_enlighten::testdata::slice;
mod common;

/// (max abs difference of RGB, the largest RGB value)
fn rgb_diff(a: &[[f32; 4]], b: &[[f32; 4]]) -> (f32, f32) {
    let mut d = 0f32;
    let mut m = 0f32;
    for (x, y) in a.iter().zip(b) {
        for i in 0..3 {
            d = d.max((x[i] - y[i]).abs());
            m = m.max(y[i].abs());
        }
    }
    (d, m)
}

#[test]
fn rivaltown_input_lighting_matches_oracle() {
    let Some(sl) = slice("adv_rivalTown") else {
        eprintln!("skipped: no game folder with adv_rivalTown's Enlighten data");
        return;
    };
    let oracle = common::oracle();
    let mut checked = 0;
    for (run, fr) in [
        ("A", 2),
        ("B", 2),
        ("B", 3),
        ("B", 4),
        ("B", 6),
        ("B", 7),
        ("B", 8),
        ("C", 2),
        ("D", 2),
    ] {
        let now = &oracle.frames[&format!("{run}/{fr}")];
        let prev = &oracle.frames[&format!("{run}/{}", fr - 1)];
        for (k, s) in sl.data.systems.iter().enumerate() {
            let c = s.iw.clusters();
            let picked = &oracle.clusters[k];
            let mut lights = Vec::new();
            let mut vis = Vec::new();
            for (b, fall, v) in &now.lights[k] {
                // The light's falloff table as dumped, else the default
                // exponent 2.
                if let Some(t) = fall {
                    let ours = falloff_table(2.0);
                    for i in 0..16 {
                        assert!(
                            (t[i] - ours[i]).abs() <= 1e-6,
                            "falloff entry {i}: exe {} ours {}",
                            t[i],
                            ours[i]
                        );
                    }
                }
                lights.push(
                    Light::from_sdk(b, Some(fall.unwrap_or(falloff_table(2.0))))
                        .expect("light type"),
                );
                vis.push(v.as_ref().map(|v| {
                    let mut full = vec![0u8; c];
                    for (&i, &x) in picked.iter().zip(v) {
                        full[i] = x;
                    }
                    full
                }));
            }
            let lit: Vec<LitLight> = lights
                .iter()
                .zip(&vis)
                .map(|(l, v)| LitLight {
                    light: l,
                    vis: v.as_deref(),
                })
                .collect();
            let mut inc = vec![[0f32; 4]; c];
            direct_input_lighting(&s.iw, &lit, &mut inc);
            let want = &now.clusters[k];
            let ours_inc: Vec<[f32; 4]> = picked.iter().map(|&i| inc[i]).collect();
            let want_inc: Vec<[f32; 4]> = want.iter().map(|w| w.inc).collect();
            let (di, mi) = rgb_diff(&ours_inc, &want_inc);
            // The bounce buffer is only complete if that frame's solve job
            // (which updates it last) had finished at the dump.
            if !prev.finished[k] {
                println!(
                    "{run} f{fr} sys{k}: frame {} job unfinished at its dump, input lighting skipped",
                    fr - 1
                );
                continue;
            }
            let before = &prev.clusters[k];
            let (mut alb, mut emi) = (vec![0u8; 4 * c], vec![0u8; 8 * c]);
            let mut bounce = vec![[0f32; 4]; c];
            let mut ilb = vec![[0f32; 4]; oracle.ilb_entries[k]];
            for (j, &i) in picked.iter().enumerate() {
                alb[4 * i..4 * i + 4].copy_from_slice(&want[j].alb);
                emi[8 * i..8 * i + 8].copy_from_slice(&want[j].emi);
                bounce[i] = before[j].bb;
                ilb[i] = before[j].ilb;
            }
            input_lighting(
                &s.iw,
                &inc,
                &Materials {
                    albedo: &alb,
                    emissive: &emi,
                },
                &bounce,
                0.9,
                &mut ilb,
            );
            let ours_ilb: Vec<[f32; 4]> = picked.iter().map(|&i| ilb[i]).collect();
            let want_ilb: Vec<[f32; 4]> = want.iter().map(|w| w.ilb).collect();
            let (dl, ml) = rgb_diff(&ours_ilb, &want_ilb);
            println!("{run} f{fr} sys{k} ({} lights): incident max |d| {di:e} of {mi}; input lighting max |d| {dl:e} of {ml}", lights.len());
            // The exe divides each cluster's sum by its point group count
            // with a bare 12-bit reciprocal estimate; we divide exactly: up to
            // ~3.7e-4 relative.
            assert!(di <= 4e-4 * mi.max(1.0) && dl <= 4e-4 * ml.max(1.0));
            checked += 1;
        }
    }
    assert!(checked >= 20);
}
