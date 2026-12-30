import 'package:prismarine_programs/program.dart';

import 'game/game.dart' show Game;
import 'game/layout.dart' show gamePart;
import 'player.dart';
import 'protocol.dart';

/// Starts a mod. Call it in the mod's `main` with the second argument of
/// `main`, which Lectern gives. [player] is the constructor of the mod's
/// [Player] and [game] that of its [Game]. A mod has one of them or both.
///
/// ```dart
/// void main(List<String> arguments, Object? start) =>
///     runMod(start, player: MyMod.new);
/// ```
///
/// `exit` throws in a mod, since it would end Lectern. That stops mistakes and
/// no intent.
void runMod(
  Object? start, {
  Player Function()? player,
  Game Function()? game,
}) => runProgram(
  start,
  api: modApi,
  parts: {playerPart: ?player, gamePart: ?game},
);
