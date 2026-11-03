//! The dynamic materials against Minecraft2.exe's own SDK code: vectors the
//! research script `mat_vectors.py` makes by running it in the emulator
//! (the systems as built, then rounds of material changes) in
//! `$MCSM_DATA/evidence/s2h4/matvec/<scene>/`, scenes from the extracted
//! `.enl` files. Byte-equal: the buffers are integer data the solve reads.
use mcsm_enlighten::enl::EnlightenData;
use mcsm_enlighten::materials::{DynamicMaterials, MaterialChange, MaterialKind};
use mcsm_enlighten::testdata::{data_dir, enl};

fn changes(line: &str) -> Vec<MaterialChange> {
    line.split_whitespace()
        .map(|c| {
            let p: Vec<&str> = c.split(':').collect();
            let v: Vec<f32> = p[3]
                .split(',')
                .map(|x| f32::from_bits(u32::from_str_radix(x, 16).unwrap()))
                .collect();
            MaterialChange {
                kind: MaterialKind::from_u32(p[0].parse().unwrap()).unwrap(),
                instance: u64::from_str_radix(p[1], 16).unwrap(),
                material: u64::from_str_radix(p[2], 16).unwrap(),
                value: [v[0], v[1], v[2], v[3]],
            }
        })
        .collect()
}

fn first_diff(a: &[u8], b: &[u8]) -> Option<usize> {
    a.iter().zip(b).position(|(x, y)| x != y)
}

#[test]
fn materials_match_the_exe_code() {
    let root = data_dir().join("evidence/s2h4/matvec");
    let Ok(rd) = std::fs::read_dir(&root) else {
        return;
    };
    let mut scenes: Vec<String> = rd
        .flatten()
        .map(|e| e.file_name().to_string_lossy().into_owned())
        .collect();
    scenes.sort();
    let mut checked = 0;
    for scene in scenes {
        let Some(bytes) = enl(&scene) else { continue };
        let data = EnlightenData::parse(&bytes).unwrap();
        for (i, s) in data.systems.iter().enumerate() {
            let dir = root.join(&scene);
            let Ok(text) = std::fs::read_to_string(dir.join(format!("sys{i}.txt"))) else {
                continue;
            };
            let mut m = DynamicMaterials::new(&s.cawm);
            for (r, line) in std::iter::once("").chain(text.lines()).enumerate() {
                for ch in changes(line) {
                    m.apply(&s.cawm, &ch);
                }
                m.update(&s.cawm);
                let want = std::fs::read(dir.join(format!("sys{i}.r{r}.bin"))).unwrap();
                let (na, ne) = (m.albedo.len(), m.emissive.len());
                for (name, got, w) in [
                    ("albedo", &m.albedo[..], &want[..na]),
                    ("emissive", &m.emissive[..], &want[na..na + ne]),
                    ("transparency", &m.transparency[..], &want[na + ne..]),
                ] {
                    assert!(
                        first_diff(got, w).is_none() && got.len() == w.len(),
                        "{scene} system {i} round {r} {name}: first byte differing {:?}",
                        first_diff(got, w)
                    );
                }
                checked += 1;
            }
        }
    }
    eprintln!("{checked} rounds equal");
}
