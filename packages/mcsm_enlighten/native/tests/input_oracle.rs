//! The input stage: the oracle's lights, visibility, materials and bounce of
//! frame N−1 → our incident and input lighting buffers vs the oracle's
//! (adv_rivalTown; run A as loaded, B the sun's Enlighten Intensity 1 → 0.5,
//! C a Moveable point light added, D a Moveable spot light added).
use mcsm_enlighten::enl::EnlightenData;
use mcsm_enlighten::input::{
    direct_input_lighting, falloff_table, input_lighting, Light, LitLight, Materials,
};
use mcsm_enlighten::testdata::{enl, oracle};

fn floats(b: &[u8]) -> Vec<[f32; 4]> {
    b.chunks_exact(16)
        .map(|c| {
            std::array::from_fn(|i| f32::from_le_bytes(c[4 * i..4 * i + 4].try_into().unwrap()))
        })
        .collect()
}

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
    let Some(f) = enl("adv_rivalTown") else {
        return;
    };
    let Some(_) = oracle("C", "light_f2_0_0.bin") else {
        return;
    };
    let e = EnlightenData::parse(&f).unwrap();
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
        for (k, s) in e.systems.iter().enumerate() {
            let mut lights = Vec::new();
            let mut vis = Vec::new();
            for l in 0.. {
                let Some(b) = oracle(run, &format!("light_f{fr}_{k}_{l}.bin")) else {
                    break;
                };
                // the light's falloff table as dumped (0x60-byte dumps), else
                // the default exponent 2
                let fall = oracle(run, &format!("fall_f{fr}_{k}_{l}.bin")).map(|t| {
                    let t: [f32; 16] = std::array::from_fn(|i| {
                        f32::from_le_bytes(t[4 * i..4 * i + 4].try_into().unwrap())
                    });
                    let ours = falloff_table(2.0);
                    for i in 0..16 {
                        assert!(
                            (t[i] - ours[i]).abs() <= 1e-6,
                            "falloff entry {i}: exe {} ours {}",
                            t[i],
                            ours[i]
                        );
                    }
                    t
                });
                lights.push(
                    Light::from_sdk(&b, Some(fall.unwrap_or(falloff_table(2.0))))
                        .expect("light type"),
                );
                vis.push(oracle(run, &format!("vis_f{fr}_{k}_{l}.bin")));
            }
            let lit: Vec<LitLight> = lights
                .iter()
                .zip(&vis)
                .map(|(l, v)| LitLight {
                    light: l,
                    vis: v.as_deref(),
                })
                .collect();
            let c = s.iw.clusters();
            let mut inc = vec![[0f32; 4]; c];
            direct_input_lighting(&s.iw, &lit, &mut inc);
            let want_inc = floats(&oracle(run, &format!("inc_f{fr}_{k}.bin")).unwrap()[0x20..]);
            let (di, mi) = rgb_diff(&inc, &want_inc);
            let alb = oracle(run, &format!("alb_f{fr}_{k}.bin")).unwrap();
            let emi = oracle(run, &format!("emi_f{fr}_{k}.bin")).unwrap();
            // the bounce buffer is only complete if that frame's solve job
            // (which updates it last) had finished at the dump
            let prev_out = oracle(run, &format!("out_f{}_{k}.bin", fr - 1)).unwrap();
            if prev_out[prev_out.len() / 2..].iter().all(|&b| b == 0) {
                println!("{run} f{fr} sys{k}: frame {} job unfinished at its dump, input lighting skipped", fr - 1);
                continue;
            }
            let bounce = floats(&oracle(run, &format!("bb_f{}_{k}.bin", fr - 1)).unwrap()[0x20..]);
            let mut ilb =
                floats(&oracle(run, &format!("ilb_f{}_{k}.bin", fr - 1)).unwrap()[0x20..]);
            input_lighting(
                &s.iw,
                &inc,
                &Materials {
                    albedo: &alb[0x20..],
                    emissive: &emi[0x20..],
                },
                &bounce,
                0.9,
                &mut ilb,
            );
            let want = floats(&oracle(run, &format!("ilb_f{fr}_{k}.bin")).unwrap()[0x20..]);
            let (dl, ml) = rgb_diff(&ilb, &want);
            let mut d3 = 0f32;
            for (x, y) in ilb.iter().zip(&want) {
                d3 = d3.max((x[3] - y[3]).abs());
            }
            println!("{run} f{fr} sys{k} ({} lights): incident max |d| {di:e} of {mi}; input lighting max |d| {dl:e} of {ml}, lane 3 {d3:e}", lights.len());
            // The exe divides each cluster's sum by its point group count
            // with a bare 12-bit reciprocal estimate; we divide exactly: up to
            // ~3.7e-4 relative.
            assert!(di <= 4e-4 * mi.max(1.0) && dl <= 4e-4 * ml.max(1.0));
        }
    }
}
