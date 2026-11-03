//! probe_vs <scene> <dir>: our probe solve vs the emulator's (the research
//! emulator's solve_probes) from the same input lighting buffers.
use mcsm_enlighten::enl::EnlightenData;
use mcsm_enlighten::exe_tables::ShTable;
use mcsm_enlighten::probes::{probe_input_list, solve_probes};
use mcsm_enlighten::testdata::{enl, exe, ilb_from_dump};
fn main() {
    let a: Vec<String> = std::env::args().collect();
    let e = EnlightenData::parse(&enl(&a[1]).unwrap()).unwrap();
    let sh = ShTable::from_exe(&exe().unwrap()).unwrap();
    let ilbs: Vec<_> = (0..e.systems.len())
        .map(|k| ilb_from_dump(&std::fs::read(format!("{}/emu_ilb_{k}.bin", a[2])).unwrap()))
        .collect();
    let refs: Vec<_> = ilbs.iter().collect();
    for (i, p) in e.probes.iter().enumerate() {
        let mut out = vec![0f32; 12 * p.core.probes_output()];
        solve_probes(&p.core, &probe_input_list(&p.core, &refs), &sh, &mut out);
        let want: Vec<f32> = std::fs::read(format!("{}/emu_probe_{i}.bin", a[2]))
            .unwrap()
            .chunks_exact(4)
            .map(|c| f32::from_le_bytes(c.try_into().unwrap()))
            .collect();
        let (mut eq, mut maxd, mut maxv) = (0, 0f32, 0f32);
        for (x, y) in out.iter().zip(&want) {
            if x.to_bits() == y.to_bits() {
                eq += 1;
            }
            maxd = maxd.max((x - y).abs());
            maxv = maxv.max(y.abs());
        }
        println!(
            "probe set {i}: {} probes, {eq}/{} floats bit-equal, max |d| {maxd:e} of {maxv}",
            p.core.probes_output(),
            want.len()
        );
    }
}
