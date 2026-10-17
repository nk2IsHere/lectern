import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:telltale/telltale.dart' as tt;
import 'package:test/test.dart';

void main() {
  test('symbolOf is Telltale\'s crc64 of the lowercased name, as 16 hex', () {
    expect(symbolOf('Speaker - Mouth Shape'), 'adabdb16901a7989');
    for (final n in [
      'Runtime: Visible',
      'Active Camera',
      'Chore- Agent Name Remap',
      'x',
      '',
    ]) {
      expect(symbolOf(n), tt.hex64(tt.crc64OfName(n)), reason: n);
    }
  });

  test('symbolOfConcat continues the CRC from a name or its Symbol', () {
    expect(symbolOfConcat('root', 'obj_mineCart'), '3cd30d731db4d3ed');
    expect(
      symbolOfConcat(symbolOf('root'), 'obj_mineCart'),
      '3cd30d731db4d3ed',
    );
    expect(symbolOfConcat('Hand', 'Jesse'), symbolOf('HandJesse'));
  });

  test('controls carry their symbol, named or not', () {
    expect(
      Control.fromKeyframed({
        r'$type': 'KeyframedValue<bool>',
        'Baseclass_AnimatedValueInterface<T>': {
          'Baseclass_AnimationValueInterfaceBase': {
            'mName': {r'$sym': 'a3a7a0a8f0e44a68', 'name': 'Runtime: Visible'},
          },
        },
        'mSamples': [],
      }).crc,
      'a3a7a0a8f0e44a68',
    );
  });

  test('symbolKey is symbolOf as an int, and both are stable on repeat', () {
    for (final n in [
      'Runtime: Visible',
      'Walk Animation - Idle',
      'Ünïcode',
      '',
    ]) {
      final hex = symbolOf(n);
      final want =
          (int.parse(hex.substring(0, 8), radix: 16) << 32) |
          int.parse(hex.substring(8), radix: 16);
      expect(symbolKey(n), want, reason: n);
      expect(symbolKey(n), symbolKey(n));
      expect(identical(symbolOf(n), symbolOf(n)), isTrue, reason: 'memoised');
    }
  });

  // perf C1: names are lowercased once, not per lookup.
  test('lowerName equals toLowerCase and returns the same instance', () {
    for (final n in ['Jesse', 'OBJ_FlintSteel', 'ünï', '']) {
      expect(lowerName(n), n.toLowerCase());
      expect(identical(lowerName(n), lowerName(n)), isTrue);
    }
  });
}
