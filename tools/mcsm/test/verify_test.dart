import 'dart:io';
import 'dart:typed_data';
import 'package:mcsm_tool/mcsm_tool.dart';
import 'package:mcsm_tool/src/verify.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

Uint8List b(String s) => Uint8List.fromList(s.codeUnits);
Uint8List msv5(int defaultSize) => Uint8List.fromList([
  0x35,
  0x56,
  0x53,
  0x4D,
  defaultSize,
  0,
  0,
  0,
  ...List.filled(12, 0),
]);

void main() {
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('verify');
    buildFakeInstall(
      '${dir.path}/game',
      archives: {
        'good.ttarch2': {'a.prop': b('fine'), 'm.anm': msv5(0)},
        'bad.ttarch2': {'broken.anm': msv5(9)},
      },
      resdescs: {
        '_resdesc_50_All.lua': resdescSource(
          name: 'All',
          priority: 0,
          mode: 'constant',
          archives: ['good.ttarch2', 'bad.ttarch2'],
        ),
      },
    );
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('good archive passes; corrupt meta entry is reported', () {
    final good = verifyArchiveAt(
      '${dir.path}/game',
      '${dir.path}/game/Archives/good.ttarch2',
    );
    expect(good.ok, isTrue, reason: good.problems.join('\n'));
    expect(good.kinds['meta:MSV5'], 1);
    final bad = verifyArchiveAt(
      '${dir.path}/game',
      '${dir.path}/game/Archives/bad.ttarch2',
    );
    expect(bad.problems.single, contains('broken.anm'));
  });

  test('verify reports a corrupt entry and exits 1', () async {
    final out = StringBuffer();
    final code = await buildRunner(
      out: out,
      writeBytes: (_) {},
    ).run(['verify', '${dir.path}/game', '--jobs', '2']);
    expect(code, 1);
    expect(out.toString(), contains('FAIL'));
    expect(out.toString(), contains('bad.ttarch2'));
    expect(out.toString(), contains('PASS'));
  });
}
