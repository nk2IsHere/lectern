import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/debug/saves.dart';

/// docs/superpowers/specs/2026-10-14-save-load-design.md R3–R5.
void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('mcsm_saves'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('a store snapshot copies the live store (an empty one when there is '
      'none yet)', () {
    final live = Directory('${tmp.path}/live/bundles')
      ..createSync(recursive: true);
    File('${live.path}/a.bundle.json').writeAsStringSync('{"x":1}');
    File('${tmp.path}/live/store.json').writeAsStringSync('{}');
    final snap = snapshotStore('${tmp.path}/live', root: '${tmp.path}/snaps');
    expect(File('$snap/bundles/a.bundle.json').readAsStringSync(), '{"x":1}');
    expect(File('$snap/store.json').existsSync(), isTrue);
    final empty = snapshotStore('${tmp.path}/none', root: '${tmp.path}/snaps');
    expect(Directory(empty).existsSync(), isTrue);
    expect(empty, isNot(snap));
  });

  test('debug saves: written numbered under the run, listed newest first '
      'across runs', () {
    final runs = Directory('${tmp.path}/runs');
    final r1 = Directory('${runs.path}/20261014-100000')
      ..createSync(recursive: true);
    final r2 = Directory('${runs.path}/20261014-110000')
      ..createSync(recursive: true);
    const route = '{"mcsmRoute":1,"seed":1}\n';
    final a = writeDebugSave(
      r1,
      route: route,
      t: 12.5,
      frame: 750,
      scene: 'adv_forestTreehouse.scene',
      slice: '/s',
    );
    final b = writeDebugSave(
      r1,
      route: route,
      t: 20,
      frame: 1200,
      scene: 'adv_forestStage.scene',
      slice: '/s',
    );
    final c = writeDebugSave(
      r2,
      route: route,
      t: 3,
      frame: 180,
      scene: 'adv_theEnd.scene',
      slice: '/s',
    );
    expect(a.path, endsWith('20261014-100000/saves/1'));
    expect(b.path, endsWith('20261014-100000/saves/2'));
    expect(File('${a.path}/route.jsonl').readAsStringSync(), route);
    final list = debugSaves(runs.path);
    expect([for (final s in list) s.dir], [c.path, b.path, a.path]);
    expect(list.first.t, 3);
    expect(list.first.label, contains('adv_theEnd'));
    expect(list[1].frame, 1200);
  });

  test('a debug save with its moment game save falls back to loading it; '
      'one without has no fallback', () {
    final runs = Directory('${tmp.path}/runs/r1')..createSync(recursive: true);
    final dir = writeDebugSave(
      runs,
      route: '{"mcsmRoute":1,"seed":1}\n',
      t: 5,
      frame: 300,
      scene: 'adv_wilderness.scene',
      slice: '/s',
    );
    expect(debugSaves('${tmp.path}/runs').single.fallback, isNull);
    File('${dir.path}/store/bundles/_mcsm_moment.bundle.json')
      ..createSync(recursive: true)
      ..writeAsStringSync('{}');
    expect(debugSaves('${tmp.path}/runs').single.fallback, {
      'kind': 'load',
      'bundle': '_mcsm_moment.bundle',
      'store': '${dir.path}/store',
    });
  });
}
