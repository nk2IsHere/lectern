import 'package:prismarine_debug/prismarine_debug.dart';

/// Returns the README lines for [f] of an issue in [dir]. They are the
/// commands that re-render it at full quality and write its state, both by
/// exact replay of the dump's route. [camera] is the free camera's place as
/// `--free-camera` takes it.
List<String> issueReplay(String dir, IssueFrame f, {String? camera}) => [
  '  full quality: prismarine run --app=apps/mcsm_player -- --route=$dir/route.jsonl '
      '--start-at=t:${_lead(f.meta.time)} --capture=$dir/full '
      '--at=${f.meta.time.toStringAsFixed(3)}'
      '${camera == null ? '' : ' --free-camera=$camera'}',
  '  its state:    prismarine run --app=apps/mcsm_player -- --route=$dir/route.jsonl '
      '--start-at=t:${_lead(f.meta.time)} '
      '--dump-at=${f.meta.time.toStringAsFixed(3)}',
];

/// Where a replay starts before [t]: 3 s ahead, so the scene has loaded.
String _lead(double t) => (t > 3 ? t - 3 : 0.0).toStringAsFixed(3);
