// Boots a slice headless and reports the engine functions the Lua called
// (bound or stubbed) and the dev log: `dart run tool/census.dart <slice>
// [script] [frames]`.
import 'package:mcsm_game/mcsm_game.dart';

void main(List<String> args) {
  final log = <String>[];
  final s = GameSession(args[0], log: log.add);
  s.loadScript(args.length > 1 ? args[1] : 'EpisodeBoot.lua');
  final frames = args.length > 2 ? int.parse(args[2]) : 300;
  for (var i = 0; i < frames; i++) {
    s.tick();
  }
  final cov = s.lua.api.coverage();
  final called = cov.entries.where((e) => e.value.$1 > 0).toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  print('called ${called.length} (bound ${called.where((e) => e.value.$2).length})');
  for (final e in called) {
    print('${e.value.$2 ? 'B' : '-'} ${e.value.$1.toString().padLeft(6)} ${e.key}');
  }
  print('--- log (${log.length})');
  for (final l in log.where((l) => !l.endsWith('not implemented')).take(80)) {
    print(l);
  }
  print('active: ${s.scenes.active.map((x) => x.name).join(', ')}');
}
