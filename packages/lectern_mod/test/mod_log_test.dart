import 'package:lectern_mod/host.dart';
import 'package:test/test.dart';

void main() {
  test('a flood of texts is cut and counted', () {
    final lines = <String>[];
    var now = 0;
    final log = ModLog('a', lines.add, milliseconds: () => now);
    for (var i = 0; i < 1000; i++) {
      log.add('text $i');
    }
    expect(lines, hasLength(21));
    expect(lines.first, 'mod a: text 0');
    expect(lines.last, contains('too many texts'));
    now = 1000;
    log.add('again');
    expect(lines.skip(21), [
      'mod a: 980 more texts were left out.',
      'mod a: again',
    ]);
  });
}
