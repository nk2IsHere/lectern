import 'package:prismarine_programs/program.dart';

import 'game/game.dart' show Game;
import 'game/layout.dart' show gamePart;
import 'look/look.dart' show Look;
import 'look/look_layout.dart' show lookPart;
import 'player.dart';
import 'protocol.dart';

/// Starts a mod. Call it in the mod's `main` with the second argument of
/// `main`, which Lectern gives. [player] is the constructor of the mod's
/// [Player], [game] that of its [Game] and [look] that of its [Look]. A mod has
/// one of them or more.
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
  Look Function()? look,
}) => runProgram(
  start,
  api: modApi,
  parts: {playerPart: ?player, gamePart: ?game, lookPart: ?look},
);
