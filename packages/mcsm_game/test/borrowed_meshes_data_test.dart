@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// The meshes that the mods of Lectern borrow from another episode. An episode
/// sees only its own files of the season, so each texture of a borrowed mesh has
/// to be there or borrowed too. A mesh without one draws black.
void main() {
  /// The textures that the mesh [f] names.
  Set<String> texturesOf(GameFile f) {
    final head = f.range(0, 20);
    final size = ByteData.sublistView(head).getUint32(12, Endian.little);
    final json = jsonDecode(utf8.decode(f.range(20, 20 + size))) as Map;
    return {
      for (final i in json['images'] as List? ?? const [])
        if ((i as Map)['uri'] case final String uri)
          'textures/${uri.split('/').last}',
    };
  }

  test('a borrowed mesh has all of its textures', () {
    final player = Directory.systemTemp.createTempSync('borrowed');
    addTearDown(() {
      PlayerMods.root = null;
      SliceOverlays.forgetAll();
      player.deleteSync(recursive: true);
    });
    var seen = 0;
    for (final mod in Directory('${mcsmRepo()}/mods').listSync()) {
      if (mod is! Directory) continue;
      for (final d in mod.listSync()) {
        final list = File('${d.path}/${PlayerMods.borrowFile}');
        final ep = baseNameOf(slashed(d.path));
        if (!ep.startsWith('ep') || !list.existsSync()) continue;
        final meshes = {
          for (final b in readModBorrows(list.readAsStringSync()))
            for (final f in b.files)
              if (f.startsWith('meshes/')) f,
        };
        if (meshes.isEmpty) continue;
        File('${player.path}/${PlayerMods.stateFile}').writeAsStringSync(
          jsonEncode({
            'mods': [
              {'id': baseNameOf(slashed(mod.path)), 'on': true},
            ],
          }),
        );
        PlayerMods.root = player.path;
        final name = ep.contains('_') ? ep : '${ep}_male';
        final slice = convertedSlice(
          name,
          season: ep.startsWith('ep1') ? 's1' : 's2',
        );
        if (!SliceOverlays.playable(slice)) continue;
        for (final m in meshes) {
          final file = sliceGameFile(slice, m);
          expect(file, isNotNull, reason: '$name $m');
          for (final t in texturesOf(file!)) {
            seen++;
            expect(
              sliceGameFile(slice, t),
              isNotNull,
              reason: '$t of $m is not in $name',
            );
          }
        }
        PlayerMods.root = null;
      }
    }
    if (seen == 0) markTestSkipped('no slice with a borrowed mesh');
  });
}
