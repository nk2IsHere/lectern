//! mcsm_enlighten: Season 2's Enlighten 3.05 real-time GI as Minecraft2.exe
//! runs it per frame (formats/s2/enlighten.md "The runtime"): the `.enl`
//! loader, the input lighting job (with the directional visibility from the
//! precomputed data), the irradiance solve with its RGBM output, the bounce
//! and the L1 probe solve, and the C ABI the Dart package binds.
//! As middleware maths it is plain IEEE single precision in the exe's
//! operation order, held to the S2 oracle within tolerance, with exact
//! divisions where the exe uses SSE estimates.

#![allow(clippy::needless_range_loop)] // the exe's lane-by-lane order reads clearer with indices

pub mod bounce;
pub mod enl;
pub mod exe_tables;
pub mod ffi;
pub mod input;
pub mod materials;
pub mod probe_mesh;
pub mod probes;
pub mod runtime;
pub mod scene;
pub mod slice;
pub mod solve;
pub mod sse;
pub mod testdata;
pub mod vis;
