// The calls of the part `camera` in the `Player` table: `Player.Camera` and
// `Player.Look`.
import 'dart:ui' show Color;

import 'package:mcsm_game/mcsm_game.dart'
    show CameraCurve, CameraShift, luaText;
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';

import '../../launch/graphics_options.dart' show graphicsOptions;
import 'player_api.dart' show needPart;
import 'player_scripts.dart';
import 'script_look.dart';

/// The largest distance and turn of an eased cut without a value of the mod.
const _easeDistance = 5.0, _easeAngle = 180.0;

/// Adds `Camera` and `Look` to the table [t] of [r].
void lookCalls(PlayerScripts scripts, ScriptRun r, LuaTable t) {
  final camera = LuaTable(), look = LuaTable();
  t
    ..set('Camera', camera)
    ..set('Look', look);
  void fn(LuaTable t, String group, String name, LuaCFunction f) => t.set(
    name,
    LuaNative((L) {
      needPart(L, r, 'camera', '$group.$name');
      if (scripts.session == null) {
        L.luaError(
          'Player.$group.$name: no episode runs. Call it in the event '
          'session',
        );
      }
      return f(L);
    }, '$group.$name'),
  );

  fn(camera, 'Camera', 'Ease', (L) {
    final seconds = _number(L, 1, 0, 0, 10, 'Camera.Ease');
    final name = L.arg(2) == null ? 'smooth' : luaText(L.checkString(2));
    final curve = CameraCurve.values.asNameMap()[name];
    if (curve == null) {
      L.luaError(
        "Player.Camera.Ease: there is no curve '$name'. The curves are "
        '${CameraCurve.values.map((c) => c.name).join(', ')}',
      );
    }
    final distance = _number(L, 3, _easeDistance, 0, 1e4, 'Camera.Ease');
    final angle = _number(L, 4, _easeAngle, 0, 180, 'Camera.Ease');
    scripts.look.change(r).ease = seconds == 0
        ? null
        : (seconds: seconds, curve: curve, distance: distance, angle: angle);
    return 0;
  });
  fn(camera, 'Camera', 'Offset', (L) {
    final v = _fields(L, const {
      'right': (-1e4, 1e4),
      'up': (-1e4, 1e4),
      'forward': (-1e4, 1e4),
      'yaw': (-180, 180),
      'pitch': (-90, 90),
      'roll': (-180, 180),
      'fov': (-120, 120),
    }, 'Camera.Offset');
    scripts.look.change(r).offset = v == null
        ? null
        : CameraShift(
            right: v['right'] ?? 0,
            up: v['up'] ?? 0,
            forward: v['forward'] ?? 0,
            yaw: v['yaw'] ?? 0,
            pitch: v['pitch'] ?? 0,
            roll: v['roll'] ?? 0,
            fov: v['fov'] ?? 0,
          );
    return 0;
  });
  fn(look, 'Look', 'Set', (L) {
    final name = luaText(L.checkString(1));
    final option = graphicsOptions
        .where((o) => o.label.toLowerCase() == name.toLowerCase())
        .firstOrNull;
    if (option == null) {
      L.luaError(
        "Player.Look.Set: there is no option '$name'. The options are "
        '${graphicsOptions.map((o) => o.label).join(', ')}',
      );
    }
    final options = scripts.look.change(r).options;
    if (L.arg(2) == null) {
      options.remove(option.key);
      return 0;
    }
    final value = luaText(L.checkString(2));
    final choice = option.choices
        .where((c) => c.$2.toLowerCase() == value.toLowerCase())
        .firstOrNull;
    if (choice == null) {
      L.luaError(
        "Player.Look.Set: ${option.label} has no '$value'. Its values are "
        '${option.choices.map((c) => c.$2).join(', ')}',
      );
    }
    options[option.key] = choice.$1?.toString();
    return 0;
  });
  fn(look, 'Look', 'Grade', (L) {
    var tint = const Color(0xFFFFFFFF);
    final v = _fields(
      L,
      const {'exposure': (-8, 8), 'contrast': (0, 4), 'saturation': (0, 4)},
      'Look.Grade',
      others: {'tint': (v) => tint = _color(L, v, 'Look.Grade')},
    );
    scripts.look.change(r).grade = v == null
        ? null
        : FrameGrade(
            exposure: v['exposure'] ?? 0,
            contrast: v['contrast'] ?? 1,
            saturation: v['saturation'] ?? 1,
            tint: tint,
          );
    return 0;
  });
  fn(look, 'Look', 'Fade', (L) {
    final seconds = _number(L, 1, 0, 0, 60, 'Look.Fade');
    final color = L.arg(2);
    final l = scripts.look.change(r);
    if (color == null) {
      l.fadeIn(seconds, 0);
    } else {
      l
        ..fadeColor = _color(L, color, 'Look.Fade')
        ..fadeIn(seconds, 1);
    }
    return 0;
  });
}

/// The number of argument [n], or [or] without one.
double _number(
  LuaThread L,
  int n,
  double or,
  double min,
  double max,
  String call,
) {
  if (L.arg(n) == null) return or;
  final v = L.checkNumber(n);
  if (!(v >= min && v <= max)) {
    L.luaError(
      'Player.$call: the value $n has to be from ${_short(min)} to '
      '${_short(max)}',
    );
  }
  return v;
}

String _short(double v) => v == v.roundToDouble() ? '${v.round()}' : '$v';

/// The numbers of the table in the first argument by their names in
/// [ranges], or null without a table. [others] take the other fields.
Map<String, double>? _fields(
  LuaThread L,
  Map<String, (double, double)> ranges,
  String call, {
  Map<String, void Function(Object?)> others = const {},
}) {
  final t = L.arg(1);
  if (t == null) return null;
  if (t is! LuaTable) L.typeErrorArg(1, 'table');
  final out = <String, double>{};
  final given = jsonOfLua(L, t, 'Player.$call');
  // A table without a field is an empty list.
  if (given is! Map<String, Object?>) return out;
  for (final MapEntry(:key, :value) in given.entries) {
    if (others[key] case final take?) {
      take(value);
      continue;
    }
    final range = ranges[key];
    if (range == null) {
      L.luaError(
        "Player.$call: there is no field '$key'. The fields are "
        '${[...ranges.keys, ...others.keys].join(', ')}',
      );
    }
    final v = value is num ? value.toDouble() : double.nan;
    if (!(v >= range.$1 && v <= range.$2)) {
      L.luaError(
        "Player.$call: '$key' has to be a number from ${_short(range.$1)} to "
        '${_short(range.$2)}',
      );
    }
    out[key] = v;
  }
  return out;
}

/// A colour as a text such as `#ffcc00`.
Color _color(LuaThread L, Object? v, String call) {
  final text = v is String ? luaText(v) : '';
  final hex = RegExp(r'^#([0-9a-fA-F]{6})$').firstMatch(text)?[1];
  if (hex == null) {
    L.luaError("Player.$call: a colour is a text such as '#ffcc00'");
  }
  return Color(0xFF000000 | int.parse(hex, radix: 16));
}
