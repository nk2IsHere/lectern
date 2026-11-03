//! A scene loaded from its slice is the scene its `.enl` file holds: every
//! blob byte-equal, and the solver's outputs from both byte-equal over
//! frames with a sun, a moving point light and a spot (and the probe SH
//! where the scene has a probe set). Needs the slice and the extracted
//! file; skips without them.
use mcsm_enlighten::enl::EnlightenData;
use mcsm_enlighten::input::{falloff_table, Light, LitLight, Materials};
use mcsm_enlighten::probes::{probe_input_list, solve_probes};
use mcsm_enlighten::scene::{Scene, SystemFrame};
use mcsm_enlighten::testdata::{enl, slice};

fn same_blobs(a: &EnlightenData, b: &EnlightenData) {
    assert_eq!(a.systems.len(), b.systems.len());
    assert_eq!(a.probes.len(), b.probes.len());
    assert_eq!(a.signature, b.signature);
    assert_eq!(a.name, b.name);
    for (x, y) in a.systems.iter().zip(&b.systems) {
        assert_eq!((x.name, x.env), (y.name, y.env));
        assert!(x.core.obj.bytes() == y.core.obj.bytes());
        assert!(x.iw.obj.bytes() == y.iw.obj.bytes());
        assert!(x.cawm.obj.bytes() == y.cawm.obj.bytes());
        assert!(x.vis.bytes() == y.vis.bytes());
    }
    for (x, y) in a.probes.iter().zip(&b.probes) {
        assert_eq!(x.env, y.env);
        assert!(x.core.obj.bytes() == y.core.obj.bytes());
    }
}

/// Frame `f`'s lights: the Rival Town sun, a point light circling the
/// origin and a fixed spot.
fn lights(f: usize) -> Vec<Light> {
    let a = f as f32 * 0.3;
    vec![
        Light::Directional {
            dir: [-0.5143, -0.569, -0.6417],
            colour: [1.2, 0.9747, 0.6878, 1.0],
            per_cluster_vis: true,
        },
        Light::Point {
            pos: [20.0 * libm::cosf(a), 4.0, 20.0 * libm::sinf(a)],
            colour: [3.0, 2.0, 1.0, 1.0],
            r0: 0.0,
            radius: 30.0,
            falloff: falloff_table(2.0),
        },
        Light::Spot {
            pos: [-5.0, 12.0, 30.0],
            dir: [0.0, -1.0, 0.0],
            colour: [1.0, 1.0, 2.0, 1.0],
            r0: 0.0,
            radius: 40.0,
            outer: 1.2,
            inner: 0.6,
            falloff: falloff_table(2.0),
        },
    ]
}

/// Outputs of every frame (irradiance and directional slices of each
/// system, then each probe set's SH).
fn run(sc: &mut Scene, sh: &mcsm_enlighten::exe_tables::ShTable) -> Vec<Vec<u8>> {
    let mats: Vec<(Vec<u8>, Vec<u8>)> = sc
        .data
        .systems
        .iter()
        .map(|s| {
            (
                [0xba, 0xba, 0xba, 0xff].repeat(s.iw.clusters()),
                vec![0u8; 8 * s.iw.clusters()],
            )
        })
        .collect();
    let mut out = Vec::new();
    for f in 0..8 {
        let ls = lights(f);
        let fr: Vec<SystemFrame> = mats
            .iter()
            .map(|m| SystemFrame {
                lights: ls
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
        let mut bytes = Vec::new();
        for st in &sc.state {
            bytes.extend_from_slice(st.output());
        }
        let refs: Vec<_> = sc.ilbs.iter().collect();
        for p in &sc.data.probes {
            let mut shv = vec![0f32; p.core.probes_output() * 12];
            solve_probes(&p.core, &probe_input_list(&p.core, &refs), sh, &mut shv);
            for v in shv {
                bytes.extend_from_slice(&v.to_le_bytes());
            }
        }
        out.push(bytes);
    }
    out
}

fn check(scene: &str) {
    let (Some(f), Some(a), Some(b)) = (enl(scene), slice(scene), slice(scene)) else {
        println!("{scene}: no slice or no extracted .enl, skipped");
        return;
    };
    let file = EnlightenData::parse(&f).unwrap();
    same_blobs(&file, &a.data);
    let mut from_file = Scene::new(file, b.dirs);
    let mut from_slice = Scene::new(a.data, a.dirs);
    let x = run(&mut from_file, &b.sh);
    let y = run(&mut from_slice, &a.sh);
    for (i, (p, q)) in x.iter().zip(&y).enumerate() {
        assert!(p == q, "{scene} frame {i}: outputs differ");
    }
    assert!(x.last().unwrap().iter().any(|&v| v != 0), "{scene}: unlit");
    println!(
        "{scene}: {} frames, {} bytes each, equal",
        x.len(),
        x[0].len()
    );
}

#[test]
fn rivaltown_slice_solves_as_its_file() {
    check("adv_rivalTown");
}

#[test]
fn cavewonders_slice_solves_as_its_file() {
    check("adv_caveWonders");
}
