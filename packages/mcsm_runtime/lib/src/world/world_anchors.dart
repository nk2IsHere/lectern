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

/// The sim side: each visited anchor against the one sent last, the changes
/// gathered in kept scratch.
final class AnchorWriter {
  /// The anchors as sent, seven floats at each key's slot.
  final _slot = <String, int>{};
  var _sent = Float32List(7 * 64);
  final _free = <int>[];

  // The visit stamps per key (the first visit of a name counts).
  final _stamp = <String, int>{};
  int _gen = 0;

  final _keys = KeptList<String>();
  var _values = Float32List(7 * 16);
  int _n = 0;
  final _v = Float32List(7);

  /// A replica starts over: every anchor is sent again.
  void reset() {
    _slot.clear();
    _free.clear();
    _stamp.clear();
  }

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
  ) {
    final key = lowerName(name);
    if (_stamp[key] == _gen) return;
    _stamp[key] = _gen;
    // Through float32 storage, as the replica holds it.
    final v = _v
      ..[0] = tx
      ..[1] = ty
      ..[2] = tz
      ..[3] = qx
      ..[4] = qy
      ..[5] = qz
      ..[6] = qw;
    var at = _slot[key];
    final sent = _sent;
    if (at != null) {
      // `==` on each float, as the values' comparison was.
      var same = true;
      for (var i = 0; i < 7 && same; i++) {
        same = sent[at + i] == v[i];
      }
      if (same) return;
    } else {
      at = _slot[key] = _newSlot();
    }
    _sent.setRange(at, at + 7, v);
    if ((_n + 1) * 7 > _values.length) {
      _values = Float32List(_values.length * 2)..setRange(0, _n * 7, _values);
    }
    _values.setRange(_n * 7, _n * 7 + 7, v);
    _keys.add(key);
    _n++;
  }

  /// [visit] of the seven numbers at [t] (translation x, y, z, rotation x,
  /// y, z, w), read typed.
  void visitValues(String name, Float64List t) =>
      visit(name, t[0], t[1], t[2], t[3], t[4], t[5], t[6]);

  int _newSlot() {
    if (_free.isNotEmpty) return _free.removeLast();
    final at = _slot.length * 7;
    if (at + 7 > _sent.length) {
      _sent = Float32List(_sent.length * 2)..setRange(0, at, _sent);
    }
    return at;
  }

  /// This frame's records, or null when no anchor changed or left.
  AnchorRecords? take() {
    // The names sent before and not visited now, in the sent order.
    List<String>? gone;
    if (_stamp.isNotEmpty) {
      _goneKeys = null;
      _stamp.forEach(_goneOne_);
      gone = _goneKeys;
      _goneKeys = null;
    }
    if (gone != null) {
      for (final k in gone) {
        _stamp.remove(k);
        if (_slot.remove(k) case final at?) _free.add(at);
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

  void _goneOne(String key, int gen) {
    if (gen != _gen) (_goneKeys ??= []).add(key);
  }
}
