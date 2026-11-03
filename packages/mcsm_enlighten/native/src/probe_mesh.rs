//! How a probe-lit mesh reads the probe sets (formats/s2/enlighten.md
//! "Probe consumers"): the scene's LightProbeData holds a tetrahedral mesh
//! over the probe positions (the probe sets' probe order); the mesh's sample
//! point is located by walking the tetrahedra from the last one found, and
//! its SH is the four corner probes' SH weighted by the point's barycentric
//! coordinates.

use crate::enl::{f32_at, i32_at, u16_at, u32_at};
use crate::sse::max;

/// One tetrahedron: the 3×3 matrix taking (p − corner 3) to the first
/// three barycentric coordinates, the neighbours across each face (−1
/// outside) and the four corners' probe indices.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Tetra {
    pub m: [f32; 9],
    pub next: [i32; 4],
    pub corner: [u16; 4],
}

/// LightProbeData's TetrahedralMeshData.
pub struct ProbeMesh {
    pub tetras: Vec<Tetra>,
    pub verts: Vec<[f32; 3]>,
}

impl ProbeMesh {
    /// From the serialised TetrahedralMeshData after its block size: u32
    /// version, u32 tetrahedra, u32 vertices, 60 bytes per tetrahedron
    /// (nine floats, four i32 neighbours, four u16 corners), 12 per vertex.
    pub fn from_bytes(b: &[u8]) -> Option<ProbeMesh> {
        let nt = u32_at(b.get(..12)?, 4) as usize;
        let nv = u32_at(b, 8) as usize;
        if b.len() < 12 + 60 * nt + 12 * nv {
            return None;
        }
        let tetras = (0..nt)
            .map(|i| {
                let o = 12 + 60 * i;
                Tetra {
                    m: std::array::from_fn(|k| f32_at(b, o + 4 * k)),
                    next: std::array::from_fn(|k| i32_at(b, o + 36 + 4 * k)),
                    corner: std::array::from_fn(|k| u16_at(b, o + 52 + 2 * k)),
                }
            })
            .collect();
        let vo = 12 + 60 * nt;
        let verts = (0..nv)
            .map(|i| std::array::from_fn(|k| f32_at(b, vo + 12 * i + 4 * k)))
            .collect();
        Some(ProbeMesh { tetras, verts })
    }

    /// The point's barycentric coordinates in tetrahedron `t`.
    fn weights(&self, t: &Tetra, p: [f32; 3]) -> [f32; 4] {
        // Outer cells mark corner 3 with 0xffff or 0xfffe; the exe reads
        // past the positions there, which this treats as the origin.
        let v = self
            .verts
            .get(t.corner[3] as usize)
            .copied()
            .unwrap_or([0.0; 3]);
        let (dx, dy, dz) = (p[0] - v[0], p[1] - v[1], p[2] - v[2]);
        let m = &t.m;
        let b0 = (dy * m[1] + dx * m[0]) + dz * m[2];
        let b1 = (dy * m[4] + dx * m[3]) + dz * m[5];
        let b2 = (dy * m[7] + dx * m[6]) + dz * m[8];
        [b0, b1, b2, ((1.0 - b0) - b1) - b2]
    }

    /// The walk: from `hint` (0 when out of range), step across the face
    /// opposite the most negative coordinate until every coordinate is
    /// non-negative. Returns the tetrahedron and its coordinates; when the
    /// walk leaves the mesh, revisits its last tetrahedron or runs out of
    /// steps, a walk with a hint finds nothing, and one without (hint < 0)
    /// returns the last tetrahedron with its coordinates clamped to ≥ 0 and
    /// divided by their length.
    pub fn locate(&self, p: [f32; 3], hint: i32) -> Option<(usize, [f32; 4])> {
        let n = self.tetras.len() as i32;
        if n <= 0 {
            return None;
        }
        let mut cur = if hint >= 0 && hint < n { hint } else { 0 };
        let mut prev = cur;
        let mut steps = n - 1;
        let mut w;
        loop {
            let t = &self.tetras[cur as usize];
            w = self.weights(t, p);
            if w.iter().all(|&x| x >= 0.0) {
                return Some((cur as usize, w));
            }
            let face = if w[0] < w[1] && w[0] < w[2] && w[0] < w[3] {
                0
            } else if w[1] < w[2] && w[1] < w[3] {
                1
            } else if w[2] < w[3] {
                2
            } else {
                3
            };
            let next = t.next[face];
            steps -= 1;
            if next == prev || steps <= 0 {
                break;
            }
            prev = cur;
            cur = next;
            if next < 0 {
                break;
            }
        }
        if hint >= 0 {
            return None;
        }
        let c = w.map(|x| max(x, 0.0));
        let len = (((c[1] * c[1] + c[0] * c[0]) + c[2] * c[2]) + c[3] * c[3]).sqrt();
        let inv = 1.0 / len;
        Some((prev as usize, c.map(|x| x * inv)))
    }
}

/// A probe-lit mesh's probe lookup as the draw keeps it: the last
/// tetrahedron (−1 before the first), its coordinates and corner indices.
#[derive(Clone, Copy, Debug, PartialEq)]
#[repr(C)]
pub struct ProbeLookup {
    pub tetra: i32,
    pub weights: [f32; 4],
    pub corners: [u32; 4],
    pub count: u32,
}

impl Default for ProbeLookup {
    fn default() -> Self {
        ProbeLookup {
            tetra: -1,
            weights: [0.0; 4],
            corners: [u32::MAX; 4],
            count: 0,
        }
    }
}

impl ProbeLookup {
    /// Locates `p` from the last tetrahedron; on success (a new
    /// tetrahedron or new coordinates) takes the result and returns true.
    pub fn update(&mut self, mesh: &ProbeMesh, p: [f32; 3]) -> bool {
        let Some((t, w)) = mesh.locate(p, self.tetra) else {
            return false;
        };
        if t as i32 == self.tetra && w == self.weights {
            return false;
        }
        let tt = &mesh.tetras[t];
        self.tetra = t as i32;
        self.weights = w;
        self.corners = tt.corner.map(|c| c as u32);
        self.count = 4;
        true
    }
}

/// The interpolation job: Σ over the lookup's probes of max(weight, 0) ×
/// that probe's 12 SH floats, skipping indices past the set's probes.
pub fn probe_sh(sh: &[f32], probes: usize, l: &ProbeLookup) -> [f32; 12] {
    let mut acc = [0f32; 12];
    for k in 0..(l.count as usize).min(4) {
        let w = max(l.weights[k], 0.0);
        let i = l.corners[k] as usize;
        if i >= probes {
            continue;
        }
        for (j, a) in acc.iter_mut().enumerate() {
            *a += w * sh[12 * i + j];
        }
    }
    acc
}
