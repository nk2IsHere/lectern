@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_snap/prismarine_snap.dart';
import 'package:test/test.dart';

/// Rival Town from its debug start with S2's Enlighten update, against the
/// S2 oracle's dump sessions in `test/fixtures/s2_enlighten_oracle.json`
/// [ORACLE2 ep201 Rival Town] (formats/s2/enlighten.md "The per-frame
/// maths"). Each light toggled from Lua must give the oracle's gathered
/// lights and, at the fixture's texels, output textures within one RGBM step
/// (directional ±1; "Acceptance in plain float maths"). The material
/// buffers' colours must equal the dump's byte for byte, compared by hash
/// ("Materials"); their w lanes and transparency differ where the exe never
/// drew a mesh.
void main() {
  final slice =
      Platform.environment['MCSM_S2_ENL_SLICE'] ??
      convertedSlice('ep201_male', season: 's2');
  final oracle =
      jsonDecode(
            File('test/fixtures/s2_enlighten_oracle.json').readAsStringSync(),
          )
          as Map<String, Object?>;
  final materials = oracle['materials'] as Map;
  final lights = oracle['lights'] as Map;
  final outputs = oracle['outputs'] as Map;
  final skip =
      sliceGameFile(slice, 'enlighten/adv_rivalTown/manifest.json') == null
      ? 'no slice with adv_rivalTown\'s Enlighten data at $slice'
      : false;

  // One oracle session: (run, frames, Lua run before them) in order.
  void session(List<(String, int, String?)> runs, StringBuffer report) {
    late final GameSession g;
    g = GameSession(slice, time: () => fixedTimeSeed + g.clock.floor());
    g.bootDebugEntry(g.bootEpisodeSet, 'RivalTown', null);
    const dt = 0.0333333;
    final e = enlightenOf(g);
    GameScene? sc;
    for (var i = 0; i < 3000 && sc == null; i++) {
      g.tick(dt);
      for (final s in g.scenes.scenes) {
        if (s.name == 'adv_rivalTown.scene' && s.active) sc = s;
      }
    }
    expect(sc, isNotNull);
    final first = runs.first.$1;
    for (var i = 0; i < 150; i++) {
      g.tick(dt);
    }
    final solver = e.solverOf(sc!)!;
    for (var k = 0; k < 3; k++) {
      // (buffer, dump, bytes per cluster, colour bytes)
      for (final (w, name, per, colour) in [
        (0, 'alb', 4, 3),
        (1, 'emi', 8, 6),
        (2, 'tra', 1, 0),
      ]) {
        final want = materials['$first/$name/$k'] as Map?;
        if (want == null) continue;
        final ours = solver.materialBuffer(k, w);
        expect(ours.length, want['bytes'], reason: '$name sys$k size');
        final colours = [
          for (var c = 0; c < ours.length ~/ per; c++)
            ...ours.sublist(per * c, per * c + colour),
        ];
        expect(_fnv1a64(colours), want['colours'], reason: '$name sys$k');
        report.writeln('$name sys$k: colours equal');
      }
    }
    for (final (run, steps, lua) in runs) {
      if (lua != null) g.lua.sm.doString(lua);
      for (var f = 1; f <= steps; f++) {
        g.tick(dt);
        solver.wait();
        _checkLights(
          solver.lightWords(),
          lights['$run/$f'] as List?,
          '$run f$f',
          report,
        );
        for (var k = 0; k < 3; k++) {
          // Missing where the dump caught the system's job still running.
          final want = outputs['$run/$f/$k'] as Map?;
          if (want == null) continue;
          final full = solver.output(k);
          expect(full.length, want['bytes'], reason: '$run f$f sys$k size');
          final n = full.length ~/ 2;
          final at = (want['at'] as List).cast<int>();
          final w = base64Decode(want['data'] as String);
          final ours = Uint8List(w.length);
          for (final (j, i) in at.indexed) {
            ours.setRange(8 * j, 8 * j + 4, full, 4 * i);
            ours.setRange(8 * j + 4, 8 * j + 8, full, n + 4 * i);
          }
          final (bad, worst) = _rgbm(ours, w, stride: 8);
          var dmax = 0;
          for (var i = 0; i < w.length; i++) {
            if (i % 8 < 4) continue;
            final d = (ours[i] - w[i]).abs();
            if (d > dmax) dmax = d;
          }
          report.writeln(
            '$run f$f sys$k: irradiance worst ${worst.toStringAsFixed(2)} '
            'steps ($bad over 3), directional max $dmax',
          );
          expect(bad, 0, reason: '$run f$f sys$k irradiance');
          expect(worst, lessThanOrEqualTo(1), reason: '$run f$f sys$k');
          expect(dmax, lessThanOrEqualTo(1), reason: '$run f$f sys$k');
        }
      }
    }
    // The snapshot codec: the update written now, four of its frames run
    // (the session held, so the lights stay as they are), the state read
    // back and the same four frames run again give the same outputs.
    final w = SnapWriter(SnapRegistry());
    e.snapWrite(w);
    final snap = Uint8List.fromList(w.takeBytes());
    List<Uint8List> four() => [
      for (var f = 0; f < 4; f++)
        (() {
          e.update();
          solver.wait();
          return Uint8List.fromList(solver.output(2));
        })(),
    ];
    final original = four();
    e.snapRead(SnapReader(SnapRegistry(), snap));
    final restored = four();
    for (var f = 0; f < 4; f++) {
      expect(restored[f], original[f], reason: 'restored frame $f');
    }
    report.writeln('snapshot: 4 frames after a restore equal the original');
    e.dispose();
  }

  test('lights toggled from Lua give the oracle\'s frames', () {
    final report = StringBuffer();
    // Session 1: as loaded, the sun's Enlighten Intensity 1 → 0.5, then a
    // Moveable point light switched on.
    session(const [
      ('A', 4, null),
      ('B', 10, _sunHalf),
      ('C', 4, _pointOn),
    ], report);
    // Session 2 (a fresh start): a Moveable spot switched on.
    session(const [('D', 4, _spotOn)], report);
    final out = Platform.environment['MCSM_ENL_REPORT'];
    if (out != null) File(out).writeAsStringSync(report.toString());
  }, skip: skip);

  test('a session restored mid-scene plays on byte for byte', () {
    // Taken three frames after the sun's change, while the bounce still
    // converges; then five frames, a point light switched on and four
    // more, in the original and in a fresh session read from the snapshot.
    final reg = gameSnapRegistry();
    GameSession make() {
      late final GameSession g;
      g = GameSession(slice, time: () => fixedTimeSeed + g.clock.floor());
      return g;
    }

    const dt = 0.0333333;
    List<Uint8List> playOn(GameSession g) {
      final e = enlightenOf(g);
      final outs = <Uint8List>[];
      for (var f = 0; f < 10; f++) {
        if (f == 5) g.lua.sm.doString(_pointOn);
        g.tick(dt);
        for (final l in e.live) {
          if (l.scene.name != 'adv_rivalTown.scene') continue;
          final s = l.solver..wait();
          for (var k = 0; k < s.systems.length; k++) {
            outs.add(Uint8List.fromList(s.output(k)));
          }
        }
      }
      return outs;
    }

    final a = make();
    a.bootDebugEntry(a.bootEpisodeSet, 'RivalTown', null);
    var active = false;
    for (var i = 0; i < 3000 && !active; i++) {
      a.tick(dt);
      active = a.scenes.scenes.any(
        (s) => s.name == 'adv_rivalTown.scene' && s.active,
      );
    }
    for (var i = 0; i < 150; i++) {
      a.tick(dt);
    }
    a.lua.sm.doString(_sunHalf);
    for (var i = 0; i < 3; i++) {
      a.tick(dt);
    }
    final body = a.writeSnapshot(reg);
    final want = playOn(a);
    expect(want, hasLength(30));

    final b = make()..readSnapshot(reg, body);
    expect(b.writeSnapshot(reg), body, reason: 're-snapshot');
    final got = playOn(b);
    expect(got.length, want.length);
    for (var i = 0; i < want.length; i++) {
      expect(got[i], want[i], reason: 'frame ${i ~/ 3} system ${i % 3}');
    }
    disposeEnlighten(a);
    disposeEnlighten(b);
    // A second call finds nothing to end.
    disposeEnlighten(b);
  }, skip: skip);
}

const _sunHalf =
    'AgentSetProperty("light_ENV_D_Key", "EnvLight - Enlighten Intensity", 0.5)';
const _pointOn =
    'AgentSetProperty("light_CLD_Soluna", "EnvLight - Enlighten Intensity", 1)';
const _spotOn =
    'AgentSetProperty("light_SKY_horizonSpot", "EnvLight - Enlighten Intensity", 1)';

/// The gathered lights of a frame against the oracle's, the structs the
/// exe's update handed system 0's input job (same lights for every job):
/// type, then the position or direction and the colour within a float32
/// step or two. [want] is null for a frame with no dumped lights.
void _checkLights(Uint32List ours, List? want, String at, StringBuffer report) {
  if (want == null) return;
  final fl = Float32List.view(ours.buffer);
  expect(ours.length ~/ 17, want.length, reason: '$at light count');
  // The exe's list and ours may differ in order; match by type.
  for (final w in want.cast<Map>()) {
    final kind = w['kind'] as int;
    final l = [
      for (var i = 0; i < ours.length ~/ 17; i++)
        if (ours[17 * i] == kind) i,
    ];
    expect(l, isNotEmpty, reason: '$at light kind $kind');
    final o = 17 * l.first;
    final pos = (w['pos'] as List).cast<num>();
    final col = (w['col'] as List).cast<num>();
    for (var c = 0; c < 3; c++) {
      expect(fl[o + 2 + c], closeTo(pos[c], 1e-6 * (1 + pos[c].abs())));
      expect(fl[o + 5 + c], closeTo(col[c], 1e-6 * (1 + col[c].abs())));
    }
    if (kind == 0) {
      final dir = (w['dir'] as List).cast<num>();
      final spot = (w['spot'] as List).cast<num>();
      for (var c = 0; c < 3; c++) {
        expect(fl[o + 12 + c], closeTo(dir[c], 1e-6), reason: 'spot direction');
      }
      expect(fl[o + 10], closeTo(spot[0], 1e-4));
      expect(fl[o + 15], closeTo(spot[1], 1e-6));
      expect(fl[o + 16], closeTo(spot[2], 1e-6));
    } else if (kind == 1) {
      expect(fl[o + 10], closeTo(w['radius'] as num, 1e-4));
    }
  }
  report.writeln('$at: ${want.length} lights as the exe gathered them');
}

/// The 64-bit FNV-1a hash of [bytes] as 16 hex digits. The product wraps at
/// 64 bits, as the hash wants.
String _fnv1a64(List<int> bytes) {
  var h = 0xcbf29ce484222325;
  for (final b in bytes) {
    h = (h ^ b) * 0x100000001b3;
  }
  String half(int v) => (v & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0');
  return half(h >> 32) + half(h);
}

/// RGBM ×8 texels compared in decoded light: (texels over 3 steps of the
/// coarser encoding, worst difference in steps), as the stage tests do.
/// Texels are [stride] bytes apart.
(int, double) _rgbm(Uint8List a, Uint8List b, {int stride = 4}) {
  var bad = 0;
  var worst = 0.0;
  for (var i = 0; i < a.length; i += stride) {
    final step = [a[i + 3], b[i + 3], 1].reduce((x, y) => x > y ? x : y);
    var t = 0.0;
    for (var c = 0; c < 3; c++) {
      final d = (a[i + c] * a[i + 3] - b[i + c] * b[i + 3]).abs() / step;
      if (d > t) t = d;
    }
    if (t > worst) worst = t;
    if (t > 3) bad++;
  }
  return (bad, worst);
}
