import 'dart:convert';
import 'dart:typed_data';

import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_chore/mcsm_chore.dart' show JointValue;
import 'package:mcsm_game/mcsm_game.dart';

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
class Fingerprinter {
  Fingerprinter(this.g) {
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
  // Every NaN hashes as one value. A NaN's sign differs by CPU and by the
  // Dart VM's tier. The engine reads only NaN-ness.
  void d(double v) {
    if (v.isNaN) return i(0x7ff8000000000000);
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
