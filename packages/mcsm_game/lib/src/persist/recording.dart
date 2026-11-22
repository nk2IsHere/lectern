// Per-frame input recordings and their exact replay (formats/port/route.md):
// every frame's dt, the input gate, the host cursor, the held keys and the
// events the host posted before it. Given the same slice and time seed,
// replaying them drives the game's own logic to the same state.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_paths/mcsm_paths.dart';

import '../enlighten/enlighten_update.dart' show enlightenOf;
import '../input/input.dart';
import '../input/pad.dart';
import '../session/session.dart';

/// A change the host made to the game outside its input
/// ([GameSession.onHostChange]): a replica's touch, a Render Quality
/// change, a graphics pref the player set (the F1 panel) or an Enlighten
/// duster pass's words the renderer read back. A route line keeps them in
/// order (`host`), and the replay makes them again before the frame, where
/// the host made them.
final class HostChange {
  const HostChange.touch(String this.kind, String this.agent, this.entry)
    : renderQuality = null,
      pref = null,
      value = null,
      dust = null;
  const HostChange.renderQuality(int this.renderQuality)
    : kind = null,
      agent = null,
      entry = null,
      pref = null,
      value = null,
      dust = null;
  const HostChange.pref(String this.pref, this.value)
    : kind = null,
      agent = null,
      entry = null,
      renderQuality = null,
      dust = null;

  /// A duster pass's result as the sim took it ([EnlightenUpdate.deliverDust]):
  /// the replay gives the session the recorded words, so its Enlighten
  /// shadows are the recorded run's whatever GPU (or none) replays it.
  HostChange.dust(
    String scene,
    String light,
    int system,
    Uint8List words,
    int at,
  ) : dust = [scene, light, system, at, base64Encode(words)],
      kind = null,
      agent = null,
      entry = null,
      renderQuality = null,
      pref = null,
      value = null;

  /// A touch: `view` or `set`, the agent's name and its entry index.
  final String? kind, agent;
  final int? entry;

  /// A Render Quality change: the value.
  final int? renderQuality;

  /// A pref the player set: its key and value (null: removed).
  final String? pref;
  final num? value;

  /// A duster result: scene, light, system, update and the words (base64).
  final List<Object>? dust;

  Object toJson() => switch ((renderQuality, pref, dust)) {
    (final int q, _, _) => {'renderQuality': q},
    (_, final String k, _) => {'pref': k, 'value': value},
    (_, _, final List<Object> d) => {'dust': d},
    _ => [kind, agent, ?entry],
  };

  /// Makes the change in [session] again (the replay).
  static void apply(GameSession session, Object? json) {
    switch (json) {
      case [final String kind, final String agent, ...final rest]:
        session.touch(kind, agent, rest.isEmpty ? null : rest.first as int);
      case {'renderQuality': final num v}:
        session.hostRenderQuality(v.toInt());
      case {'pref': final String k, 'value': final num? v}:
        session.hostPref(k, v);
      case {
        'dust': [
          final String scene,
          final String light,
          final num system,
          final num at,
          final String words,
        ],
      }:
        enlightenOf(session).deliverDust(
          scene,
          light,
          system.toInt(),
          base64Decode(words),
          at.toInt(),
        );
    }
  }
}

/// The route hash after [line] (FNV-1a over its code units and a line
/// end): a snapshot names the route it belongs to by the hash of the
/// route's header and frame lines up to it.
int routeLineHash(int hash, String line) {
  var h = hash;
  for (var i = 0; i < line.length; i++) {
    h = (h ^ line.codeUnitAt(i)) * 0x100000001b3;
  }
  return (h ^ 10) * 0x100000001b3;
}

/// The time() seed of every deterministic run that has no route to take
/// one from (captures, headless tools, tests, new-game corpus recordings):
/// 1793318400. Never 0: the exe's time() is never
/// 0, and seeding 0 leaves the engine RNG in its all-zero state, stuck at 0
/// (lua-runtime.md "The all-zero state"). Live runs seed from the wall
/// clock as the exe does; a recording keeps its run's seed in its header.
const fixedTimeSeed = 1793318400;

/// The hash [routeLineHash] starts from.
const routeHashSeed = 0xcbf29ce484222325;

/// Records [session]'s frames from now on (its `onPost`/`onTick` hooks).
class InputRecorder {
  InputRecorder(
    this.session, {
    required this.seed,
    this.slice,
    this.start,
    IOSink? sink,
    bool dusters = false,
  }) : _sink = sink,
       t0 = session.runtime.time,
       frame0 = session.frame {
    session
      ..onPost = _posted.add
      ..onTick = _frame
      ..onHostChange = _changes.add;
    _window = (session.display.deviceWidth, session.display.deviceHeight);
    final header = jsonEncode(<String, Object?>{
      'mcsmRoute': 1,
      'slice': ?slice,
      'seed': seed,
      'start': ?start,
      't0': t0,
      'frame0': frame0,
      // The device the run booted with (absent: 1920×1080, the routes
      // recorded before the window reached the game).
      'window': [session.display.deviceWidth, session.display.deviceHeight],
      // [dusters]: a run with a renderer, whose frames carry its Enlighten
      // duster results (`host` `dust`): a replay takes those, not its own
      // renderer's.
      if (dusters) 'dusters': true,
    });
    _lines.add(header);
    routeHash = routeLineHash(routeHashSeed, header);
    _sink?.writeln(header);
  }

  /// A recording that goes on from [lines] (a route's header and its first
  /// frames: a run restored from a snapshot taken after them).
  InputRecorder.resume(
    this.session, {
    required this.seed,
    required List<String> lines,
    this.slice,
    this.start,
    IOSink? sink,
  }) : _sink = sink,
       t0 = (_header(lines)['t0'] as num? ?? 0).toDouble(),
       frame0 = (_header(lines)['frame0'] as num? ?? 0).toInt() {
    session
      ..onPost = _posted.add
      ..onTick = _frame
      ..onHostChange = _changes.add;
    _window = (session.display.deviceWidth, session.display.deviceHeight);
    var h = routeHashSeed;
    for (final l in lines) {
      _lines.add(l);
      h = routeLineHash(h, l);
      _sink?.writeln(l);
    }
    routeHash = h;
  }

  static Map<String, Object?> _header(List<String> lines) =>
      jsonDecode(lines.first) as Map<String, Object?>;

  /// The hash of the lines so far ([routeLineHash]).
  int routeHash = routeHashSeed;

  final GameSession session;

  /// The run's `os.time` value (the game's RNG seed source).
  final int seed;
  final String? slice;

  /// How the run started: `kind` (`episode`,
  /// `continue`, `treehouse`) and `store`, the user-store snapshot it
  /// booted from.
  final Map<String, Object?>? start;
  final double t0;
  final int frame0;
  IOSink? _sink;
  final _posted = <InputEvent>[];
  final _changes = <HostChange>[];
  final _lines = <String>[];
  (int, int) _window = (1920, 1080);

  /// Frames recorded so far.
  int get frames => _lines.length - 1;

  void _frame(double dt) {
    final s = session;
    final c = s.controls.hostCursor;
    // The window, when it changed since the last frame (a resize).
    final w = (s.display.deviceWidth, s.display.deviceHeight);
    final resized = w != _window;
    _window = w;
    final line = jsonEncode({
      'dt': dt,
      if (resized) 'window': [w.$1, w.$2],
      if (s.controls.focused) 'focus': true,
      if (s.godMode) 'god': true,
      if (s.godMode && s.godNoMash) 'godNoMash': true,
      if (c != null) 'cursor': [c.x, c.y],
      if (s.controls.keysDown.isNotEmpty)
        'keys': (s.controls.keysDown.toList()..sort()),
      // The pad's state as the poll reads it (only once the host has one).
      if (s.controls.pad case final p?) 'pad': p.toJson(),
      if (_posted.isNotEmpty)
        'events': [
          for (final e in _posted)
            {
              'code': e.code,
              'type': e.type,
              if (e.x != 0) 'x': e.x,
              if (e.y != 0) 'y': e.y,
              if (e.controller != -1) 'controller': e.controller,
              if (e.agent case final a?) 'agent': a.name,
              if (e.targets case final t?) 'targets': t.toList(),
            },
        ],
      // The host's changes since the last frame (touches, Render Quality),
      // made before this frame.
      if (_changes.isNotEmpty) 'host': [for (final c in _changes) c.toJson()],
    });
    _posted.clear();
    _changes.clear();
    _lines.add(line);
    routeHash = routeLineHash(routeHash, line);
    _sink?.writeln(line);
    onLine?.call(line);
  }

  /// Called with each frame line as it is recorded (the snapshot shadow).
  void Function(String line)? onLine;

  /// The lines so far (header first).
  List<String> get lines => _lines;

  /// Streams the recording to [sink] from now on, after the lines so far.
  void sinkTo(IOSink sink) {
    for (final l in _lines) {
      sink.writeln(l);
    }
    _sink = sink;
  }

  /// The recording so far: a header line, then one line per frame.
  String toJsonLines() => '${_lines.join('\n')}\n';

  /// Stops recording.
  void detach() {
    if (identical(session.onTick, _frame)) session.onTick = null;
    session.onPost = null;
    session.onHostChange = null;
  }
}

/// [start] with its store snapshot as this machine holds it
/// ([localStorePath]); the header line, and so the route's hashes, keep
/// the recorded path.
Map<String, Object?>? _localStart(Map<String, Object?>? start) =>
    switch (start?['store']) {
      final String store when localStorePath(store) != store => {
        ...start!,
        'store': localStorePath(store),
      },
      _ => start,
    };

/// A run's store snapshot (a route's `start.store`) as this machine holds
/// it: the recorded path, else the same `saves/snapshots/<stamp>` under this
/// machine's data folder, where a run copied from another machine keeps it
/// (its header names the first machine's path); the recorded path when
/// neither exists.
String localStorePath(String recorded) {
  if (Directory(recorded).existsSync()) return recorded;
  final i = recorded.lastIndexOf('/saves/snapshots/');
  if (i < 0) return recorded;
  final local = mcsmPath(recorded.substring(i + 1));
  return Directory(local).existsSync() ? local : recorded;
}

/// A recording played back frame by frame.
class InputReplay {
  InputReplay._(
    this.seed,
    this.t0,
    this.frame0,
    this._frames,
    this._hashes, {
    this.start,
    this.window = (1920, 1080),
    this.path,
    this.probeChunks = const [],
    this.recordsDust = false,
  });

  factory InputReplay.parse(String jsonLines, {String? path}) =>
      InputReplay.lines(
        const LineSplitter()
            .convert(jsonLines)
            .where((l) => l.trim().isNotEmpty)
            .toList(),
        path: path,
      );

  /// A replay of [raw] (a header line, then frame lines); more frames can
  /// follow ([addLine]: a recording read as it is made).
  factory InputReplay.lines(List<String> raw, {String? path}) {
    final hashes = <int>[];
    var hash = routeHashSeed;
    for (var i = 0; i < raw.length; i++) {
      hashes.add(hash = routeLineHash(hash, raw[i]));
    }
    final lines = [for (final l in raw) jsonDecode(l) as Map<String, Object?>];
    if (lines.isEmpty || lines.first['mcsmRoute'] == null) {
      throw const FormatException('not an mcsm route (no header line)');
    }
    final h = lines.first;
    return InputReplay._(
      (h['seed'] as num).toInt(),
      (h['t0'] as num? ?? 0).toDouble(),
      (h['frame0'] as num? ?? 0).toInt(),
      [...lines.skip(1)],
      hashes,
      path: path,
      start: _localStart((h['start'] as Map?)?.cast<String, Object?>()),
      probeChunks: [for (final c in h['probeChunks'] as List? ?? []) '$c'],
      recordsDust: h['dusters'] == true,
      window: switch (h['window']) {
        [final num w, final num h] => (w.toInt(), h.toInt()),
        _ => (1920, 1080),
      },
    );
  }

  factory InputReplay.file(String path) =>
      InputReplay.parse(File(path).readAsStringSync(), path: path);

  /// The file the route was read from, if any.
  final String? path;

  /// Whether the recording carries the renderer's duster results (header
  /// `dusters`): a player replaying it takes those and drops its own.
  final bool recordsDust;

  /// The Lua chunks of the driver calls an `episode_probe --record` route
  /// makes (header `probeChunks`): a frame's `probe` list names them by
  /// index, or `["select", instance, choice]` for a direct choice pick.
  /// [beforeTick] makes them before the frame, as the probe did, so the
  /// player and route_check play new-game corpus routes too.
  final List<String> probeChunks;

  // The route hash after the header and after each frame ([hashAt]).
  final List<int> _hashes;

  /// One more frame line at the recording's end.
  void addLine(String line) {
    _hashes.add(routeLineHash(_hashes.last, line));
    _frames.add(jsonDecode(line) as Map<String, Object?>);
  }

  /// The route hash ([routeLineHash]) of the header and the first [frames]
  /// frame lines.
  int hashAt(int frames) => _hashes[frames];

  /// Frames in the recording.
  int get length => _frames.length;

  /// The header and the first [frames] frame lines as written (from
  /// [path]: a run restored from a snapshot records on from them).
  List<String> prefixLines(int frames) {
    final p = path;
    if (p == null) throw StateError('a route read from no file');
    return const LineSplitter()
        .convert(File(p).readAsStringSync())
        .where((l) => l.trim().isNotEmpty)
        .take(frames + 1)
        .toList();
  }

  final int seed;
  final double t0;
  final int frame0;

  /// The recorded run's start; null for older routes.
  final Map<String, Object?>? start;

  /// The device the recorded run booted with (1920×1080 for older routes):
  /// [bootWindow] gives it to the game before it boots.
  final (int, int) window;

  /// Sets [session]'s device to the recorded run's before its boot.
  void bootWindow(GameSession session) =>
      session.setDevice(window.$1, window.$2);
  final List<Map<String, Object?>> _frames;
  int _next = 0;

  /// A verification aid for routes recorded before choices waited for the
  /// running line. `MCSM_ROUTE_HOLD_CHOICES=<the
  /// recorded run's events.jsonl>` turns it on: when the recording's clock
  /// passes the time the recorded run took its n-th dialog choice (clicked
  /// or timed out) and this run hasn't taken it yet, the replay holds (the
  /// same dt, gate and cursor, no keys or events) until the game takes it,
  /// then goes on with the recording, so later input keeps its place
  /// relative to the dialog. Off by default (an exact replay).
  late final List<double>? _recordedChoices =
      switch (Platform.environment['MCSM_ROUTE_HOLD_CHOICES']) {
        final String p when p.isNotEmpty => [
          for (final l in File(p).readAsLinesSync())
            if (l.contains('"type":"choice"'))
              ((jsonDecode(l) as Map)['t'] as num).toDouble(),
        ],
        _ => null,
      };
  int _choices = 0;
  bool _listening = false;
  double _clock = 0, _held = 0;

  /// Frames left.
  int get remaining => _frames.length - _next;

  /// Frames played so far.
  int get played => _next;

  /// Skips to frame [frames] of the recording (a replay restored from a
  /// snapshot taken after that many frames): the next [beforeTick] plays
  /// the frame after it.
  void skipTo(int frames) {
    if (frames < 0 || frames > _frames.length) {
      throw RangeError.range(frames, 0, _frames.length, 'frames');
    }
    var clock = t0;
    for (var i = 0; i < frames; i++) {
      clock += (_frames[i]['dt'] as num).toDouble();
    }
    _next = frames;
    _clock = clock;
  }

  /// Seconds held so far (see [_recordedChoices]).
  double get heldSeconds => _held;

  /// Applies the next frame's host state and posts its events into
  /// [session]; returns its dt, or null when the recording is exhausted.
  double? beforeTick(GameSession session) {
    if (_next >= _frames.length) return null;
    if (_recordedChoices case final recorded?) {
      if (!_listening) {
        _listening = true;
        _clock = t0;
        // The choices the event log records (an input choice in the round).
        session.dlg.onChoiceTaken.add((_, reg, _) {
          if (reg.choices.any((c) => c.conditions.hasInput)) _choices++;
        });
      }
      if (_next > 0 &&
          _choices < recorded.length &&
          _clock >= recorded[_choices] &&
          _held < 600) {
        final prev = _frames[_next - 1];
        final dt = (prev['dt'] as num).toDouble();
        _held += dt;
        session.controls.focused = prev['focus'] == true;
        session.controls.keysDown.clear();
        return dt;
      }
    }
    final f = _frames[_next++];
    for (final a in f['probe'] as List? ?? const []) {
      switch (a) {
        case final int id:
          session.lua.sm.doString(probeChunks[id]);
        case ['select', final int id, final int choice]:
          session.dlg.selectChoice(id, choice);
      }
    }
    _clock += (f['dt'] as num).toDouble();
    session.controls.focused = f['focus'] == true;
    session.godMode = f['god'] == true;
    session.godNoMash = f['godNoMash'] == true;
    session.controls.hostCursor = switch (f['cursor']) {
      [final num x, final num y] => (x: x.toDouble(), y: y.toDouble()),
      _ => null,
    };
    session.controls.keysDown
      ..clear()
      ..addAll([for (final k in (f['keys'] as List? ?? const [])) k as int]);
    // A frame without a pad leaves the pad as it was: none, or (a route
    // recorded before the pad went away) the last state.
    if (f['pad'] case final List p) session.controls.pad = PadState.fromJson(p);
    if (f['window'] case [final num w, final num h]) {
      session.setDevice(w.toInt(), h.toInt());
    }
    // The host's changes the recorded run made before this frame.
    for (final c in f['host'] as List? ?? const []) {
      HostChange.apply(session, c);
    }
    for (final e in (f['events'] as List? ?? const []).cast<Map>()) {
      final agent = e['agent'] as String?;
      session.post(
        InputEvent(
          e['code'] as int,
          e['type'] as int,
          x: (e['x'] as num? ?? 0).toDouble(),
          y: (e['y'] as num? ?? 0).toDouble(),
          controller: e['controller'] as int? ?? -1,
          agent: agent == null ? null : session.scenes.findAgent(agent),
          targets: switch (e['targets']) {
            final List t => {for (final x in t) x as String},
            _ => null,
          },
        ),
      );
    }
    return (f['dt'] as num).toDouble();
  }
}
