// Prints the engine names this build binds (one per line): `dart run
// tool/bound_names.dart <slice>`.
import 'package:mcsm_game/mcsm_game.dart';

void main(List<String> args) {
  final s = GameSession(args[0]);
  final names = [
    for (final e in s.lua.api.coverage().entries)
      if (e.value.$2) e.key,
  ]..sort();
  names.forEach(print);
}
