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
/// latency (runtime_controller.cc `NotifyIdle`), which it reads after the
/// frame's Dart work. So the mode is latency only from the end of a frame
/// ([endFrame], a post-frame callback, before the engine's notification) to
/// the start of the next ([beginFrame], which goes back to balanced). The
/// frame's own work runs balanced: the VM checks its old-space thresholds
/// as always (the switch back runs its catch-up check, heap.cc `SetMode` →
/// `CheckCatchUp`), and allocation helps a running concurrent mark and
/// sweep along (which latency mode skips: with it held all the time a
/// recap's marks fell behind and their finalize pauses grew to 30–110 ms).
/// Memory stays bounded by the VM's own policy; only the idle-time work is
/// gone. New-space scavenges run as always, when it is full.
///
/// One thing only the idle policy did: free GPU memory promptly. A Flutter
/// GPU texture or buffer is released when the GC finalizes its Dart object,
/// and the VM doesn't count that memory towards its thresholds. The shadow
/// atlas is made again at every layout change (150–200 MB at 7×7 tiles;
/// TownFairHall changes layout every few seconds), so without the idle
/// marks render targets piled up (TownFairHall: +1.2 GB in 30 s). So
/// [pressure] (the bytes the GPU holds for objects not finalized yet) is
/// read each frame: when it has grown by [budget] since the last relief,
/// the frames stay balanced through the engine's idle notification (as
/// before pacing) until it falls back by half the budget or [reliefFrames]
/// frames passed.
///
/// Collections never change what the game computes (frames, events, audio).
class GcPacing {
  GcPacing({
    required this.enabled,
    this.pressure,
    this.budget = 256 << 20,
    this.reliefFrames = 90,
  });

  final bool enabled;

  /// GPU bytes awaiting finalization or live (flutter_gpu GpuMemory, G8).
  final int Function()? pressure;
  final int budget;
  final int reliefFrames;

  bool _latency = false;
  int? _floor;
  int _relief = 0;

  /// Whether the frames now let the idle policy run (diagnostics).
  bool get relieving => _relief > 0;

  /// How many reliefs ran (diagnostics, the run log).
  int reliefs = 0;

  /// A frame starts: balanced (the VM's threshold check runs now).
  void beginFrame() {
    if (!enabled || !_latency) return;
    _latency = false;
    PlatformDispatcher.instance.requestDartPerformanceMode(
      DartPerformanceMode.balanced,
    );
  }

  /// The frame's Dart work is done: latency until the next [beginFrame], so
  /// the engine's idle notification after this frame doesn't reach the VM.
  void endFrame() {
    if (!enabled || _latency) return;
    if (pressure case final p?) {
      final now = p();
      final floor = _floor ??= now;
      if (_relief > 0) {
        if (now <= floor + budget ~/ 2 || --_relief == 0) {
          _relief = 0;
          _floor = now;
        } else {
          return; // stays balanced: the idle notification reaches the VM
        }
      } else if (now > floor + budget) {
        _relief = reliefFrames;
        reliefs++;
        return;
      } else if (now < floor) {
        _floor = now;
      }
    }
    _latency = true;
    PlatformDispatcher.instance.requestDartPerformanceMode(
      DartPerformanceMode.latency,
    );
  }

  /// Back to the VM's own policy.
  void stop() => beginFrame();
}
