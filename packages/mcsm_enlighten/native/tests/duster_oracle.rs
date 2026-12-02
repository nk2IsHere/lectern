//! The GPU duster pass against Minecraft2.exe (research `duster.sh`: a
//! RenderDoc capture of Cave Wonders with its shadowed point light
//! light_ENV_P_TunnelPoint05 fed to Enlighten; `rdc_duster.py` dumps each
//! system's dispatch, `duster_gpu` runs our program on those inputs; the
//! capture is the folder `$MCSM_DUSTER_CAPTURE`, and the test skips without
//! it): the pass's input points are the input workspace's points in its
//! order (point 4·group + lane), and the
//! visibility our program computes lights the systems as the exe's does: at
//! most 1% of texels over one RGBM step, none over 16, the directional slice
//! within one level.
use mcsm_enlighten::enl::{f32_at, u32_at};
use mcsm_enlighten::input::duster_points;
use mcsm_enlighten::runtime::{EnlLight, Frame};
use mcsm_enlighten::scene::Scene;
use mcsm_enlighten::testdata::slice;
mod common;

/// Frames run: the bounce settles over the first few.
const FRAMES: usize = 8;

fn cbuf(dir: &std::path::Path, eid: u32, i: usize) -> Vec<u8> {
    std::fs::read(dir.join(format!("d{eid}_cb{i}.bin"))).unwrap()
}

#[test]
fn our_duster_visibility_lights_the_systems_as_the_exes() {
    let Some(dir) = std::env::var_os("MCSM_DUSTER_CAPTURE").map(std::path::PathBuf::from) else {
        eprintln!("skipped: MCSM_DUSTER_CAPTURE gives no duster capture");
        return;
    };
    let (dump, gpu) = (dir.join("replay"), dir.join("gpu"));
    let Some(sl) = slice("adv_caveWonders") else {
        eprintln!("skipped: no game folder with adv_caveWonders's Enlighten data");
        return;
    };
    assert!(
        gpu.join("v863.bin").exists(),
        "no GPU run in {}",
        gpu.display()
    );
    let sc = Scene::with_threads(sl.data, sl.dirs, 2);
    let cb2 = cbuf(&dump, 863, 3);
    let light = EnlLight {
        kind: 1,
        pos_or_dir: [f32_at(&cb2, 16), f32_at(&cb2, 20), f32_at(&cb2, 24)],
        colour: [1.5, 1.2, 0.9, 1.0],
        radius: 1.0 / f32_at(&cb2, 33 * 16 + 12),
        falloff_exponent: 2.0,
        ..Default::default()
    };
    // Each dispatch's system, by its input point count.
    let mut pairs = Vec::new();
    for eid in [863u32, 866, 869] {
        let n = u32_at(&cbuf(&dump, eid, 1), 41 * 16) as usize;
        let i = sc
            .data
            .systems
            .iter()
            .position(|s| s.iw.points() == n)
            .unwrap();
        let iw = &sc.data.systems[i].iw;
        let pts = std::fs::read(dump.join(format!("d{eid}_ro1.bin"))).unwrap();
        // The pass's points against the workspace's, as the port hands
        // them to the renderer.
        let ours = duster_points(iw);
        let mut pos = 0usize;
        let mut nrm = 0f32;
        for p in 0..n {
            for a in 0..3 {
                pos +=
                    (ours[8 * p + a].to_bits() != f32_at(&pts, 32 * p + 4 * a).to_bits()) as usize;
                nrm = nrm.max((ours[8 * p + 4 + a] - f32_at(&pts, 32 * p + 16 + 4 * a)).abs());
            }
        }
        eprintln!("dispatch {eid}: {pos} position floats differ, normals within {nrm:e}");
        assert!(
            pos == 0 && nrm == 0.0,
            "dispatch {eid}: system {i}'s points"
        );
        pairs.push((eid, i));
    }
    let run = |src: Option<&std::path::Path>| {
        let sl = slice("adv_caveWonders").unwrap();
        let mut f = Frame::new(Scene::with_threads(sl.data, sl.dirs, 2));
        f.set_lights(&[light]);
        for &(eid, i) in &pairs {
            if let Some(src) = src {
                let file = if src == dump {
                    format!("d{eid}_rw0.bin")
                } else {
                    format!("v{eid}.bin")
                };
                assert!(f.set_dust(0, i, &std::fs::read(src.join(file)).unwrap()));
            }
        }
        for _ in 0..FRAMES {
            f.run();
        }
        f
    };
    let (exe, ours, open) = (run(Some(&dump)), run(Some(&gpu)), run(None));
    for &(eid, i) in &pairs {
        let s = &exe.scene.data.systems[i];
        let n = (s.core.width() * s.core.height()) as usize * 4;
        let want = exe.scene.state[i].output();
        let (bad, worst) =
            common::rgbm_compare(&ours.scene.state[i].output()[..n], &want[..n], 1.0);
        let (_, dm) = common::byte_compare(&ours.scene.state[i].output()[n..], &want[n..]);
        let (shad, sw) = common::rgbm_compare(&open.scene.state[i].output()[..n], &want[..n], 1.0);
        eprintln!(
            "dispatch {eid} system {i} ({} texels): ours vs exe {bad} texels over 1 step (worst {worst:.2}), directional {dm}; unshadowed vs exe {shad} texels (worst {sw:.2})",
            n / 4
        );
        // The moment reconstruction is ill-conditioned near the light's far
        // depth: GPU arithmetic and filtering flip a few points there (33 of
        // 12,316 and 8 of 27,592 against the RTX's), which shows as a few
        // texels several steps off where the unshadowed light is 150+ off.
        assert!(
            bad * 100 <= n / 4 && worst <= 16.0 && dm <= 1,
            "system {i}: {bad} texels over 1 step (worst {worst})"
        );
    }
}
