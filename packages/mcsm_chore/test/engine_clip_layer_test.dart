import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:test/test.dart';

import 'support/engine_fixture.dart';

void main() {
  useSliceFixture();

  // A clip played on an agent by a controller (the WalkAnimator's forward
  // clip, linked without the Mover: REPORT-freewalk Q4): its pose at the
  // controller's time, weighted by its contribution; its movers never reach
  // the agent.
  test(
    'a clip layer poses its agent at the controller time, by contribution, without root motion',
    () {
      fx.clip(
        'walk',
        keys: [(0, 0), (4, 4)],
        sidecar: {
          'source': 'walk',
          'length': 4.0,
          'values': [
            {
              'name': 'relativeNode',
              'kind': 'mover',
              'type': 'KeyframedValue<Transform>',
              'flags': 0x04000000,
              'value': kv('Transform', 'relativeNode', [
                sample(0, {
                  'mRot': [0.0, 0.0, 0.0, 1.0],
                  'mTrans': [0.0, 0.0, 2.5],
                }, 1),
              ], flags: 0x04000000),
            },
          ],
        },
      );
      final e = engine();
      final c = Controller(length: 4, priority: -549, looping: true)..play();
      c.advance(1 / 30); // the fresh frame
      c.time = 2;
      e.playClip('Jesse', 'walk.anm', c);
      var s = e.evaluate();
      expect(s['Jesse']!.pose['head']!.translation.x, closeTo(2, 1e-6));
      expect(s['Jesse']!.mover, isNull);
      expect(e.clipVelocity('Jesse', 'walk.anm', 0)!.z, closeTo(2.5, 1e-6));
      // Weight 0 holds the joint where it was (0x68cf70).
      c.ownContribution = 0;
      c.time = 3;
      s = e.evaluate();
      expect(s['Jesse']!.pose['head']!.translation.x, closeTo(2, 1e-6));
      e.stopClip(c);
      expect(e.clipLayers, isEmpty);
    },
  );

  // Kind-4 values go into per-name mixers (0x7df970); AddAnimation routes
  // `relativeNode` to the Mover's velocity mixer +0x78, never the absolute
  // one (0x7da840; REPORT-transform-values §4). The WalkAnimator reads a
  // chore's relativeNode mixer for its agent at the root controller's time
  // with the root's contribution forced to 1 (0x6db7c0, 0x6dbcc7).
  test('a chore clip\'s relativeNode is a velocity, not an absolute mover; '
      'the agent\'s relativeNode mixer reads at contribution 1', () {
    fx
      ..clip(
        'walk',
        keys: [(0, 0), (4, 4)],
        sidecar: {
          'source': 'walk',
          'length': 4.0,
          'values': [
            {
              'name': 'relativeNode',
              'kind': 'mover',
              'type': 'KeyframedValue<Transform>',
              'flags': 0x04000000,
              'value': kv('Transform', 'relativeNode', [
                sample(0, {
                  'mRot': [0.0, 0.0, 0.0, 1.0],
                  'mTrans': [0.0, 0.0, 2.5],
                }, 1),
              ], flags: 0x04000000),
            },
          ],
        },
      )
      ..chore(
        'c.chore',
        chore(
          'c.chore',
          4,
          [anm('walk', 52)],
          [
            ('Jesse', [0]),
          ],
        ),
      );
    final e = engine();
    final s = playTo(e, 'c.chore', 1)['Jesse']!;
    expect(s.mover, isNull);
    expect(s.relative!.translation.z, closeTo(2.5, 1e-6));
    expect(s.relativeWeight, closeTo(1, 1e-6));
    final inst = e.playing.single;
    inst.controller.ownContribution = 0;
    expect(e.relativeVelocity(inst, 'jesse')!.z, closeTo(2.5, 1e-6));
    expect(inst.controller.ownContribution, 0);
    expect(e.relativeVelocity(inst, 'Reuben'), isNull);
  });

  // The WalkAnimator's animation-valued base layers (Idle 0x6dd6a3, Idle
  // Face 0x6ddabd, Eyes 0x6de46e): AddAnimation (0x95fae0) with flags −1,
  // which keep the Mover-routing bit 0x2 (the forward clip's −3 clears it,
  // REPORT-freewalk Q4): the clip's movers reach the agent. The controller
  // is the engine's to advance (PlaybackController::UpdateAll); a stopped
  // one leaves.
  test(
    'a clip layer linked with the Mover routes its movers; an owned controller '
    'advances with the engine, loops, and leaves when stopped',
    () {
      fx.clip(
        'stand',
        x: 1.5,
        sidecar: {
          'source': 'stand',
          'length': 4.0,
          'values': [
            {
              'name': 'absoluteNode',
              'kind': 'mover',
              'type': 'KeyframedValue<Transform>',
              'flags': 0x04000000,
              'value': kv('Transform', 'absoluteNode', [
                sample(0, {
                  'mRot': [0.0, 0.0, 0.0, 1.0],
                  'mTrans': [0.0, 0.0, 3.0],
                }, 1),
              ], flags: 0x04000000),
            },
          ],
        },
      );
      final e = engine();
      expect(e.clipFor('Jesse', 'stand.anm')!.length, 4);
      final c = Controller(length: 4, priority: -1000, looping: true)..play();
      e.playClip('Jesse', 'stand.anm', c, mover: true, owned: true);
      e.advance(1 / 30); // the fresh frame
      expect(c.time, 0);
      e.advance(1);
      expect(c.time, closeTo(1, 1e-9));
      final s = e.evaluate()['Jesse']!;
      expect(s.pose['head']!.translation.x, closeTo(1.5, 1e-6));
      expect(s.mover!.translation.z, closeTo(3, 1e-6));
      e.advance(3.5);
      expect(c.time, closeTo(0.5, 1e-9));
      c.kill();
      expect(e.clipLayers, isEmpty);
      // Without the Mover bit (the forward clip) the mover stays out.
      final f = Controller(length: 4, priority: -549, looping: true)..play();
      e.playClip('Jesse', 'stand.anm', f);
      e.advance(1 / 30);
      e.advance(1);
      expect(f.time, 0, reason: 'not owned: its owner sets the time');
      expect(e.evaluate()['Jesse']!.mover, isNull);
    },
  );
}
