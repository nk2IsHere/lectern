//! The few SSE instruction semantics kept because they change results
//! visibly (NaN/±0 order of MAXPS/MINPS, CVTPS2DQ's rounding, the pack
//! saturation). Arithmetic itself is plain IEEE single precision with no
//! fused multiply-adds: middleware maths is held to the oracle within
//! tolerance, so the exe's approximate reciprocals and denormal flushing are
//! not emulated.

use wide::{f32x4, i32x4, CmpGe, CmpGt, CmpLt};

/// MAXPS lane: `a > b ? a : b`.
#[inline(always)]
pub fn max(a: f32, b: f32) -> f32 {
    if a > b {
        a
    } else {
        b
    }
}

/// MINPS lane: `a < b ? a : b`.
#[inline(always)]
pub fn min(a: f32, b: f32) -> f32 {
    if a < b {
        a
    } else {
        b
    }
}

/// CVTPS2DQ lane (nearest even; NaN or out of range → i32::MIN).
#[inline(always)]
pub fn cvtps2dq(x: f32) -> i32 {
    let r = x.round_ties_even();
    if !(-2147483648.0..2147483648.0).contains(&r) {
        i32::MIN
    } else {
        r as i32
    }
}

/// CVTTSS2SI with a 64-bit destination (toward zero; NaN or out of range
/// → i64::MIN).
#[inline(always)]
pub fn cvttss2si64(x: f32) -> i64 {
    if !(-9.223_372e18..9.223_372e18).contains(&x) {
        i64::MIN
    } else {
        x as i64
    }
}

/// PACKSSDW then PACKUSWB of one lane.
#[inline(always)]
pub fn sat_u8(i: i32) -> u8 {
    i.clamp(-32768, 32767).clamp(0, 255) as u8
}

// Vector constants are `const` values: `splat` of a constant may become a
// memset_pattern16 call on Apple targets, which costs more than the maths.

/// MAXPS on four lanes (`a > b ? a : b`, unlike `f32x4::max` for NaN and ±0).
#[inline(always)]
pub fn max4(a: f32x4, b: f32x4) -> f32x4 {
    a.cmp_gt(b).blend(a, b)
}

/// CVTPS2DQ on four lanes: nearest even; NaN or out of range → i32::MIN.
#[inline(always)]
pub fn cvtps2dq4(x: f32x4) -> i32x4 {
    const LO: f32x4 = f32x4::new([-2147483648.0; 4]);
    const HI: f32x4 = f32x4::new([2147483648.0; 4]);
    let r = x.round();
    let ok = r.cmp_ge(LO) & r.cmp_lt(HI);
    ok.blend(r, LO).trunc_int()
}

/// PACKSSDW then PACKUSWB of four lanes.
#[inline(always)]
pub fn sat_u8x4(i: i32x4) -> [u8; 4] {
    const ZERO: i32x4 = i32x4::new([0; 4]);
    const MAX: i32x4 = i32x4::new([255; 4]);
    i.max(ZERO).min(MAX).to_array().map(|x| x as u8)
}

#[cfg(test)]
mod tests {
    use super::*;

    // Safe SIMD maths, no unsafe of ours to check; Miri can't run the
    // vector rounding intrinsic it uses on every target.
    #[test]
    #[cfg_attr(miri, ignore)]
    fn lanes_match_scalars() {
        let xs = [
            0.0,
            -0.0,
            2.5,
            -1.5,
            3.5,
            1e10,
            -1e10,
            2147483520.0,
            f32::NAN,
            f32::INFINITY,
            f32::NEG_INFINITY,
            0.49999997,
            255.5,
            -3e9,
        ];
        // black_box: constant folding of the scalar reference is not what
        // the solve runs
        let xs = std::hint::black_box(xs);
        for a in xs {
            for b in xs {
                let v = max4(f32x4::splat(a), f32x4::splat(b)).to_array()[0];
                assert_eq!(v.to_bits(), max(a, b).to_bits(), "max({a}, {b})");
            }
            assert_eq!(cvtps2dq4(f32x4::splat(a)).to_array()[0], cvtps2dq(a), "{a}");
            let i = cvtps2dq(a);
            assert_eq!(sat_u8x4(i32x4::splat(i))[0], sat_u8(i));
        }
    }

    #[test]
    fn semantics() {
        assert_eq!(max(0.0, -0.0).to_bits(), 0x8000_0000);
        assert!(max(0.0, f32::NAN).is_nan());
        assert_eq!(cvtps2dq(2.5), 2);
        assert_eq!(cvtps2dq(-1.5), -2);
        assert_eq!(cvtps2dq(f32::NAN), i32::MIN);
        assert_eq!(sat_u8(300), 255);
        assert_eq!(sat_u8(i32::MIN), 0);
    }
}
