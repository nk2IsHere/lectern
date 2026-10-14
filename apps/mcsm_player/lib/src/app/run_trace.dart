import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

/// A real-time run's record for diagnosis: one JSON line per tick (times,
/// focus, keys, cursor and warps, the player agent, the camera) in
/// `trace.jsonl`, and the event log in `events.jsonl` (rewritten every
/// 10 s), under `<root>/<yyyymmdd-hhmmss>/`. Off when [root] is missing.
class RunTrace {
  RunTrace._(this.dir, this._sink);

  static RunTrace? open({String? root, void Function(String)? log}) {
    // Default: <MCSM_DATA>/runs (package:mcsm_paths).
    root ??= mcsmPath('runs');
    if (!Directory(root).parent.existsSync()) return null;
    final n = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final stamp =
        '${n.year}${two(n.month)}${two(n.day)}-${two(n.hour)}${two(n.minute)}${two(n.second)}';
    final dir = Directory('$root/$stamp')..createSync(recursive: true);
    log?.call('run trace: ${dir.path}');
    return RunTrace._(dir, File('${dir.path}/trace.jsonl').openWrite());
  }

  final Directory dir;
  final IOSink _sink;
  double _lastEvents = 0;

  /// Events of this tick (key and pointer input, warps), written with it.
  final _pending = <Object?>[];

  void note(Object? event) => _pending.add(event);

  static List<double>? _v(Vec? v) => v == null
      ? null
      : [
          for (final x in [v.x, v.y, v.z]) double.parse(x.toStringAsFixed(3)),
        ];

  void tick({
    required GameSession g,
    required double wall,
    required double dt,
    required double? audible,
    required bool windowFocused,
    required (double, double) window,
  }) {
    final t = g.runtime.time;
    final jesse = g.scenes.findAgent('Jesse');
    final cam = g.slice.sceneName == null ? null : _shownScene(g)?.camera;
    _sink.writeln(
      jsonEncode({
        't': double.parse(t.toStringAsFixed(4)),
        'wall': double.parse(wall.toStringAsFixed(4)),
        'dt': double.parse(dt.toStringAsFixed(4)),
        'audible': audible == null
            ? null
            : double.parse(audible.toStringAsFixed(4)),
        'focus': windowFocused,
        'gate': g.focused,
        'window': [window.$1, window.$2],
        'keys': [...g.keysDown],
        'host': g.hostCursor == null
            ? null
            : [g.hostCursor!.x, g.hostCursor!.y],
        'cursor': [g.cursor.x, g.cursor.y],
        'cursorHidden': g.cursorHidden,
        'jesse': _v(jesse?.world.$1),
        'camera': cam?.name,
        'cameraPos': _v(cam?.world.$1),
        if (_pending.isNotEmpty) 'events': [..._pending],
      }),
    );
    _pending.clear();
    if (t - _lastEvents >= 10) {
      _lastEvents = t;
      writeEvents(g);
    }
  }

  void writeEvents(GameSession g) {
    File(
      '${dir.path}/events.jsonl',
    ).writeAsStringSync(g.runtime.log.toJsonLines());
  }

  Future<void> close(GameSession g) async {
    writeEvents(g);
    await _sink.flush();
    await _sink.close();
  }
}

/// The 3D scene the player shows: an episode's first active 3D scene, else
/// the main scene.
GameScene? _shownScene(GameSession g) {
  if (!g.slice.isEpisode) return g.scenes.scene(g.slice.sceneName!);
  for (final s in g.scenes.active) {
    if (g.slice.sceneList.any(
      (x) => x.kind == '3d' && x.name.toLowerCase() == s.name.toLowerCase(),
    )) {
      return s;
    }
  }
  return null;
}
