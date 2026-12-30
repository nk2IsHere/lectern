// The player's input to a fight, read from what the route records: the held
// keys, the pad and the cursor.
import 'dart:math' as math;

import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import 'gait.dart' show rootOf;
import 'values.dart';

/// The keys of the game for a fight, as Windows numbers them. The player binds
/// the keyboard to them on the Controls page.
abstract final class FightKeys {
  static const forward = [0x57, 0x26], back = [0x53, 0x28];
  static const left = [0x41, 0x25], right = [0x44, 0x27];
  static const sprint = [0x10, 0xa0, 0xa1], jump = [0x20];

  /// The code of the dodge alone, which another key of the keyboard has.
  static const dodge = [0x43];

  /// The key that builds.
  static const build = [0x45];

  /// The left and the right button of the mouse as held keys.
  static const attack = [1], guard = [2];
  static const slots = [0x31, 0x32];
}

/// The input of one frame.
final class FightControls {
  final travel = CursorTravel();

  /// The way that the player wants to go, seen from the camera, to the right
  /// and forward. Its length is at most 1.
  double right = 0, forward = 0;

  /// The turn of the look in this frame in radians, to the right and down.
  double lookRight = 0, lookDown = 0;

  bool sprint = false;

  /// Whether the button that dodges and sprints went down in this frame. Held, it
  /// is the [sprint].
  bool dash = false;
  bool _dashHeld = false;

  /// Whether the player pressed the jump in this frame.
  bool jump = false;
  bool _jumpHeld = false;

  /// Whether the player pressed the dodge in this frame. With [taps] a second
  /// press of a way to a side or back soon after the first one counts too.
  bool dodge = false;
  bool _dodgeHeld = false;
  bool taps = false;

  /// The way of the last press for the taps, 1 left, 2 right, 3 back and 0 none,
  /// and the seconds since it.
  int _tap = 0, _tapHeld = 0;
  double _sinceTap = 9;

  /// Whether the buttons of the attack and of the shield or the draw are down.
  bool attackHeld = false, guard = false;

  /// Whether the pad's trigger of the attack went down in this frame. The game
  /// has events for the other keys of it.
  bool trigger = false;
  bool _triggerHeld = false;

  /// Whether the key that builds is down, and whether it went down in this frame.
  bool build = false, builds = false;

  /// The slot that the player chose in this frame, 1 for the sword and 2 for the
  /// bow, or 0 for none. A pad changes to the other one with [swaps].
  int slot = 0;
  bool swaps = false, _swapHeld = false;

  /// The speed of the look by the stick, which builds up.
  double _stickRight = 0, _stickDown = 0;

  /// Whether the last look came from the pad.
  bool byPad = false;

  /// Reads the input of the frame of [dt] seconds.
  void read(GameSession s, LookValues look, double dt) {
    final keys = s.controls.keysDown;
    right =
        (_isDown(keys, FightKeys.right) ? 1.0 : 0.0) -
        (_isDown(keys, FightKeys.left) ? 1.0 : 0.0);
    forward =
        (_isDown(keys, FightKeys.forward) ? 1.0 : 0.0) -
        (_isDown(keys, FightKeys.back) ? 1.0 : 0.0);
    sprint = _isDown(keys, FightKeys.sprint);
    var dashes = sprint;
    travel.take(s);
    lookRight = travel.right * look.mouse;
    lookDown = travel.down * look.mouse;
    if (lookRight != 0 || lookDown != 0) byPad = false;
    attackHeld = _isDown(keys, FightKeys.attack);
    guard = _isDown(keys, FightKeys.guard);
    var held = _isDown(keys, FightKeys.build);
    slot = 0;
    for (var i = 0; i < FightKeys.slots.length; i++) {
      if (keys.contains(FightKeys.slots[i])) slot = i + 1;
    }
    var jumps = _isDown(keys, FightKeys.jump), swap = false, shoots = false;
    final dodges = _isDown(keys, FightKeys.dodge);
    final twice = _twice(dt);
    if (s.controls.pad case final pad?) {
      _readPad(pad, look, dt);
      if (pad.pressed(PadState.buttonA)) jumps = true;
      if (pad.pressed(PadState.buttonB)) sprint = dashes = true;
      if (pad.pressed(PadState.buttonX)) held = true;
      swap = pad.pressed(PadState.buttonLB) || pad.pressed(PadState.buttonRB);
      // One axis has both triggers, the left one up and the right one down.
      const half = 32767.5;
      final both = (pad.z + 0.5) / half - 1;
      if (both > 0.35) guard = true;
      if (both < -0.35) attackHeld = shoots = true;
    }
    builds = held && !build;
    build = held;
    trigger = shoots && !_triggerHeld;
    _triggerHeld = shoots;
    swaps = swap && !_swapHeld;
    _swapHeld = swap;
    jump = jumps && !_jumpHeld;
    _jumpHeld = jumps;
    dodge = dodges && !_dodgeHeld || twice;
    _dodgeHeld = dodges;
    dash = dashes && !_dashHeld;
    _dashHeld = dashes;
    final length = rootOf(right * right + forward * forward);
    if (length > 1) {
      right /= length;
      forward /= length;
    }
  }

  static bool _isDown(Set<int> keys, List<int> of) {
    for (var i = 0; i < of.length; i++) {
      if (keys.contains(of[i])) return true;
    }
    return false;
  }

  /// Whether the player pressed a way of the keys twice.
  bool _twice(double dt) {
    _sinceTap = math.min(9, _sinceTap + dt);
    final now = right < 0
        ? 1
        : right > 0
        ? 2
        : forward < 0
        ? 3
        : 0;
    if (now == _tapHeld) return false;
    _tapHeld = now;
    if (now == 0) return false;
    final again = now == _tap && _sinceTap < 0.28;
    _tap = again ? 0 : now;
    _sinceTap = 0;
    return again && taps;
  }

  void _readPad(PadState pad, LookValues look, double dt) {
    final lx = _axis(pad.lx), ly = -_axis(pad.ly);
    final walk = rootOf(lx * lx + ly * ly);
    if (walk > _dead) {
      final k = math.min(1.0, (walk - _dead) / (0.95 - _dead)) / walk;
      right += lx * k;
      forward += ly * k;
    }
    if (pad.pressed(PadState.buttonL3)) sprint = true;
    final rx = _axis(pad.rx), ry = _axis(pad.ry);
    final turn = rootOf(rx * rx + ry * ry);
    var wantRight = 0.0, wantDown = 0.0;
    if (turn > _dead) {
      byPad = true;
      final t = math.min(1.0, (turn - _dead) / (0.97 - _dead));
      final k = t * rootOf(t) / turn;
      wantRight = rx * k * look.stick;
      wantDown = ry * k * look.stick * 0.6;
    }
    // A stick that is let go stops at once, and one that is pushed builds up.
    _stickRight = _toward(_stickRight, wantRight, dt);
    _stickDown = _toward(_stickDown, wantDown, dt);
    lookRight += _stickRight * dt;
    lookDown += _stickDown * dt;
  }

  static double _toward(double from, double to, double dt) =>
      to.abs() < from.abs()
      ? to
      : from + (to - from) * math.min<double>(1, dt / 0.09);

  /// The way of an axis of a stick, -1 to 1.
  static double _axis(int v) => (v + 0.5) / 32767.5 - 1;

  static const _dead = 0.16;

  void snapWrite(SnapWriter w) {
    travel.snapWrite(w);
    w
      ..f64(_stickRight)
      ..f64(_stickDown)
      ..boolean(byPad)
      ..f64(_sinceTap)
      ..int_(_tap)
      ..int_(_tapHeld)
      ..boolean(_dodgeHeld)
      ..boolean(_dashHeld)
      ..boolean(_jumpHeld)
      ..boolean(_swapHeld)
      ..boolean(_triggerHeld)
      ..boolean(build);
  }

  void snapRead(SnapReader r) {
    travel.snapRead(r);
    _stickRight = r.f64();
    _stickDown = r.f64();
    byPad = r.boolean();
    _sinceTap = r.f64();
    _tap = r.int_();
    _tapHeld = r.int_();
    _dodgeHeld = r.boolean();
    _dashHeld = r.boolean();
    _jumpHeld = r.boolean();
    _swapHeld = r.boolean();
    _triggerHeld = r.boolean();
    build = r.boolean();
  }
}
