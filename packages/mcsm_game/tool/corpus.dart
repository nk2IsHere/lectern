// The regression corpus: headless runs whose behaviour is fingerprinted per
// frame and compared with a baseline, so a change that moves a camera, an
// agent, an event, a dialog line or a sound anywhere in S1 shows up before
// it lands (docs/memory/status-regression-corpus.md).
//
//   dart run tool/corpus.dart record   [--only=<ids>] [--jobs=n]
//   dart run tool/corpus.dart baseline [--only=<ids>] [--jobs=n]
//   dart run tool/corpus.dart check    [--only=<ids>] [--jobs=n]
//       [--expect=<file>] [--tail=<s>] [--full] [--out=<dir>] [--gate]
//       [--keep-fp]
//   dart run tool/corpus.dart rebaseline --only=<ids>|--all [--jobs=n]
//   dart run tool/corpus.dart diff <a.fp.gz> <b.fp.gz> [--tail=<s>]
//       [--at=<frame>,…] [--all] [--until=<s>]
//   dart run tool/corpus.dart replay <route> --slice=<dir> --out=<fp.gz>
//       [--store=<dir>] [--baseline=<fp.gz>] [--result=<json>] [--until=<s>]
//
// Common options: --corpus=<dir> (default $MCSM_DATA/corpus), --slices=<dir>
// (default $MCSM_DATA/converted/s1/slices), --list=<corpus.json> (default
// tool/corpus.json), --exe=<compiled corpus> (workers run it instead of
// `dart run`; `record` and `check` compile one by themselves unless
// --jit).
//
// The corpus (tool/corpus.json) lists runs: new games (`newgame`: A or B,
// the episode probe with the free-walk driver, recorded as a route with
// `--record`) and recorded play routes (`route`: a data/runs route, its
// user store copied with it). `record` writes each run's route under
// <corpus>/runs/<id>/; `baseline` replays every route and writes
// <corpus>/baseline/<id>.fp.gz plus BASELINE.json (commit, slices);
// `check` replays them on this tree and compares frame by frame. Nothing in
// <corpus> goes in git (routes and fingerprints name the game's agents).
//
// A fingerprint is one line per change, `<frame> <t> <kind> <payload>`:
//   G  the shown 3D scene (the player's firstDrawn3dScene)
//   C  its camera: name, world position (0.1 mm), rotation, fov
//   A+ / A-  a shown agent (mesh or character, alive, not hidden, in an
//      active unhidden scene) placed or moved (1 mm, 1e-4) / no longer
//      shown
//   P  a hash of every agent's chore pose and absolute pose (exact bits);
//      PA  each agent's own hash, every 30 frames, when it changed
//   E  a runtime event-log line (the real-time-only hitch/held/host left
//      out); D  the dialog ones (lines, choices, dialogs); S  an audio
//      command the bridge sends (start/stop/snapshot/pause: the discrete
//      ones; ids left out)
// The check compares the two runs' states at every frame: cameras within
// --cam-tol (m, default 0.001) and --cam-deg (0.05°), agents within
// --agent-tol (0.005 m) and --agent-deg (0.2°), poses and each frame's
// E/D/S lines exactly (a pose divergence names the agents at the next
// 30-frame mark). It reports the first divergence per run and per channel, and
// stops a run --tail game seconds (default 15) after its first divergence.
//
// --gate: the land gate's subset: runs marked `nightly` are left out and runs
// with a `gateUntil` replay only that far (a full check runs everything). A check keeps only the diverging
// runs' fingerprints (--keep-fp: all).
//
// --expect=<file>: the divergences a landing explains, one per line:
// `<id or glob> [<channel>,…] # why` (channels camera, agents, events,
// dialog, audio, poses, scene; none: any). A divergence not listed fails the check
// (exit 1).
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_chore/mcsm_chore.dart' show JointValue;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

final _toolDir = File.fromUri(Platform.script).parent.path;

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln(
      'usage: corpus.dart record|baseline|check|rebaseline|diff|replay',
    );
    exit(2);
  }
  final cmd = args.first, rest = args.sublist(1);
  switch (cmd) {
    case 'replay':
      exit(await _replayMain(rest));
    case 'diff':
      exit(_diffMain(rest));
    case 'record':
    case 'baseline':
    case 'check':
    case 'rebaseline':
      exit(await _Corpus(rest).run(cmd));
    default:
      stderr.writeln('unknown command $cmd');
      exit(2);
  }
}

// ---------------------------------------------------------------------------
// Fingerprints

/// Tolerances for [_Compare].
class _Tol {
  _Tol(List<String> args)
    : camPos = double.parse(_opt(args, 'cam-tol') ?? '0.001'),
      camDeg = double.parse(_opt(args, 'cam-deg') ?? '0.05'),
      agentPos = double.parse(_opt(args, 'agent-tol') ?? '0.005'),
      agentDeg = double.parse(_opt(args, 'agent-deg') ?? '0.2');
  final double camPos, camDeg, agentPos, agentDeg;
}

/// Event types only the real-time player writes.
const _realtimeOnly = {'hitch', 'held', 'host'};
const _dialogTypes = {
  'line_start',
  'line_end',
  'choices',
  'choice',
  'dialog_start',
  'dialog_end',
};

String _q(double v, int dp) {
  final s = v.toStringAsFixed(dp);
  // -0.0000 and 0.0000 are the same placement.
  return s.startsWith('-') && double.parse(s) == 0 ? s.substring(1) : s;
}

/// Position and rotation (w ≥ 0) as the fingerprint writes them: a camera
/// to 0.1 mm and 1e-5, an agent to 1 mm and 1e-4 (well under the compare
/// tolerances; finer, an idle's sway rewrote most agents every frame).
String _placement(Vec p, Quat q, {bool fine = false}) {
  final flip = q.w < 0 ? -1.0 : 1.0;
  final dp = fine ? 4 : 3, dq = fine ? 5 : 4;
  return '${_q(p.x, dp)} ${_q(p.y, dp)} ${_q(p.z, dp)} '
      '${_q(q.x * flip, dq)} ${_q(q.y * flip, dq)} ${_q(q.z * flip, dq)} '
      '${_q(q.w * flip, dq)}';
}

/// Writes a session's fingerprint lines, frame by frame.
class _Fingerprinter {
  _Fingerprinter(this.g) {
    g.runtime.log.listen((l) {
      final type = l['type'];
      if (_realtimeOnly.contains(type)) return;
      final m = Map<String, Object?>.of(l)..remove('t');
      _events.add(
        '${_dialogTypes.contains(type) ? 'D' : 'E'} ${jsonEncode(m)}',
      );
    });
  }

  final GameSession g;
  final _events = <String>[];
  String _scene = '', _cam = '', _pose = '';
  var _agents = <String, String>{};
  final _poseOf = <String, String>{};

  /// An audio command, as the bridge sent it this frame.
  void audio(AudioCommand c) {
    final j = commandToJson(c);
    switch (j['op']) {
      case 'start' ||
          'stop' ||
          'stopChannel' ||
          'paused' ||
          'snapshot' ||
          'stopSnapshot':
        j.remove('id');
        _events.add('S ${jsonEncode(j)}');
    }
  }

  /// The lines for the frame just ticked.
  List<String> frame() {
    final f = g.frame, t = g.runtime.time.toStringAsFixed(4);
    final out = <String>[];
    void add(String s) => out.add('$f $t $s');
    final active = g.scenes.active;
    final shown = firstDrawn3dScene(g.slice, [
      for (final s in active)
        (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
    ]);
    final scene = shown ?? '-';
    if (scene != _scene) {
      _scene = scene;
      add('G $scene');
    }
    var cam = '-';
    final sc = shown == null ? null : g.scenes.scene(shown);
    if (sc?.camera case final c?) {
      final (p, q) = c.world;
      cam =
          '${c.name} ${_placement(p, q, fine: true)} ${_q(cameraFov(g, c), 3)}';
    }
    if (cam != _cam) {
      _cam = cam;
      add('C $cam');
    }
    final agents = <String, String>{};
    for (final s in active) {
      if (s.hidden) continue;
      for (final a in s.agents) {
        if (!a.alive || a.hidden) continue;
        final k = a.data.kind;
        if (k != 'mesh' && k != 'character') continue;
        var key = a.name;
        for (var n = 2; agents.containsKey(key); n++) {
          key = '${a.name}#$n';
        }
        final (p, q) = a.world;
        agents[key] = _placement(p, q);
      }
    }
    final keys = {...agents.keys, ..._agents.keys}.toList()..sort();
    for (final k in keys) {
      final now = agents[k];
      if (now == null) {
        add('A- $k');
      } else if (now != _agents[k]) {
        add('A+ $k $now');
      }
    }
    _agents = agents;
    // Poses: the chore outputs' pose and absolute pose of every agent the
    // runtime holds (exact bits, as route_bench --fingerprint), one hash a
    // frame, and every 30 frames each agent's own that changed since.
    final all = _Hash();
    final mark = f % 30 == 0;
    g.runtime.states.forEach((agent, st) {
      if (st.pose.isEmpty && st.absolutePose.isEmpty) return;
      final h = _Hash()..s(agent);
      st.pose.forEach(
        (k, v) => h
          ..s(k)
          ..j(v),
      );
      st.absolutePose.forEach(
        (k, v) => h
          ..s(k)
          ..j(v),
      );
      all.i(h.h);
      if (mark) {
        final x = h.h.toRadixString(16);
        if (_poseOf[agent] != x) {
          _poseOf[agent] = x;
          add('PA $agent $x');
        }
      }
    });
    final ph = all.h.toRadixString(16);
    if (ph != _pose) {
      _pose = ph;
      add('P $ph');
    }
    for (final e in _events) {
      add(e);
    }
    _events.clear();
    return out;
  }
}

/// FNV-1a over the exact bits.
class _Hash {
  int h = 0xcbf29ce484222325;
  final _bd = ByteData(8);
  void i(int v) => h = (h ^ v) * 0x100000001b3;
  void d(double v) {
    _bd.setFloat64(0, v);
    i(_bd.getInt64(0));
  }

  void s(String v) {
    for (final c in v.codeUnits) {
      i(c);
    }
    i(-1);
  }

  void j(JointValue v) {
    final q = v.rotation, t = v.translation;
    d(q.x);
    d(q.y);
    d(q.z);
    d(q.w);
    d(t.x);
    d(t.y);
    d(t.z);
  }
}

/// One side's state rebuilt from fingerprint lines.
class _State {
  String scene = '-';
  String cam = '-';
  String pose = '';
  final agents = <String, String>{};
  final poseOf = <String, String>{};
  var marked = false;
  var events = <String>[];
  double t = 0;

  void apply(String line) {
    final a = line.indexOf(' '), b = line.indexOf(' ', a + 1);
    t = double.parse(line.substring(a + 1, b));
    final rest = line.substring(b + 1);
    final sp = rest.indexOf(' ');
    final kind = sp < 0 ? rest : rest.substring(0, sp);
    final payload = sp < 0 ? '' : rest.substring(sp + 1);
    switch (kind) {
      case 'G':
        scene = payload;
      case 'C':
        cam = payload;
      case 'A+':
        // A placement is 7 numbers; the agent's name may hold spaces.
        final (name, placement) = _nameAndTail(payload, 7);
        agents[name] = placement;
      case 'A-':
        agents.remove(payload);
      case 'P':
        pose = payload;
      case 'PA':
        final s = payload.indexOf(' ');
        poseOf[payload.substring(0, s)] = payload.substring(s + 1);
        marked = true;
      default:
        events.add(rest);
    }
  }
}

int _frameOf(String line) => int.parse(line.substring(0, line.indexOf(' ')));

List<double> _nums(String s) => [for (final x in s.split(' ')) double.parse(x)];

/// Splits `<name> <n numbers>` where the name may hold spaces (Ep108's
/// `Ivor_episode 1`): the last [n] space-separated fields are the numbers.
(String, String) _nameAndTail(String s, int n) {
  var i = s.length;
  for (var k = 0; k < n && i > 0; k++) {
    i = s.lastIndexOf(' ', i - 1);
    if (i < 0) return ('', s);
  }
  return (s.substring(0, i), s.substring(i + 1));
}

double _dist(List<double> a, List<double> b) {
  final dx = a[0] - b[0], dy = a[1] - b[1], dz = a[2] - b[2];
  return math.sqrt(dx * dx + dy * dy + dz * dz);
}

/// The angle between two rotations (degrees). The fingerprint prints
/// quaternions to 5 (cameras) or 4 (agents) decimals, so they are not unit
/// any more: normalise, or two rotations 1e-5 apart read as ~0.3° (an
/// Ep108 lava-race camera 0.001° off was reported as turned 0.28°).
double _deg(List<double> a, List<double> b) {
  final na = math.sqrt(a[3] * a[3] + a[4] * a[4] + a[5] * a[5] + a[6] * a[6]);
  final nb = math.sqrt(b[3] * b[3] + b[4] * b[4] + b[5] * b[5] + b[6] * b[6]);
  if (na == 0 || nb == 0) return na == nb ? 0 : 180;
  final d =
      (a[3] * b[3] + a[4] * b[4] + a[5] * b[5] + a[6] * b[6]).abs() / (na * nb);
  return 2 * math.acos(math.min(1, d)) * 180 / math.pi;
}

/// A difference found at a frame.
class _Divergence {
  _Divergence(this.channel, this.frame, this.t, this.scene, this.detail);
  final String channel;
  final int frame;
  final double t;
  final String scene, detail;

  Map<String, Object?> toJson() => {
    'channel': channel,
    'frame': frame,
    't': t,
    'scene': scene,
    'detail': detail,
  };
}

const _channels = [
  'scene',
  'camera',
  'agents',
  'poses',
  'events',
  'dialog',
  'audio',
];

/// Compares a baseline and a new run frame by frame.
class _Compare {
  _Compare(this.tol);
  final _Tol tol;
  final base = _State(), now = _State();
  var _poseDetail = false;
  final first = <String, _Divergence>{};
  _Divergence? get earliest {
    _Divergence? e;
    for (final d in first.values) {
      if (e == null || d.frame < e.frame) e = d;
    }
    return e;
  }

  void _found(String ch, int f, String detail) {
    first[ch] ??= _Divergence(ch, f, now.t, now.scene, detail);
  }

  /// Both sides have applied every line up to frame [f].
  /// --all (diff): every stretch of frames where the camera or the shown
  /// agents differ, not only the first: (channel, from, to, scene, detail).
  bool listAll = false;
  final episodes = <(String, double, double, String, String)>[];
  final _open = <String, (double, String, String)>{};

  void _episode(String ch, String? d) {
    final o = _open[ch];
    if (d != null && o == null) {
      _open[ch] = (now.t, now.scene, d);
    } else if (d == null && o != null) {
      _open.remove(ch);
      if (episodes.length < 100000) episodes.add((ch, o.$1, now.t, o.$2, o.$3));
    }
  }

  /// Closes the stretches still open at the end.
  void closeEpisodes() {
    for (final ch in [..._open.keys]) {
      _episode(ch, null);
    }
  }

  void endFrame(int f) {
    if (listAll) {
      _episode(
        'camera',
        base.cam == now.cam ? null : _camDiff(base.cam, now.cam),
      );
      _episode('agents', _agentDiff());
    }
    if (base.scene != now.scene) {
      _found('scene', f, 'shown scene ${now.scene}, baseline ${base.scene}');
    }
    if (!first.containsKey('camera') && base.cam != now.cam) {
      final d = _camDiff(base.cam, now.cam);
      if (d != null) _found('camera', f, d);
    }
    if (!first.containsKey('agents')) {
      final d = _agentDiff();
      if (d != null) _found('agents', f, d);
    }
    if (!first.containsKey('poses') && base.pose != now.pose) {
      _found('poses', f, 'pose hash differs');
      _poseDetail = true;
    }
    // The agents whose poses differ, at the first 30-frame mark after.
    if (_poseDetail && f % 30 == 0) {
      _poseDetail = false;
      final names = [
        for (final k in {...base.poseOf.keys, ...now.poseOf.keys})
          if (base.poseOf[k] != now.poseOf[k]) k,
      ]..sort();
      final d = first['poses']!;
      first['poses'] = _Divergence(
        'poses',
        d.frame,
        d.t,
        d.scene,
        'pose hash differs; at frame $f: '
            '${names.isEmpty ? 'no agent differs any more' : '${names.length} agent(s): ${names.take(10).join(', ')}'}',
      );
    }
    for (final (ch, k) in const [
      ('events', 'E '),
      ('dialog', 'D '),
      ('audio', 'S '),
    ]) {
      if (first.containsKey(ch)) continue;
      final a = [
        for (final e in base.events)
          if (e.startsWith(k)) e,
      ];
      final b = [
        for (final e in now.events)
          if (e.startsWith(k)) e,
      ];
      if (a.length == b.length) {
        var same = true;
        for (var i = 0; i < a.length && same; i++) {
          same = a[i] == b[i];
        }
        if (same) continue;
      }
      var i = 0;
      while (i < a.length && i < b.length && a[i] == b[i]) {
        i++;
      }
      _found(
        ch,
        f,
        'now: ${i < b.length ? b[i].substring(2) : '(nothing)'}\n'
        '      baseline: ${i < a.length ? a[i].substring(2) : '(nothing)'}',
      );
    }
    base.events = [];
    now.events = [];
  }

  /// The scene, camera and shown agents' differences in the current states.
  List<String> stateDiff() => [
    if (base.scene != now.scene) 'scene ${now.scene}, baseline ${base.scene}',
    if (base.cam != now.cam) ?_camDiff(base.cam, now.cam),
    ?_agentDiff(),
  ];

  String? _camDiff(String a, String b) {
    if (a == '-' || b == '-') return 'camera $b, baseline $a';
    // A camera line is its name (which may hold spaces), 7 placement
    // numbers and the fov.
    final (na, ta) = _nameAndTail(a, 8);
    final (nb, tb) = _nameAndTail(b, 8);
    final va = _nums(ta), vb = _nums(tb);
    final dp = _dist(va, vb), dr = _deg(va, vb), df = (va[7] - vb[7]).abs();
    if (na == nb && dp <= tol.camPos && dr <= tol.camDeg && df <= 0.05) {
      return null;
    }
    return '${na == nb ? 'camera $nb' : 'camera $nb, baseline $na'}: '
        'moved ${(dp * 100).toStringAsFixed(1)} cm, '
        'turned ${dr.toStringAsFixed(2)}°, fov ${vb[7]} vs ${va[7]}'
        '\n      now $tb\n      base $ta';
  }

  String? _agentDiff() {
    final diffs = <String>[];
    var n = 0;
    for (final MapEntry(:key, :value) in now.agents.entries) {
      final b = base.agents[key];
      if (b == null) {
        n++;
        if (diffs.length < 8) diffs.add('+$key (shown only now)');
        continue;
      }
      if (b == value) continue;
      final va = _nums(b), vb = _nums(value);
      final dp = _dist(va, vb), dr = _deg(va, vb);
      if (dp <= tol.agentPos && dr <= tol.agentDeg) continue;
      n++;
      if (diffs.length < 8) {
        diffs.add(
          '$key moved ${(dp * 100).toStringAsFixed(1)} cm, '
          'turned ${dr.toStringAsFixed(1)}° '
          '(now ${vb.take(3).join(' ')}, base ${va.take(3).join(' ')})',
        );
      }
    }
    for (final key in base.agents.keys) {
      if (now.agents.containsKey(key)) continue;
      n++;
      if (diffs.length < 8) diffs.add('-$key (shown only in the baseline)');
    }
    if (n == 0) return null;
    return '$n agent${n == 1 ? '' : 's'}: ${diffs.join('; ')}';
  }
}

// ---------------------------------------------------------------------------
// Gzip line files, synchronously

class _LineReader {
  _LineReader(String path) : _raf = File(path).openSync() {
    final lines = _LinesSink(_queue);
    final text = const Utf8Decoder().startChunkedConversion(
      const LineSplitter().startChunkedConversion(lines),
    );
    _bytes = path.endsWith('.gz')
        ? ZLibDecoder(gzip: true).startChunkedConversion(text)
        : text;
  }
  final RandomAccessFile _raf;
  late final ByteConversionSink _bytes;
  final _queue = <String>[];
  var _head = 0;
  var _done = false;

  /// The next line without taking it; null at the end.
  String? peek() {
    while (_head >= _queue.length && !_done) {
      _queue.removeRange(0, _head);
      _head = 0;
      final chunk = _raf.readSync(1 << 20);
      if (chunk.isEmpty) {
        _done = true;
        _bytes.close();
        _raf.closeSync();
      } else {
        _bytes.add(chunk);
      }
    }
    return _head < _queue.length ? _queue[_head] : null;
  }

  String? next() {
    final l = peek();
    if (l != null) _head++;
    return l;
  }
}

class _LinesSink implements Sink<String> {
  _LinesSink(this.out);
  final List<String> out;
  @override
  void add(String data) => out.add(data);
  @override
  void close() {}
}

class _GzWriter {
  _GzWriter(String path) : _raf = File(path).openSync(mode: FileMode.write) {
    _sink = ZLibEncoder(
      gzip: true,
      level: 6,
    ).startChunkedConversion(_RafSink(_raf));
  }
  final RandomAccessFile _raf;
  late final ByteConversionSink _sink;
  final _buf = StringBuffer();

  void writeln(String s) {
    _buf.writeln(s);
    if (_buf.length > 1 << 20) _flush();
  }

  void _flush() {
    _sink.add(utf8.encode(_buf.toString()));
    _buf.clear();
  }

  void close() {
    _flush();
    _sink.close();
    _raf.closeSync();
  }
}

class _RafSink implements Sink<List<int>> {
  _RafSink(this.raf);
  final RandomAccessFile raf;
  @override
  void add(List<int> data) => raf.writeFromSync(data);
  @override
  void close() {}
}

// ---------------------------------------------------------------------------
// Replay

/// The player's bootRun (apps/mcsm_player debug/saves.dart).
void _boot(GameSession g, Map<String, Object?> start, {String? store}) {
  final set = g.bootEpisodeSet;
  switch (start['kind']) {
    case 'continue':
      g.bootContinue(set, save: start['save'] as String?);
    case 'load':
      var bundle = start['bundle']! as String;
      // A bundle inside the run's store snapshot, wherever the corpus put it.
      final from = start['store'] as String?;
      if (store != null && from != null && bundle.startsWith(from)) {
        bundle = store + bundle.substring(from.length);
      }
      g.bootLoadGame(set, bundle);
    case 'debug':
      g.bootDebugEntry(
        set,
        start['script']! as String,
        start['command'] as String?,
      );
    case 'episode':
      g.bootEpisode(set, choices: start['choices'] as String? ?? 'random');
    default:
      g.boot();
  }
}

/// The player's GameAudioScenes (sim_host.dart).
class _Scenes implements AudioScenes {
  _Scenes(this.game);
  final GameSession game;
  @override
  String? sceneOf(String agent) => game.scenes.findAgent(agent)?.scene.name;
  @override
  double timeScale(String scene) =>
      game.scenes.sceneExact(scene)?.timeScale ?? 1;
  @override
  String? get bottom => game.scenes.bottomScene?.name;
  @override
  bool drifting(String scene) =>
      game.musicDrift.any((d) => d.toLowerCase() == scene.toLowerCase());
  @override
  String? get camera => game.scenes.bottomScene?.camera?.name;
}

class _AudioTap implements AudioSink {
  _AudioTap(this.fp);
  final _Fingerprinter fp;
  @override
  void command(AudioCommand c, {double? at}) => fp.audio(c);
}

String _readRoute(String path) {
  final bytes = File(path).readAsBytesSync();
  return utf8.decode(path.endsWith('.gz') ? gzip.decode(bytes) : bytes);
}

/// `replay`: one run. Exit 0 (same or no baseline), 1 (diverged), 2 (error).
Future<int> _replayMain(List<String> args) async {
  final routePath = args.firstWhere((a) => !a.startsWith('--'));
  final slice = _opt(args, 'slice')!;
  final out = _opt(args, 'out')!;
  final until = double.parse(_opt(args, 'until') ?? '1e9');
  final tail = double.parse(_opt(args, 'tail') ?? '15');
  final full = args.contains('--full');
  final noFp = args.contains('--no-fp');
  final text = _readRoute(routePath);
  // The driver's own calls (episode_probe --record) are made by the
  // replay before their frame (InputReplay.probeChunks).
  final replay = InputReplay.parse(text);
  final store = _opt(args, 'store') ?? replay.start?['store'] as String?;
  late final GameSession g;
  g = GameSession(
    slice,
    time: () => replay.seed + g.clock.floor(),
    store: store == null ? null : UserStore(store, writable: false),
    dt: 1 / 30,
  );
  replay.bootWindow(g);
  _boot(g, replay.start!, store: store);
  final fp = _Fingerprinter(g);
  final audio = args.contains('--no-audio') ? null : SliceAudio.load(slice);
  AudioBridge? bridge;
  final w = _GzWriter(out);
  final baseline = switch (_opt(args, 'baseline')) {
    final String p when File(p).existsSync() => _LineReader(p),
    _ => null,
  };
  final cmp = baseline == null ? null : _Compare(_Tol(args));
  final sw = Stopwatch()..start();
  var n = 0;
  String? stopped;
  while (g.sliceEnded == null && g.runtime.time < until) {
    final dt = replay.beforeTick(g);
    if (dt == null) break;
    g.tick(dt);
    n++;
    if (audio != null) {
      bridge ??= AudioBridge(
        g.runtime,
        audio.banks,
        _AudioTap(fp),
        symbols: audio.symbols,
        log: (_) {},
        agentLive: (a) => g.scenes.findAgent(a)?.alive ?? false,
        entryLive: g.scenes.isLive,
        scenes: _Scenes(g),
      );
      bridge.update();
    }
    // --no-fp: no fingerprint (timing the replay alone).
    final lines = noFp ? const <String>[] : fp.frame();
    for (final l in lines) {
      w.writeln(l);
    }
    if (cmp != null) {
      for (final l in lines) {
        cmp.now.apply(l);
      }
      final f = g.frame;
      while (true) {
        final l = baseline!.peek();
        if (l == null || _frameOf(l) > f) break;
        cmp.base.apply(baseline.next()!);
      }
      cmp.endFrame(f);
      final e = cmp.earliest;
      if (!full &&
          e != null &&
          (g.runtime.time > e.t + tail ||
              cmp.first.length == _channels.length)) {
        stopped =
            'stopped ${tail.toStringAsFixed(0)} s after the first divergence';
        break;
      }
    }
    if (n % 9000 == 0) {
      stderr.writeln(
        't=${g.runtime.time.toStringAsFixed(0)} frames $n '
        'wall ${sw.elapsed.inSeconds} s',
      );
    }
  }
  w.close();
  final result = {
    'route': routePath,
    'frames': n,
    'end': g.runtime.time,
    'wall': sw.elapsed.inMilliseconds / 1000,
    'sliceEnded': ?g.sliceEnded,
    'stopped': ?stopped,
    if (cmp != null) ...{
      'baselineLeft': baseline!.peek() != null,
      'first': [
        for (final ch in _channels)
          if (cmp.first[ch] case final d?) d.toJson(),
      ],
    },
  };
  if (_opt(args, 'result') case final String r) {
    File(
      r,
    ).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(result));
  }
  final diverged = cmp != null && cmp.first.isNotEmpty;
  stdout.writeln(
    '${diverged ? 'DIVERGED' : 'ok'} frames $n t ${g.runtime.time.toStringAsFixed(1)} '
    'wall ${sw.elapsed.inSeconds} s',
  );
  return diverged ? 1 : 0;
}

/// `diff`: two fingerprint files.
int _diffMain(List<String> args) {
  final files = args.where((a) => !a.startsWith('--')).toList();
  final tail = double.parse(_opt(args, 'tail') ?? '1e9');
  final until = double.parse(_opt(args, 'until') ?? '1e9');
  final a = _LineReader(files[0]), b = _LineReader(files[1]);
  final cmp = _Compare(_Tol(args))..listAll = args.contains('--all');
  // --at=<frame>,…: the two states at these frames (scene, camera, shown
  // agents), whatever diverged before (a dump's moment).
  final at = [
    for (final x in (_opt(args, 'at') ?? '').split(','))
      if (x.isNotEmpty) int.parse(x),
  ]..sort();
  void report(int frame) {
    final d = cmp.stateDiff();
    stdout.writeln(
      'AT frame $frame t ${cmp.now.t.toStringAsFixed(3)} ${cmp.now.scene}: '
      '${d.isEmpty ? 'same' : d.join('\n    ')}',
    );
  }

  while (true) {
    final la = a.peek(), lb = b.peek();
    if (la == null && lb == null) break;
    final f = math.min(
      la == null ? 1 << 62 : _frameOf(la),
      lb == null ? 1 << 62 : _frameOf(lb),
    );
    while (at.isNotEmpty && at.first < f) {
      report(at.removeAt(0));
    }
    if (at.isEmpty && args.any((x) => x.startsWith('--at='))) break;
    while (a.peek() != null && _frameOf(a.peek()!) == f) {
      cmp.base.apply(a.next()!);
    }
    while (b.peek() != null && _frameOf(b.peek()!) == f) {
      cmp.now.apply(b.next()!);
    }
    cmp.endFrame(f);
    if (cmp.earliest case final e? when cmp.now.t > e.t + tail && at.isEmpty) {
      break;
    }
    // --until=<s>: compare only so far (a run replayed shorter on one side).
    if (math.max(cmp.now.t, cmp.base.t) > until) break;
  }
  for (final x in at) {
    report(x);
  }
  _printFirst(stdout, files[1], cmp.first.values.toList());
  if (cmp.listAll) {
    cmp.closeEpisodes();
    for (final (ch, from, to, scene, d) in cmp.episodes) {
      stdout.writeln(
        'EPISODE $ch t ${from.toStringAsFixed(3)}-${to.toStringAsFixed(3)} '
        '$scene: ${d.split('\n').first}',
      );
    }
  }
  return cmp.first.isEmpty ? 0 : 1;
}

void _printFirst(IOSink o, String id, List<Object?> first) {
  final ds = [
    for (final d in first)
      d is _Divergence ? d.toJson() : (d! as Map).cast<String, Object?>(),
  ]..sort((x, y) => (x['frame'] as int).compareTo(y['frame'] as int));
  if (ds.isEmpty) {
    o.writeln('$id: same');
    return;
  }
  final e = ds.first;
  o.writeln(
    '$id: DIVERGES at t ${(e['t'] as num).toStringAsFixed(3)} '
    '(frame ${e['frame']}) in ${e['scene']}',
  );
  for (final d in ds) {
    o.writeln(
      '  ${'${d['channel']}'.padRight(7)} t ${(d['t'] as num).toStringAsFixed(3)}'
      ' ${d['scene']}: ${d['detail']}',
    );
  }
}

// ---------------------------------------------------------------------------
// The corpus

class _Run {
  _Run(this.json)
    : id = json['id']! as String,
      episode = (json['episode'] as num?)?.toInt(),
      newgame = json['newgame'] as String?,
      route = json['route'] as String?;
  final Map<String, Object?> json;
  final String id;
  final int? episode;
  final String? newgame, route;
}

class _Corpus {
  _Corpus(this.args)
    : dir = _opt(args, 'corpus') ?? mcsmPath('corpus'),
      slices = _opt(args, 'slices') ?? convertedSlicesDir(),
      jobs = int.parse(
        _opt(args, 'jobs') ??
            '${math.max(1, Platform.numberOfProcessors ~/ 2)}',
      );
  final List<String> args;
  final String dir, slices;
  final int jobs;
  String? exe;

  /// The run list (--list, default tool/corpus.json).
  late final Map<String, Object?> listJson =
      (jsonDecode(
                File(
                  _opt(args, 'list') ?? '$_toolDir/corpus.json',
                ).readAsStringSync(),
              )
              as Map)
          .cast<String, Object?>();

  List<_Run> get runs {
    final all = [
      for (final r in listJson['runs']! as List)
        _Run((r as Map).cast<String, Object?>()),
    ];
    // --gate: the land gate's set, without the runs marked nightly (the
    // B choice sets that mostly replay A, the long play-test routes).
    if (args.contains('--gate')) {
      all.removeWhere((r) => r.json['nightly'] == true);
    }
    final only = _opt(args, 'only')?.split(',');
    if (only == null) return all;
    return [
      for (final r in all)
        if (only.any((o) => _glob(o, r.id))) r,
    ];
  }

  String _git(List<String> a) {
    final r = Process.runSync('git', a, workingDirectory: _toolDir);
    return '${r.stdout}'.trim();
  }

  /// This tree's commit (CORPUS_COMMIT where the tree is no git checkout:
  /// corpus_ws.sh ships `git archive` trees).
  String get commit {
    final c = _git(['rev-parse', '--short=8', 'HEAD']);
    if (c.isNotEmpty && !c.contains(' ')) return c;
    return Platform.environment['CORPUS_COMMIT'] ?? 'unknown';
  }

  String sliceOf(_Run r) {
    if (r.episode case final e?) return '$slices/ep$e';
    final h = jsonDecode(_readRoute(routeOf(r)).split('\n').first) as Map;
    return '$slices/${'${h['slice']}'.split('/').last}';
  }

  String routeOf(_Run r) => '$dir/runs/${r.id}/route.jsonl.gz';

  /// The slice's identity (its manifest's size and modification time).
  String sliceId(String slice) {
    final m = File('$slice/manifest.json');
    if (!m.existsSync()) return 'missing';
    return '${m.lengthSync()}@${m.lastModifiedSync().toUtc().toIso8601String()}';
  }

  Future<List<String>> worker() async {
    if (exe != null) return [exe!];
    return ['dart', 'run', '$_toolDir/corpus.dart'];
  }

  /// Compiles this tree's corpus tool once (workers start at once and run
  /// AOT code).
  Future<void> compile() async {
    if (args.contains('--jit')) return;
    if (_opt(args, 'exe') case final String e) {
      exe = e;
      return;
    }
    // `dart build cli`: the AOT executable with its native assets (the
    // Lua compiler the driver's text chunks need) next to it.
    final out = '$dir/bin/corpus-$commit-$pid';
    stderr.writeln('compiling the corpus tool ($out)');
    final r = await Process.run('dart', [
      'build',
      'cli',
      '-t',
      '$_toolDir/corpus.dart',
      '-o',
      out,
    ], workingDirectory: _toolDir);
    final bin = '$out/bundle/bin/corpus';
    if (r.exitCode != 0 || !File(bin).existsSync()) {
      stderr.writeln('${r.stdout}${r.stderr}');
      exit(2);
    }
    exe = bin;
  }

  Future<void> pool<T>(List<T> items, Future<void> Function(T) f) async {
    final queue = [...items];
    Future<void> w() async {
      while (queue.isNotEmpty) {
        await f(queue.removeAt(0));
      }
    }

    await Future.wait([
      for (var i = 0; i < math.min(jobs, items.length); i++) w(),
    ]);
  }

  Future<int> run(String cmd) async {
    switch (cmd) {
      case 'record':
        return record();
      case 'baseline':
        return baseline(runs);
      case 'rebaseline':
        if (_opt(args, 'only') == null && !args.contains('--all')) {
          stderr.writeln('rebaseline: --only=<ids> or --all');
          return 2;
        }
        return baseline(runs, merge: true);
      case 'check':
        return check();
    }
    return 2;
  }

  Future<int> record() async {
    final list = runs;
    var failed = 0;
    final empty = File('$dir/empty_route.json');
    Directory(dir).createSync(recursive: true);
    empty.writeAsStringSync('[]');
    final hints =
        jsonDecode(
              File('$_toolDir/episode_check_hints.json').readAsStringSync(),
            )
            as Map;
    final sw = Stopwatch()..start();
    await pool(list, (r) async {
      final rd = Directory('$dir/runs/${r.id}')..createSync(recursive: true);
      final meta = <String, Object?>{
        'id': r.id,
        'recordedOn': commit,
        'made': DateTime.now().toIso8601String(),
      };
      if (r.newgame case final c?) {
        final hint = (hints['${r.episode}'] as Map?) ?? const {};
        final prefer = r.json['prefer'] ?? hint['prefer$c'] ?? hint['prefer'];
        final a = [
          'run',
          '$_toolDir/episode_probe.dart',
          '$slices/ep${r.episode}',
          switch (r.json['script']) {
            final String p => '$_toolDir/../../../$p',
            _ => empty.path,
          },
          '${rd.path}/probe',
          '${r.json['limit'] ?? 7200}',
          '--choices=$c',
          if (r.json['freewalk'] != false) ...['--freewalk', '--combat'],
          '--prefer=${prefer ?? ''}',
          '--seed=${seedOf(r)}',
          '--record=${routeOf(r)}',
        ];
        stderr.writeln('record ${r.id}: dart ${a.join(' ')}');
        final t = Stopwatch()..start();
        final p = await Process.run('dart', a, workingDirectory: _toolDir);
        File(
          '${rd.path}/probe.out',
        ).writeAsStringSync('${p.stdout}${p.stderr}');
        meta['wall'] = t.elapsed.inSeconds;
        meta['seed'] = seedOf(r);
        meta['probe'] = a.sublist(2);
        if (p.exitCode != 0 || !File(routeOf(r)).existsSync()) {
          failed++;
          stderr.writeln('record ${r.id}: FAILED (${rd.path}/probe.out)');
        } else {
          final marks = '${p.stdout}'.trim().split('\n');
          meta['end'] = marks.lastWhere(
            (l) => l.startsWith('end '),
            orElse: () => '',
          );
          stderr.writeln(
            'record ${r.id}: ${meta['end']} (${t.elapsed.inSeconds} s)',
          );
        }
      } else if (r.route case final src?) {
        // A play route: the route and its user store, so the run replays
        // wherever the corpus goes.
        final path = src.startsWith('/') ? src : mcsmPath(src);
        final text = _readRoute(path);
        File(routeOf(r)).writeAsBytesSync(gzip.encode(utf8.encode(text)));
        final h = jsonDecode(text.split('\n').first) as Map;
        final store = (h['start'] as Map?)?['store'] as String?;
        if (store != null && Directory(store).existsSync()) {
          final to = '${rd.path}/store';
          if (Directory(to).existsSync()) {
            Directory(to).deleteSync(recursive: true);
          }
          Process.runSync('cp', ['-R', store, to]);
        }
        meta['source'] = src;
        stderr.writeln('record ${r.id}: copied $src');
      }
      File(
        '${rd.path}/meta.json',
      ).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(meta));
    });
    stderr.writeln(
      'record: ${list.length} runs, $failed failed, ${sw.elapsed.inSeconds} s',
    );
    return failed == 0 ? 0 : 1;
  }

  /// A new game's time() seed: the run's `seed`, else the list's
  /// (corpus.json `seed`), else the probe's default. Never 0: that leaves
  /// the engine RNG stuck at 0 (episode_probe --seed).
  int seedOf(_Run r) =>
      ((r.json['seed'] ?? listJson['seed'] ?? fixedTimeSeed) as num).toInt();

  List<String> replayArgs(_Run r) {
    final store = Directory('$dir/runs/${r.id}/store');
    return [
      'replay',
      routeOf(r),
      '--slice=${sliceOf(r)}',
      if (store.existsSync()) '--store=${store.path}',
      // --gate: a long run only to its gateUntil (the land gate's wall time).
      if (args.contains('--gate') && r.json['gateUntil'] != null)
        '--until=${r.json['gateUntil']}'
      else if (r.json['until'] case final u?)
        '--until=$u',
      for (final a in args)
        if (a.startsWith('--cam-') ||
            a.startsWith('--agent-') ||
            a.startsWith('--tail=') ||
            a == '--full' ||
            a == '--no-audio')
          a,
    ];
  }

  Future<int> baseline(List<_Run> list, {bool merge = false}) async {
    await compile();
    final bd = Directory('$dir/baseline')..createSync(recursive: true);
    final metaFile = File('${bd.path}/BASELINE.json');
    // A partial baseline (--only) keeps the other runs' entries.
    if (_opt(args, 'only') != null) merge = true;
    final meta = merge && metaFile.existsSync()
        ? (jsonDecode(metaFile.readAsStringSync()) as Map)
              .cast<String, Object?>()
        : <String, Object?>{'runs': <String, Object?>{}};
    final runMeta = (meta['runs'] as Map).cast<String, Object?>();
    final w = await worker();
    var failed = 0;
    final sw = Stopwatch()..start();
    await pool(list, (r) async {
      if (!File(routeOf(r)).existsSync()) {
        stderr.writeln('baseline ${r.id}: no route (run record first)');
        failed++;
        return;
      }
      final out = '${bd.path}/${r.id}.fp.gz';
      final res = '${bd.path}/${r.id}.json';
      final p = await Process.run(w.first, [
        ...w.skip(1),
        ...replayArgs(r),
        '--out=$out',
        '--result=$res',
      ]);
      if (p.exitCode != 0) {
        failed++;
        stderr.writeln('baseline ${r.id}: FAILED\n${p.stdout}${p.stderr}');
        return;
      }
      runMeta[r.id] = {
        'commit': commit,
        'slice': sliceId(sliceOf(r)),
        'result': jsonDecode(File(res).readAsStringSync()),
      };
      stderr.writeln('baseline ${r.id}: ${'${p.stdout}'.trim()}');
    });
    meta['commit'] = commit;
    meta['made'] = DateTime.now().toIso8601String();
    metaFile.writeAsStringSync(const JsonEncoder.withIndent(' ').convert(meta));
    stderr.writeln(
      'baseline: ${list.length} runs, $failed failed, ${sw.elapsed.inSeconds} s wall',
    );
    return failed == 0 ? 0 : 1;
  }

  Future<int> check() async {
    await compile();
    final list = runs;
    final metaFile = File('$dir/baseline/BASELINE.json');
    if (!metaFile.existsSync()) {
      stderr.writeln('check: no baseline in $dir (run baseline first)');
      return 2;
    }
    final meta = jsonDecode(metaFile.readAsStringSync()) as Map;
    final stamp = DateTime.now()
        .toIso8601String()
        .replaceAll(RegExp(r'[-:]'), '')
        .substring(0, 15)
        .replaceAll('T', '-');
    final out = Directory(_opt(args, 'out') ?? '$dir/checks/$stamp-$commit')
      ..createSync(recursive: true);
    final expect = _Expect.load(_opt(args, 'expect'));
    final w = await worker();
    final results = <String, Map<String, Object?>>{};
    final sw = Stopwatch()..start();
    await pool(list, (r) async {
      final bm = (meta['runs'] as Map)[r.id] as Map?;
      final res = '${out.path}/${r.id}.json';
      final note = <String>[];
      if (bm == null) note.add('no baseline for this run');
      if (bm != null && bm['slice'] != sliceId(sliceOf(r))) {
        note.add(
          'its slice changed since the baseline (${bm['slice']} -> '
          '${sliceId(sliceOf(r))}): rebaseline after a reslice',
        );
      }
      final p = await Process.run(w.first, [
        ...w.skip(1),
        ...replayArgs(r),
        '--baseline=$dir/baseline/${r.id}.fp.gz',
        '--out=${out.path}/${r.id}.fp.gz',
        '--result=$res',
      ]);
      final j = File(res).existsSync()
          ? (jsonDecode(File(res).readAsStringSync()) as Map)
                .cast<String, Object?>()
          : <String, Object?>{'error': '${p.stdout}${p.stderr}'};
      if (p.exitCode > 1) j['error'] = '${p.stdout}${p.stderr}'.trim();
      j['notes'] = note;
      results[r.id] = j;
      // A run that matches keeps no fingerprint (they are tens of MB);
      // --keep-fp keeps every one (to re-baseline from a --full check).
      final fp = File('${out.path}/${r.id}.fp.gz');
      if (!args.contains('--keep-fp') &&
          ((j['first'] as List?) ?? const []).isEmpty &&
          fp.existsSync()) {
        fp.deleteSync();
      }
      stderr.writeln('check ${r.id}: ${'${p.stdout}'.trim().split('\n').last}');
    });
    // The report: first divergence per run, then a summary.
    final rep = StringBuffer();
    final sink = _BufSink(rep);
    var unexpected = 0, expected = 0, same = 0, errors = 0;
    for (final r in list) {
      final j = results[r.id]!;
      final first = (j['first'] as List?) ?? const [];
      if (j['error'] != null) {
        errors++;
        rep.writeln('${r.id}: ERROR ${j['error']}');
        continue;
      }
      _printFirst(sink, r.id, first);
      for (final n in j['notes'] as List) {
        rep.writeln('  note: $n');
      }
      if (first.isEmpty) {
        same++;
        if (j['baselineLeft'] == true) {
          rep.writeln('  note: the baseline run is longer');
        }
        continue;
      }
      final chans = {for (final d in first) '${(d as Map)['channel']}'};
      final why = expect.explains(r.id, chans);
      if (why != null) {
        expected++;
        rep.writeln('  expected: $why');
      } else {
        unexpected++;
      }
    }
    rep.writeln(
      '\nsummary: ${list.length} runs at $commit against baseline '
      '${meta['commit']}: $same same, $expected expected divergences, '
      '$unexpected unexpected, $errors errors; ${sw.elapsed.inSeconds} s wall, '
      '$jobs jobs ($out)',
    );
    File('${out.path}/report.txt').writeAsStringSync('$rep');
    stdout.write(rep);
    return unexpected + errors == 0 ? 0 : 1;
  }
}

class _BufSink implements IOSink {
  _BufSink(this.b);
  final StringBuffer b;
  @override
  void writeln([Object? o = '']) => b.writeln(o);
  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError();
}

bool _glob(String pattern, String s) =>
    RegExp('^${RegExp.escape(pattern).replaceAll(r'\*', '.*')}\$').hasMatch(s);

/// The expected-divergences note a landing writes.
class _Expect {
  _Expect(this.entries);
  final List<(String, Set<String>, String)> entries;

  static _Expect load(String? path) {
    if (path == null || !File(path).existsSync()) return _Expect(const []);
    final e = <(String, Set<String>, String)>[];
    for (var l in File(path).readAsLinesSync()) {
      final hash = l.indexOf('#');
      final why = hash < 0 ? '' : l.substring(hash + 1).trim();
      if (hash >= 0) l = l.substring(0, hash);
      final parts = l.trim().split(RegExp(r'\s+'));
      if (parts.first.isEmpty) continue;
      e.add((
        parts.first,
        parts.length > 1 ? parts[1].split(',').toSet() : <String>{},
        why,
      ));
    }
    return _Expect(e);
  }

  /// Why [id]'s divergence in [channels] is expected, or null.
  String? explains(String id, Set<String> channels) {
    for (final (pattern, chans, why) in entries) {
      if (!_glob(pattern, id)) continue;
      if (chans.isEmpty || channels.every(chans.contains)) {
        return why.isEmpty ? '(listed)' : why;
      }
    }
    return null;
  }
}
