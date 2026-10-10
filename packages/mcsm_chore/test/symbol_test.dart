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
}
