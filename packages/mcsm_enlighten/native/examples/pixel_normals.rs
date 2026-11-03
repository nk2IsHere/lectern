//! pixel_normals <scene> <out dir>: each system's per-texel normals as the
//! precompute stored them for the directional output (formats/s2/
//! enlighten.md "The irradiance solve": 4 bytes of normal per directional
//! pixel, n = b/127.5 − 1), written as `<out>/sys<n>.normals` (width ×
//! height × 4 bytes: the three normal bytes and 255 where a pixel has one,
//! else 0), for tool/uv_check.dart to compare with the meshes' normals.
use mcsm_enlighten::enl::{i32_at, u16_at, u32_at};
use mcsm_enlighten::testdata::slice;

fn a4(x: usize) -> usize {
    (x + 3) & !3
}

fn a16(x: usize) -> usize {
    (x + 15) & !15
}

fn main() {
    let a: Vec<String> = std::env::args().collect();
    let sl = slice(&a[1]).expect("no slice with that scene");
    std::fs::create_dir_all(&a[2]).unwrap();
    for (k, s) in sl.data.systems.iter().enumerate() {
        let (w, h) = (s.core.width() as usize, s.core.height() as usize);
        let mut out = vec![0u8; w * h * 4];
        let g = s.core.gesg();
        let n = u32_at(g, 8) as usize;
        for seg in 0..n {
            let d = 0x20 + 32 * seg;
            let na = u16_at(g, d) as usize;
            let nb = u16_at(g, d + 2) as usize;
            let ne = u16_at(g, d + 8) as usize;
            let shift = g[d + 0xa] as usize;
            let nf = u16_at(g, d + 0xc) as usize;
            let base = (d as isize + i32_at(g, d + 0x10) as isize) as usize;
            let idx = a4(base + 2 * ne);
            let dirb = a16(idx + 4 * (ne + nf));
            let nib = dirb + nb * ne;
            let coords = a4(nib + ((na * ne) >> shift));
            for r in 0..nb.min(na) {
                let x = u16_at(g, coords + 2 * r) as usize;
                let y = u16_at(g, coords + 2 * na + 2 * r) as usize;
                let nn = coords + 4 * na + 4 * r;
                if x < w && y < h {
                    let o = 4 * (y * w + x);
                    out[o..o + 3].copy_from_slice(&g[nn..nn + 3]);
                    out[o + 3] = 255;
                }
            }
        }
        std::fs::write(format!("{}/sys{k}.normals", a[2]), out).unwrap();
    }
}
