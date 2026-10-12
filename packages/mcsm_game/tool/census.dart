// Boots a slice headless (engine init, then the slice entry) and reports the
// engine functions the Lua called (bound or stubbed), the dev log and the
// active scenes: `dart run tool/census.dart <slice> [frames] [script]`.
import 'package:mcsm_game/mcsm_game.dart';

void main(List<String> args) {
  final log = <String>[];
  final s = GameSession(args[0], log: log.add, time: () => 0);
  final frames = args.length > 1 ? int.parse(args[1]) : 300;
  s.initEngine();
  s.seedSliceEntry(script: args.length > 2 ? args[2] : 'ForestTreehouse.lua');
  for (var i = 0; i < frames; i++) {
    s.tick();
  }
  final cov = s.lua.api.coverage();
  final called = cov.entries.where((e) => e.value.$1 > 0).toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  print(
    'called ${called.length} (bound ${called.where((e) => e.value.$2).length})',
  );
  for (final e in called) {
    print('${e.value.$2 ? 'B' : '-'} ${e.value.$1.toString().padLeft(6)} ${e.key}');
  }
  print('--- log (${log.length})');
  for (final l in log.where((l) => !l.endsWith('not implemented')).take(120)) {
    print(l);
  }
  print('active: ${s.scenes.active.map((x) => x.name).join(', ')}');
  print('dialogs: ${s.dlg.instanceIds.toList()}');
}
