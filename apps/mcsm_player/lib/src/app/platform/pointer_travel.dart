// The game's cursor from the host pointer's travel, across the player's
// pointer warps. The exe re-reads the pointer at each frame's dispatch and
// re-centres it with SetCursorPos, so every stretch of travel counts once,
// in whole pixels over the render size (quirk
// Q-input-s2-reticle-pointer-speed). The port warps the host pointer only
// when the frame's answer reaches the UI, and pointer events the OS made
// before the warp arrive after it with pre-warp positions: an event's time
// against the warp's says which side of the warp its position is on.
//
// Pure Dart (no Flutter types), so tools can replay recorded runs with it.

/// A pointer position in view points, with the time of the event that
/// carried it (µs, the pointer events' clock).
typedef TravelPoint = ({double x, double y, int time});

/// The render area in view points (the game's screen in the window).
typedef TravelArea = ({double left, double top, double width, double height});

/// The game's cursor as the pointer travels: an anchor ties a game cursor
/// position to a pointer position, and the cursor is the anchor's position
/// plus the pointer's whole-pixel travel since.
///
/// Positions are kept in the frame of the latest known warp: a warp moves
/// the pointer from where it was to its target, so a position from before
/// the warp is shifted by the jump, and an event stamped before the warp
/// (arriving after it) is shifted too.
class PointerTravel {
  /// A warp's answer this far from the events' times is on another clock
  /// (a platform whose events carry no OS time): it is taken as untimed.
  static const maxClockGapUs = 10 * 1000 * 1000;

  /// Known timed warps a later-arriving event may still predate.
  final _warps = <({int time, double dx, double dy})>[];

  /// The latest timed warp's time.
  int _lastWarp = 0;

  TravelPoint? _last;
  TravelPoint? _sampled;
  bool _moved = false;

  /// The anchor: the game's cursor [_g] where the pointer was at [_v]
  /// (null: the pointer's own place, no offset; [_v] null with [_g] set:
  /// the next event's position).
  (double, double)? _g;
  TravelPoint? _v;

  /// The anchor's part of a device pixel carried from the last read (the
  /// OS keeps a pointer's sub-pixel travel across reads).
  double _cx = 0, _cy = 0;
  double _ratio = 1;
  int _warpId = 0;
  int _anchorWarp = 0;

  /// The latest event's position (in the latest warp's frame).
  TravelPoint? get last => _last;

  /// A pointer event at ([x], [y]) in view points, made at [time] µs.
  /// [back]: the pointer's first event after it was away (out of the view
  /// or the window not key), where it is now whatever its stamp: macOS's
  /// first events back can carry stamps from before warps made while the
  /// player heard nothing, and shifting them by those warps moved the
  /// cursor by all of them at once.
  void event(double x, double y, int time, {bool back = false}) {
    var px = x, py = y;
    if (back) {
      _warps.clear();
      if (time < _lastWarp) time = _lastWarp;
    }
    for (final w in _warps) {
      if (time < w.time) {
        px += w.dx;
        py += w.dy;
      }
    }
    // Events come in time order: no later one predates these.
    _warps.removeWhere((w) => w.time <= time);
    _last = (x: px, y: py, time: time);
    _moved = true;
    if (_g != null && _v == null) _v = _last;
  }

  /// The game reads the cursor (each frame's input is sent): the travel it
  /// will see is up to here. True when an event came since the last sample.
  bool sample() {
    if (!_moved) return false;
    _moved = false;
    _sampled = _last;
    return true;
  }

  /// The game set its cursor to ([x], [y]) (CursorSetPos) after reading it:
  /// travel since its read counts from there. Returns the id the warp's
  /// answer ([warped]) is given back with, when the host pointer follows.
  int set(double x, double y) {
    final s = _sampled, v = _v;
    if (_g != null && s != null && v != null) {
      final dx = (s.x - v.x) * _ratio + _cx;
      final dy = (s.y - v.y) * _ratio + _cy;
      _cx = dx - dx.floorToDouble();
      _cy = dy - dy.floorToDouble();
    } else {
      _cx = _cy = 0;
    }
    _g = (x, y);
    _v = _sampled;
    _anchorWarp = ++_warpId;
    return _warpId;
  }

  /// The host pointer was warped to ([tx], [ty]) for [set]'s [id]: at
  /// [time] µs it jumped there from ([fromX], [fromY]). Untimed (a
  /// platform that can't say), events after the warp's answer count from
  /// its target, as the pointer's place when it was asked.
  void warped(
    int id, {
    required double tx,
    required double ty,
    int? time,
    double? fromX,
    double? fromY,
  }) {
    final ref = _last?.time;
    final timed =
        time != null &&
        fromX != null &&
        fromY != null &&
        (ref == null || (time - ref).abs() < maxClockGapUs);
    if (!timed) {
      if (id == _anchorWarp && _g != null) {
        _v = (x: tx, y: ty, time: _last?.time ?? 0);
        _sampled = _v;
        _last = _v;
      }
      return;
    }
    if (time > _lastWarp) _lastWarp = time;
    final dx = tx - fromX, dy = ty - fromY;
    TravelPoint? shift(TravelPoint? p) => p == null || p.time >= time
        ? p
        : (x: p.x + dx, y: p.y + dy, time: p.time);
    _last = shift(_last);
    _sampled = shift(_sampled);
    _v = shift(_v);
    _warps.add((time: time, dx: dx, dy: dy));
  }

  /// The pointer's own place is the cursor (a visible cursor without
  /// warps sits under the pointer). The next [sample] reads it.
  void free() {
    _g = null;
    _v = null;
    _cx = _cy = 0;
    if (_last != null) _moved = true;
  }

  /// The pointer came back into the render area at its latest event: a
  /// cursor the game hides (mouse-look) keeps its place [gameCursor], the
  /// way back being no look input; otherwise ([gameCursor] null) it goes
  /// under the pointer.
  void reenter((double, double)? gameCursor) {
    _g = gameCursor;
    _v = gameCursor == null ? null : _last;
    _cx = _cy = 0;
  }

  /// The game's cursor (normalised, clamped to the area) for the latest
  /// event, in [area] at [pixelRatio] device pixels per point; null before
  /// any event. Anchored, the travel is counted in whole device pixels
  /// (the exe's GetCursorPos) and nothing is lost between reads.
  (double, double)? cursor(TravelArea area, double pixelRatio) {
    final p = _last;
    if (p == null) return null;
    _ratio = pixelRatio;
    final g = _g;
    final v = _v ?? p;
    if (g == null) {
      return (
        ((p.x - area.left) / area.width).clamp(0.0, 1.0),
        ((p.y - area.top) / area.height).clamp(0.0, 1.0),
      );
    }
    double travel(double a, double b, double carry, double size) =>
        ((a - b) * pixelRatio + carry).floorToDouble() / (size * pixelRatio);
    return (
      (g.$1 + travel(p.x, v.x, _cx, area.width)).clamp(0.0, 1.0),
      (g.$2 + travel(p.y, v.y, _cy, area.height)).clamp(0.0, 1.0),
    );
  }
}

/// The pointer moves that the player's own warps make the OS send. Windows
/// and X11 send a move to each warp's target, which carries no travel of
/// the hand, and macOS sends none. The game receives none of them as a
/// mouse move, which would take S2's pad mode away each time the game moves
/// its cursor by a stick, as in Ep201's build mode.
class WarpEcho {
  /// The warps' targets that wait for their move, the oldest first.
  final _targets = <(double, double)>[];

  /// The warps of a few frames can wait at once while the OS lags behind.
  static const _kept = 4;

  /// The host pointer was warped to ([x], [y]) in view points.
  void warped(double x, double y) {
    if (_targets.length == _kept) _targets.removeAt(0);
    _targets.add((x, y)); // alloc: a warp, at most once a frame
  }

  /// Whether a move to ([x], [y]) is the move of a waiting warp, within
  /// [tolerance] view points. The match and the warps before it stop
  /// waiting.
  bool take(double x, double y, {double tolerance = 1}) {
    for (var i = _targets.length - 1; i >= 0; i--) {
      final (tx, ty) = _targets[i];
      if ((x - tx).abs() <= tolerance && (y - ty).abs() <= tolerance) {
        _targets.removeRange(0, i + 1);
        return true;
      }
    }
    return false;
  }
}
