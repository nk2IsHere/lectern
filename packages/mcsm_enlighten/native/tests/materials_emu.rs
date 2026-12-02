//! The dynamic materials against Minecraft2.exe's own SDK code: the research
//! script `mat_vectors.py` runs it in the emulator on each scene's systems as
//! built, then on rounds of random material changes, and
//! test/fixtures/enlighten_emu.json holds the hash of each round's buffers.
//! The changes come from the same generator here, the scenes from the game
//! folder. Byte-equal: the buffers are integer data the solve reads.
use mcsm_enlighten::materials::{DynamicMaterials, MaterialChange, MaterialGuids, MaterialKind};
use mcsm_enlighten::testdata::slice;
mod common;

/// One round of changes as mat_vectors.py draws them.
fn round(rng: &mut common::Rng, insts: &[u64], mats: &[u64]) -> Vec<MaterialChange> {
    let n = rng.below(40) + 1;
    (0..n)
        .map(|_| {
            let k = rng.below(3);
            let instance = if rng.unit() < 0.9 {
                insts[rng.below(insts.len() as u64) as usize]
            } else {
                rng.u64()
            };
            let material = if rng.unit() < 0.9 {
                mats[rng.below(mats.len() as u64) as usize]
            } else {
                rng.u64()
            };
            let v: [f64; 4] = match k {
                2 => {
                    let x = match rng.below(4) {
                        0 => 0.0,
                        1 => 1.0,
                        2 => rng.unit(),
                        _ => -0.5 + 2.0 * rng.unit(),
                    };
                    [x, 0.0, 0.0, 0.0]
                }
                0 => {
                    let mut c = || {
                        if rng.below(2) == 0 {
                            rng.unit()
                        } else {
                            -0.2 + 1.5 * rng.unit()
                        }
                    };
                    [c(), c(), c(), 1.0]
                }
                _ => {
                    let sc = [1e-6, 1e-3, 1.0, 50.0, 1e5][rng.below(5) as usize];
                    let mut c = || rng.unit() * sc;
                    [c(), c(), c(), 1.0]
                }
            };
            MaterialChange {
                kind: MaterialKind::from_u32(k as u32).unwrap(),
                instance,
                material,
                value: v.map(|x| x as f32),
            }
        })
        .collect()
}

#[test]
fn materials_match_the_exe_code() {
    let fixture = common::fixture("enlighten_emu.json");
    let mut checked = 0;
    for (scene, systems) in fixture["materials"].as_object().unwrap() {
        let Some(sl) = slice(scene) else {
            eprintln!("{scene}: no game folder with its Enlighten data, skipped");
            continue;
        };
        let mut rng = common::Rng(7);
        for (i, s) in sl.data.systems.iter().enumerate() {
            let want = systems[i].as_array().unwrap();
            let guids = MaterialGuids { d: s.cawm.guids() };
            let (insts, mats) = (guids.instances(), guids.materials());
            let mut m = DynamicMaterials::new(&s.cawm);
            for (r, w) in want.iter().enumerate() {
                if r > 0 {
                    for ch in round(&mut rng, &insts, &mats) {
                        m.apply(&s.cawm, &ch);
                    }
                }
                m.update(&s.cawm);
                let bytes = [&m.albedo[..], &m.emissive[..], &m.transparency[..]].concat();
                assert_eq!(
                    common::fnv1a64(&bytes),
                    w.as_str().unwrap(),
                    "{scene} system {i} round {r}"
                );
                checked += 1;
            }
        }
    }
    eprintln!("{checked} rounds equal");
}
