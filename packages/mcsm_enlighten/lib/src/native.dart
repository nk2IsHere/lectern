/// The Enlighten library's C ABI (native/src/ffi.rs, a Rust `cdylib` the
/// package's build hook builds with cargo).
@ffi.DefaultAsset('package:mcsm_enlighten/src/native.dart')
library;

import 'dart:ffi' as ffi;

/// `EnlLight` (native/src/ffi.rs).
final class NativeEnlLight extends ffi.Struct {
  @ffi.Uint32()
  external int kind;
  @ffi.Uint32()
  external int shadowed;
  @ffi.Array(3)
  external ffi.Array<ffi.Float> posOrDir;
  @ffi.Array(4)
  external ffi.Array<ffi.Float> colour;
  @ffi.Float()
  external double r0;
  @ffi.Float()
  external double radius;
  @ffi.Float()
  external double falloffExponent;
  @ffi.Array(3)
  external ffi.Array<ffi.Float> spotDir;
  @ffi.Float()
  external double outer;
  @ffi.Float()
  external double inner;
}

@ffi.Native<
  ffi.Pointer<ffi.Void> Function(
    ffi.Pointer<ffi.Uint8>,
    ffi.Size,
    ffi.Pointer<ffi.Uint8>,
    ffi.Uint32,
  )
>(symbol: 'mcsm_enl_scene_new')
external ffi.Pointer<ffi.Void> sceneNew(
  ffi.Pointer<ffi.Uint8> enl,
  int len,
  ffi.Pointer<ffi.Uint8> dirs,
  int threads,
);

@ffi.Native<ffi.Void Function(ffi.Pointer<ffi.Void>)>(
  symbol: 'mcsm_enl_scene_free',
)
external void sceneFree(ffi.Pointer<ffi.Void> s);

@ffi.Native<ffi.Uint32 Function(ffi.Pointer<ffi.Void>)>(
  symbol: 'mcsm_enl_system_count',
)
external int systemCount(ffi.Pointer<ffi.Void> s);

@ffi.Native<
  ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Uint32, ffi.Pointer<ffi.Uint32>)
>(symbol: 'mcsm_enl_system_info')
external void systemInfo(
  ffi.Pointer<ffi.Void> s,
  int i,
  ffi.Pointer<ffi.Uint32> out,
);

@ffi.Native<
  ffi.Void Function(
    ffi.Pointer<ffi.Void>,
    ffi.Uint32,
    ffi.Pointer<NativeEnlLight>,
    ffi.Uint32,
  )
>(symbol: 'mcsm_enl_set_lights')
external void setLights(
  ffi.Pointer<ffi.Void> s,
  int i,
  ffi.Pointer<NativeEnlLight> lights,
  int n,
);

@ffi.Native<
  ffi.Void Function(
    ffi.Pointer<ffi.Void>,
    ffi.Uint32,
    ffi.Pointer<ffi.Uint8>,
    ffi.Pointer<ffi.Uint8>,
  )
>(symbol: 'mcsm_enl_set_materials')
external void setMaterials(
  ffi.Pointer<ffi.Void> s,
  int i,
  ffi.Pointer<ffi.Uint8> albedo,
  ffi.Pointer<ffi.Uint8> emissive,
);

@ffi.Native<ffi.Void Function(ffi.Pointer<ffi.Void>)>(symbol: 'mcsm_enl_frame')
external void frame(ffi.Pointer<ffi.Void> s);

@ffi.Native<ffi.Pointer<ffi.Uint8> Function(ffi.Pointer<ffi.Void>, ffi.Uint32)>(
  symbol: 'mcsm_enl_output',
)
external ffi.Pointer<ffi.Uint8> output(ffi.Pointer<ffi.Void> s, int i);

@ffi.Native<
  ffi.Bool Function(ffi.Pointer<ffi.Uint8>, ffi.Size, ffi.Pointer<ffi.Uint8>)
>(symbol: 'mcsm_enl_dir_table_from_exe')
external bool dirTableFromExe(
  ffi.Pointer<ffi.Uint8> exe,
  int len,
  ffi.Pointer<ffi.Uint8> out,
);
