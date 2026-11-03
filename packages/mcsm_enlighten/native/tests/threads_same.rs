//! The jobs on worker threads give the same bits as on one thread: every
//! system's output, bounce and input lighting over frames with a sun, a
//! point light and a spot light (every split of the work is over
//! independent clusters, segments or block rows).
use mcsm_enlighten::enl::EnlightenData;
use mcsm_enlighten::exe_tables::DirTable;
use mcsm_enlighten::input::{falloff_table, Light, LitLight, Materials};
use mcsm_enlighten::scene::{Scene, SystemFrame};
use mcsm_enlighten::testdata::{enl, exe};

fn run(threads: usize, f: &[u8], dirs: DirTable) -> Scene {
    let mut sc = Scene::with_threads(EnlightenData::parse(f).unwrap(), dirs, threads);
    let lights = [
        Light::Directional {
            dir: [-0.5143, -0.569, -0.6417],
            colour: [1.2, 0.9747, 0.6878, 1.0],
            per_cluster_vis: true,
        },
        Light::Point {
            pos: [10.0, 4.0, -20.0],
            colour: [3.0, 2.0, 1.0, 1.0],
            r0: 0.0,
            radius: 30.0,
            falloff: falloff_table(2.0),
        },
        Light::Spot {
            pos: [0.0, 10.0, 0.0],
            dir: [0.0, -1.0, 0.0],
            colour: [2.0, 2.0, 2.0, 1.0],
            r0: 0.0,
            radius: 40.0,
            outer: 1.2,
            inner: 0.6,
            falloff: falloff_table(1.5),
        },
    ];
    let mats: Vec<(Vec<u8>, Vec<u8>)> = sc
        .data
        .systems
        .iter()
        .map(|s| {
            let c = s.iw.clusters();
            let albedo = (0..4 * c).map(|i| (i * 37 % 256) as u8).collect();
            (albedo, vec![0u8; 8 * c])
        })
        .collect();
    for _ in 0..4 {
        let fr: Vec<SystemFrame> = mats
            .iter()
            .map(|m| SystemFrame {
                lights: lights
                    .iter()
                    .map(|l| LitLight {
                        light: l,
                        vis: None,
                    })
                    .collect(),
                materials: Materials {
                    albedo: &m.0,
                    emissive: &m.1,
                },
            })
            .collect();
        sc.frame(&fr);
    }
    sc
}

#[test]
fn threads_give_the_same_bits() {
    let (Some(f), Some(x)) = (enl("adv_rivalTown"), exe()) else {
        return;
    };
    let one = run(1, &f, DirTable::from_exe(&x).unwrap());
    let four = run(4, &f, DirTable::from_exe(&x).unwrap());
    for (k, (a, b)) in one.state.iter().zip(&four.state).enumerate() {
        assert!(a.output == b.output, "system {k}: output differs");
        let bits = |v: &[[f32; 4]]| v.iter().flatten().map(|x| x.to_bits()).collect::<Vec<_>>();
        assert_eq!(bits(&a.bounce), bits(&b.bounce), "system {k}: bounce");
        assert_eq!(bits(&a.incident), bits(&b.incident), "system {k}: incident");
        assert_eq!(
            bits(&one.ilbs[k].entries),
            bits(&four.ilbs[k].entries),
            "system {k}: input lighting"
        );
        assert!(a.output.iter().any(|&v| v != 0), "system {k}: unlit");
    }
}
