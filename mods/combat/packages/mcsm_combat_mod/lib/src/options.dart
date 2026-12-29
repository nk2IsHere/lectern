// The player's options for the fights, from the mod's page.
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

/// The options of one fight.
final class FightOptions {
  const FightOptions({
    this.difficulty = 'normal',
    this.camera = 'light',
    this.signs = true,
    this.taps = false,
  });

  // alloc-cold: once per fight
  /// Those of the table [options] of a script.
  factory FightOptions.of(Object? options) {
    if (options is! LuaTable) return const FightOptions();
    String text(String name, String otherwise) => switch (options.get(name)) {
      final Object v => '$v'.toLowerCase(),
      _ => otherwise,
    };
    return FightOptions(
      difficulty: text('difficulty', 'normal'),
      camera: text('camera', 'light'),
      signs: options.get('signs') != false,
      taps: options.get('taps') == true,
    );
  }

  factory FightOptions.snapMake(SnapReader r) => FightOptions(
    difficulty: r.str(),
    camera: r.str(),
    signs: r.boolean(),
    taps: r.boolean(),
  );

  /// The names of the difficulty and of the strength of the camera's pull, in
  /// small letters.
  final String difficulty, camera;

  /// Whether the player wants the signs of an attack.
  final bool signs;

  /// Whether a way that is pressed twice dodges.
  final bool taps;

  void snapWrite(SnapWriter w) => w
    ..str(difficulty)
    ..str(camera)
    ..boolean(signs)
    ..boolean(taps);
}
