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
    // 4f: + ui_struggle/ui_action and the Lua-built families (montage).
    // 2026-10-31 re-slice (a253673d): + the crafting grid chores,
    // Struggle, the free run's tiling chores and ui_closingCredits103.
    expect(files, hasLength(2830));
    final kinds = <ResourceKind, int>{};
    var embedded = 0;
    // Control value types not modelled (none since SkeletonPoseValue and
    // CompressedPathBlockingValue, research/2026-10-14 REPORT-compressed-
    // path-blocking).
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
    expect(kinds[ResourceKind.other], 10, reason: '$kinds');
    expect({for (final e in unmodelled.entries) e.key: e.value.length}, {});
    // The 19 chores with walk paths: 13 path blocking agent resources.
    expect(kinds[ResourceKind.pathBlocking], 13);
    // + 20 in the 19 walk-path chores (14 of them their empty Loco chores).
    expect(embedded, 204);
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

  // A master cut's chore references name the original by file, or a sibling
  // cut of the same owner by its name CRC (mFlags 0x2000, no file, no
  // embedded chore; REPORT-montage-bugs S1): every one resolves.
  test(
    'every master cut\'s chore reference resolves (file or sibling cut)',
    () {
      final unresolved = <String>[];
      var siblings = 0;
      for (final f in dir.listSync().whereType<File>()) {
        if (!f.path.endsWith('.chore.json')) continue;
        final ChoreData c;
        try {
          c = ChoreData.load(f.path);
        } on FormatException {
          continue;
        }
        final (master, _) = c.masterCut;
        if (identical(master, c)) continue;
        for (final r in master.resources) {
          if (r.kind != ResourceKind.chore) continue;
          if (r.embeddedChore != null) continue;
          if (r.file != null) continue; // by file (absent ones are reported)
          if (master.cutNamed(r.handleCrc) == null) {
            unresolved.add('${c.name}: ${r.handleCrc}');
          } else {
            siblings++;
          }
        }
      }
      expect(unresolved, isEmpty);
      expect(siblings, greaterThanOrEqualTo(2)); // the sheep and punchIt cuts
    },
    skip: skip,
  );
}
