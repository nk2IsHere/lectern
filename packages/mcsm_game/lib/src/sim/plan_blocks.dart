// The plan codec's frame-role bytes outside the Dart heap (PlanBlockStore):
// the build isolate writes them, the UI isolate reads them in place, and
// they are freed once the UI has run every plan that could name them.
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart' show malloc;
import 'package:mcsm_particles/minecraft2.dart' show VertexBlocks;
import 'package:prismarine_frame/prismarine_frame.dart' show PlanBlockStore;

/// [PlanBlockStore] on malloc. Addresses are kept in typed lists (a list or
/// set of ints would box each address: they don't fit a small integer).
///
/// A fill writes its vertices into a block that it [reserve]s. The block
/// is the fill's until [put] takes it with its bytes in place.
final class NativePlanBlocks implements PlanBlockStore, VertexBlocks {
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

  /// The blocks reserved and not taken yet: their views and addresses.
  // alloc: once per store
  final _reserved = <Uint8List>[];
  var _reservedAt = Int64List(64);

  /// Blocks held now (tests, profiles).
  int get liveBlocks => _nLive;

  /// Blocks reserved and not taken yet (tests).
  int get reservedBlocks => _reserved.length;

  @override
  Uint8List reserve(int length) {
    // alloc: a block per reserve, as put's
    final p = malloc<Uint8>(length);
    // alloc: a view per reserved block, as put's copy made one
    final view = p.asTypedList(length);
    if (_reserved.length == _reservedAt.length) {
      // alloc: the addresses doubled when full
      _reservedAt = Int64List(2 * _reservedAt.length)..setAll(0, _reservedAt);
    }
    // alloc: the reserved block's address, as put's
    _reservedAt[_reserved.length] = p.address;
    _reserved.add(view);
    return view;
  }

  @override
  int addressOf(Uint8List block) {
    final i = _reservedIndex(block);
    if (i < 0) throw StateError('the block is not reserved');
    return _reservedAt[i];
  }

  @override
  Uint8List trim(Uint8List block, int length) {
    final i = _reservedIndex(block);
    if (i < 0 || length > block.length) {
      throw StateError('the block is not reserved or is shorter');
    }
    // alloc: a view of each trimmed block
    final view = Pointer<Uint8>.fromAddress(_reservedAt[i]).asTypedList(length);
    _reserved[i] = view;
    return view;
  }

  @override
  void unreserve(Uint8List block) {
    final i = _reservedIndex(block);
    if (i < 0) return;
    // alloc: a pointer per block let go, as _free's
    malloc.free(Pointer<Uint8>.fromAddress(_reservedAt[i]));
    _unlist(i);
  }

  /// The place of [b] in [_reserved], -1 for a block not reserved.
  int _reservedIndex(Uint8List b) {
    final r = _reserved;
    for (var i = r.length - 1; i >= 0; i--) {
      if (identical(r[i], b)) return i;
    }
    return -1;
  }

  void _unlist(int i) {
    final last = _reserved.length - 1;
    _reserved[i] = _reserved[last];
    _reservedAt[i] = _reservedAt[last];
    _reserved.removeLast();
  }

  @override
  int put(Uint8List b) {
    if (_reserved.isNotEmpty) {
      final i = _reservedIndex(b);
      if (i >= 0) {
        final address = _reservedAt[i];
        _unlist(i);
        _hold(address, b.length);
        return address;
      }
    }
    final p = malloc<Uint8>(b.length);
    p.asTypedList(b.length).setAll(0, b);
    _hold(p.address, b.length);
    return p.address;
  }

  void _hold(int address, int size) {
    // A table at most half full ends each probe soon at an empty place.
    if ((_nLive + 1) * 2 > _keys.length) _grow();
    _insert(address, size);
    _nLive++;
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
    for (var i = 0; i < _reserved.length; i++) {
      malloc.free(Pointer<Uint8>.fromAddress(_reservedAt[i]));
    }
    _reserved.clear();
    final keys = _keys;
    for (var i = 0; i < keys.length; i++) {
      if (keys[i] != 0) malloc.free(Pointer<Uint8>.fromAddress(keys[i]));
    }
    keys.fillRange(0, keys.length, 0);
    _nLive = _nDropped = 0;
  }
}
