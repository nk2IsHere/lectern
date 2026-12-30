// The kind of the frames that a mod's last pass gets. Season Two's hold linear
// light only with the range above white.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lectern_mod/host.dart';
import 'package:mcsm_player/src/app/mods/programs/mod_player.dart';
import 'package:mcsm_player/src/app/mods/programs/window_display.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final (extended, baked, expected) in [
    (false, false, true),
    (true, false, false),
    (true, true, true),
  ]) {
    test('extended range $extended, display values of the season $baked', () {
      final part = _Pass(extended: extended);
      final mod = ModPlayer(
        'a',
        (orders) => PlayerHost.direct(
          () => part,
          orders,
          folders: const ModFolders(own: '', data: '', cache: ''),
        ),
        folder: '',
        window: WindowDisplay(offscreen: true),
      );
      addTearDown(mod.leave);
      mod.optionsChanged(const {});
      mod.renderPrefs(const {});
      final renderer = mod.open(displayValues: baked);
      expect(renderer.next(1), isNotNull);
      expect(part.got, expected);
      renderer.close();
    });
  }
}

final class _Pass extends Player {
  _Pass({required this.extended});

  final bool extended;
  bool? got;

  @override
  bool get drawsLast => true;

  @override
  LastPass get lastPass => LastPass(
    program: 'a/a.frag',
    block: 'A',
    look: {if (extended) 'Render - Extended Range': '1'},
  );

  @override
  Uint8List drawFrame(Frame frame) {
    got = frame.displayValues;
    return Uint8List(16);
  }
}
