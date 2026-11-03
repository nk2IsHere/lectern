//! stats <scene>: per system the solve's work (Σ A·E weights, Σ B·E directional entries).
use mcsm_enlighten::enl::{u16_at, u32_at, EnlightenData};
use mcsm_enlighten::testdata::enl;
fn main() {
    let a: Vec<String> = std::env::args().collect();
    let e = EnlightenData::parse(&enl(&a[1]).unwrap()).unwrap();
    for s in &e.systems {
        let g = s.core.gesg();
        let n = u32_at(g, 8) as usize;
        let (mut ae, mut be, mut ae16) = (0u64, 0u64, 0u64);
        for i in 0..n {
            let d = 0x20 + 32 * i;
            let (na, nb, ne) = (
                u16_at(g, d) as u64,
                u16_at(g, d + 2) as u64,
                u16_at(g, d + 8) as u64,
            );
            ae += na * ne;
            be += nb * ne;
            ae16 += na * ((ne + 15) & !15);
        }
        println!(
            "{}x{} segments {n}: A·E {ae} (padded {ae16}), B·E {be}",
            s.core.width(),
            s.core.height()
        );
    }
}
