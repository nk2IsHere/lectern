@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_runtime/d1.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:test/test.dart';

import 'support/slice.dart';

class Recorder implements AudioSink {
  final log = <(double?, AudioCommand)>[];
  @override
  void command(AudioCommand c, {double? at}) => log.add((at, c));
}

void main() {
  final skip = File('$slicePath/manifest.json').existsSync()
      ? false
      : 'no slice at $slicePath';

  // The Exchange plays cs_treeHouse_1's master cut: its music, ambience and
  // VOX keys (priority 100000) beat the nested original's, and the original's
  // times shift + 4.5 s (REPORT-opening §6, §7.5).
  test('D1 through the bridge: the master cut\'s music at 0.544 s, the '
      'treehouse reverb from frame 0, Olivia\'s line at 10.53 s with its '
      'voice, ambience, emitters; unresolved symbols named once', () async {
    final rt = Runtime(SliceIndex(slicePath));
    final audio = SliceAudio.load(slicePath);
    final rec = Recorder();
    final bridge = AudioBridge(rt, audio.banks, rec, symbols: audio.symbols);
    // No Lua here: PlayerChoice.lua OnLogicReady's write for the slice's
    // male Jesse (Player Choice 4).
    rt.properties('logic_game')['logic_genderSFX'] = 1.0;
    final task = rt.scheduler.start(() => runD1(rt));
    while (!task.isDone && rt.time < 90) {
      await rt.tick(1 / 60);
      bridge.update();
    }
    const frame = 1 / 60;
    // D1 plays no event whose sound depends on its 3D position.
    expect(rec.log.map((e) => e.$2).whereType<SetSpatial>(), isEmpty);
    (double, T) first<T extends AudioCommand>(bool Function(T c) where) {
      final hit = rec.log.firstWhere((e) => e.$2 is T && where(e.$2 as T));
      return (hit.$1!, hit.$2 as T);
    }

    final (tm, music) = first<StartEvent>(
      (s) => s.path == 'event:/Music/101/mus_autoChickenFarm',
    );
    expect(tm, closeTo(0.544, 2 * frame));
    double lastParam(int id, String name) => rec.log
        .map((e) => e.$2)
        .whereType<SetParameter>()
        .lastWhere((p) => p.id == id && p.name == name)
        .value;
    expect(lastParam(music.id, 'track 1 vol'), 1.0);
    // The master cut ramps the music 0 → 0.1333 over 0.828–3.619 s.
    final mv = rec.log
        .where((e) => e.$1! <= 5)
        .map((e) => e.$2)
        .whereType<SetVolume>()
        .lastWhere((v) => v.id == music.id);
    expect(mv.volume, closeTo(0.1333, 1e-3));

    final (tr, verb) = first<StartSnapshot>(
      (s) => s.path == 'snapshot:/101 Reverbs/jesseTreehouse',
    );
    expect(tr, lessThanOrEqualTo(2 * frame + 1e-9));
    final vi = rec.log
        .map((e) => e.$2)
        .whereType<SetSnapshotParameter>()
        .firstWhere((p) => p.id == verb.id);
    expect(vi.value, closeTo(30, 1e-3));

    // The narrator line borrows recording 367078220 (its mhVoiceData;
    // REPORT-opening §1): the voice is that file, not <id>.mp3.
    final (tn, narrator) = first<StartEvent>((s) => s.voice == '367078220.mp3');
    expect(narrator.path, 'event:/Langs/Character 2D');
    expect(tn, closeTo(2.355, 2 * frame + 1e-9));
    final (tv, voice) = first<StartEvent>((s) => s.voice == '367345665.mp3');
    expect(voice.path, 'event:/Langs/Character 2D');
    expect(tv, closeTo(10.53, 2 * frame + 1e-9));
    final vv = rec.log
        .map((e) => e.$2)
        .whereType<SetVolume>()
        .firstWhere((v) => v.id == voice.id);
    expect(vv.volume, closeTo(1.4, 1e-6));
    final (ts, _) = first<StopChannel>((s) => s.id == voice.id);
    expect(ts, closeTo(17.95, 3 * frame + 1e-9));

    final (ta, _) = first<StartEvent>(
      (s) => s.path.endsWith('AMB_ForestWindLeaves'),
    );
    expect(ta, closeTo(0.045, 2 * frame));
    final (te, _) = first<StartEvent>(
      (s) => s.path.endsWith('AMB_IntJesseTreehouse'),
    );
    expect(te, closeTo(13.182, 2 * frame));

    // SFX Mix EQ High: its event is set only in the scene (3d review C1);
    // REPORT-bridge §6: on at 100 from frame 0 to 8.259 s, then 24.233 →
    // 37.193 s at 56.7 — each + 4.5 s under the master cut.
    const eq = 'snapshot:/Gen Mix Snapshots/SFX Mix EQ High';
    final eqStarts = [
      for (final e in rec.log)
        if (e.$2 case StartSnapshot(:final path, :final id) when path == eq)
          (e.$1!, id),
    ];
    expect(eqStarts, hasLength(2));
    double stopOf(int id) =>
        rec.log.firstWhere((e) => e.$2 is StopSnapshot && e.$2.id == id).$1!;
    double intensity(int id) => rec.log
        .map((e) => e.$2)
        .whereType<SetSnapshotParameter>()
        .firstWhere((p) => p.id == id && p.name == 'Intensity')
        .value;
    expect(eqStarts[0].$1, lessThanOrEqualTo(2 * frame + 1e-9));
    expect(intensity(eqStarts[0].$2), closeTo(100, 1e-3));
    expect(stopOf(eqStarts[0].$2), closeTo(12.759, 2 * frame));
    expect(eqStarts[1].$1, closeTo(28.733, 2 * frame));
    expect(intensity(eqStarts[1].$2), closeTo(56.7, 0.1));
    expect(stopOf(eqStarts[1].$2), closeTo(41.693, 3 * frame));

    // NV grunts take the male track: logic_game's logic_genderSFX 1.
    expect(
      rec.log
          .map((e) => e.$2)
          .whereType<SetParameter>()
          .where((p) => p.name == 'logic_genderSFX')
          .map((p) => p.value)
          .toSet(),
      {1.0},
    );
    final starts = rec.log.map((e) => e.$2).whereType<StartEvent>().length;
    print(
      'D1: ${rec.log.length} commands, $starts event starts; music $tm, '
      'voice $tv → stop $ts, wind $ta, interior $te, EQ High $eqStarts; '
      'problems ${bridge.problems}',
    );
    expect(starts, greaterThan(80));
    expect(
      bridge.problems.where((p) => !p.startsWith('unresolved sound event')),
      isEmpty,
      reason: '${bridge.problems}',
    );
  }, skip: skip);

  // The montage's dig sounds are the scrubber chores' own Event Name keys on
  // audio_event_emitter_Punch (no material parameter, no Lua): S1 plays
  // gravel for the stone beat and stone for the sand beat
  // (research/2026-10-13/REPORT-montage-bugs.md, bug 5).
  for (final (beat, event) in const [
    ('collectaton1_1', 'DIG_source_multi_stone'),
    ('collectaton2-2_1', 'DIG_source_multi_gravel'),
    ('punchThatTree_2', 'DIG_source_multi_wood'),
  ]) {
    test('montage scrubber $beat digs with $event (the shipped key)', () async {
      final rt = Runtime(SliceIndex(slicePath));
      final audio = SliceAudio.load(slicePath);
      final rec = Recorder();
      final bridge = AudioBridge(rt, audio.banks, rec, symbols: audio.symbols);
      final h = rt.playChore('env_forestTreehouse_choreScrubber_$beat.chore');
      // S1's Lua holds the scrubber paused and sets its time.
      h.controller.pause();
      for (var t = 0.0; t <= h.length; t += 1 / 60) {
        h.controller.setTime(t);
        await rt.tick(1 / 60);
        bridge.update();
      }
      final digs = {
        for (final c in rec.log.map((e) => e.$2).whereType<StartEvent>())
          if (c.path.contains('/dig/')) c.path.split('/').last,
      };
      expect(digs, {event});
    }, skip: skip);
  }
}
