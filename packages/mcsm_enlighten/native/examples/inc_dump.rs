//! inc_dump <run> <frame> <sys> <out>: our incident lighting from the oracle's lights (f32 RGBA per cluster).
use mcsm_enlighten::enl::EnlightenData;
use mcsm_enlighten::input::{direct_input_lighting, falloff_table, Light, LitLight};
use mcsm_enlighten::testdata::{enl, oracle};
fn main() {
    let a: Vec<String> = std::env::args().collect();
    let e = EnlightenData::parse(&enl("adv_rivalTown").unwrap()).unwrap();
    let k: usize = a[3].parse().unwrap();
    let s = &e.systems[k];
    let mut lights = Vec::new();
    let mut vis = Vec::new();
    for l in 0.. {
        let Some(b) = oracle(&a[1], &format!("light_f{}_{k}_{l}.bin", a[2])) else {
            break;
        };
        lights.push(Light::from_sdk(&b, Some(falloff_table(2.0))).unwrap());
        vis.push(oracle(&a[1], &format!("vis_f{}_{k}_{l}.bin", a[2])));
    }
    let lit: Vec<LitLight> = lights
        .iter()
        .zip(&vis)
        .map(|(l, v)| LitLight {
            light: l,
            vis: v.as_deref(),
        })
        .collect();
    let mut inc = vec![[0f32; 4]; s.iw.clusters()];
    direct_input_lighting(&s.iw, &lit, &mut inc);
    let b: Vec<u8> = inc
        .iter()
        .flat_map(|v| v.iter().flat_map(|x| x.to_le_bytes()))
        .collect();
    std::fs::write(&a[4], b).unwrap();
}
