//! A system's dynamic materials (formats/s2/enlighten.md "DynamicMaterials"): the
//! dynamic material workspace the SDK keeps per ClusterAlbedo data, the
//! material changes the game queues on the scene (albedo, emissive,
//! transparency per mesh instance and material), and the three per-cluster
//! buffers the input job's bounce add reads. RenderEnlightenSystem marks
//! every material dynamic and gives it the defaults; a queued change then
//! updates the buffers incrementally in the next input job, so the bytes
//! carry the history of changes as the exe's do.

mod build;
mod guids;

pub use build::{f32_to_half, half_to_f32};
pub use guids::MaterialGuids;

use crate::enl::{u16_at, u32_at, u64_at, ClusterAlbedo};

/// What a queued change sets (the 0x30-byte EnlightenCommand's kind).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(u32)]
pub enum MaterialKind {
    Albedo = 0,
    Emissive = 1,
    Transparency = 2,
}

impl MaterialKind {
    pub fn from_u32(k: u32) -> Option<MaterialKind> {
        Some(match k {
            0 => MaterialKind::Albedo,
            1 => MaterialKind::Emissive,
            2 => MaterialKind::Transparency,
            _ => return None,
        })
    }
}

/// A queued change: the mesh agent's instance id (its name's Symbol), the
/// material's id (the mesh material's resource Symbol) and the value
/// (colour × intensity with w = 1, or the transparency in lane 0).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct MaterialChange {
    pub kind: MaterialKind,
    pub instance: u64,
    pub material: u64,
    pub value: [f32; 4],
}

/// The default albedo, 0.75 per channel through the game's colour
/// conversion (0.75^2.2), with w = 0 [ORACLE2 adv_rivalTown].
pub const DEFAULT_ALBEDO: f32 = f32::from_bits(0x3f07_f2d7);

#[derive(Clone, Copy, Debug, Default, PartialEq)]
struct Entry4 {
    cur: [f32; 4],
    prev: [f32; 4],
    dynamic: bool,
}

#[derive(Clone, Copy, Debug, Default, PartialEq)]
struct Entry1 {
    cur: f32,
    prev: f32,
    dynamic: bool,
}

/// One system's dynamic material workspace and its output buffers.
#[derive(Clone, Debug, PartialEq)]
pub struct DynamicMaterials {
    albedo_e: Vec<Entry4>,
    emissive_e: Vec<Entry4>,
    trans_e: Vec<Entry1>,
    /// Per buffer: bit 0 an incremental update is due, bit 1 a full build.
    flags: [u32; 3],
    /// Per cluster: albedo RGBA8 (RGB the square root of the linear colour),
    /// emissive 4 × IEEE half, transparency u8.
    pub albedo: Vec<u8>,
    pub emissive: Vec<u8>,
    pub transparency: Vec<u8>,
}

/// ClusterMaterials: +4 the entry count, +8 the clusters, +0x10 the offset
/// of each entry's u64 id, +0x14 of each cluster's u16 entry count, +0x18
/// of the clusters' (u16 weight, u16 entry) pairs.
pub(crate) struct ClusterMaterials<'a> {
    pub d: &'a [u8],
}

impl<'a> ClusterMaterials<'a> {
    pub fn entries(&self) -> usize {
        u32_at(self.d, 4) as usize
    }
    pub fn clusters(&self) -> usize {
        u32_at(self.d, 8) as usize
    }
    pub fn id(&self, e: usize) -> u64 {
        u64_at(self.d, u32_at(self.d, 0x10) as usize + 8 * e)
    }
    /// Each cluster's pairs, in order.
    pub fn for_each_cluster(
        &self,
        mut f: impl FnMut(usize, &mut dyn Iterator<Item = (u16, usize)>),
    ) {
        let counts = u32_at(self.d, 0x14) as usize;
        let mut p = u32_at(self.d, 0x18) as usize;
        for c in 0..self.clusters() {
            let n = u16_at(self.d, counts + 2 * c) as usize;
            let d = self.d;
            let mut it = (0..n).map(|k| {
                let o = p + 4 * k;
                (u16_at(d, o), u16_at(d, o + 2) as usize)
            });
            f(c, &mut it);
            p += 4 * n;
        }
    }
}

impl DynamicMaterials {
    /// The workspace as RenderEnlightenSystem leaves it: every material
    /// dynamic, albedo DEFAULT_ALBEDO with w = 0, emissive 0, transparency
    /// 1, and the three buffers built from them.
    pub fn new(cawm: &ClusterAlbedo) -> DynamicMaterials {
        let cm = ClusterMaterials {
            d: cawm.materials(),
        };
        let (e, c) = (cm.entries(), cm.clusters());
        let mut m = DynamicMaterials {
            albedo_e: vec![Entry4::default(); e],
            emissive_e: vec![Entry4::default(); e],
            trans_e: vec![Entry1::default(); e],
            flags: [2, 2, 2],
            albedo: vec![0; 4 * c],
            emissive: vec![0; 8 * c],
            transparency: vec![0; c],
        };
        for i in 0..e {
            m.albedo_e[i].dynamic = true;
            m.emissive_e[i].dynamic = true;
            m.trans_e[i].dynamic = true;
        }
        let all = |_: usize| true;
        let a = DEFAULT_ALBEDO;
        m.set(MaterialKind::Albedo, [a, a, a, 0.0], &all, e);
        m.set(MaterialKind::Emissive, [0.0; 4], &all, e);
        m.set(MaterialKind::Transparency, [1.0, 0.0, 0.0, 0.0], &all, e);
        m.build_all(&cm);
        m
    }

    /// Queues nothing: applies one change now (the input job applies its
    /// queue before its updates). An instance or material the system's
    /// MaterialGuids don't hold changes nothing.
    pub fn apply(&mut self, cawm: &ClusterAlbedo, ch: &MaterialChange) {
        let cm = ClusterMaterials {
            d: cawm.materials(),
        };
        let ids = MaterialGuids { d: cawm.guids() }.ids(ch.instance, ch.material);
        if ids.is_empty() {
            return;
        }
        let hit = |e: usize| ids.contains(&cm.id(e));
        self.set(ch.kind, ch.value, &hit, cm.entries());
    }

    /// The setters (SetMaterialAlbedoColour and its two siblings): clamp,
    /// store, and mark the buffer due when the value moved.
    fn set(&mut self, kind: MaterialKind, v: [f32; 4], hit: &dyn Fn(usize) -> bool, n: usize) {
        use crate::sse::{max, min};
        for e in (0..n).filter(|&e| hit(e)) {
            let (changed, dynamic) = match kind {
                MaterialKind::Albedo | MaterialKind::Emissive => {
                    let (ent, hi) = if kind == MaterialKind::Albedo {
                        (&mut self.albedo_e[e], 1.0)
                    } else {
                        (&mut self.emissive_e[e], 65504.0)
                    };
                    let new = v.map(|x| max(min(x, hi), 0.0));
                    let old = std::mem::replace(&mut ent.cur, new);
                    // CMPLTPS: a NaN difference counts as moved.
                    let moved = (0..4).any(|i| {
                        let d = (old[i] - new[i]).abs();
                        d >= 0.001 || d.is_nan()
                    });
                    (moved, ent.dynamic)
                }
                MaterialKind::Transparency => {
                    let ent = &mut self.trans_e[e];
                    let mut t = v[0];
                    if t >= 1.0 {
                        t = 1.0;
                    }
                    if t < 0.0 || t.is_nan() {
                        t = 0.0;
                    }
                    let old = std::mem::replace(&mut ent.cur, t);
                    ((old - t).abs() > f32::EPSILON, ent.dynamic)
                }
            };
            if changed {
                self.flags[kind as usize] |= if dynamic { 1 } else { 2 };
            }
        }
    }

    /// The input job's updates: each buffer with an incremental update due
    /// (and no full build pending) is brought up to date.
    pub fn update(&mut self, cawm: &ClusterAlbedo) {
        let cm = ClusterMaterials {
            d: cawm.materials(),
        };
        for k in 0..3 {
            if self.flags[k] & 1 != 0 && self.flags[k] & 2 == 0 {
                self.update_incremental(&cm, k);
            }
        }
    }

    /// Whether any change is waiting for the next update.
    pub fn pending(&self) -> bool {
        self.flags.iter().any(|f| f & 1 != 0)
    }

    /// The state as bytes (entries, flags, buffers) for snapshots.
    pub fn save(&self, out: &mut Vec<u8>) {
        let f = |out: &mut Vec<u8>, x: f32| out.extend_from_slice(&x.to_bits().to_le_bytes());
        out.extend_from_slice(&(self.albedo_e.len() as u32).to_le_bytes());
        for es in [&self.albedo_e, &self.emissive_e] {
            for e in es.iter() {
                e.cur.iter().chain(&e.prev).for_each(|&x| f(out, x));
                out.push(e.dynamic as u8);
            }
        }
        for e in &self.trans_e {
            f(out, e.cur);
            f(out, e.prev);
            out.push(e.dynamic as u8);
        }
        self.flags
            .iter()
            .for_each(|x| out.extend_from_slice(&x.to_le_bytes()));
        for b in [&self.albedo, &self.emissive, &self.transparency] {
            out.extend_from_slice(b);
        }
    }

    /// Restores `save`'s bytes into a workspace of the same system; returns
    /// the bytes read, or None when they don't fit.
    pub fn load(&mut self, b: &[u8]) -> Option<usize> {
        let mut r = Reader { b, p: 0 };
        if r.u32()? as usize != self.albedo_e.len() {
            return None;
        }
        for es in [&mut self.albedo_e, &mut self.emissive_e] {
            for e in es.iter_mut() {
                for i in 0..8 {
                    let x = r.f32()?;
                    if i < 4 {
                        e.cur[i] = x;
                    } else {
                        e.prev[i - 4] = x;
                    }
                }
                e.dynamic = r.u8()? != 0;
            }
        }
        for e in self.trans_e.iter_mut() {
            e.cur = r.f32()?;
            e.prev = r.f32()?;
            e.dynamic = r.u8()? != 0;
        }
        for f in self.flags.iter_mut() {
            *f = r.u32()?;
        }
        for buf in [&mut self.albedo, &mut self.emissive, &mut self.transparency] {
            let n = buf.len();
            buf.copy_from_slice(r.take(n)?);
        }
        Some(r.p)
    }
}

struct Reader<'a> {
    b: &'a [u8],
    p: usize,
}

impl<'a> Reader<'a> {
    fn take(&mut self, n: usize) -> Option<&'a [u8]> {
        let s = self.b.get(self.p..self.p + n)?;
        self.p += n;
        Some(s)
    }
    fn u8(&mut self) -> Option<u8> {
        Some(self.take(1)?[0])
    }
    fn u32(&mut self) -> Option<u32> {
        Some(u32_at(self.take(4)?, 0))
    }
    fn f32(&mut self) -> Option<f32> {
        Some(f32::from_bits(self.u32()?))
    }
}
