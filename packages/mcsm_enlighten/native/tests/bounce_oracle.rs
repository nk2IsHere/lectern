//! The bounce stage: the oracle's output texture of frame N → our bounce
//! buffer vs the oracle's bounce buffer dumped at frame N+1's start.
use mcsm_enlighten::bounce::resample_bounce;
use mcsm_enlighten::enl::EnlightenData;
use mcsm_enlighten::testdata::{enl, oracle};

fn floats(b: &[u8]) -> Vec<[f32; 4]> {
    b.chunks_exact(16)
        .map(|c| {
            std::array::from_fn(|i| f32::from_le_bytes(c[4 * i..4 * i + 4].try_into().unwrap()))
        })
        .collect()
}

#[test]
fn rivaltown_bounce_matches_oracle() {
    let Some(f) = enl("adv_rivalTown") else {
        return;
    };
    let Some(_) = oracle("B", "bb_f1_0.bin") else {
        return;
    };
    let e = EnlightenData::parse(&f).unwrap();
    for (run, fr) in [("A", 1), ("B", 1), ("B", 2), ("B", 3), ("B", 8), ("C", 1)] {
        for (k, s) in e.systems.iter().enumerate() {
            let w = s.core.width() as usize;
            let out = oracle(run, &format!("out_f{fr}_{k}.bin")).unwrap();
            if out[out.len() / 2..].iter().all(|&b| b == 0) {
                continue; // the oracle's job was still running at the dump
            }
            let want = floats(&oracle(run, &format!("bb_f{fr}_{k}.bin")).unwrap()[0x20..]);
            let mut ours = vec![[0f32; 4]; want.len()];
            resample_bounce(&s.core, &out, 4 * w, 0.125, &mut ours);
            let mut maxrel = 0f32;
            let mut exact = 0;
            for (a, b) in ours.iter().zip(&want) {
                if a == b {
                    exact += 1;
                }
                for l in 0..4 {
                    let d = (a[l] - b[l]).abs() / b[l].abs().max(1e-3);
                    maxrel = maxrel.max(d);
                }
            }
            println!("{run} f{fr} sys{k}: {exact}/{} clusters bit-equal, max relative difference {maxrel:e}", want.len());
            assert!(maxrel < 1e-4);
        }
    }
}
