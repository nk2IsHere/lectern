# SP4b — Lua compiler (`mcsm_lua`) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Lua 5.2.3 source → `LuaProto`, identical to the reference oracle's `luac`:
- the same instructions, constants, line info, locals and upvalue names, so dumps are byte-identical;
- the same syntax-error messages.

`load`, `loadstring`, `dofile`/`loadfile` and the engine searcher then accept text. This unblocks Script nodes, visibility conditions and `DoString` (4c/4d), and the decompiler's round trip (4e).

**Architecture:** a port of `llex.c`, `lparser.c` and `lcode.c` into `packages/mcsm_lua/lib/src/compiler/`:
- the single-pass recursive-descent parser drives the code generator through `expdesc`, exactly as 5.2.3 does;
- constants fold in float32 (`luaO_arith` = `arithOp`);
- the constant table dedups by value, with -0 and NaN keyed by their raw bytes (`luaK_numberK`).

**Tech Stack:** Dart 3.13, `package:test`. The oracle's `luac52f` (4a, Task 1) is the reference.

**Spec:** `docs/superpowers/specs/2026-10-12-sp4-logic-flow-design.md`, "`mcsm_lua`" (compiler) and Testing; `docs/memory/status-sp4a.md` for what 4a built.

## Global Constraints

- **Package `packages/mcsm_lua`.** No new dependencies. Ported files start with `// Ported from Lua 5.2.3 <file>.c (MIT; see LICENSE-lua).`
- **Byte-identical means `dumpChunk(compile(src, name))` equals `luac52f`'s output byte for byte.** The chunk name for a file is `@<file>`, as `luac` gives it.
- **Numbers are float32 everywhere:** numerals go through `stringToNumber`; folding through `arithOp`/`luaMod`/`luaPow`.
- **Committed fixtures stay our own programs.**
  - The Lua 5.2.2 test suite is lua.org's; it is read from `/Volumes/external/mcsm-data/reference/lua-5.2.2-tests/` (sha256 of the tarball `07c1071c66d9cb4dc80200ed430fc21ebbbccf1f55148b87eb0b9522932e4eb6`) and never committed.
  - The 2,811 dialog snippets are game data: they are read from `/Volumes/external/mcsm-data/research/2026-10-12/sp4/dlog_snippets.rec` and never committed.
- **Test tags:** `oracle` (needs `luac52f`), `gamedata` (needs game data). Both skip with a reason when the path is missing.
- **Commands:** `cd packages/mcsm_lua && dart test`; `dart test -t oracle`; `dart analyze` (clean).
- **Commits:** stage explicit paths; messages end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. **Line info.** Each instruction's line is `ls->lastline` when it was emitted, with the `luaK_fixline` adjustments for calls and the line of `function` and `end` in `lineDefined`/`lastLineDefined`. Multi-line expressions and calls whose arguments span lines must match.
2. **Constant indices.** Dedup order and RK limits (`MAXINDEXRK` 255: constants past 255 go through a register via LOADK), -0 and NaN as distinct constants, and string/number keys in constructors.
3. **Jump lists:** `and`/`or` in values versus conditions, `not` folding, comparisons in assignments (`LOADBOOL` pairs), nested `if`/`elseif` with `break`, and `goto`/labels with pending-jump closing (`JMP` A > 0 when upvalues escape).
4. **Register allocation:** multiple assignment order (`check_conflict`), `local function` versus `local f = function`, varargs adjusting, method calls (`SELF`), and `maxstacksize`.
5. **Syntax errors.** Message and line for each error kind (unexpected symbol, `'=' expected`, unfinished string, malformed number, `<name> expected`, too many locals, goto/label errors), with the chunk-id prefix of text chunks (`[string "..."]`).

---

### Task 1: Lexer (`llex.c`)

**Files:** `lib/src/compiler/lexer.dart`, `test/lexer_test.dart`.

**Interfaces (Produces):**

```dart
enum Tok { and_, break_, do_, else_, elseif, end, false_, for_, function, goto, if_, in_, local, nil,
  not, or, repeat, return_, then, true_, until, while_, concat, dots, eq, ge, le, ne, dbcolon, eos,
  number, name, string, char }   // `char` = a single-character token; its code in Token.char
class Token { Tok t; int char; double? n; String? s; }
class Lexer {
  Lexer(String source /* bytes as code units */, String chunkName, this.syntaxError);
  int lineNumber; int lastLine; Token t; Token lookahead;
  void next(); Tok peek();           // luaX_next, luaX_lookahead
  Never error(String msg, [Tok? near]); // lexerror: "<chunkid>:<line>: <msg> near '<token>'"
  String token2str(Token t);
}
```

**Rules (llex.c 5.2.3):**
- **Reserved words** in `luaX_tokens` order. Names are `[A-Za-z_][A-Za-z0-9_]*`, using Lua's `lislalpha`/`lislalnum` (ASCII only; `LUA_UCID` off).
- **Newlines:** `\n`, `\r`, `\n\r` and `\r\n` each count as one line (`inclinenumber`). Too many lines → "chunk has too many lines".
- **Numerals** (`read_numeral`):
  - starting with a digit, or `.` followed by a digit;
  - `0x`/`0X` switches the exponent letters to `Pp`;
  - the scan takes hex digits and `.`, plus an exponent sign after an exponent letter;
  - then `stringToNumber`; failure gives "malformed number" near the text.
- **Strings** (`read_string`):
  - escapes `\a \b \f \n \r \t \v \\ \" \' \<newline>`, `\xXX` (exactly two hex digits: "hexadecimal digit expected"), `\z` (skips following spaces and newlines), and `\ddd` (up to three digits, ≤ 255: "decimal escape too large");
  - anything else: "invalid escape sequence";
  - a newline or EOF inside: "unfinished string".
- **Long brackets** `[=*[ … ]=*]`: the first newline is skipped; an unclosed one is "unfinished long string" or "unfinished long comment"; `[=` without a second `[` is "invalid long string delimiter".
- **Comments:** `--` to end of line, or a long bracket.
- **Errors** use `luaG_addinfo`'s `chunkId(source):line:` prefix. The `near` text is:
  - for names, strings and numbers, the token's saved text in quotes;
  - for other tokens, `luaX_token2str`: reserved words quoted, single chars `'c'`, control chars `'char(%d)'`;
  - for EOF, `<eof>`.

**Steps:**
- [ ] **Step 1: Write the failing tests:**
  - token sequences for `local x = 0x1p4 .. "a\x41\65\z   b" -- c` and a long string with `==` levels;
  - numerals `3`, `3.0`, `.5`, `3e2`, `0xA`, `0Xa.8p1`, `1e39` → float32 values;
  - error messages (expected texts from `luac52f -p`): `x = "abc`, `x = 3e`, `x = "\q"`, `x = "\300"`, `x = "\xZZ"`, `x = [==[ abc`, `--[[ open`.
- [ ] **Step 2: Watch them fail** (no lexer).
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Watch them pass;** `dart analyze` stays clean.
- [ ] **Step 5: Commit** (`sp4b: lexer (llex.c port)`).

### Task 2: Parser and code generator (`lparser.c`, `lcode.c`)

**Files:** `lib/src/compiler/code.dart` (lcode), `lib/src/compiler/parser.dart` (lparser, `expdesc`, `FuncState`, `BlockCnt`, `Dyndata`), `lib/src/compiler/compiler.dart` (`compileChunk`), `test/compiler_test.dart`.

**Interfaces (Produces):**

```dart
/// `luaY_parser`: the main function of [source]. Throws [LuaLoadError] with
/// the 5.2.3 message on a syntax error. [nCcalls] is the caller's C-call
/// depth (the parser's "C levels" limit counts from it).
LuaProto compileChunk(String source, String chunkName, {int nCcalls = 0});
```

**Rules:** port the files line for line. The points that decide byte-identity:
- **Expressions.** `expdesc` kinds VVOID…VVARARG, `t`/`f` jump lists, `luaK_exp2nextreg`/`exp2anyreg`/`exp2RK`, `discharge2reg`, `jumponcond` (`NOT` folding), `luaK_goiftrue`/`goiffalse`, `codecomp` (operand swap for `>`/`>=`), `constfolding` (only numerals without jumps; no folding for division or modulo by 0), and `luaK_prefix`/`infix`/`posfix` with `priority[]`.
- **Constants.** `addk` through a per-function map: strings by content; numbers by value, except -0 and NaN, keyed by raw 4-byte form; booleans; nil keyed by the map itself. `luaK_numberK`/`stringK`/`boolK`/`nilK`. Constants past `MAXINDEXRK` go to a register.
- **Jumps.** `luaK_jump` (joins `jpc`), `luaK_patchlist`/`patchtohere`/`concat`, `patchtestreg` (TESTSET → TEST when the register isn't needed), `fixjump`, and `luaK_patchclose` for `goto` out of upvalue scopes.
- **Lines.** `luaK_code` records `ls->lastline`; `luaK_fixline` rewrites the last instruction's line (calls: the line of the function expression). `close_func` emits the final `RETURN 0 1` and shrinks arrays.
- **Statements.** All of 5.2.3:
  - `if`/`while`/`repeat` (the `until` scope with upvalues);
  - numeric and generic `for` (FORPREP/FORLOOP, TFORCALL/TFORLOOP, `forbody`);
  - `function`/`local function`/`local`;
  - assignment with `check_conflict`;
  - `return` (TAILCALL when the single result is a call);
  - `break` as `goto break`; labels and `goto` (`findlabel`, `movegotosout`, `undefgoto`, "jumps into the scope of local").
- **Limits and messages.**
  - `MAXVARS` 200 ("local variables"), `MAXUPVAL` 255 ("upvalues"), `LUAI_MAXCCALLS` 200 ("C levels", via `enterlevel`), `MAXREGS` 250 ("function or expression too complex"), `LFIELDS_PER_FLUSH` 50.
  - `errorlimit` text: "function at line %d has more than %d %s" or "main function has more than %d %s".
- **The main function** is vararg, with upvalue `_ENV` in-stack index 0 (`mainfunc`).

**Steps:**
- [ ] **Step 1: Write the failing test.** For every committed source (`test/corpus/*.lua`, `test/fixtures/*.lua`, `test/support/trace_harness.lua`), `dumpChunk(compileChunk(src, '@<file>'))` equals the committed `.luac` byte for byte. On a mismatch the test prints the first differing proto path and field (code index plus disassembly, constant, line info) via a small `lib/src/compiler/listing.dart` (`luac -l`-style listing; also useful to 4e).
- [ ] **Step 2: Watch it fail.**
- [ ] **Step 3: Implement** `code.dart`, `parser.dart` and `compiler.dart`.
- [ ] **Step 4: Watch it pass,** then add unit tests for constructs the corpus doesn't reach, each compiled by `luac52f` into a committed fixture (`test/fixtures/compile_*.lua`):
  - `goto` and labels;
  - more than 255 constants;
  - a constructor with 120 array items (two SETLIST flushes) and mixed hash items;
  - method definitions `function a.b.c:m() end`;
  - `repeat … until` with an upvalue in the body;
  - long `and`/`or` chains used as values and as conditions;
  - nested functions 5 deep.
- [ ] **Step 5: Commit** (`sp4b: parser and code generator (lparser/lcode port), byte-identical on the committed corpus`).

### Task 3: Text chunks in `load`, `loadfile`, `dofile` and the searchers; syntax-error messages

**Files:** `lib/src/state.dart` (`LuaVm.load` text path; the INTERIM error removed), `lib/src/lib/base.dart` (reader-function text loads), `test/corpus/load_text.lua`, `test/corpus/err_syntax.lua` (+ goldens), `test/vm_test.dart` (the interim test replaced).

**Rules:**
- **`LuaVm.load`:** text → `compileChunk(src, chunkName, nCcalls: mainThread.nCcalls)`, then a closure with `_ENV` = env or the globals. Binary stays undump.
- **`load`** (string or reader) honours mode `"t"`/`"b"`/`"bt"`. The default chunk name is the string itself, so error prefixes are `[string "..."]`.
- **The engine searcher and `dofile`/`loadfile`** accept text resources (the exe loads both). The chunk name is `@<name>`.

**Steps:**
- [ ] **Step 1: Write the corpus.**
  - `load_text.lua` covers: `load("return 1 + 1")()`; load with an env table; load from a reader function returning pieces; an empty reader (an empty chunk); `load(5)` (the number is converted to text); mode errors both ways; chunk-name formatting for long, multi-line and `=`/`@` names in runtime errors from the loaded code; `string.dump` of a text-loaded function, loaded back.
  - `err_syntax.lua` runs `print(load(src))` for each syntax error kind in the Review Focus, plus `x = = 1`, `local function end`, `for i = 1 do end`, `goto nowhere`, `::a:: ::a::`, `break` outside a loop, `f(` at EOF, `local x <const> = 1` (a 5.4 attribute, an error in 5.2), and 201 locals.

  Generate goldens with `tool/goldens.sh`.
- [ ] **Step 2: Watch them fail** (load of text is the interim error).
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Watch them pass;** the whole suite stays green.
- [ ] **Step 5: Commit** (`sp4b: load/loadfile/dofile/searchers accept text; syntax errors as 5.2.3`).

### Task 4: Large corpora (dev tests)

**Files:** `test/compiler_corpus_test.dart` (tags `oracle`, `gamedata`).

**Steps:**
- [ ] **Step 1: Write the test.**
  - **(a)** Every `*.lua` in `/Volumes/external/mcsm-data/reference/lua-5.2.2-tests/` is compiled by `luac52f` (to a temp dir) and by `compileChunk`, and the two must be byte-identical.
  - **(b)** Every record in `dlog_snippets.rec` (`<kind> <len>\n<text>`; visibility conditions already carry `return `) is compiled with chunk name `=snippet` by ours and by the oracle (`research/2026-10-12/sp4/compile_snippets.lua`, rerun into a temp dir with the current oracle): 2,811 byte-identical dumps.

  The test prints counts and timings.
- [ ] **Step 2: Run it,** and fix every mismatch in the owning module with a committed fixture that reproduces it (RED → GREEN).
- [ ] **Step 3: All identical. Commit** (`sp4b: compiler byte-identical to luac on the Lua 5.2 test suite and all 2,811 S1 dialog snippets`).

### Task 5: Docs and status

**Files:**
- `docs/formats/lua-runtime.md` (the compiler's results);
- `docs/memory/status-sp4b.md` (new);
- `CLAUDE.md` (index line);
- `docs/memory/status-sp4a.md` (drop the "interim" note).

- [ ] **Step 1:** Write the status: what 4c/4d/4e can now rely on, and the rulings.
- [ ] **Step 2:** The full suite, `-t oracle`, `-t gamedata` and analyze are green.
- [ ] **Step 3: Commit** (`memory: SP4b done (Lua compiler)`).
