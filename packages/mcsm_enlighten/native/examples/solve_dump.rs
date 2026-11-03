//! solve_dump <run> <frame> <out-dir>: solves adv_rivalTown from the oracle's
//! input lighting dumps of <run>/<frame> and writes out_<k>.bin (2 slices).
use mcsm_enlighten::enl::EnlightenData;
use mcsm_enlighten::exe_tables::DirTable;
use mcsm_enlighten::solve::{input_list, solve, Scratch, SolveParams};
use mcsm_enlighten::testdata::{enl, exe, ilb_from_dump, oracle};
fn main() {
    let a: Vec<String> = std::env::args().collect();
    let e = EnlightenData::parse(&enl("adv_rivalTown").unwrap()).unwrap();
    let dirs = DirTable::from_exe(&exe().unwrap()).unwrap();
    let ilbs: Vec<_> = (0..3)
        .map(|k| ilb_from_dump(&oracle(&a[1], &format!("ilb_f{}_{k}.bin", a[2])).unwrap()))
        .collect();
    let refs: Vec<_> = ilbs.iter().collect();
    for (k, s) in e.systems.iter().enumerate() {
        let (w, h) = (s.core.width() as usize, s.core.height() as usize);
        let mut out = vec![0u8; 2 * w * h * 4];
        let (irr, dir) = out.split_at_mut(w * h * 4);
        solve(
            &s.core,
            &input_list(&s.core, &refs),
            &dirs,
            SolveParams::default(),
            &mut Scratch::default(),
            irr,
            dir,
            w,
        )
        .unwrap();
        std::fs::write(format!("{}/out_{k}.bin", a[3]), &out).unwrap();
    }
}
