// Worker isolates that run a tool's jobs side by side, such as the
// conversions of a slice's files or the cooks of its scenes. The caller takes
// the results in the order of its jobs. Its output does not depend on the
// count of workers.

import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:telltale/telltale.dart' show TelltaleFormatError;

/// The threads that one run of the tool may use. `MCSM_THREADS` sets the
/// count, else the tool uses one for each logical processor.
int defaultThreads() =>
    (int.tryParse(Platform.environment['MCSM_THREADS'] ?? '') ??
            Platform.numberOfProcessors)
        .clamp(1, 64);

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
  var _next = 0, _turn = 0;

  /// The workers that run jobs side by side, at least one.
  int get width => _ports.isEmpty ? 1 : _ports.length;

  /// Runs the job [job] makes for each index below [count] and calls [take]
  /// with its index and its output in the order of the indexes. A job that
  /// fails or a [job] that throws makes [take] get the error instead, as a
  /// [PoolFailure] for a worker's other errors. At most twice the workers'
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
      while (sent < count && sent - i < 2 * width) {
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
        take(i, await out.remove(i)!, null, null);
      } catch (e, st) {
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

  void _receive(Object? message) {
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

  /// Ends the workers.
  void close() {
    for (final i in _isolates) {
      i.kill(priority: Isolate.immediate);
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
