import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_scene/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/binding/scene_binding.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  group('scene binding', () {
    late Node root, jesse, a, b, camB, mouthAA, mouthDefault;
    late Directory sliceDir;
    late AgentWorld world;
    setUp(() {
      // The runtime's world model over a minimal slice: the binding renders
      // its anchors.
      sliceDir = Directory.systemTemp.createTempSync('binding_world');
      File('${sliceDir.path}/manifest.json').writeAsStringSync(
        jsonEncode({
          'agents': [
            for (final n in ['scene', 'Jesse', 'cam_x', 'Reuben', 'sword'])
              {'name': n, 'kind': 'other', 'skeleton': null},
          ],
        }),
      );
      world = AgentWorld(SliceIndex(sliceDir.path));
      a = Node(name: 'a');
      b = Node(name: 'b', localTransform: Matrix4.diagonal3Values(2, 2, 2));
      a.add(b);
      mouthAA = Node(name: 'skM1_jesse_mouthAA');
      mouthDefault = Node(name: 'skM1_jesse_mouthDefault');
      // An attached camera agent under Jesse, with a node named like a joint.
      camB = Node(name: 'b');
      final cam = Node(name: 'cam_x')..add(camB);
      jesse = Node(name: 'Jesse')
        ..add(a)
        ..add(mouthAA)
        ..add(mouthDefault)
        ..add(cam);
      root = Node(name: 'scene')..add(jesse);
    });
    tearDown(() => sliceDir.deleteSync(recursive: true));

    /// One frame as the app runs it: the runtime's world, then the binding.
    void step(
      SceneBinding s,
      Map<String, AgentState> states,
      PropertyLookup props, {
      Iterable<String> propertyAgents = const [],
    }) {
      world.update(states, props, propertyAgents: propertyAgents);
      s.apply(states, props, propertyAgents: propertyAgents);
    }

    SceneBinding binding(List<String> logs) => SceneBinding(
      root,
      localOf: world.local,
      anchorOf: world.anchor,
      agents: {'Jesse', 'cam_x', 'Reuben'},
      log: logs.add,
    );

    AgentState state({
      Map<String, JointValue> pose = const {},
      JointValue? mover,
    }) => AgentState(pose, const {}, mover);

    test('Render Share Skeleton With Agent: the sharer\'s joints take the '
        'source\'s pose; its own placement stays', () {
      // The same skeleton (rests) as the source's: the locals are copied.
      final ra = Node(name: 'a');
      final rb = Node(
        name: 'b',
        localTransform: Matrix4.diagonal3Values(2, 2, 2),
      );
      ra.add(rb);
      final reuben = Node(
        name: 'Reuben',
        localTransform: Matrix4.translationValues(5, 0, 0),
      )..add(ra);
      root.add(reuben);
      final s = binding([]);
      Object? props(String agent, String key) =>
          agent == 'Reuben' && key == 'Render Share Skeleton With Agent'
          ? 'Jesse'
          : null;
      final pose = {
        'a': JointValue(
          Quaternion.axisAngle(Vector3(0, 1, 0), 0.5),
          Vector3(0, 1, 0),
        ),
        'b': JointValue(
          Quaternion.axisAngle(Vector3(1, 0, 0), 0.25),
          Vector3(0, 0.5, 0),
        ),
      };
      step(s, {'Jesse': state(pose: pose)}, props);
      expect(ra.localTransform, a.localTransform);
      expect(rb.localTransform, b.localTransform);
      expect(reuben.localTransform.getTranslation().x, 5);
    });

    test('Render Share Skeleton With Agent with another rest: the sharer is '
        'skinned by the source skeleton (joint times the source rest\'s '
        'inverse), as 0x6a8910 does', () {
      // The exe skins the sharer's meshes with the source's skeleton
      // instance; the bone palettes carry no bind matrix, so the bind is the
      // source skeleton's rest. Our rigs skin with the sharer's own inverse
      // binds, so the sharer joint must be source · R_src⁻¹ · R_sharer.
      final ra = Node(
        name: 'a',
        localTransform: Matrix4.translationValues(0, 0.1, 0),
      );
      final rb = Node(name: 'b');
      ra.add(rb);
      final reuben = Node(
        name: 'Reuben',
        localTransform: Matrix4.translationValues(5, 0, 0),
      )..add(ra);
      root.add(reuben);
      // The rests in each agent's frame, as the rigs loaded them.
      final restA = Matrix4.identity();
      final restB = restA * Matrix4.diagonal3Values(2, 2, 2) as Matrix4;
      final restRa = Matrix4.translationValues(0, 0.1, 0);
      final restRb = restRa.clone();
      final s = binding([]);
      Object? props(String agent, String key) =>
          agent == 'Reuben' && key == 'Render Share Skeleton With Agent'
          ? 'Jesse'
          : null;
      final pose = {
        'a': JointValue(
          Quaternion.axisAngle(Vector3(0, 1, 0), 0.5),
          Vector3(0, 1, 0),
        ),
        'b': JointValue(
          Quaternion.axisAngle(Vector3(1, 0, 0), 0.25),
          Vector3(0, 0.5, 0),
        ),
      };
      step(s, {'Jesse': state(pose: pose)}, props);
      // Each joint's skinning matrix in its agent's frame: the same.
      Matrix4 inAgent(Node joint, Node agent) =>
          Matrix4.inverted(agent.globalTransform) * joint.globalTransform
              as Matrix4;
      void same(Matrix4 x, Matrix4 y) {
        for (var i = 0; i < 16; i++) {
          expect(x.storage[i], closeTo(y.storage[i], 1e-5));
        }
      }

      same(
        inAgent(ra, reuben) * Matrix4.inverted(restRa) as Matrix4,
        inAgent(a, jesse) * Matrix4.inverted(restA) as Matrix4,
      );
      same(
        inAgent(rb, reuben) * Matrix4.inverted(restRb) as Matrix4,
        inAgent(b, jesse) * Matrix4.inverted(restB) as Matrix4,
      );
      expect(reuben.localTransform.getTranslation().x, 5);
    });

    test('a placement the game writes itself (AgentSetPos, the path mover) '
        'moves the node with no chore mover', () {
      final s = binding([]);
      Object? props(String agent, String key) => null;
      world.nodes.setAnchor(
        'Jesse',
        JointValue(Quaternion.identity(), Vector3(2, 0, 3)),
      );
      step(s, {}, props);
      final t = jesse.localTransform.getTranslation();
      expect(
        [t.x, t.y, t.z],
        [closeTo(2, 1e-6), closeTo(0, 1e-6), closeTo(-3, 1e-6)],
      );
    });

    // perf spec R3 A3: unchanged joints aren't rewritten, but a node changed
    // elsewhere since the last write gets the value again (Review Focus 5).
    test('an unchanged joint value is not rewritten; a node changed '
        'elsewhere is restored', () {
      final s = binding([]);
      Object? props(String agent, String key) => null;
      final st = state(
        pose: {'a': JointValue(Quaternion.identity(), Vector3(1, 0, 0))},
      );
      step(s, {'Jesse': st}, props);
      final written = a.localTransform.clone();
      expect(s.jointWrites, greaterThan(0));
      final before = s.jointWrites;
      step(s, {'Jesse': st}, props);
      expect(s.jointWrites, before, reason: 'same value, same node state');
      a.localTransform = Matrix4.identity();
      step(s, {'Jesse': st}, props);
      expect(a.localTransform, written);
    });

    test(
      'property reads are skipped for agents whose version did not move',
      () {
        final s = binding([]);
        var reads = 0;
        Object? props(String agent, String key) {
          reads++;
          return null;
        }

        s.apply({}, props, propertyAgents: ['Jesse'], versionOf: (_) => 1);
        final first = reads;
        expect(first, greaterThan(0));
        s.apply({}, props, propertyAgents: ['Jesse'], versionOf: (_) => 1);
        expect(reads, first, reason: 'nothing changed: nothing read');
        s.apply({}, props, propertyAgents: ['Jesse'], versionOf: (_) => 2);
        expect(reads, greaterThan(first));
      },
    );

    test('Render Axis × Global Scale scale the agent\'s own nodes about its '
        'origin (0x674320), not attached agents; re-applying never '
        'compounds', () {
      final s = binding([]);
      Object? props(String agent, String key) => switch ((agent, key)) {
        ('Jesse', 'Render Axis Scale') => [0.5, 0.5, 0.55],
        ('Jesse', 'Render Global Scale') => 2.0,
        _ => null,
      };
      for (var i = 0; i < 2; i++) {
        s.applyRenderScales(['Jesse', 'cam_x'], props);
      }
      Vector3 scaleOf(Node n) {
        final t = Vector3.zero(), sc = Vector3.zero();
        n.localTransform.decompose(t, Quaternion.identity(), sc);
        return sc;
      }

      expect(scaleOf(a).x, closeTo(1, 1e-6));
      expect(scaleOf(a).z, closeTo(1.1, 1e-6));
      expect(scaleOf(mouthAA).z, closeTo(1.1, 1e-6));
      // Joints below keep their own transform; the attached camera agent is
      // untouched.
      expect(scaleOf(b).x, closeTo(2, 1e-6));
      expect(scaleOf(camB.parent!).x, closeTo(1, 1e-6));
      // A posed joint directly under the agent keeps the render scale.
      step(s, {
        'Jesse': state(
          pose: {'a': JointValue(Quaternion.identity(), Vector3(1, 0, 0))},
        ),
      }, props);
      expect(scaleOf(a).z, closeTo(1.1, 1e-6));
      expect(a.localTransform.getTranslation().x, closeTo(1, 1e-6));
      // Changing the key re-scales from the original transform.
      s.applyRenderScales(['Jesse'], (_, _) => null);
      expect(scaleOf(a).z, closeTo(1, 1e-6));
    });

    test('Camera Facing: the agent\'s own meshes take the camera\'s rotation '
        'times 180° about Y at the node\'s world position (0x6ac6ca, '
        '0x674b00), scale kept; attached agents and the node are untouched; '
        'off restores', () {
      final s = binding([]);
      var facing = true;
      Object? props(String agent, String key) => switch ((agent, key)) {
        ('Jesse', 'Camera Facing') => facing,
        ('Jesse', 'Render Global Scale') => 2.0,
        _ => null,
      };
      jesse.localTransform = Matrix4.compose(
        Vector3(5, 1, -7),
        Quaternion.axisAngle(Vector3(0, 1, 0), 1.2),
        Vector3.all(1),
      );
      final jesseLocal = jesse.localTransform.clone();
      final camLocal = camB.parent!.localTransform.clone();
      s.apply({}, props, propertyAgents: ['Jesse']);
      expect(s.cameraFacing, ['jesse']);
      // A camera looking along +X (flutter frame), tilted up a little.
      final cam = PerspectiveCamera(
        position: Vector3(0, 0, 0),
        target: Vector3(10, 2, 0),
        up: Vector3(0, 1, 0),
      );
      s.faceCamera(cam);
      final g = a.globalTransform;
      final f = (cam.target - cam.position)..normalize();
      // Mesh local Z points away from the viewer (Telltale +Z toward it),
      // local X is the camera's −X, local Y stays upright.
      Vector3 axis(int i) => (g.getRotation().getColumn(i))..normalize();
      expect(axis(2).dot(f), closeTo(1, 1e-6));
      final camX = Vector3(0, 1, 0).cross(-f)..normalize();
      expect(axis(0).dot(camX), closeTo(-1, 1e-6));
      expect(axis(1).y, greaterThan(0.9));
      // Render scale kept (×2), position the node's.
      expect(g.getRotation().getColumn(0).length, closeTo(2, 1e-6));
      expect(g.getTranslation().x, closeTo(5, 1e-6));
      expect(g.getTranslation().z, closeTo(-7, 1e-6));
      expect(jesse.localTransform, jesseLocal);
      expect(camB.parent!.localTransform, camLocal);
      // Off: the mesh node is the agent's again (scaled).
      facing = false;
      s.apply({}, props, propertyAgents: ['Jesse']);
      expect(s.cameraFacing, isEmpty);
      final t = Vector3.zero(), sc = Vector3.zero(), q = Quaternion.identity();
      a.localTransform.decompose(t, q, sc);
      expect(q.w.abs(), closeTo(1, 1e-6));
      expect(sc.x, closeTo(2, 1e-6));
    });

    test('Scene: Location Info re-parents the agent node under the target '
        'joint (0x4ebfa0) with the mirrored local transform; the mover '
        'anchor restarts there', () {
      final sword = Node(name: 'sword');
      root.add(sword);
      final s = SceneBinding(
        root,
        localOf: world.local,
        agents: {'Jesse', 'sword', 'cam_x'},
        log: (_) {},
      );
      final info = LocationInfo(
        'Jesse',
        symbolOf('b'),
        const [0, 0, 0, 1],
        const [1, 2, 3],
      ).toJson();
      step(
        s,
        {},
        (agent, key) =>
            agent == 'sword' && key == 'Scene: Location Info' ? info : null,
        propertyAgents: ['sword'],
      );
      expect(sword.parent, same(b));
      expect(sword.localTransform.getTranslation().storage, [1.0, 2.0, -3.0]);
      // A mover after the attach starts from the attached local transform.
      step(
        s,
        {
          'sword': AgentState(
            const {},
            const {},
            JointValue(Quaternion.identity(), Vector3(4, 0, 0)),
            0.5,
          ),
        },
        (agent, key) =>
            agent == 'sword' && key == 'Scene: Location Info' ? info : null,
        propertyAgents: ['sword'],
      );
      expect(sword.localTransform.getTranslation().x, closeTo(2.5, 1e-6));
    });

    test('a rotation off unit length placed every frame keeps the agent '
        'node\'s scale (it grew by |q|² a frame: the Ep105 QTE arrow\'s '
        'flickering screen-sized triangles)', () {
      final sword = Node(name: 'sword');
      root.add(sword);
      final s = SceneBinding(
        root,
        localOf: world.local,
        anchorOf: world.anchor,
        agents: {'Jesse', 'sword', 'cam_x'},
        log: (_) {},
      );
      final info = LocationInfo(
        'Jesse',
        symbolOf('b'),
        const [0, 0, 0, 1],
        const [1, 2, 3],
      ).toJson();
      // |q|² = 1.0004, as QuickTimeEvent_UI.lua's re-attached arrow carries.
      final q = Quaternion(0.0585, 0.0585, 0.7047, 0.7048);
      for (var i = 0; i < 300; i++) {
        step(
          s,
          {
            'sword': AgentState(
              const {},
              const {},
              JointValue(q, Vector3(4, 0, i * 0.001)),
            ),
          },
          (agent, key) =>
              agent == 'sword' && key == 'Scene: Location Info' ? info : null,
          propertyAgents: ['sword'],
        );
      }
      final c = sword.localTransform.getColumn(0).xyz.length;
      expect(c, closeTo(q.length2, 1e-4));
    });

    test(
      'a bone the skeleton lacks attaches to the agent\'s root (0x6d8de0)',
      () {
        final sword = Node(name: 'sword');
        root.add(sword);
        final logs = <String>[];
        final s = SceneBinding(
          root,
          localOf: world.local,
          agents: {'Jesse', 'sword'},
          log: logs.add,
        );
        final info = LocationInfo(
          'Jesse',
          'ffffffffffffffff',
          const [0, 0, 0, 1],
          const [0, 0, 0],
        ).toJson();
        for (var i = 0; i < 2; i++) {
          step(
            s,
            {},
            (agent, key) =>
                key == 'Scene: Location Info' && agent == 'sword' ? info : null,
            propertyAgents: ['sword'],
          );
        }
        expect(sword.parent, same(jesse));
      },
    );

    test('the scene\'s own Location Info (grafted by the fscene) is not '
        're-applied', () {
      final info = LocationInfo(
        'Jesse',
        '0000000000000000',
        const [0, 0, 0, 1],
        const [5, 5, 5],
      ).toJson();
      final s = SceneBinding(
        root,
        localOf: world.local,
        agents: {'Jesse', 'cam_x'},
        log: (_) {},
        sceneValues: (agent, key) =>
            agent == 'cam_x' && key == 'Scene: Location Info' ? info : null,
      );
      final cam = camB.parent!;
      step(
        s,
        {},
        (agent, key) =>
            agent == 'cam_x' && key == 'Scene: Location Info' ? info : null,
        propertyAgents: ['cam_x'],
      );
      expect(cam.parent, same(jesse));
      expect(cam.localTransform.getTranslation().storage, [0.0, 0.0, 0.0]);
    });

    test('joints get the mirrored local transform; scale is kept', () {
      final s = binding([]);
      step(s, {
        'Jesse': state(
          pose: {
            'b': JointValue(
              Quaternion(0.1, 0.2, 0.3, 0.9)..normalize(),
              Vector3(1, 2, 3),
            ),
          },
        ),
      }, (_, _) => null);
      final m = b.localTransform;
      expect(m.getTranslation().storage, [1.0, 2.0, -3.0]);
      final q = Quaternion.fromRotation(m.getRotation()..scale(0.5));
      final want = Quaternion(-0.1, -0.2, 0.3, 0.9)..normalize();
      expect(q.w.sign * q.z, closeTo(want.z * want.w.sign, 1e-5));
      expect(m.getMaxScaleOnAxis(), closeTo(2, 1e-5));
      // The camera's node named `b` belongs to another agent: untouched.
      expect(camB.localTransform.getTranslation().storage, [0.0, 0.0, 0.0]);
    });

    test('the mover sets the agent node; visibility from properties', () {
      final s = binding([]);
      step(
        s,
        {
          'Jesse': state(
            mover: JointValue(Quaternion.identity(), Vector3(4, 5, 6)),
          ),
        },
        (agent, key) => switch ((agent, key)) {
          ('Jesse', 'Runtime: Visible') => false,
          _ => null,
        },
      );
      expect(jesse.localTransform.getTranslation().storage, [4.0, 5.0, -6.0]);
      // Hidden: its own drawables, not its node — an agent attached under
      // it (the camera) draws on (visibility is per agent in the exe; the
      // UI's buttons hang under hidden parents).
      expect(jesse.visible, isTrue);
      expect(
        (b.visible, mouthAA.visible, mouthDefault.visible),
        (false, false, false),
      );
      expect(camB.visible, isTrue);
      step(
        s,
        {},
        (agent, key) => switch ((agent, key)) {
          ('Jesse', 'Runtime: Visible') => true,
          _ => null,
        },
        propertyAgents: const ['Jesse'],
      );
      expect(
        (b.visible, mouthAA.visible, mouthDefault.visible),
        (true, true, true),
      );
    });

    test(
      'mouth meshes follow their Mesh keys (Mouth.lua writes them), not the '
      'mouth shape: a chore key hiding a mouth wins over the spoken shape',
      () {
        final s = SceneBinding(
          root,
          localOf: world.local,
          agents: {'Jesse', 'cam_x'},
          log: (_) {},
          meshes: {
            'Jesse': ['skM1_jesse_mouthAA', 'skM1_jesse_mouthDefault'],
          },
        );
        // The amulet view's chore hides every mouth (transient keys) while
        // Mouth.lua's shape is AA.
        step(
          s,
          {'Jesse': state()},
          (agent, key) => switch ((agent, key)) {
            ('Jesse', 'Speaker - Mouth Shape') => 'AA',
            ('Jesse', 'Mesh skM1_jesse_mouthAA - Visible') => false,
            ('Jesse', 'Mesh skM1_jesse_mouthDefault - Visible') => false,
            _ => null,
          },
        );
        expect((mouthAA.visible, mouthDefault.visible), (false, false));
        // Mouth.lua's own pick, with no chore key over it.
        step(
          s,
          {},
          (agent, key) => switch ((agent, key)) {
            ('Jesse', 'Speaker - Mouth Shape') => 'AA',
            ('Jesse', 'Mesh skM1_jesse_mouthAA - Visible') => true,
            ('Jesse', 'Mesh skM1_jesse_mouthDefault - Visible') => false,
            _ => null,
          },
          propertyAgents: const ['Jesse'],
        );
        expect((mouthAA.visible, mouthDefault.visible), (true, false));
      },
    );

    test('a start-hidden agent (the .fscene\'s node flag) hides its own '
        'drawables only, and shows them when made visible', () {
      jesse.visible = false;
      final s = binding([]);
      step(s, {}, (_, _) => null, propertyAgents: const ['Jesse']);
      expect((jesse.visible, b.visible, camB.visible), (true, false, true));
      step(
        s,
        {},
        (agent, key) =>
            agent == 'Jesse' && key == 'Runtime: Visible' ? true : null,
        propertyAgents: const ['Jesse'],
      );
      expect(b.visible, isTrue);
    });

    test('a mesh node named like its agent is the agent\'s own drawable', () {
      final mesh = Node(name: 'Reuben');
      final reuben = Node(name: 'Reuben')..add(mesh);
      root.add(reuben);
      final s = binding([]);
      step(
        s,
        {},
        (agent, key) =>
            agent == 'Reuben' && key == 'Runtime: Visible' ? false : null,
        propertyAgents: const ['Reuben'],
      );
      expect((reuben.visible, mesh.visible), (true, false));
    });

    // Reticle.lua's cursor mode: AgentSetProperty(button, "D3D Mesh", "")
    // draws none of the face-button icon; PropertyRemove brings the
    // inherited mesh back (the controller mode).
    test('an empty D3D Mesh hides the agent\'s mesh; its scene value shows '
        'it again', () {
      final mesh = Node(name: 'Btn/btn_icon');
      final btn = Node(name: 'Btn')..add(mesh);
      root.add(btn);
      final s = SceneBinding(
        root,
        agents: {'Btn'},
        log: (_) {},
        meshes: {
          'Btn': ['btn_icon'],
        },
        sceneValues: (agent, key) =>
            key == 'D3D Mesh' ? {'file': 'btn_icon.d3dmesh'} : null,
      );
      Object? value;
      Object? props(String agent, String key) =>
          key == 'D3D Mesh' ? value : null;
      value = {'file': 'btn_icon.d3dmesh'};
      s.apply({}, props, propertyAgents: const ['Btn']);
      expect(mesh.visible, isTrue);
      value = '';
      s.apply({}, props, propertyAgents: const ['Btn']);
      expect(mesh.visible, isFalse);
      value = {'file': 'btn_icon.d3dmesh'};
      s.apply({}, props, propertyAgents: const ['Btn']);
      expect(mesh.visible, isTrue);
    });

    // A struggle's mash button: its prop's A mesh plus the key meshes a
    // chore's "D3D Mesh" switches to, each a prefab node with children (the
    // .fscene's alternates load hidden). Back on the prop's mesh, only it
    // shows again — not every alternate (2026-10-24, run 20261024-172955
    // d6/d7: the A prompt after a keyboard struggle drew all of them).
    test('back from an alternate D3D Mesh, only the loaded mesh shows', () {
      Node prefab(String name, {bool visible = true}) => Node(name: name)
        ..visible = visible
        ..add(Node(name: '$name#0'));
      final a = prefab('Mash/ui_action_promptFacebuttonDown');
      final q = prefab('Mash/ui_action_promptKeyboardQ', visible: false);
      final e = prefab('Mash/ui_action_promptKeyboardE', visible: false);
      final mash = Node(name: 'Mash')
        ..add(a)
        ..add(q)
        ..add(e);
      root.add(mash);
      final s = SceneBinding(
        root,
        agents: {'Mash'},
        log: (_) {},
        sceneValues: (agent, key) => key == 'D3D Mesh'
            ? {'file': 'ui_action_promptFacebuttonDown.d3dmesh'}
            : null,
      );
      Object? value;
      Object? props(String agent, String key) =>
          key == 'D3D Mesh' ? value : null;
      var v = 0;
      void apply() => s.apply(
        {},
        props,
        propertyAgents: const ['Mash'],
        versionOf: (_) => ++v,
      );
      value = {'file': 'ui_action_promptFacebuttonDown.d3dmesh'};
      apply();
      expect([a.visible, q.visible, e.visible], [true, false, false]);
      value = {'file': 'ui_action_promptKeyboardQ.d3dmesh'};
      apply();
      expect([a.visible, q.visible, e.visible], [false, true, false]);
      value = {'file': 'ui_action_promptFacebuttonDown.d3dmesh'};
      apply();
      expect([a.visible, q.visible, e.visible], [true, false, false]);
      value = null;
      apply();
      expect([a.visible, q.visible, e.visible], [true, false, false]);
    });

    // S1's menus clone their buttons at run time: the host realizes the
    // clone and adds it; the next apply binds it like the scene's own.
    test('an agent added at run time is bound on the next apply', () {
      final s = binding([]);
      final mesh = Node(name: 'Clone/btn');
      final clone = Node(name: 'Clone')..add(mesh);
      root.add(clone);
      s.addAgent('Clone', clone, meshes: const ['btn']);
      s.apply(
        {},
        (agent, key) =>
            agent == 'Clone' && key == 'Runtime: Visible' ? false : null,
        versionOf: (_) => 1,
      );
      expect(mesh.visible, isFalse);
      expect(s.agentNode('Clone'), same(clone));
    });

    // A closed menu's clone is torn down; a re-opened menu's clone of the
    // same name binds anew, and the dead node takes no more writes.
    test('a removed runtime agent stops resolving; a newer one of the name '
        'is kept', () {
      final s = binding([]);
      final old = Node(name: 'Clone')..add(Node(name: 'Clone/btn'));
      final fresh = Node(name: 'Clone')..add(Node(name: 'Clone/btn'));
      root
        ..add(old)
        ..add(fresh);
      s.addAgent('Clone', old, meshes: const ['btn']);
      s.removeAgent('Clone', old);
      expect(s.agentNode('Clone'), isNull);
      s.addAgent('Clone', old, meshes: const ['btn']);
      s.addAgent('Clone', fresh, meshes: const ['btn']);
      // The old clone's teardown comes after the new one was added.
      s.removeAgent('Clone', old);
      expect(s.agentNode('Clone'), same(fresh));
    });

    // Crafting.lua puts item meshes on the crafting cubes, which load with
    // none: the binding asks for the mesh once, and shows it once the host
    // added it.
    test(
      '"D3D Mesh" naming a mesh the agent lacks is requested, then shown',
      () {
        final s = binding([]);
        final cube = Node(name: 'Cube');
        root.add(cube);
        s.addAgent('Cube', cube);
        Object? props(String agent, String key) =>
            agent == 'Cube' && key == 'D3D Mesh'
            ? {'file': 'obj_stickCrafting.d3dmesh'}
            : null;
        s.apply({}, props, propertyAgents: const ['Cube'], versionOf: (_) => 1);
        expect(s.missingMeshes, [('Cube', 'obj_stickcrafting')]);
        s.apply({}, props, propertyAgents: const ['Cube'], versionOf: (_) => 2);
        expect(s.missingMeshes, hasLength(1), reason: 'asked once');
        final mesh = Node(name: 'Cube/obj_stickCrafting')..visible = false;
        cube.add(mesh);
        s.addMesh('Cube', 'obj_stickcrafting', mesh);
        s.apply({}, props, propertyAgents: const ['Cube'], versionOf: (_) => 3);
        expect(mesh.visible, isTrue);
      },
    );

    // The crafting cubes are scaled down (Render Global Scale): an item mesh
    // added later takes the agent's current render scale.
    test('a mesh added at run time takes the agent\'s render scale', () {
      final s = binding([]);
      final cube = Node(name: 'Cube');
      root.add(cube);
      s.addAgent('Cube', cube);
      s.applyRenderScales(const [
        'Cube',
      ], (agent, key) => key == 'Render Global Scale' ? 0.25 : null);
      final mesh = Node(name: 'Cube/obj_blockCobblestoneA');
      cube.add(mesh);
      s.addMesh('Cube', 'obj_blockcobblestonea', mesh);
      expect(mesh.localTransform.getMaxScaleOnAxis(), closeTo(0.25, 1e-9));
    });

    test('a partial mover moves a persistent anchor toward it (0x7daf10)', () {
      final s = binding([]);
      for (final want in [2.0, 3.0]) {
        step(s, {
          'Jesse': AgentState(
            const {},
            const {},
            JointValue(Quaternion.identity(), Vector3(4, 0, 4)),
            0.5,
          ),
        }, (_, _) => null);
        final t = jesse.localTransform.getTranslation();
        expect((t.x, t.z), (want, -want));
      }
    });

    test('the mover additive composes onto the anchor after the lerp and stays '
        'there (0x7daf10 step 3: anchor ∘ additive, persisted)', () {
      final s = binding([]);
      final yaw90 = Quaternion.axisAngle(Vector3(0, 1, 0), math.pi / 2);
      final lunge = JointValue(Quaternion.identity(), Vector3(0, 0, 0.5));
      Vector3 at() => jesse.localTransform.getTranslation();
      // The blocking value resets the anchor each frame; the additive
      // offset is along the agent's own (rotated) axes.
      for (var i = 0; i < 2; i++) {
        step(s, {
          'Jesse': AgentState(
            const {},
            const {},
            JointValue(yaw90, Vector3(1, 0, 0)),
            1,
            lunge,
          ),
        }, (_, _) => null);
        expect(at().x, closeTo(1.5, 1e-6));
        expect(at().z, closeTo(0, 1e-6));
      }
      // With no absolute value the persisted anchor takes the additive again.
      step(s, {
        'Jesse': AgentState(const {}, const {}, null, 0, lunge),
      }, (_, _) => null);
      expect(at().x, closeTo(2, 1e-6));
    });

    test(
      'Mesh <stem> - Visible keys (by name or unresolved hash) show and hide '
      'mesh nodes: <agent>/<stem> and rig meshes',
      () {
        final on = Node(name: 'obj_lamp/obj_lamp_default');
        final off = Node(name: 'obj_lamp/obj_lamp_off')..visible = false;
        root.add(
          Node(name: 'obj_lamp')
            ..add(on)
            ..add(off),
        );
        final helmet = Node(name: 'skM1_jesse_helmet')..visible = false;
        jesse.add(helmet);
        final s = SceneBinding(
          root,
          localOf: world.local,
          agents: {'Jesse', 'cam_x', 'obj_lamp'},
          log: (_) {},
          meshes: {
            'obj_lamp': ['obj_lamp_default', 'obj_lamp_off'],
            'Jesse': ['skM1_jesse_helmet'],
          },
        );
        final props = <String, Map<String, Object?>>{
          'obj_lamp': {
            // A chore key whose name the chore doesn't carry.
            symbolOf('Mesh obj_lamp_default - Visible'): false,
            'Mesh obj_lamp_off - Visible': true,
          },
          'Jesse': {'Mesh skM1_jesse_helmet - Visible': true},
        };
        step(s, {
          'obj_lamp': state(),
          'Jesse': state(),
        }, (agent, key) => props[agent]?[key]);
        expect(on.visible, isFalse);
        expect(off.visible, isTrue);
        expect(helmet.visible, isTrue);
      },
    );

    test('a missing agent or joint is logged once', () {
      final logs = <String>[];
      final s = binding(logs);
      for (var i = 0; i < 2; i++) {
        step(s, {
          'Reuben': state(),
          'Jesse': state(pose: {'zz': JointValue.identity()}),
        }, (_, _) => null);
      }
      expect(logs.where((l) => l.contains('Reuben')), hasLength(1));
      expect(logs.where((l) => l.contains('zz')), hasLength(1));
    });

    // Each scene host binds its own scene's agents; the runtime's states hold
    // every scene's (a UI host warned for every 3D agent at each change).
    test('another scene\'s agent is not this binding\'s: not logged', () {
      final logs = <String>[];
      final s = binding(logs);
      step(s, {'Olivia': state(), 'Reuben': state()}, (_, _) => null);
      expect(logs.where((l) => l.contains('Olivia')), isEmpty);
      expect(logs.where((l) => l.contains('Reuben')), hasLength(1));
    });

    test('a runtime-only agent (a look-at target) has no node and is not '
        'logged', () {
      final logs = <String>[];
      final s = SceneBinding(
        root,
        localOf: world.local,
        agents: {'Jesse'},
        log: logs.add,
        runtimeOnly: (a) => a.toLowerCase() == 'obj_lookatjesse',
      );
      step(s, {
        'obj_lookAtJesse': state(mover: JointValue.identity()),
      }, (_, _) => null);
      expect(logs, isEmpty);
    });
  });
}
