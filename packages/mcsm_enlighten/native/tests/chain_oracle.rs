//! The whole chain: from the steady state of run A, our own input lighting →
//! solve → bounce over run B's nine frames after the sun's Enlighten
//! Intensity went 1 → 0.5 (the oracle's lights, visibility and materials
//! fed in), compared with the oracle's output textures frame by frame: the
//! bounce converges over ~5 frames in both.
use mcsm_enlighten::enl::EnlightenData;
use mcsm_enlighten::exe_tables::DirTable;
use mcsm_enlighten::input::{falloff_table, Light, LitLight, Materials};
use mcsm_enlighten::scene::{Scene, SystemFrame};
use mcsm_enlighten::testdata::{enl, exe, oracle};
use mcsm_enlighten::vis::{directional_visibility, VisCache};
mod common;

fn floats(b: &[u8]) -> Vec<[f32; 4]> {
    b.chunks_exact(16)
        .map(|c| {
            std::array::from_fn(|i| f32::from_le_bytes(c[4 * i..4 * i + 4].try_into().unwrap()))
        })
        .collect()
}

/// RGBM ×8 decode of slice 0.
fn decode(b: &[u8]) -> Vec<[f32; 3]> {
    b.chunks_exact(4)
        .map(|p| {
            let m = p[3] as f32 / 255.0 * 8.0;
            [
                p[0] as f32 / 255.0 * m,
                p[1] as f32 / 255.0 * m,
                p[2] as f32 / 255.0 * m,
            ]
        })
        .collect()
}

fn chain(own_visibility: bool) {
    let (Some(f), Some(x)) = (enl("adv_rivalTown"), exe()) else {
        return;
    };
    let Some(_) = oracle("B", "light_f8_0_0.bin") else {
        return;
    };
    let mut sc = Scene::new(
        EnlightenData::parse(&f).unwrap(),
        DirTable::from_exe(&x).unwrap(),
    );
    for k in 0..3 {
        sc.state[k].bounce = floats(&oracle("A", &format!("bb_f2_{k}.bin")).unwrap()[0x20..]);
        sc.ilbs[k].entries = floats(&oracle("A", &format!("ilb_f2_{k}.bin")).unwrap()[0x20..]);
    }
    for fr in 1..=8 {
        let mut lights = Vec::new();
        let mut vis = Vec::new();
        let mut mats = Vec::new();
        for k in 0..3 {
            let mut l = Vec::new();
            let mut v = Vec::new();
            for i in 0.. {
                let Some(b) = oracle("B", &format!("light_f{fr}_{k}_{i}.bin")) else {
                    break;
                };
                l.push(Light::from_sdk(&b, Some(falloff_table(2.0))).unwrap());
                let dumped = oracle("B", &format!("vis_f{fr}_{k}_{i}.bin"));
                v.push(match (own_visibility, &dumped, l.last().unwrap()) {
                    (true, Some(_), Light::Directional { dir, .. }) => {
                        let s = &sc.data.systems[k];
                        let mut out = vec![0u8; s.iw.clusters()];
                        directional_visibility(
                            &s.vis,
                            s.iw.clusters(),
                            *dir,
                            &mut VisCache::default(),
                            &mut out,
                        );
                        Some(out)
                    }
                    _ => dumped,
                });
            }
            lights.push(l);
            vis.push(v);
            mats.push((
                oracle("B", &format!("alb_f{fr}_{k}.bin")).unwrap(),
                oracle("B", &format!("emi_f{fr}_{k}.bin")).unwrap(),
            ));
        }
        let frames: Vec<SystemFrame> = (0..3)
            .map(|k| SystemFrame {
                lights: lights[k]
                    .iter()
                    .zip(&vis[k])
                    .map(|(l, v)| LitLight {
                        light: l,
                        vis: v.as_deref(),
                    })
                    .collect(),
                materials: Materials {
                    albedo: &mats[k].0[0x20..],
                    emissive: &mats[k].1[0x20..],
                },
            })
            .collect();
        sc.frame(&frames);
        for k in 0..3 {
            let s = &sc.data.systems[k];
            let n = (s.core.width() * s.core.height()) as usize * 4;
            let want = oracle("B", &format!("out_f{fr}_{k}.bin")).unwrap();
            if want[n..].iter().all(|&b| b == 0) {
                println!("B f{fr} sys{k}: oracle job unfinished at dump time, skipped");
                continue;
            }
            let ours = &sc.state[k].output;
            let (bad, worst) = common::rgbm_compare(&ours[..n], &want[..n], 3.0);
            let (dd, dm) = common::byte_compare(&ours[n..], &want[n..]);
            let (da, wa) = (decode(&ours[..n]), decode(&want[..n]));
            let mean =
                |v: &[[f32; 3]]| v.iter().map(|p| p[0] + p[1] + p[2]).sum::<f32>() / v.len() as f32;
            if std::env::var("CHAIN_DUMP").is_ok() {
                std::fs::write(
                    format!(
                        "{}/chain_f{fr}_{k}.bin",
                        std::env::var("CHAIN_DUMP").unwrap()
                    ),
                    ours,
                )
                .unwrap();
            }
            println!(
                "B f{fr} sys{k}: irradiance worst {worst:.2} steps ({bad} texels over 3); directional {dd} bytes differ (max {dm}); mean irradiance ours {:.5} exe {:.5}",
                mean(&da),
                mean(&wa)
            );
            assert!(bad == 0 && dm <= 3, "B f{fr} sys{k}");
        }
    }
}

#[test]
fn rivaltown_convergence_matches_oracle() {
    chain(false);
}

/// The same with the sun's visibility computed from GEVS (only the lights'
/// structs and the materials come from the oracle).
#[test]
fn rivaltown_convergence_own_visibility() {
    chain(true);
}
