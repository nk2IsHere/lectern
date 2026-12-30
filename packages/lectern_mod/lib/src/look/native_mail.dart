import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'native_bytes.dart';

/// A place in plain memory where one isolate leaves a result for another one,
/// which looks for it. The two can belong to different programs of the process.
/// A part of a mod has no event loop, thus it cannot wait for a message.
final class NativeMail {
  // alloc-cold: once per use
  NativeMail() : _box = calloc<Int64>();

  /// The mail whose [address] the other side gave.
  NativeMail.at(int address) : _box = Pointer.fromAddress(address);
  final Pointer<Int64> _box;

  int get address => _box.address;

  /// Whether the result is there.
  bool get isFull => _box.value != 0;

  static const _headBytes = 16;
  static const _whole = 0, _nothing = 1, _failed = 2;

  // alloc-cold: once per use
  /// Leaves [parts] one behind the other as the result.
  void give(List<TypedData> parts) => _give(_whole, parts);

  /// Leaves that there is no result.
  void giveNothing() => _give(_nothing, const []);

  // alloc-cold: once per use
  /// Leaves the reason why there is none.
  void fail(Object reason) => _give(_failed, [utf8.encode('$reason')]);

  // alloc-cold: once per use
  void _give(int kind, List<TypedData> parts) {
    final length = parts.fold(0, (n, p) => n + p.lengthInBytes);
    final address = NativeBytes.make(_headBytes + length);
    Pointer<Int64>.fromAddress(address)
      ..[0] = kind
      ..[1] = length;
    final to = Pointer<Uint8>.fromAddress(address + _headBytes)
        .asTypedList(length);
    var at = 0;
    for (final p in parts) {
      to.setAll(at, Uint8List.sublistView(p));
      at += p.lengthInBytes;
    }
    // A call out of Dart keeps the writes before it ahead of the one after it
    // for the other thread.
    calloc.free(calloc<Int64>());
    _box.value = address;
  }

  // alloc-cold: once per use
  /// Takes the result once and frees the mail. Null when there is none. Throws a
  /// [StateError] with the reason of a failure.
  Uint8List? take() {
    final address = _box.value;
    calloc.free(_box);
    final head = Pointer<Int64>.fromAddress(address);
    final kind = head[0], length = head[1];
    final all = NativeBytes.at(address, _headBytes + length);
    final own = NativeBytes.part(all, _headBytes, length);
    return switch (kind) {
      _whole => own,
      _nothing => null,
      _ => throw StateError(utf8.decode(own)),
    };
  }
}
