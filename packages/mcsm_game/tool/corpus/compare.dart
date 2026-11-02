import 'dart:math' as math;

import 'io.dart';

/// Tolerances for [Compare].
class Tol {
  Tol(List<String> args)
    : camPos = double.parse(opt(args, 'cam-tol') ?? '0.001'),
      camDeg = double.parse(opt(args, 'cam-deg') ?? '0.05'),
      agentPos = double.parse(opt(args, 'agent-tol') ?? '0.005'),
      agentDeg = double.parse(opt(args, 'agent-deg') ?? '0.2');
  final double camPos, camDeg, agentPos, agentDeg;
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

int frameOf(String line) => int.parse(line.substring(0, line.indexOf(' ')));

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
class Divergence {
  Divergence(this.channel, this.frame, this.t, this.scene, this.detail);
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

const channels = [
  'scene',
  'camera',
  'agents',
  'poses',
  'events',
  'dialog',
  'audio',
];

/// Compares a baseline and a new run frame by frame.
class Compare {
  Compare(this.tol);
  final Tol tol;
  final base = _State(), now = _State();
  var _poseDetail = false;
  final first = <String, Divergence>{};
  Divergence? get earliest {
    Divergence? e;
    for (final d in first.values) {
      if (e == null || d.frame < e.frame) e = d;
    }
    return e;
  }

  void _found(String ch, int f, String detail) {
    first[ch] ??= Divergence(ch, f, now.t, now.scene, detail);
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
      first['poses'] = Divergence(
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
