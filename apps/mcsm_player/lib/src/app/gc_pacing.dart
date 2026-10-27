import 'dart:ui' show DartPerformanceMode, PlatformDispatcher;

/// GC pacing (perf4): the Dart VM's collections at its normal thresholds
/// only, none started by idle time.
///
/// The engine tells the VM after every frame how long it may work until the
/// next one (`Dart_NotifyIdle`). The VM then scavenges a part-full new space
/// and, once old space has grown by two pages (~1 MB) since its last
/// collection, starts a concurrent mark of all of it (vm/heap/pages.cc
/// `RecordUpdate`: "a tight idle threshold"). With this game's heap (~580 MB
/// old space in TownFairHall, ~770 MB in a recap) and its promotion rate
/// (2.5 MB/s in TownFairHall), that was a full concurrent mark every ~0.6 s
/// (34 in 20 s), each freeing ~1.5 MB, plus ~6 idle scavenges a second: the
/// marker threads streamed the whole heap through the caches the game's
/// isolates run in, and each mark ended in a stop-the-world finalize
/// (3.4 ms mean, up to 26 ms; 35–60 ms in the recaps).
///
/// The engine skips that notification while the Dart performance mode is
/// latency (runtime_controller.cc `NotifyIdle`). In latency mode the VM also
/// defers its old-space thresholds, so once a frame [frame] goes back to
/// balanced and at once to latency again: the switch runs the VM's catch-up
/// check (heap.cc `SetMode` → `CheckCatchUp`: a concurrent mark when the
/// soft threshold, the normal growth policy, is reached). Memory stays
/// bounded by the VM's own policy; only the idle-time work is gone. New-space
/// scavenges run as always, when it is full.
///
/// Collections never change what the game computes (frames, events, audio).
class GcPacing {
  GcPacing({required this.enabled});

  final bool enabled;
  bool _on = false;

  /// Enters latency mode (from the first frame on).
  void start() {
    if (!enabled || _on) return;
    _on = true;
    PlatformDispatcher.instance.requestDartPerformanceMode(
      DartPerformanceMode.latency,
    );
  }

  /// The once-a-frame catch-up: balanced (the VM checks its thresholds),
  /// then latency again.
  void frame() {
    if (!_on) return;
    final d = PlatformDispatcher.instance;
    d.requestDartPerformanceMode(DartPerformanceMode.balanced);
    d.requestDartPerformanceMode(DartPerformanceMode.latency);
  }

  /// Back to the VM's own policy.
  void stop() {
    if (!_on) return;
    _on = false;
    PlatformDispatcher.instance.requestDartPerformanceMode(
      DartPerformanceMode.balanced,
    );
  }
}
