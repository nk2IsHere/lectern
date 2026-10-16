//! Dart's double semantics where they differ from Rust's (the Dart VM's
//! `pow` fast paths, `clamp`, `min`/`max`, `%`), so the mixer computes the
//! same bits as mcsm_audio's Dart code. Rust never fuses multiply-adds and
//! has no fast-math; `exp`, `ln`, `sin`, `cos` and `powf` call the system
//! libm, as the Dart VM does.

pub const RATE: i64 = 48000;
pub const RATE_F: f64 = 48000.0;
/// math.sqrt1_2 (Dart's constants are the same doubles as Rust's).
pub const UPMIX: f64 = std::f64::consts::FRAC_1_SQRT_2;
pub const LN10: f64 = std::f64::consts::LN_10;
pub const PI: f64 = std::f64::consts::PI;
pub const SQRT2: f64 = std::f64::consts::SQRT_2;

/// The Dart VM's double pow: its inlined fast paths, then libm's pow.
#[inline]
pub fn dpow(b: f64, e: f64) -> f64 {
    if e == 0.0 {
        return 1.0;
    }
    if !e.is_nan() {
        if e == 1.0 {
            return b;
        }
        if e == 2.0 {
            return b * b;
        }
        if e == 3.0 {
            return b * b * b;
        }
    }
    if b.is_nan() {
        return f64::NAN;
    }
    if b == 1.0 {
        return 1.0;
    }
    if e.is_nan() {
        return f64::NAN;
    }
    if b != f64::NEG_INFINITY && e == 0.5 {
        if b == 0.0 {
            return 0.0;
        }
        return b.sqrt();
    }
    b.powf(e)
}

/// double.compareTo.
#[inline]
pub fn dcompare(a: f64, b: f64) -> i32 {
    if a < b {
        return -1;
    }
    if a > b {
        return 1;
    }
    if a == b {
        if a == 0.0 {
            let (an, bn) = (a.is_sign_negative(), b.is_sign_negative());
            if an != bn {
                return if an { -1 } else { 1 };
            }
        }
        return 0;
    }
    if a.is_nan() {
        return if b.is_nan() { 0 } else { 1 };
    }
    -1
}

/// num.clamp on a double.
#[inline]
pub fn dclamp(x: f64, lo: f64, hi: f64) -> f64 {
    if lo.is_nan() {
        return lo;
    }
    if x < lo {
        return lo;
    }
    if dcompare(x, hi) > 0 {
        return hi;
    }
    x
}

/// dart:math max.
#[inline]
pub fn dmax(a: f64, b: f64) -> f64 {
    if a > b {
        return a;
    }
    if a < b {
        return b;
    }
    if a == 0.0 && b == 0.0 {
        return if a.is_sign_negative() { b } else { a };
    }
    if b.is_nan() {
        return b;
    }
    a
}

/// dart:math min.
#[inline]
pub fn dmin(a: f64, b: f64) -> f64 {
    if a > b {
        return b;
    }
    if a < b {
        return a;
    }
    if a == 0.0 && b == 0.0 {
        return if a.is_sign_negative() { a } else { b };
    }
    if b.is_nan() {
        return b;
    }
    a
}

/// double % double (the VM's DartModulo).
#[inline]
pub fn dmod(a: f64, b: f64) -> f64 {
    let mut r = a % b;
    if r == 0.0 {
        return 0.0;
    }
    if r < 0.0 {
        r = if b < 0.0 { r - b } else { r + b };
    }
    r
}

/// int % int (Euclidean, as Dart's).
#[inline]
pub fn imod(a: i64, b: i64) -> i64 {
    let r = a % b;
    if r < 0 {
        r + b.abs()
    } else {
        r
    }
}

#[inline]
pub fn dround(x: f64) -> i64 {
    x.round() as i64
}
#[inline]
pub fn dfloor(x: f64) -> i64 {
    x.floor() as i64
}
#[inline]
pub fn dceil(x: f64) -> i64 {
    x.ceil() as i64
}

/// dbGain / dbToGain: −80 dB and below is silence.
#[inline]
pub fn db_gain(db: f64) -> f64 {
    if db <= -80.0 {
        0.0
    } else {
        dpow(10.0, db / 20.0)
    }
}

/// onePole(ms).
#[inline]
pub fn one_pole(ms: f64) -> f64 {
    if ms <= 0.0 {
        1.0
    } else {
        1.0 - (-1.0 / (ms * 1e-3 * RATE_F)).exp()
    }
}

/// A value the optimizer can't see, so a libm call on a constant runs at run
/// time (as Dart's does) rather than being folded at compile time.
#[inline]
pub fn opaque(x: f64) -> f64 {
    std::hint::black_box(x)
}
