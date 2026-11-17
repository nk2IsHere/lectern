// The plan codec's frame-role bytes and large blocks outside the Dart heap
// (PlanBlockStore): the build isolate writes them and the UI isolate reads
// them in place. A role's block is freed once the UI has run every plan that
// could name it; a large block belongs to the UI's view of it.
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart' show malloc;
import 'package:mcsm_look/mcsm_look.dart' show PlanBlockStore;

/// [PlanBlockStore] on malloc. Addresses are kept in typed lists (a list or
/// set of ints would box each address: they don't fit a small integer).
final class NativePlanBlocks implements PlanBlockStore {
  NativePlanBlocks({bool? poison})
    : poison = poison ?? Platform.environment['MCSM_ARENA_POISON'] != null;

  /// Debug: a block is filled with 0xff before it is freed, so a read of a
  /// released block shows (captures, fingerprints).
  final bool poison;

  /// Blocks not freed yet, and their sizes (for [dispose] and [poison]).
  var _live = Int64List(256), _liveSize = Int64List(256);
  int _nLive = 0;

  /// Blocks dropped, waiting for the reader's release: address, message.
  var _dropped = Int64List(256), _droppedAt = Int64List(256);
  int _nDropped = 0;

  /// Blocks held now (tests, profiles).
  int get liveBlocks => _nLive;

  @override
  int put(Uint8List b) {
    final address = putOwned(b);
    if (_nLive == _live.length) {
      _live = Int64List(_nLive * 2)..setAll(0, _live);
      _liveSize = Int64List(_nLive * 2)..setAll(0, _liveSize);
    }
    _live[_nLive] = address;
    _liveSize[_nLive++] = b.length;
    return address;
  }

  @override
  int putOwned(Uint8List b) {
    final p = malloc<Uint8>(b.length);
    p.asTypedList(b.length).setAll(0, b);
    return p.address;
  }

  @override
  int get nativeFree => _nativeFree;

  // alloc: once per process, the allocator's free for the reader's views.
  static final _nativeFree = malloc.nativeFree.address;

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
    for (var i = 0; i < _nLive; i++) {
      if (_live[i] != address) continue;
      final p = Pointer<Uint8>.fromAddress(address);
      if (poison) p.asTypedList(_liveSize[i]).fillRange(0, _liveSize[i], 0xff);
      malloc.free(p);
      _nLive--;
      _live[i] = _live[_nLive];
      _liveSize[i] = _liveSize[_nLive];
      return;
    }
    throw StateError('plan block $address freed twice or never put');
  }

  /// Frees every block (the writer is done and the reader holds none).
  void dispose() {
    for (var i = 0; i < _nLive; i++) {
      malloc.free(Pointer<Uint8>.fromAddress(_live[i]));
    }
    _nLive = _nDropped = 0;
  }
}
