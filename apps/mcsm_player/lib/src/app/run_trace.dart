import 'dart:convert';
import 'dart:io';

import 'package:flutter_gpu/gpu.dart'
    show GpuMemory, prismarineHeap, prismarineOldSpaceSupported;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show EventLog;
import 'package:prismarine_audio_out/prismarine_audio_out.dart' show PcmCache;
import 'package:prismarine_debug/prismarine_debug.dart'
    show FrameCopy, FrameHistory;
import 'package:prismarine_jobs/prismarine_jobs.dart' show processFootprint;
import 'package:prismarine_loop/prismarine_loop.dart';

/// A real-time run's record for diagnosis: one JSON line per tick (times,
/// the wall clock since the start unclamped as `clock`, focus, keys, cursor
/// and warps, the player agent, the camera, S2's pictures, each cut's and
/// scene switch's hold to its picture as a `switch` event (SwitchClock),
/// and once a second the process's memory) in `trace.jsonl`, and the event log in `events.jsonl`
/// (rewritten every 10 s), under `<root>/<yyyymmdd-hhmmss>/`. Off when
/// [root] is missing.
class RunTrace {
  RunTrace._(this.dir, this._line);

  static RunTrace? open({String? root, void Function(String)? log}) {
    // Default: <MCSM_DATA>/runs (package:mcsm_paths).
    root ??= mcsmPath('runs');
    if (!Directory(root).parent.existsSync()) return null;
    final n = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final stamp =
        '${n.year}${two(n.month)}${two(n.day)}-${two(n.hour)}${two(n.minute)}${two(n.second)}';
    // Players started in the same second (parallel replays) each take a
    // folder of their own, claimed by creating its trace exclusively: two
    // traces written into one file interleave.
    var dir = Directory('$root/$stamp');
    for (var n = 2; ; n++) {
      dir.createSync(recursive: true);
      try {
        File('${dir.path}/trace.jsonl').createSync(exclusive: true);
        break;
      } on FileSystemException {
        if (n > 99) rethrow;
        dir = Directory('$root/$stamp-$n');
      }
    }
    log?.call('run trace: ${dir.path}');
    return RunTrace._(dir, JsonLineWriter('${dir.path}/trace.jsonl'));
  }

  final Directory dir;
  final JsonLineWriter _line;
  double _lastEvents = 0;
  bool _closed = false;

  /// Events of this tick (key and pointer input, warps), written with it.
  final _pending = <Object?>[];

  void note(Object? event) => _pending.add(event);

  /// One tick's line: the player's fields and the game's ([traceFields],
  /// read on the sim after its step). [renderShown], [renderSkipped] and
  /// [renderWaiting]: S2's pictures so far, the frames skipped for want of
  /// room and what the next picture waits for (with [rendering]). Written
  /// into kept bytes and to the file at once (perf: a map, lists, parsed
  /// numbers and a JSON string per tick).
  void tick({
    required double t,
    required Map<String, Object?> game,
    required double wall,
    required double dt,
    required double? audible,
    required bool windowFocused,
    required double windowWidth,
    required double windowHeight,
    bool rendering = false,
    int renderShown = 0,
    int renderSkipped = 0,
    String? renderWaiting,
  }) {
    if (_closed) return;
    final w = _line
      ..begin()
      ..key('t')
      ..number(t, 4)
      ..key('wall')
      ..number(wall, 4)
      ..key('clock')
      ..number(_memClock.elapsedMicroseconds / 1e6, 4)
      ..key('dt')
      ..number(dt, 4)
      ..key('audible');
    if (audible == null) {
      w.nil();
    } else {
      w.number(audible, 4);
    }
    w
      ..key('focus')
      ..boolean(windowFocused)
      ..key('gate')
      ..value(game['gate'])
      ..key('window')
      ..beginList()
      ..number(windowWidth)
      ..number(windowHeight)
      ..endList()
      ..key('keys')
      ..value(game['keys'])
      ..key('host')
      ..value(game['host'])
      ..key('cursor')
      ..value(game['cursor'])
      ..key('cursorHidden')
      ..value(game['cursorHidden'])
      ..key('jesse')
      ..value(game['jesse'])
      ..key('camera')
      ..value(game['camera'])
      ..key('cameraPos')
      ..value(game['cameraPos']);
    if (rendering) {
      w
        ..key('render')
        ..beginObject()
        ..key('shown')
        ..integer(renderShown)
        ..key('skipped')
        ..integer(renderSkipped)
        ..key('waiting')
        ..value(renderWaiting)
        ..endObject();
    }
    if (_memClock.elapsedMilliseconds >= _memNextMs) {
      _memNextMs = _memClock.elapsedMilliseconds + 1000;
      _memory(w);
    }
    if (_pending.isNotEmpty) {
      w
        ..key('events')
        ..value(_pending);
      _pending.clear();
    }
    w.end();
  }

  final _memClock = Stopwatch()..start();
  int _memNextMs = 0;

  /// The tick's `mem` (MB): the process's resident set, its footprint
  /// where the OS gives one (macOS: what Activity Monitor shows, swapped
  /// and compressed pages and the GPU's allocations included), the
  /// textures and buffers made through Flutter GPU that are alive or not
  /// yet finalized, the decoded-audio cache and the Dart VM's old space. A
  /// few system calls once a second.
  void _memory(JsonLineWriter w) {
    // alloc: once a second (an RSS past 1 GB is a boxed integer)
    final rss = ProcessInfo.currentRss;
    w
      ..key('mem')
      ..beginObject()
      ..key('rss')
      ..integer(rss >> 20);
    if (processFootprint() case final f?) {
      w
        ..key('footprint')
        ..integer(f >> 20);
    }
    w
      ..key('gpu')
      ..integer(GpuMemory.totalBytes >> 20)
      ..key('pcm')
      ..integer(_pcmBytes() >> 20);
    // The Dart VM's old space, used and capacity, on an engine that gives
    // them (prismarine1): its pages are kept until a compaction.
    if (prismarineOldSpaceSupported) {
      w
        ..key('old')
        ..integer(prismarineHeap(0) >> 20)
        ..key('oldCap')
        ..integer(prismarineHeap(1) >> 20);
    }
    w.endObject();
  }

  /// The decoded-audio cache's bytes (native memory, held to its budget);
  /// 0 where its library is not loaded.
  static int _pcmBytes() {
    try {
      // alloc: once a second (the stats' list)
      return PcmCache.stats().bytes;
    } on Object {
      return 0;
    }
  }

  /// `events.jsonl` brought up to date every 10 s of game time ([t]) from
  /// [log]: the lines since the last time are appended through a sink (it
  /// was rewritten whole and in place, a growing synchronous write on the UI
  /// thread every 10 s), so the file holds every line of the run however
  /// many the log's window keeps.
  void maybeWriteEvents(double t, EventLog log) {
    if (_closed || t - _lastEvents < 10) return;
    _lastEvents = t;
    _writeEvents(log);
  }

  void _writeEvents(EventLog log) {
    if (log.end < _eventsWritten) {
      // A new log (a restart): start the file again.
      _events?.close().ignore();
      _events = null;
      _eventsWritten = 0;
    }
    final sink = _events ??= File('${dir.path}/events.jsonl').openWrite();
    final lines = log.lines;
    final from = _eventsWritten - log.base;
    for (var i = from < 0 ? 0 : from; i < lines.length; i++) {
      sink.write('${jsonEncode(lines[i])}\n');
    }
    _eventsWritten = log.end;
  }

  IOSink? _events;
  int _eventsWritten = 0;

  /// The log's position `events.jsonl` has been written to: the log's
  /// window may drop lines before it.
  int get eventsWritten => _eventsWritten;

  /// Writes the lines not written yet and closes the files.
  Future<void> close(EventLog log) async {
    if (_closed) return;
    _writeEvents(log);
    _closed = true;
    await _events?.close();
    _line.close();
  }
}

/// Opens the run's record under [root] when [keep] is true
/// ([PlayerArgs.diagnostics] of a session that is not a backdrop). Returns
/// null otherwise, and then no run folder is made.
RunTrace? openRunRecord({
  required bool keep,
  String? root,
  void Function(String)? log,
}) => keep ? RunTrace.open(root: root, log: log) : null;

/// Returns the F7 review's ring of [seconds] of shown frames when [keep] is
/// true, else a ring of no frames that copies nothing. The glitch catcher
/// reads the ring and gets one second of it even with [seconds] at 0.
FrameHistory reviewHistory({
  required bool keep,
  required double seconds,
  required bool catchGlitches,
  required FrameCopy copy,
}) => FrameHistory(
  seconds: !keep
      ? 0
      : catchGlitches && seconds <= 0
      ? 1
      : seconds,
  copy: copy,
);

/// A run-trace line's game fields (the sim reads them after its step): the
/// input gate, keys, cursors, Jesse's and the shown camera's place.
Map<String, Object?> traceFields(GameSession g) {
  final jesse = g.scenes.findAgent('Jesse');
  final cam = g.slice.sceneName == null ? null : _shownScene(g)?.camera;
  return {
    'gate': g.controls.focused,
    'keys': [...g.controls.keysDown],
    'host': g.controls.hostCursor == null
        ? null
        : [g.controls.hostCursor!.x, g.controls.hostCursor!.y],
    'cursor': [g.controls.cursor.x, g.controls.cursor.y],
    'cursorHidden': g.controls.cursorHidden,
    'jesse': _v(jesse?.world.$1),
    'camera': cam?.name,
    'cameraPos': _v(cam?.world.$1),
  };
}

List<double>? _v(Vec? v) => v == null
    ? null
    : [
        for (final x in [v.x, v.y, v.z]) double.parse(x.toStringAsFixed(3)),
      ];

/// The 3D scene the player shows first (firstDrawn3dScene).
GameScene? _shownScene(GameSession g) => switch (firstDrawn3dScene(g.slice, [
  for (final s in g.scenes.active)
    (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
])) {
  final name? => g.scenes.scene(name),
  null => null,
};

/// The process's footprint (macOS: swapped and compressed pages and the GPU's
/// allocations in it) and its Flutter GPU textures and buffers now, in MB,
/// for a log line.
String memoryNow() =>
    'footprint ${(processFootprint() ?? 0) >> 20} MB, '
    'GPU ${GpuMemory.totalBytes >> 20} MB';
