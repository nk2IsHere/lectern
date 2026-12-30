/// Vibrant Visuals: another look of the 3D scenes.
library;

import 'package:lectern_mod/lectern_mod.dart';

import 'vibrant.dart';

void main(List<String> arguments, Object? start) =>
    runMod(start, player: VibrantPlayer.new, look: Vibrant.new);
