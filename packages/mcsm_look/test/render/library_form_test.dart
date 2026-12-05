import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';

LookMaterial _custom(Map<String, Object?> own) => readLookMaterial({
  'extensions': {
    'MCSM_material': {
      'effect': 'mesh_clustered',
      'surface': 'surfaces/aaaa.glsl#surface_aaaa',
      'lightingModel': 'phongGloss',
      ...own,
    },
  },
}, const {})!;

void main() {
  const none = (color: false, data: false, uv1: false, uv2: false);

  test('makes a form key in the order of the statics', () {
    final m = _custom({
      'flags': ['normal'],
    });
    final form = libraryForm(
      staticBits: skinningCompute | lgtTexture,
      dynamicBits: envKeyLight | enlTexture,
      m: m,
      needs: (color: true, data: false, uv1: false, uv2: true),
      tangent: libraryTangent(m),
      uv1: false,
    );
    expect(
      libraryFormKey(form),
      'SKINNED=1,TANGENT=1,UV1=0,LIGHTMAP=1,ENLIGHTEN=1,CIN_LIGHTING=0,'
      'GLOW=0,ENV_LIGHTING=0,LINE_DEPTH=0,MAPS=0,SURFACE=1,ANIMATED=0,'
      'COLOR=1,DATA=0,UV2=1',
    );
    expect(libraryEntryKey(m), 'surfaces/aaaa.glsl#surface_aaaa|none');
  });

  test('takes the shading of a custom surface from its flags', () {
    expect(libraryShading(_custom({'flags': <String>[]})), 1);
    expect(
      libraryShading(
        _custom({
          'flags': ['specular', 'dielectric'],
        }),
      ),
      4,
    );
    expect(
      libraryShading(
        _custom({
          'flags': ['unlit'],
        }),
      ),
      0,
    );
  });

  test('fills the rows from the parameters and the agent', () {
    final m = _custom({
      'parameters': {
        'alpha': 0.5,
        'tint': [1.0, 0.5, 0.25],
        'glow': 2.0,
      },
      'conversions': {'tint': 'gamma'},
      'runtime': {'tint': 'cafecafecafecafe'},
    });
    final layout = LibraryLayout(
      [
        (name: 'alpha', at: 0, size: 1),
        (name: 'tint', at: 4, size: 3),
        (name: 'glow', at: 7, size: 1),
      ],
      const [],
      2,
      none,
    );
    final own = libraryBlock(m, layout, 2).buffer.asFloat32List();
    expect(own, [0.5, 0, 0, 0, 1, 0.5, 0.25, 2]);
    final agent = libraryBlock(
      m,
      layout,
      3,
      agent: (member, size) => member == 'tint' ? [0.5, 0.5, 0.5] : null,
    ).buffer.asFloat32List();
    // The agent's colour is raised to 2.2 as the exe's buffers take it.
    expect(agent[4], closeTo(0.2176, 1e-4));
    expect(agent.length, 12);
  });

  test('fills a moved transform\'s members from its parts', () {
    final m = _custom({
      'parameters': {
        'pabcUv0': [1.0, 0.0, 0.0, 1.0],
        'pabcUv1': [0.0, 0.0],
      },
      'transforms': {
        for (final (member, half) in const [('pabcUv0', 0), ('pabcUv1', 1)])
          member: {
            'parts': {'Scale U': 1.0, 'Scale V': 1.0},
            'runtime': {'Move U': 'cafecafecafecafe'},
            'half': half,
          },
      },
    });
    final layout = LibraryLayout(
      [(name: 'pabcUv0', at: 0, size: 4), (name: 'pabcUv1', at: 4, size: 2)],
      const [],
      2,
      none,
    );
    final moved = libraryBlock(
      m,
      layout,
      2,
      property: (p) => p == 'cafecafecafecafe' ? 0.25 : null,
    ).buffer.asFloat32List();
    // The exe's transform of the parts: the agent's move in the offset.
    expect(moved.sublist(0, 6), [1, 0, 0, 1, 0.25, 0]);
  });

  test('round-trips the index and gives each entry its rows', () {
    final index = LibraryIndex(
      {
        'a|none': LibraryLayout([(name: 'x', at: 0, size: 1)], ['diffuse'], 1, (
          color: true,
          data: false,
          uv1: false,
          uv2: true,
        )),
        'standard|b': LibraryLayout(const [], const [], 0, none),
      },
      {
        'K': (
          program: 'p',
          entries: ['a|none', 'standard|b'],
          pixelRows: 1,
          vertexRows: 3,
          inputs: 1,
          frameTextures: const ['Sampler_sAlphaMeshLinearDepth'],
          scene: true,
        ),
      },
    );
    final back = LibraryIndex.parse(index.encode());
    expect(back.indexOf('standard|b'), 1);
    expect(back.entries['a|none']!.needs.uv2, isTrue);
    expect(back.entries['a|none']!.samplers, ['diffuse']);
    expect(back.forms['K']!.frameTextures, ['Sampler_sAlphaMeshLinearDepth']);
    expect(back.rowsOf('a|none'), 3);
  });

  test('puts the entry in the draw word of a custom surface', () {
    final m = _custom({
      'flags': ['reflects'],
    });
    final b = libraryStandardBlock(m, 3 << 16 | 512).buffer.asUint32List();
    expect(b[16], StandardBits.normalized);
    expect(b[18] >> 16, 3);
    expect(b[18] & 0xffff, 512);
  });
}
