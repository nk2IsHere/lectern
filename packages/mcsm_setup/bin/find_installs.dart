// Prints the installs that the setup finds on this computer and the result
// of each one's checks. `--checkout=<dir>` adds a checkout's s1/ and s2/,
// and each further argument is a folder to check as one the player chose.
import 'dart:io';

import 'package:mcsm_setup/mcsm_setup.dart';

Future<void> main(List<String> args) async {
  String? checkout;
  final chosen = <String>[];
  for (final a in args) {
    if (a.startsWith('--checkout=')) {
      checkout = a.substring('--checkout='.length);
    } else {
      chosen.add(a);
    }
  }
  final watch = Stopwatch()..start();
  final found = findInstalls(SetupHost.current(checkout: checkout));
  stdout.writeln(
    'search: ${found.length} found in ${watch.elapsedMilliseconds} ms',
  );
  for (final (dir, store) in [
    for (final c in found) (c.dir, c.store.label),
    for (final d in chosen) (d, 'chosen'),
  ]) {
    watch.reset();
    final r = await checkInstall(dir);
    stdout.writeln(
      '${r.season?.season ?? '-'} $store $dir: '
      '${r.usable ? 'usable' : 'refused'}, ${r.archives} archives, '
      'build ${r.build?.version ?? 'unknown'}, ${watch.elapsedMilliseconds} ms',
    );
    for (final c in r.checks) {
      stdout.writeln('  ${c.check.name}: ${c.state.name}');
    }
    if (r.message case final m?) stdout.writeln('  $m');
  }
}
