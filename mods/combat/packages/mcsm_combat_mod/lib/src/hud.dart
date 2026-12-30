// The facts of a fight that its screen draws.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:lectern_mod/game.dart' show Agent;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_space/mcsm_space.dart' show SpaceBlocks;
import 'package:prismarine_math/clamp.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_ui/prismarine_ui.dart';

import 'blocks.dart';
import 'bridge.dart';
import 'fight.dart';
import 'foe.dart';
import 'friend.dart';
import 'gait.dart' show wrapAngle;
import 'hands.dart';
import 'outline.dart';
import 'sweep.dart';

/// The screen's name in the UI model.
const fightScreenName = 'fight';

/// Writes the facts of a fight into a UI model. The ages are in seconds by the
/// game's clock and stay at [FightHud.over] once a sign is over.
///
/// | Item | Keys |
/// |---|---|
/// | `aim` | `ready`, the share of the cooldown, `near`, whether an enemy is in the reach, and `hit`, the age of the last hit |
/// | `hand` | `bow`, whether the bow is in the hand, and `draw`, the power of the draw |
/// | `slot1` to `slot3` | the things that the player can take, the sword, the bow and the blocks: `icon`, the texture, `chosen`, whether it is in the hands, and `left`, the number of the blocks |
/// | `bar` | the share `left` of the stamina, `spent`, the share up to which the bar shows the last use, `tired` and `beat`, the age of that. It is there where the game has no bar of its own |
/// | `signs` | `strength` of the signs of an attack, 0 to 2 |
/// | `draw1` and `draw2` | `right` and `up`, the place of a bow that is drawn in the frame as shares of the way to it, and `close`, 0 to 1 as the arrow leaves |
/// | `crit` | `right` and `up` as above, the place of the last critical hit, and its `age` |
/// | `sweep` | `head`, the share of the way that the blade has done, up to [Sweep.end] while the trail goes out, and for each of [trail] places along it `ox` and `oy` with its number, the outer edge as `right` and `up` above, `ix` and `iy`, the inner one, and `v`, whether the player's body is not before it, 0 or 1 |
/// | `splinters` | `right` and `up` as above, the place of the last hit on the guard or of the player on an armour, its `age` and `parry`, whether that has sparks |
/// | `dust` | `right` and `up` as above, the place where the foot lands after a dodge, and its `age` |
/// | `friend1` to `friend3` | the way to a friend in need: `right` and `up` as above, the place over the head in the frame, or `way`, the angle to one outside of the frame, clockwise from ahead in radians, and `shown`, 0 to 1 |
/// | `mark` | `seen`, whether the enemy that the player shall hit is in the frame, `right` and `up` as above, the place over it, `way`, the angle to it, clockwise from ahead in radians, and `age`, the seconds since it has the mark |
/// | `block` | the place of the next block while the blocks are in the hand: `e0` to `e11`, for each edge a bit for each of its [OutlineSight.parts] that one sees, and `r0` to `r7` and `u0` to `u7`, the corners as `right` and `up` above. The corner i has the higher x, y and z with its bits 1, 2 and 4 |
/// | `hint` | `name`, the action that a hint is about, `text`, its words where the place has some of its own, its `age` and the seconds that are `left` of it |
/// | `warn1` and `warn2` | `way`, the angle of an attack from outside the frame, clockwise from ahead in radians, and `age`, the seconds since it began |
final class FightHud {
  final model = UiModel();

  /// The most warnings at once.
  static const warnings = 2;
  static const _names = ['warn1', 'warn2'], _draws = ['draw1', 'draw2'];
  static const _marks = ['friend1', 'friend2', 'friend3'];

  /// The seconds before a shot in which its star shows.
  static const _glint = 0.3;

  /// The age of a sign that is over.
  static const over = 1.0;

  double _clock = 0, _hit = over, _crit = over, _beat = 0, _spent = 1;
  int _hits = 0, _criticals = 0;

  /// Goes on with the ages of the signs.
  void _age(Fight f, double dt) {
    _hit = f.hits > _hits ? 0 : math.min(over, _hit + dt);
    _crit = f.criticals > _criticals ? 0 : math.min(over, _crit + dt);
    _hits = f.hits;
    _criticals = f.criticals;
    _beat = f.stamina.tired ? _beat + dt : 0;
    // What was used last goes out of the bar, faster the more it is.
    final left = f.stamina.share, more = _spent - left;
    _spent = math.max(left, _spent - math.max(0.25, more * 4) * dt);
  }

  /// The seconds since the last frame.
  double _step = 0;

  void show(GameSession s, Fight f, double clock) {
    _step = clampDouble(clock - _clock, 0, 0.1);
    _age(f, _step);
    _clock = clock;
    model
      ..clock = clock
      ..open(fightScreenName);
    if (f.stamina.values.ownBar) {
      _number('bar', 'left', f.stamina.share);
      _number('bar', 'spent', _spent);
      _number('bar', 'beat', _beat);
      _flag('bar', 'tired', f.stamina.tired);
    }
    _slots(s, f);
    _flag('hand', 'bow', f.hands.bowOut);
    _number('hand', 'draw', f.hands.power);
    _number('aim', 'ready', f.attack.sword.ready);
    _number('aim', 'hit', _hit);
    _flag('aim', 'near', f.target != null);
    if (_crit < over && _see(f, 'crit', f.critX, f.critY, f.critZ)) {
      _number('crit', 'age', _crit);
    } else if (model.get(fightScreenName, 'crit', 'age') != null) {
      model.removeItem(fightScreenName, 'crit');
    }
    // Sparks fly from an armour as from a parry.
    final guard = math.min(f.parry.sinceHit, f.hands.sinceBlock);
    final clank = f.sinceClank < guard;
    final parry = clank || f.parry.sinceHit < f.hands.sinceBlock;
    final since = clank ? f.sinceClank : guard;
    final yaw = f.gait.trunk;
    final bx = f.x + libm.sin(yaw) * 0.75 + libm.cos(yaw) * 0.35;
    final bz = f.z + libm.cos(yaw) * 0.75 - libm.sin(yaw) * 0.35;
    if (since < 0.4 &&
        (clank
            ? _see(f, 'splinters', f.clankX, f.clankY, f.clankZ)
            : _see(f, 'splinters', bx, f.feet.shown + 1.45, bz))) {
      _number('splinters', 'age', since);
      _flag('splinters', 'parry', parry);
    } else if (model.get(fightScreenName, 'splinters', 'age') != null) {
      model.removeItem(fightScreenName, 'splinters');
    }
    final d = f.dodge, land = d.sinceLand;
    if (land < 0.4 && _see(f, 'dust', d.landX, f.feet.shown + 0.08, d.landZ)) {
      _number('dust', 'age', land);
    } else if (model.get(fightScreenName, 'dust', 'age') != null) {
      model.removeItem(fightScreenName, 'dust');
    }
    _mark(f);
    final hint = f.hints.now;
    if (hint != null) {
      if (model.get(fightScreenName, 'hint', 'name') != hint) {
        model
          ..set(fightScreenName, 'hint', 'name', hint)
          ..set(
            fightScreenName,
            'hint',
            'text',
            hint == 'friends' ? f.friends.values.hint : null,
          );
      }
      _number('hint', 'age', f.hints.age);
      _number('hint', 'left', f.hints.left);
    } else if (model.get(fightScreenName, 'hint', 'name') != null) {
      model.removeItem(fightScreenName, 'hint');
    }
    final signs = f.signs;
    _number('signs', 'strength', signs);
    _sweep(f);
    _friends(f, signs > 0 ? f.friends.all : const []);
    _block(f);
    var n = 0, m = 0;
    for (var i = 0; i < f.foes.length && signs > 0; i++) {
      final foe = f.foes[i], k = foe.values;
      if (!foe.alive || foe.striking < 0) continue;
      // The seconds until the blow or the shot.
      final left = foe.leap == null
          ? (k.strike - foe.striking) / k.rate
          : foe.landsIn;
      if (left < 0) continue;
      final way = wrapAngle(
        f.follow.yaw - libm.atan2(foe.x - f.follow.x, foe.z - f.follow.z),
      );
      if (way.abs() >= f.lens.side) {
        if (n == warnings) continue;
        _number(_names[n], 'way', way);
        _number(_names[n], 'age', foe.striking / k.rate);
        n++;
      } else if (k.isFar && left <= _glint && m < warnings) {
        _draw(f, foe, _draws[m], 1 - left / _glint);
        m++;
      }
    }
    _drop(_names, 'way', n);
    _drop(_draws, 'right', m);
  }

  double _marked = 0;

  /// Notes where the enemy with a mark is, in the frame or outside of it.
  void _mark(Fight f) {
    final o = f.marked;
    _marked = o == null ? 0 : _marked + _step;
    if (o == null) {
      if (model.get(fightScreenName, 'mark', 'age') != null) {
        model.removeItem(fightScreenName, 'mark');
      }
      return;
    }
    final way = wrapAngle(
      f.follow.yaw - libm.atan2(o.x - f.follow.x, o.z - f.follow.z),
    );
    final high = o.y + o.values.height + 0.4;
    final sees = way.abs() < f.lens.side && _look(f, o.x, high, o.z);
    _number('mark', 'age', _marked);
    _flag('mark', 'seen', sees);
    _number('mark', 'way', way);
    if (!sees) return;
    _number('mark', 'right', _right);
    _number('mark', 'up', _up);
  }

  /// The places along the trail of a sweep.
  static const trail = 17;

  /// The names of the values of a place, by their first letters and its number.
  // alloc: once per isolate
  static final _trail = [
    for (final n in const ['ox', 'oy', 'ix', 'iy', 'v'])
      [for (var i = 0; i < trail; i++) '$n$i'],
  ];

  /// Notes where the frame shows the trail of the sweep.
  void _sweep(Fight f) {
    final s = f.attack.sweep, c = f.follow;
    if (!s.shows) {
      if (model.get(fightScreenName, 'sweep', 'head') != null) {
        model.removeItem(fightScreenName, 'sweep');
      }
      return;
    }
    _number('sweep', 'head', s.head);
    for (var i = 0; i < trail; i++) {
      final u = i / (trail - 1),
          a = s.face + s.side * (u - 0.5) * s.values.angle;
      final sn = libm.sin(a), cs = libm.cos(a);
      final y = f.feet.shown + 1.2 - 0.2 * u;
      final far = 1.9, near = far - 0.3 * libm.sin(math.pi * u);
      _place(f, f.x + sn * far, y, f.z + cs * far, _trail[0][i], _trail[1][i]);
      _place(
        f,
        f.x + sn * near,
        y,
        f.z + cs * near,
        _trail[2][i],
        _trail[3][i],
      );
      // The body of the player hides what is behind it.
      final dx = f.x + sn * far - c.x, dz = f.z + cs * far - c.z;
      final px = f.x - c.x, pz = f.z - c.z;
      final t = (px * dx + pz * dz) / (dx * dx + dz * dz);
      final ex = px - dx * t, ez = pz - dz * t;
      final h = c.y + (y - c.y) * t - f.feet.shown;
      final hidden = t < 1 && ex * ex + ez * ez < 0.1 && h < 1.95;
      _number('sweep', _trail[4][i], hidden ? 0 : 1);
    }
  }

  void _place(Fight f, double x, double y, double z, String kx, String ky) {
    if (!_look(f, x, y, z)) return;
    _number('sweep', kx, _right);
    _number('sweep', ky, _up);
  }

  /// How far each mark of a friend has come, and the strength of the marks in the
  /// frame beside the first one.
  final _comes = Float64List(_marks.length);
  static const _others = 0.47;

  /// Notes the ways to the friends [all] who need help. In the frame one of them
  /// is the first, the one before the middle of the view or else the nearest.
  void _friends(Fight f, List<Friend> all) {
    var first = -1;
    var least = double.infinity;
    for (var i = 0; i < _marks.length; i++) {
      if (i >= all.length || !_wayTo(f, all[i], _marks[i])) {
        _comes[i] = 0;
        if (model.get(fightScreenName, _marks[i], 'shown') == null) continue;
        model.removeItem(fightScreenName, _marks[i]);
        continue;
      }
      if (model.get(fightScreenName, _marks[i], 'way') != null) continue;
      final dx = all[i].x - f.x, dz = all[i].z - f.z;
      final far = _right.abs() < 0.1 ? _right.abs() : 1 + dx * dx + dz * dz;
      if (far >= least) continue;
      least = far;
      first = i;
    }
    for (var i = 0; i < _marks.length; i++) {
      if (i >= all.length || !_inNeed(all[i])) continue;
      final away = model.get(fightScreenName, _marks[i], 'way') != null;
      final to = away || i == first ? 1.0 : _others;
      final step = _step * 4, now = _comes[i];
      _comes[i] = now < to
          ? math.min(to, now + step)
          : math.max(to, now - step);
      _number(_marks[i], 'shown', _comes[i]);
    }
  }

  static bool _inNeed(Friend o) =>
      o.state == FriendState.needs && o.agent != null;

  /// Notes the way to the friend [o] who needs help. False for one without a mark.
  bool _wayTo(Fight f, Friend o, String item) {
    if (!_inNeed(o)) return false;
    if (_look(f, o.x, o.feet.y + 2.45, o.z) &&
        _right.abs() < _edge * 16 / 9 &&
        _up.abs() < _edge) {
      _drops(item, 'way');
      _number(item, 'right', _right);
      _number(item, 'up', _up);
      return true;
    }
    _drops(item, 'right');
    _number(
      item,
      'way',
      wrapAngle(f.follow.yaw - libm.atan2(o.x - f.follow.x, o.z - f.follow.z)),
    );
    return true;
  }

  static const _slotNames = ['slot1', 'slot2', 'slot3'];

  /// The picture of the weapon, which the scripts give to the game's own icon, and
  /// the count of its changes by then.
  String _weapon = '';
  int _changes = -1;

  void _pictureOf(GameSession s, Agent at) {
    final own = s.textureOverridesOf(at.live), n = own?.version ?? 0;
    if (n == _changes) return;
    _changes = n;
    _weapon = own?.textureFor(at.name) ?? at.name;
  }

  /// Notes the things that the player can take.
  void _slots(GameSession s, Fight f) {
    final h = f.hands, at = s.named(f.values.names.icon);
    if (at != null) _pictureOf(s, at);
    for (var i = 0; i < _slotNames.length; i++) {
      final n = i + 1, item = _slotNames[i];
      if (!h.has(n) || at == null) {
        if (model.get(fightScreenName, item, 'icon') == null) continue;
        model.removeItem(fightScreenName, item);
        continue;
      }
      final icon = switch (n) {
        Hands.sword => _weapon,
        Hands.bow => f.values.bow.icon,
        _ => f.blocks.values.icon,
      };
      if (model.get(fightScreenName, item, 'icon') != icon) {
        model.set(fightScreenName, item, 'icon', icon);
      }
      _flag(item, 'chosen', h.slot == n);
      if (n == Hands.building) _number(item, 'left', f.blocks.left + 0.0);
    }
  }

  static const _rights = ['r0', 'r1', 'r2', 'r3', 'r4', 'r5', 'r6', 'r7'];
  static const _ups = ['u0', 'u1', 'u2', 'u3', 'u4', 'u5', 'u6', 'u7'];

  /// The two corners of each edge of a cube, those along x, y and z.
  static const edges = [
    (0, 1), (2, 3), (4, 5), (6, 7), //
    (0, 2), (1, 3), (4, 6), (5, 7), (0, 4), (1, 5), (2, 6), (3, 7),
  ];

  /// Notes the outline of the place of the next block.
  void _block(Fight f) {
    final b = f.blocks, g = b.space;
    if (b.aims && g != null && _outline(f, g, b)) return;
    if (model.get(fightScreenName, 'block', 'e0') == null) return;
    model.removeItem(fightScreenName, 'block');
  }

  bool _outline(Fight f, SpaceBlocks g, Blocks b) {
    final x = g.xOf(b.tx), y = g.yOf(b.ty), z = g.zOf(b.tz), c = f.follow;
    for (var i = 0; i < 8; i++) {
      final seen = _look(
        f,
        _edge3(i & 1, x),
        _edge3(i & 2, y),
        _edge3(i & 4, z),
      );
      if (!seen) return false;
      _number('block', _rights[i], _right);
      _number('block', _ups[i], _up);
    }
    // An edge shows when one of its two sides looks at the camera.
    final lx = c.x < x, hx = c.x > x + 1, ly = c.y < y, hy = c.y > y + 1;
    final lz = c.z < z, hz = c.z > z + 1;
    for (var i = 0; i < 12; i++) {
      final e = i < 4 ? i * 2 : (i < 8 ? (i & 1) | (i & 2) << 1 : i & 3);
      final sx = i >= 4 && (e & 1 == 0 ? lx : hx);
      final sy = (i < 4 || i >= 8) && (e & 2 == 0 ? ly : hy);
      final sz = i < 8 && (e & 4 == 0 ? lz : hz);
      final to = i < 4 ? e | 1 : (i < 8 ? e | 2 : e | 4);
      final bits = !sx && !sy && !sz
          ? 0
          : _sight.of(
              f,
              g.grid,
              _edge3(e & 1, x),
              _edge3(e & 2, y),
              _edge3(e & 4, z),
              _edge3(to & 1, x),
              _edge3(to & 2, y),
              _edge3(to & 4, z),
            );
      _number('block', _edges[i], bits + 0.0);
    }
    return true;
  }

  final _sight = OutlineSight();

  /// The way of the outline off the block and its neighbours.
  static const _off = 0.004;

  /// The place along an axis of a corner with or without the bit [high] of a block
  /// that begins at [from].
  static double _edge3(int high, double from) =>
      high == 0 ? from - _off : from + 1 + _off;

  static const _edges = [
    ...['e0', 'e1', 'e2', 'e3', 'e4', 'e5'],
    ...['e6', 'e7', 'e8', 'e9', 'e10', 'e11'],
  ];

  /// The edge of the frame within which a place counts as seen, in the shares of
  /// a view of 45 degrees from top to bottom.
  static const _edge = 0.37;

  void _drops(String item, String key) {
    if (model.get(fightScreenName, item, key) == null) return;
    model.removeItem(fightScreenName, item);
  }

  /// Notes where the frame shows the bow of [foe].
  void _draw(Fight f, Foe foe, String item, double close) {
    final to = foe.faces;
    final x = foe.x + libm.sin(to) * 0.45, z = foe.z + libm.cos(to) * 0.45;
    final y = foe.feet.shown + foe.values.height * 0.7;
    if (_see(f, item, x, y, z)) _number(item, 'close', close);
  }

  /// Notes where the frame shows the place [x], [y], [z]. False for one behind
  /// the camera.
  bool _see(Fight f, String item, double x, double y, double z) {
    if (!_look(f, x, y, z)) return false;
    _number(item, 'right', _right);
    _number(item, 'up', _up);
    return true;
  }

  double _right = 0, _up = 0;

  /// Finds the shares of the way to the place [x], [y], [z] that it lies to the
  /// right and up in the frame.
  bool _look(Fight f, double x, double y, double z) {
    final c = f.follow, dx = x - c.x, dy = y - c.y, dz = z - c.z;
    final sy = libm.sin(c.yaw), cy = libm.cos(c.yaw);
    final sp = libm.sin(c.tilt), cp = libm.cos(c.tilt);
    // The right side is -x for a view along +z, and a tilt looks down.
    final ahead = dx * sy + dz * cy, right = dz * sy - dx * cy;
    final depth = ahead * cp - dy * sp;
    if (depth < 0.5) return false;
    final k = f.lens.scale / depth;
    _right = right * k;
    _up = (ahead * sp + dy * cp) * k;
    return true;
  }

  void _drop(List<String> names, String key, int from) {
    for (var i = from; i < warnings; i++) {
      if (model.get(fightScreenName, names[i], key) == null) return;
      model.removeItem(fightScreenName, names[i]);
    }
  }

  void hide(double clock) {
    model
      ..clock = clock
      ..close(fightScreenName);
  }

  void _flag(String item, String key, bool v) {
    if (model.get(fightScreenName, item, key) == v) return;
    model.set(fightScreenName, item, key, v);
  }

  /// Sets a number. It is boxed only when it changed.
  void _number(String item, String key, double v) {
    final now = model.get(fightScreenName, item, key);
    if (now is double && now == v) return;
    // alloc: a changed number only
    model.set(fightScreenName, item, key, v);
  }
}
