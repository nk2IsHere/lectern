// A legacy material's blend mode is the agent's value of its
// mLegacyBlendModeRuntimeProperty key (the sky's stars: 5, additive), which
// the slice's material record carries.
import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';

void main() {
  Map<String, Object?> record([String? legacy]) => {
    'name': '0000000000000001',
    'runtime': <String, String>{},
    'flags': 0,
    'slots': <String, Object?>{},
    'legacyBlend': ?legacy,
  };

  test('a record names its legacy blend key', () {
    expect(
      T3Material.fromRecord(record('2806db239fa7a80b')).legacyBlend,
      '2806db239fa7a80b',
    );
  });

  test('a material without one has none', () {
    expect(T3Material.fromRecord(record()).legacyBlend, isNull);
  });
}
