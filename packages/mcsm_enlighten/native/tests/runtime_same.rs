//! The runtime's frames (driver thread, double-buffered outputs, the
//! visibility and incident lighting kept while the lights are unchanged)
//! give the bits of the plain per-frame chain, across light changes.
use mcsm_enlighten::input::{falloff_table, Light, LitLight, Materials};
use mcsm_enlighten::materials::DynamicMaterials;
use mcsm_enlighten::runtime::{EnlLight, Runtime};
use mcsm_enlighten::scene::{Scene, SystemFrame};
use mcsm_enlighten::testdata::slice;
use mcsm_enlighten::vis::{directional_visibility, VisCache};

fn sun(scale: f32) -> EnlLight {
    EnlLight {
        kind: 2,
        shadowed: 1,
        pos_or_dir: [-0.5143, -0.569, -0.6417],
        colour: [1.2 * scale, 0.9747 * scale, 0.6878 * scale, 1.0],
        ..Default::default()
    }
}

fn point() -> EnlLight {
    EnlLight {
        kind: 1,
        pos_or_dir: [10.0, 4.0, -20.0],
        colour: [3.0, 2.0, 1.0, 1.0],
        radius: 30.0,
        falloff_exponent: 2.0,
        ..Default::default()
    }
}

#[test]
fn runtime_frames_match_the_plain_chain() {
    let (Some(a), Some(b)) = (slice("adv_rivalTown"), slice("adv_rivalTown")) else {
        eprintln!("skipped: no game folder with adv_rivalTown's Enlighten data");
        return;
    };
    let rt = Runtime::new(Scene::with_threads(a.data, a.dirs, 2));
    let mut plain = Scene::new(b.data, b.dirs);
    let schedule: Vec<Vec<EnlLight>> = vec![
        vec![sun(1.0)],
        vec![sun(1.0)],
        vec![sun(1.0)],
        vec![sun(0.5)],
        vec![sun(0.5), point()],
        vec![sun(0.5), point()],
        vec![sun(0.5), point()],
    ];
    for (f, ls) in schedule.iter().enumerate() {
        rt.with(|fr| fr.set_lights(ls));
        rt.begin();
        // The plain chain: visibility and incident lighting every frame.
        let lights: Vec<(Light, bool)> = ls
            .iter()
            .map(|l| match l.kind {
                2 => (
                    Light::Directional {
                        dir: l.pos_or_dir,
                        colour: l.colour,
                        per_cluster_vis: true,
                    },
                    true,
                ),
                _ => (
                    Light::Point {
                        pos: l.pos_or_dir,
                        colour: l.colour,
                        r0: 0.0,
                        radius: l.radius,
                        falloff: falloff_table(2.0),
                    },
                    false,
                ),
            })
            .collect();
        let vis: Vec<Vec<Option<Vec<u8>>>> = plain
            .data
            .systems
            .iter()
            .map(|s| {
                lights
                    .iter()
                    .map(|(l, sh)| match (sh, l) {
                        (true, Light::Directional { dir, .. }) => {
                            let mut v = vec![0u8; s.iw.clusters()];
                            directional_visibility(
                                &s.vis,
                                s.iw.clusters(),
                                *dir,
                                &mut VisCache::default(),
                                &mut v,
                            );
                            Some(v)
                        }
                        _ => None,
                    })
                    .collect()
            })
            .collect();
        // The runtime's materials as RenderEnlightenSystem leaves them.
        let mats: Vec<(Vec<u8>, Vec<u8>)> = plain
            .data
            .systems
            .iter()
            .map(|s| {
                let m = DynamicMaterials::new(&s.cawm);
                (m.albedo, m.emissive)
            })
            .collect();
        let frames: Vec<SystemFrame> = (0..mats.len())
            .map(|k| SystemFrame {
                lights: lights
                    .iter()
                    .zip(&vis[k])
                    .map(|((l, _), v)| LitLight {
                        light: l,
                        vis: v.as_deref(),
                    })
                    .collect(),
                materials: Materials {
                    albedo: &mats[k].0,
                    emissive: &mats[k].1,
                },
            })
            .collect();
        plain.frame(&frames);
        rt.with(|fr| {
            for (k, (x, y)) in fr.scene.state.iter().zip(&plain.state).enumerate() {
                assert!(x.output() == y.output(), "frame {f} system {k}");
            }
        });
    }
}
