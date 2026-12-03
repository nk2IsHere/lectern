import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:test/test.dart';

const _depthVertex = 'SceneGBuffer/0000000000000000.q0.s0.d0.p0.vert';
const _depthPixel = 'SceneGBuffer/0000000000000000.q0.s0.d0.p0.frag';

/// An overlay of one slice texture and a cooked folder with a merged
/// program, a depth pass's programs and the meshes `cooked` and `shadowed`
/// in one scene, written into [dir].
void _overlay(String dir) {
  void write(String rel, String text) => (File(
    '$dir/$rel',
  )..parent.createSync(recursive: true)).writeAsStringSync(text);
  write('metadata.yml', '# an episode\n');
  write('textures/own.ktx2', 'ktx');
  write('cooked/shaders/buffers.glsl', '');
  write('cooked/shaders/bundle/metal/Mesh.0.shaderbundle.gz', 'bundle');
  write('cooked/shaders/programs/MeshMerged/0/m7.vert', 'v');
  write('cooked/shaders/programs/MeshMerged/0/m7.frag', 'f');
  write(
    'cooked/shaders/programs/${_depthVertex.replaceFirst('/', '/0/')}',
    'v',
  );
  write(
    'cooked/shaders/programs/${_depthPixel.replaceFirst('/', '/0/')}',
    'uniform texture2D Sampler_sMaterialInput0;\nvoid main() {}\n',
  );
  write(
    'cooked/shaders/merged.json',
    jsonEncode({
      'abc': {'program': 'm7'},
    }),
  );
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
    choice = CookedChoice.forSlice('$tmp/ep')!;
  });

  test('a merged Mesh draw takes its merged programs', () {
    expect(choice.of('main', _draw('Mesh/abc.vert', 'Mesh/abc.frag')), (
      vertex: 'MeshMerged/m7.vert',
      pixel: 'MeshMerged/m7.frag',
      reason: null,
    ));
  });

  test('a pass that is not pulled has no choice', () {
    expect(choice.of('glow', _draw('Mesh/abc.vert', 'Mesh/abc.frag')), isNull);
  });

  test('the runner\'s reasons for draws without a pulled form', () {
    String? why(DrawPlan d) => choice.of('gbuffer', d)?.reason;
    const material = 'Sampler_sMaterialInput0';
    expect(
      why(_draw('Mesh/abc.vert', 'Mesh/abc.frag', mesh: 'elsewhere')),
      'not cooked',
    );
    expect(
      why(
        _draw(
          'Mesh/abc.vert',
          'Mesh/abc.frag',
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

  test('a tally counts pairs per pass and mesh fallbacks, and reads back', () {
    final t = ProgramTally();
    final merged = _draw('Mesh/abc.vert', 'Mesh/abc.frag');
    final away = _draw('Mesh/abc.vert', 'Mesh/abc.frag', mesh: 'elsewhere');
    final post = _draw('Post/a.vert', 'Post/a.frag');
    final plan = FramePlan(const {}, [
      RenderPassPlan('main', const [], null, [merged, away]),
      RenderPassPlan('post', const [], null, [post]),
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
    expect(t.cooked, {
      'MeshMerged/m7.vert|MeshMerged/m7.frag': {'main': 2},
    });
    expect(t.own, {
      'Mesh/abc.vert|Mesh/abc.frag': {'main': 2},
      'Post/a.vert|Post/a.frag': {'post': 2},
      'CS_ApplySkinning/s.comp|': {'skin': 2},
    });
    expect(t.fallbacks, {
      'not cooked\tmain\tMesh/abc.vert|Mesh/abc.frag\telsewhere': 2,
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
            _draw('Mesh/abc.vert', 'Mesh/abc.frag'),
          ]),
        ]),
        null,
      );
    expect(t.cooked, isEmpty);
    expect(t.own, {
      'Mesh/abc.vert|Mesh/abc.frag': {'main': 1},
    });
    expect(t.fallbacks, isEmpty);
  });

  test('a cascade row without a pulled form is not counted', () {
    final row = _draw('Mesh/abc.vert', 'Mesh/abc.frag', mesh: 'elsewhere');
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
