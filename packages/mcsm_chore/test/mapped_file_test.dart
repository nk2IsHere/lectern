import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:mcsm_chore/src/slice/mapped_file.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

void main() {
  late String dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('mapped').path);
  tearDown(() => Directory(dir).deleteSync(recursive: true));

  Uint8List text(int n, int seed) =>
      Uint8List.fromList([for (var i = 0; i < n; i++) 97 + (i * seed) % 26]);

  test('a file, a stored entry and a compressed one read their bytes', () {
    // Entries past the first 64 KB of the archive start inside a page.
    final r = Random(1);
    final pad = Uint8List.fromList([
      for (var i = 0; i < 100000; i++) r.nextInt(256),
    ]);
    File('$dir/a/pad.bin')
      ..createSync(recursive: true)
      ..writeAsBytesSync(pad);
    File('$dir/a/manifest.json').writeAsBytesSync(text(70000, 3));
    File('$dir/a/cooked/agents.json')
      ..createSync(recursive: true)
      ..writeAsBytesSync(text(5000, 5));
    File('$dir/a/other.json').writeAsBytesSync(text(9000, 1));
    final file = sliceGameFile('$dir/a', 'manifest.json')!;
    expect(mappedFile(file), text(70000, 3));

    packOverlay('$dir/a', order: ['pad.bin', 'manifest.json']);
    final stored = sliceGameFile('$dir/a', 'manifest.json')!;
    expect(stored.storedRange!.offset, greaterThan(65536));
    expect(stored.storedRange!.offset % 65536, isNot(0));
    expect(mappedFile(stored), text(70000, 3));
    expect(identical(mappedFile(stored), mappedFile(stored)), isTrue);
    expect(
      mappedFile(sliceGameFile('$dir/a', 'cooked/agents.json')!),
      text(5000, 5),
    );
    final packed = sliceGameFile('$dir/a', 'other.json')!;
    expect(packed.storedRange, isNull);
    expect(mappedFile(packed), text(9000, 1));
  });
}
