//! bench [scene] [frames] [threads]: wall time per frame of the whole Enlighten
//! update (input lighting, solve, bounce of every system, the probe sets) with `threads`
//! workers per solve, a directional light on every system (fully visible)
//! and default materials (albedo 0.75^2.2 everywhere, as
//! RenderEnlightenSystem sets). It ends with a hash of every output byte of
//! every frame, so a speed change can show that it keeps the frames. With
//! BENCH_FLICKER set the light's colour changes every frame (a flickering
//! torch), so nothing converges and the probe sets are solved every frame.
use mcsm_enlighten::input::{Light, LitLight, Materials};
use mcsm_enlighten::scene::{Scene, SystemFrame};
use mcsm_enlighten::testdata::slice;
use std::time::Instant;

fn main() {
    let a: Vec<String> = std::env::args().collect();
    let scene = a.get(1).map(String::as_str).unwrap_or("adv_rivalTown");
    let frames: usize = a.get(2).and_then(|s| s.parse().ok()).unwrap_or(200);
    let threads: usize = a.get(3).and_then(|s| s.parse().ok()).unwrap_or(1);
    let sl = slice(scene).unwrap();
    let mut sc = Scene::with_threads(sl.data, sl.dirs, threads).with_probes(sl.sh);
    let flicker = std::env::var_os("BENCH_FLICKER").is_some();
    let sun_at = |f: usize| {
        let k = if flicker && f % 2 == 1 { 0.9 } else { 1.0 };
        Light::Directional {
            dir: [-0.5143, -0.569, -0.6417],
            colour: [1.2 * k, 0.9747 * k, 0.6878 * k, 1.0],
            per_cluster_vis: true,
        }
    };
    let a8 = 0xba; // the albedo byte the oracle shows for the default material
    let mats: Vec<(Vec<u8>, Vec<u8>)> = sc
        .data
        .systems
        .iter()
        .map(|s| {
            (
                [a8, a8, a8, 255].repeat(s.iw.clusters()),
                vec![0u8; 8 * s.iw.clusters()],
            )
        })
        .collect();
    let mut times = Vec::new();
    let mut hash = 0xcbf2_9ce4_8422_2325u64;
    for f in 0..frames {
        let sun = sun_at(f);
        sc.lights_unchanged = false;
        let fr: Vec<SystemFrame> = mats
            .iter()
            .map(|m| SystemFrame {
                lights: vec![LitLight {
                    light: &sun,
                    vis: None,
                }],
                materials: Materials {
                    albedo: &m.0,
                    emissive: &m.1,
                },
            })
            .collect();
        let t = Instant::now();
        sc.input_jobs(&fr);
        let t1 = t.elapsed();
        sc.solve_jobs();
        let t2 = t.elapsed();
        sc.probe_jobs();
        times.push((
            t1.as_secs_f64() * 1e3,
            t.elapsed().as_secs_f64() * 1e3,
            (t.elapsed() - t2).as_secs_f64() * 1e3,
        ));
        for st in &sc.state {
            for &b in st.output() {
                hash = (hash ^ b as u64).wrapping_mul(0x100_0000_01b3);
            }
        }
    }
    times.sort_by(|x, y| x.1.partial_cmp(&y.1).unwrap());
    let med = times[times.len() / 2];
    let p99 = times[times.len() * 99 / 100];
    let texels: u32 = sc
        .data
        .systems
        .iter()
        .map(|s| s.core.width() * s.core.height())
        .sum();
    println!("{scene} ({threads} threads): {} systems, {texels} texels, {} probe sets; per frame median {:.2} ms (input {:.2} ms, probes {:.2} ms), p99 {:.2} ms over {frames} frames; output hash {hash:016x}", sc.data.systems.len(), sc.data.probes.len(), med.1, med.0, med.2, p99.1);
}
