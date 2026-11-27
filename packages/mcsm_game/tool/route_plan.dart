/// One frame's plan built headless from a slice's session, as the player
/// builds it, by the builder of the slice's season: the exe passes'
/// (EffectPasses, an S2 slice: src/frame_route_plan.dart, its options
/// there) or the Telltale effects' (LookPasses, an S1 slice:
/// src/look_route_plan.dart). `--out=<dir>` writes the plan for the player's
/// `--plan-replay`.
/// ```
/// dart run tool/route_plan.dart --slice=<dir> …
/// ```
library;

import 'dart:io';

import 'src/frame_route_plan.dart';
import 'src/look_route_plan.dart';

Future<void> main(List<String> args) async {
  final slice = [
    for (final a in args)
      if (a.startsWith('--slice=')) a.substring(8),
  ].firstOrNull;
  if (slice == null) {
    stdout.writeln('usage: route_plan.dart --slice=<dir> … (see tool/src/)');
    return;
  }
  final manifest = File('$slice/manifest.json');
  final s2 =
      manifest.existsSync() &&
      RegExp(r'"season"\s*:\s*"s2"').hasMatch(manifest.readAsStringSync());
  if (s2) {
    frameRoutePlan(args);
  } else {
    await lookRoutePlan(args);
  }
}
