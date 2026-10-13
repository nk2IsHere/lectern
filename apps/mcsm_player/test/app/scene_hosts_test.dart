import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/scene_hosts.dart';

/// Episode M0b (Task 4): one host per 3D scene — mounted on the game's
/// open, built ahead on ScenePreload, disposed when its scene is gone.
void main() {
  late List<String> loads, disposed;
  late Map<String, Completer<String>> pending;
  late SceneHosts<String> hosts;

  setUp(() {
    loads = [];
    disposed = [];
    pending = {};
    hosts = SceneHosts<String>(
      load: (scene) {
        loads.add(scene);
        return (pending[scene] = Completer<String>()).future;
      },
      dispose: disposed.add,
    );
  });

  void finish(String scene) => pending[scene]!.complete('host:$scene');

  test('show loads the scene once and makes it current', () async {
    final f = hosts.show('a.scene');
    finish('a.scene');
    expect(await f, 'host:a.scene');
    expect(hosts.current, 'host:a.scene');
    expect(await hosts.show('A.scene'), 'host:a.scene');
    expect(loads, ['a.scene']);
  });

  test('a preload is awaited by the open, never loaded twice', () async {
    hosts.preload('b.scene');
    hosts.preload('b.scene');
    final f = hosts.show('b.scene');
    finish('b.scene');
    expect(await f, 'host:b.scene');
    expect(loads, ['b.scene']);
  });

  test('closed scenes are disposed; a pending preload survives one change, '
      'then goes if its scene never opened', () async {
    final a = hosts.show('a.scene');
    finish('a.scene');
    await a;
    hosts.preload('c.scene');
    finish('c.scene');
    final b = hosts.show('b.scene');
    finish('b.scene');
    await b;
    // a closed; c was asked for before this change: kept.
    hosts.retain({'b.scene'});
    expect(disposed, ['host:a.scene']);
    // The next change: c never opened, so it goes too.
    final d = hosts.show('d.scene');
    finish('d.scene');
    await d;
    hosts.retain({'d.scene'});
    expect(disposed, ['host:a.scene', 'host:c.scene', 'host:b.scene']);
  });

  test('show(null) leaves no current host', () async {
    final a = hosts.show('a.scene');
    finish('a.scene');
    await a;
    expect(await hosts.show(null), isNull);
    expect(hosts.current, isNull);
  });
}
