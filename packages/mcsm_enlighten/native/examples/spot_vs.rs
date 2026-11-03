//! spot_vs <dir>: our incident lighting vs the emulated exe's for a spot and
//! a point light on adv_rivalTown's big system (light structs and incident
//! buffers written with the research emulator's input_lighting).
use mcsm_enlighten::enl::EnlightenData;
use mcsm_enlighten::input::{direct_input_lighting, falloff_table, Light, LitLight};
use mcsm_enlighten::testdata::enl;
fn main() {
    let d = std::env::args().nth(1).unwrap();
    let e = EnlightenData::parse(&enl("adv_rivalTown").unwrap()).unwrap();
    let s = &e.systems[2];
    let spot = Light::from_sdk(
        &std::fs::read(format!("{d}/spot_light.bin")).unwrap(),
        Some(falloff_table(2.0)),
    )
    .unwrap();
    let pt = Light::from_sdk(
        &std::fs::read(format!("{d}/pt_light.bin")).unwrap(),
        Some(falloff_table(2.0)),
    )
    .unwrap();
    for (name, lit) in [
        (
            "both",
            vec![
                LitLight {
                    light: &spot,
                    vis: None,
                },
                LitLight {
                    light: &pt,
                    vis: None,
                },
            ],
        ),
        (
            "spot_only",
            vec![LitLight {
                light: &spot,
                vis: None,
            }],
        ),
        (
            "pt_only",
            vec![LitLight {
                light: &pt,
                vis: None,
            }],
        ),
    ] {
        let file = if name == "both" {
            "emu_inc_spot.bin".to_string()
        } else {
            format!("emu_inc_{name}.bin")
        };
        let mut inc = vec![[0f32; 4]; s.iw.clusters()];
        direct_input_lighting(&s.iw, &lit, &mut inc);
        let want: Vec<f32> = std::fs::read(format!("{d}/{file}")).unwrap()[0x20..]
            .chunks_exact(4)
            .map(|c| f32::from_le_bytes(c.try_into().unwrap()))
            .collect();
        let (mut eq, mut md, mut mv, mut lit_n, mut worst) = (0, 0f32, 0f32, 0, 0);
        for (i, v) in inc.iter().enumerate() {
            for c in 0..4 {
                let w = want[4 * i + c];
                if v[c].to_bits() == w.to_bits() {
                    eq += 1;
                }
                if (v[c] - w).abs() > md {
                    md = (v[c] - w).abs();
                    worst = i;
                }
                mv = mv.max(w.abs());
            }
            if v[0] > 0.0 {
                lit_n += 1;
            }
        }
        println!("{name}: {lit_n} clusters lit; {eq}/{} floats bit-equal; max |d| {md:e} of {mv} at cluster {worst}: ours {:?} exe {:?}", want.len(), inc[worst], &want[4 * worst..4 * worst + 4]);
    }
}
