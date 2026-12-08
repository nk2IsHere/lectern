@Tags(['gamedata'])
library;

import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart' show gameDeclarations;
import 'package:mcsm_tool/src/slice/episode_profile.dart';
import 'package:mcsm_tool/src/slice/slice_choice_logs.dart';
import 'package:mcsm_tool/src/slice/slice_job.dart' show VfsSliceInput;
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

String? _s1() {
  final path = Platform.environment['MCSM_S1'] ?? '../../s1';
  return Directory('$path/Archives').existsSync() ? path : null;
}

void main() {
  final dir = _s1();

  test('Ep102 carries generatedLog101A/B; their Ep101 choices differ', () {
    final inst = GameInstall.open(dir!, seasons: baseProfiles());
    final profile = episodeProfile(
      inst,
      'Minecraft102',
      registry: MetaTypeRegistry.s1,
    );
    final vfs = profile.mount(inst);
    addTearDown(vfs.close);
    final syms = MapSymbolNames([
      for (final c in vfs.allCopies()) c.first.name,
    ]);
    final input = VfsSliceInput(vfs, syms);
    final number = episodeNumberOf(input.root, syms.nameOf, 'Minecraft102');
    expect(number, 102);
    final logs = generatedChoiceLogs(
      number!,
      (n) => vfs.resolve(n) == null ? null : syms.nameOf(crc64OfName(n)),
      episodes: gameDeclarations().episodesOf('s1'),
    );
    expect(logs, ['generatedLog101A.estore', 'generatedLog101B.estore']);
    // Ep101 has no earlier episode to read.
    expect(
      generatedChoiceLogs(
        101,
        (n) => n,
        episodes: gameDeclarations().episodesOf('s1'),
      ),
      isEmpty,
    );

    // "Episode 101 - Chose Ellie" (persistent.prop) is this node's GUID.
    final ellie = crc64OfName('{A19E45F5-FEDB-4F8C-9F2C-0E9F37D726BC}');
    final edn = hex64(crc64OfName('Executing Dialog Node'));
    for (final (log, events, chose) in [
      (logs[0], 2183, false),
      (logs[1], 2085, true),
    ]) {
      final f = input.file(log)!;
      final store = f.root as MetaObject;
      final pages = eventStorePages(store, syms.nameOf);
      expect(pages, hasLength(3));
      final j = eventStoreJson(log, store, [
        for (final p in pages) input.file(p)!.root as MetaObject,
      ], MapSymbolNames(f.debugStrings ?? const []));
      final list = (j['events'] as List).cast<Map>();
      expect(list, hasLength(events), reason: log);
      // Store order: ids rise except where an event stored inside an
      // open one precedes it.
      final ids = [for (final e in list) e['id'] as int];
      expect(ids.toSet(), hasLength(ids.length));
      final nodes = {
        for (final e in list)
          for (final d in (e['data'] as List).cast<Map>())
            if ((d['key'] as Map)['sym'] == edn)
              for (final v in (d['values'] as List).cast<Map>()) v['sym'],
      };
      expect(nodes.contains(hex64(ellie)), chose, reason: log);
    }
  }, skip: dir == null ? 'no s1 install' : false);
}
