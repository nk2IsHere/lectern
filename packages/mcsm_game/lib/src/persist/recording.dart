// Per-frame input recordings and their exact replay (formats/port/route.md):
// every frame's dt, the input gate, the host cursor, the held keys and the
// events the host posted before it. Given the same slice and time seed,
// replaying them drives the game's own logic to the same state.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_replay/prismarine_replay.dart'
    as replay
    show HostChange;
import 'package:prismarine_replay/prismarine_replay.dart' hide HostChange;

import '../enlighten/enlighten_update.dart' show enlightenOf;
import '../input/input.dart';
import '../input/pad.dart';
import '../input/player_control.dart';
import '../session/session.dart';

/// The key of a duster result in a route: the scene, the light and the
/// system.
typedef DustKey = (String, String, int);

/// A change the host made to the game outside its input
/// ([GameSession.onHostChange]): a replica's touch, a Render Quality
/// change, a graphics pref the player set (the F1 panel) or an Enlighten
/// duster pass's words the renderer read back. A route line keeps them in
/// order (`host`), and the replay makes them again before the frame, where
/// the host made them.
final class HostChange implements replay.HostChange {
  const HostChange.touch(String this.kind, String this.agent, this.entry)
    : renderQuality = null,
      pref = null,
      value = null,
      dust = null,
      words = null;
  const HostChange.renderQuality(int this.renderQuality)
    : kind = null,
      agent = null,
      entry = null,
      pref = null,
      value = null,
      dust = null,
      words = null;
  const HostChange.pref(String this.pref, this.value)
    : kind = null,
      agent = null,
      entry = null,
      renderQuality = null,
      dust = null,
      words = null;

  /// A duster pass's result as the sim took it ([EnlightenUpdate.deliverDust]):
  /// the replay gives the session the recorded words, so its Enlighten
  /// shadows are the recorded run's whatever GPU (or none) replays it.
  HostChange.dust(
    String scene,
    String light,
    int system,
    Uint8List this.words,
    int at,
  ) : dust = (scene, light, system, at),
      kind = null,
      agent = null,
      entry = null,
      renderQuality = null,
      pref = null,
      value = null;

  /// A duster pass's result with the same words as the last result of its
  /// scene, light and system in the route.
  HostChange.dustSame(String scene, String light, int system, int at)
    : dust = (scene, light, system, at),
      words = null,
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

  /// A duster result: scene, light, system and update.
  final (String, String, int, int)? dust;

  /// A duster result's words. Null for [HostChange.dustSame].
  final Uint8List? words;

  @override
  Object toJson() => switch ((renderQuality, pref, dust)) {
    (final int q, _, _) => {'renderQuality': q},
    (_, final String k, _) => {'pref': k, 'value': value},
    (_, _, (final scene, final light, final system, final at)) => {
      'dust': [
        scene,
        light,
        system,
        at,
        if (words case final w?) base64Encode(w),
      ],
    },
    _ => [kind, agent, ?entry],
  };

  /// Makes the change in [session] again (the replay). [dust] holds the
  /// last words of each duster result in the route so far, which a result
  /// without words takes.
  static void apply(
    GameSession session,
    Object? json, {
    Map<DustKey, String>? dust,
  }) {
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
        dust?[(scene, light, system.toInt())] = words;
        enlightenOf(session).deliverDust(
          scene,
          light,
          system.toInt(),
          base64Decode(words),
          at.toInt(),
        );
      case {
        'dust': [
          final String scene,
          final String light,
          final num system,
          final num at,
        ],
      }:
        if (dust?[(scene, light, system.toInt())] case final words?) {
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

  /// Keeps in [dust] the words of [json] when it is a duster result with
  /// words.
  static void noteDust(Object? json, Map<DustKey, String> dust) {
    if (json case {
      'dust': [
        final String scene,
        final String light,
        final num system,
        _,
        final String words,
      ],
    }) {
      dust[(scene, light, system.toInt())] = words;
    }
  }
}

/// The time() seed of every deterministic run that has no route to take
/// one from (captures, headless tools, tests, new-game corpus recordings):
/// 1793318400. Never 0: the exe's time() is never
/// 0, and seeding 0 leaves the engine RNG in its all-zero state, stuck at 0
/// (lua-runtime.md "The all-zero state"). Live runs seed from the wall
/// clock as the exe does; a recording keeps its run's seed in its header.
const fixedTimeSeed = 1793318400;

/// The route format of mcsm's recordings (formats/port/route.md).
const mcsmRoute = RouteFormat('mcsmRoute');

/// Records [session]'s frames from now on (its `onPost`/`onTick` hooks).
class InputRecorder extends RouteRecorder {
  InputRecorder(
    this.session, {
    required this.seed,
    this.slice,
    this.start,
    super.sink,
    bool dusters = false,
  }) : t0 = session.runtime.time,
       frame0 = session.frame,
       super(mcsmRoute, {
         'slice': ?_recordedSlice(slice),
         'seed': seed,
         'start': ?start,
         't0': session.runtime.time,
         'frame0': session.frame,
         // The device the run booted with (absent: 1920×1080, the routes
         // recorded before the window reached the game).
         'window': [session.display.deviceWidth, session.display.deviceHeight],
         // [dusters]: a run with a renderer, whose frames carry its Enlighten
         // duster results (`host` `dust`): a replay takes those, not its own
         // renderer's.
         if (dusters) 'dusters': true,
         ...session.extensions.routeHeader,
       }) {
    _attach();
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
  }) : t0 = (_header(lines)['t0'] as num? ?? 0).toDouble(),
       frame0 = (_header(lines)['frame0'] as num? ?? 0).toInt(),
       super.resume(lines, sink: sink) {
    _attach();
  }

  void _attach() {
    session
      ..onPost = _posted.add
      ..onTick = _frame
      ..onHostChange = _hostChange
      ..onExtensionEvent = _extensionEvent
      ..controls.onAnswer = _answer;
    _window = (session.display.deviceWidth, session.display.deviceHeight);
  }

  /// The slice as the header keeps it, an overlay of the game folder by its
  /// name ([recordedSlice]).
  static String? _recordedSlice(String? slice) =>
      slice == null ? null : recordedSlice(slice);

  static Map<String, Object?> _header(List<String> lines) =>
      jsonDecode(lines.first) as Map<String, Object?>;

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
  final _posted = <InputEvent>[];

  /// The answers that a run ahead asked for since the last frame.
  int _answers = 0;
  void _answer() => _answers++;

  /// The extensions' events of the frame as route JSON, by id.
  final _events = <String, List<Object?>>{};

  void _extensionEvent(String id, Object? json) =>
      (_events[id] ??= []).add(json);

  /// The last words recorded for each duster result. A result with the
  /// same words is recorded without them. The map is emptied when it holds
  /// [_dustKeys] results and the next result of each key keeps its words.
  final _dust = <DustKey, Uint8List>{};
  static const _dustKeys = 4096;

  void _hostChange(HostChange c) {
    final (d, w) = (c.dust, c.words);
    if (d == null || w == null) return hostChange(c);
    final (scene, light, system, at) = d;
    final key = (scene, light, system);
    final last = _dust[key];
    if (last != null && _same(last, w)) {
      // alloc: a route's record of the result
      return hostChange(HostChange.dustSame(scene, light, system, at));
    }
    if (last == null && _dust.length >= _dustKeys) _dust.clear();
    // alloc: a changed result's words, kept to compare
    _dust[key] = Uint8List.fromList(w);
    hostChange(c);
  }

  static bool _same(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  (int, int) _window = (1920, 1080);

  void _frame(double dt) {
    final s = session;
    final c = s.controls.hostCursor;
    // The window, when it changed since the last frame (a resize).
    final w = (s.display.deviceWidth, s.display.deviceHeight);
    final resized = w != _window;
    _window = w;
    final fields = <String, Object?>{
      if (resized) 'window': [w.$1, w.$2],
      if (s.controls.focused) 'focus': true,
      if (s.godMode) 'god': true,
      if (s.godMode && s.godNoMash) 'godNoMash': true,
      if (c != null) 'cursor': [c.x, c.y],
      if (s.controls.keysDown.isNotEmpty)
        'keys': (s.controls.keysDown.toList()..sort()),
      // The pad's state as the poll reads it (only once the host has one).
      if (s.controls.pad case final p?) 'pad': p.toJson(),
      if (_answers > 0)
        'probe': [
          for (var i = 0; i < _answers; i++) ['answer'],
        ],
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
      for (final MapEntry(:key, :value) in _events.entries)
        if (value.isNotEmpty) key: [...value],
    };
    _posted.clear();
    _answers = 0;
    for (final l in _events.values) {
      l.clear();
    }
    // The host's changes since the last frame (touches, Render Quality)
    // follow under `host`, made before this frame.
    addFrame(dt, fields);
  }

  /// Stops recording.
  void detach() {
    if (identical(session.onTick, _frame)) session.onTick = null;
    session.onPost = null;
    session.onHostChange = null;
    session.onExtensionEvent = null;
    session.controls.onAnswer = null;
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
class InputReplay extends RouteReader {
  /// A replay of [raw] (a header line, then frame lines); more frames can
  /// follow ([addLine]: a recording read as it is made).
  InputReplay.lines(super.raw, {super.path}) : super(format: mcsmRoute);

  factory InputReplay.parse(String jsonLines, {String? path}) =>
      InputReplay.lines(RouteReader.splitLines(jsonLines), path: path);

  factory InputReplay.file(String path) =>
      InputReplay.parse(File(path).readAsStringSync(), path: path);

  /// Whether the recording carries the renderer's duster results (header
  /// `dusters`): a player replaying it takes those and drops its own.
  late final bool recordsDust = header['dusters'] == true;

  /// The Lua chunks of the driver calls an `episode_probe --record` route
  /// makes (header `probeChunks`): a frame's `probe` list names them by
  /// index, or `["select", instance, choice]` for a direct choice pick.
  /// [beforeTick] makes them before the frame, as the probe did, so the
  /// player and route_check play new-game corpus routes too.
  late final List<String> probeChunks = [
    for (final c in header['probeChunks'] as List? ?? []) '$c',
  ];

  /// The recorded run's start; null for older routes.
  late final Map<String, Object?>? start = _localStart(
    (header['start'] as Map?)?.cast<String, Object?>(),
  );

  /// The device the recorded run booted with (1920×1080 for older routes):
  /// [bootWindow] gives it to the game before it boots.
  late final (int, int) window = switch (header['window']) {
    [final num w, final num h] => (w.toInt(), h.toInt()),
    _ => (1920, 1080),
  };

  /// Whether the recorded run had quick cuts, whose holds have other frames.
  /// A recording from before the option had none.
  late final bool quickCuts = switch (header['mods']) {
    final List mods => mods.any(
      (m) =>
          m is Map &&
          m['id'] == PlayerMods.fixesMod &&
          (m['options'] as Map?)?[PlayerMods.quickCutsOption] == true,
    ),
    _ => false,
  };

  /// Sets [session]'s device and its quick cuts to the recorded run's before
  /// its boot and gives the extensions the route's header.
  void bootWindow(GameSession session) {
    session
      ..setDevice(window.$1, window.$2)
      ..quickCuts = quickCuts;
    session.extensions.routeStarted(header);
  }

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

  /// The last words of each duster result played so far.
  final _dust = <DustKey, String>{};

  /// Skips to frame [frames] of the recording (a replay restored from a
  /// snapshot taken after that many frames): the next [beforeTick] plays
  /// the frame after it.
  @override
  void skipTo(int frames) {
    super.skipTo(frames);
    var clock = t0;
    _dust.clear();
    for (var i = 0; i < frames; i++) {
      final f = frameAt(i);
      clock += (f['dt'] as num).toDouble();
      for (final c in f['host'] as List? ?? const []) {
        HostChange.noteDust(c, _dust);
      }
    }
    _clock = clock;
  }

  /// Seconds held so far (see [_recordedChoices]).
  double get heldSeconds => _held;

  /// Applies the next frame's host state and posts its events into
  /// [session]; returns its dt, or null when the recording is exhausted.
  double? beforeTick(GameSession session) {
    if (remaining == 0) return null;
    if (_recordedChoices case final recorded?) {
      if (!_listening) {
        _listening = true;
        _clock = t0;
        // The choices the event log records (an input choice in the round).
        session.dlg.onChoiceTaken.add((_, reg, _) {
          if (reg.choices.any((c) => c.conditions.hasInput)) _choices++;
        });
      }
      if (played > 0 &&
          _choices < recorded.length &&
          _clock >= recorded[_choices] &&
          _held < 600) {
        final prev = frameAt(played - 1);
        final dt = (prev['dt'] as num).toDouble();
        _held += dt;
        session.controls.focused = prev['focus'] == true;
        session.controls.keysDown.clear();
        return dt;
      }
    }
    final f = next()!;
    for (final a in f['probe'] as List? ?? const []) {
      switch (a) {
        case final int id:
          session.lua.sm.doString(probeChunks[id]);
        case ['select', final int id, final int choice]:
          session.dlg.selectChoice(id, choice);
        case ['answer']:
          session.takeFirstAnswer();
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
      HostChange.apply(session, c, dust: _dust);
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
    // The extensions' events, such as the UI widgets' input, delivered at
    // this frame's input step.
    for (final e in session.extensions.extensions) {
      for (final json in f[e.id] as List? ?? const []) {
        session.postExtension(e.id, e.eventFromJson(json));
      }
    }
    return (f['dt'] as num).toDouble();
  }
}
