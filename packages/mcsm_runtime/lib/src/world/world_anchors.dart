// The anchors' crossing to a replica as flat records (AgentWorld.takeDelta
// with `visitAnchors`), and the sim side's record of what it sent.
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:prismarine_kept/prismarine_kept.dart';

/// The anchors changed in a frame: [keys] (lower-cased agent names, changed
/// or new, in visit order) with seven floats each in [values] (translation
/// x, y, z, rotation x, y, z, w, as a sent anchor's float32 storage holds
/// them), and the names gone since ([removed]). One list and one typed
/// list cross where a map and a value object per anchor did (perf).
final class AnchorRecords {
  AnchorRecords(this.keys, this.values, this.removed);
  final List<String> keys;
  final Float32List values;
  final List<String> removed;
}

/// One anchor's state in an [AnchorWriter]. It holds the lower-cased agent
/// name, its slot of the sent anchors and the frame that last visited it.
/// An agent keeps the key that [AnchorWriter.visitKey] gave it and gives it
/// back in the next frame.
final class AnchorKey {
  AnchorKey._(this.key, this._writer);
  final String key;
  final AnchorWriter _writer;
  int _slot = -1, _stamp = -1;
  bool _live = true;
}

/// The sim side: each visited anchor against the one sent last, the changes
/// gathered in kept scratch.
final class AnchorWriter {
  /// Each key's state, in the order the keys came in since they were last
  /// gone.
  final _keyed = <String, AnchorKey>{};

  /// The anchors as sent, seven floats at each key's slot.
  var _sent = Float32List(7 * 64);
  final _free = <int>[];
  int _slotted = 0;

  // The visit stamps (the first visit of a name counts).
  int _gen = 0;

  final _keys = KeptList<String>();
  var _values = Float32List(7 * 16);
  int _n = 0;
  final _v = Float32List(7);

  /// A replica starts over: every anchor is sent again.
  void reset() {
    _keyed.forEach(_dropOne);
    _keyed.clear();
    _free.clear();
    _slotted = 0;
  }

  static void _dropOne(String _, AnchorKey k) => k._live = false;

  void begin() {
    _gen++;
    _keys.clear();
    _n = 0;
  }

  /// One visited anchor ([AnchorVisit]).
  void visit(
    String name,
    double tx,
    double ty,
    double tz,
    double qx,
    double qy,
    double qz,
    double qw,
  ) => _visit(_keyOf(lowerName(name)), tx, ty, tz, qx, qy, qz, qw);

  /// [visit] of the seven numbers at [t] (translation x, y, z, rotation x,
  /// y, z, w), read typed.
  void visitValues(String name, Float64List t) =>
      visit(name, t[0], t[1], t[2], t[3], t[4], t[5], t[6]);

  /// [visitValues] of agent [name] with the key [had] that the last call for
  /// the agent returned. Returns the agent's key for the next call.
  AnchorKey visitKey(AnchorKey? had, String name, Float64List t) {
    final k = had != null && had._live && identical(had._writer, this)
        ? had
        : _keyOf(lowerName(name));
    _visit(k, t[0], t[1], t[2], t[3], t[4], t[5], t[6]);
    return k;
  }

  // alloc: a key once per agent name and visit since it was last gone
  AnchorKey _keyOf(String key) => _keyed[key] ??= AnchorKey._(key, this);

  void _visit(
    AnchorKey k,
    double tx,
    double ty,
    double tz,
    double qx,
    double qy,
    double qz,
    double qw,
  ) {
    if (k._stamp == _gen) return;
    k._stamp = _gen;
    // Through float32 storage, as the replica holds it.
    final v = _v
      ..[0] = tx
      ..[1] = ty
      ..[2] = tz
      ..[3] = qx
      ..[4] = qy
      ..[5] = qz
      ..[6] = qw;
    var at = k._slot;
    final sent = _sent;
    if (at >= 0) {
      // `==` on each float, as the values' comparison was.
      var same = true;
      for (var i = 0; i < 7 && same; i++) {
        same = sent[at + i] == v[i];
      }
      if (same) return;
    } else {
      at = k._slot = _newSlot();
    }
    _sent.setRange(at, at + 7, v);
    if ((_n + 1) * 7 > _values.length) {
      _values = Float32List(_values.length * 2)..setRange(0, _n * 7, _values);
    }
    _values.setRange(_n * 7, _n * 7 + 7, v);
    _keys.add(k.key);
    _n++;
  }

  int _newSlot() {
    final int at;
    if (_free.isNotEmpty) {
      at = _free.removeLast();
    } else {
      at = _slotted * 7;
      if (at + 7 > _sent.length) {
        _sent = Float32List(_sent.length * 2)..setRange(0, at, _sent);
      }
    }
    _slotted++;
    return at;
  }

  /// This frame's records, or null when no anchor changed or left.
  AnchorRecords? take() {
    // The names sent before and not visited now, in the sent order.
    List<String>? gone;
    if (_keyed.isNotEmpty) {
      _goneKeys = null;
      _keyed.forEach(_goneOne_);
      gone = _goneKeys;
      _goneKeys = null;
    }
    if (gone != null) {
      for (final key in gone) {
        final k = _keyed.remove(key)!;
        k._live = false;
        if (k._slot >= 0) {
          _free.add(k._slot);
          _slotted--;
        }
      }
    }
    if (_n == 0 && gone == null) return null;
    return AnchorRecords(
      List.of(_keys, growable: false),
      Float32List.fromList(Float32List.sublistView(_values, 0, _n * 7)),
      gone ?? const [],
    );
  }

  List<String>? _goneKeys;
  late final _goneOne_ = _goneOne;

  void _goneOne(String key, AnchorKey k) {
    if (k._stamp != _gen) (_goneKeys ??= []).add(key);
  }
}
