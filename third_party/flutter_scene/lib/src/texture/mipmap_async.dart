// The off-thread mip chain build. Split from mipmap.dart because that file is
// re-exported by `build_hooks.dart`, and a build hook runs on the plain Dart
// VM where `package:flutter` (and so `dart:ui`) cannot be resolved.

import 'dart:async';
import 'dart:ffi';
import 'dart:io' show Platform;
import 'dart:isolate';
import 'dart:typed_data';

import 'mipmap.dart';

/// Builds the mip chain for [pixels] on a background isolate, so a large
/// texture does not block the caller while it downsamples.
///
/// The synchronous [generateMipChain] stays for the sync realize path, which
/// cannot await.
///
/// mcsm patch P7: the chains build on four long-lived worker isolates rather
/// than one `compute` isolate per texture. A scene realize asks for all its
/// textures at once, and spawning a few hundred isolates together held the
/// UI isolate on the group's locks for 100–300 ms at a time.
Future<List<MipLevel>> generateMipChainAsync(
  Uint8List pixels,
  int width,
  int height,
  TextureContent content,
) => _MipWorkers.instance.run((
  pixels: pixels,
  width: width,
  height: height,
  content: content,
));

typedef _MipJob = ({
  Uint8List pixels,
  int width,
  int height,
  TextureContent content,
});

/// Isolate side: pure Dart, no GPU.
List<MipLevel> _generateMipChain(_MipJob input) =>
    generateMipChain(input.pixels, input.width, input.height, input.content);

class _MipWorkers {
  _MipWorkers._();
  static final instance = _MipWorkers._();

  static const _count = 4;
  final _ports = <Future<SendPort>>[];
  final _pending = <int, Completer<List<MipLevel>>>{};
  RawReceivePort? _replies;
  var _next = 0;

  Future<List<MipLevel>> run(_MipJob job) async {
    final replies = _replies ??= RawReceivePort(_onReply, 'mip replies')
      ..keepIsolateAlive = false;
    if (_ports.isEmpty) {
      for (var i = 0; i < _count; i++) {
        _ports.add(_spawn(replies.sendPort, i));
      }
    }
    final id = _next++;
    final done = Completer<List<MipLevel>>();
    _pending[id] = done;
    (await _ports[id % _count]).send((id, job));
    return done.future;
  }

  void _onReply(Object? message) {
    final (int id, Object result) = message as (int, Object);
    final done = _pending.remove(id);
    if (done == null) return;
    if (result is List<MipLevel>) {
      done.complete(result);
    } else {
      done.completeError(StateError('mip chain failed: $result'));
    }
  }

  static Future<SendPort> _spawn(SendPort replies, int i) async {
    final ready = RawReceivePort();
    final port = Completer<SendPort>();
    ready.handler = (Object? p) {
      ready.close();
      port.complete(p as SendPort);
    };
    await Isolate.spawn(
      _main,
      (ready.sendPort, replies),
      debugName: 'mip chains $i',
      errorsAreFatal: false,
    );
    return port.future;
  }

  static void _main((SendPort, SendPort) ports) {
    final (ready, replies) = ports;
    final jobs = RawReceivePort((Object? message) {
      final (int id, _MipJob job) = message as (int, _MipJob);
      Object result;
      // mcsm P22: at utility QoS (macOS), on the efficiency cores while the
      // game plays on the performance ones; the pool thread's class is put
      // back after the job.
      // (Unspecified can't be set back: default is what such a thread runs
      // at, as mcsm_jobs' restoreThreadQos does.)
      // Not in a niced process (mcsm P22b): it already runs below normal
      // priority, and a utility-QoS thread there ranks below every other
      // niced job's threads, so a load's mip chains starved on a busy
      // machine.
      final now = _niced ? null : _qosSelf?.call();
      final was = now == null || now == _qosUtility
          ? null
          : (now == 0 ? _qosDefault : now);
      if (was != null) _setQosSelf!(_qosUtility, 0);
      try {
        result = _generateMipChain(job);
      } catch (e) {
        result = '$e';
      } finally {
        if (was != null) _setQosSelf!(was, 0);
      }
      replies.send((id, result));
    }, 'mip jobs');
    ready.send(jobs.sendPort);
  }
}

const _qosUtility = 0x11, _qosDefault = 0x15; // QOS_CLASS_UTILITY, _DEFAULT

/// Whether this process runs below normal priority (`getpriority` > 0).
final bool _niced = (_getPriority?.call(0, 0) ?? 0) > 0; // PRIO_PROCESS, self

final int Function(int, int)? _getPriority = _qosLookup(
  () => DynamicLibrary.process()
      .lookupFunction<Int32 Function(Int32, Uint32), int Function(int, int)>(
        'getpriority',
      ),
);

final int Function()? _qosSelf = _qosLookup(
  () => DynamicLibrary.process()
      .lookupFunction<Uint32 Function(), int Function()>('qos_class_self'),
);
final int Function(int, int)? _setQosSelf = _qosLookup(
  () => DynamicLibrary.process()
      .lookupFunction<Int32 Function(Uint32, Int32), int Function(int, int)>(
        'pthread_set_qos_class_self_np',
      ),
);

T? _qosLookup<T>(T Function() f) {
  if (!Platform.isMacOS) return null;
  try {
    return f();
  } on Object {
    return null;
  }
}
