/// The Enlighten library's C ABI (native/src/ffi.rs, a Rust `cdylib` the
/// package's build hook builds with cargo).
@ffi.DefaultAsset('package:mcsm_enlighten/src/native.dart')
library;

import 'dart:ffi' as ffi;

/// `EnlLight` (native/src/runtime.rs): 17 four-byte words, written through
/// typed views (lib/mcsm_enlighten.dart) so filling it allocates nothing.
const lightWords = 17;

@ffi.Native<
  ffi.Pointer<ffi.Void> Function(
    ffi.Pointer<ffi.Uint8>,
    ffi.Size,
    ffi.Pointer<ffi.Pointer<ffi.Uint8>>,
    ffi.Pointer<ffi.Size>,
    ffi.Size,
    ffi.Uint32,
  )
>(symbol: 'mcsm_enl_open_files')
external ffi.Pointer<ffi.Void> openFiles(
  ffi.Pointer<ffi.Uint8> names,
  int namesLength,
  ffi.Pointer<ffi.Pointer<ffi.Uint8>> data,
  ffi.Pointer<ffi.Size> lengths,
  int count,
  int threads,
);

@ffi.Native<ffi.Void Function(ffi.Pointer<ffi.Void>)>(symbol: 'mcsm_enl_free')
external void free(ffi.Pointer<ffi.Void> s);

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
  ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Uint32>, ffi.Uint32)
>(symbol: 'mcsm_enl_set_lights')
external void setLights(
  ffi.Pointer<ffi.Void> s,
  ffi.Pointer<ffi.Uint32> lights,
  int n,
);

@ffi.Native<
  ffi.Bool Function(
    ffi.Pointer<ffi.Void>,
    ffi.Uint32,
    ffi.Uint32,
    ffi.Pointer<ffi.Uint8>,
    ffi.Size,
  )
>(symbol: 'mcsm_enl_set_dust')
external bool setDust(
  ffi.Pointer<ffi.Void> s,
  int light,
  int system,
  ffi.Pointer<ffi.Uint8> bits,
  int len,
);

@ffi.Native<
  ffi.Void Function(
    ffi.Pointer<ffi.Void>,
    ffi.Uint32,
    ffi.Uint64,
    ffi.Uint64,
    ffi.Pointer<ffi.Float>,
  )
>(symbol: 'mcsm_enl_queue_material')
external void queueMaterial(
  ffi.Pointer<ffi.Void> s,
  int kind,
  int instance,
  int material,
  ffi.Pointer<ffi.Float> value,
);

@ffi.Native<
  ffi.Pointer<ffi.Uint8> Function(ffi.Pointer<ffi.Void>, ffi.Uint32, ffi.Uint32)
>(symbol: 'mcsm_enl_material_buffer')
external ffi.Pointer<ffi.Uint8> materialBuffer(
  ffi.Pointer<ffi.Void> s,
  int i,
  int which,
);

@ffi.Native<
  ffi.Pointer<ffi.Float> Function(
    ffi.Pointer<ffi.Void>,
    ffi.Uint32,
    ffi.Pointer<ffi.Uint32>,
  )
>(symbol: 'mcsm_enl_duster_points')
external ffi.Pointer<ffi.Float> dusterPoints(
  ffi.Pointer<ffi.Void> s,
  int i,
  ffi.Pointer<ffi.Uint32> count,
);

@ffi.Native<
  ffi.Pointer<ffi.Float> Function(
    ffi.Pointer<ffi.Void>,
    ffi.Uint32,
    ffi.Pointer<ffi.Uint32>,
  )
>(symbol: 'mcsm_enl_probe_output')
external ffi.Pointer<ffi.Float> probeOutput(
  ffi.Pointer<ffi.Void> s,
  int i,
  ffi.Pointer<ffi.Uint32> count,
);

@ffi.Native<
  ffi.Bool Function(ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Uint8>, ffi.Size)
>(symbol: 'mcsm_enl_probe_mesh')
external bool probeMesh(
  ffi.Pointer<ffi.Void> s,
  ffi.Pointer<ffi.Uint8> data,
  int length,
);

@ffi.Native<
  ffi.Bool Function(
    ffi.Pointer<ffi.Void>,
    ffi.Pointer<ffi.Uint8>,
    ffi.Pointer<ffi.Float>,
  )
>(symbol: 'mcsm_enl_probe_locate')
external bool probeLocate(
  ffi.Pointer<ffi.Void> s,
  ffi.Pointer<ffi.Uint8> lookup,
  ffi.Pointer<ffi.Float> point,
);

@ffi.Native<
  ffi.Void Function(
    ffi.Pointer<ffi.Void>,
    ffi.Uint32,
    ffi.Pointer<ffi.Uint8>,
    ffi.Pointer<ffi.Float>,
  )
>(symbol: 'mcsm_enl_probe_sh')
external void probeSh(
  ffi.Pointer<ffi.Void> s,
  int i,
  ffi.Pointer<ffi.Uint8> lookup,
  ffi.Pointer<ffi.Float> out,
);

@ffi.Native<ffi.Void Function(ffi.Pointer<ffi.Void>)>(symbol: 'mcsm_enl_begin')
external void begin(ffi.Pointer<ffi.Void> s);

@ffi.Native<ffi.Uint64 Function(ffi.Pointer<ffi.Void>)>(symbol: 'mcsm_enl_wait')
external int wait(ffi.Pointer<ffi.Void> s);

@ffi.Native<ffi.Uint64 Function(ffi.Pointer<ffi.Void>)>(
  symbol: 'mcsm_enl_last_frame_ns',
)
external int lastFrameNs(ffi.Pointer<ffi.Void> s);

@ffi.Native<ffi.Bool Function(ffi.Pointer<ffi.Void>, ffi.Uint32)>(
  symbol: 'mcsm_enl_output_same',
)
external bool outputSame(ffi.Pointer<ffi.Void> s, int i);

@ffi.Native<
  ffi.Pointer<ffi.Uint8> Function(ffi.Pointer<ffi.Void>, ffi.Uint32, ffi.Uint32)
>(symbol: 'mcsm_enl_output')
external ffi.Pointer<ffi.Uint8> output(
  ffi.Pointer<ffi.Void> s,
  int i,
  int which,
);

@ffi.Native<
  ffi.Size Function(ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Uint8>, ffi.Size)
>(symbol: 'mcsm_enl_state_save')
external int stateSave(
  ffi.Pointer<ffi.Void> s,
  ffi.Pointer<ffi.Uint8> out,
  int cap,
);

@ffi.Native<
  ffi.Bool Function(ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Uint8>, ffi.Size)
>(symbol: 'mcsm_enl_state_load')
external bool stateLoad(
  ffi.Pointer<ffi.Void> s,
  ffi.Pointer<ffi.Uint8> b,
  int len,
);
