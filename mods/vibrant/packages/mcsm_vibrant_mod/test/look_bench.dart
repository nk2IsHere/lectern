// The look over frames of the tests' own, behind the border as in Lectern.
import 'dart:io';

import 'package:lectern_mod/look.dart' show Look, SceneFrame, ModFolders;
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';
import 'package:test/test.dart';

/// Opens the look with the mod's own files and with [data] for the edits.
FrameLookPasses openVibrant({String? data}) => ProgramLook(
  vibrantId,
  join: directLook(Vibrant.new),
  folders: _folders(data),
  log: (line) => fail(line),
).open();

ModFolders _folders(String? data) => ModFolders(
  own: '../..',
  data: data ?? '${Directory.systemTemp.path}/none',
  cache: '${Directory.systemTemp.path}/none',
);

/// Runs a part of the look alone on the frame of a call.
final class LookBench {
  LookBench() {
    _passes = ProgramLook(
      'bench',
      join: directLook(() => _look),
      folders: _folders(null),
      log: _problems.add,
    ).open();
  }
  final _look = _Bench();
  late final FrameLookPasses _passes;
  final _problems = <String>[];

  void run(LookInputs inputs, void Function(SceneFrame f) body) {
    _look.body = body;
    _passes.afterOpaque(inputs);
    if (_problems.isNotEmpty) fail(_problems.first);
  }
}

class _Bench extends Look {
  late void Function(SceneFrame f) body;

  @override
  void afterOpaque(SceneFrame frame) => body(frame);

  @override
  void compose(SceneFrame frame) {}
}
