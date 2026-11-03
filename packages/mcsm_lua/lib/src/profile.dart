/// Which Lua build to behave like (docs/formats/telltale/lua-runtime.md,
/// docs/formats/s2/lua.md).
enum LuaProfile {
  /// The reference oracle: stock 5.2.3 configured like the exe (float
  /// numbers, no compat, fixed hash seed) on macOS libc. The differential
  /// tests run on this profile.
  stock(LuaCrt.libc, engine: false),

  /// GameApp.exe (S1): the oracle plus the exe's patches and overrides
  /// (non-raising `error`, no-op `print`, the engine searcher,
  /// `table.getn/find/contains`, the xorshift RNG) and its old static MSVC
  /// CRT (inf/NaN text, 32-bit `%d`, half-up rounding of decimal digits).
  gameApp(LuaCrt.msvcrt, engine: true),

  /// Minecraft2.exe (S2): the same patches and overrides on an x64 build
  /// with the static VS2015 UCRT: a 64-bit `lua_Integer`, `float` maths
  /// (`%`, `^`, `tonumber(s, base)` and the math library in single
  /// precision through the CRT's float functions) and the UCRT's text.
  minecraft2(LuaCrt.ucrt, engine: true, x64: true);

  const LuaProfile(this.crt, {required this.engine, this.x64 = false});

  /// The C runtime whose printf, strftime and math the build uses.
  final LuaCrt crt;

  /// The engine's patches and overrides of stock Lua (see
  /// formats/telltale/lua-runtime.md, "Environment patches at boot").
  final bool engine;

  /// Minecraft2.exe's x64 build: `lua_Integer` is 64-bit, `size_t` is
  /// 64-bit, `l_mathop` names the float functions, and lauxlib looks a
  /// function's name up in the globals (as Lua 5.2.4 does).
  final bool x64;

  /// The engine loader's message for a missing script (formats
  /// telltale/lua-runtime.md "Engine searcher", s2/lua.md "Scripts").
  String missingScript(String name) => x64
      ? "Couldn't open Data Stream for file: $name"
      : "Couldn't read file: $name";
}

/// The C runtime a profile's text and maths come from.
enum LuaCrt {
  /// macOS libc (the reference oracle): exact digits, half-even.
  libc,

  /// The old static MSVC CRT (GameApp.exe): 17 significant digits, half-up,
  /// three-digit exponents, `1.#INF` and friends.
  msvcrt,

  /// The static VS2015 UCRT (Minecraft2.exe): exact digits, half-up,
  /// two-digit exponents, `inf`, `nan`, `-nan(ind)`.
  ucrt,
}
