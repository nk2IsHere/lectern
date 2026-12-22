import 'package:mcsm_paths/mcsm_paths.dart';

/// The errors of the mods in one session, from their Lua and their screens.
/// They are kept together for the Mods page.
final class SessionModErrors {
  /// Drops the errors of the last session of each mod of [slice].
  SessionModErrors(String slice)
    : _versions = {for (final m in PlayerMods.active(slice)) m.id: m.version} {
    _versions.keys.forEach(PlayerMods.clearErrors);
  }

  final Map<String, String> _versions;
  final _lua = <String, ModErrors>{};
  final _screens = <String, (int, String)>{};

  /// Takes the errors [e] of the Lua of [mod] in place of those before.
  void lua(String mod, ModErrors e) {
    _lua[mod] = e;
    _write(mod);
  }

  /// Adds the error [text] of a screen of [mod].
  void screen(String mod, String text) {
    final (count, first) = _screens[mod] ?? (0, text);
    _screens[mod] = (count + 1, first);
    _write(mod);
  }

  void _write(String mod) {
    final e = _lua[mod];
    final (count, text) = _screens[mod] ?? (0, '');
    final luaText = e?.text ?? '';
    PlayerMods.setErrors(
      mod,
      count: (e?.count ?? 0) + count,
      // The reason of a stop matters more than a screen that did not draw.
      text: luaText.isEmpty ? text : luaText,
      stopped: e?.stopped ?? false,
      version: _versions[mod] ?? '',
    );
  }
}
