import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui_mod_screens/src/play/play_assets.dart';
import 'package:prismarine_assets/prismarine_assets.dart';

void main() {
  testWidgets('a texture pack replaces a picture of play while it is on', (
    tester,
  ) async {
    final dir = slashed(Directory.systemTemp.createTempSync('play').path);
    addTearDown(() {
      PlayerMods.root = null;
      Directory(dir).deleteSync(recursive: true);
    });
    void write(String rel, String text) => File('$dir/$rel')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
    void texture(String rel, int size) => File('$dir/$rel/ui_prompt.ktx2')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(
        encodeKtx2(
          format: Ktx2Format.rgba8,
          width: size,
          height: size,
          levels: [Uint8List(size * size * 4)],
        ),
      );
    write('game/s2/metadata.yml', 'dependencies: []\n');
    write(
      'mods/pack/metadata.yml',
      'title: Pack\napi: 1\ndependencies: [s2]\n',
    );
    // The sizes tell the two apart.
    texture('game/s2/textures', 4);
    texture('mods/.prepared/pack/textures', 8);
    final roots = ['$dir/game/s2'];

    Future<int> shown() async {
      final a = PlayAssets.of(roots);
      await a.preload(textures: ['ui_prompt']);
      return a.image('ui_prompt')!.width;
    }

    await tester.runAsync(() async {
      PlayerMods.shipped = false;
      PlayerMods.root = '$dir/mods';
      expect(await shown(), 4);
      expect(identical(PlayAssets.of(roots), PlayAssets.of(roots)), isTrue);
      PlayerMods.setOn('pack', true);
      expect(await shown(), 8);
      PlayerMods.setOn('pack', false);
      expect(await shown(), 4);
    });
  });
}
