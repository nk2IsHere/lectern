//! The material buffers built from the workspace (formats/s2/enlighten.md
//! "DynamicMaterials"): per cluster, its entries' values weighted by their u16
//! coverage and divided by the summed weight. A full build sums every
//! entry; an incremental update takes the cluster's current bytes, removes
//! the dynamic entries' previous share and adds their new one, so the
//! buffer keeps the rounding of every earlier step.

use super::{ClusterMaterials, DynamicMaterials, Entry4};
use crate::sse::{max, min};

const INV_255: f32 = f32::from_bits(0x3b80_8081);
const HALF_MAX: f32 = 65504.0;

/// The SDK's float → half: round half up on the dropped mantissa bits,
/// denormals from |v| × 2^40, overflow to infinity.
pub fn f32_to_half(v: f32) -> u16 {
    let bits = v.to_bits();
    let s = bits & 0x8000_0000;
    let x = (bits & 0x7fff_ffff)
        .wrapping_add(0x1000)
        .wrapping_sub(0x3800_0000) as i32;
    let normal = if 0x0f80_0000 > x {
        (x as u32) << 3
    } else {
        0x7c00_0000
    };
    let r = if 0x0080_0000 > x {
        let t = f32::from_bits(bits & 0x7fff_ffff) * f32::from_bits(0x5380_0000);
        let t = if t < 2147483648.0 { t as i32 } else { i32::MIN };
        t.wrapping_add(0x8000) as u32
    } else {
        normal
    };
    ((r | s) >> 16) as u16
}

/// Half → float, exactly.
pub fn half_to_f32(h: u16) -> f32 {
    let s = ((h >> 15) as u32) << 31;
    let e = ((h >> 10) & 0x1f) as u32;
    let m = (h & 0x3ff) as u32;
    match e {
        0 if m == 0 => f32::from_bits(s),
        0 => {
            let v = m as f32 * f32::from_bits(0x3380_0000); // 2^-24
            if s != 0 {
                -v
            } else {
                v
            }
        }
        31 => f32::from_bits(s | 0x7f80_0000 | (m << 13)),
        _ => f32::from_bits(s | ((e + 112) << 23) | (m << 13)),
    }
}

/// The summed weight as the SDK takes it: a u16 sum, at least 1.
fn inv_weight(w: u16) -> f32 {
    let wf = w as f32;
    let wf = if wf > 1.0 { wf } else { 1.0 };
    1.0 / wf
}

fn add4(a: &mut [f32; 4], w: f32, v: &[f32; 4]) {
    for i in 0..4 {
        a[i] += w * v[i];
    }
}

/// RGBA8 from linear albedo: RGB square-rooted, alpha linear.
fn albedo_bytes(r: [f32; 4], out: &mut [u8]) {
    for i in 0..4 {
        let v = if i < 3 { r[i].sqrt() } else { r[i] };
        let v = min(v * 255.0 + 0.5, 255.0);
        out[i] = v as i32 as u8;
    }
}

fn trans_byte(t: f32) -> u8 {
    let mut v = t * 255.0;
    if v >= 255.0 {
        v = 255.0;
    } else if v < 0.0 || v.is_nan() {
        v = 0.0;
    }
    (v + 0.5) as i32 as u8
}

impl DynamicMaterials {
    /// The three full builds, then each dynamic entry's previous value is
    /// its current one and nothing is due.
    pub(super) fn build_all(&mut self, cm: &ClusterMaterials) {
        let (ae, ee, te) = (&self.albedo_e, &self.emissive_e, &self.trans_e);
        let (alb, emi, tra) = (&mut self.albedo, &mut self.emissive, &mut self.transparency);
        cm.for_each_cluster(|c, pairs| {
            let (mut a_dyn, mut a_st, mut e_dyn, mut e_st) =
                ([0f32; 4], [0f32; 4], [0f32; 4], [0f32; 4]);
            let (mut t_dyn, mut t_st) = (0f32, 0f32);
            let mut w = 0u16;
            for (wt, e) in pairs {
                let wf = wt as f32;
                if ae[e].dynamic {
                    add4(&mut a_dyn, wf, &ae[e].cur);
                } else {
                    add4(&mut a_st, wf, &ae[e].cur);
                }
                if ee[e].dynamic {
                    add4(&mut e_dyn, wf, &ee[e].cur);
                } else {
                    add4(&mut e_st, wf, &ee[e].cur);
                }
                if te[e].dynamic {
                    t_dyn += wf * te[e].cur;
                } else {
                    t_st += wf * te[e].cur;
                }
                w = w.wrapping_add(wt);
            }
            let inv = inv_weight(w);
            let a: [f32; 4] =
                std::array::from_fn(|i| max(max((a_st[i] + a_dyn[i]) * inv, 0.0), 0.0));
            albedo_bytes(a, &mut alb[4 * c..4 * c + 4]);
            for i in 0..4 {
                let v = max(min(max((e_st[i] + e_dyn[i]) * inv, 0.0), HALF_MAX), 0.0);
                emi[8 * c + 2 * i..8 * c + 2 * i + 2]
                    .copy_from_slice(&f32_to_half(v).to_le_bytes());
            }
            tra[c] = trans_byte(max((t_st + t_dyn) * inv, 0.0));
        });
        for es in [&mut self.albedo_e, &mut self.emissive_e] {
            es.iter_mut()
                .filter(|e| e.dynamic)
                .for_each(|e| e.prev = e.cur);
        }
        self.trans_e
            .iter_mut()
            .filter(|e| e.dynamic)
            .for_each(|e| e.prev = e.cur);
        self.flags = [0; 3];
    }

    /// Buffer `k`'s incremental update (0 albedo, 1 emissive, 2
    /// transparency).
    pub(super) fn update_incremental(&mut self, cm: &ClusterMaterials, k: usize) {
        match k {
            0 | 1 => {
                let es: &[Entry4] = if k == 0 {
                    &self.albedo_e
                } else {
                    &self.emissive_e
                };
                let buf = if k == 0 {
                    &mut self.albedo
                } else {
                    &mut self.emissive
                };
                cm.for_each_cluster(|c, pairs| {
                    let (mut new, mut old) = ([0f32; 4], [0f32; 4]);
                    let mut w = 0u16;
                    for (wt, e) in pairs {
                        if es[e].dynamic {
                            add4(&mut new, wt as f32, &es[e].cur);
                            add4(&mut old, wt as f32, &es[e].prev);
                        }
                        w = w.wrapping_add(wt);
                    }
                    let inv = inv_weight(w);
                    if k == 0 {
                        let b = &mut buf[4 * c..4 * c + 4];
                        let r: [f32; 4] = std::array::from_fn(|i| {
                            let a = b[i] as f32 * INV_255;
                            let base = if i < 3 { a * a } else { a };
                            max(
                                (base - max(old[i] * inv, 0.0)) + max(new[i] * inv, 0.0),
                                0.0,
                            )
                        });
                        albedo_bytes(r, b);
                    } else {
                        let b = &mut buf[8 * c..8 * c + 8];
                        for i in 0..4 {
                            let h = half_to_f32(u16::from_le_bytes([b[2 * i], b[2 * i + 1]]));
                            let r = (h - max(old[i] * inv, 0.0)) + max(new[i] * inv, 0.0);
                            let r = max(min(r, HALF_MAX), 0.0);
                            b[2 * i..2 * i + 2].copy_from_slice(&f32_to_half(r).to_le_bytes());
                        }
                    }
                });
                let es = if k == 0 {
                    &mut self.albedo_e
                } else {
                    &mut self.emissive_e
                };
                es.iter_mut()
                    .filter(|e| e.dynamic)
                    .for_each(|e| e.prev = e.cur);
            }
            _ => {
                let (es, buf) = (&self.trans_e, &mut self.transparency);
                cm.for_each_cluster(|c, pairs| {
                    let (mut cur, mut prev) = (0f32, 0f32);
                    let mut w = 0u16;
                    for (wt, e) in pairs {
                        if es[e].dynamic {
                            prev += wt as f32 * es[e].prev;
                            cur += wt as f32 * es[e].cur;
                        }
                        w = w.wrapping_add(wt);
                    }
                    let inv = inv_weight(w);
                    let a = buf[c] as f32 * INV_255;
                    buf[c] = trans_byte((a - max(inv * prev, 0.0)) + max(inv * cur, 0.0));
                });
                self.trans_e
                    .iter_mut()
                    .filter(|e| e.dynamic)
                    .for_each(|e| e.prev = e.cur);
            }
        }
        self.flags[k] &= !1;
    }
}
