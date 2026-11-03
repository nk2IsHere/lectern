//! enl_dump <file-or-dir>…: the structure summary research/2026-11-02/s2h1/
//! enl_reader.py prints, from the Rust loader (test T1 compares the two).
use mcsm_enlighten::enl::{crc64, u32_at, EnlightenData};
use std::path::PathBuf;

fn magic(d: &[u8], off: usize) -> String {
    if d.len() < off + 4 {
        return "-".into();
    }
    let m = &d[off..off + 4];
    if m.iter().all(|c| (65..=90).contains(c)) {
        m.iter().map(|&c| c as char).collect()
    } else {
        format!("0x{:08x}", u32_at(d, off))
    }
}

fn block_name(t: u16) -> &'static str {
    match t {
        1 => "RadiosityPrecomp",
        4 => "InputWorkspacePrecomp",
        6 => "ClusterMaterials",
        8 => "MaterialGuids",
        15 => "ProjectedPointData",
        17 => "OctreeData",
        22 => "ClusterNormals?",
        23 => "ClusterPositions?",
        24 => "EntireProbeSetPrecomp",
        27 => "ResamplingData?",
        _ => "?",
    }
}

fn r2(x: f32) -> String {
    let v = (x as f64 * 100.0).round() / 100.0;
    let s = format!("{v}");
    if s.contains('.') || s.contains('e') {
        s
    } else {
        format!("{s}.0")
    }
}

fn blocks(o: &mcsm_enlighten::enl::Object, magic_off: impl Fn(u16) -> usize) -> String {
    o.blocks
        .iter()
        .enumerate()
        .filter(|(_, b)| b.len > 0 || b.ty != 0)
        .map(|(i, b)| {
            format!(
                "+0x{:x} {} t{} f{} {} {}",
                b.rec,
                block_name(b.ty),
                b.ty,
                b.flag,
                b.len,
                magic(o.block(i), magic_off(b.ty))
            )
        })
        .collect::<Vec<_>>()
        .join(", ")
}

fn main() {
    let mut paths: Vec<PathBuf> = Vec::new();
    for a in std::env::args().skip(1) {
        let p = PathBuf::from(&a);
        if p.is_dir() {
            let mut v: Vec<PathBuf> = std::fs::read_dir(&p)
                .unwrap()
                .filter_map(|e| e.ok().map(|e| e.path()))
                .filter(|p| p.extension().is_some_and(|x| x == "enl"))
                .collect();
            v.sort();
            paths.extend(v);
        } else {
            paths.push(p);
        }
    }
    let (mut ok, mut fail) = (0, 0);
    let mut tot = [0u64; 8];
    for p in &paths {
        let d = std::fs::read(p).unwrap();
        let e = match EnlightenData::parse(&d) {
            Ok(e) => e,
            Err(x) => {
                fail += 1;
                println!("FAIL {}: {}", p.display(), x);
                continue;
            }
        };
        ok += 1;
        let _ = crc64("EnlightenData");
        println!(
            "{}  '{}'  signature=0x{:016x} magic=0x{:08x} v{}  systems={} probe_sets={}",
            p.file_name().unwrap().to_string_lossy(),
            e.name,
            e.signature.0,
            e.signature.1,
            e.signature.2,
            e.systems.len(),
            e.probes.len()
        );
        for (i, s) in e.systems.iter().enumerate() {
            let g = s.guid();
            println!(
                "  system {} name=0x{:016x} env=0x{:x} guid=({},0x{:x})  blobs={:?}",
                i, s.name, s.env, g.0, g.1, s.blob_sizes
            );
            let m = s.core.meta;
            let gs = s.core.gesg();
            println!(
                "    RadSystemCore  output {}x{} valid_pixels={} directional={} meta={:?} precomp(+8,+0xc)=({}, {})",
                m[0], m[1], m[4], m[6], m, u32_at(gs, 8), u32_at(gs, 12)
            );
            let (lo, hi) = s.iw.bbox();
            println!(
                "    InputWorkspace points={} clusters={} nodes={} input_lighting_entries={} bbox=({}, {}, {})..({}, {}, {})",
                s.iw.points(), s.iw.clusters(), s.iw.nodes(), s.iw.input_lighting_entries(), r2(lo[0]), r2(lo[1]), r2(lo[2]), r2(hi[0]), r2(hi[1]), r2(hi[2])
            );
            println!(
                "    ClusterAlbedo  entries={} clusters={} c={} material_guids={}",
                s.cawm.entries(),
                s.cawm.clusters(),
                u32_at(s.cawm.materials(), 12),
                s.cawm.material_guids()
            );
            let vb = s.vis.bytes();
            let f: Vec<u32> = (0..10).map(|k| u32_at(vb, 0x18 + 4 * k)).collect();
            println!(
                "    Visibility     kind={} size={} fields={:?}",
                s.vis.kind(),
                s.blob_sizes[3],
                f
            );
            println!("    rsc  blocks: {}", blocks(&s.core.obj, |_| 0));
            println!(
                "    iw   blocks: {}",
                blocks(&s.iw.obj, |t| if t == 4 { 0x20 } else { 0 })
            );
            println!("    cawm blocks: {}", blocks(&s.cawm.obj, |_| 0));
            tot[3] += s.iw.points() as u64;
            tot[4] += s.iw.clusters() as u64;
            tot[5] += (m[0] * m[1]) as u64;
            tot[6] += m[4] as u64;
        }
        for (i, pr) in e.probes.iter().enumerate() {
            let b = pr.core.obj.bytes();
            let g = pr.core.obj.guid();
            let meta: Vec<u32> = (0..9).map(|k| u32_at(b, 0x10 + 4 * k)).collect();
            println!(
                "  probe set {} env=0x{:x} guid=(0x{:x},0x{:x}) probes={} output={} octree={} size={} meta={:?}",
                i, pr.env, g.0, g.1, pr.core.probes(), pr.core.probes_output(), if pr.core.is_octree() { "True" } else { "False" }, pr.size, meta
            );
            let rows: Vec<String> = (0..4)
                .map(|r| {
                    let v: Vec<String> = (0..4)
                        .map(|c| r2(mcsm_enlighten::enl::f32_at(b, 0x40 + 16 * r + 4 * c)))
                        .collect();
                    format!("({})", v.join(", "))
                })
                .collect();
            println!("    box rows=[{}]", rows.join(", "));
            println!("    blocks: {}", blocks(&pr.core.obj, |_| 0));
            tot[7] += pr.core.probes() as u64;
        }
        tot[0] += d.len() as u64;
        tot[1] += e.systems.len() as u64;
        tot[2] += e.probes.len() as u64;
    }
    println!(
        "TOTAL files={} ok={} failed={} bytes={} systems={} probe_sets={} points={} clusters={} texels={} valid_pixels={} probes={}",
        paths.len(), ok, fail, tot[0], tot[1], tot[2], tot[3], tot[4], tot[5], tot[6], tot[7]
    );
    std::process::exit(if fail > 0 { 1 } else { 0 });
}
