// Boots a slice headless for N frames, then runs a Lua snippet on the main
// state and prints what it `rec`s and the dev log lines it caused:
// `dart run tool/eval.dart <slice> <frames> '<lua>' [--episode]` (--episode:
// a new game as the menu starts it, else the slice entry).
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart';

void main(List<String> args) {
  final log = <String>[];
  final s = GameSession(
    args[0],
    log: log.add,
    timeSeed: fixedTimeSeed,
    onNewLua: (ctx) => ctx.vm.globals.set(
      'rec',
      LuaNative((L) {
        final n = L.getTop();
        print(
          [for (var i = 1; i <= n; i++) L.toLString(i) ?? 'nil'].join('\t'),
        );
        return 0;
      }, 'rec'),
    ),
  );
  if (args.contains('--episode')) {
    s.bootEpisode(s.bootEpisodeSet);
  } else {
    s.initEngine();
    s.seedSliceEntry();
  }
  for (var i = 0; i < int.parse(args[1]); i++) {
    s.tick();
  }
  final before = log.length;
  s.runMain(args[2]);
  log.skip(before).forEach(print);
}
