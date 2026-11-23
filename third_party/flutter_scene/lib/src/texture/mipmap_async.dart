// The off-thread mip chain build. Split from mipmap.dart because that file is
// re-exported by `build_hooks.dart`, and a build hook runs on the plain Dart
// VM where `package:flutter` (and so `dart:ui`) cannot be resolved.

import 'dart:async';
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

/// How a mip-chain job moves its worker's thread out of the way and back
/// (mcsm patch P22): [lower] before the job, [restore] with what it returned
/// after.
typedef MipJobThreadRole = ({
  int? Function() lower,
  void Function(int? was) restore,
});

/// The app's background role for mip-chain jobs (mcsm patch P22; mcsm sets
/// prismarine_jobs' lowerThreadQos and restoreThreadQos, so texture loads during
/// play stay off the frame's threads). Read when the workers start, so it
/// is set before the first texture loads; unset, the jobs run with whatever
/// their thread has.
MipJobThreadRole? mipJobThreadRole;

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
      (ready.sendPort, replies, mipJobThreadRole),
      debugName: 'mip chains $i',
      errorsAreFatal: false,
    );
    return port.future;
  }

  static void _main((SendPort, SendPort, MipJobThreadRole?) args) {
    final (ready, replies, role) = args;
    final jobs = RawReceivePort((Object? message) {
      final (int id, _MipJob job) = message as (int, _MipJob);
      Object result;
      // mcsm P22: in the app's background role while the chain builds, put
      // back after (the pool thread serves other isolates next).
      final was = role?.lower();
      try {
        result = _generateMipChain(job);
      } catch (e) {
        result = '$e';
      } finally {
        role?.restore(was);
      }
      replies.send((id, result));
    }, 'mip jobs');
    ready.send(jobs.sendPort);
  }
}
