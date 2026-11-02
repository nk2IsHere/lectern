//! mcsm_enlighten: Season 2's Enlighten 3.05 real-time GI as Minecraft2.exe
//! runs it per frame (docs/formats/enlighten.md "The runtime in
//! Minecraft2.exe"; design docs/superpowers/specs/2026-11-02-s2h-enlighten-design.md):
//! the `.enl` loader, the input lighting job (with the directional
//! visibility from the precomputed data), the irradiance solve with its RGBM
//! output, the bounce and the L1 probe solve, and the C ABI the Dart package
//! binds. Plain IEEE single-precision maths in the
//! exe's operation order, matched to the S2 oracle within tolerance
//! (docs/memory/feedback-middleware-math.md).

#![allow(clippy::needless_range_loop)] // the exe's lane-by-lane order reads clearer with indices

pub mod enl;
pub mod sse;
pub mod solve;
pub mod testdata;
pub mod bounce;
pub mod input;
pub mod scene;
pub mod ffi;
pub mod probes;
pub mod vis;
