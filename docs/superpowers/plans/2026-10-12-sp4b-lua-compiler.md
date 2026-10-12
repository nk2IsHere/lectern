# SP4b — Native Lua compiler (`mcsm_lua_native`) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Lua source text compiles with stock Lua 5.2.3 itself (configured like GameApp.exe), shipped as a native library and called through FFI. `mcsm_lua`'s `load`, `loadstring`, `dofile`/`loadfile` and the searchers then accept text. This unblocks Script nodes, visibility conditions and `DoString` (4c/4d), and edited `.lua` scripts later (goal-editor).

**Architecture:**
- `packages/mcsm_lua_native` vendors the stock Lua 5.2.3 sources (MIT) minus `luaconf.h`. Its own `src/luaconf.h` is configured like the exe: float numbers, `LUA_NUMBER_FLOAT`, `%.14g`, `strtod`, no compat.
- A build hook (`hooks` + `native_toolchain_c`, the pattern of `mcsm_audio_out`) builds them with a small C entry point, `mcsm_luac_compile`. It compiles a buffer in a fresh `lua_State` and returns either the dumped chunk or the error text, so no Lua error or `longjmp` crosses into Dart.
- `NativeLuaCompiler` implements a new `LuaCompiler` interface in `mcsm_lua`: it undumps the host-format dump (8-byte `size_t`) into a `LuaProto`.
- `LuaVm(compiler: …)` uses it for text chunks.

**Tech Stack:** Dart 3.13 (`dart:ffi`, `@Native` assets), `hooks`, `code_assets`, `native_toolchain_c`, `ffi`; C (stock Lua 5.2.3).

**Spec:** `docs/superpowers/specs/2026-10-12-sp4-logic-flow-design.md` (the `mcsm_lua_native` paragraph and Testing); decision: `docs/memory/decision-sp4.md` ("Update (2026-10-12, after SP4a)").

## Global Constraints

- **New package `packages/mcsm_lua_native`** (pure Dart plus a native asset; no Flutter), added to the root workspace.
  - Dependencies: `ffi`, `hooks`, `code_assets`, `native_toolchain_c` (the versions `mcsm_audio_out` pins), and `mcsm_lua` (path).
  - Dev dependencies: `test`, `lints`.
- **Vendored sources:** `third_party/lua-5.2.3/` holds the unmodified `src/*.c`/`*.h` from lua.org's `lua-5.2.3.tar.gz` (md5 `dc7f94ec6ff15c985d2d6ad0f1b35654`), except `luaconf.h`, plus `LICENSE` (the notice from `lua.h`) and a README with the version, checksum and the luaconf note.
  - Only the core and auxlib are built: no `lua.c`, `luac.c` or standard libraries beyond what `luaL_newstate` needs.
  - **Exception to "nothing extracted from game files":** this is upstream open source, not game data, so it is committed.
- **`src/luaconf.h`:** stock 5.2.3's `luaconf.h` with exactly these edits, each marked `/* mcsm: … */`:
  - `LUA_NUMBER_DOUBLE` → `LUA_NUMBER_FLOAT`;
  - `LUA_NUMBER double` → `float`;
  - `LUA_NUMBER_SCAN "%lf"` → `"%f"`;
  - `LUA_NUMBER_FMT "%.14g"` (already stock);
  - `lua_str2number` = `strtod` (already stock).

  These are the same settings `research/2026-10-12/sp4/build_ref_lua.sh` applies to the oracle, minus the dump-layout patches: the compiler doesn't need them, because Dart reads the host-format dump.
- **Byte-identity:** `dumpChunk(NativeLuaCompiler().compile(src, name))` (the exe's 32-bit layout) must equal the oracle `luac52f`'s output for the same source and chunk name.
- **Fixtures and tags as in 4a:** test programs are ours, committed with oracle goldens. The Lua 5.2.2 test suite (drive, `reference/lua-5.2.2-tests/`) and the 2,811 dialog snippets (drive, `research/2026-10-12/sp4/dlog_snippets.rec`) are only read by dev tests tagged `oracle`/`gamedata`.
- **Commands:**
  - `cd packages/mcsm_lua_native && dart test` (it builds the native asset through the hook);
  - `dart test -t oracle`;
  - `dart analyze` in both packages (clean).
- **Commits:** stage explicit paths; messages end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. **Build configuration drift.** If `luaconf.h` loses `LUA_NUMBER_FLOAT`, numerals silently become doubles and constants differ. The byte-identity tests must catch it: they include non-integer and > 2^24 constants and folded expressions.
2. **Error texts.** Syntax errors come back verbatim, with chunk-id prefixes for `=`, `@` and string chunk names. A chunk name containing NUL is truncated at the NUL, as C does.
3. **Memory and threads.** Every native buffer is freed, including on error. The compiler is safe to call repeatedly and from any isolate: a fresh `lua_State` per call, no globals.
4. **A missing compiler** (pure-Dart use of `mcsm_lua`) gives a clear `LuaLoadError` from text loads, never a crash.
5. **Text-resource loading in gameApp** (`require` engine searcher, `dofile`, `loadfile`): a text resource compiles with chunk name `@<name>`, and a binary one undumps, as the exe's loader accepts both.

---

### Task 1: Package, vendored Lua, configured luaconf, C entry point, build hook

**Files:** `packages/mcsm_lua_native/{pubspec.yaml, analysis_options.yaml, dart_test.yaml, hook/build.dart, src/luaconf.h, src/mcsm_luac.c, lib/mcsm_lua_native.dart, lib/src/native.dart, third_party/lua-5.2.3/{src/*, LICENSE, README.md}}`, `test/native_test.dart`; root `pubspec.yaml`.

**Interfaces (Produces):**

```c
/* Compiles `len` bytes of Lua source as a text chunk named `name` in a fresh state.
   Returns 0 and the dumped chunk (host layout) in *out, or 1 (syntax error) / 4 (memory)
   and the error message in *out. *out is malloc'd; release it with mcsm_luac_free. */
int mcsm_luac_compile(const char *src, size_t len, const char *name, char **out, size_t *outlen);
void mcsm_luac_free(void *p);
```

```dart
// lib/src/native.dart (@ffi.DefaultAsset('package:mcsm_lua_native/src/native.dart'))
external int luacCompile(Pointer<Uint8> src, int len, Pointer<Uint8> name,
    Pointer<Pointer<Uint8>> out, Pointer<IntPtr> outLen);
external void luacFree(Pointer<Void> p);
```

**Steps:**
- [ ] **Step 1: Vendor the sources.** Copy `src/*.c`/`*.h`, except `luaconf.h`, `lua.c` and `luac.c`, from `/Volumes/external/mcsm-data/reference/lua-5.2.3/src/` (checksummed in 4a Task 1). Write `LICENSE` and the README. Write `src/luaconf.h` with the marked edits. Write `mcsm_luac.c`:
  - `luaL_newstate()`;
  - `luaL_loadbufferx(L, src, len, name, "t")`;
  - on `LUA_OK`, `lua_dump` into a growing malloc'd buffer; otherwise copy `lua_tolstring(L, -1)`;
  - `lua_close`.
- [ ] **Step 2: Write the failing test.** `native_test.dart`:
  - compiling `return 0.1 + 16777217` with name `=t` returns status 0 and a chunk whose header has `sizeof(lua_Number)` 4 and integral flag 0;
  - `x = = 1` returns status 1 and `t:1: unexpected symbol near '='`.
- [ ] **Step 3: Watch it fail** (no package).
- [ ] **Step 4: Implement** the hook (`CBuilder.library(name: 'mcsm_luac', assetName: 'src/native.dart', sources: [the core .c files, 'src/mcsm_luac.c'], includes: ['src', 'third_party/lua-5.2.3/src'], defines: {'LUA_USE_POSIX': null})`, with warnings off for the vendored code) and the bindings. Our `src/` comes first in the include path, so it supplies `luaconf.h`.
- [ ] **Step 5: Watch it pass** under `dart test`, which builds the asset. If `dart test` doesn't run hooks for a pure-Dart package on Dart 3.13, rule on the fallback (`dart test` with the native-assets experiment flag, or building the dylib in a test setup) and ledger it.
- [ ] **Step 6: Commit** (`sp4b: mcsm_lua_native — stock Lua 5.2.3 configured like the exe, built by a hook; mcsm_luac_compile`).

### Task 2: `LuaCompiler` in `mcsm_lua`; `NativeLuaCompiler`; byte-identity on the committed corpus

**Files:**
- `packages/mcsm_lua/lib/src/compiler.dart` (new interface);
- `lib/src/state.dart` (the `compiler` field; text path; the interim error replaced);
- `lib/src/codec.dart` (`undumpChunk(..., {int sizeT = 4})`);
- `test/vm_test.dart` (the interim test becomes the no-compiler test);
- `packages/mcsm_lua_native/lib/src/native_compiler.dart`, `test/compile_corpus_test.dart`.

**Interfaces (Produces):**

```dart
// mcsm_lua
abstract interface class LuaCompiler {
  /// The main function of [source] (bytes as code units) named [chunkName];
  /// throws [LuaLoadError] with Lua's message on a syntax error.
  LuaProto compile(String source, String chunkName);
}
LuaVm({LuaProfile profile, LuaHost? host, bool openStd = true, LuaCompiler? compiler});
// text chunk without a compiler → LuaLoadError('no Lua compiler: text chunks need mcsm_lua_native (NativeLuaCompiler)')
LuaProto undumpChunk(Uint8List bytes, String chunkName, {int sizeT = 4});
// mcsm_lua_native
class NativeLuaCompiler implements LuaCompiler { const NativeLuaCompiler(); }
```

**Steps:**
- [ ] **Step 1: Write the failing tests.**
  - `compile_corpus_test`: for every `*.lua` in `../mcsm_lua/test/corpus/`, `../mcsm_lua/test/fixtures/` and `../mcsm_lua/test/support/trace_harness.lua`, `dumpChunk(NativeLuaCompiler().compile(src, '@<basename>'))` equals the committed `.luac` (the corpus uses `golden/<name>.luac`). Every corpus program also runs from source in `LuaVm(compiler: …)`, and its output equals `golden/<name>.out`.
  - `vm_test`: text load without a compiler throws the no-compiler `LuaLoadError`.
- [ ] **Step 2: Watch them fail.**
- [ ] **Step 3: Implement.**
  - `LuaVm.load`: text → `compiler.compile(String.fromCharCodes(chunk), chunkName)` → a closure with `_ENV`, as for binary.
  - `undumpChunk(sizeT: 8)` reads 8-byte string lengths and accepts header byte 8 = 8.
  - `NativeLuaCompiler` marshals source and name as bytes (name NUL-terminated), calls `luacCompile`, frees, and throws `LuaLoadError(message)` on status ≠ 0.
- [ ] **Step 4: Watch them pass;** both packages' suites pass and analyze is clean.
- [ ] **Step 5: Commit** (`sp4b: LuaCompiler interface; NativeLuaCompiler byte-identical to luac on the committed corpus; text chunks in LuaVm`).

### Task 3: Text loading through the libraries; syntax-error and load corpus

**Files:**
- `packages/mcsm_lua_native/test/corpus/{load_text.lua, err_syntax.lua, programs.txt, golden/*}`;
- `packages/mcsm_lua_native/tool/goldens.sh` (as mcsm_lua's);
- `test/text_corpus_test.dart`;
- `test/gameapp_text_test.dart`.

**Steps:**
- [ ] **Step 1: Write the programs.**
  - `load_text.lua`:
    - `load("return 1 + 1")()`; load with an env table; load from a reader function returning pieces; an empty reader (an empty chunk);
    - `load(5)` (the number converts to text); mode errors both ways;
    - runtime errors inside text-loaded code with long, multi-line, `=` and `@` chunk names (chunk-id formatting);
    - `string.dump` of a text-loaded function, loaded back;
    - `loadstring` absent (stock).
  - `err_syntax.lua`: `print(load(src))` for:
    - `x = = 1`, `local function end`, `for i = 1 do end`, `goto nowhere`, `::a:: ::a::`;
    - `break` outside a loop, `f(` at EOF, `x = "abc`, `x = 3e`, `x = "\q"`, `x = "\300"`, `x = "\xZZ"`, `x = [==[ abc`, `--[[ open`;
    - `local x <const> = 1`, 201 locals, 256 upvalues.

  Generate goldens with the oracle.

  `gameapp_text_test`: under the gameApp profile, a text resource through `require` (engine searcher), `dofile` and `loadfile`, plus `loadstring` (= `load`).
- [ ] **Step 2: Watch them fail** where the libraries still assume binary.
- [ ] **Step 3: Implement** whatever the libraries need (base `load` from a reader and text through `vm.load`; the searchers and `dofile`/`loadfile` already route through `loadBytes`).
- [ ] **Step 4: Watch them pass;** both suites pass.
- [ ] **Step 5: Commit** (`sp4b: text chunks through load/loadstring/dofile/loadfile/require; syntax errors as 5.2.3`).

### Task 4: Large corpora (dev tests)

**Files:** `packages/mcsm_lua_native/test/large_corpus_test.dart` (tags `oracle`, `gamedata`).

- [ ] **Step 1: Write the test.**
  - **(a)** Every `*.lua` in `reference/lua-5.2.2-tests/`: ours equals `luac52f -o`, byte for byte.
  - **(b)** The 2,811 snippets in `dlog_snippets.rec`, chunk name `=snippet`: ours equals the oracle's `compile_snippets.lua` dumps, rerun into a temp dir with the current oracle.

  Print the counts.
- [ ] **Step 2: Run it.** Any mismatch is a configuration difference: fix `luaconf.h` or the build defines and add a corpus case for it.
- [ ] **Step 3: Commit** (`sp4b: native compiler identical to luac on the Lua 5.2 test suite and all 2,811 S1 dialog snippets`).

### Task 5: Docs and status

**Files:** `docs/formats/lua-runtime.md` (the compiler), `docs/memory/status-sp4b.md` (new), `CLAUDE.md` (index line), `docs/memory/status-sp4a.md` (the interim note replaced).

- [ ] **Step 1:** Write the status and the rulings.
- [ ] **Step 2:** All suites and analyze green.
- [ ] **Step 3: Commit** (`memory: SP4b done (native Lua compiler)`).
