import 'dart:ui' show DartPerformanceMode, PlatformDispatcher;

/// GC pacing: the Dart VM's collections at its normal thresholds only, none
/// started by idle time; collections never change what the game computes.
///
/// After each frame the engine lets the VM work until the next one; with
/// this game's large heap that meant a full concurrent mark every ~0.6 s,
/// streaming the heap through the game's caches and ending in stop-the-world
/// finalizes. The engine skips that notification in latency mode, so the
/// mode is latency only from [endFrame] to [beginFrame]; the frame itself
/// runs balanced, so thresholds and mark assists work as always. GPU memory
/// awaiting finalization isn't counted by the VM, so when [pressure] grows
/// by [budget] the frames stay balanced through the idle notification until
/// it falls back by half or [reliefFrames] pass.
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
