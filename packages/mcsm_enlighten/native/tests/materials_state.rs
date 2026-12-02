//! A snapshot keeps the dynamic materials: a runtime saved between frames,
//! with material changes applied and more queued, restores into a fresh
//! runtime that then plays on with the same material buffers and outputs.
use mcsm_enlighten::materials::{DynamicMaterials, MaterialChange, MaterialGuids, MaterialKind};
use mcsm_enlighten::runtime::{EnlLight, Runtime};
use mcsm_enlighten::scene::Scene;
use mcsm_enlighten::testdata::slice;

fn sun() -> EnlLight {
    EnlLight {
        kind: 2,
        shadowed: 1,
        pos_or_dir: [-0.5143, -0.569, -0.6417],
        colour: [1.2, 0.9747, 0.6878, 1.0],
        ..Default::default()
    }
}

/// Changes naming every instance of system `i` with the materials of its
/// MaterialGuids, coloured by `seed`.
fn changes(rt: &Runtime, i: usize, seed: u32) -> Vec<MaterialChange> {
    rt.with(|f| {
        let s = &f.scene.data.systems[i];
        let g = MaterialGuids { d: s.cawm.guids() };
        let mats = g.materials();
        let mut out = Vec::new();
        for (n, inst) in g.instances().into_iter().enumerate() {
            let m = mats[(n * 7 + seed as usize) % mats.len()];
            let x = ((n as u32 * 37 + seed * 11) % 100) as f32 / 100.0;
            out.push(MaterialChange {
                kind: MaterialKind::Albedo,
                instance: inst,
                material: m,
                value: [x, 1.0 - x, 0.5, 1.0],
            });
            out.push(MaterialChange {
                kind: MaterialKind::Emissive,
                instance: inst,
                material: m,
                value: [x * 3.0, 0.0, x, 1.0],
            });
        }
        out
    })
}

#[test]
fn a_restore_keeps_the_material_history() {
    let (Some(a), Some(b)) = (slice("adv_rivalTown"), slice("adv_rivalTown")) else {
        eprintln!("skipped: no game folder with adv_rivalTown's Enlighten data");
        return;
    };
    let ra = Runtime::new(Scene::with_threads(a.data, a.dirs, 2));
    let rb = Runtime::new(Scene::with_threads(b.data, b.dirs, 2));
    for r in [&ra, &rb] {
        r.with(|f| f.set_lights(&[sun()]));
    }
    // Some history in A, then a change queued but not yet applied.
    for seed in 0..3 {
        let ch = changes(&ra, 2, seed);
        ra.with(|f| f.queued.extend(ch));
        ra.begin();
    }
    let pending = changes(&ra, 2, 9);
    ra.with(|f| f.queued.extend(pending));
    let mut state = Vec::new();
    ra.with(|f| f.save_state(&mut state));
    assert!(rb.with(|f| f.load_state(&state)), "state loads");
    for (frame, seed) in [(0, None), (1, Some(4)), (2, None), (3, Some(5))] {
        for r in [&ra, &rb] {
            if let Some(seed) = seed {
                let ch = changes(r, 2, seed);
                r.with(|f| f.queued.extend(ch));
            }
            r.begin();
        }
        let (ma, oa) = ra.with(|f| (f.materials.clone(), f.scene.state[2].output().to_vec()));
        let (mb, ob) = rb.with(|f| (f.materials.clone(), f.scene.state[2].output().to_vec()));
        assert!(ma == mb, "frame {frame}: materials");
        let fresh = ra.with(|f| DynamicMaterials::new(&f.scene.data.systems[2].cawm));
        assert!(
            ma[2].albedo != fresh.albedo,
            "the changes reached the buffers"
        );
        assert!(oa == ob, "frame {frame}: output");
    }
}
