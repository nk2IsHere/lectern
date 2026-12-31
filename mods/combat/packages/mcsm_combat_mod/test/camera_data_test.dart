@Tags(['slicedata'])
library;

import 'dart:math' as math;

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'game_side.dart';
import 'street.dart';

/// What the camera of a fight does beside its follow, in the street of Ep202.
void main() {
  final skip = noStreet;
  setUpAll(registerStreet);

  /// Puts the enemies [at] these ways to the left of the look and distances for
  /// one frame, and the others far away.
  void put(GameSession g, Fight f, List<(double, double)> at) {
    for (final (i, o) in f.foes.where((o) => o.alive).indexed) {
      final (way, r) = i < at.length ? at[i] : (math.pi, 16.0);
      final to = f.follow.yaw + way;
      o
        ..feet.place(f.x + math.sin(to) * r, f.y, f.z + math.cos(to) * r)
        ..writeIn(g);
    }
    g.tick(1 / 60);
  }

  void stays(
    GameSession g,
    Fight f,
    double seconds,
    List<(double, double)> at,
  ) {
    for (var i = 0; i < seconds * 60; i++) {
      put(g, f, at);
    }
  }

  test(
    'another view has to be wanted for a moment, and a crowd gives room',
    () {
      final g = inFight(), f = fightOf(g)!, k = f.values.camera;
      stays(g, f, 1, const []);
      expect(f.camera.views.now, k.usual);
      final had = f.camera.views.changes;
      // One goes in and out of the distance of the close view.
      for (var i = 0; i < 6; i++) {
        stays(g, f, 0.3, const [(0.8, 2.5)]);
        stays(g, f, 0.3, const [(0.8, 5)]);
      }
      expect(f.camera.views.changes, had);
      stays(g, f, 1, const [(0.8, 2.5)]);
      expect((f.camera.views.now, f.camera.views.changes), (k.close, had + 1));
      expect(f.camera.views.distance, closeTo(k.close.distance, 1e-6));
      // Each one more within the distance moves it back a little.
      stays(g, f, 2, const [(0.8, 2.5), (-0.8, 2.5)]);
      expect(
        f.camera.views.distance,
        closeTo(k.close.distance + k.crowdBack / 4, 0.02),
      );
    },
    skip: skip,
  );

  test('the camera takes the other shoulder when a body covers the goal', () {
    final g = inFight(), f = fightOf(g)!, s = f.camera.shoulder;
    stays(g, f, 3, const []);
    expect(s.side, 1);
    final both = f.foes.where((o) => o.alive).toList();
    expect(both.length, greaterThan(1));
    // The goal is farther away on the line from the camera through the other.
    for (var i = 0; i < 60 && s.side > 0; i++) {
      final c = f.follow, a = f.attack..lastHit = both[1];
      a.sinceHit = 0;
      final gx = f.x + math.sin(c.yaw) * 4, gz = f.z + math.cos(c.yaw) * 4;
      both[1]
        ..feet.place(gx, f.y, gz)
        ..writeIn(g);
      both[0]
        ..feet.place(c.x + (gx - c.x) * 0.75, f.y, c.z + (gz - c.z) * 0.75)
        ..writeIn(g);
      g.tick(1 / 60);
    }
    expect((s.side, s.changes), (-1, 1));
    waits(g, 0.6);
    // The camera is at the left of the look now.
    final c = f.follow;
    final right = (c.z - f.z) * math.sin(c.yaw) - (c.x - f.x) * math.cos(c.yaw);
    expect(right, lessThan(-0.3));
  }, skip: skip);

  test('with a pad it goes slowly behind a walk, with a mouse never', () {
    final g = inFight(), f = fightOf(g)!, k = f.values.camera;
    double walk(PadState? pad, List<int> keys, double seconds) {
      final yaw = f.follow.yaw;
      for (var i = 0; i < seconds * 60; i++) {
        g.controls.pad = pad ?? PadState.idle;
        g.controls.keysDown
          ..clear()
          ..addAll(keys);
        put(g, f, const []);
      }
      g.controls.pad = PadState.idle;
      g.controls.keysDown.clear();
      return wrapAngle(f.follow.yaw - yaw).abs();
    }

    // A look by the mouse comes first.
    g.controls.hostCursor = (x: 0.501, y: 0.5);
    g.tick(1 / 60);
    g.controls.hostCursor = (x: 0.5, y: 0.5);
    expect(walk(null, [0x41], 2.5), lessThan(0.02));
    walk(PadState.of(rightStick: (0.4, 0)), const [], 0.1);
    final aside = PadState.of(leftStick: (1, 0));
    expect(walk(aside, const [], k.behindAfter - 0.2), lessThan(0.02));
    final turned = walk(aside, const [], 1.5);
    expect(turned, inInclusiveRange(0.2, k.behindSpeed * 1.5));
  }, skip: skip);

  test('a sprint widens the view, and the bow makes it closer', () {
    final g = inFight(), f = fightOf(g)!, k = f.values.camera;
    stays(g, f, 0.5, const []);
    expect(f.lens.now, closeTo(k.lens, 0.1));
    g.controls.keysDown.addAll([0x57, 0x10]);
    stays(g, f, 1, const []);
    expect(f.lens.now, closeTo(k.lens * (1 + k.run), 0.3));
    g.controls.keysDown.clear();
    stays(g, f, 1.5, const []);
    expect(f.lens.now, closeTo(k.lens, 0.1));
  }, skip: skip);

  test('the frame begins some way from the camera, but not in a body', () {
    final g = inFight(), f = fightOf(g)!, k = f.values.camera;
    final key = symbolOfLua('Clip Plane - Near');
    double near() => cameraClipPlanes(g, f.view.live).near;
    final own = g.propsOf(f.view.live).get(key)?.value;
    stays(g, f, 1, const []);
    expect(near(), closeTo(k.clip, 0.01));
    // A blow right before the camera, between it and the player.
    final o = f.foes.firstWhere((o) => o.alive);
    for (var i = 0; i < 20; i++) {
      final c = f.follow;
      o
        ..striking = 0.01
        ..feet.place(c.x + math.sin(c.yaw), f.y, c.z + math.cos(c.yaw))
        ..writeIn(g);
      g.tick(1 / 60);
    }
    expect(near(), inInclusiveRange(0.25, 0.8));
    within(g, () => f.camera.end());
    expect(near(), closeTo(own is num ? own.toDouble() : 0.25, 1e-6));
  }, skip: skip);

  test('a shake is on top of the camera for one frame alone', () {
    final g = inFight(), f = fightOf(g)!, c = f.camera;
    stays(g, f, 1, const []);
    final at = f.view.world.$1, yaw = f.follow.yaw, y = f.follow.y;
    c
      ..shakeUp = 0.2
      ..shakeTurn = 0.05;
    g.tick(1 / 60);
    expect(f.view.world.$1.y - at.y, closeTo(0.2, 0.01));
    expect(f.follow.yaw, yaw);
    expect(f.follow.y, closeTo(y, 0.01));
    g.tick(1 / 60);
    expect(f.view.world.$1.y, closeTo(at.y, 0.01));
  }, skip: skip);
}
