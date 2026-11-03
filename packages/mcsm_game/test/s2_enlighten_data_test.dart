@Tags(['slicedata'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_game/src/enlighten/enlighten_update.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_snap/mcsm_snap.dart';
import 'package:test/test.dart';

/// Rival Town from its debug start with S2's Enlighten update, against the
/// S2 oracle's dump sessions (the scene active, 150 frames, then runs A–D,
/// each a Lua call between frames followed by its frames; the stage tests'
/// dumps, formats/s2/enlighten.md "The per-frame maths"). Each light toggled from Lua at frame k
/// must give the oracle's gathered lights and output textures for the
/// following frames within one RGBM step (directional ±1; formats/s2/
/// enlighten.md "Acceptance in plain float maths"). The material buffers
/// are the session's own (the mesh materials' queued values, formats/s2/
/// enlighten.md "Materials"): their colours must equal the dump's byte for
/// byte; the w lanes and transparency, which the outputs don't read, differ
/// where the exe never drew a mesh (the session counts every shown agent as
/// drawn until the S2 renderer reports its draws).
void main() {
  final slice =
      Platform.environment['MCSM_S2_ENL_SLICE'] ??
      mcsmPath('converted/s2/slices/adv_rivalTown');
  final oracle = mcsmPath('evidence/s2h2/oracle');
  final skip =
      !File('$slice/enlighten/adv_rivalTown/manifest.json').existsSync()
      ? 'no slice with adv_rivalTown\'s Enlighten data at $slice'
      : !File('$oracle/B/out_f8_0.bin').existsSync()
      ? 'no S2 oracle dumps at $oracle'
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
    final solver = e.solverOf(sc!)!;
    final first = runs.first.$1;
    for (var i = 0; i < 150; i++) {
      g.tick(dt);
    }
    for (var k = 0; k < 3; k++) {
      // (buffer, dump, bytes per cluster, colour bytes)
      for (final (w, name, per, colour) in [
        (0, 'alb', 4, 3),
        (1, 'emi', 8, 6),
        (2, 'tra', 1, 0),
      ]) {
        final f = File('$oracle/$first/${name}_f1_$k.bin');
        if (!f.existsSync()) continue;
        final ours = solver.materialBuffer(k, w);
        final want = _body(f.readAsBytesSync());
        expect(ours.length, want.length);
        var rest = 0;
        for (var c = 0; c < want.length ~/ per; c++) {
          for (var i = 0; i < per; i++) {
            final (a, b) = (ours[per * c + i], want[per * c + i]);
            if (i < colour) {
              expect(a, b, reason: '$name sys$k cluster $c byte $i');
            } else if (a != b) {
              rest++;
            }
          }
        }
        report.writeln('$name sys$k: colours equal, $rest other bytes differ');
      }
    }
    for (final (run, steps, lua) in runs) {
      if (lua != null) g.lua.sm.doString(lua);
      for (var f = 1; f <= steps; f++) {
        g.tick(dt);
        solver.wait();
        _checkLights(solver.lightWords(), oracle, run, f, report);
        for (var k = 0; k < 3; k++) {
          final want = File('$oracle/$run/out_f${f}_$k.bin');
          if (!want.existsSync()) continue;
          final w = want.readAsBytesSync();
          final n = w.length ~/ 2;
          // The dump sometimes caught the biggest system's job still
          // running (its directional slice still clear): not comparable.
          if (w.sublist(n).every((b) => b == 0)) continue;
          final ours = solver.output(k);
          final (bad, worst) = _rgbm(ours.sublist(0, n), w.sublist(0, n));
          var dmax = 0;
          for (var i = n; i < w.length; i++) {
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
    enlightenOf(a).dispose();
    enlightenOf(b).dispose();
  }, skip: skip);
}

const _sunHalf =
    'AgentSetProperty("light_ENV_D_Key", "EnvLight - Enlighten Intensity", 0.5)';
const _pointOn =
    'AgentSetProperty("light_CLD_Soluna", "EnvLight - Enlighten Intensity", 1)';
const _spotOn =
    'AgentSetProperty("light_SKY_horizonSpot", "EnvLight - Enlighten Intensity", 1)';

/// A dumped buffer without its 0x20-byte header.
Uint8List _body(Uint8List b) => Uint8List.sublistView(b, 0x20);

/// The gathered lights of frame [f] against the structs the exe's update
/// handed system 0's input job (same lights for every job): type, then the
/// position or direction and the colour within a float32 step or two.
void _checkLights(
  Uint32List ours,
  String oracle,
  String run,
  int f,
  StringBuffer report,
) {
  final want = <ByteData>[
    for (var l = 0; File('$oracle/$run/light_f${f}_0_$l.bin').existsSync(); l++)
      ByteData.sublistView(
        File('$oracle/$run/light_f${f}_0_$l.bin').readAsBytesSync(),
      ),
  ];
  if (want.isEmpty) return;
  final fl = Float32List.view(ours.buffer);
  expect(ours.length ~/ 17, want.length, reason: '$run f$f light count');
  // The exe's list and ours may differ in order; match by type.
  for (final w in want) {
    final kind = w.getUint32(0, Endian.little);
    final l = [
      for (var i = 0; i < ours.length ~/ 17; i++)
        if (ours[17 * i] == kind) i,
    ];
    expect(l, isNotEmpty, reason: '$run f$f light kind $kind');
    final o = 17 * l.first;
    // Struct layout per type (formats/s2/enlighten.md "Lights as the input
    // job takes them"): spot +0x10 position, +0x20 direction, +0x30
    // colour; point +0x10 position, +0x20 colour; directional +0x10
    // direction, +0x20 colour.
    final (posAt, colAt) = switch (kind) {
      0 => (0x10, 0x30),
      _ => (0x10, 0x20),
    };
    for (var c = 0; c < 3; c++) {
      final p = w.getFloat32(posAt + 4 * c, Endian.little);
      final q = w.getFloat32(colAt + 4 * c, Endian.little);
      expect(fl[o + 2 + c], closeTo(p, 1e-6 * (1 + p.abs())));
      expect(fl[o + 5 + c], closeTo(q, 1e-6 * (1 + q.abs())));
    }
    if (kind == 0) {
      for (var c = 0; c < 3; c++) {
        final d = w.getFloat32(0x20 + 4 * c, Endian.little);
        expect(fl[o + 12 + c], closeTo(d, 1e-6), reason: 'spot direction');
      }
      expect(fl[o + 10], closeTo(w.getFloat32(0x44, Endian.little), 1e-4));
      expect(fl[o + 15], closeTo(w.getFloat32(0x48, Endian.little), 1e-6));
      expect(fl[o + 16], closeTo(w.getFloat32(0x4c, Endian.little), 1e-6));
    } else if (kind == 1) {
      expect(fl[o + 10], closeTo(w.getFloat32(0x34, Endian.little), 1e-4));
    }
  }
  report.writeln('$run f$f: ${want.length} lights as the exe gathered them');
}

/// RGBM ×8 texels compared in decoded light: (texels over 3 steps of the
/// coarser encoding, worst difference in steps), as the stage tests do.
(int, double) _rgbm(Uint8List a, Uint8List b) {
  var bad = 0;
  var worst = 0.0;
  for (var i = 0; i < a.length; i += 4) {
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
