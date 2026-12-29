import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:prismarine_snap/prismarine_snap.dart';
import 'package:test/test.dart';

import 'support/engine_fixture.dart';

/// Clips, chores and turns on a part of the body.
void main() {
  useSliceFixture();

  Controller playing({double length = 4, int priority = 100}) =>
      Controller(length: length, priority: priority, manualTime: true)..play();

  double x(ChoreEngine e, String joint) =>
      e.evaluate()['Jesse']!.pose[joint]!.translation.x;

  test('a clip on a bone group leaves the other joints to the clip below', () {
    fx
      ..clip('walk', x: 1)
      ..clip('swing', x: 3);
    final e = engine();
    e.playClip('Jesse', 'walk.anm', playing(priority: 1));
    final c = playing(priority: 2);
    e.addLayer(BodyClip('Jesse', 'swing.anm', c, const {'AG_Face': 1}));
    expect(x(e, 'root'), 1);
    expect(x(e, 'head'), 3);
    // The kept records follow the weight.
    c.ownContribution = 0.5;
    expect(x(e, 'root'), 1);
    expect(x(e, 'head'), closeTo(2, 1e-6));
    c.kill();
    expect(e.clipLayers, hasLength(1));
    expect(x(e, 'head'), 1);
  });

  test('a chore on a bone group poses those joints alone', () {
    fx
      ..clip('walk', x: 1)
      ..clip('swing', x: 3)
      ..chore(
        'swing.chore',
        chore(
          'swing.chore',
          4,
          [anm('swing', 52)],
          [
            ('Jesse', [0]),
          ],
        ),
      );
    final e = engine();
    e.playClip('Jesse', 'walk.anm', playing(priority: 1));
    e.play('swing.chore', priority: 9);
    e.playing.last.part = const BodyPart('Jesse', {'AG_Face': 1});
    e.advance(1 / 60);
    expect(x(e, 'root'), 1);
    expect(x(e, 'head'), 3);
  });

  test('a turn rotates its joints over the pose by its angle and weight', () {
    fx.clip('walk', x: 1);
    final e = engine();
    e.playClip('Jesse', 'walk.anm', playing(priority: 1));
    final c = playing(priority: 5);
    final turn = JointTurn(
      'Jesse',
      c,
      joints: const ['head', 'none'],
      shares: const [0.5, 0.5],
    )..angle = math.pi / 2;
    e.addLayer(turn);
    double yaw() {
      final q = e.evaluate()['Jesse']!.pose['head']!.rotation;
      return 2 * math.atan2(q.y, q.w);
    }

    expect(yaw(), closeTo(math.pi / 4, 1e-5));
    // The next frames keep the records and take the angle of each frame.
    turn.angle = -math.pi / 2;
    expect(yaw(), closeTo(-math.pi / 4, 1e-5));
    c.ownContribution = 0.5;
    expect(yaw(), closeTo(-math.pi / 8, 1e-3));
    expect(x(e, 'head'), 1);
    e.stopClip(c);
    expect(yaw(), closeTo(0, 1e-5));
  });

  test('a pose of numbers takes the place of the clip in its joints', () {
    fx.clip('walk', x: 1);
    final e = engine();
    e.playClip('Jesse', 'walk.anm', playing(priority: 1));
    final c = playing(priority: 5);
    final pose = JointPose('Jesse', c, joints: const ['head']);
    void turn(double by) => pose.rotations
      ..[1] = math.sin(by / 2)
      ..[3] = math.cos(by / 2);
    turn(1);
    e.addLayer(pose);
    double yaw() {
      final q = e.evaluate()['Jesse']!.pose['head']!.rotation;
      return 2 * math.atan2(q.y, q.w);
    }

    expect(yaw(), closeTo(1, 1e-5));
    expect(x(e, 'root'), 1);
    turn(-0.5);
    expect(yaw(), closeTo(-0.5, 1e-5));
    c.ownContribution = 0.5;
    expect(yaw(), closeTo(-0.25, 1e-3));
    e.stopClip(c);
    expect(yaw(), closeTo(0, 1e-5));
  });

  test('kept records of the body equal those of a walk in each frame', () {
    fx
      ..clip('walk', keys: [(0, 0), (4, 4)])
      ..clip('swing', x: 3);
    final e = engine()..routeCheck = true;
    final walk = playing(priority: 1), swing = playing(priority: 2);
    e.playClip('Jesse', 'walk.anm', walk);
    e.addLayer(BodyClip('Jesse', 'swing.anm', swing, const {'AG_Face': 1}));
    final turn = JointTurn(
      'Jesse',
      playing(priority: 5),
      joints: const ['head'],
      shares: const [1],
    );
    e.addLayer(turn);
    final pose = JointPose(
      'Jesse',
      playing(priority: 4),
      joints: const ['head'],
    );
    e.addLayer(pose);
    for (var i = 0; i < 40; i++) {
      walk.time = i / 20;
      pose.rotations
        ..[0] = math.sin(i / 9)
        ..[3] = math.cos(i / 9);
      swing.ownContribution = i < 10 || i > 30 ? 0 : (i - 10) / 20;
      turn.angle = math.sin(i / 7);
      e.evaluate();
    }
    expect(e.routeKept, greaterThan(20));
    expect(e.routeMismatches, 0, reason: '${e.firstRouteMismatch}');
  });

  test('a snapshot holds the layers of the body', () {
    final reg = SnapRegistry();
    registerChoreSnap(reg);
    final clip = BodyClip('Jesse', 'swing.anm', playing(priority: 7), const {
      'AG_Face': 1,
    });
    final turn = JointTurn(
      'Jesse',
      playing(priority: 5),
      joints: const ['head'],
      shares: const [0.25],
      axisX: 1,
      axisY: 0,
      scene: 'adv_x.scene',
    )..angle = 0.5;
    final pose = JointPose('Jesse', playing(), joints: const ['head', 'root'])
      ..rotations[4] = 0.6
      ..rotations[7] = 0.8;
    final w = SnapWriter(reg)
      ..ref(clip)
      ..ref(turn)
      ..ref(pose)
      ..finish();
    final r = SnapReader(reg, w.takeBytes());
    final clip2 = r.ref<BodyClip>(), turn2 = r.ref<JointTurn>();
    final pose2 = r.ref<JointPose>();
    r.finish();
    expect(pose2.joints, pose.joints);
    expect(pose2.rotations, pose.rotations);
    expect(clip2.groups, clip.groups);
    expect(clip2.controller.priority, 7);
    expect(turn2.joints, turn.joints);
    expect(turn2.shares, turn.shares);
    expect([turn2.axisX, turn2.axisY, turn2.axisZ], [1, 0, 0]);
    expect((turn2.angle, turn2.scene), (0.5, 'adv_x.scene'));
  });
}
