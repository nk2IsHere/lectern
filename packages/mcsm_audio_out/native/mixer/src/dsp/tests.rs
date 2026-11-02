//! The DSPs' unit tests.

use super::*;

fn run(d: &mut Dsp, seed: u32) -> Vec<f32> {
    let mut x = seed;
    let mut buf: Vec<f32> = (0..256 * 2)
        .map(|_| {
            x = x.wrapping_mul(1664525).wrapping_add(1013904223);
            (x >> 8) as f32 / (1u32 << 24) as f32 - 0.5
        })
        .collect();
    d.process(&mut buf, 256, false, None);
    buf
}

/// A reset DSP (a recycled nested event's) runs as a new one.
#[test]
fn reset_is_new() {
    static TAPS: [f64; 64] = [0.0; 64];
    let taps: &'static [f64] = &TAPS;
    for kind in [
        LOWPASS, HIGHPASS, ECHO, FLANGE, DISTORTION, PARAMEQ, LIMITER, COMPRESSOR, TREMOLO, PAN,
        THREEEQ, CHORUS,
    ] {
        let mut fresh = Dsp::new(kind, taps, 48000).unwrap();
        fresh.set(0, fresh.p[0] * 0.5);
        let a = run(&mut fresh, 1);
        let mut used = Dsp::new(kind, taps, 48000).unwrap();
        used.set(0, used.p[0] * 0.25);
        run(&mut used, 7);
        run(&mut used, 9);
        used.reset();
        used.set(0, used.p[0] * 0.5);
        assert_eq!(a, run(&mut used, 1), "kind {kind}");
    }
}

/// An echo grows within the room it was built with and refuses more.
#[test]
fn echo_grows_within_its_room() {
    let mut d = Dsp::new(ECHO, &[], 48 * 1000).unwrap();
    assert!(!d.take_refused());
    let State::Echo { line, .. } = &d.st else {
        unreachable!()
    };
    let (p, cap) = (line.b.as_ptr(), line.b.capacity());
    d.set(0, 1000.0);
    assert!(!d.take_refused());
    d.set(0, 2000.0);
    assert!(d.take_refused());
    let State::Echo { line, d: delay, .. } = &d.st else {
        unreachable!()
    };
    assert_eq!(
        (line.b.as_ptr(), line.b.capacity(), line.b.len(), *delay),
        (p, cap, (48000 + 2) * 2, 48000)
    );
    // A short room still plays (the longest delay it holds).
    let mut short = Dsp::new(ECHO, &[], 100).unwrap();
    assert!(short.take_refused());
    run(&mut short, 3);
}

#[test]
fn keys_hold_one_buffer_each() {
    let mut k = Keys::with(2, 8);
    let a = k.alloc(&[1.0; 8]).unwrap();
    k.slot[0] = Some(a);
    let b = k.alloc(&[2.0; 8]).unwrap();
    assert_ne!(a, b);
    k.slot[1] = Some(b);
    assert!(k.alloc(&[3.0; 8]).is_none());
    k.slot[0] = None;
    assert_eq!(k.alloc(&[4.0; 4]), Some(a));
    assert!(k.alloc(&[5.0; 9]).is_none());
}
