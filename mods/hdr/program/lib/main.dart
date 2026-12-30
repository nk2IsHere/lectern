/// The HDR mod: the game's frames on a display of a high dynamic range.
library;

import 'package:lectern_mod/lectern_mod.dart';

import 'src/hdr.dart';

void main(List<String> arguments, Object? start) =>
    runMod(start, player: Hdr.new);
