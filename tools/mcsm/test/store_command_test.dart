import 'dart:io';

import 'package:mcsm_tool/mcsm_tool.dart';
import 'package:test/test.dart';

// The store's commands through the command line, as the migration and the
// refresh flow call them.
void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('store_cmd'));
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<int> run(List<String> args) async {
    final out = StringBuffer();
    final code = await buildRunner(out: out, writeBytes: (_) {}).run(args);
    return code ?? 0;
  }

  test('add, make, check, take and stale run from the command line', () async {
    final slice = Directory('${tmp.path}/slice')..createSync();
    File('${slice.path}/textures/x.png')
      ..createSync(recursive: true)
      ..writeAsStringSync('x');
    final store = '--store=${tmp.path}/store';
    expect(
      await run([
        'store',
        store,
        'add',
        slice.path,
        '--as=s1/e',
        '--stamp=unknown',
      ]),
      0,
    );
    expect(
      await run(['store', store, 'make', '${tmp.path}/tree', '--as=s1/e']),
      0,
    );
    expect(
      await run(['store', store, 'check', '${tmp.path}/tree', '--as=s1/e']),
      0,
    );
    expect(await run(['store', store, 'check']), 0);
    expect(await run(['store', store, 'stats']), 0);
    final copy = Directory('${tmp.path}/copy')..createSync();
    File('${copy.path}/textures/x.png')
      ..createSync(recursive: true)
      ..writeAsStringSync('y');
    expect(
      await run([
        'store',
        store,
        'take',
        copy.path,
        '--as=s1/e',
        '--replace=${tmp.path}/tree',
        '--stamp=abc',
      ]),
      0,
    );
    expect(File('${tmp.path}/tree/textures/x.png').readAsStringSync(), 'y');
    expect(
      await run(['store', store, 'stale', '--as=s1/e', '--repo=${tmp.path}']),
      0,
    );
  });
}
