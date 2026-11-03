//! The sweep against the S2 oracle: per scene the research `sweep_oracle.sh`
//! dumps (`$MCSM_DATA/evidence/s2h4/sweep-oracle/<scene>/`, named as the
//! `state2.gdb` dumps) over the frames after a light change. From the state the
//! first dumped frame left (bounce, input lighting), our chain with the
//! exe's lights, falloff tables, visibility and materials of each later
//! frame gives that frame's output within one RGBM step (directional ±1),
//! and each probe set's SH within 1e-3 relative.
use mcsm_enlighten::input::{Light, LitLight, Materials};
use mcsm_enlighten::scene::{Scene, SystemFrame};
use mcsm_enlighten::testdata::{data_dir, slice};
mod common;

fn floats(b: &[u8]) -> Vec<[f32; 4]> {
    b.chunks_exact(16)
        .map(|c| {
            std::array::from_fn(|i| f32::from_le_bytes(c[4 * i..4 * i + 4].try_into().unwrap()))
        })
        .collect()
}

fn table(b: &[u8]) -> [f32; 16] {
    std::array::from_fn(|i| f32::from_le_bytes(b[4 * i..4 * i + 4].try_into().unwrap()))
}

#[test]
fn every_dumped_scene_follows_the_oracle() {
    let Ok(rd) = std::fs::read_dir(data_dir().join("evidence/s2h4/sweep-oracle")) else {
        return;
    };
    let mut dirs: Vec<_> = rd
        .flatten()
        .map(|e| e.path())
        .filter(|p| p.is_dir())
        .collect();
    dirs.sort();
    for dir in dirs {
        let scene = dir.file_name().unwrap().to_string_lossy().into_owned();
        let read = |f: String| std::fs::read(dir.join(f)).ok();
        let Some(sl) = slice(&scene) else { continue };
        let n = sl.data.systems.len();
        if read(format!("bb_f1_{}", n - 1) + ".bin").is_none() {
            eprintln!("{scene}: no dumps");
            continue;
        }
        let mut sc = Scene::with_threads(sl.data, sl.dirs, 2).with_probes(sl.sh);
        for k in 0..n {
            sc.state[k].bounce = floats(&read(format!("bb_f1_{k}.bin")).unwrap()[0x20..]);
            sc.ilbs[k].entries = floats(&read(format!("ilb_f1_{k}.bin")).unwrap()[0x20..]);
        }
        let (mut worst, mut dworst, mut lights_seen, mut frames) = (0f32, 0u8, 0, 0);
        for fr in 2.. {
            if read(format!("out_f{fr}_0.bin")).is_none() {
                break;
            }
            let mut lights = Vec::new();
            let mut vis = Vec::new();
            let mut mats = Vec::new();
            for k in 0..n {
                let (mut l, mut v) = (Vec::new(), Vec::new());
                for i in 0.. {
                    let Some(b) = read(format!("light_f{fr}_{k}_{i}.bin")) else {
                        break;
                    };
                    let fall = read(format!("fall_f{fr}_{k}_{i}.bin")).map(|t| table(&t));
                    l.push(Light::from_sdk(&b, fall).expect("light"));
                    v.push(read(format!("vis_f{fr}_{k}_{i}.bin")));
                }
                lights_seen = lights_seen.max(l.len());
                lights.push(l);
                vis.push(v);
                mats.push((
                    read(format!("alb_f{fr}_{k}.bin")).unwrap(),
                    read(format!("emi_f{fr}_{k}.bin")).unwrap(),
                ));
            }
            let fs: Vec<SystemFrame> = (0..n)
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
            sc.lights_unchanged = false;
            sc.frame(&fs);
            for k in 0..n {
                let s = &sc.data.systems[k];
                let px = (s.core.width() * s.core.height()) as usize * 4;
                let want = read(format!("out_f{fr}_{k}.bin")).unwrap();
                if want[px..].iter().all(|&b| b == 0) {
                    continue; // the dump caught the job still running
                }
                let ours = sc.state[k].output();
                let (bad, w) = common::rgbm_compare(&ours[..px], &want[..px], 1.0);
                let (_, dm) = common::byte_compare(&ours[px..], &want[px..]);
                worst = worst.max(w);
                dworst = dworst.max(dm);
                assert!(
                    bad == 0 && dm <= 1,
                    "{scene} f{fr} sys{k}: {bad} texels over 1 step (worst {w}), directional {dm}"
                );
            }
            for (i, out) in sc.probe_out.iter().enumerate() {
                let Some(b) = read(format!("prb_f{fr}_{i}.bin")) else {
                    continue;
                };
                let want: Vec<f32> = b
                    .chunks_exact(4)
                    .map(|c| f32::from_le_bytes(c.try_into().unwrap()))
                    .collect();
                let max = want.iter().fold(0f32, |m, x| m.max(x.abs())).max(1e-6);
                for (a, b) in out.iter().zip(&want) {
                    assert!(
                        (a - b).abs() <= 1e-3 * max,
                        "{scene} f{fr} probe set {i}: {a} vs {b}"
                    );
                }
            }
            frames += 1;
        }
        eprintln!("{scene}: {frames} frames, up to {lights_seen} lights, worst {worst:.2} RGBM steps, directional {dworst}");
    }
}
