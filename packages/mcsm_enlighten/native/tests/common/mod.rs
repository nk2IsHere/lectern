//! Shared helpers of the stage tests: the oracle's fixture and the RGBM
//! comparisons.

/// Compares two RGBM ×8 slices texel by texel in decoded values: a texel
/// passes when each channel is within `levels` 8-bit steps of the coarser of
/// the two encodings (alpha flips at a boundary, 128·2 vs 255·1, decode to
/// the same light). Returns (texels failing, worst difference in steps).
#[allow(dead_code)]
pub fn rgbm_compare(ours: &[u8], exe: &[u8], levels: f32) -> (usize, f32) {
    let mut bad = 0;
    let mut worst = 0f32;
    for (a, b) in ours.chunks_exact(4).zip(exe.chunks_exact(4)) {
        let step = (a[3].max(b[3]).max(1)) as f32;
        let mut t = 0f32;
        for c in 0..3 {
            let va = a[c] as f32 * a[3] as f32;
            let vb = b[c] as f32 * b[3] as f32;
            t = t.max((va - vb).abs() / step);
        }
        worst = worst.max(t);
        if t > levels {
            bad += 1;
        }
    }
    (bad, worst)
}

/// Byte comparison: (bytes differing, max difference).
#[allow(dead_code)]
pub fn byte_compare(ours: &[u8], exe: &[u8]) -> (usize, u8) {
    let mut d = 0;
    let mut m = 0u8;
    for (a, b) in ours.iter().zip(exe) {
        let x = a.abs_diff(*b);
        if x > 0 {
            d += 1;
        }
        m = m.max(x);
    }
    (d, m)
}

/// A fixture of `packages/mcsm_enlighten/test/fixtures/`, parsed.
#[allow(dead_code)]
pub fn fixture(name: &str) -> serde_json::Value {
    let p = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../test/fixtures")
        .join(name);
    let text = std::fs::read_to_string(&p).unwrap_or_else(|e| panic!("{}: {e}", p.display()));
    serde_json::from_str(&text).unwrap()
}

/// Standard base64 without line breaks.
#[allow(dead_code)]
pub fn base64(s: &str) -> Vec<u8> {
    let val = |c: u8| match c {
        b'A'..=b'Z' => c - b'A',
        b'a'..=b'z' => c - b'a' + 26,
        b'0'..=b'9' => c - b'0' + 52,
        b'+' => 62,
        _ => 63,
    };
    let b: Vec<u8> = s.bytes().filter(|&c| c != b'=').map(val).collect();
    let mut out = Vec::with_capacity(b.len() * 3 / 4);
    for ch in b.chunks(4) {
        let n = ch
            .iter()
            .enumerate()
            .fold(0u32, |n, (i, &v)| n | (v as u32) << (18 - 6 * i));
        out.extend_from_slice(&n.to_be_bytes()[1..ch.len()]);
    }
    out
}

/// Hex digits as bytes.
#[allow(dead_code)]
pub fn hex(s: &str) -> Vec<u8> {
    (0..s.len() / 2)
        .map(|i| u8::from_str_radix(&s[2 * i..2 * i + 2], 16).unwrap())
        .collect()
}

/// Little-endian float4s.
#[allow(dead_code)]
pub fn float4s(b: &[u8]) -> Vec<[f32; 4]> {
    b.chunks_exact(16)
        .map(|c| {
            std::array::from_fn(|i| f32::from_le_bytes(c[4 * i..4 * i + 4].try_into().unwrap()))
        })
        .collect()
}

/// A gathered light as dumped, its falloff table when dumped and its
/// visibility bytes at the picked clusters when dumped.
pub type OracleLight = (Vec<u8>, Option<[f32; 16]>, Option<Vec<u8>>);

/// One frame of `enlighten_oracle.json`: per system the gathered lights
/// with their falloff tables and the visibility bytes at the picked
/// clusters, the clusters' values, and whether the system's solve job had
/// finished at the dump.
#[allow(dead_code)]
pub struct OracleFrame {
    pub lights: Vec<Vec<OracleLight>>,
    pub clusters: Vec<Vec<OracleCluster>>,
    pub finished: Vec<bool>,
}

/// A picked cluster's incident lighting, input lighting and bounce, and its
/// albedo and emissive bytes.
#[allow(dead_code)]
pub struct OracleCluster {
    pub inc: [f32; 4],
    pub ilb: [f32; 4],
    pub bb: [f32; 4],
    pub alb: [u8; 4],
    pub emi: [u8; 8],
}

/// Rival Town in `enlighten_oracle.json`: the picked clusters per system,
/// each system's input lighting entry count and the frames by
/// `<run>/<frame>`.
#[allow(dead_code)]
pub struct Oracle {
    pub clusters: Vec<Vec<usize>>,
    pub ilb_entries: Vec<usize>,
    pub frames: std::collections::BTreeMap<String, OracleFrame>,
}

#[allow(dead_code)]
pub fn oracle() -> Oracle {
    let s = fixture("enlighten_oracle.json");
    let usizes = |v: &serde_json::Value| -> Vec<usize> {
        v.as_array()
            .unwrap()
            .iter()
            .map(|x| x.as_u64().unwrap() as usize)
            .collect()
    };
    let mut frames = std::collections::BTreeMap::new();
    for (key, fr) in s["frames"].as_object().unwrap() {
        let systems = fr["lights"].as_array().unwrap().len();
        let lights = (0..systems)
            .map(|k| {
                let ls = fr["lights"][k].as_array().unwrap();
                (0..ls.len())
                    .map(|i| {
                        let fall = fr["fall"][k][i].as_str().map(|t| {
                            let b = hex(t);
                            std::array::from_fn(|j| {
                                f32::from_le_bytes(b[4 * j..4 * j + 4].try_into().unwrap())
                            })
                        });
                        (
                            hex(ls[i].as_str().unwrap()),
                            fall,
                            fr["vis"][k][i].as_str().map(hex),
                        )
                    })
                    .collect()
            })
            .collect();
        let clusters = (0..systems)
            .map(|k| {
                base64(fr["clusters"][k].as_str().unwrap())
                    .chunks_exact(60)
                    .map(|c| {
                        let f = float4s(&c[..48]);
                        OracleCluster {
                            inc: f[0],
                            ilb: f[1],
                            bb: f[2],
                            alb: c[48..52].try_into().unwrap(),
                            emi: c[52..60].try_into().unwrap(),
                        }
                    })
                    .collect()
            })
            .collect();
        let finished = (0..systems)
            .map(|k| fr["finished"][k].as_bool().unwrap())
            .collect();
        frames.insert(
            key.clone(),
            OracleFrame {
                lights,
                clusters,
                finished,
            },
        );
    }
    Oracle {
        clusters: s["clusters"]
            .as_array()
            .unwrap()
            .iter()
            .map(usizes)
            .collect(),
        ilb_entries: usizes(&s["ilb_entries"]),
        frames,
    }
}

/// The splitmix64 generator of research/2026-11-03/s2h4/portable_rng.py,
/// draw for draw.
#[allow(dead_code)]
pub struct Rng(pub u64);

#[allow(dead_code)]
impl Rng {
    pub fn u64(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        z ^ (z >> 31)
    }

    /// A double in [0, 1) from the top 53 bits.
    pub fn unit(&mut self) -> f64 {
        (self.u64() >> 11) as f64 * (1.0 / (1u64 << 53) as f64)
    }

    pub fn below(&mut self, n: u64) -> u64 {
        self.u64() % n
    }
}

/// The 64-bit FNV-1a hash of [b] as 16 hex digits.
#[allow(dead_code)]
pub fn fnv1a64(b: &[u8]) -> String {
    let mut h: u64 = 0xcbf2_9ce4_8422_2325;
    for &x in b {
        h = (h ^ x as u64).wrapping_mul(0x0000_0100_0000_01b3);
    }
    format!("{h:016x}")
}
