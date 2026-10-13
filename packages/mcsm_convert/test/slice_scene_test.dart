import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:scene/scene.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

const g = 0x5ce4e5; // flutter_scene glTF importer session

Map<String, Object?> agent(
  String name,
  String kind, {
  List<double> t = const [0, 0, 0],
  List<double> r = const [0, 0, 0, 1],
  String? attachAgent,
  int attachNode = 0,
  bool visible = true,
  List<(String, bool)> meshes = const [],
  String? skeleton,
  Map<String, Object?>? outputs,
  Map<String, Object?>? keys,
}) => {
  'name': name,
  'kind': kind,
  'attachAgent': attachAgent,
  'attachNode': hex64(attachNode),
  'rotation': r,
  'translation': t,
  'startVisible': visible,
  'meshes': [
    for (final (m, v) in meshes) {'mesh': m, 'visible': v},
  ],
  'skeleton': skeleton,
  'props': <String>[],
  'outputs': outputs ?? {'meshes': <String>[]},
  'keys': ?keys,
};

Map<String, Object?> manifest() => {
  'slice': 'a',
  'scene': 'a.scene',
  'agents': [
    agent('a.scene', 'scene', keys: {'Scene - Dialog Node': 'cs_x'}),
    agent(
      'Hero',
      'character',
      t: [1, 2, 3],
      r: [0, 0.7071068, 0, 0.7071068],
      skeleton: 'rig.skl',
      meshes: [('body.d3dmesh', true), ('hat.d3dmesh', false)],
      outputs: {'rig': 'rigs/hero.glb'},
    ),
    agent(
      'Guard',
      'character',
      skeleton: 'rig.skl',
      meshes: [('body.d3dmesh', true), ('hat.d3dmesh', true)],
      outputs: {'rig': 'rigs/hero.glb'},
    ),
    agent(
      'Sword',
      'mesh',
      attachAgent: 'Hero',
      attachNode: crc64OfName('hand'),
      meshes: [('sword.d3dmesh', true)],
      outputs: {
        'meshes': ['meshes/sword.glb'],
      },
    ),
    agent('Lamp', 'light', keys: {'Light Type': 1, 'Odd': 'f32:7fc00000'}),
  ],
  'assets': <Map<String, Object?>>[
    {
      'source': 'hero.prop',
      'kind': 'rig',
      'status': 'converted',
      'outputs': ['rigs/hero.glb'],
    },
    {
      'source': 'sword.d3dmesh',
      'kind': 'mesh',
      'status': 'converted',
      'outputs': ['meshes/sword.glb'],
    },
    {
      'source': 'wave.anm',
      'kind': 'animation',
      'skeleton': 'rig.skl',
      'status': 'converted',
      'outputs': ['animations/rig/wave.glb', 'animations/rig/wave.json'],
      'via': ['chore:c.chore#0@Hero'],
    },
  ],
};

SceneDocument build() => buildSliceScene(
  manifest(),
  rigNodes: {
    'rigs/hero.glb': {'root': 0, 'hand': 1, 'body': 2, 'hat': 3},
  },
  skeletonJoints: {
    'rig.skl': {crc64OfName('root'): 0, crc64OfName('hand'): 1},
  },
);

NodeSpec named(SceneDocument d, String name) =>
    d.nodes.values.firstWhere((n) => n.name == name);

ComponentSpec comp(NodeSpec n, String type) =>
    n.components.firstWhere((c) => c.type == type);

void main() {
  test(
    'transforms convert right-handed Telltale to the left-handed document',
    () {
      final t = named(build(), 'Hero').transform as TrsTransform;
      expect(t.translation.x, closeTo(1, 1e-6));
      expect(t.translation.y, closeTo(2, 1e-6));
      expect(t.translation.z, closeTo(-3, 1e-6));
      expect(t.rotation.x, closeTo(0, 1e-6));
      expect(t.rotation.y, closeTo(-0.7071068, 1e-6));
      expect(t.rotation.z, closeTo(0, 1e-6));
      expect(t.rotation.w, closeTo(0.7071068, 1e-6));
    },
  );

  test('alternate meshes (a Lua-built family) are hidden children marked '
      'with their mesh', () {
    final m = manifest();
    (m['agents'] as List).add(
      agent(
        'icon',
        'mesh',
        meshes: [('ui_action_promptFacebuttonDown.d3dmesh', true)],
        outputs: {
          'meshes': ['meshes/ui_action_promptFacebuttonDown.glb'],
          'altMeshes': ['meshes/ui_action_promptKeyboardQ.glb'],
        },
      ),
    );
    (m['assets'] as List).add({
      'source': 'x.d3dmesh',
      'kind': 'mesh',
      'status': 'converted',
      'outputs': [
        'meshes/ui_action_promptFacebuttonDown.glb',
        'meshes/ui_action_promptKeyboardQ.glb',
      ],
    });
    final d = buildSliceScene(m, rigNodes: const {}, skeletonJoints: const {});
    final base = named(d, 'icon/ui_action_promptFacebuttonDown');
    final alt = named(d, 'icon/ui_action_promptKeyboardQ');
    expect(base.visible, isTrue);
    expect(alt.visible, isFalse);
    expect(
      (comp(alt, 'telltale.altMesh').properties['mesh'] as StringValue).value,
      'ui_action_promptKeyboardQ.d3dmesh',
    );
    expect(named(d, 'icon').children, containsAll([base.id, alt.id]));
  });

  test('rig instances carry explicit per-mesh visibility', () {
    final d = build();
    Map<LocalId, bool> vis(String agent) => {
      for (final o in named(d, agent).instance!.overrides)
        if (o.path == 'visible') o.target: (o.value as BoolValue).value,
    };
    expect(named(d, 'Hero').instance!.source.key, '../rigs/hero.glb');
    expect(vis('Hero'), {
      const LocalId(g, 2): true,
      const LocalId(g, 3): false,
    });
    expect(vis('Guard'), {
      const LocalId(g, 2): true,
      const LocalId(g, 3): true,
    });
    // Mesh agents carry each mesh as its own child node (never the agent node itself).
    expect(named(d, 'Sword').instance, isNull);
    expect(named(d, 'Sword/sword').instance!.source.key, '../meshes/sword.glb');
    expect(named(d, 'Sword').children, contains(named(d, 'Sword/sword').id));
  });

  test('bone attachment grafts the host under the joint', () {
    final d = build();
    final hero = named(d, 'Hero'), sword = named(d, 'Sword');
    expect(hero.children, contains(sword.id));
    expect(hero.instance!.attachments.map((a) => (a.node, a.parent)), [
      (sword.id, const LocalId(g, 1)),
    ]);
    expect(d.roots, isNot(contains(sword.id)));
    final stub = SceneDocument();
    NodeSpec n(int i, String name, {List<LocalId> children = const []}) =>
        NodeSpec(id: LocalId(g, i), name: name, children: [...children]);
    stub
      ..addNode(n(0, 'root', children: [const LocalId(g, 1)]), root: true)
      ..addNode(n(1, 'hand'))
      ..addNode(n(2, 'body'), root: true)
      ..addNode(n(3, 'hat'), root: true);
    final composed = composeScene(d, resolve: (_) => stub);
    final hands = composed.nodes.values.where((x) => x.name == 'hand');
    expect(
      hands.any(
        (h) => h.children.any((c) => composed.node(c)?.name == 'Sword'),
      ),
      isTrue,
    );
  });

  test('clips and components', () {
    final d = build();
    final clips = comp(named(d, 'Hero'), 'telltale.clips').properties['clips'];
    expect((clips as ListValue).values.map((v) => (v as StringValue).value), [
      '../animations/rig/wave.glb',
    ]);
    final keys =
        comp(named(d, 'Lamp'), 'telltale.light').properties['keys'] as MapValue;
    expect((keys.values['Light Type'] as IntValue).value, 1);
    expect(keys.values['Odd'], isA<StringValue>());
    expect(comp(named(d, 'a.scene'), 'telltale.scene'), isNotNull);
    final ag = comp(named(d, 'Sword'), 'telltale.agent').properties;
    expect((ag['attachAgent'] as StringValue).value, 'Hero');
    expect((ag['kind'] as StringValue).value, 'mesh');
  });

  test('deterministic and round-trips', () {
    final a = writeFscene(build()), b = writeFscene(build());
    expect(a, b);
    expect(writeFscene(readFscene(a)), a);
  });

  test(
    'a single hidden mesh hides only its mesh node, not the agent or its attachments',
    () {
      final m = manifest();
      (m['agents'] as List<Map<String, Object?>>).addAll([
        agent(
          'Table',
          'mesh',
          meshes: [('table.d3dmesh', false)],
          outputs: {
            'meshes': ['meshes/table.glb'],
          },
        ),
        agent(
          'Cup',
          'mesh',
          attachAgent: 'Table',
          attachNode: crc64OfName('Table'),
          meshes: [('cup.d3dmesh', true)],
          outputs: {
            'meshes': ['meshes/cup.glb'],
          },
        ),
      ]);
      (m['assets'] as List<Map<String, Object?>>).addAll([
        for (final x in ['table', 'cup'])
          {
            'source': '$x.d3dmesh',
            'kind': 'mesh',
            'status': 'converted',
            'outputs': ['meshes/$x.glb'],
          },
      ]);
      final d = buildSliceScene(
        m,
        rigNodes: const {},
        skeletonJoints: const {},
      );
      // A rigid mesh GLB has a single root, which composition merges into the instance node.
      SceneDocument single(String name) {
        final doc = SceneDocument();
        doc.addNode(NodeSpec(id: const LocalId(g, 0), name: name), root: true);
        return doc;
      }

      final composed = composeScene(
        d,
        resolve: (ref) => ref.key.contains('rigs/')
            ? (SceneDocument()
                ..addNode(
                  NodeSpec(id: const LocalId(g, 0), name: 'r'),
                  root: true,
                )
                ..addNode(
                  NodeSpec(id: const LocalId(g, 1), name: 'h'),
                  root: true,
                )
                ..addNode(
                  NodeSpec(id: const LocalId(g, 2), name: 'b'),
                  root: true,
                )
                ..addNode(
                  NodeSpec(id: const LocalId(g, 3), name: 'x'),
                  root: true,
                ))
            : single(ref.key),
      );
      NodeSpec c(String name) =>
          composed.nodes.values.firstWhere((n) => n.name == name);
      expect(c('Table').visible, isTrue);
      expect(c('Table/table').visible, isFalse);
      expect(c('Table').children, contains(c('Cup').id));
      expect(c('Cup').visible, isTrue);
    },
  );

  test(
    'outputs that failed to convert are not instanced; they are recorded',
    () {
      final m = manifest();
      for (final a in (m['assets'] as List).cast<Map<String, Object?>>()) {
        if (a['kind'] == 'rig' || a['kind'] == 'mesh') a['status'] = 'failed';
      }
      final d = buildSliceScene(
        m,
        rigNodes: const {},
        skeletonJoints: {
          'rig.skl': {crc64OfName('root'): 0, crc64OfName('hand'): 1},
        },
      );
      expect(named(d, 'Hero').instance, isNull);
      final missing =
          comp(named(d, 'Hero'), 'telltale.agent').properties['missingOutputs']
              as ListValue;
      expect(missing.values.map((v) => (v as StringValue).value), [
        'rigs/hero.glb',
      ]);
      expect(
        d.nodes.values.where((n) => n.name == 'Sword/sword'),
        isEmpty,
        reason: 'no child for an unconverted mesh',
      );
      expect(
        (comp(named(d, 'Sword'), 'telltale.agent').properties['missingOutputs']
                as ListValue)
            .values
            .map((v) => (v as StringValue).value),
        ['meshes/sword.glb'],
      );
    },
  );

  test('self and cyclic attachments become flagged roots, never orphans', () {
    final m = manifest();
    (m['agents'] as List<Map<String, Object?>>).addAll([
      agent(
        'Loop',
        'other',
        attachAgent: 'Loop',
        attachNode: crc64OfName('Loop'),
      ),
      agent('A', 'other', attachAgent: 'B', attachNode: crc64OfName('B')),
      agent('B', 'other', attachAgent: 'A', attachNode: crc64OfName('A')),
    ]);
    final d = buildSliceScene(m, rigNodes: const {}, skeletonJoints: const {});
    final reachable = <LocalId>{};
    void visit(LocalId id) {
      if (!reachable.add(id)) return;
      d.node(id)!.children.forEach(visit);
    }

    d.roots.forEach(visit);
    expect(reachable.length, d.nodes.length, reason: 'every node is reachable');
    for (final n in ['Loop', 'A', 'B']) {
      final props = comp(named(d, n), 'telltale.agent').properties;
      expect(props['attachInvalid'], isA<StringValue>(), reason: n);
    }
  });

  test('overlay-scene agents (manifest `scene`, e.g. ui_overlay) are not '
      'placed in the 3D scene', () {
    final m = manifest();
    (m['agents'] as List<Map<String, Object?>>).add({
      ...agent('ui_fade', 'other'),
      'scene': 'ui_x.scene',
    });
    final d = buildSliceScene(m, rigNodes: const {}, skeletonJoints: const {});
    expect(d.nodes.values.where((n) => n.name == 'ui_fade'), isEmpty);
  });

  test('a prop clip (sidecar only, no .glb) carries no glTF clip for its '
      'agent', () {
    final m = manifest();
    (m['assets'] as List).add({
      'kind': 'animation',
      'status': 'converted',
      'outputs': ['animations/_props/swing.json'],
      'via': ['chore:c#0@Hero'],
    });
    expect(
      () => buildSliceScene(m, rigNodes: const {}, skeletonJoints: const {}),
      returnsNormally,
    );
  });

  // Episode M0 (R1): one .fscene per 3D scene of an episode slice, from that
  // scene's own agents (every one tagged) and their own clips.
  test('an episode scene holds only its own agents, with their own clips', () {
    Map<String, Object?> tag(Map<String, Object?> a, String sc) => {
      ...a,
      'scene': sc,
    };
    final m = {
      'slice': 'ep',
      'scene': 'a.scene',
      'agents': [
        tag(agent('a.scene', 'scene'), 'a.scene'),
        tag(agent('Hero', 'other', t: [1, 0, 0]), 'a.scene'),
        tag(agent('b.scene', 'scene'), 'b.scene'),
        tag(agent('Hero', 'other', t: [2, 0, 0]), 'b.scene'),
        tag(agent('ui_x', 'other'), 'ui_x.scene'),
      ],
      'assets': [
        for (final (anm, sc) in [('wa', 'a.scene'), ('wb', 'b.scene')])
          {
            'source': '$anm.anm',
            'kind': 'animation',
            'skeleton': 'rig.skl',
            'status': 'converted',
            'outputs': ['animations/rig/$anm.glb'],
            'via': ['chore:c.chore#0@Hero@$sc'],
          },
      ],
    };
    SceneDocument of(String sc) => buildSliceScene(
      m,
      scene: sc,
      rigNodes: const {},
      skeletonJoints: const {},
    );
    final b = of('b.scene');
    expect(b.nodes.values.map((n) => n.name).toSet(), {'b.scene', 'Hero'});
    final hero = named(b, 'Hero');
    expect((hero.transform as TrsTransform).translation.x, closeTo(2, 1e-6));
    expect(
      (comp(hero, 'telltale.clips').properties['clips'] as ListValue).values
          .map((v) => (v as StringValue).value),
      ['../animations/rig/wb.glb'],
    );
    expect(b.documentId, isNot(of('a.scene').documentId));
    // The default is the manifest's main scene (tagged or untagged agents).
    expect(
      buildSliceScene(m, rigNodes: const {}, skeletonJoints: const {})
          .nodes
          .values
          .map((n) => (n.name, (n.transform as TrsTransform).translation.x)),
      [('a.scene', 0), ('Hero', 1)],
    );
  });
}
