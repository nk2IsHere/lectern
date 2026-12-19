// The game's side of the UI that the player's widgets draw, after the
// Flutter UI design in docs/superpowers/specs. It holds the UI model that
// the mod's Lua fills through PrismUI and its bindings to the hidden UI
// scenes, the Lua functions that take each screen's input and the input
// the host posted for the next tick.
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart' show Controller;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_snap/prismarine_snap.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

import 'prism_ui.dart';
import 'ui_agent_binding.dart';
import 'ui_chore_sounds.dart';
import 'ui_inputs_binding.dart';
import 'ui_place.dart' show KeyWatch, placeStats;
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

  /// An agent whole by its name, under the keys of [UiAgentReader]. Its
  /// property, when given, is the joint that the agent's mesh is skinned to.
  agent,

  /// A chore by its name: whether it plays, its time and length, or with a
  /// key the share of its length it has played ([UiChoreBinding]).
  chore,

  /// Every agent of a scene that draws, each as an item of its own under
  /// the keys of [UiAgentReader] ([UiSceneMirror]).
  mirror,

  /// The input codes that the active input maps bind to some of the game's
  /// handlers ([UiInputsBinding]).
  inputs,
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
  }) : _crc = _symbolOf(prop),
       _whole = switch (kind) {
         // alloc: a binding's reader, made when a mod file loads
         UiBindKind.agent => UiAgentBinding(agent, joint: prop),
         // alloc: a binding's reader, made when a mod file loads
         UiBindKind.chore => UiChoreBinding(agent, key),
         // alloc: a binding's reader, made when a mod file loads
         UiBindKind.mirror => UiSceneMirror(agent),
         // alloc: a binding's reader, made when a mod file loads
         UiBindKind.inputs => UiInputsBinding(agent),
         _ => null,
       };

  final String screen, item, key;
  final UiBindKind kind;

  /// The agent by name, or '' for a controller. The handlers' names of an
  /// inputs binding.
  final String agent;

  /// The property and the vector component, 1 to 4, or 0 for the value.
  /// A property of the form `#` and 16 hex digits is that symbol, for a key
  /// whose name the game's data does not hold, such as a material's runtime
  /// key.
  final String prop;
  final int component;
  final Controller? controller;
  final int _crc;

  /// The reader of an agent or chore binding.
  final Object? _whole;

  // alloc-cold: once per binding, when a mod file loads.
  static int _symbolOf(String prop) {
    if (prop.length == 17 && prop.startsWith('#')) {
      final hi = int.tryParse(prop.substring(1, 9), radix: 16);
      final lo = int.tryParse(prop.substring(9), radix: 16);
      if (hi != null && lo != null) return hi << 32 | lo;
    }
    return symbolOfLua(prop);
  }

  /// The text last read, as Lua bytes. Unchanged bytes are not decoded
  /// again.
  String? _raw;

  /// The bound key of a visible or property binding, read again only when
  /// it may have moved.
  // alloc: once per binding, at its first read
  late final _watch = KeyWatch(kind == UiBindKind.visible ? _visible : _crc);
}

/// The UI state of a session whose stack holds a UI mod, the UI mod's
/// extension state. It is sim state and a snapshot holds it.
final class PrismUiState extends GameExtensionState {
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

  /// The PrismUI table of each Lua state, which its mod files get.
  final tables = Expando<LuaTable>('PrismUI table');

  /// Whether the session at [slice] has a UI mod, an overlay on top of its
  /// stack that holds scripts.
  static bool wanted(String slice) => SliceOverlays.of(
    slice,
  ).mods.any((m) => Directory('$m/scripts').existsSync());

  @override
  void bindLua(LuaContext ctx) => bindPrismUiApi(ctx, this);

  @override
  void scriptRan(LuaContext ctx, String name) {
    if (tables[ctx] case final t?) runModFile(ctx, this, null, t, name);
  }

  @override
  void tickStarted(GameSession s) => model.clock = s.clock;

  @override
  void post(Object event) => pending.add(event as UiEvent);

  @override
  void deliverInput(GameSession s) => deliverUiEvents(s, this);

  @override
  void afterTick(GameSession s) {
    final t = _parts;
    if (t == null) {
      update(s);
    } else {
      t.timeUpdate(this, s);
    }
    // alloc: the watch, at the session's first frame
    (_sounds ??= UiChoreSoundWatch(
      UiChoreSounds.of(s.slice.root).sounds,
    )).update(s);
  }

  /// The time of each kind of binding and of the chore sounds, with
  /// `MCSM_UI_PARTS=1`.
  static final _parts = Platform.environment['MCSM_UI_PARTS'] == '1'
      ? _UiParts()
      : null;

  /// The chore sounds of the session's slice. They are no state of the game
  /// and a snapshot does not hold them.
  UiChoreSoundWatch? _sounds;

  @override
  void takeSounds(void Function(String event, double volume) play) =>
      _sounds?.take(play);

  @override
  Uint8List? takeFrame() {
    final t = _parts;
    if (t == null) return model.takeDelta();
    return t.timeTake(model);
  }

  @override
  Set<String> get replacedScenes => model.replaced;

  @override
  List<Object> get snapObjects => [this, model];

  /// Each open screen's items with their values.
  @override
  // alloc-cold: a debug dump.
  Object? dump() => {
    for (final MapEntry(key: name, value: s) in model.screens.entries)
      if (s.open)
        name: {
          for (final MapEntry(key: item, value: i) in s.items.entries)
            item: {
              for (final MapEntry(:key, :value) in i.values.entries)
                key: value is double && !value.isFinite ? null : value,
            },
        },
  };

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
      _updateOne(s, bindings[i]);
    }
  }

  void _updateOne(GameSession s, UiBinding b) {
    switch (b.kind) {
      case UiBindKind.progress:
        _number(b, _progress(b.controller));
      case UiBindKind.agent:
        (b._whole! as UiAgentBinding).read(s, model, b.screen, b.item);
      case UiBindKind.chore:
        (b._whole! as UiChoreBinding).read(s, model, b.screen, b.item);
      case UiBindKind.mirror:
        (b._whole! as UiSceneMirror).read(s, model, b.screen);
      case UiBindKind.inputs:
        (b._whole! as UiInputsBinding).read(s, model, b.screen, b.item, b.key);
      case UiBindKind.text:
        final a = s.scenes.findAgent(b.agent);
        final raw = a == null ? null : s.textOf(a);
        if (raw == b._raw && raw != null) return;
        b._raw = raw;
        // alloc: a changed text only
        model.set(b.screen, b.item, b.key, raw == null ? null : luaText(raw));
      case UiBindKind.visible:
        final a = s.scenes.findAgent(b.agent);
        final shown = a == null ? null : b._watch.value(s, a) != false;
        if (model.get(b.screen, b.item, b.key) != shown) {
          model.set(b.screen, b.item, b.key, shown);
        }
      case UiBindKind.prop:
        final a = s.scenes.findAgent(b.agent);
        final v = a == null ? null : b._watch.value(s, a);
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
      ..strs(applied);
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
  }
}

final _visible = symbolOfLua('Runtime: Visible');

/// Registers the codecs of the UI state.
void registerPrismUiSnap(SnapRegistry reg) {
  registerUiSnap(reg);
  reg.codec<PrismUiState>(
    'ui.PrismUiState',
    write: (w, s) => s.snapWrite(w),
    read: (r, s) => s.snapRead(r),
  );
}

/// The time of each kind of binding's reads and of the chore sounds, which
/// it prints every 600 frames (`MCSM_UI_PARTS=1`).
final class _UiParts {
  final _sw = Stopwatch()..start();
  final _us = List<int>.filled(UiBindKind.values.length + 1, 0);
  final _count = List<int>.filled(UiBindKind.values.length, 0);
  int _frames = 0, _liveMoves = 0, _live = -1, _take = 0, _bytes = 0;

  // alloc-cold: a timing, on with MCSM_UI_PARTS
  Uint8List? timeTake(UiModel model) {
    final t0 = _sw.elapsedTicks;
    final out = model.takeDelta();
    _take += _sw.elapsedTicks - t0;
    _bytes += out?.length ?? 0;
    return out;
  }

  // alloc-cold: a timing, on with MCSM_UI_PARTS
  void timeUpdate(PrismUiState st, GameSession s) {
    if (s.scenes.liveVersion != _live) {
      _live = s.scenes.liveVersion;
      _liveMoves++;
    }
    for (var i = 0; i < st.bindings.length; i++) {
      final b = st.bindings[i];
      final k = b.kind.index;
      final t0 = _sw.elapsedTicks;
      st._updateOne(s, b);
      _us[k] += _sw.elapsedTicks - t0;
      _count[k]++;
    }
    final t0 = _sw.elapsedTicks;
    (st._sounds ??= UiChoreSoundWatch(
      UiChoreSounds.of(s.slice.root).sounds,
    )).update(s);
    _us.last += _sw.elapsedTicks - t0;
    if (++_frames % 600 != 0) return;
    final f = _sw.frequency / 1e6;
    stdout.writeln(
      'ui parts in µs a frame over $_frames frames: '
      '${[for (final k in UiBindKind.values)
        if (_count[k.index] > 0) '${k.name} ${(_us[k.index] / f / _frames).toStringAsFixed(1)} (${(_count[k.index] / _frames).toStringAsFixed(1)})'].join(', ')}, '
      'chore sounds ${(_us.last / f / _frames).toStringAsFixed(1)}; '
      'frames whose live agents moved $_liveMoves; the model\'s delta '
      '${(_take / f / _frames).toStringAsFixed(1)} µs and '
      '${(_bytes / _frames).toStringAsFixed(0)} bytes a frame; '
      'agents hidden, unchanged and read a frame with their µs: '
      '${[for (var k = 0; k < 3; k++) '${((UiAgentReader.readStats?[k] ?? 0) / _frames).toStringAsFixed(1)} (${((UiAgentReader.readStats?[3 + k] ?? 0) / f / _frames).toStringAsFixed(1)})'].join(', ')}; '
      'of the reads the place, the keys and the textures in µs a frame: '
      '${[for (var k = 6; k < 9; k++) ((UiAgentReader.readStats?[k] ?? 0) / f / _frames).toStringAsFixed(1)].join(', ')}; '
      'reads of the keys a frame ${((UiAgentReader.readStats?[9] ?? 0) / _frames).toStringAsFixed(1)}; '
      'of the places the shown check, the agent, the screen and the rest: '
      '${[for (var k = 0; k < 4; k++) ((placeStats?[k] ?? 0) / f / _frames).toStringAsFixed(1)].join(', ')}',
    );
  }
}
