@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/menu/game_catalog.dart';
import 'package:mcsm_player/src/app/menu/menu_service.dart';

/// Deletions of saves and playthroughs by the season's own Lua, each on a
/// copy of a season's store.
void main() {
  final catalog = readCatalog();
  final slice = catalog[1]?.firstOrNull?.path;
  final owner = mcsmPath('saves/default');
  final ready =
      slice != null &&
      File('$owner/bundles/_saveslot1_autosave.bundle.json').existsSync();

  String copy([String? from]) {
    final tmp = Directory.systemTemp.createTempSync('mcsm_delete');
    addTearDown(() => tmp.deleteSync(recursive: true));
    Process.runSync('cp', ['-a', '${from ?? owner}/.', tmp.path]);
    return tmp.path;
  }

  Map<String, Object?> index(String store) =>
      jsonDecode(File('$store/store.json').readAsStringSync())
          as Map<String, Object?>;

  Set<String> files(String store, String dir) => {
    if (Directory('$store/$dir').existsSync())
      for (final f in Directory('$store/$dir').listSync())
        f.uri.pathSegments.last,
  };

  test(
    'a playthrough goes with its saves, its slot, its event log and their '
    'previews, and the other playthroughs stay',
    () async {
      final store = copy();
      final before = await readMenuSeason(slice!, store, const []);
      final slots = {for (final s in before.saves) s.slot}.toList()..sort();
      expect(slots.length, greaterThan(1), reason: 'needs two playthroughs');
      final gone = slots.last, kept = slots.first;
      final stem = gone.replaceAll('.bundle', '');
      final keptFiles = files(store, 'bundles')
        ..removeWhere((f) => f.startsWith('_${stem}_') || f.startsWith(stem));
      await deleteMenuSaves(slice, store, slot: gone);
      final after = await readMenuSeason(slice, store, const []);
      expect(after.saves.where((s) => s.slot == gone), isEmpty);
      expect(
        after.saves.where((s) => s.slot == kept).length,
        before.saves.where((s) => s.slot == kept).length,
      );
      expect(files(store, 'bundles'), keptFiles);
      expect(
        files(store, 'estores'),
        isNot(contains('_${stem}_id.estore.json')),
      );
      expect(
        files(store, 'previews').where((f) => f.startsWith('_${stem}_')),
        isEmpty,
      );
      final i = index(store);
      expect(
        (i['locations'] as Map).keys.where((k) => '$k'.contains(stem)),
        isEmpty,
      );
      expect((i['created'] as List).where((k) => '$k'.contains(stem)), isEmpty);
      expect(after.finished.containsKey(gone), isFalse);
    },
    skip: !ready,
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'a single save goes, and the newest one of its playthrough moves the '
    'slot\'s metadata to the save before it',
    () async {
      final store = copy();
      final before = await readMenuSeason(slice!, store, const []);
      final slot = before.saves.first.slot;
      final own = [
        for (final s in before.saves)
          if (s.slot == slot) s,
      ]..sort((a, b) => a.serial.compareTo(b.serial));
      final newest = own.last;
      final slotFile = File('$store/bundles/$slot.json');
      final slotBefore = slotFile.readAsStringSync();
      await deleteMenuSaves(slice, store, slot: slot, save: newest.bundle);
      final after = await readMenuSeason(slice, store, const []);
      expect(after.saves.where((s) => s.bundle == newest.bundle), isEmpty);
      expect(after.saves.length, before.saves.length - 1);
      expect(
        File('$store/bundles/${newest.bundle}.json').existsSync(),
        isFalse,
      );
      expect(
        (index(store)['locations'] as Map).containsKey(newest.bundle),
        isFalse,
      );
      // SaveLoad_Delete's updateMetadataAfterDelete and Save(slot).
      expect(slotFile.readAsStringSync(), isNot(slotBefore));
    },
    skip: !ready,
    timeout: const Timeout(Duration(minutes: 3)),
  );

  final nextStore = mcsmPath('saves/s2');
  final nextSlice = catalog[2]?.firstOrNull?.path;
  test(
    'S2\'s own SaveLoad_DeleteSlot deletes a playthrough of its store',
    () async {
      final store = copy(nextStore);
      final before = await readMenuSeason(nextSlice!, store, const []);
      final slot = before.saves.first.slot;
      final stem = slot.replaceAll('.bundle', '');
      await deleteMenuSaves(nextSlice, store, slot: slot);
      final after = await readMenuSeason(nextSlice, store, const []);
      expect(after.saves.where((s) => s.slot == slot), isEmpty);
      expect(files(store, 'bundles').where((f) => f.contains(stem)), isEmpty);
      expect(files(store, 'estores').where((f) => f.contains(stem)), isEmpty);
    },
    skip: nextSlice == null || !Directory('$nextStore/bundles').existsSync(),
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
