// Worker isolates that run a tool's jobs side by side, such as the
// conversions of a slice's files or the cooks of its scenes. The caller takes
// the results in the order of its jobs. Its output does not depend on the
// count of workers.

import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:mcsm_paths/mcsm_paths.dart' show SliceOverlays;
import 'package:prismarine_jobs/prismarine_jobs.dart';
import 'package:telltale/telltale.dart' show TelltaleFormatError;

/// The memory that one worker holds at its peak and the memory left to the
/// system.
const _workerMb = 768, _systemMb = 2048;

/// The files that one worker holds open at most, two mounts of a season's
/// archives. The rest of the process keeps the others.
const _workerFiles = 900, _otherFiles = 512;

/// The threads that one run of the tool may use. `MCSM_THREADS` sets the
/// count. Else the tool uses one for each logical processor and as many as
/// the memory that the system has [memory] for. macOS gives no available
/// memory next to its file cache. Half the machine's memory stands for it
/// there. Either way the process's limit of open files, raised first to its
/// hard limit, bounds the count.
int defaultThreads({MemoryReadings? memory}) {
  final files = raiseOpenFiles();
  final byFiles = files == null
      ? 64
      : ((files - _otherFiles) ~/ _workerFiles).clamp(1, 64);
  if (int.tryParse(Platform.environment['MCSM_THREADS'] ?? '') case final n?) {
    return min(n, byFiles).clamp(1, 64);
  }
  final m = memory ?? readMemory();
  final room = [
    m.availableMb ?? m.physicalMb ~/ 2,
    ?m.cgroupRoomMb,
    ?m.commitRoomMb,
  ].reduce(min);
  return [
    Platform.numberOfProcessors,
    (room - _systemMb) ~/ _workerMb,
    byFiles,
  ].reduce(min).clamp(1, 64);
}

/// One job for a worker. It has a [kind] of the pool's work, the bytes of
/// its input files and its other values in [args], which must be sendable.
final class PoolJob {
  PoolJob(this.kind, this.inputs, [this.args]);
  final String kind;
  final List<Uint8List> inputs;
  final Object? args;
}

/// The files that a job made, by path, and a sendable value for the caller.
final class PoolOutput {
  PoolOutput(this.files, [this.value]);
  final List<(String, Uint8List)> files;
  final Object? value;
}

/// The failure of a job on a worker, carried to the caller with its text and
/// the first lines of its stack.
final class PoolFailure implements Exception {
  PoolFailure(this.text, this.at);
  final String text;
  final String at;

  @override
  String toString() => text;
}

/// The values that the jobs of one worker share. It holds the pool's [setup]
/// and the values that the worker's jobs keep in [memo].
final class PoolContext {
  PoolContext(this.setup);

  /// The sendable value that every worker gets at its start.
  final Object? setup;
  final memo = <Object, Object?>{};

  /// The steps that end what the worker's jobs opened, such as their files,
  /// run when the pool closes.
  final closers = <void Function()>[];

  void _close() {
    for (final c in closers) {
      c();
    }
    closers.clear();
  }
}

typedef PoolWork = PoolOutput Function(PoolContext c, PoolJob job);

/// Runs jobs on [workers] isolates, or on the calling isolate when it has
/// none.
final class WorkPool {
  WorkPool._(this._context, this._work, this._ports, this._isolates);

  /// Starts [workers] isolates that know [setup] and run the kinds of
  /// [work]. [work] must be a top-level constant map.
  static Future<WorkPool> start(
    Object? setup,
    Map<String, PoolWork> work, {
    int workers = 0,
  }) async {
    final ports = <SendPort>[];
    final isolates = <Isolate>[];
    final from = ReceivePort();
    final pool = WorkPool._(PoolContext(setup), work, ports, isolates);
    from.listen(pool._receive);
    pool._from = from;
    for (var i = 0; i < workers; i++) {
      final ready = ReceivePort();
      isolates.add(
        await Isolate.spawn(_worker, (
          ready.sendPort,
          from.sendPort,
          setup,
          work,
        ), debugName: 'worker $i'),
      );
      ports.add(await ready.first as SendPort);
    }
    return pool;
  }

  final PoolContext _context;
  final Map<String, PoolWork> _work;
  final List<SendPort> _ports;
  final List<Isolate> _isolates;
  ReceivePort? _from;
  final _waiting = <int, Completer<PoolOutput>>{};
  final _closed = <Completer<void>>[];
  var _next = 0, _turn = 0;

  /// The time that [run] waited for the workers.
  final waited = Stopwatch();

  /// The workers that run jobs side by side, at least one.
  int get width => _ports.isEmpty ? 1 : _ports.length;

  /// Runs the job [job] makes for each index below [count] and calls [take]
  /// with its index and its output in the order of the indexes. A job that
  /// fails or a [job] that throws makes [take] get the error instead, as a
  /// [PoolFailure] for a worker's other errors. At most four times the workers'
  /// count of jobs is out at once.
  Future<void> run(
    int count,
    PoolJob Function(int i) job,
    void Function(int i, PoolOutput? out, Object? error, StackTrace? stack)
    take,
  ) async {
    final out = <int, Future<PoolOutput>>{};
    var sent = 0;
    for (var i = 0; i < count; i++) {
      while (sent < count && sent - i < 4 * width) {
        final k = sent++;
        try {
          out[k] = _submit(job(k));
        } catch (e, st) {
          out[k] = Future.error(e, st);
        }
        // An error is taken in its turn, not when it happens.
        out[k]!.ignore();
      }
      try {
        final next = out.remove(i)!;
        waited.start();
        final o = await next;
        waited.stop();
        take(i, o, null, null);
      } catch (e, st) {
        waited.stop();
        take(i, null, e, st);
      }
    }
  }

  Future<PoolOutput> _submit(PoolJob job) {
    if (_ports.isEmpty) {
      return Future.sync(() => _work[job.kind]!(_context, job));
    }
    final id = _next++;
    final c = _waiting[id] = Completer<PoolOutput>();
    _ports[_turn++ % _ports.length].send((
      id,
      job.kind,
      [
        for (final b in job.inputs) TransferableTypedData.fromList([b]),
      ],
      job.args,
    ));
    return c.future;
  }

  /// Puts [value] into every worker's [PoolContext.memo] as [key], before
  /// the jobs that come after this call.
  void share(Object key, Object? value) {
    _context.memo[key] = value;
    for (final p in _ports) {
      p.send(('share', key, value));
    }
  }

  void _receive(Object? message) {
    if (message == 'closed') {
      _closed.removeLast().complete();
      return;
    }
    final (int id, Object? result) = message! as (int, Object?);
    final c = _waiting.remove(id)!;
    switch (result) {
      case (final List<(String, TransferableTypedData)> files, final value):
        c.complete(
          PoolOutput([
            for (final (rel, t) in files) (rel, t.materialize().asUint8List()),
          ], value),
        );
      case (final String message, final bool format, final String at):
        c.completeError(
          format ? TelltaleFormatError(message) : PoolFailure(message, at),
        );
    }
  }

  /// Ends the workers after their [PoolContext.closers] ran, waiting at
  /// most a minute for them.
  Future<void> close() async {
    _context._close();
    final ends = [
      for (final p in _ports)
        () {
          final c = Completer<void>();
          _closed.add(c);
          p.send('close');
          return c.future;
        }(),
    ];
    try {
      await Future.wait(ends).timeout(const Duration(minutes: 1));
    } on TimeoutException {
      for (final i in _isolates) {
        i.kill(priority: Isolate.immediate);
      }
    }
    _from?.close();
  }
}

void _worker((SendPort, SendPort, Object?, Map<String, PoolWork>) start) {
  final (ready, back, setup, work) = start;
  final context = PoolContext(setup);
  final jobs = ReceivePort();
  ready.send(jobs.sendPort);
  jobs.listen((message) {
    if (message == 'close') {
      context._close();
      // The archives that the worker's reads opened stay open in the
      // process until closed, and Windows does not replace or move them.
      SliceOverlays.forgetAll();
      jobs.close();
      back.send('closed');
      return;
    }
    if (message case ('share', final Object key, final Object? value)) {
      context.memo[key] = value;
      return;
    }
    final (
      int id,
      String kind,
      List<TransferableTypedData> inputs,
      Object? args,
    ) = message! as (int, String, List<TransferableTypedData>, Object?);
    try {
      final out = work[kind]!(
        context,
        PoolJob(kind, [
          for (final t in inputs) t.materialize().asUint8List(),
        ], args),
      );
      back.send((
        id,
        (
          [
            for (final (rel, b) in out.files)
              (rel, TransferableTypedData.fromList([b])),
          ],
          out.value,
        ),
      ));
    } catch (e, st) {
      back.send((
        id,
        e is TelltaleFormatError
            ? (e.message, true, '')
            : ('$e', false, '$st'.split('\n').take(8).join('\n')),
      ));
    }
  });
}
