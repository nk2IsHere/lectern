// A run that the main menu started keeps its record for diagnosis only while
// Enable Developer Options is on. A developer's run keeps it always.
import 'dart:io';

import 'package:flutter_gpu/gpu.dart' as gpu;
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/debug/debug_state.dart';
import 'package:mcsm_player/src/app/developer_options.dart';
import 'package:mcsm_player/src/app/launch/args.dart';
import 'package:mcsm_player/src/app/run_trace.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show EventLog;
import 'package:prismarine_debug/prismarine_debug.dart'
    show FrameCopy, HistoryMeta;

final class _NoCopy implements FrameCopy {
  @override
  gpu.RenderPipeline get pipeline => throw StateError('no GPU in this test');

  @override
  gpu.UniformSlot get source => throw StateError('no GPU in this test');
}

PlayerArgs _menu({bool developer = false, List<String> more = const []}) =>
    PlayerArgs.parse([
      '--slice=/s',
      '--menu',
      if (developer) '--render-pref=$developerKey=1',
      ...more,
    ]);

void main() {
  test('a menu run keeps the record only with Enable Developer Options, a '
      'developer\'s run always, and a run-folder tool or --diagnostics '
      'decides over both', () {
    expect(_menu().diagnostics, isFalse);
    expect(PlayerArgs.parse([]).diagnostics, isFalse);
    expect(_menu(developer: true).diagnostics, isTrue);
    expect(PlayerArgs.parse(['--slice=/s']).diagnostics, isTrue);
    expect(PlayerArgs.parse(['--launcher']).diagnostics, isTrue);
    for (final tool in [
      '--shot-at=5',
      '--record-frames=5',
      '--review-at=5',
      '--dump-at=5',
      '--catch=on',
      '--diagnostics=on',
    ]) {
      expect(_menu(more: [tool]).diagnostics, isTrue, reason: tool);
    }
    expect(
      PlayerArgs.parse(['--slice=/s', '--diagnostics=off']).diagnostics,
      isFalse,
    );
    expect(
      () => PlayerArgs.parse(['--slice=/s', '--diagnostics=maybe']),
      throwsA(isA<UsageError>()),
    );
    // The option as Settings changes it in the menu, before a start.
    final a = _menu()..renderPrefs = {developerKey: '1'};
    expect(a.diagnostics, isTrue);
  });

  test('a menu run without the option makes no run folder and keeps no '
      'frame copies; a developer\'s run makes both', () async {
    final tmp = Directory.systemTemp.createTempSync('run_record');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final root = '${tmp.path}/runs';
    final meta = const HistoryMeta(frame: 1, time: 0, wall: 0);

    final off = _menu().diagnostics;
    expect(openRunRecord(keep: off, root: root), isNull);
    expect(Directory(root).existsSync(), isFalse);
    final none = reviewHistory(
      keep: off,
      seconds: 3,
      catchGlitches: false,
      copy: _NoCopy(),
    );
    expect((none.capacity, none.enabled), (0, false));
    // The paint asks for no copy of the shown frame.
    expect(none.painted(meta), isFalse);
    expect(none.length, 0);

    final on = PlayerArgs.parse(['--slice=/s']).diagnostics;
    final trace = openRunRecord(keep: on, root: root);
    expect(trace, isNotNull);
    expect(File('${trace!.dir.path}/trace.jsonl').existsSync(), isTrue);
    await trace.close(EventLog());
    final ring = reviewHistory(
      keep: on,
      seconds: 3,
      catchGlitches: false,
      copy: _NoCopy(),
    );
    expect((ring.capacity, ring.enabled), (360, true));
    expect(ring.painted(meta), isTrue);
  });

  test('without sampling the frame graph keeps no frames and the tracer no '
      'lines; with it both fill', () {
    final d = DebugState()..sampling = false;
    for (var i = 0; i < 3; i++) {
      final f = d.beginFrame()..add('sim.wait', 1);
      expect(d.openFrame, isNull);
      d.endFrame(f, keepOpen: true);
    }
    d.trace(0, 'player', 'a line');
    expect((d.frames.length, d.tracer.length), (0, 0));

    d.sampling = true;
    for (var i = 0; i < 3; i++) {
      d.endFrame(d.beginFrame(), keepOpen: true);
    }
    d.trace(0, 'player', 'a line');
    expect(d.frames.length, 2);
    expect(d.tracer.length, 1);
  });
}
