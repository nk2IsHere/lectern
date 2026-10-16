---
name: decision-native-rust
description: Native code is written in Rust (user, 2026-10-16) — new native code, the audio mixer, and our existing C glue ported; vendored third-party C (stock Lua 5.2.3, minimp3, stb_vorbis) stays C, built and wrapped from Rust
type: project
---

User, 2026-10-16: "do native bindings in rust. it will be safer this way." It started with the native audio mixer (the user asked for Rust there first) and became the general rule.

**The rule:**
- **New native code is Rust**: the audio mixer, and anything else that leaves the Dart heap.
- **Our existing C is ported to Rust** when it's next touched, or as its own task:
  - `packages/mcsm_audio_out/src`: `mcsm_jobs.c`, `mcsm_mp3.c`, `mcsm_ogg.c`, `mcsm_pcm_cache.c`, `mcsm_stream.c` (~890 lines);
  - `packages/mcsm_lua_native/src/mcsm_luac.c` (74 lines of glue).
- **Vendored third-party C stays C**, compiled from the Rust crate (the `cc` crate) or the package's hook, and called through a thin Rust wrapper. These libraries exist to give bit-identical results (stock Lua for luac-identical bytecode, the decoders for identical PCM), so they are not rewritten:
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

**Why:** memory and thread safety on real-time and cross-isolate code, where C bugs are hard to find; portable builds for later platforms ([[decision-desktop-first]]).

**How to apply:** don't add new C or C++ to the project; port the C listed above when it's next changed. The toolchain is `~/.cargo/bin` (cargo, rustc, rustup).
