// The digest of each plan that the build isolate builds: with
// MCSM_BUILD_DIGESTS=<file> a line `digest t=<time> frame=<frame> <digest>`
// for each build, as route_plan's --digests, and with
// MCSM_BUILD_DIGEST_AT=<t>,… the digest of each part of the first plan
// built at or after each of those game times, as route_plan's
// --part-digests.
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:prismarine_frame/prismarine_frame.dart';

final _path = Platform.environment['MCSM_BUILD_DIGESTS'];
final _at = <double>[
  for (final t in (Platform.environment['MCSM_BUILD_DIGEST_AT'] ?? '').split(
    ',',
  ))
    ?double.tryParse(t),
];

// alloc-cold: a check, on with MCSM_BUILD_DIGESTS
/// Writes the digests of [plan], built over [view], when asked for.
void writeBuildDigest(GameView view, FramePlan? plan) {
  final path = _path;
  if (path == null || plan == null) return;
  final t = view.clock;
  final out = StringBuffer(
    'digest t=${t.toStringAsFixed(4)} frame=${view.frame} ${planDigest(plan)}\n',
  );
  if (_at.isNotEmpty && t >= _at.first) {
    _at.removeAt(0);
    planPartDigests(
      plan,
    ).forEach((k, v) => out.writeln('part t=${t.toStringAsFixed(4)} $k $v'));
  }
  File(path).writeAsStringSync('$out', mode: FileMode.append);
}
