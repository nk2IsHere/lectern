// The base declarations against the slice list of the code they replace:
// each slice must come out with the same arguments.

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/src/commands/game_command.dart' show gameSlices;
import 'package:mcsm_tool/src/game/game_declared.dart';
import 'package:mcsm_tool/src/game/game_migrate_work.dart' show femaleSlices;
import 'package:mcsm_tool/src/game/game_update.dart' show GameSlice;
import 'package:test/test.dart';

void main() {
  final d = Declarations.read(root: mcsmRepo()!);
  List<String> lines(List<GameSlice> slices) => [
    for (final s in slices) '${s.season} ${s.name} ${s.args.join(' ')}',
  ];

  test('the slices and their arguments are those of gameSlices', () {
    expect(lines(declaredSlices(d)), lines(gameSlices));
  });

  test('the female Jesse\'s overlays are those of femaleSlices', () {
    expect(lines(declaredOptionSlices(d)), lines(femaleSlices(gameSlices)));
  });
}
