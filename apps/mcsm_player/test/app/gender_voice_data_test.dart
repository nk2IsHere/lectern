@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

final _slice =
    Platform.environment['MCSM_SLICE'] ??
    convertedSlice('adv_forestTreehouse', season: 's1');
final _route = '${Directory.current.path}/tool/routes/adv_forestTreehouse.json';

class _Recorder implements AudioSink {
  final log = <(double?, AudioCommand)>[];
  @override
  void command(AudioCommand c, {double? at}) => log.add((at, c));
}

/// Jesse's NV grunts follow `logic_game.logic_genderSFX`, which S1's own
/// PlayerChoice.lua sets from `Player Choice` (4 = male → 1). At 1 the
/// NV_Jesse_* events play their NV_Jesse_* group and silence NV_JesseF_*.
void main() {
  final skip = (overlayGameFile(_slice, 'manifest.json') != null)
      ? false
      : 'no slice at $_slice';

  test(
    'male Jesse: every NV_Jesse grunt (push-ups, punchIt, the opening) '
    'gets logic_genderSFX 1 from logic_game',
    () {
      final s = GameSession(_slice, log: (_) {}, timeSeed: fixedTimeSeed)
        ..boot()
        ..controls.focused = true;
      final audio = SliceAudio.load(_slice);
      final r = _Recorder();
      final bridge = AudioBridge(
        s.runtime,
        audio.banks,
        r,
        symbols: audio.symbols,
        agentLive: (n) => s.scenes.findAgent(n)?.alive ?? false,
      );
      final script = InputScriptRunner(
        s,
        InputScript.parse(File(_route).readAsStringSync()),
      );
      final pilot = Autopilot(s);
      while (s.sliceEnded == null && s.runtime.time < 640) {
        script.beforeTick();
        pilot.beforeTick();
        s.tick(1 / 30);
        bridge.update();
      }
      expect(s.runtime.properties('logic_game')['logic_genderSFX'], 1.0);
      final jesse = <int, (double, String)>{};
      final gender = <int, double>{};
      for (final (t, c) in r.log) {
        if (c is StartEvent && c.path.contains('/Jesse/NV_Jesse_')) {
          jesse[c.id] = (t!, c.path);
        } else if (c is SetParameter && c.name == 'logic_genderSFX') {
          gender[c.id] = c.value;
        }
      }
      // The push-ups (action_pushUp_1 ~388–397 s) and the tree beat's grunt.
      final pushUps = jesse.values
          .where((e) => e.$2.endsWith('NV_Jesse_Pushup_Up') && e.$1 > 385)
          .length;
      expect(pushUps, greaterThanOrEqualTo(6));
      expect(
        jesse.values.where((e) => e.$2.endsWith('NV_Jesse_Attack_Large')),
        isNotEmpty,
      );
      expect(jesse.length, greaterThan(20));
      for (final MapEntry(key: id, value: (t, path)) in jesse.entries) {
        expect(gender[id], 1.0, reason: '$path at ${t.toStringAsFixed(2)} s');
      }
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
