import 'dart:math' as math;

import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  late SliceFixture fx;
  setUp(() {
    fx = SliceFixture();
    fx.json('manifest.json', {
      'agents': [
        {'name': 'adv_x.scene', 'kind': 'scene', 'skeleton': null},
        {
          'name': 'Jesse',
          'kind': 'character',
          'skeleton': 'skM1_jesse.skl',
          'translation': [1.0, 0.0, 0.0],
          'rotation': [0.0, 0.0, 0.0, 1.0],
        },
        {
          'name': 'sword',
          'kind': 'mesh',
          'skeleton': null,
          'translation': [0.0, 0.0, 5.0],
          'rotation': [0.0, 0.0, 0.0, 1.0],
        },
      ],
    });
  });
  tearDown(() => fx.close());

  AgentState mover(Vector3 t, [double w = 1, JointValue? add]) => AgentState(
    const {},
    const {},
    JointValue(Quaternion.identity(), t),
    w,
    add,
  );

  Object? noProps(String a, String k) => null;

  test('a partial mover moves the anchor toward the target each frame '
      '(0x7daf10): halfway, then halfway again', () {
    final w = AgentWorld(SliceIndex(fx.path));
    w.update({'sword': mover(Vector3(4, 0, 4), 0.5)}, noProps);
    expect(w.local('sword').translation.storage, [2.0, 0.0, 4.5]);
    w.update({'sword': mover(Vector3(4, 0, 4), 0.5)}, noProps);
    expect(w.local('sword').translation.storage, [3.0, 0.0, 4.25]);
  });

  test('the additive part is composed onto the anchor and kept; weight 0 '
      'keeps the anchor', () {
    final w = AgentWorld(SliceIndex(fx.path));
    w.update({
      'sword': mover(
        Vector3(1, 0, 0),
        1,
        JointValue(Quaternion.identity(), Vector3(0, 0, 2)),
      ),
    }, noProps);
    expect(w.local('sword').translation.storage, [1.0, 0.0, 2.0]);
    w.update({'sword': mover(Vector3(9, 9, 9), 0)}, noProps);
    expect(w.local('sword').translation.storage, [1.0, 0.0, 2.0]);
  });

  // The Mover's transient mixer +0x74 (values flagged 0x100000; 0x7da840):
  // 0x7daf10 step 4 mixes it on top of the anchor for the frame only; when
  // the chore ends (0x7daad0 empties it) the node returns to the anchor.
  group('transient mover (+0x74)', () {
    AgentState transient(
      Vector3 t, [
      double w = 1,
      JointValue? abs,
      JointValue? add,
    ]) => AgentState(
      const {},
      const {},
      abs,
      abs == null ? 0 : 1,
      null,
      null,
      const {},
      null,
      0,
      JointValue(Quaternion.identity(), t),
      w,
      add,
    );
    final idle = AgentState(const {}, const {}, null, 0);

    test('at the key while playing; back at the pre-chore transform the '
        'frame after it ends', () {
      final w = AgentWorld(SliceIndex(fx.path));
      w.update({'sword': transient(Vector3(134.5, -5, 9))}, noProps);
      expect(w.local('sword').translation.storage, [134.5, -5.0, 9.0]);
      w.update({'sword': transient(Vector3(134.5, -5, 9))}, noProps);
      expect(w.local('sword').translation.storage, [134.5, -5.0, 9.0]);
      // The chore ended: the agent stays in the states, undriven.
      w.update({'sword': idle}, noProps);
      expect(w.local('sword').translation.storage, [0.0, 0.0, 5.0]);
      // Released from the states altogether: the same.
      w.update({'sword': transient(Vector3(1, 1, 1))}, noProps);
      w.update({}, noProps);
      expect(w.local('sword').translation.storage, [0.0, 0.0, 5.0]);
    });

    test('a partial transient blends from the anchor without moving it; '
        'the persistent mix moves the anchor under it', () {
      final w = AgentWorld(SliceIndex(fx.path));
      w.update({'sword': transient(Vector3(4, 0, 5), 0.5)}, noProps);
      expect(w.local('sword').translation.storage, [2.0, 0.0, 5.0]);
      w.update({'sword': transient(Vector3(4, 0, 5), 0.5)}, noProps);
      expect(w.local('sword').translation.storage, [2.0, 0.0, 5.0]);
      w.update({
        'sword': transient(
          Vector3(4, 0, 0),
          0.5,
          JointValue(Quaternion.identity(), Vector3(0, 2, 0)),
        ),
      }, noProps);
      expect(w.local('sword').translation.storage, [2.0, 1.0, 0.0]);
      w.update({'sword': idle}, noProps);
      expect(w.local('sword').translation.storage, [0.0, 2.0, 0.0]);
    });

    test('a persistent key stays after the chore', () {
      final w = AgentWorld(SliceIndex(fx.path));
      w.update({'sword': mover(Vector3(3, 0, 0))}, noProps);
      w.update({'sword': idle}, noProps);
      expect(w.local('sword').translation.storage, [3.0, 0.0, 0.0]);
    });

    test('a Location Info change mid-chore re-bases the anchor (step 2): '
        'the node returns to the new placement, not the old anchor', () {
      final w = AgentWorld(SliceIndex(fx.path));
      final info = LocationInfo(
        'Jesse',
        LocationInfo.rootNode,
        const [0, 0, 0, 1],
        const [1, 2, 3],
      ).toJson();
      Object? at(String a, String k) =>
          a == 'sword' && k == 'Scene: Location Info' ? info : null;
      w.update({'sword': transient(Vector3(9, 9, 9))}, noProps);
      w.update(
        {'sword': transient(Vector3(9, 9, 9))},
        at,
        propertyAgents: ['sword'],
      );
      // The attach moved the node after the movers this frame.
      expect(w.local('sword').translation.storage, [1.0, 2.0, 3.0]);
      w.update(
        {'sword': transient(Vector3(9, 9, 9))},
        at,
        propertyAgents: ['sword'],
      );
      expect(w.local('sword').translation.storage, [9.0, 9.0, 9.0]);
      w.update({'sword': idle}, at, propertyAgents: ['sword']);
      expect(w.local('sword').translation.storage, [1.0, 2.0, 3.0]);
    });

    test('an external move (Lua, a keep-world re-parent) while the transient '
        'is gone re-bases: the node keeps it', () {
      final w = AgentWorld(SliceIndex(fx.path));
      w.update({'sword': transient(Vector3(9, 9, 9))}, noProps);
      w.nodes.setAnchor(
        'sword',
        JointValue(Quaternion.identity(), Vector3(4, 4, 4)),
      );
      w.update({'sword': idle}, noProps);
      expect(w.local('sword').translation.storage, [4.0, 4.0, 4.0]);
    });
  });

  // The Mover's velocity mixer +0x78 (0x7daf10 step 1): the relativeNode
  // translation × its weight × dtS, in the node's frame, added to the
  // anchor before the absolute mix; its rotation dropped. dtS is the frame
  // dt × the agent's scene time scale.
  test('a relativeNode velocity moves the anchor along the node\'s facing '
      'by dt × scene time scale; an absolute mix at weight 1 still wins', () {
    final w = AgentWorld(SliceIndex(fx.path))
      ..timeScaleOf = (a) => a == 'sword' ? 0.5 : 1;
    final yaw90 = Quaternion.axisAngle(Vector3(0, 1, 0), math.pi / 2);
    w.nodes.setAnchor('sword', JointValue(yaw90, Vector3(0, 0, 5)));
    AgentState rel(double weight, [JointValue? abs]) => AgentState(
      const {},
      const {},
      abs,
      abs == null ? 0 : 1,
      null,
      null,
      const {},
      JointValue(Quaternion.axisAngle(Vector3(0, 1, 0), 1), Vector3(0, 0, 2)),
      weight,
    );
    w.update({'sword': rel(0.5)}, noProps, dt: 0.4);
    // 2 m/s × 0.5 weight × 0.4 s × 0.5 scale = 0.2 along +z turned 90° (+x).
    final t = w.local('sword').translation;
    expect(t.x, closeTo(0.2, 1e-6));
    expect(t.z, closeTo(5, 1e-6));
    expect(w.local('sword').rotation.w, closeTo(yaw90.w, 1e-6));
    w.update(
      {'sword': rel(1, JointValue(Quaternion.identity(), Vector3(7, 0, 7)))},
      noProps,
      dt: 0.4,
    );
    expect(w.local('sword').translation.storage, [7.0, 0.0, 7.0]);
  });

  // Episode M0 (review): an agent's world state goes with it; a same-named
  // agent of the next scene starts from its own scene data.
  test('forget drops an agent\'s pose and runtime attachment', () {
    final w = AgentWorld(SliceIndex(fx.path));
    w.update(
      {
        'Jesse': AgentState({'head': JointValue.identity()}, const {}, null, 0),
      },
      (a, k) => a == 'sword' && k == 'Scene: Location Info'
          ? {
              'mAttachmentAgent': 'Jesse',
              'mAttachmentNode': {r'$sym': 'ffffffffffffffff'},
              'mInitialLocalTransform': {
                'mRot': [0.0, 0.0, 0.0, 1.0],
                'mTrans': [0.0, 0.0, 0.0],
              },
            }
          : null,
      propertyAgents: const ['sword'],
    );
    expect(w.pose('Jesse'), isNotNull);
    expect(w.parentOf('sword')?.agent, 'Jesse');
    w
      ..forget('Jesse')
      ..forget('sword');
    expect(w.pose('Jesse'), isNull);
    expect(w.parentOf('sword'), isNull);
  });

  // An agent attached to a bone follows the posed bone (the attachment
  // re-parents the node under the bone, 0x6d8de0 → 0x68c380).
  test('jointLocal: the posed joint chain in the agent\'s root space; rest '
      'for unposed joints; null for an unknown joint or no skeleton', () {
    final w = AgentWorld(SliceIndex(fx.path));
    // Rest: root (0, 1, 0), head (0, 0.5, 0) under it.
    expect(w.jointLocal('Jesse', 'head')!.getTranslation().storage, [
      0.0,
      1.5,
      0.0,
    ]);
    // Posed by name or by Symbol: the root turned 90° about z.
    w.update({
      'Jesse': AgentState(
        {
          'root': JointValue(
            Quaternion.axisAngle(Vector3(0, 0, 1), math.pi / 2),
            Vector3(0, 2, 0),
          ),
        },
        const {},
        null,
        0,
      ),
    }, noProps);
    final t = w.jointLocal('Jesse', symbolOf('head'))!.getTranslation();
    expect(t.x, closeTo(-0.5, 1e-6));
    expect(t.y, closeTo(2.0, 1e-6));
    expect(w.jointLocal('Jesse', 'nope'), isNull);
    expect(w.jointLocal('sword', 'head'), isNull);
    // worldOf composes the root with it.
    expect(
      w.worldOf('Jesse', joint: 'head').getTranslation().x,
      closeTo(0.5, 1e-6),
    );
  });

  test('noteLocation: an attachment the host applied itself isn\'t applied '
      'again over a later move', () {
    final w = AgentWorld(SliceIndex(fx.path));
    final li = LocationInfo(
      'Jesse',
      LocationInfo.rootNode,
      const [0, 0, 0, 1],
      const [1, 2, 3],
    );
    w.noteLocation('sword', li);
    w.nodes.setAnchor(
      'sword',
      JointValue(Quaternion.identity(), Vector3(0, 1, 0)),
    );
    w.update(
      {},
      (a, k) =>
          a == 'sword' && k == 'Scene: Location Info' ? li.toJson() : null,
      propertyAgents: ['sword'],
    );
    expect(w.local('sword').translation.storage, [0.0, 1.0, 0.0]);
    expect(w.parentOf('sword')?.agent, 'Jesse');
  });

  test('an undriven agent is at its scene transform', () {
    final w = AgentWorld(SliceIndex(fx.path));
    expect(w.anchor('sword'), isNull);
    expect(w.local('sword').translation.storage, [0.0, 0.0, 5.0]);
    expect(w.worldOf('Jesse').getTranslation().storage, [1.0, 0.0, 0.0]);
  });

  test('attach then mover: one anchor, applied once (Review Focus 5)', () {
    final w = AgentWorld(SliceIndex(fx.path));
    final info = LocationInfo(
      'Jesse',
      LocationInfo.rootNode,
      const [0, 0, 0, 1],
      const [1, 2, 3],
    ).toJson();
    Object? props(String a, String k) =>
        a == 'sword' && k == 'Scene: Location Info' ? info : null;
    w.update({}, props, propertyAgents: ['sword']);
    expect(w.local('sword').translation.storage, [1.0, 2.0, 3.0]);
    expect(w.worldOf('sword').getTranslation().storage, [2.0, 2.0, 3.0]);
    // The same info again changes nothing; a mover then replaces the anchor.
    w.update(
      {'sword': mover(Vector3(0.1, 0, 0))},
      props,
      propertyAgents: ['sword'],
    );
    expect(w.local('sword').translation.x, closeTo(0.1, 1e-6));
    expect(w.worldOf('sword').getTranslation().x, closeTo(1.1, 1e-6));
    w.update(
      {'sword': mover(Vector3(0.1, 0, 0))},
      props,
      propertyAgents: ['sword'],
    );
    expect(w.local('sword').translation.x, closeTo(0.1, 1e-6));
  });

  test('an attach to an agent that doesn\'t exist (a chore\'s "Maya" in a '
      'scene without her) detaches the node to the scene root with the '
      'info\'s transform (0x4ebfa0 → 0x6b1fd0)', () {
    final w = AgentWorld(SliceIndex(fx.path));
    Object? Function(String, String) at(String to) =>
        (a, k) => a == 'sword' && k == 'Scene: Location Info'
        ? LocationInfo(
            to,
            LocationInfo.rootNode,
            const [0, 0, 0, 1],
            const [1, 2, 3],
          ).toJson()
        : null;
    w.update({}, at('Jesse'), propertyAgents: ['sword']);
    w.update({}, at('Maya'), propertyAgents: ['sword']);
    expect(w.parentOf('sword')?.attached, isFalse);
    expect(w.worldOf('sword').getTranslation().storage, [1.0, 2.0, 3.0]);
  });

  test('a joint\'s world is the agent world through the skeleton chain '
      '(pose locals T·R), by name or by Symbol', () {
    final w = AgentWorld(SliceIndex(fx.path));
    final h = math.sqrt1_2;
    final pose = {
      'root': JointValue(Quaternion.identity(), Vector3(0, 1, 0)),
      'head': JointValue(Quaternion(0, h, 0, h), Vector3(0, 0.5, 0)),
    };
    final m = w.worldOf('Jesse', joint: 'head', pose: pose);
    expect(m.getTranslation().x, closeTo(1, 1e-6));
    expect(m.getTranslation().y, closeTo(1.5, 1e-6));
    // The head's +Z turns to +X (90° about Y).
    final fwd = m.getRotation().transformed(Vector3(0, 0, 1));
    expect(fwd.x, closeTo(1, 1e-6));
    final bySym = w.worldOf('Jesse', joint: symbolOf('head'), pose: pose);
    expect(bySym.getTranslation().y, closeTo(1.5, 1e-6));
  });

  test('the last pose and absolute pose are kept per agent (the look-at\'s '
      'stage 2 and stage 0 sources)', () {
    final w = AgentWorld(SliceIndex(fx.path));
    expect(w.pose('Jesse'), isNull);
    final full = {'head': JointValue(Quaternion.identity(), Vector3(0, 2, 0))};
    final abs = {'head': JointValue(Quaternion.identity(), Vector3(0, 1, 0))};
    w.update({
      'Jesse': AgentState(full, const {}, null, 1, null, abs),
    }, noProps);
    expect(w.pose('jesse'), same(full));
    expect(w.pose('Jesse', absolute: true), same(abs));
  });

  test('an agent attached to a bone sits in that joint\'s frame', () {
    final w = AgentWorld(SliceIndex(fx.path));
    final info = LocationInfo(
      'Jesse',
      symbolOf('head'),
      const [0, 0, 0, 1],
      const [0, 0, 1],
    ).toJson();
    w.update(
      {
        'Jesse': AgentState(
          {
            'root': JointValue(Quaternion.identity(), Vector3(0, 1, 0)),
            'head': JointValue(Quaternion.identity(), Vector3(0, 0.5, 0)),
          },
          const {},
          null,
        ),
      },
      (a, k) => a == 'sword' && k == 'Scene: Location Info' ? info : null,
      propertyAgents: ['sword'],
    );
    expect(w.worldOf('sword').getTranslation().storage, [1.0, 1.5, 1.0]);
  });

  test(
    'anchors live in the node store: a mover writes it, local reads it (4d2)',
    () {
      final nodes = _Nodes();
      final w = AgentWorld(SliceIndex(fx.path), nodes: nodes);
      expect(w.local('sword').translation.storage, [0.0, 0.0, 5.0]);
      w.update({'sword': mover(Vector3(4, 0, 4))}, noProps);
      expect(nodes.m['sword']!.translation.storage, [4.0, 0.0, 4.0]);
      nodes.m['sword'] = JointValue(Quaternion.identity(), Vector3(7, 0, 0));
      expect(w.local('sword').translation.storage, [7.0, 0.0, 0.0]);
    },
  );
}

class _Nodes implements AgentNodes {
  final m = <String, JointValue>{};
  @override
  JointValue? anchor(String agent) => m[agent.toLowerCase()];
  @override
  void setAnchor(String agent, JointValue v) => m[agent.toLowerCase()] = v;
}
