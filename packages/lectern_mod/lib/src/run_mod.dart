import 'package:prismarine_programs/program.dart';

import 'player.dart';
import 'protocol.dart';

/// Starts a mod. Call it in the mod's `main` with the second argument of
/// `main`, which Lectern gives. [player] is the constructor of the mod's
/// [Player].
///
/// ```dart
/// void main(List<String> arguments, Object? start) =>
///     runMod(start, player: MyMod.new);
/// ```
///
/// `exit` throws in a mod, since it would end Lectern. That stops mistakes and
/// no intent.
void runMod(Object? start, {required Player Function() player}) =>
    runProgram(start, api: modApi, parts: {playerPart: player});
