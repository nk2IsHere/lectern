/// The pad library's entry point (native/, a Rust `cdylib` the package's
/// build hook builds with cargo).
@ffi.DefaultAsset('package:mcsm_pad/src/native.dart')
library;

import 'dart:ffi' as ffi;

/// `PadReading` (native/src/lib.rs), returned by value.
final class NativePadReading extends ffi.Struct {
  @ffi.Uint8()
  external int connected;
  @ffi.Uint8()
  external int xbox;
  @ffi.Uint8()
  external int unavailable;
  @ffi.Uint8()
  external int reserved;
  @ffi.Uint32()
  external int buttons;
  @ffi.Float()
  external double leftX;
  @ffi.Float()
  external double leftY;
  @ffi.Float()
  external double rightX;
  @ffi.Float()
  external double rightY;
  @ffi.Float()
  external double leftTrigger;
  @ffi.Float()
  external double rightTrigger;
  @ffi.Array(64)
  external ffi.Array<ffi.Uint8> name;
}

@ffi.Native<NativePadReading Function()>(symbol: 'mcsm_pad_read')
external NativePadReading padRead();
