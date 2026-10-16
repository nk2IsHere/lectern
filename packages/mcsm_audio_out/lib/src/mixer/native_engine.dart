import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:mcsm_audio/mcsm_audio.dart';

import '../decode/native.dart';
import 'native.dart';

/// The decoded-audio cache's and streams' C entry points, in the order of
/// the mixer's `CacheApi` (native/mixer/src/source.rs): the mixer reads the
/// cache's buffers by pointer (spec R8).
ffi.Pointer<ffi.IntPtr> _cacheApi() {
  final fns = <int>[
    ffi.Native.addressOf<ffi.NativeFunction<ffi.Pointer<NativePcm> Function(ffi.Pointer<ffi.Char>)>>(pcmAcquire).address,
    ffi.Native.addressOf<ffi.NativeFunction<ffi.Int32 Function(ffi.Pointer<NativePcm>)>>(pcmState).address,
    ffi.Native.addressOf<ffi.NativeFunction<ffi.Int32 Function(ffi.Pointer<NativePcm>)>>(pcmWait).address,
    ffi.Native.addressOf<
      ffi.NativeFunction<
        ffi.Pointer<ffi.Float> Function(
          ffi.Pointer<NativePcm>,
          ffi.Pointer<ffi.Int64>,
          ffi.Pointer<ffi.Int32>,
          ffi.Pointer<ffi.Int32>,
        )
      >
    >(pcmData).address,
    pcmReleasePtr.address,
    ffi.Native.addressOf<ffi.NativeFunction<ffi.Pointer<NativeStream> Function(ffi.Pointer<ffi.Char>, ffi.Double)>>(
      streamOpen,
    ).address,
    ffi.Native.addressOf<ffi.NativeFunction<ffi.Int32 Function(ffi.Pointer<NativeStream>)>>(streamReady).address,
    ffi.Native.addressOf<
      ffi.NativeFunction<ffi.Int64 Function(ffi.Pointer<NativeStream>, ffi.Pointer<ffi.Float>, ffi.Int64, ffi.Int64)>
    >(streamRead).address,
    ffi.Native.addressOf<ffi.NativeFunction<ffi.Int64 Function(ffi.Pointer<NativeStream>)>>(streamTakeMissing).address,
    ffi.Native.addressOf<ffi.NativeFunction<ffi.Void Function(ffi.Pointer<NativeStream>)>>(streamClose).address,
  ];
  final p = malloc<ffi.IntPtr>(fns.length);
  for (final (i, f) in fns.indexed) {
    p[i] = f;
  }
  return p;
}

/// Posts [AudioCommand]s into a native mixer from any isolate: the engine's
/// address and the slice (voice lines are `<slice>/audio/voice/<file>`) are
/// all it needs, so it is sendable.
class NativeMixerPort {
  const NativeMixerPort(this.address, this.slice);

  final int address;
  final String slice;

  ffi.Pointer<NativeMixer> get _e => ffi.Pointer.fromAddress(address);

  /// Applies [c] at frame [at] (< 0: before the next frame). False when the
  /// command ring was full (dropped).
  bool post(AudioCommand c, int at) => using((a) {
    ffi.Pointer<ffi.Char> s(String? v) => v == null ? ffi.nullptr : v.toNativeUtf8(allocator: a).cast();
    int send(
      int op, {
      double value = 0,
      double seek = 0,
      double? resync,
      bool flag = false,
      String? name,
      String? voice,
    }) => mixPost(
      _e,
      op,
      c.id,
      at,
      value,
      seek,
      resync == null ? 0 : 1,
      resync ?? 0,
      flag ? 1 : 0,
      s(name),
      s(voice),
    );
    final r = switch (c) {
      StartEvent(:final path, :final seek, :final voice, :final resync) => send(
        1,
        seek: seek,
        resync: resync,
        name: path,
        voice: voice == null ? null : '$slice/audio/voice/$voice',
      ),
      SetParameter(:final name, :final value) => send(2, value: value, name: name.toLowerCase()),
      SetVolume(:final volume) => send(3, value: volume),
      StopChannel() => send(4),
      SetPaused(:final paused) => send(5, flag: paused),
      StopEvent(:final fade) => send(6, flag: fade),
      StartSnapshot(:final path) => send(7, name: path),
      SetSnapshotParameter(:final name, :final value) => send(8, value: value, name: name.toLowerCase()),
      StopSnapshot() => send(9),
    };
    return r == 0;
  });

  /// A scene change: sample bindings older than it are let go.
  void sceneChanged() => mixScene(_e);

  /// Audio frames handed to the output device so far.
  int get consumedFrames => mixConsumed(_e);
}

/// The native mixer as an [AudioRenderer] (spec 2026-10-16-native-mixer-
/// design.md): mcsm_audio's [AudioEngine], ported to Rust, rendering the
/// same bits. In lockstep ([realtime] false) [render] runs on the caller's
/// thread and every sample is decoded before its start is posted; in real
/// time [startDevice] renders in the output device's callback.
class NativeAudioEngine implements AudioRenderer {
  NativeAudioEngine._(this._e, this.slice, this._problems);

  factory NativeAudioEngine(
    SliceAudio audio, {
    required String slice,
    int seed = 0,
    bool realtime = false,
  }) => NativeAudioEngine.fromBlob(
    nativeModelBlob(audio),
    slice: slice,
    seed: seed,
    realtime: realtime,
    // The Dart mixer's own construction problems (VCAs, cycles) stay its.
    problems: audio.mixer().problems,
  );

  /// From [nativeModelBlob]'s bytes (written on another isolate).
  factory NativeAudioEngine.fromBlob(
    Uint8List blob, {
    required String slice,
    int seed = 0,
    bool realtime = false,
    Set<String> problems = const {},
  }) {
    final e = using((a) {
      final p = a<ffi.Uint8>(blob.length);
      p.asTypedList(blob.length).setAll(0, blob);
      return mixCreate(p, blob.length, seed, realtime ? 1 : 0, _api);
    });
    if (e == ffi.nullptr) throw StateError('native mixer: bad model');
    return NativeAudioEngine._(e, slice, {...problems});
  }

  static final _api = _cacheApi();

  ffi.Pointer<NativeMixer> _e;
  final String slice;
  final Set<String> _problems;
  ffi.Pointer<ffi.Float> _buf = ffi.nullptr;
  int _bufFrames = 0;

  /// The engine's address, for [NativeMixerPort]s on other isolates.
  int get address => _e.address;

  NativeMixerPort get port => NativeMixerPort(_e.address, slice);

  @override
  int get position => mixPosition(_e);

  /// Lockstep only (a running device owns the render head).
  @override
  set position(int frames) {
    if (mixSetPosition(_e, frames) != 0) {
      throw StateError('native mixer: the render head moves only in lockstep');
    }
  }

  @override
  void schedule(AudioCommand c, {required int at}) => _post(c, at);

  @override
  void apply(AudioCommand c) => _post(c, -1);

  void _post(AudioCommand c, int at) {
    if (!port.post(c, at)) _problems.add('audio command ring full: a command was dropped');
  }

  @override
  Float32List render(int frames) {
    if (frames > _bufFrames) {
      if (_buf != ffi.nullptr) malloc.free(_buf);
      _bufFrames = frames < 4096 ? 4096 : frames;
      _buf = malloc<ffi.Float>(_bufFrames * 2);
    }
    mixRender(_e, _buf, frames);
    return Float32List.fromList(_buf.asTypedList(frames * 2));
  }

  /// Problems the mixer reported since the last call (each once).
  List<String> takeProblems() {
    final out = <String>[];
    using((a) {
      final b = a<ffi.Uint8>(512);
      for (;;) {
        final n = mixProblem(_e, b, 512);
        if (n == 0) break;
        out.add(utf8.decode(b.asTypedList(n), allowMalformed: true));
      }
    });
    _problems.addAll(out);
    return out;
  }

  @override
  Set<String> get problems {
    takeProblems();
    return _problems;
  }

  /// Real time: the service thread and the output device; 0, or the
  /// platform's error.
  int startDevice() => mixStart(_e);

  set paused(bool v) => mixSetPaused(_e, v ? 1 : 0);
  set muted(bool v) => mixSetMuted(_e, v ? 1 : 0);

  /// Frames handed to the device.
  int get consumedFrames => mixConsumed(_e);

  /// Callback timing records since the last call: (wall µs since start,
  /// frames, render µs, µs since the previous callback).
  List<(int, int, int, int)> takeStats() => using((a) {
    const max = 1024;
    final p = a<ffi.Int64>(max * 4);
    final out = <(int, int, int, int)>[];
    for (;;) {
      final n = mixStats(_e, p, max);
      final v = p.asTypedList(n * 4);
      for (var i = 0; i < n; i++) {
        out.add((v[i * 4], v[i * 4 + 1], v[i * 4 + 2], v[i * 4 + 3]));
      }
      if (n < max) break;
    }
    return out;
  });

  /// Frames streams read as silence since the last call.
  int takeMissing() => mixMissing(_e);

  /// The render arena: (bytes live, allocations it couldn't serve).
  (int, int) get arena => using((a) {
    final p = a<ffi.Int64>(2);
    mixArena(_e, p);
    return (p[0], p[1]);
  });

  /// Stops the device and frees the engine (no isolate may post after this).
  void dispose() {
    if (_e == ffi.nullptr) return;
    mixDestroy(_e);
    _e = ffi.nullptr;
    if (_buf != ffi.nullptr) malloc.free(_buf);
    _buf = ffi.nullptr;
  }
}
