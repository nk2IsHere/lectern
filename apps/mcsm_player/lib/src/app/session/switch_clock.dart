import 'dart:typed_data';

import 'package:prismarine_render/prismarine_render.dart' show LoadTally;

/// A cut's or scene switch's hold in wall time: from its request (the
/// game's RenderDelay hold after a camera cut, or a new scene on screen) to
/// the first frame shown of a plan asked for after it, and from the last
/// frame shown before it (what the player saw frozen). A frame shows at its
/// picture's first paint, or at once when its plan draws no picture, as
/// while a pause menu hides the scene. The time that the window is off
/// screen is not a hold's ([away]). While a hold is open it sums the frame's
/// sections (the sim's, the hosts', the renderer's) and marks the runner's
/// loads ([LoadTally]), so a slow one names what it waited for. The run
/// trace takes each finished hold ([finished]); one over [slowMs] is logged
/// too. [clockUs] replaces the wall clock in tests.
final class SwitchClock {
  SwitchClock(this._log, {int Function()? clockUs})
    : _clockUs = clockUs ?? _wallUs();

  final void Function(String) _log;
  final int Function() _clockUs;

  static int Function() _wallUs() {
    final clock = Stopwatch()..start();
    return () => clock.elapsedMicroseconds;
  }

  /// Holds at least this long (ms) are logged.
  static const slowMs = 250;

  int get nowUs => _clockUs();

  /// The start of the window's time off screen, or -1 while it is on screen,
  /// and the part of the open hold spent off screen.
  int _awayFromUs = -1, _awayUs = 0;

  /// The last new picture's first paint.
  int _paintedUs = 0;

  bool pending = false;
  String _kind = '', _scene = '';
  double _t = 0;
  int _fromUs = 0, _frozenFromUs = 0, _target = 0, _ticks = 0;
  (Int32List, Float64List)? _mark;
  LoadTally? _tally;

  /// The sections seen so far by slot, and their sums in the open hold.
  final _names = <String>[];
  final _slots = <String, int>{};
  final _sums = Float64List(512);

  /// Finished holds not yet written into the run trace.
  final finished = <Map<String, Object?>>[];

  /// A hold starts now (or at [fromUs]): [kind] `cut` or `scene`, in
  /// [scene] at game time [t]; it ends at the picture of the first plan
  /// asked for after [asked]. A request inside an open hold extends it to
  /// the later one's picture.
  void request(
    String kind,
    String scene,
    double t, {
    required int asked,
    LoadTally? tally,
    int? fromUs,
  }) {
    _target = asked + 1;
    if (pending) {
      if (kind == 'scene') _kind = kind;
      _scene = scene;
      return;
    }
    // alloc: once per cut or switch
    pending = true;
    _kind = kind;
    _scene = scene;
    _t = t;
    _fromUs = fromUs ?? nowUs;
    _frozenFromUs = _paintedUs;
    _ticks = 0;
    _awayUs = 0;
    _sums.fillRange(0, _names.length, 0);
    _tally = tally;
    _mark = tally?.mark();
  }

  /// Notes that the window went off screen ([off] true: minimised, hidden
  /// or the app suspended) or came back.
  void away(bool off) {
    final now = nowUs;
    if (off) {
      if (_awayFromUs < 0) _awayFromUs = now;
      return;
    }
    _addAway(now);
    _awayFromUs = -1;
  }

  /// Adds the time off screen until [now] that falls inside the open hold.
  void _addAway(int now) {
    if (!pending || _awayFromUs < 0) return;
    final from = _awayFromUs > _fromUs ? _awayFromUs : _fromUs;
    if (now > from) _awayUs += now - from;
  }

  /// One tick of the open hold.
  void tick() {
    if (pending) _ticks++;
  }

  /// A frame section's time, summed while a hold is open.
  void section(String name, double ms) {
    if (!pending) return;
    final i = _slots[name] ?? _slot(name);
    if (i >= 0) _sums[i] += ms;
  }

  // alloc-cold: a section's first time in a hold.
  int _slot(String name) {
    if (_names.length >= _sums.length ||
        name.startsWith('count.') ||
        name.startsWith('mem.') ||
        name == 'gap' ||
        name == 'pace') {
      return _slots[name] = -1;
    }
    _names.add(name);
    return _slots[name] = _names.length - 1;
  }

  /// A frame shown of the plan [seq] (or a later one); [t] the game time
  /// now.
  void painted(int seq, double t) {
    final now = nowUs;
    if (pending && seq >= _target) _finish(now, t);
    _paintedUs = now;
  }

  // alloc: once per cut or switch
  void _finish(int now, double t) {
    _addAway(now);
    pending = false;
    final ms = (now - _fromUs - _awayUs) / 1000;
    final frozen = _frozenFromUs == 0
        ? ms
        : (now - _frozenFromUs - _awayUs) / 1000;
    final top = <(String, double)>[
      for (var i = 0; i < _names.length; i++)
        if (_sums[i] >= 1) (_names[i], _sums[i]),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    final mark = _mark, tally = _tally;
    final loads = mark == null || tally == null
        ? const <String, Object>{}
        : tally.since(mark);
    double r(double v) => double.parse(v.toStringAsFixed(1));
    // Without a run trace to take them (a capture), only the newest stay.
    if (finished.length >= 64) finished.removeAt(0);
    finished.add({
      'switch': _kind,
      'scene': _scene,
      't': double.parse(_t.toStringAsFixed(4)),
      'ms': r(ms),
      'frozen': r(frozen),
      'held': double.parse((t - _t).toStringAsFixed(4)),
      'ticks': _ticks,
      if (_awayUs > 0) 'away': r(_awayUs / 1000),
      'sections': {for (final (k, v) in top.take(12)) k: r(v)},
      'loads': loads,
    });
    if (ms < slowMs) return;
    _log(
      'slow switch: ${_kind == 'cut' ? 'cut' : 'scene switch'} at '
      '${_t.toStringAsFixed(3)} s in $_scene: ${ms.toStringAsFixed(0)} ms to '
      'its first frame (${frozen.toStringAsFixed(0)} ms frozen, $_ticks ticks, '
      'game held ${(t - _t).toStringAsFixed(2)} s); '
      '${[for (final (k, v) in top.take(8)) '$k ${v.toStringAsFixed(0)}'].join(', ')}; '
      'loads $loads',
    );
  }
}
