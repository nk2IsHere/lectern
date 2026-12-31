/// Free Combat: fights by Minecraft's rules.
library;

import 'package:lectern_mod/lectern_mod.dart';

import 'combat.dart';

void main(List<String> arguments, Object? start) =>
    runMod(start, player: FightPlayer.new, game: CombatPart.new);
