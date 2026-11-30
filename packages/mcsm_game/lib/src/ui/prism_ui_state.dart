// The game's side of the UI that the player's widgets draw, after the
// Flutter UI design in docs/superpowers/specs. It holds the UI model that
// the mod's Lua fills through PrismUI and its bindings to the hidden UI
// scenes, the Lua functions that take each screen's input and the input
// the host posted for the next tick.
import 'dart:io';

import 'package:mcsm_chore/mcsm_chore.dart' show Controller;
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_snap/prismarine_snap.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

import '../lua/lua_text.dart';
import '../lua/objects.dart' show symbolOfLua;
import '../session/session.dart';
import 'ui_agent_binding.dart';
import 'ui_place.dart';
import 'ui_scene_mirror.dart';

/// What a binding reads each frame.
enum UiBindKind {
  /// An agent's property as a number, a bool, a string or one component
  /// of a vector.
  prop,

  /// The text the agent shows (its dialog text, else "Text String").
  text,

  /// Whether the agent is shown, its "Runtime: Visible".
  visible,

  /// A chore controller's time as a share of its length, 0 to 1.
  progress,

  /// An agent whole: its visibility, place, box, look and text under the
  /// keys of [UiAgentBinding].
  agent,

  /// A chore by its name: whether it plays, its time and length
  /// ([UiChoreBinding]).
  chore,

  /// Whether the agent draws: [agentShown].
  shown,

  /// The agent's place on screen: [agentPlace], `component` 1 to 6.
  place,

  /// Whether the scene is active and not hidden: [sceneShown].
  scene,

  /// The share of its length that the newest playing chore of a file has
  /// played: [choreProgress].
  share,

  /// An agent's colour property `prop` (r, g, b, a from 0 to 1) as
  /// 0xAARRGGBB in a number.
  color,

  /// The texture that an agent's texture instance `prop` draws with now
  /// (a stem), or '' while the game hides it: the Shader* calls' and the
  /// chores' swaps.
  texture,

  /// Every agent of a scene, each as an item of its own under the keys of
  /// [UiSceneMirror].
  mirror,
}

/// A value of the UI model that the game's hidden UI scenes give, read
/// after each tick.
final class UiBinding {
  UiBinding(
    this.screen,
    this.item,
    this.key,
    this.kind, {
    this.agent = '',
    this.prop = '',
    this.component = 0,
    this.controller,
  }) : _crc = symbolOfLua(prop),
       _whole = switch (kind) {
         // alloc: a binding's reader, made when a mod file loads
         UiBindKind.agent => UiAgentBinding(agent),
         // alloc: a binding's reader, made when a mod file loads
         UiBindKind.chore => UiChoreBinding(agent),
         // alloc: a binding's reader, made when a mod file loads
         UiBindKind.mirror => UiSceneMirror(agent),
         _ => null,
       };

  final String screen, item, key;
  final UiBindKind kind;

  /// The agent by name, or '' for a controller.
  final String agent;

  /// The property and the vector component, 1 to 4, or 0 for the value.
  final String prop;
  final int component;
  final Controller? controller;
  final int _crc;

  /// The reader of an agent or chore binding.
  final Object? _whole;

  /// The text last read, as Lua bytes. Unchanged bytes are not decoded
  /// again.
  String? _raw;
}

/// The UI state of a session whose stack holds a UI mod. It is sim state
/// and a snapshot holds it.
final class PrismUiState {
  final model = UiModel();

  /// The Lua function of each screen that receives its input
  /// (`PrismUI.OnInput`).
  final inputs = <String, LuaFunction>{};

  /// The events the host posted since the last tick, delivered at the
  /// next tick's input step.
  final pending = <UiEvent>[];

  final bindings = <UiBinding>[];

  /// The scripts whose mod file ran in this Lua state, lower-cased.
  final applied = <String>{};

  /// The id of the next Lua object that the mod makes. The mod's objects
  /// take ids from a range of their own. The game's objects keep the ids
  /// they have without the mod.
  int nextLuaId = firstLuaId;

  /// The first id of the mod's range, far above any id the game reaches.
  static const firstLuaId = 1 << 48;

  /// Whether the session at [slice] has a UI mod, an overlay on top of its
  /// stack that holds scripts.
  static bool wanted(String slice) => SliceOverlays.of(
    slice,
  ).mods.any((m) => Directory('$m/scripts').existsSync());

  /// Runs [f] with Lua objects taking ids from the mod's range.
  T apart<T>(T Function() f) {
    final game = luaNextId;
    luaNextId = nextLuaId;
    try {
      return f();
    } finally {
      nextLuaId = luaNextId;
      luaNextId = game;
    }
  }

  /// Ends the old Lua state's screens, bindings, input functions and mod
  /// files for a new Lua state.
  void reset() {
    model.clear();
    inputs.clear();
    pending.clear();
    bindings.clear();
    applied.clear();
  }

  /// Sets each binding's value from [s] as the tick left it. It only reads,
  /// makes no view or set and moves no state of the game. A value is
  /// boxed only when it changed.
  void update(GameSession s) {
    for (var i = 0; i < bindings.length; i++) {
      final b = bindings[i];
      switch (b.kind) {
        case UiBindKind.progress:
          _number(b, _progress(b.controller));
        case UiBindKind.agent:
          (b._whole! as UiAgentBinding).read(s, model, b.screen, b.item);
        case UiBindKind.chore:
          (b._whole! as UiChoreBinding).read(s, model, b.screen, b.item);
        case UiBindKind.mirror:
          (b._whole! as UiSceneMirror).read(s, model, b.screen);
        case UiBindKind.share:
          _number(b, choreProgress(s, b.agent));
        case UiBindKind.scene:
          _flag(b, sceneShown(s, b.agent));
        case UiBindKind.shown:
          final a = s.scenes.findAgent(b.agent);
          _flag(b, a != null && agentShown(s, a));
        case UiBindKind.place:
          final a = s.scenes.findAgent(b.agent);
          _number(b, a == null ? double.nan : agentPlace(s, a, b.component));
        case UiBindKind.color:
          final a = s.scenes.findAgent(b.agent);
          _number(
            b,
            a == null ? double.nan : _argb(s.propsOf(a).get(b._crc)?.value),
          );
        case UiBindKind.texture:
          final a = s.scenes.findAgent(b.agent);
          final o = a == null ? null : s.textureOverridesOf(a);
          final t = o == null
              ? b.prop
              : (o.hidden(b.prop) ? '' : o.textureFor(b.prop));
          if (t == b._raw) continue;
          b._raw = t;
          model.set(b.screen, b.item, b.key, t);
        case UiBindKind.text:
          final a = s.scenes.findAgent(b.agent);
          final raw = a == null ? null : s.textOf(a);
          if (raw == b._raw && raw != null) continue;
          b._raw = raw;
          // alloc: a changed text only
          model.set(b.screen, b.item, b.key, raw == null ? null : luaText(raw));
        case UiBindKind.visible:
          final a = s.scenes.findAgent(b.agent);
          final shown = a == null
              ? null
              : s.propsOf(a).get(_visible)?.value != false;
          if (model.get(b.screen, b.item, b.key) != shown) {
            model.set(b.screen, b.item, b.key, shown);
          }
        case UiBindKind.prop:
          final a = s.scenes.findAgent(b.agent);
          final v = a == null ? null : s.propsOf(a).get(b._crc)?.value;
          if (b.component > 0) {
            _number(
              b,
              v is List && b.component <= v.length && v[b.component - 1] is num
                  ? (v[b.component - 1] as num).toDouble()
                  : double.nan,
            );
          } else if (v is num) {
            _number(b, v.toDouble());
          } else if (v is bool || v == null) {
            if (model.get(b.screen, b.item, b.key) != v) {
              model.set(b.screen, b.item, b.key, v);
            }
          } else if (v is String && v != b._raw) {
            b._raw = v;
            // alloc: a changed text only
            model.set(b.screen, b.item, b.key, luaText(v));
          } else if (v case {'file': final String f} when f != b._raw) {
            // A handle (a mesh, a texture) gives its file.
            b._raw = f;
            model.set(b.screen, b.item, b.key, f);
          }
      }
    }
  }

  /// The colour [v] as 0xAARRGGBB, NaN when it is no colour.
  static double _argb(Object? v) {
    if (v is! List || v.length < 4) return double.nan;
    int byte(Object? e) => e is num ? (e * 255).round().clamp(0, 255) : 0;
    return ((byte(v[3]) << 24) |
            (byte(v[0]) << 16) |
            (byte(v[1]) << 8) |
            byte(v[2]))
        .toDouble();
  }

  void _flag(UiBinding b, bool f) {
    if (model.get(b.screen, b.item, b.key) != f) {
      model.set(b.screen, b.item, b.key, f);
    }
  }

  /// Sets [b]'s value to [n], NaN for none, boxing it only when it
  /// changed.
  void _number(UiBinding b, double n) {
    final now = model.get(b.screen, b.item, b.key);
    if (n.isNaN ? now == null : now is double && now == n) return;
    // alloc: a changed number only
    model.set(b.screen, b.item, b.key, n.isNaN ? null : n);
  }

  /// [c]'s time over its length from 0 to 1, NaN without a controller.
  static double _progress(Controller? c) {
    if (c == null || !(c.length > 0)) return double.nan;
    final p = c.time / c.length;
    return p < 0 ? 0 : (p > 1 ? 1 : p);
  }

  void snapWrite(SnapWriter w) {
    w
      ..ref(model)
      ..map(inputs, w.str, w.ref)
      ..list(pending, (e) => w.values(e.toJson()))
      ..list(bindings, (b) {
        w
          ..str(b.screen)
          ..str(b.item)
          ..str(b.key)
          ..uint(b.kind.index)
          ..str(b.agent)
          ..str(b.prop)
          ..uint(b.component)
          ..ref(b.controller);
      })
      ..strs(applied)
      ..int_(nextLuaId);
  }

  void snapRead(SnapReader r) {
    if (!identical(r.ref<UiModel>(), model)) {
      throw SnapError('the UI model is not the fresh one');
    }
    r.mapInto(inputs, r.str, r.ref<LuaFunction>);
    pending
      ..clear()
      ..addAll(r.list(() => UiEvent.fromJson(r.values())));
    bindings
      ..clear()
      ..addAll(
        r.list(
          () => UiBinding(
            r.str(),
            r.str(),
            r.str(),
            UiBindKind.values[r.uint()],
            agent: r.str(),
            prop: r.str(),
            component: r.uint(),
            controller: r.ref<Controller?>(),
          ),
        ),
      );
    applied
      ..clear()
      ..addAll(r.strs());
    nextLuaId = r.int_();
  }
}

final _visible = symbolOfLua('Runtime: Visible');

/// Registers the codecs of the UI state.
void registerPrismUiSnap(SnapRegistry reg) {
  registerUiSnap(reg);
  reg.codec<PrismUiState>(
    'game.PrismUiState',
    write: (w, s) => s.snapWrite(w),
    read: (r, s) => s.snapRead(r),
  );
}
