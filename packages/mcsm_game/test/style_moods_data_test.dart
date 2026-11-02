@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// The Ep101 episode slice: `$MCSM_EP101_SLICE`, or its place on the drive.
final episodePath =
    Platform.environment['MCSM_EP101_SLICE'] ??
    mcsmPath('converted/s1/slices/ep101');

/// Petra's left brow joint (AG_BrowLeft) on skM1_petra.
const _browLeft = 'bac69b30b7c577b6';

/// The mine's moods come from style values in nested chores: the opening
/// credits' `env_wildernessMine_cs_bridgeEscape_26.chore` keys none itself,
/// its moods sit in the nested `env_wildernessMine_bridgeEscapeFalling2`
/// (Petra FearX from 29.58 s); a master cut such as the scene's opening
/// `(9-4 ) env_wildernessMine_cs_tunnelPassage_33.chore` plays the nested
/// original holding them. AddAnimation registers them all (0x95fef1–
/// 0x95ff81 over the agent instance's mixers, which carry a nested mixer's
/// flags, 0x7e09a5–0x7e09b6), so the guide's idle drives the face. Footage
/// `ep101-gamezard-1975-2050s.mp4` at 66 s ("Art direction by"): Petra
/// falls with her mouth open and brows up, not the NormalA face.
void main() {
  final skip = File('$episodePath/manifest.json').existsSync()
      ? false
      : 'no episode slice at $episodePath';

  late GameSession s;
  setUp(() {
    s = GameSession(episodePath, log: (_) {}, timeSeed: fixedTimeSeed)
      ..bootDebugScene('Minecraft101', 'WildernessMine')
      ..controls.focused = true;
  });

  List<String> idles(String agent) => [
    for (final i in s.runtime.engine.playing)
      if (i.controller.priority > -1000 &&
          i.controller.priority < 0 &&
          i.data.name.startsWith('skM1_idle_') &&
          i.agents.any((a) => a.sceneAgent == agent))
        i.data.name,
  ];

  bool playing(String file) =>
      s.runtime.engine.playing.any((i) => i.data.name == file);

  test(
    'the opening master cut plays its nested original\'s moods',
    () {
      while (s.runtime.time < 60 &&
          !playing('(9-4 ) env_wildernessMine_cs_tunnelPassage_33.chore')) {
        s.tick(1 / 30);
      }
      for (var i = 0; i < 60; i++) {
        s.tick(1 / 30);
      }
      // The cut's original keys both faces' moods (Jesse FearA, Petra SternA
      // here) through the JESSE / PETRA guides.
      final mood = RegExp(r'^skM1_idle_(jesse|petra)[A-Z][a-z]+[AX]\.chore$');
      expect(idles('Jesse'), contains(matches(mood)));
      expect(idles('Petra'), contains(matches(mood)));
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 10)),
  );

  test(
    'the credits fall: Petra wears FearX from bridgeEscapeFalling2 '
    '(open mouth, raised brows), not the NormalA face',
    () {
      while (s.runtime.time < 60 &&
          !(s.scenes.scene('adv_wildernessMine')?.active ?? false)) {
        s.tick(1 / 30);
      }
      for (var i = 0; i < 30; i++) {
        s.tick(1 / 30);
      }
      // Quiet the scene's own dialog and cutscene (their removal releases the
      // style owners, as the dialog does between nodes), then play the
      // credits' cutscene as its dialog node does.
      s.stopAllDialogs();
      for (final i in [...s.runtime.engine.playing]) {
        if (i.controller.priority >= 9900) i.controller.kill();
      }
      s.tick(1 / 30);
      s.lua.sm.doString(
        'ChorePlay("env_wildernessMine_cs_bridgeEscape_26.chore")',
      );
      // 31.2 s into it: the dump's moment, footage 66 s.
      final t0 = s.runtime.time;
      while (s.runtime.time < t0 + 31.2) {
        s.tick(1 / 30);
      }
      expect(playing('env_wildernessMine_cs_bridgeEscape_26.chore'), isTrue);
      expect(idles('Petra'), contains('skM1_idle_petraFearX.chore'));
      final st = s.runtime.states['Petra']!;
      // petra_face_moodFearX's mouth (Mouth.lua shows the "O" mesh) and its
      // brow, not NormalA's "Default" and rest brow.
      expect(st.properties['Speaker - Mouth Shape'], 'O');
      expect(st.pose[_browLeft]!.rotation.z.abs(), greaterThan(0.05));
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
