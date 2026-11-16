import 'dart:ui' show DartPerformanceMode, PlatformDispatcher;

/// GC pacing: the Dart VM's collections at its normal thresholds, none
/// started by the engine's idle notification, and where the engine has the
/// call ([collect]) at the frame's idle point ([idlePoint]); collections
/// never change what the game computes.
///
/// After each frame the engine lets the VM work until the next one; with
/// this game's large heap that meant a full concurrent mark every ~0.6 s.
/// The engine skips that notification in latency mode, so the mode is
/// latency from [endFrame] to [beginFrame] and balanced in the frame. GPU
/// memory awaiting finalization isn't counted by the VM: when [pressure]
/// grows by [budget] the frames stay balanced through the notification
/// until it falls back by half or [reliefFrames] pass.
class GcPacing {
  GcPacing({
    required this.enabled,
    this.pressure,
    this.budget = 256 << 20,
    this.reliefFrames = 90,
    this.collect,
    this.busy,
    this.frameMicros = 16667,
    this.idleMinBytes = 16 << 20,
    this.idleMaxBytes = 64 << 20,
    this.onIdle,
  });

  final bool enabled;

  /// GPU bytes awaiting finalization or live (flutter_gpu GpuMemory, G8).
  final int Function()? pressure;
  final int budget;
  final int reliefFrames;

  /// The VM's collections at an idle point (flutter_gpu `mcsmGcIdle`: the
  /// time left in microseconds, the least and the most new-space bytes);
  /// what ran (0: nothing). Null on an engine without it.
  final int Function(int budgetMicros, int minBytes, int maxBytes)? collect;

  /// Whether a picture is on its way (its plan asked for and not recorded):
  /// the frame's end is then no idle point, the record's end is.
  final bool Function()? busy;

  /// The display's frame interval.
  int frameMicros;
  final int idleMinBytes;
  final int idleMaxBytes;

  /// An idle point's collection: what ran, its time and the time it was
  /// given, in ms (the profile).
  final void Function(int ran, double ms, double budgetMs)? onIdle;

  final _clock = Stopwatch()..start();
  int _frameStartUs = 0;

  /// Idle points that collected (diagnostics, the run log).
  int idleCollections = 0;

  /// The frame's idle point: its picture has just been recorded, or it
  /// ended with no picture on its way, so the UI isolate (and, when the
  /// frame fits its interval, the sim and the build) has time until the
  /// next frame is due. A young collection runs when new space holds
  /// [idleMinBytes] and the VM expects it to fit that time, or holds
  /// [idleMaxBytes] whatever the time: small ones where a pause costs
  /// least, so new space never fills inside a frame (a collection there
  /// stops the three isolates wherever they are; with little garbage they
  /// came seconds apart and tens of ms long). A finished old-space mark is
  /// finalized here too.
  void idlePoint() {
    final collect = this.collect;
    if (!enabled || collect == null) return;
    final now = _clock.elapsedMicroseconds;
    final left = _frameStartUs + frameMicros - now;
    final budget = left > 0 ? left : 0;
    final ran = collect(budget, idleMinBytes, idleMaxBytes);
    if (ran == 0) return;
    idleCollections++;
    onIdle?.call(ran, (_clock.elapsedMicroseconds - now) / 1000, budget / 1000);
  }

  bool _latency = false;
  int? _floor;
  int _relief = 0;

  /// Whether the frames now let the idle policy run (diagnostics).
  bool get relieving => _relief > 0;

  /// How many reliefs ran (diagnostics, the run log).
  int reliefs = 0;

  /// A frame starts: balanced (the VM's threshold check runs now).
  void beginFrame() {
    _frameStartUs = _clock.elapsedMicroseconds;
    if (!enabled || !_latency) return;
    _latency = false;
    PlatformDispatcher.instance.requestDartPerformanceMode(
      DartPerformanceMode.balanced,
    );
  }

  /// The frame's Dart work is done: latency until the next [beginFrame], so
  /// the engine's idle notification after this frame doesn't reach the VM.
  void endFrame() {
    if (enabled && !(busy?.call() ?? false)) idlePoint();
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
