//! The few SSE instruction semantics the port keeps because they change
//! results visibly (NaN/±0 order of MAXPS/MINPS, CVTPS2DQ's rounding, the
//! pack saturation). Arithmetic itself is plain IEEE single precision with
//! no fused multiply-adds (docs/memory/feedback-middleware-math.md): the
//! exe's approximate reciprocals and denormal flushing are not emulated.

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
    if r.is_nan() || r >= 2147483648.0 || r < -2147483648.0 {
        i32::MIN
    } else {
        r as i32
    }
}

/// CVTTSS2SI with a 64-bit destination (toward zero; NaN or out of range
/// → i64::MIN).
#[inline(always)]
pub fn cvttss2si64(x: f32) -> i64 {
    if x.is_nan() || x >= 9.223_372e18 || x < -9.223_372e18 {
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

#[cfg(test)]
mod tests {
    use super::*;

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
