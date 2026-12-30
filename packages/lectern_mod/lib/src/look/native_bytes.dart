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

  /// The address of a list of [at], or null for another one.
  static int? addressOf(Uint8List bytes) => _addresses[bytes];
}
