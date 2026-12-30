// The small look of the tests as a program of its own.
import 'package:lectern_mod/lectern_mod.dart' show runMod;

import '../render/program_look_sample.dart';

void main(List<String> arguments, Object? start) =>
    runMod(start, look: Sample.new);
