import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:test/test.dart';

const _depthVertex = 'depth/g.vert';
const _depthPixel = 'depth/g.frag';

/// An overlay of one slice texture and a cooked folder written into [dir].
/// The folder holds the unpulled and pulled library form of a lightmapped
/// mesh and the mesh `cooked` in one scene.
void _overlay(String dir) {
  void write(String rel, String text) => (File(
    '$dir/$rel',
  )..parent.createSync(recursive: true)).writeAsStringSync(text);
  write('metadata.yml', '# an episode\n');
  write('manifest.json', '{"season": "s1"}');
  write('textures/own.ktx2', 'ktx');
  write('cooked/shaders/buffers.glsl', '');
  write('cooked/shaders/bundle/metal/Mesh.0.shaderbundle.gz', 'bundle');
  write(
    'cooked/shaders/programs/MeshLibrary/0/lit.vert',
    'layout(location = 0) in vec4 vsi0_POSITION0;\n'
        'layout(location = 1) in vec2 vsi1_TEXCOORD4;\n',
  );
  write('cooked/shaders/programs/MeshLibrary/0/lit.frag', 'f');
  write('cooked/shaders/programs/MeshLibrary/0/lit.pulled.vert', 'v');
  write('cooked/shaders/programs/MeshLibrary/0/lit.pulled.frag', 'f');
  write(
    'cooked/Scene/cooked.json',
    jsonEncode(
      CookedScene(
        scene: 'Scene',
        inputs: const {},
        arrays: [
          CookedArray.fromJson(const {
            'file': 'a.ktx2',
            'width': 4,
            'height': 4,
            'vkFormat': 37,
            'levels': 1,
            'layers': ['inArray'],
          }),
        ],
        pools: const [],
        meshes: {
          'cooked': [
            CookedBatch(
              pool: 0,
              firstIndex: 0,
              indexCount: 6,
              baseVertex: 0,
              material: 0,
              startIndex: 0,
            ),
          ],
        },
      ).toJson()..['version'] = cookVersion,
    ),
  );
}

ShaderRecord _record(
  String stage, {
  int? pulled,
  List<String> textures = const [],
  List<int> uvSets = const [0],
}) => ShaderRecord({
  'stage': stage,
  'statics': {'PULLED': ?pulled},
  'textures': [
    for (final (i, t) in textures.indexed)
      {'name': t, 'type': 'texture2D', 'parameter': null, 'slot': i},
  ],
  'attributes': [
    for (final (i, set) in uvSets.indexed)
      {
        'location': i,
        'semantic': 'TEXCOORD',
        'index': set,
        'type': 'vec2',
        'register': i,
      },
  ],
}, null);

/// The app's records: a mesh effect read by a lightmapped draw with its
/// pulled forms, a depth pass whose pulled pixel stage reads a material
/// input, a post pixel stage without material inputs and a vertex
/// stage without a pulled form.
final _own = {
  'mesh/m.LIGHTMAP_1.vert': _record('vertex', pulled: 0, uvSets: [0, 4]),
  'mesh/m.LIGHTMAP_1.PULLED_1.vert': _record('vertex', pulled: 1),
  'mesh/m.frag': _record(
    'pixel',
    pulled: 0,
    textures: ['Sampler_sMaterialInput0'],
  ),
  'mesh/m.PULLED_1.frag': _record(
    'pixel',
    pulled: 1,
    textures: ['Sampler_sMaterialInput0'],
  ),
  'depth/g.vert': _record('vertex', pulled: 0),
  'depth/g.PULLED_1.vert': _record('vertex', pulled: 1),
  'depth/g.frag': _record('pixel', pulled: 0),
  'depth/g.PULLED_1.frag': _record(
    'pixel',
    pulled: 1,
    textures: ['Sampler_sMaterialInput0'],
  ),
  'post/plain.frag': _record('pixel'),
  'post/plain.vert': _record('vertex'),
};

DrawPlan _draw(
  String vertex,
  String? pixel, {
  String mesh = 'cooked',
  Map<int, (BufferRef, int, String)> streams = const {},
  Map<String, TextureRef>? textures,
}) => DrawPlan(
  vertex: vertex,
  pixel: pixel,
  geometry: DrawMeshGeometry(mesh, 0, 0, 6, streams: streams),
  state: const DrawState(),
  viewport: const [0, 0, 1, 1],
  vertexResources: StageResources(),
  pixelResources: StageResources(textures: textures),
);

void main() {
  late CookedChoice choice;
  setUpAll(() {
    final tmp = Directory.systemTemp.createTempSync('program_tally').path;
    addTearDown(() => Directory(tmp).deleteSync(recursive: true));
    _overlay('$tmp/ep');
    choice = CookedChoice.forSlice('$tmp/ep', own: _own)!;
  });

  test("a library form and an app's effect take their pulled forms", () {
    expect(
      choice.of('main', _draw('MeshLibrary/lit.vert', 'MeshLibrary/lit.frag')),
      (
        vertex: 'MeshLibrary/lit.vert',
        pixel: 'MeshLibrary/lit.frag',
        reason: null,
      ),
    );
    expect(
      choice
          .of(
            'main',
            _draw(
              'mesh/m.LIGHTMAP_1.vert',
              'mesh/m.frag',
              textures: const {'Sampler_sMaterialInput0': FileTexture('own')},
            ),
          )
          ?.reason,
      isNull,
    );
    expect(
      choice.of('main', _draw('post/plain.vert', 'post/plain.frag'))?.reason,
      'no pulled vertex',
    );
  });

  test('the draws that read the lightmap or Enlighten coordinates', () {
    expect(choice.readsLight('MeshLibrary/lit.vert'), isTrue);
    expect(choice.readsLight('mesh/m.LIGHTMAP_1.vert'), isTrue);
    expect(choice.readsLight('post/plain.vert'), isFalse);
    expect(choice.readsLight(_depthVertex), isFalse);
  });

  test('a pass that is not pulled has no choice', () {
    expect(
      choice.of('glow', _draw('MeshLibrary/lit.vert', 'MeshLibrary/lit.frag')),
      isNull,
    );
  });

  test("a local light's shadow pass is pulled by its prefix", () {
    final d = _draw('MeshLibrary/lit.vert', 'MeshLibrary/lit.frag');
    expect(choice.of('localShadow light_torch01', d), isNotNull);
    expect(choice.of('localShadowBlur', d), isNull);
  });

  test('the runner\'s reasons for draws without a pulled form', () {
    String? why(DrawPlan d) => choice.of('gbuffer', d)?.reason;
    const material = 'Sampler_sMaterialInput0';
    expect(
      why(_draw('MeshLibrary/lit.vert', 'MeshLibrary/lit.frag', mesh: 'x')),
      'not cooked',
    );
    expect(
      why(
        _draw(
          'MeshLibrary/lit.vert',
          'MeshLibrary/lit.frag',
          streams: {
            0: (const BufferRef('skinA'), 12, 'R32G32B32_FLOAT'),
            1: (const BufferRef('skinB'), 12, 'R32G32B32_FLOAT'),
          },
        ),
      ),
      'skinned',
    );
    expect(why(_draw('Mesh/xyz.vert', 'Mesh/xyz.frag')), 'no pulled vertex');
    expect(why(_draw(_depthVertex, 'Mesh/xyz.frag')), 'no pulled pixel');
    expect(
      why(_draw(_depthVertex, _depthPixel, textures: const {})),
      'texture not cooked',
    );
    expect(
      why(
        _draw(
          _depthVertex,
          _depthPixel,
          textures: const {material: FileTexture('inArray')},
        ),
      ),
      isNull,
    );
    expect(
      why(
        _draw(
          _depthVertex,
          _depthPixel,
          textures: const {material: FileTexture('own')},
        ),
      ),
      isNull,
    );
  });

  test('a texture that the overlay sees beneath it needs no array', () {
    final tmp = Directory.systemTemp.createTempSync('program_tally').path;
    addTearDown(() => Directory(tmp).deleteSync(recursive: true));
    _overlay('$tmp/game/ep');
    File(
      '$tmp/game/ep/metadata.yml',
    ).writeAsStringSync('# an episode\ndependencies: [s2]\n');
    // The episode's slice holds the season's texture.
    File('$tmp/game/ep/manifest.json').writeAsStringSync(
      '{"season": "s2", "assets": [{"outputs": ["textures/beneath.ktx2"]}]}',
    );
    File('$tmp/game/s2/metadata.yml')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('# the season\n');
    File('$tmp/game/s2/textures/beneath.ktx2')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('ktx');
    final c = CookedChoice.forSlice('$tmp/game/ep', own: _own)!;
    String? why(String stem) => c
        .of(
          'gbuffer',
          _draw(
            _depthVertex,
            _depthPixel,
            textures: {'Sampler_sMaterialInput0': FileTexture(stem)},
          ),
        )
        ?.reason;
    expect(why('beneath'), isNull);
    expect(why('nowhere'), 'texture not cooked');
  });

  test('a tally counts pairs per pass, mesh fallbacks and the lit draws, '
      'and reads back', () {
    final t = ProgramTally();
    final lit = _draw('MeshLibrary/lit.vert', 'MeshLibrary/lit.frag');
    final away = _draw(
      'MeshLibrary/lit.vert',
      'MeshLibrary/lit.frag',
      mesh: 'elsewhere',
    );
    final post = _draw('Post/a.vert', 'Post/a.frag');
    final plan = FramePlan(const {}, [
      RenderPassPlan('main', const [], null, [lit, away]),
      RenderPassPlan('post', const [], null, [post, lit]),
      DispatchPlan('skin', 'CS_ApplySkinning/s.comp', const [
        1,
        1,
        1,
      ], StageResources()),
    ]);
    t
      ..plan(plan, choice)
      ..plan(plan, choice);
    expect(t.frames, 2);
    const pair = 'MeshLibrary/lit.vert|MeshLibrary/lit.frag';
    expect(t.cooked, {
      pair: {'main': 2},
    });
    expect(t.own, {
      pair: {'main': 2, 'post': 2},
      'Post/a.vert|Post/a.frag': {'post': 2},
      'CS_ApplySkinning/s.comp|': {'skin': 2},
    });
    expect(t.fallbacks, {'not cooked\tmain\t$pair\telsewhere': 2});
    expect(t.litPulled, 2);
    expect(t.litRecorded, {
      'not cooked\tmain\t$pair\telsewhere': 2,
      'pass not pulled\tpost\t$pair\tcooked': 2,
    });
    final back = ProgramTally.fromJson(
      jsonDecode(jsonEncode(t.toJson())) as Map<String, Object?>,
    );
    expect(back.toJson(), t.toJson());
  });

  test('without a choice every draw counts with its own programs', () {
    final t = ProgramTally()
      ..plan(
        FramePlan(const {}, [
          RenderPassPlan('main', const [], null, [
            _draw('MeshLibrary/lit.vert', 'MeshLibrary/lit.frag'),
          ]),
        ]),
        null,
      );
    expect(t.cooked, isEmpty);
    expect(t.own, {
      'MeshLibrary/lit.vert|MeshLibrary/lit.frag': {'main': 1},
    });
    expect(t.fallbacks, isEmpty);
  });

  test('a cascade row without a pulled form is not counted', () {
    final row = _draw(
      'MeshLibrary/lit.vert',
      'MeshLibrary/lit.frag',
      mesh: 'elsewhere',
    );
    final t = ProgramTally()
      ..plan(
        FramePlan(const {}, [
          RenderPassPlan('cascadeShadows', const [], null, [])
            ..rows = RowSet([0], [row], bounds: Float32List(8)),
        ]),
        choice,
      );
    expect(t.own, isEmpty);
    expect(t.fallbacks, isEmpty);
  });
}
