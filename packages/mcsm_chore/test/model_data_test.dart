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

  test('every treehouse chore loads, with typed resources', () {
    final files = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.chore.json'))
        .toList();
    // The 4d re-slice adds the chores the game's Lua names by string
    // (dialog UI timers, and chores of later scenes the scripts mention);
    // 4e adds the pause menu's widget template scenes.
    expect(files, hasLength(2733)); // with the style guides' idles (sp4e)
    final kinds = <ResourceKind, int>{};
    var embedded = 0;
    // Control value types not modelled yet (pose blocks, compressed path
    // blocking); the chores that carry them belong to later scenes.
    final unmodelled = <String, List<String>>{};
    for (final f in files) {
      final raw = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
      final root = raw['root'] as Map<String, Object?>;
      final ChoreData c;
      try {
        c = ChoreData.load(f.path);
      } on FormatException catch (e) {
        final m = RegExp(r'control value type (\w+)').firstMatch(e.message);
        expect(m, isNotNull, reason: e.message);
        (unmodelled[m![1]!] ??= []).add(f.uri.pathSegments.last);
        continue;
      }
      expect(c.resources, hasLength(root['mNumResources']), reason: f.path);
      expect(c.agents, hasLength(root['mNumAgents']), reason: f.path);
      for (final r in c.resources) {
        kinds[r.kind] = (kinds[r.kind] ?? 0) + 1;
        if (r.embedded && r.kind == ResourceKind.chore) {
          expect(r.embeddedChore, isNotNull, reason: '${f.path} ${r.nameCrc}');
          embedded++;
        }
      }
    }
    printOnFailure('$kinds');
    // SoundData (.wav) handles in later scenes' chores (not modelled).
    expect(kinds[ResourceKind.other], 9, reason: '$kinds');
    expect(
      {for (final e in unmodelled.entries) e.key: e.value.length},
      {'SkeletonPoseValue': 45, 'CompressedPathBlockingValue': 19},
    );
    expect(
      unmodelled.values.expand((l) => l).where((f) => f.contains('treeHouse')),
      isEmpty,
    );
    expect(embedded, 173);
  }, skip: skip);

  test('cs_treeHouse_1: 139 resources, 25 agents, 3 lines, 9 sounds', () {
    final c = ChoreData.load(
      '${dir.path}/env_forestTreehouse_cs_treeHouse_1.chore.json',
    );
    expect(c.resources, hasLength(139));
    expect(c.agents, hasLength(25));
    int count(ResourceKind k) => c.resources.where((r) => r.kind == k).length;
    expect(count(ResourceKind.languageRes), 3);
    expect(count(ResourceKind.soundEvent), 9);
  }, skip: skip);
}
