// The shots of a scene that have values of their own. A cutscene moves one
// camera from place to place, so that a shot has no name in the game. It is
// known by the place to which the camera cuts. A case of a scene holds for all
// shots while one of some things is in it, while the camera stands on some
// ground or while the player fights in it with the mod Free Combat.
import 'dart:math' as math;

import 'package:mcsm_look/mcsm_look.dart';

/// The start of a shot, the camera's agent with its place and the direction in
/// which it looks, `x y z` each in the game's world.
class ShotStart {
  const ShotStart(this.camera, this.at, this.toward);
  final String camera;
  final List<double> at, toward;

  /// Reads the start from the entry [own] of a shot, or null for an entry
  /// without one.
  static ShotStart? of(Object? own) {
    if (own is! Map) return null;
    final at = _three(own['at']), toward = _three(own['toward']);
    return at == null || toward == null
        ? null
        : ShotStart('${own['camera']}', at, toward);
  }

  static List<double>? _three(Object? v) => switch (v) {
    [final num x, final num y, final num z] => [
      x.toDouble(),
      y.toDouble(),
      z.toDouble(),
    ],
    _ => null,
  };

  /// The entry that [of] reads.
  Map<String, Object> toMap() => {
    'camera': camera,
    'at': [for (final v in at) _short(v)],
    'toward': [for (final v in toward) _short(v)],
  };

  static double _short(double v) => (v * 100).roundToDouble() / 100;
}

/// When a case of a scene holds. With more than one condition, all must be true.
class LookCase {
  const LookCase(this.names, this.within, {this.fight = false});

  /// The patterns of the names of agents, of which one must be visible, or
  /// null for a case without them.
  final List<RegExp>? names;

  /// The ground on which the camera must stand, its least and its greatest x
  /// and z, or null for a case without it.
  final ({double x0, double z0, double x1, double z1})? within;

  /// Whether the case holds in a free fight alone.
  final bool fight;

  /// The property of the camera's agent that is 1 while a free fight runs
  /// (the mod Free Combat, stage.dart).
  static const fightKey = 'Free Combat';

  /// Reads the case from the entry [own], or null for an entry of another kind.
  static LookCase? of(Object? own) {
    if (own is! Map) return null;
    final names = switch (own['while']) {
      final List<Object?> v => [
        for (final n in v)
          RegExp('^${'$n'.split('*').map(RegExp.escape).join('.*')}\$'),
      ],
      _ => null,
    };
    final within = switch (own['within']) {
      [final num x0, final num z0, final num x1, final num z1] => (
        x0: x0.toDouble(),
        z0: z0.toDouble(),
        x1: x1.toDouble(),
        z1: z1.toDouble(),
      ),
      _ => null,
    };
    final fight = own['fight'] == true;
    return names == null && within == null && !fight
        ? null
        : LookCase(names, within, fight: fight);
  }

  /// Whether the case holds with [agents], the camera at [at], `x y z`, and a
  /// free [fight].
  bool holds(
    Iterable<SceneAgent> agents,
    List<double>? at, {
    bool fight = false,
  }) {
    if (this.fight && !fight) return false;
    if (within case final w?) {
      if (at == null || at[0] < w.x0 || at[0] > w.x1) return false;
      if (at[2] < w.z0 || at[2] > w.z1) return false;
    }
    final names = this.names;
    return names == null ||
        agents.any((a) => a.visible && names.any((n) => n.hasMatch(a.name)));
  }
}

/// The names of shots. The shot 2 of `adv_theEnd` is `adv_theEnd/2`, which
/// stands among the scenes in the files.
abstract final class LookShots {
  static String nameOf(String scene, String shot) => '$scene/$shot';

  /// The scene of the entry [name].
  static String sceneOf(String name) => name.split('/').first;

  static bool isShot(String name) => name.contains('/');

  /// The entry of the shot or the case on the screen, or null for the scene's
  /// own values.
  static String? shown;

  // alloc-cold: once per cut of a scene with cases
  /// Returns the first of [cases] that holds with [agents], the camera at [at]
  /// and a free [fight], or null.
  static String? caseOf(
    Map<String, LookCase> cases,
    Iterable<SceneAgent> agents,
    List<double>? at, {
    bool fight = false,
  }) {
    for (final MapEntry(:key, :value) in cases.entries) {
      if (value.holds(agents, at, fight: fight)) return key;
    }
    return null;
  }

  /// The farthest place in metres and the largest turn at which a cut is still
  /// the start of a stored shot. The first frame that is drawn after a cut is
  /// a few steps of the game late now and then.
  static const _farthest = 3.0;
  static final _leastDot = math.cos(15 * math.pi / 180);

  /// Returns the name among [shots] that starts closest to the place [place]
  /// of [camera], `x y z` and its direction, or null when none does.
  static String? find(
    Map<String, ShotStart> shots,
    String camera,
    List<double> place,
  ) {
    String? found;
    var least = _farthest;
    for (final MapEntry(:key, value: s) in shots.entries) {
      if (s.camera != camera) continue;
      var far = 0.0, dot = 0.0;
      for (var i = 0; i < 3; i++) {
        final d = s.at[i] - place[i];
        far += d * d;
        dot += s.toward[i] * place[3 + i];
      }
      far = math.sqrt(far);
      if (far > least || dot < _leastDot) continue;
      least = far;
      found = key;
    }
    return found;
  }
}

/// Follows the camera of the shown scene and names the shot on the screen.
class ShotWatch {
  // alloc: once per scene
  final _cut = CameraCut();
  String? _scene;

  /// The place to which the camera cut last.
  ShotStart? start;

  /// Takes the camera of the next frame. Returns true when a shot starts.
  bool next(
    String scene,
    String camera,
    double x,
    double y,
    double z,
    double fx,
    double fy,
    double fz,
  ) {
    final cut = _cut.nextAt(camera, x, y, z, fx, fy, fz);
    if (!cut && scene == _scene) return false;
    _begin(scene);
    return true;
  }

  /// The same for the game's camera [c].
  bool nextOf(String scene, CameraState c) {
    final cut = _cut.next(c);
    if (!cut && scene == _scene) return false;
    _begin(scene);
    return true;
  }

  // alloc-cold: once per cut
  void _begin(String scene) {
    _scene = scene;
    final p = _cut.place;
    start = ShotStart(_cut.agent!, p.sublist(0, 3), p.sublist(3, 6));
  }
}
