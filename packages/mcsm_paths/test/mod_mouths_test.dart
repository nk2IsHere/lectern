import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

void main() {
  String mistake(String text) {
    try {
      readModMouths(text);
    } on ModMouthsError catch (e) {
      return e.message;
    }
    return '';
  }

  test('a record has the shapes of the mouth with their times', () {
    final [m] = readModMouths('''
- line: 367176410 # Olivia
  length: 1.933
  mouth: >-
    0 EE, 0.20 U,
    1.43 Default
''');
    expect((m.line, m.length), (367176410, 1.933));
    expect(m.shapes, [(0, 'EE'), (0.2, 'U'), (1.43, 'Default')]);
    expect(readModMouths(''), isEmpty);
  });

  test('a mistake names its record', () {
    String mouth(String shapes, [String length = '2']) =>
        mistake('- {line: 1, length: $length, mouth: "$shapes"}');
    expect(mouth('0 EE'), isEmpty);
    expect(mouth('0 X'), contains('record 1: it has no shape "X".'));
    expect(mouth('EE'), contains('"EE" is not a time and a shape.'));
    expect(mouth('0 EE, 0 U'), contains('do not go up'));
    expect(mouth('0 EE, 3 U'), contains('do not go up'));
    expect(mouth('0 EE', '0'), contains('its "length" is no time.'));
    expect(mistake('- {line: a}'), contains('not the number of a voice line'));
    expect(mistake('- {from: 1}'), contains('unknown "from"'));
    expect(mistake('line: 1'), 'Its mouths.yml is not a list.');
  });
}
