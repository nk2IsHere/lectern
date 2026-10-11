@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:test/test.dart';

import 'support/slice.dart';

void main() {
  final dir = Directory('$slicePath/json/chore');
  final skip = dir.existsSync() ? false : 'no slice at $slicePath';

  test('every treehouse chore instantiates and updates over its length', () {
    final missing = <String>{};
    ChoreData? load(String f) {
      final p = '${dir.path}/$f.json';
      if (File(p).existsSync()) return ChoreData.load(p);
      missing.add(f);
      return null;
    }

    var nested = 0;
    final problems = <String>[];
    void check(ChoreInst i) {
      for (final b in i.bindings) {
        if (!b.timeSynced) {
          // A negative length (the -100000 sentinel) holds at 0.
          final len = b.controller.length < 0 ? 0 : b.controller.length;
          expect(b.time, inInclusiveRange(0, len), reason: i.data.name);
        }
        expect(b.contribution.isFinite, isTrue, reason: i.data.name);
        if (b.nested case final n?) {
          nested++;
          check(n);
        }
      }
    }

    final files = dir.listSync().whereType<File>().toList();
    for (final f in files) {
      final i = ChoreInst(ChoreData.load(f.path), loader: load);
      problems.addAll(i.problems);
      i.controller
        ..play()
        ..advance(0);
      for (final k in [0.0, 0.25, 0.5, 0.75, 1.0]) {
        i.controller.time = i.data.length * k;
        i.update();
        check(i);
      }
    }
    printOnFailure('missing nested chores: $missing');
    printOnFailure('problems: $problems');
    // References the manifest lists as unresolved (outside this episode's
    // boot) are named and skipped, as the game would (spec "Error handling");
    // anything else is a problem.
    final manifest =
        jsonDecode(File('$slicePath/manifest.json').readAsStringSync()) as Map;
    final unresolved = {
      for (final u in (manifest['unresolved'] as List).cast<Map>())
        u['ref'] as String,
    };
    expect(
      problems.where((p) => !unresolved.any((u) => p.contains(u))),
      isEmpty,
    );
    expect(nested, greaterThan(0));
    // Chore references outside the boot are unresolved in the manifest.
    expect(missing.length, lessThan(20), reason: '$missing');
  }, skip: skip);
}
