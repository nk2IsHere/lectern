import 'dart:math' as math;
import 'dart:typed_data';

import 'poses.g.dart';
import 'value_ops.dart';

/// One isolate's scratch for the value mix of one agent at a time. A cell is
/// the mixer of one key slot in one layer. The cells of a layer keep their
/// first write's order and the entries of a cell their order of addition.
/// Each cell mixes as the chore engine's mixers do for its kind, `FloatOps`
/// for floats and per channel for vectors, the String and Handle mixers for
/// stepped values and the Location Info mixer.
final class ValueMixer {
  // The entries, each with up to four channels or an object's index and the
  // fields of a mixer entry.
  var _ev = Float64List(4 * 64);
  var _en = Int32List(64), _eref = Int32List(64), _epri = Int32List(64);
  var _ew = Float64List(64), _eam = Float64List(64), _emw = Float64List(64);
  var _eadd = Uint8List(64);
  var _enext = Int32List(64);
  int _nEntries = 0;

  // The cells.
  var _cLayer = Int32List(64), _cSlot = Int32List(64), _cKind = Int32List(64);
  var _cLoc = Uint8List(64);
  var _cHead = Int32List(64), _cTail = Int32List(64), _cNext = Int32List(64);
  int _nCells = 0;

  // The cells of each layer, first and last, valid at the agent's stamp.
  var _lFirst = Int32List(16), _lLast = Int32List(16), _lStamp = Int32List(16);

  // The cells by layer and slot, open addressing, valid at the stamp.
  var _hLayer = Int32List(256), _hSlot = Int32List(256);
  var _hCell = Int32List(256), _hStamp = Int32List(256);
  int _stamp = 0;

  // The mix of one cell.
  bool _rMain = false, _rAdd = false;
  final _rMv = Float64List(4), _rAv = Float64List(4);
  int _rMn = 0, _rAn = 0, _rRef = 0;
  double _rCov = 0, _rAm = 1;

  // The scratch of a mix.
  var _idx = Int32List(64), _sorted = Int32List(64);
  var _shownV = Float64List(4 * 16), _shownW = Float64List(16);
  var _shownN = Int32List(16), _shownRef = Int32List(16);
  final _acc = Float64List(4), _tmp = Float64List(4);

  /// Starts an agent.
  void begin() {
    _stamp++;
    if (_stamp == 0x7FFFFFFF) {
      _stamp = 1;
      _lStamp.fillRange(0, _lStamp.length, 0);
      _hStamp.fillRange(0, _hStamp.length, 0);
    }
    _nEntries = 0;
    _nCells = 0;
  }

  /// A new entry.
  int entry() {
    if (_nEntries == _en.length) _growEntries();
    return _nEntries++;
  }

  // alloc: an agent with more entries than any before
  void _growEntries() {
    final n = _en.length * 2;
    _ev = Float64List(4 * n)..setAll(0, _ev);
    _en = Int32List(n)..setAll(0, _en);
    _eref = Int32List(n)..setAll(0, _eref);
    _epri = Int32List(n)..setAll(0, _epri);
    _ew = Float64List(n)..setAll(0, _ew);
    _eam = Float64List(n)..setAll(0, _eam);
    _emw = Float64List(n)..setAll(0, _emw);
    _eadd = Uint8List(n)..setAll(0, _eadd);
    _enext = Int32List(n)..setAll(0, _enext);
  }

  @pragma('vm:prefer-inline')
  void setValue(int e, int c, double v) => _ev[4 * e + c] = v;

  @pragma('vm:prefer-inline')
  void setChannels(int e, int n) => _en[e] = n;

  @pragma('vm:prefer-inline')
  void setRef(int e, int ref) {
    _en[e] = -1;
    _eref[e] = ref;
  }

  /// Adds entry [e] to the cell of [slot] in [layer], which a first write
  /// opens with [kind].
  void add(
    int layer,
    int slot,
    int kind,
    bool location,
    int e,
    int priority,
    double weight,
    double additiveMix,
    bool additive,
    double maskWeight,
  ) {
    final c = _open(layer, slot, kind, location);
    _epri[e] = priority;
    _ew[e] = weight;
    _eam[e] = additiveMix;
    _eadd[e] = additive ? 1 : 0;
    _emw[e] = maskWeight;
    _enext[e] = -1;
    final tail = _cTail[c];
    if (tail < 0) {
      _cHead[c] = e;
    } else {
      _enext[tail] = e;
    }
    _cTail[c] = e;
  }

  /// The cell of [slot] in [layer], opened at the end of the layer's order
  /// when it has none.
  int _open(int layer, int slot, int kind, bool location) {
    if (layer >= _lStamp.length) _growLayers(layer);
    if (_lStamp[layer] != _stamp) {
      _lStamp[layer] = _stamp;
      _lFirst[layer] = -1;
      _lLast[layer] = -1;
    }
    var mask = _hCell.length - 1;
    var h = (layer * 0x9E3779B1 + slot * 0x85EBCA77) & mask;
    while (_hStamp[h] == _stamp) {
      if (_hLayer[h] == layer && _hSlot[h] == slot) return _hCell[h];
      h = (h + 1) & mask;
    }
    if (_nCells == _cLayer.length) _growCells();
    if (2 * (_nCells + 1) > _hCell.length) {
      _rehash();
      mask = _hCell.length - 1;
      h = (layer * 0x9E3779B1 + slot * 0x85EBCA77) & mask;
      while (_hStamp[h] == _stamp) {
        h = (h + 1) & mask;
      }
    }
    final c = _nCells++;
    _hStamp[h] = _stamp;
    _hLayer[h] = layer;
    _hSlot[h] = slot;
    _hCell[h] = c;
    _cLayer[c] = layer;
    _cSlot[c] = slot;
    _cKind[c] = kind;
    _cLoc[c] = location ? 1 : 0;
    _cHead[c] = -1;
    _cTail[c] = -1;
    _cNext[c] = -1;
    final last = _lLast[layer];
    if (last < 0) {
      _lFirst[layer] = c;
    } else {
      _cNext[last] = c;
    }
    _lLast[layer] = c;
    return c;
  }

  // alloc: an agent with more layers than any before
  void _growLayers(int layer) {
    var n = _lStamp.length;
    while (n <= layer) {
      n *= 2;
    }
    _lFirst = Int32List(n)..setAll(0, _lFirst);
    _lLast = Int32List(n)..setAll(0, _lLast);
    _lStamp = Int32List(n)..setAll(0, _lStamp);
  }

  // alloc: an agent with more cells than any before
  void _growCells() {
    final n = _cLayer.length * 2;
    _cLayer = Int32List(n)..setAll(0, _cLayer);
    _cSlot = Int32List(n)..setAll(0, _cSlot);
    _cKind = Int32List(n)..setAll(0, _cKind);
    _cLoc = Uint8List(n)..setAll(0, _cLoc);
    _cHead = Int32List(n)..setAll(0, _cHead);
    _cTail = Int32List(n)..setAll(0, _cTail);
    _cNext = Int32List(n)..setAll(0, _cNext);
  }

  // alloc: an agent with more cells than any before
  void _rehash() {
    final n = _hCell.length * 2, mask = n - 1;
    _hLayer = Int32List(n);
    _hSlot = Int32List(n);
    _hCell = Int32List(n);
    _hStamp = Int32List(n);
    for (var c = 0; c < _nCells; c++) {
      final layer = _cLayer[c], slot = _cSlot[c];
      var h = (layer * 0x9E3779B1 + slot * 0x85EBCA77) & mask;
      while (_hStamp[h] == _stamp) {
        h = (h + 1) & mask;
      }
      _hStamp[h] = _stamp;
      _hLayer[h] = layer;
      _hSlot[h] = slot;
      _hCell[h] = c;
    }
  }

  /// Mixes each cell of [child] and adds its main and additive parts to the
  /// cell of the same slot in [parent], as a nested mixer's output enters
  /// its parent's mixer.
  void merge(
    int parent,
    int child,
    int priority,
    double additiveMix,
    double maskScale,
    bool dropLocation,
  ) {
    if (child >= _lStamp.length || _lStamp[child] != _stamp) return;
    for (var c = _lFirst[child]; c >= 0; c = _cNext[c]) {
      if (dropLocation && _cLoc[c] != 0) continue;
      _mix(c);
      _open(parent, _cSlot[c], _cKind[c], _cLoc[c] != 0);
      final mix = additiveMix * _rAm;
      if (_rMain && _rCov >= 1e-5) {
        final e = entry();
        _putResult(e, _rMv, _rMn);
        add(
          parent,
          _cSlot[c],
          _cKind[c],
          false,
          e,
          priority,
          _rCov,
          mix,
          false,
          maskScale,
        );
      }
      if (_rAdd) {
        final e = entry();
        _putResult(e, _rAv, _rAn);
        add(
          parent,
          _cSlot[c],
          _cKind[c],
          false,
          e,
          priority,
          1.0,
          mix,
          true,
          maskScale,
        );
      }
    }
  }

  void _putResult(int e, Float64List v, int n) {
    if (n < 0) {
      setRef(e, _rRef);
      return;
    }
    for (var k = 0; k < n; k++) {
      _ev[4 * e + k] = v[k];
    }
    _en[e] = n;
  }

  /// Mixes each cell of [layer] and writes those with a main value into row
  /// [row] of [out] from record [at] on. Returns the count of records.
  int finish(int layer, ValueOutTable out, int row, int at) {
    if (layer >= _lStamp.length || _lStamp[layer] != _stamp) return at;
    final room = out.outLengthAt(row);
    for (var c = _lFirst[layer]; c >= 0; c = _cNext[c]) {
      _mix(c);
      if (!_rMain || at >= room) continue;
      final kind = _cKind[c];
      out
        ..setOutAt(row, at, 0, _cSlot[c] + 0.0)
        ..setOutAt(row, at, 1, (kind + 16 * (_rMn < 0 ? 0 : _rMn)) + 0.0)
        ..setOutAt(row, at, 2, _rCov)
        ..setOutAt(row, at, 3, _rMn < 0 ? _rRef + 0.0 : 0.0);
      for (var k = 0; k < 4; k++) {
        out.setOutAt(row, at, 4 + k, _rMn > k ? _rMv[k] : 0.0);
      }
      at++;
    }
    return at;
  }

  /// Mixes cell [c] into the result fields.
  void _mix(int c) {
    var n = 0;
    for (var e = _cHead[c]; e >= 0; e = _enext[e]) {
      if (n == _idx.length) {
        // alloc: a cell with more entries than any before
        _idx = Int32List(n * 2)..setAll(0, _idx);
        _sorted = Int32List(n * 2);
      }
      _idx[n++] = e;
    }
    final kind = _cKind[c];
    if (kind == kindLocation) {
      _mixLocation(n);
    } else if (kind == kindStepped || kind == kindHandle) {
      _mixStepped(n, kind == kindHandle);
    } else {
      _mixNumbers(n);
    }
  }

  void _none(double additiveMix) {
    _rMain = false;
    _rAdd = false;
    _rMn = 0;
    _rAn = 0;
    _rCov = 0;
    _rAm = additiveMix;
  }

  /// The live entries of the cell by priority, highest first, ties in their
  /// order. Returns their count.
  int _sortLive(int n) {
    var ns = 0;
    for (var k = 0; k < n; k++) {
      final e = _idx[k];
      if (!(_ew[e] >= 1e-5)) continue;
      var i = ns++;
      while (i > 0 && _epri[_sorted[i - 1]] < _epri[e]) {
        _sorted[i] = _sorted[i - 1];
        i--;
      }
      _sorted[i] = e;
    }
    return ns;
  }

  /// `mixParts` with `FloatOps` per channel.
  void _mixNumbers(int n) {
    if (n == 1 && _ew[_idx[0]] >= 1e-5) {
      final e = _idx[0], w = _ew[e], ch = _en[e] < 0 ? 0 : _en[e];
      final mask = math.min(1.0, 1 - (1 - _eam[e]) * _emw[e]);
      if (_eadd[e] != 0) {
        _rMain = false;
        _rMn = 0;
        _rCov = 0.0;
        _rAdd = true;
        for (var k = 0; k < ch; k++) {
          _rAv[k] = 0.0 + _ev[4 * e + k] * (w * 1.0);
        }
        _rAn = ch;
        _rAm = 1.0 * mask;
        return;
      }
      final sum = 0.0 + w;
      final wc = math.min(1.0, math.max(0.0, w));
      final coverage = 0.0 + 1.0 * wc;
      final w1 = w / sum, w2 = (1.0 * wc) / coverage;
      _rMain = true;
      for (var k = 0; k < ch; k++) {
        _rMv[k] = 0.0 + (0.0 + _ev[4 * e + k] * w1) * w2;
      }
      _rMn = ch;
      _rCov = coverage;
      _rAdd = false;
      _rAn = 0;
      _rAm = 1.0 * mask;
      return;
    }
    final ns = _sortLive(n);
    var shown = 0;
    var maxW = 0.0;
    for (var start = 0, end = 0; start < ns; start = end) {
      final p = _epri[_sorted[start]];
      end = start + 1;
      while (end < ns && _epri[_sorted[end]] == p) {
        end++;
      }
      var count = 0, only = -1, len = 0;
      var sum = 0.0, top = 0.0;
      for (var i = start; i < end; i++) {
        final e = _sorted[i];
        if (_eadd[e] != 0) continue;
        count++;
        only = e;
        sum = sum + _ew[e];
        top = math.max(top, _ew[e]);
        final ch = _en[e] < 0 ? 0 : _en[e];
        if (ch > len) len = ch;
      }
      if (count == 0) continue;
      final w = math.min(1.0, top);
      if (shown == _shownW.length) _growShown();
      _shownW[shown] = w;
      final o = 4 * shown;
      if (count == 1) {
        final x = _ew[only] / sum, ch = _en[only] < 0 ? 0 : _en[only];
        for (var k = 0; k < ch; k++) {
          _shownV[o + k] = 0.0 + _ev[4 * only + k] * x;
        }
        _shownN[shown] = ch;
      } else {
        for (var k = 0; k < len; k++) {
          var acc = 0.0;
          for (var i = start; i < end; i++) {
            final e = _sorted[i];
            if (_eadd[e] != 0 || _en[e] <= k) continue;
            acc = acc + _ev[4 * e + k] * (_ew[e] / sum);
          }
          _shownV[o + k] = acc;
        }
        _shownN[shown] = len;
      }
      shown++;
      maxW = math.max(maxW, w);
      if (maxW > 0.99999) break;
    }
    _rMain = shown != 0;
    if (shown != 0) {
      final last = shown - 1;
      var len = _shownN[last];
      for (var k = 0; k < len; k++) {
        _rMv[k] = 0.0 + _shownV[4 * last + k] * 1.0;
      }
      for (var s = shown - 2; s >= 0; s--) {
        final a = _shownW[s] / math.max(maxW, 1e-6);
        final lb = _shownN[s], l = len > lb ? len : lb;
        for (var k = 0; k < l; k++) {
          var v = 0.0;
          if (k < len) v = v + _rMv[k] * (1 - a);
          if (k < lb) v = v + _shownV[4 * s + k] * a;
          _tmp[k] = v;
        }
        for (var k = 0; k < l; k++) {
          _rMv[k] = _tmp[k];
        }
        len = l;
      }
      _rMn = len;
    } else {
      _rMn = 0;
    }
    _rCov = maxW;
    var accN = 0;
    var any = false;
    var remA = 1.0, mask = 1.0;
    for (var i = 0; i < ns; i++) {
      final e = _sorted[i];
      if (i > 0 && _epri[_sorted[i - 1]] != _epri[e]) {
        remA *= mask;
        mask = 1.0;
      }
      if (_eadd[e] != 0) {
        final ch = _en[e] < 0 ? 0 : _en[e], l = accN > ch ? accN : ch;
        final s = _ew[e] * remA;
        for (var k = 0; k < l; k++) {
          _acc[k] =
              (k < accN ? _acc[k] : 0.0) + (k < ch ? _ev[4 * e + k] * s : 0.0);
        }
        accN = l;
        any = true;
      }
      mask = math.min(mask, 1 - (1 - _eam[e]) * _emw[e]);
    }
    if (ns > 0) remA *= mask;
    _rAdd = any;
    for (var k = 0; k < accN; k++) {
      _rAv[k] = _acc[k];
    }
    _rAn = accN;
    _rAm = remA;
  }

  // alloc: a cell with more priority groups than any before
  void _growShown() {
    final n = _shownW.length * 2;
    _shownV = Float64List(4 * n)..setAll(0, _shownV);
    _shownW = Float64List(n)..setAll(0, _shownW);
    _shownN = Int32List(n)..setAll(0, _shownN);
    _shownRef = Int32List(n)..setAll(0, _shownRef);
  }

  /// The String and Handle mixers. Per priority group the last kept entry
  /// counts at the group's largest weight. A group above 0.99999 stops the walk.
  /// The pick is the highest group whose weight is at least half the
  /// largest, else the lowest group walked. With [top] the highest group
  /// wins at any weight.
  void _mixStepped(int n, bool top) {
    final ns = _sortLive(n);
    var groups = 0;
    var value = 0;
    var weight = 0.0;
    var has = false;
    var priority = 0, first = true;
    for (var i = 0; i < ns; i++) {
      final e = _sorted[i];
      if (first || _epri[e] != priority) {
        first = false;
        if (has) {
          if (groups == _shownW.length) _growShown();
          _shownRef[groups] = value;
          _shownW[groups] = weight;
          groups++;
        }
        has = false;
        weight = 0;
        if (groups > 0 && _shownW[groups - 1] > 0.99999) break;
        priority = _epri[e];
      }
      if (_eadd[e] != 0) continue;
      value = _eref[e];
      weight = math.max(weight, _ew[e]);
      has = true;
    }
    if (groups == 0 || _shownW[groups - 1] <= 0.99999) {
      if (has) {
        if (groups == _shownW.length) _growShown();
        _shownRef[groups] = value;
        _shownW[groups] = weight;
        groups++;
      }
    }
    var maxW = 0.0;
    for (var k = 0; k < groups; k++) {
      maxW = math.max(maxW, _shownW[k]);
    }
    if (groups == 0 || maxW <= 0) {
      _none(1);
      return;
    }
    var pick = _shownRef[groups - 1];
    for (var k = groups - 2; k >= 0; k--) {
      if (top || _shownW[k] / math.max(maxW, 1e-6) >= 0.5) {
        pick = _shownRef[k];
      }
    }
    _rMain = true;
    _rMn = -1;
    _rRef = pick;
    _rCov = maxW;
    _rAdd = false;
    _rAn = 0;
    _rAm = 1;
  }

  /// The Location Info mixer. It groups the live entries by priority from
  /// the lowest up. A group's value is its last entry's at the group's largest
  /// weight. Its masks end the walk once a full group leaves under 1e-5 of
  /// the additive. The result is the last full group walked, else the last
  /// group walked.
  void _mixLocation(int n) {
    var ns = 0;
    for (var k = 0; k < n; k++) {
      final e = _idx[k];
      if (!(_ew[e] >= 1e-5) || _eadd[e] != 0) continue;
      var i = ns++;
      while (i > 0 && _epri[_sorted[i - 1]] > _epri[e]) {
        _sorted[i] = _sorted[i - 1];
        i--;
      }
      _sorted[i] = e;
    }
    if (ns == 0) {
      _none(1);
      return;
    }
    var value = 0, full = 0;
    var hasFull = false;
    var weight = 0.0, maxW = 0.0, remA = 1.0;
    for (var start = 0, end = 0; start < ns; start = end) {
      final p = _epri[_sorted[start]];
      end = start;
      var w = 0.0, mask = 1.0;
      var v = 0;
      while (end < ns && _epri[_sorted[end]] == p) {
        final e = _sorted[end++];
        w = math.max(w, _ew[e]);
        mask = math.min(mask, 1 - (1 - _eam[e]) * _emw[e]);
        v = _eref[e];
      }
      value = v;
      weight = math.min(1.0, w);
      if (weight > 0.99999) {
        full = v;
        hasFull = true;
      }
      maxW = math.max(maxW, weight);
      remA *= mask;
      if (weight > 0.99999 && remA < 1e-5) break;
    }
    _rMain = true;
    _rMn = -1;
    _rRef = hasFull ? full : value;
    _rCov = maxW;
    _rAdd = false;
    _rAn = 0;
    _rAm = remA;
  }
}
