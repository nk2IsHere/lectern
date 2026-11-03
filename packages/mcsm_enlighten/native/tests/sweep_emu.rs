//! Every scene's whole chain against Minecraft2.exe's own code over a light
//! change (research `sweep_vectors.py`: a point light at system 0's centre
//! for three frames, then halved for two; vectors in
//! `$MCSM_DATA/evidence/s2h4/sweep/<scene>/`), from the scene's slice with
//! the materials RenderEnlightenSystem builds: every frame's irradiance
//! within one RGBM step and its directional slice within one level.
use mcsm_enlighten::input::{falloff_table, Light, LitLight, Materials};
use mcsm_enlighten::materials::DynamicMaterials;
use mcsm_enlighten::scene::{Scene, SystemFrame};
use mcsm_enlighten::testdata::{data_dir, slice};
mod common;

#[test]
fn every_scene_follows_the_exe_over_a_light_change() {
    let Ok(rd) = std::fs::read_dir(data_dir().join("evidence/s2h4/sweep")) else {
        return;
    };
    let mut dirs: Vec<_> = rd.flatten().map(|e| e.path()).collect();
    dirs.sort();
    let mut scenes = 0;
    for dir in dirs {
        let scene = dir.file_name().unwrap().to_string_lossy().into_owned();
        let Some(sl) = slice(&scene) else {
            eprintln!("{scene}: no slice, skipped");
            continue;
        };
        let Ok(l) = std::fs::read_to_string(dir.join("light.txt")) else {
            continue;
        };
        let v: Vec<f32> = l.split_whitespace().map(|x| x.parse().unwrap()).collect();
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
            for (i, s) in sc.data.systems.iter().enumerate() {
                let n = (s.core.width() * s.core.height()) as usize * 4;
                let want = std::fs::read(dir.join(format!("f{k}_sys{i}.bin"))).unwrap();
                let ours = sc.state[i].output();
                let (bad, worst) = common::rgbm_compare(&ours[..n], &want[..n], 1.0);
                let (_, dm) = common::byte_compare(&ours[n..], &want[n..]);
                worst_all = (worst_all.0.max(worst), worst_all.1.max(dm));
                assert!(bad == 0 && dm <= 1, "{scene} frame {k} system {i}: {bad} texels over 1 step (worst {worst}), directional {dm}");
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
