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
  'assets': [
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
    expect(named(d, 'Sword').instance!.source.key, '../meshes/sword.glb');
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
}
