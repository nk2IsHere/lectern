@ffi.DefaultAsset('package:mcsm_audio_out/src/decode/native.dart')
library;

import 'dart:ffi' as ffi;

typedef _Decode =
    ffi.Int64 Function(
      ffi.Pointer<ffi.Uint8>,
      ffi.Int64,
      ffi.Pointer<ffi.Pointer<ffi.Float>>,
      ffi.Pointer<ffi.Int32>,
      ffi.Pointer<ffi.Int32>,
    );

@ffi.Native<_Decode>(symbol: 'mcsm_mp3_decode')
external int mp3Decode(
  ffi.Pointer<ffi.Uint8> data,
  int len,
  ffi.Pointer<ffi.Pointer<ffi.Float>> out,
  ffi.Pointer<ffi.Int32> channels,
  ffi.Pointer<ffi.Int32> rate,
);

@ffi.Native<_Decode>(symbol: 'mcsm_ogg_decode')
external int oggDecode(
  ffi.Pointer<ffi.Uint8> data,
  int len,
  ffi.Pointer<ffi.Pointer<ffi.Float>> out,
  ffi.Pointer<ffi.Int32> channels,
  ffi.Pointer<ffi.Int32> rate,
);

@ffi.Native<ffi.Void Function(ffi.Pointer<ffi.Void>)>(symbol: 'mcsm_audio_free')
external void audioFree(ffi.Pointer<ffi.Void> p);
