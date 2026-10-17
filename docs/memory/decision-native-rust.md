---
name: decision-native-rust
description: Native code is written in Rust (user, 2026-10-16) — new native code, the audio mixer, and our existing C glue ported; vendored third-party C (stock Lua 5.2.3, minimp3, stb_vorbis) stays C, built and wrapped from Rust
type: project
---

User, 2026-10-16: "do native bindings in rust. it will be safer this way." It started with the native audio mixer (the user asked for Rust there first) and became the general rule.

**The rule:**
- **New native code is Rust**: the audio mixer, and anything else that leaves the Dart heap.
- **Our own C is gone** (branch fix-rust, 2026-10-16): `mcsm_audio_out/src/*.c` (jobs, mp3, ogg, decoded-audio cache, streams) became `native/mixer/src/decode/` in the mixer's crate, and `mcsm_lua_native/src/mcsm_luac.c` became the `native/` crate (`mcsm_luac`). The only C left in the repo is vendored.
- **Vendored third-party C stays C**, compiled by the Rust crate's `build.rs` (the `cc` crate) and called through a thin Rust wrapper (`decode/codec.rs`; `mcsm_lua_native/native/src/lib.rs`); the package hooks only run cargo. These libraries exist to give bit-identical results (stock Lua for luac-identical bytecode, the decoders for identical PCM), so they are not rewritten:
  - `packages/mcsm_lua_native/third_party/lua-5.2.3`;
  - `packages/mcsm_audio_out/third_party/minimp3`, `stb`.
- **Platform shells stay native to the platform**: the Flutter Runner's Swift.

**How:**
- Each Rust crate lives in the repo next to its package.
- The package's Dart build hook runs `cargo build --release` for the target and ships the library as a code asset. We write the hook ourselves ([[feedback-own-the-tooling]]).
- **Float determinism:** no fast-math, no FMA contraction (Rust's default), the same op order as the Dart reference, so captures stay byte-identical.
- **Real-time threads:** no allocation or locks; lock-free queues.

**Unsafe code (user, 2026-10-16: "why do we have so much unsafe code in rust?"):** the first mixer had 111 `unsafe` uses in 5,735 lines, a direct port of C-style code (raw shared pointers with hand-written reference counts, `&mut` handed out from `&self`, a hand-written lock-free ring, manual `Send`/`Sync`).
- `unsafe` is allowed only at the FFI edge (the `extern "C"` layer) and in the render-thread allocator, each block with a `// SAFETY:` comment.
- Instead of the rest: owned handles or `Arc` plus atomics, no `&mut` from `&self`, a vetted ring crate (e.g. `rtrb`).
- Checks: clippy `undocumented_unsafe_blocks` as an error, Miri over the crate's unit tests, and the parity tests bit-identical.

**No allocator of our own (user, 2026-10-17: "why are we still rawdogging our own allocator?" … "im not saying we don't need allocation or we must go allocation free, but having so much unsafe code that crashes is exactly what rust was supposed to help with"):** the mixer's hand-written per-thread global allocator around `rlsf` (arena routing, registry, teardown rules) caused both native memory bugs so far (Miri's out-of-bounds read; the feeder-thread free after "Launcher", 7451982 stopgap). Allocation itself is fine, also on the audio thread; unsafe plumbing of ours is not. The plan: delete `alloc.rs` and use a mature allocator as the crate's global allocator (`mimalloc`: per-thread heaps with a lock-free fast path, cross-thread frees handled by design, all our platforms), `basedrop` for big frees off the audio thread, fixed buffers only where natural, `assert_no_alloc` as a diagnostic count rather than a ban, underruns still measured.

**Why:** memory and thread safety on real-time and cross-isolate code, where C bugs are hard to find; portable builds for later platforms ([[decision-desktop-first]]).

Where it stands (fix-rust): the mixer's render code (engine.rs, source.rs, model.rs, dsp.rs) has no `unsafe`; what is left is the `extern "C"` layer (lib.rs, decode/ffi.rs), the C calls (codec.rs, os.rs, device.rs, the Lua crate) and alloc.rs. Shared sources are `Arc`s whose last drop goes to a collector, rings are `crossbeam-queue`'s `ArrayQueue` (many producers, so not `rtrb`), the sounds use `atomic_refcell`. Both crates deny `clippy::undocumented_unsafe_blocks`; `cargo +nightly miri test` runs their unit tests (the Lua and decoder tests that call C are skipped under Miri).

Since fix-port (2026-10-16): the device is `cpal`, the arena `rlsf`, the collector `basedrop` ([[feedback-use-libraries]]), so device.rs has no `unsafe` and alloc.rs keeps only what a global allocator over `rlsf` needs; os.rs's QoS call is macOS-only. Miri runs with `MIRIFLAGS=-Zmiri-tree-borrows` (TLSF doesn't fit Stacked Borrows). CI (`.github/workflows/native.yml`) runs build, tests, clippy and the synthetic parity on macOS, Windows and Linux, and Miri on Linux; `mcsm_cargo` builds every desktop target.

**How to apply:** don't add C or C++ to the project. The toolchain is `~/.cargo/bin` (cargo, rustc, rustup; nightly with the miri component for Miri). macOS: `mcsm_cargo` builds with `-C strip=none` (Xcode 27's strip writes dylibs dyld refuses) and the app's deployment target.
