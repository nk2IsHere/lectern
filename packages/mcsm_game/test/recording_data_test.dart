@Tags(['slicedata'])
library;

import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'support/slice.dart';

/// docs/superpowers/specs/2026-10-13-player-debug-tools-design.md R4–R5: a
/// run recorded frame by frame replays exactly from a fresh boot.
void main() {
  const script = '''[
    {"at": 163.5, "aim": "obj_chestForestStageTreehouseB"},
    {"at": 164.0, "aim": "ui_reticle_icon1"},
    {"at": 164.3, "key": "0x1080"},
    {"at": 172.5, "hold": ["0x41", 1.2]}
  ]''';

  List<String> logFrom(GameSession s, double t0) => [
    for (final l in s.runtime.log.lines)
      if ((l['t'] as num? ?? 0) >= t0 &&
          (l['type'] == 'chore_start' || l['type'] == 'line_start'))
        '${(l['t'] as num).toStringAsFixed(4)} ${l['file'] ?? l['text']}',
  ];

  test('a recorded run (varying dt, scripted input) replays exactly', () {
    const seed = 1234;
    final a = GameSession(slicePath, log: (_) {}, time: () => seed)
      ..boot()
      ..controls.focused = true;
    final rec = InputRecorder(a, seed: seed);
    final runner = InputScriptRunner(a, InputScript.parse(script));
    // Real-time-like frame times.
    const dts = [1 / 60, 1 / 30, 0.021, 0.04, 1 / 60];
    var i = 0;
    while (a.runtime.time < 176) {
      runner.beforeTick();
      a.tick(dts[i++ % dts.length]);
    }
    final lines = rec.toJsonLines();

    final b = GameSession(slicePath, log: (_) {}, time: () => seed)..boot();
    final replay = InputReplay.parse(lines);
    expect(replay.seed, seed);
    while (true) {
      final dt = replay.beforeTick(b);
      if (dt == null) break;
      b.tick(dt);
    }
    expect(b.frame, a.frame);
    expect(b.runtime.time, a.runtime.time);
    expect(logFrom(b, 160), logFrom(a, 160));
    expect(logFrom(a, 160), contains(contains('use_chestB')));
    final pa = a.scenes.findAgent('Jesse')!.world.$1;
    final pb = b.scenes.findAgent('Jesse')!.world.$1;
    expect([pb.x, pb.y, pb.z], [pa.x, pa.y, pa.z]);
  }, skip: sliceSkip);

  // The player's copy of the game touches the game between frames (a
  // property view made by a read) and its panel changes Render Quality: a
  // route keeps both with their frames, so the replay makes them at the same
  // frame (they decide what the attachment scan reads; the prefs).
  test('touches and Render Quality changes replay at their frames', () {
    const seed = 99;
    final a = GameSession(slicePath, log: (_) {}, time: () => seed)
      ..boot()
      ..controls.focused = true;
    final rec = InputRecorder(a, seed: seed);
    for (var i = 0; i < 30; i++) {
      a.tick(1 / 30);
    }
    // An agent no view holds yet.
    final name = a.slice.agents
        .map((e) => e.name)
        .firstWhere((n) => !a.runtime.propertyAgents.contains(n));
    applyInput(a, [TouchOp('view', name, null), const RenderQualityOp(3)]);
    final frame = a.frame;
    for (var i = 0; i < 10; i++) {
      a.tick(1 / 30);
    }
    final lines = rec.toJsonLines();
    expect(lines, contains('"host":[["view","$name"],{"renderQuality":3}]'));

    final b = GameSession(slicePath, log: (_) {}, time: () => seed)..boot();
    final replay = InputReplay.parse(lines);
    while (b.frame < frame) {
      b.tick(replay.beforeTick(b));
    }
    expect(b.runtime.propertyAgents, isNot(contains(name)));
    b.tick(replay.beforeTick(b));
    expect(b.runtime.propertyAgents, contains(name));
    expect(b.renderQualityPref, 3);
    expect(
      b.runtime.propertyAgents.toList(),
      a.runtime.propertyAgents.toList().sublist(
        0,
        b.runtime.propertyAgents.length,
      ),
    );
  }, skip: sliceSkip);
}
