// The screens of mods that are programs in the place of the game's own.

/// The screens that one mod draws in the place of the game's.
final class DrawnStandIn {
  /// [replaces] has the mod's screens by the names that mods use for the game's.
  DrawnStandIn(this.mod, Map<String, String> replaces)
    : screens = {
        for (final MapEntry(:key, :value) in replaces.entries)
          key: '$mod.$value',
      };

  final String mod;

  /// The names of the mod's screens in the UI model by those of the game's.
  final Map<String, String> screens;

  /// The mod's screens that failed. The game's own are in their place.
  final failed = <String>{};
}

/// The programs that draw in the place of the game's screens, by the mod's id.
abstract final class DrawnStandIns {
  static final _of = <String, DrawnStandIn>{};

  /// Counts the mods that came and went.
  static int version = 0;

  static Iterable<DrawnStandIn> get all => _of.values;
  static DrawnStandIn? of(String mod) => _of[mod];

  /// Whether the mod's screen [name] stands in for one that waits for an answer
  /// of the player and may not be empty, by its name in the UI model.
  static final answered = <String>{};

  /// Takes the reason that the mod's screen, by its name in the UI model, failed.
  static void Function(String mod, String screen, String reason)? onFailed;

  static void register(DrawnStandIn s) {
    _of[s.mod] = s;
    version++;
  }

  static void unregister(String mod) {
    if (_of.remove(mod) != null) version++;
  }

  /// Gives the place of [screen], by its name in the UI model, back.
  static void fail(String mod, String screen, String reason) {
    final s = _of[mod];
    if (s == null || !s.screens.containsValue(screen)) return;
    if (s.failed.add(screen)) onFailed?.call(mod, screen, reason);
  }

  /// A new episode tries the screens again.
  static void tryAgain() {
    for (final s in _of.values) {
      s.failed.clear();
    }
  }
}
