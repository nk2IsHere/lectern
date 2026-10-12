/// Which Lua build to behave like (docs/formats/lua-runtime.md).
enum LuaProfile {
  /// The reference oracle: stock 5.2.3 configured like the exe (float
  /// numbers, no compat, fixed hash seed) on macOS libc. The differential
  /// tests run on this profile.
  stock,

  /// GameApp.exe: the oracle plus the exe's patches and overrides (non-raising
  /// `error`, no-op `print`, the engine searcher, `table.getn/find/contains`,
  /// the xorshift RNG) and its old static MSVC CRT (inf/NaN text, 32-bit
  /// `%d`, half-up rounding of decimal digits).
  gameApp,
}
