//! Every scene's whole chain against Minecraft2.exe's own code over a light
//! change (research `sweep_vectors.py`: a point light at system 0's centre
//! for three frames, then halved for two), from the scene's slice in the
//! game folder with the materials RenderEnlightenSystem builds: every
//! frame's irradiance within one RGBM step and its directional slice within
//! one level at the texels test/fixtures/enlighten_emu.json keeps.
use mcsm_enlighten::input::{falloff_table, Light, LitLight, Materials};
use mcsm_enlighten::materials::DynamicMaterials;
use mcsm_enlighten::scene::{Scene, SystemFrame};
use mcsm_enlighten::testdata::slice;
mod common;

#[test]
fn every_scene_follows_the_exe_over_a_light_change() {
    let fixture = common::fixture("enlighten_emu.json");
    let mut scenes = 0;
    for (scene, want) in fixture["sweep"].as_object().unwrap() {
        let Some(sl) = slice(scene) else {
            eprintln!("{scene}: no game folder with its Enlighten data, skipped");
            continue;
        };
        let v: Vec<f32> = want["light"]
            .as_array()
            .unwrap()
            .iter()
            .map(|x| x.as_f64().unwrap() as f32)
            .collect();
        let texels: Vec<Vec<usize>> = want["texels"]
            .as_array()
            .unwrap()
            .iter()
            .map(|t| {
                t.as_array()
                    .unwrap()
                    .iter()
                    .map(|x| x.as_u64().unwrap() as usize)
                    .collect()
            })
            .collect();
        let mut sc = Scene::with_threads(sl.data, sl.dirs, 2);
        let mats: Vec<DynamicMaterials> = sc
            .data
            .systems
            .iter()
            .map(|s| DynamicMaterials::new(&s.cawm))
            .collect();
        let mut worst_all = (0f32, 0u8);
        for (k, scale) in [1f32, 1.0, 1.0, 0.5, 0.5].into_iter().enumerate() {
            let light = Light::Point {
                pos: [v[0], v[1], v[2]],
                colour: [2.0 * scale, 1.5 * scale, 1.0 * scale, 1.0],
                r0: 0.0,
                radius: v[3],
                falloff: falloff_table(2.0),
            };
            let frames: Vec<SystemFrame> = mats
                .iter()
                .map(|m| SystemFrame {
                    lights: vec![LitLight {
                        light: &light,
                        vis: None,
                    }],
                    materials: Materials {
                        albedo: &m.albedo,
                        emissive: &m.emissive,
                    },
                })
                .collect();
            sc.frame(&frames);
            for (i, t) in texels.iter().enumerate() {
                let w = common::base64(want["frames"][k][i].as_str().unwrap());
                let ours = sc.state[i].output();
                let half = ours.len() / 2;
                let (mut irr_o, mut irr_w, mut dm) = (Vec::new(), Vec::new(), 0u8);
                for (j, &p) in t.iter().enumerate() {
                    irr_o.extend_from_slice(&ours[4 * p..4 * p + 4]);
                    irr_w.extend_from_slice(&w[8 * j..8 * j + 4]);
                    for c in 0..4 {
                        dm = dm.max(ours[half + 4 * p + c].abs_diff(w[8 * j + 4 + c]));
                    }
                }
                let (bad, worst) = common::rgbm_compare(&irr_o, &irr_w, 1.0);
                worst_all = (worst_all.0.max(worst), worst_all.1.max(dm));
                assert!(
                    bad == 0 && dm <= 1,
                    "{scene} frame {k} system {i}: {bad} texels over 1 step (worst {worst}), directional {dm}"
                );
            }
        }
        eprintln!(
            "{scene}: worst {:.2} RGBM steps, directional {}",
            worst_all.0, worst_all.1
        );
        scenes += 1;
    }
    eprintln!("{scenes} scenes");
}
