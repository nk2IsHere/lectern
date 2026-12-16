// The record of each plan that the build isolate sends in real time.
part of 'render_host.dart';

/// The hold of the step on records, in paced real time with the build
/// isolate. While a step awaits the sim's frame, a plan that arrives is
/// recorded after the step asked for the next plan (perf.md "The frame
/// pipeline").
extension RecordHold on RenderHost {
  /// Holds the record of the plans that arrive until [releaseRecords]. Holds
  /// nothing in a capture.
  void holdRecords() {
    if (_paced && _remote != null) _holding = true;
  }

  /// Ends the hold and records the plan that waited, if any.
  void releaseRecords() {
    if (!_holding) return;
    _holding = false;
    if (_waiting != null && _mayRecord) _recordWaiting();
  }
}

extension _Records on RenderHost {
  void _arrived(_Waiting w) {
    _builtSeq = w.seq;
    w.arrivedUs = w.asked.elapsedMicroseconds;
    _report(w.built);
    if (_waiting case final old?) {
      onTiming?.call('count.render.dropped', 1);
      _prepare(old.built);
      old.done.complete();
    }
    _waiting = w;
    if (_mayRecord && !_holding) _recordWaiting();
    // The plan waits for the step, for room on the GPU or for the frame's
    // end.
    if (_waiting != null || _awaitingRoom) onBuilt?.call();
  }

  Future<void> _recordWaiting() async {
    if (_awaitingRoom || _closed) return;
    if (_onGpu.length >= RenderHost._gpuFrames) {
      _awaitingRoom = true;
      while (_onGpu.length >= RenderHost._gpuFrames) {
        await _onGpu.first;
      }
      _awaitingRoom = false;
    }
    final w = _waiting;
    if (w == null) return;
    _waiting = null;
    // At least a little, so the frame's first record counts.
    _recordedMs += runner.lastRecordMs > 0.01 ? runner.lastRecordMs : 0.01;
    onTiming?.call('render.awaitPlan', w.arrivedUs / 1000);
    onTiming?.call(
      'render.awaitRoom',
      (w.asked.elapsedMicroseconds - w.arrivedUs) / 1000,
    );
    final run = _record(w.built, w.seq);
    if (run == null) {
      w.done.complete();
      _noPicture(w.seq);
      return;
    }
    _onGpu.add(run);
    unawaited(
      run.whenComplete(() {
        _onGpu.remove(run);
        w.done.complete();
      }),
    );
    onRecorded?.call();
  }
}
