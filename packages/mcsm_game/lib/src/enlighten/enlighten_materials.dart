// The game's material changes for Enlighten (formats/s2/enlighten.md
// "Materials"): each mesh material instance keeps its Enlighten albedo,
// emissive and transparency from its property callbacks and queues them on
// the scene's Enlighten object when its mesh is drawn, all three at the
// first draw and afterwards each one whose value moved. The values come
// from the slice's material table: an agent property under the material's
// runtime name when the agent has it, else the material's own value.
import 'dart:convert';
import 'dart:typed_data';

import 'package:mcsm_enlighten/mcsm_enlighten.dart';
import 'package:mcsm_lua/mcsm_lua.dart' show f32;
import 'package:mcsm_math/ucrt.dart' as ucrt;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_snap/prismarine_snap.dart';
import '../lua/objects.dart' show symbolOfLua;

import '../scenes/scenes.dart';
import '../session/session.dart';

/// The table's keys, in the order a material reads them.
const _keys = [
  'albedoColor',
  'albedoIntensity',
  'emissiveColor',
  'emissiveIntensity',
  'transparency',
];

final _gamma = f32(2.2);

int _hex(String s) => int.parse(s, radix: 16);

/// One key of a material: its runtime name (0 for none) and its own value.
class _Key {
  _Key(Map<String, Object?> j)
    : runtime = j['runtime'] == null ? 0 : _parseHex64(j['runtime'] as String),
      value = j['value'];
  final int runtime;
  final Object? value;
}

int _parseHex64(String s) =>
    (_hex(s.substring(0, 8)) << 32) | _hex(s.substring(8));

class _Material {
  _Material(Map<String, Object?> j)
    : id = _parseHex64(j['material'] as String),
      keys = [for (final k in _keys) _Key(j[k] as Map<String, Object?>)];
  final int id;
  final List<_Key> keys;

  /// The values last queued: albedo rgb, emissive rgb, transparency.
  final last = Float32List(7);
}

class _Agent {
  _Agent(this.name, List<Object?> materials)
    : instance = symbolOfLua(name),
      materials = [
        for (final m in materials.cast<Map<String, Object?>>()) _Material(m),
      ];
  final String name;
  final int instance;
  final List<_Material> materials;

  /// Drawn at least once: its materials have queued their values.
  bool drawn = false;
}

double _num(Object? v, double fallback) => v is num ? v.toDouble() : fallback;

double _channel(Object? c, int i) => switch (c) {
  final List l when l.length > i => (l[i] as num).toDouble(),
  final Map m => _num(m[const ['r', 'g', 'b'][i]], 1),
  _ => 1,
};

/// A scene's material table and what its materials have queued.
class EnlightenMaterials {
  EnlightenMaterials._(this._agents)
    : _byName = {for (final a in _agents) a.name: a};

  final List<_Agent> _agents;
  final Map<String, _Agent> _byName;
  final _v = Float32List(7);

  /// The table of `materials.json` beside a scene's Enlighten [manifest],
  /// empty when the slice has none.
  static EnlightenMaterials load(GameFile? manifest) {
    final f = manifest?.sibling('materials.json');
    if (f == null) return EnlightenMaterials._(const []);
    final j = jsonDecode(f.readAsString()) as Map<String, Object?>;
    final agents = (j['agents'] as Map).cast<String, List<Object?>>();
    return EnlightenMaterials._([
      for (final MapEntry(:key, :value) in agents.entries) _Agent(key, value),
    ]);
  }

  // The changes the frame's draws queued, handed to the solver at the next
  // frame's update (the exe draws after its Enlighten update, so the next
  // update applies them): kind, instance, material, value.
  var _kind = Uint8List(64);
  var _ids = Int64List(128);
  var _val = Float32List(256);
  int _n = 0;

  void _add(
    int kind,
    int instance,
    int material,
    double r,
    double g,
    double b,
    double w,
  ) {
    if (_n == _kind.length) {
      _kind = Uint8List(2 * _n)..setAll(0, _kind);
      _ids = Int64List(4 * _n)..setAll(0, _ids);
      _val = Float32List(8 * _n)..setAll(0, _val);
    }
    _kind[_n] = kind;
    _ids[2 * _n] = instance;
    _ids[2 * _n + 1] = material;
    _val
      ..[4 * _n] = r
      ..[4 * _n + 1] = g
      ..[4 * _n + 2] = b
      ..[4 * _n + 3] = w;
    _n++;
  }

  /// Hands the changes queued by the last frame's draws to [solver] (before
  /// its next frame begins).
  void flush(EnlightenScene solver) {
    for (var i = 0; i < _n; i++) {
      solver.queueMaterial(
        _kind[i],
        _ids[2 * i],
        _ids[2 * i + 1],
        _val[4 * i],
        _val[4 * i + 1],
        _val[4 * i + 2],
        _val[4 * i + 3],
      );
    }
    _n = 0;
  }

  /// The draws' part: queues the changes of [scene]'s materials whose
  /// agents [drawn] says are drawn this frame, for [flush].
  void queue(GameSession s, GameScene scene, bool Function(GameAgent) drawn) {
    if (_agents.isEmpty) return;
    final v = _v;
    for (final a in scene.agents) {
      final ag = _byName[a.data.name];
      if (ag == null || !a.alive || !drawn(a)) continue;
      final props = s.propsOf(a);
      Object? value(_Key k) =>
          (k.runtime != 0 ? props.get(k.runtime)?.value : null) ?? k.value;
      for (final m in ag.materials) {
        final ac = value(m.keys[0]), ec = value(m.keys[2]);
        final ai = f32(_num(value(m.keys[1]), 1));
        final ei = f32(_num(value(m.keys[3]), 0));
        for (var i = 0; i < 3; i++) {
          v[i] = f32(ucrt.powf(f32(_channel(ac, i)), _gamma) * ai);
          v[3 + i] = f32(ucrt.powf(f32(_channel(ec, i)), _gamma) * ei);
        }
        v[6] = f32(_num(value(m.keys[4]), 0));
        bool moved(int from, int to) {
          for (var i = from; i < to; i++) {
            if (v[i] != m.last[i]) return true;
          }
          return false;
        }

        final first = !ag.drawn;
        if (first || moved(0, 3)) {
          _add(0, ag.instance, m.id, v[0], v[1], v[2], 1);
        }
        if (first || moved(3, 6)) {
          _add(1, ag.instance, m.id, v[3], v[4], v[5], 1);
        }
        if (first || moved(6, 7)) {
          _add(2, ag.instance, m.id, v[6], 0, 0, 0);
        }
        m.last.setAll(0, v);
      }
      ag.drawn = true;
    }
  }

  void snapWrite(SnapWriter w) {
    w.int_(_agents.length);
    for (final a in _agents) {
      w.boolean(a.drawn);
      for (final m in a.materials) {
        w.doubles(m.last);
      }
    }
    w.int_(_n);
    for (var i = 0; i < _n; i++) {
      w
        ..int_(_kind[i])
        ..int_(_ids[2 * i])
        ..int_(_ids[2 * i + 1])
        ..doubles(Float32List.sublistView(_val, 4 * i, 4 * i + 4));
    }
  }

  void snapRead(SnapReader r) {
    final n = r.int_();
    if (n != _agents.length) {
      throw const FormatException('Enlighten material table changed');
    }
    for (final a in _agents) {
      a.drawn = r.boolean();
      for (final m in a.materials) {
        m.last.setAll(0, r.doubles());
      }
    }
    _n = 0;
    for (var k = r.int_(); k > 0; k--) {
      final kind = r.int_(), inst = r.int_(), mat = r.int_();
      final v = r.doubles();
      _add(kind, inst, mat, v[0], v[1], v[2], v[3]);
    }
  }
}
