import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// Bytes outside of the heap. Another isolate of the mod can fill them and give
/// their address, and Lectern takes them in one copy.
abstract final class NativeBytes {
  static final _addresses = Expando<int>();

  // alloc-cold: once per use
  /// Makes [length] bytes and returns their address. They belong to [at].
  static int make(int length) => malloc<Uint8>(length).address;

  // alloc-cold: once per use
  /// The [length] bytes at [address] that [make] gave. They are freed with the
  /// last use of the list.
  static Uint8List at(int address, int length) {
    final bytes = Pointer<Uint8>.fromAddress(address)
        .asTypedList(length, finalizer: malloc.nativeFree);
    _addresses[bytes] = address;
    return bytes;
  }

  // alloc-cold: once per use
  /// The [length] bytes from [from] on in [bytes], a list of [at], as a list with
  /// an address of its own.
  static Uint8List part(Uint8List bytes, int from, int length) {
    final address = _addresses[bytes]! + from;
    final own = Pointer<Uint8>.fromAddress(address).asTypedList(length);
    _addresses[own] = address;
    _wholes[own] = bytes;
    return own;
  }

  /// Keeps a list alive for as long as a part of it.
  static final _wholes = Expando<Uint8List>();

  /// The address of a list of [at] or [part], or null for another one.
  static int? addressOf(Uint8List bytes) => _addresses[bytes];
}
