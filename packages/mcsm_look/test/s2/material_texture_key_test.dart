// A material texture's runtime key on the mesh agent picks the texture it
// draws, whether Lua set it (a handle with its file) or a chore keyed it (the
// file name): the recap's sky draws the moon once cs_Enter_16 keys its
// `obj_skydomeSunA - Texture` to obj_skydomeMoonA. [ORACLE2 ep201 new game,
// the recap's town fair at night]
import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';

const _diffuse = '8648fa82d1dbee1a'; // Material - Diffuse Texture
const _runtime = '95a7775b9168855f'; // obj_skydomeSunA - Texture

void main() {
  final material = S2Material.fromRecord({
    'name': 'aa0ad28db0fd3b09',
    'runtime': {_diffuse: _runtime},
    'flags': 5,
    'slots': {
      '0': {
        'parameters': <Object?>[],
        'textures': [
          {
            'key': _diffuse,
            'file': 'obj_skydomeSunA.d3dtx',
            'input': 0,
            'property': -1,
            'types': [1],
          },
        ],
        'transforms': <Object?>[],
        'preShaders': <Object?>[],
        'passes': <Object?>[],
        'channels': <int>[],
        'shaderInputs': <int>[],
        'flags': 0,
        'rows': [0, 0],
        'inputs': 0,
      },
    },
  });

  String? drawn(Object? agentValue) => s2MaterialBuffers(
    material,
    materialKeys: (_) => null,
    agentKeys: (k) => k == _runtime ? agentValue : null,
  ).textures[0];

  test('without the key the material draws its own texture', () {
    expect(drawn(null), 'obj_skydomeSunA.d3dtx');
  });

  test('a handle set from Lua draws its file', () {
    expect(
      drawn({r'$handle': 'f9c7cb0a41bf3e2f', 'file': 'obj_skydomeMoonA.d3dtx'}),
      'obj_skydomeMoonA.d3dtx',
    );
  });

  test('a chore-keyed handle draws the file it names', () {
    expect(drawn('obj_skydomeMoonA.d3dtx'), 'obj_skydomeMoonA.d3dtx');
  });

  test('a handle without a file name binds nothing', () {
    expect(drawn({r'$handle': 'f9c7cb0a41bf3e2f'}), isNull);
    expect(drawn('f9c7cb0a41bf3e2f'), isNull);
  });
}
