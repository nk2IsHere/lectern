import 'dart:io' show Platform;

/// Times the parts of the sim's extraction as sections of the frame's
/// timings, such as `x.world`, with `MCSM_EXTRACT_PARTS=1`. Off, [lap] and
/// [start] do nothing.
final class PartClock {
  PartClock({bool? on})
    : on = on ?? Platform.environment['MCSM_EXTRACT_PARTS'] == '1';

  final bool on;
  final _sw = Stopwatch();
  List<(String, double)>? _into;

  /// Starts timing into [into], which must be growable.
  void start(List<(String, double)> into) {
    if (!on) return;
    _into = into;
    _sw
      ..reset()
      ..start();
  }

  /// Adds the time since the last lap as [section].
  void lap(String section) {
    final into = _into;
    if (into == null) return;
    // alloc: a section of the extraction's timing, on with MCSM_EXTRACT_PARTS
    into.add((section, _sw.elapsedMicroseconds / 1000));
    _sw.reset();
  }

  void stop() {
    _into = null;
    _sw.stop();
  }
}
