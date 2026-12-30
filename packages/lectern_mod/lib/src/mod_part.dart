import 'dart:async';

import 'package:prismarine_programs/program.dart';

import 'mod_log.dart';

/// A part of a mod whose calls let only some lines of `print` through. They go to
/// the output of Lectern's process, which a desktop can keep in a file.
abstract class ModPart extends ProgramPart {
  late final _zone = _limited();
  late final int Function() _call = _runCall;
  late final void Function() _step = runStep;
  int _number = 0;

  static Zone _limited() {
    TextLimit? lines;
    return Zone.current.fork(
      specification: ZoneSpecification(
        print: (zone, out, _, line) =>
            (lines ??= TextLimit((l) => out.print(zone, l))).add(line),
      ),
    );
  }

  /// The [step] of the part.
  void runStep();

  /// The [call] of the part.
  int runCall(int number) => super.call(number);

  int _runCall() => runCall(_number);

  @override
  void step() => _zone.run(_step);

  @override
  int call(int number) {
    _number = number;
    return _zone.run(_call);
  }
}
