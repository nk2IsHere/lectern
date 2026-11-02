// The package's one native library (native/mixer: the decoders, cache and
// streams live with the mixer, which reads the cache directly).
@ffi.DefaultAsset('package:mcsm_audio_out/src/mixer/native.dart')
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

// Streamed Ogg Vorbis (native/mixer/src/decode/stream.rs).
final class NativeStream extends ffi.Opaque {}

@ffi.Native<
  ffi.Pointer<NativeStream> Function(ffi.Pointer<ffi.Char>, ffi.Double)
>(symbol: 'mcsm_stream_open')
external ffi.Pointer<NativeStream> streamOpen(
  ffi.Pointer<ffi.Char> path,
  double headSeconds,
);

@ffi.Native<
  ffi.Void Function(
    ffi.Pointer<NativeStream>,
    ffi.Pointer<ffi.Int32>,
    ffi.Pointer<ffi.Int32>,
    ffi.Pointer<ffi.Int64>,
  )
>(symbol: 'mcsm_stream_info')
external void streamInfo(
  ffi.Pointer<NativeStream> s,
  ffi.Pointer<ffi.Int32> channels,
  ffi.Pointer<ffi.Int32> rate,
  ffi.Pointer<ffi.Int64> frames,
);

@ffi.Native<
  ffi.Int64 Function(
    ffi.Pointer<NativeStream>,
    ffi.Pointer<ffi.Float>,
    ffi.Int64,
    ffi.Int64,
  )
>(symbol: 'mcsm_stream_read', isLeaf: true)
external int streamRead(
  ffi.Pointer<NativeStream> s,
  ffi.Pointer<ffi.Float> out,
  int frame,
  int count,
);

@ffi.Native<ffi.Int64 Function(ffi.Pointer<NativeStream>)>(
  symbol: 'mcsm_stream_take_missing',
  isLeaf: true,
)
external int streamTakeMissing(ffi.Pointer<NativeStream> s);

@ffi.Native<ffi.Void Function(ffi.Pointer<NativeStream>)>(
  symbol: 'mcsm_stream_close',
)
external void streamClose(ffi.Pointer<NativeStream> s);

@ffi.Native<ffi.Int32 Function(ffi.Pointer<NativeStream>)>(
  symbol: 'mcsm_stream_ready',
  isLeaf: true,
)
external int streamReady(ffi.Pointer<NativeStream> s);

// Background whole-file decodes (native/mixer/src/decode/jobs.rs).
final class NativeJob extends ffi.Opaque {}

@ffi.Native<ffi.Pointer<NativeJob> Function(ffi.Pointer<ffi.Char>)>(
  symbol: 'mcsm_decode_async',
)
external ffi.Pointer<NativeJob> decodeAsync(ffi.Pointer<ffi.Char> path);

@ffi.Native<ffi.Int32 Function(ffi.Pointer<NativeJob>)>(
  symbol: 'mcsm_job_state',
  isLeaf: true,
)
external int jobState(ffi.Pointer<NativeJob> j);

@ffi.Native<
  ffi.Pointer<ffi.Float> Function(
    ffi.Pointer<NativeJob>,
    ffi.Pointer<ffi.Int64>,
    ffi.Pointer<ffi.Int32>,
    ffi.Pointer<ffi.Int32>,
  )
>(symbol: 'mcsm_job_result')
external ffi.Pointer<ffi.Float> jobResult(
  ffi.Pointer<NativeJob> j,
  ffi.Pointer<ffi.Int64> frames,
  ffi.Pointer<ffi.Int32> channels,
  ffi.Pointer<ffi.Int32> rate,
);

@ffi.Native<ffi.Void Function(ffi.Pointer<NativeJob>)>(
  symbol: 'mcsm_job_release',
)
external void jobRelease(ffi.Pointer<NativeJob> j);

// The decoded-audio cache (native/mixer/src/decode/cache.rs).
final class NativePcm extends ffi.Opaque {}

@ffi.Native<ffi.Int32 Function(ffi.Pointer<ffi.Char>)>(symbol: 'mcsm_pcm_want')
external int pcmWant(ffi.Pointer<ffi.Char> path);

@ffi.Native<ffi.Pointer<NativePcm> Function(ffi.Pointer<ffi.Char>)>(
  symbol: 'mcsm_pcm_acquire',
)
external ffi.Pointer<NativePcm> pcmAcquire(ffi.Pointer<ffi.Char> path);

@ffi.Native<ffi.Int32 Function(ffi.Pointer<NativePcm>)>(
  symbol: 'mcsm_pcm_state',
  isLeaf: true,
)
external int pcmState(ffi.Pointer<NativePcm> e);

@ffi.Native<ffi.Int32 Function(ffi.Pointer<NativePcm>)>(symbol: 'mcsm_pcm_wait')
external int pcmWait(ffi.Pointer<NativePcm> e);

@ffi.Native<
  ffi.Pointer<ffi.Float> Function(
    ffi.Pointer<NativePcm>,
    ffi.Pointer<ffi.Int64>,
    ffi.Pointer<ffi.Int32>,
    ffi.Pointer<ffi.Int32>,
  )
>(symbol: 'mcsm_pcm_data')
external ffi.Pointer<ffi.Float> pcmData(
  ffi.Pointer<NativePcm> e,
  ffi.Pointer<ffi.Int64> frames,
  ffi.Pointer<ffi.Int32> channels,
  ffi.Pointer<ffi.Int32> rate,
);

@ffi.Native<ffi.Void Function(ffi.Pointer<ffi.Void>)>(
  symbol: 'mcsm_pcm_release',
)
external void pcmRelease(ffi.Pointer<ffi.Void> e);

/// The release as a finalizer callback (a source's reference).
final pcmReleasePtr =
    ffi.Native.addressOf<
      ffi.NativeFunction<ffi.Void Function(ffi.Pointer<ffi.Void>)>
    >(pcmRelease);

@ffi.Native<ffi.Void Function()>(symbol: 'mcsm_pcm_scene_changed')
external void pcmSceneChanged();

@ffi.Native<ffi.Void Function(ffi.Int64)>(symbol: 'mcsm_pcm_set_budget')
external void pcmSetBudget(int bytes);

@ffi.Native<ffi.Void Function()>(symbol: 'mcsm_pcm_clear')
external void pcmClear();

@ffi.Native<ffi.Void Function(ffi.Pointer<ffi.Int64>)>(symbol: 'mcsm_pcm_stats')
external void pcmStats(ffi.Pointer<ffi.Int64> out);
