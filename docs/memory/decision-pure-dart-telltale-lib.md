---
name: decision-pure-dart-telltale-lib
description: Sub-project 1 (unpacker + catalog) is a pure-Dart `telltale` library plus CLI, with no Flutter or native dependency
type: project
---

Decided 2026-10-09: the reader for Telltale data is a pure-Dart package (no Flutter, no FFI) with a command-line tool on top. Rejected: a Rust core called through FFI (native-only, two toolchains) and Python first (format knowledge written twice).

**Why:** one language shared with flutter_scene, its pure-Dart `scene` model and its build hooks. Converters and the runtime reuse the reader directly, and it stays portable to web and mobile ([[decision-desktop-first]]).

**How to apply:** the `telltale` package must not import `dart:ui`, Flutter or `dart:ffi`. Keep `dart:io` at the edges, behind a byte-source interface, so the core can later read from HTTP or in-memory sources. Python is fine only for throwaway probes in the scratchpad.
