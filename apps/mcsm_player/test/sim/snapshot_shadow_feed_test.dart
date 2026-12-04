@TestOn('mac-os || linux')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_game/mcsm_game.dart'
    show RouteFormat, RouteRecorder, ShadowProcess;
import 'package:mcsm_player/src/sim/snapshot_shadow.dart';

const _format = RouteFormat('test');

void main() {
  test(
    'a shadow that ends early stops the feed and the recording goes on',
    () async {
      final dir = Directory.systemTemp.createTempSync('shadow_feed');
      addTearDown(() => dir.deleteSync(recursive: true));
      // A shadow that reads its configuration and one line, then fails.
      final exe = File('${dir.path}/shadow')
        ..writeAsStringSync('#!/bin/sh\nread a\nread b\nexit 255\n');
      Process.runSync('chmod', ['+x', exe.path]);
      final rec = RouteRecorder(_format, const {'seed': 1});
      final log = <String>[];
      final feed = SnapshotShadowFeed(
        rec,
        config: const {'slice': 'x'},
        log: log.add,
        start: ({required config, required lines, required log}) =>
            ShadowProcess.start(
              exe.path,
              config: config,
              lines: lines,
              log: log,
            ),
      );
      for (var i = 0; i < 200 && !log.any((l) => l.contains('exited')); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(log, contains('snapshot shadow: exited (255)'));
      final pad = 'x' * 4096;
      for (var i = 0; i < 2000; i++) {
        rec.addFrame(1 / 60, {'pad': pad});
        if (rec.onLine == null) break;
        if (i % 100 == 0) await Future<void>.delayed(Duration.zero);
      }
      expect(rec.frames, greaterThan(0));
      feed.close();
    },
  );

  test('a shadow whose input closes stops the feed with one line', () async {
    final dir = Directory.systemTemp.createTempSync('shadow_feed');
    addTearDown(() => dir.deleteSync(recursive: true));
    // A shadow that reads its configuration and one line, closes its input
    // and ends a little later.
    final exe = File('${dir.path}/shadow')
      ..writeAsStringSync(
        '#!/bin/sh\nread a\nread b\nexec 0<&-\necho closed\nsleep 2\n',
      );
    Process.runSync('chmod', ['+x', exe.path]);
    final rec = RouteRecorder(_format, const {'seed': 1});
    final log = <String>[];
    final feed = SnapshotShadowFeed(
      rec,
      config: const {'slice': 'x'},
      log: log.add,
      start: ({required config, required lines, required log}) =>
          ShadowProcess.start(exe.path, config: config, lines: lines, log: log),
    );
    for (var i = 0; i < 200 && !log.any((l) => l.contains('closed')); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    final pad = 'x' * 4096;
    for (var i = 0; i < 400 && rec.onLine != null; i++) {
      rec.addFrame(1 / 60, {'pad': pad});
      await Future<void>.delayed(Duration.zero);
    }
    expect(rec.onLine, isNull);
    expect(
      log.where((l) => l.startsWith('snapshot shadow: stopped taking')),
      hasLength(1),
    );
    feed.close();
  });

  test('a write that fails stops the feed with one line', () async {
    final rec = RouteRecorder(_format, const {'seed': 1});
    final log = <String>[];
    final shadow = _Ended();
    SnapshotShadowFeed(
      rec,
      config: const {},
      log: log.add,
      start: ({required config, required lines, required log}) async => shadow,
    );
    await Future<void>.delayed(Duration.zero);
    rec.addFrame(1 / 60, const {});
    rec.addFrame(1 / 60, const {});
    expect(rec.onLine, isNull);
    expect(shadow.closed, isTrue);
    expect(log, hasLength(1));
    expect(log.single, startsWith('snapshot shadow: stopped taking'));
  });

  test('no shadow built stops the feed with one line', () async {
    final rec = RouteRecorder(_format, const {'seed': 1});
    final log = <String>[];
    SnapshotShadowFeed(
      rec,
      config: const {},
      log: log.add,
      start: ({required config, required lines, required log}) async => null,
    );
    rec.addFrame(1 / 60, const {});
    await Future<void>.delayed(Duration.zero);
    expect(rec.onLine, isNull);
    expect(log, hasLength(1));
    expect(log.single, startsWith('snapshot shadow: not built'));
  });

  test('the shadow is the one of the tree that holds the program', () {
    final dir = Directory.systemTemp.createTempSync('shadow_tree');
    addTearDown(() => dir.deleteSync(recursive: true));
    final root = dir.resolveSymbolicLinksSync();
    File('$root/pubspec.yaml').writeAsStringSync('name: mcsm_workspace\n');
    final bin = Directory(
      '$root/apps/mcsm_player/build/snapshot-shadow/bundle/bin',
    )..createSync(recursive: true);
    File('${bin.path}/snapshot_shadow').writeAsStringSync('');
    final app = Directory('$root/apps/mcsm_player/build/macos/Lectern')
      ..createSync(recursive: true);
    expect(
      snapshotShadowExecutable(executable: '${app.path}/Lectern'),
      '${bin.path}/snapshot_shadow',
    );
  });
}

/// A shadow whose process has ended. A write fails with a broken pipe.
final class _Ended implements ShadowProcess {
  var closed = false;
  @override
  void add(String line) => throw const SocketException(
    'Write failed',
    osError: OSError('Broken pipe', 32),
  );
  @override
  void close() => closed = true;
}
