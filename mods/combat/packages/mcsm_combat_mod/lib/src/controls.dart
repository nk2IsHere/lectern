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

  /// The left and the right button of the mouse as held keys.
  static const attack = [1], guard = [2];
  static const slots = [0x31, 0x32, 0x33];

  /// The events of the mouse's wheel, up and down.
  static const wheelUp = 0x321, wheelDown = 0x322;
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

  /// Whether the button of the attack is down, and the second one, which uses the
  /// thing in the hands.
  bool attackHeld = false, guard = false;

  /// Whether the second button went down in this frame.
  bool uses = false;

  /// Whether the pad's trigger of the attack went down in this frame. The game
  /// has events for the other keys of it.
  bool trigger = false;
  bool _triggerHeld = false;

  /// The slot that the player chose in this frame, 1 for the sword, 2 for the bow
  /// and 3 for the blocks, or 0 for none.
  int slot = 0;

  /// How many slots the wheel or the bumpers of a pad go on in this frame, or back
  /// below 0.
  int turns = 0;
  int _wheel = 0;
  bool _backHeld = false, _onHeld = false;

  /// The speed of the look by the stick, which builds up.
  double _stickRight = 0, _stickDown = 0;

  /// Whether the last look came from the pad.
  bool byPad = false;

  /// Counts the turns of the wheel among the events that wait for the scripts.
  void look(GameSession s) {
    final waiting = s.input.queue;
    _wheel = 0;
    for (var i = 0; i < waiting.length; i++) {
      final code = waiting[i].code;
      if (code == FightKeys.wheelUp) _wheel--;
      if (code == FightKeys.wheelDown) _wheel++;
    }
  }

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
    var second = _isDown(keys, FightKeys.guard);
    slot = 0;
    for (var i = 0; i < FightKeys.slots.length; i++) {
      if (keys.contains(FightKeys.slots[i])) slot = i + 1;
    }
    var jumps = _isDown(keys, FightKeys.jump), shoots = false;
    var back = false, on = false;
    final dodges = _isDown(keys, FightKeys.dodge);
    final twice = _twice(dt);
    if (s.controls.pad case final pad?) {
      _readPad(pad, look, dt);
      if (pad.pressed(PadState.buttonA)) jumps = true;
      if (pad.pressed(PadState.buttonB)) sprint = dashes = true;
      back = pad.pressed(PadState.buttonLB);
      on = pad.pressed(PadState.buttonRB);
      // One axis has both triggers, the left one up and the right one down.
      const half = 32767.5;
      final both = (pad.z + 0.5) / half - 1;
      if (both > 0.35) second = true;
      if (both < -0.35) attackHeld = shoots = true;
    }
    uses = second && !guard;
    guard = second;
    trigger = shoots && !_triggerHeld;
    _triggerHeld = shoots;
    turns = _wheel;
    if (back && !_backHeld) turns--;
    if (on && !_onHeld) turns++;
    _wheel = 0;
    _backHeld = back;
    _onHeld = on;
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
      ..boolean(_backHeld)
      ..boolean(_onHeld)
      ..boolean(_triggerHeld)
      ..boolean(guard);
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
    _backHeld = r.boolean();
    _onHeld = r.boolean();
    _triggerHeld = r.boolean();
    guard = r.boolean();
  }
}
