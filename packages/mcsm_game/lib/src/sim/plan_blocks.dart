// The plan codec's frame-role bytes outside the Dart heap (PlanBlockStore):
// the build isolate writes them, the UI isolate reads them in place, and
// they are freed once the UI has run every plan that could name them.
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart' show malloc;
import 'package:prismarine_frame/prismarine_frame.dart' show PlanBlockStore;

/// [PlanBlockStore] on malloc. Addresses are kept in typed lists (a list or
/// set of ints would box each address: they don't fit a small integer).
final class NativePlanBlocks implements PlanBlockStore {
  NativePlanBlocks({bool? poison})
    : poison = poison ?? Platform.environment['MCSM_ARENA_POISON'] != null;

  /// Debug: a block is filled with 0xff before it is freed, so a read of a
  /// released block shows (captures, fingerprints).
  final bool poison;

  /// The blocks not freed yet, their addresses and sizes in a table of open
  /// addressing. An empty place holds 0.
  var _keys = Int64List(512), _sizes = Int64List(512);
  int _nLive = 0;

  /// Blocks dropped, waiting for the reader's release: address, message.
  var _dropped = Int64List(256), _droppedAt = Int64List(256);
  int _nDropped = 0;

  /// Blocks held now (tests, profiles).
  int get liveBlocks => _nLive;

  @override
  int put(Uint8List b) {
    final p = malloc<Uint8>(b.length);
    p.asTypedList(b.length).setAll(0, b);
    // A table at most half full ends each probe soon at an empty place.
    if ((_nLive + 1) * 2 > _keys.length) _grow();
    _insert(p.address, b.length);
    _nLive++;
    return p.address;
  }

  /// The first place of [address] in a table of [n] places.
  static int _home(int address, int n) =>
      ((address >> 4) * 0x2545F4914F6CDD1D >>> 20) & (n - 1);

  void _insert(int address, int size) {
    final keys = _keys, mask = keys.length - 1;
    var i = _home(address, keys.length);
    while (keys[i] != 0) {
      i = (i + 1) & mask;
    }
    keys[i] = address;
    _sizes[i] = size;
  }

  // alloc: the table doubled when half full
  void _grow() {
    final keys = _keys, sizes = _sizes;
    _keys = Int64List(keys.length * 2);
    _sizes = Int64List(keys.length * 2);
    for (var i = 0; i < keys.length; i++) {
      if (keys[i] != 0) _insert(keys[i], sizes[i]);
    }
  }

  @override
  void drop(int address, int message) {
    if (_nDropped == _dropped.length) {
      _dropped = Int64List(_nDropped * 2)..setAll(0, _dropped);
      _droppedAt = Int64List(_nDropped * 2)..setAll(0, _droppedAt);
    }
    _dropped[_nDropped] = address;
    _droppedAt[_nDropped++] = message;
  }

  @override
  void release(int message) {
    var kept = 0;
    for (var i = 0; i < _nDropped; i++) {
      if (_droppedAt[i] <= message) {
        _free(_dropped[i]);
      } else {
        _dropped[kept] = _dropped[i];
        _droppedAt[kept++] = _droppedAt[i];
      }
    }
    _nDropped = kept;
  }

  void _free(int address) {
    final keys = _keys, mask = keys.length - 1;
    var i = _home(address, keys.length);
    while (keys[i] != address) {
      if (keys[i] == 0) {
        throw StateError('plan block $address freed twice or never put');
      }
      i = (i + 1) & mask;
    }
    final p = Pointer<Uint8>.fromAddress(address);
    if (poison) p.asTypedList(_sizes[i]).fillRange(0, _sizes[i], 0xff);
    malloc.free(p);
    _nLive--;
    // The places after it up to an empty one move back where their probe
    // passes the freed place. Every probe then still finds its block.
    var hole = i;
    for (var j = (i + 1) & mask; keys[j] != 0; j = (j + 1) & mask) {
      final home = _home(keys[j], keys.length);
      if ((j - home) & mask >= (j - hole) & mask) {
        keys[hole] = keys[j];
        _sizes[hole] = _sizes[j];
        hole = j;
      }
    }
    keys[hole] = 0;
  }

  /// Frees every block (the writer is done and the reader holds none).
  void dispose() {
    final keys = _keys;
    for (var i = 0; i < keys.length; i++) {
      if (keys[i] != 0) malloc.free(Pointer<Uint8>.fromAddress(keys[i]));
    }
    keys.fillRange(0, keys.length, 0);
    _nLive = _nDropped = 0;
  }
}
