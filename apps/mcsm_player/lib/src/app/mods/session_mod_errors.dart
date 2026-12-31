import 'package:mcsm_paths/mcsm_paths.dart';

/// The errors of the mods in one session, from their Lua, their screens and
/// their player scripts. They are kept together for the Mods page.
final class SessionModErrors {
  /// Drops the errors of the last session of each mod of [slice].
  SessionModErrors(String slice)
    : _versions = {for (final m in PlayerMods.active(slice)) m.id: m.version} {
    _versions.keys.forEach(PlayerMods.clearErrors);
    _last = this;
    // A player script started before the session and goes on.
    _player.keys.where(_versions.containsKey).forEach(_write);
  }

  /// The last session's errors. A player script can fail after its end.
  static SessionModErrors? _last;
  static final _player = <String, ModErrors>{};

  /// The changes of the errors of the player scripts.
  static int playerVersion = 0;

  /// The errors of the player script of [mod] since it started, or null.
  static ModErrors? playerOf(String mod) => _player[mod];

  /// Takes the errors [e] of the player script of [mod] in place of those
  /// before.
  static void player(String mod, ModErrors e) {
    if (_player[mod] == e) return;
    _player[mod] = e;
    playerVersion++;
    if (_last case final s? when s._versions.containsKey(mod)) {
      return s._write(mod);
    }
    PlayerMods.setErrors(
      mod,
      count: e.count,
      text: e.text,
      stopped: e.stopped,
      version: e.version,
    );
  }

  /// Forgets the errors of the player scripts, which start again.
  static void dropPlayer() {
    _player.clear();
    playerVersion++;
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

  /// Adds the error [text] of a screen that the program of [mod] draws in the
  /// running session.
  static void drawn(String mod, String text) {
    final s = _last;
    if (s != null && s._versions.containsKey(mod)) s.screen(mod, text);
  }

  void _write(String mod) {
    final (count, text) = _screens[mod] ?? (0, '');
    final e = joinErrors(_lua[mod], _player[mod]);
    PlayerMods.setErrors(
      mod,
      count: (e?.count ?? 0) + count,
      // The reason of a stop matters more than a screen that did not draw.
      text: e == null || e.text.isEmpty ? text : e.text,
      stopped: e?.stopped ?? false,
      version: _versions[mod] ?? '',
    );
  }
}

/// The errors of a mod's Lua in the game [a] and of its player script [b]
/// together. The text of the one that stopped comes first.
ModErrors? joinErrors(ModErrors? a, ModErrors? b) {
  if (a == null || b == null) return a ?? b;
  final first = b.stopped && !a.stopped || a.text.isEmpty ? b : a;
  return (
    count: a.count + b.count,
    text: first.text,
    stopped: a.stopped || b.stopped,
    version: a.version,
  );
}
