/// The native mixer's entry points (native/mixer, a Rust `cdylib` the
/// package's build hook builds with cargo).
@ffi.DefaultAsset('package:mcsm_audio_out/src/mixer/native.dart')
library;

import 'dart:ffi' as ffi;

final class NativeMixer extends ffi.Opaque {}

@ffi.Native<
  ffi.Pointer<NativeMixer> Function(
    ffi.Pointer<ffi.Uint8>,
    ffi.Int64,
    ffi.Int64,
    ffi.Int32,
  )
>(symbol: 'mcsm_mix_create')
external ffi.Pointer<NativeMixer> mixCreate(
  ffi.Pointer<ffi.Uint8> blob,
  int len,
  int seed,
  int streaming,
);

@ffi.Native<ffi.Void Function(ffi.Pointer<NativeMixer>)>(
  symbol: 'mcsm_mix_destroy',
)
external void mixDestroy(ffi.Pointer<NativeMixer> e);

@ffi.Native<
  ffi.Int32 Function(
    ffi.Pointer<NativeMixer>,
    ffi.Int32,
    ffi.Int32,
    ffi.Int64,
    ffi.Double,
    ffi.Double,
    ffi.Int32,
    ffi.Double,
    ffi.Int32,
    ffi.Pointer<ffi.Char>,
    ffi.Pointer<ffi.Char>,
  )
>(symbol: 'mcsm_mix_post')
external int mixPost(
  ffi.Pointer<NativeMixer> e,
  int op,
  int id,
  int at,
  double value,
  double seek,
  int hasResync,
  double resync,
  int flag,
  ffi.Pointer<ffi.Char> name,
  ffi.Pointer<ffi.Char> voice,
);

@ffi.Native<ffi.Void Function(ffi.Pointer<NativeMixer>)>(
  symbol: 'mcsm_mix_scene',
)
external void mixScene(ffi.Pointer<NativeMixer> e);

@ffi.Native<
  ffi.Void Function(ffi.Pointer<NativeMixer>, ffi.Pointer<ffi.Float>, ffi.Int64)
>(symbol: 'mcsm_mix_render')
external void mixRender(
  ffi.Pointer<NativeMixer> e,
  ffi.Pointer<ffi.Float> out,
  int frames,
);

@ffi.Native<ffi.Int64 Function(ffi.Pointer<NativeMixer>)>(
  symbol: 'mcsm_mix_position',
  isLeaf: true,
)
external int mixPosition(ffi.Pointer<NativeMixer> e);

@ffi.Native<
  ffi.Int32 Function(
    ffi.Pointer<NativeMixer>,
    ffi.Pointer<ffi.Uint8>,
    ffi.Int32,
  )
>(symbol: 'mcsm_mix_problem')
external int mixProblem(
  ffi.Pointer<NativeMixer> e,
  ffi.Pointer<ffi.Uint8> out,
  int cap,
);

@ffi.Native<ffi.Int32 Function(ffi.Pointer<NativeMixer>)>(
  symbol: 'mcsm_mix_start',
)
external int mixStart(ffi.Pointer<NativeMixer> e);

@ffi.Native<ffi.Int64 Function(ffi.Pointer<NativeMixer>)>(
  symbol: 'mcsm_mix_consumed',
  isLeaf: true,
)
external int mixConsumed(ffi.Pointer<NativeMixer> e);

@ffi.Native<ffi.Void Function(ffi.Pointer<NativeMixer>, ffi.Int32)>(
  symbol: 'mcsm_mix_set_paused',
  isLeaf: true,
)
external void mixSetPaused(ffi.Pointer<NativeMixer> e, int paused);

@ffi.Native<ffi.Void Function(ffi.Pointer<NativeMixer>, ffi.Int32)>(
  symbol: 'mcsm_mix_set_muted',
  isLeaf: true,
)
external void mixSetMuted(ffi.Pointer<NativeMixer> e, int muted);

@ffi.Native<
  ffi.Int32 Function(
    ffi.Pointer<NativeMixer>,
    ffi.Pointer<ffi.Int64>,
    ffi.Int32,
  )
>(symbol: 'mcsm_mix_stats')
external int mixStats(
  ffi.Pointer<NativeMixer> e,
  ffi.Pointer<ffi.Int64> out,
  int max,
);

@ffi.Native<ffi.Int64 Function(ffi.Pointer<NativeMixer>)>(
  symbol: 'mcsm_mix_missing',
)
external int mixMissing(ffi.Pointer<NativeMixer> e);

@ffi.Native<ffi.Int32 Function(ffi.Pointer<NativeMixer>, ffi.Int64)>(
  symbol: 'mcsm_mix_set_position',
)
external int mixSetPosition(ffi.Pointer<NativeMixer> e, int frames);

/// The Dart mixer's output ring into the device (native/mixer/src/push.rs).
final class NativePushStream extends ffi.Opaque {}

@ffi.Native<ffi.Pointer<NativePushStream> Function(ffi.Pointer<ffi.Int32>)>(
  symbol: 'mcsm_push_start',
)
external ffi.Pointer<NativePushStream> pushStart(ffi.Pointer<ffi.Int32> err);

@ffi.Native<ffi.Void Function(ffi.Pointer<NativePushStream>)>(
  symbol: 'mcsm_push_destroy',
)
external void pushDestroy(ffi.Pointer<NativePushStream> s);

@ffi.Native<
  ffi.Int64 Function(
    ffi.Pointer<NativePushStream>,
    ffi.Pointer<ffi.Float>,
    ffi.Int64,
  )
>(symbol: 'mcsm_push_pcm', isLeaf: true)
external int pushPcm(
  ffi.Pointer<NativePushStream> s,
  ffi.Pointer<ffi.Float> pcm,
  int frames,
);

@ffi.Native<ffi.Int64 Function(ffi.Pointer<NativePushStream>)>(
  symbol: 'mcsm_push_consumed',
  isLeaf: true,
)
external int pushConsumed(ffi.Pointer<NativePushStream> s);

@ffi.Native<ffi.Void Function(ffi.Pointer<NativePushStream>, ffi.Int32)>(
  symbol: 'mcsm_push_set_paused',
  isLeaf: true,
)
external void pushSetPaused(ffi.Pointer<NativePushStream> s, int paused);

@ffi.Native<ffi.Void Function(ffi.Pointer<NativePushStream>, ffi.Int32)>(
  symbol: 'mcsm_push_set_muted',
  isLeaf: true,
)
external void pushSetMuted(ffi.Pointer<NativePushStream> s, int muted);

@ffi.Native<ffi.Int64 Function(ffi.Pointer<NativePushStream>)>(
  symbol: 'mcsm_push_underruns',
  isLeaf: true,
)
external int pushUnderruns(ffi.Pointer<NativePushStream> s);
