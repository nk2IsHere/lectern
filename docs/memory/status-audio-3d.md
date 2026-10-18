---
name: status-audio-3d
description: 3D audio is modelled — Telltale's listener/emitter positions (bridge) and FMOD 1.06's auto-distance parameters, 3D rolloff/extent/panning for mono and stereo sources (both mixers, bit-identical); checked against the oracle
type: project
---

As of 2026-10-16 on branch `fix-3d` (agent audio3d).

- **Telltale side** (`AudioBridge._updateListener`, `_spatial`; traced, docs/formats/audio.md "3D"): the listener is the camera, or the listener interface's `Sound Listener - Listener Agent` (town fair: Jesse), or the camera's `Audio Listener Override`; a player origin (`Sound Listener - Player Origin`) would move sounds to its distance along the camera's direction unless the event has `IgnorePlayerOrigin`. A channel sounds at its record's agent: the chore agent (chore sounds, voices) or the emitter agent; music/ambience at the world origin. GameApp.exe sends event attributes with zero forward/up.
- **FMOD side** (`Spatial`, `Pan`, `EventInstance.setSpatial`; Rust `spatial.rs`; docs/formats/fmod-bank.md "3D events"): auto-distance parameters = distance clamped to range; PAN in surround mode with 3D blend: rolloffs (0x100fb120), auto/user extent (0x100eda40), mono law s = sin(dir)·sinc(extent/2), stereo image (0x100fcea0) with rotation 0. FMOD's listener frame has x = forward × up: a source to the listener's +x plays left.
- **Command:** `SetSpatial(id, azimuth, distance)` (native op 12), sent when it changes; the bridge computes the relative position, the engine applies it (nested events inherit it).
- **Verified:** smolder (mono) 165 Studio positions within 0.0004 in gain; chicken (stereo) within 0.001; low-level pan 42 + 24 cases; auto Distance readback; Dart/Rust parity identical (spatial session, full Ep101 session); D1 sends no SetSpatial (unchanged).
- **Cone angle (fix-fmod2, 2026-10-18):** the bridge sends the angle between FMOD's default +z forward (GameApp.exe's zero forward) and the event's direction to the listener as `SetSpatial`'s third value; type 2 parameters take it (oracle: `SFX_furnaceFire_3D`).
- **Open:** blends between 0 and 1, discrete stereo mode in 3D, the emitter record's agent field not traced (inferred), listener glide's rotation blend inferred; `MCSM_AUDIO_3D=off` in the player plays events at FMOD's defaults (A/B).

**How to apply:** a change to `Spatial`/`Pan` must be ported to `spatial.rs`/`dsp.rs` in the same float order (parity test). Positions come from `rt.world.worldOf` (Telltale frame) — never the render's mirrored frame.

Related: [[status-sp3d]], [[status-native-mixer]].
