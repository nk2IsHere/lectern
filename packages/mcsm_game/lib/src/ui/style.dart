// The Style component (see formats/telltale/engine-api/walking.md, "Style
// idles"): characters (props inheriting module_style.prop) play their style
// guide's idle chores — a mood (index 1, the face guide) and a body idle
// (index 2) — as looping chores at −600, over the base layers. A chore's
// style values (flag 0x1000) turn the idles on when it plays
// (Style::AddController) and off when it is removed; with persistent
// behaviour (S1's boot) the values stay in the runtime props and the next
// style chore replays them.
import 'dart:convert';

import 'package:mcsm_chore/mcsm_chore.dart'
    show ChoreAgentInst, ChoreInst, Controller, FloatCurve;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart'
    show ChoreHandle, PropSet, RuntimeBaseLayers;
import 'package:prismarine_kept/prismarine_kept.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import '../lua/objects.dart' show symbolOfLua;
import '../scenes/scenes.dart';
import '../session/session.dart';
import 'style_idles.dart';

/// The Style keys of index [i] (1–5).
String _guideKey(int i) => i == 1 ? 'Style Guide' : 'Style Guide$i';
String _idleKey(int i) => i == 1 ? 'Style Idle' : 'Style Idle$i';
const _idlesOnKey = 'Style Idles On';

/// "Style Idle Transition Time" (Project.lua:144); the In and Out
/// overrides are 0 (instant).
const _transitionTime = 0.2;

/// A style idle's priority; a face change plays one over
/// the live previous while it fades in, then drops back to this.
const _basePriority = -600;

/// The session's Style state: the persistent-behaviour flags
/// (`StyleIdleUsePersistentBehavior`), manual control and each styled
/// agent's component.
class StyleSystem {
  StyleSystem(this.s);
  final GameSession s;

  /// After a snapshot's restore: the playing chores of every slot (and the
  /// ones still fading out under it) move nothing again, with
  /// [EngineRules.idlesMoveNothing] (ChoreInst.dropsMovers isn't a snapshot
  /// field, so S1's snapshot bytes stay as they were).
  void markMoverless() {
    final engine = s.runtime.engine;
    if (!engine.rules.idlesMoveNothing) return;
    final mine = <Controller>{
      for (final st in agents.values) ...st._slotControllers(),
    };
    if (mine.isEmpty) return;
    for (final inst in engine.playing) {
      if (mine.contains(inst.controller)) inst.dropsMovers = true;
    }
  }

  /// The guides' transitions follow, with [EngineRules.styleIdleGuides].
  void snapWrite(SnapWriter w) {
    w
      ..list(persistent, w.boolean)
      ..boolean(manual)
      ..map(agents, w.ref, w.ref);
    if (s.runtime.engine.rules.styleIdleGuides) w.list(transitions, w.ref);
  }

  void snapRead(SnapReader r) {
    final p = r.list(r.boolean);
    for (var i = 0; i < persistent.length; i++) {
      persistent[i] = p[i];
    }
    manual = r.boolean();
    r.mapInto(agents, r.ref<GameAgent>, r.ref<AgentStyle>);
    if (s.runtime.engine.rules.styleIdleGuides) {
      r.listInto(transitions, r.ref<StyleTransition>);
    }
  }

  final persistent = List<bool>.filled(5, false);
  bool manual = false;
  final agents = <GameAgent, AgentStyle>{};
  final _guides = <String, Map<String, Object?>?>{};

  /// The playing StyleIdleTransitionsRes bindings ([updateTransitions]).
  final transitions = <StyleTransition>[];

  /// Each frame's step 19 ([EngineRules.styleIdleGuides]): a transition value at the resource's time
  /// starts or ends its agent's mood cross-fade, and the fading idles take
  /// the resource's Incoming and Outgoing curves.
  void updateTransitions() {
    // Over a copy that a walk started inside this one stacks above.
    final c = _walkCopy, base = c.length;
    c.addAll(transitions);
    final end = c.length;
    try {
      for (var i = base; i < end; i++) {
        final t = c[i];
        final st = agents[t.agent];
        if (t.dead || st == null || !t.agent.alive) {
          transitions.remove(t);
          continue;
        }
        if (t.muted) continue;
        final v = t.now();
        if (v != t.acted) {
          t.acted = v;
          st._transitionValue(v, t);
        }
        st._transitionCurves(t);
      }
    } finally {
      c.length = base;
    }
  }

  final _walkCopy = KeptList<StyleTransition>();

  /// `Style::SetupAgent`.
  void setUpAgent(GameAgent a) {
    final style = s.runtime.props.resource('module_style.prop');
    if (style == null || !s.propsOf(a).isOrInherits(style)) return;
    agents[a] ??= AgentStyle(this, a);
  }

  /// AnimationManager::AddAnimation's 0x1000 values: each styled agent of
  /// [inst] registers its chore's style keys with the playing chore's
  /// controller; the controller's removal (+0x90) unregisters them. Style
  /// keys in a nested chore (a master cut's original) register like the
  /// chore's own (see formats "Registration").
  void chorePlayed(ChoreInst inst) {
    if (s.runtime.engine.rules.styleIdleGuides) {
      transitions.addAll(
        styleTransitionsOf(s, inst, (a) => agents.containsKey(a)),
      );
    }
    final c = inst.controller;
    for (final ai in inst.agents) {
      final a = s.scenes.findAgent(ai.sceneAgent);
      final st = a == null ? null : agents[a];
      if (st == null) continue;
      var added = false;
      for (final name in _styleKeys(ai)) {
        if (st.add(c, name)) added = true;
      }
      if (added) {
        // The controller's removal (+0x90) unregisters: a kill or the end
        // [ORACLE ep103 TheEndMansion use_axelAndOlivia]. A bare
        // ControllerStop runs no +0x90 list and leaves the chore registered
        // [ORACLE ep103 transient keys after ControllerStop; INF for its
        // style keys].
        c.onFinished.add(AgentStyle.snapRemove(st, c));
        c.onRemoved.add(AgentStyle.snapRemove(st, c));
      }
    }
  }

  /// The 0x1000 value names that reach [ai]'s mixers: its instanced
  /// resources' (enabled ones only: a skipped resource adds no values) and, through each nested chore's one agent, theirs. One per
  /// name: the agent instance has one mixer per name.
  static Set<String> _styleKeys(ChoreAgentInst ai) {
    final out = <String>{};
    void walk(ChoreAgentInst ai) {
      for (final b in ai.bindings) {
        for (final ctl in b.resource.controls.values) {
          if (ctl.flags & 0x1000 != 0) out.add(ctl.name);
        }
        for (final n in b.nested?.agents ?? const <ChoreAgentInst>[]) {
          walk(n);
        }
      }
    }

    walk(ai);
    return out;
  }

  /// The style guide `<name>.style` (json/style), case-insensitive.
  Map<String, Object?>? guide(String name) =>
      _guides.putIfAbsent(name.toLowerCase(), () {
        final want = '${name.toLowerCase()}.style.json';
        for (final f in sliceFiles(s.slice.root, 'json/style')) {
          if (f.baseName.toLowerCase() != want) continue;
          return (jsonDecode(f.readAsString()) as Map)['root']
              as Map<String, Object?>;
        }
        return null;
      });
}

/// One slot's playing idle (`PaletteClassStatus`), with the stack under it:
/// the previous idles still fading out (+0x34), which go when its fade
/// completes or the slot stops (Idles On false kills the slot now and the
/// base layers show).
class _Status {
  _Status(this.className, this.group, this.handle, [this.below = const []]);
  final String? className, group;
  final ChoreHandle handle;
  final List<Controller> below;
  Controller get controller => handle.controller;

  void killAll() {
    controller.kill();
    killBelow();
  }

  void killBelow() {
    for (final c in below) {
      c.kill();
    }
  }

  void snapWrite(SnapWriter w) {
    w
      ..strOrNull(className)
      ..strOrNull(group)
      ..ref(handle)
      ..list(below, w.ref);
  }

  static _Status snapRead(SnapReader r) {
    final className = r.strOrNull(), group = r.strOrNull();
    final handle = r.ref<ChoreHandle>();
    final below = r.list(r.ref<Controller>);
    // An empty stack is the shared constant, as a new status has it.
    return _Status(className, group, handle, below.isEmpty ? const [] : below);
  }
}

/// Adds the codec of a style slot's status to [reg].
void registerStyleSnap(SnapRegistry reg) {
  reg.codec<_Status>(
    'game.StyleStatus',
    writeNew: (w, o) => o.snapWrite(w),
    make: _Status.snapRead,
  );
  registerStyleTransitionSnap(reg);
}

/// One agent's Style.
class AgentStyle {
  AgentStyle(this.sys, this.agent) {
    // Persistent behaviour registers the callbacks at agent setup.
    _listen(_idlesOnKey, 0, 0);
    for (var i = 1; i <= 5; i++) {
      _listen(_idleKey(i), 1, i);
      _listen(_guideKey(i), 2, i);
      _listen('User Idle $i', 3, i);
    }
  }

  /// A style a snapshot's restore makes (its state follows).
  AgentStyle.snapNew(this.sys, this.agent);

  final _callbacks = <(int, Object)>[];
  bool _disposed = false;

  /// What a key's change does: 0 "Style Idles On", 1 slot [i]'s idle, 2 its
  /// guide, 3 "User Idle [i]".
  void _changed(int kind, int i) {
    switch (kind) {
      case 0:
        _idlesChanged();
      case 1:
        if (sys.persistent[i - 1]) _apply(i);
      case 2:
        if (sys.persistent[i - 1]) _reapplyAll();
      default:
        _reapplyAll();
    }
  }

  /// The key callback for [kind] and [i] (a snapshot's recipe).
  static void Function(PropSet, int) snapKey(AgentStyle st, int kind, int i) =>
      snapFn(
        (PropSet _, int _) {
          if (!st._disposed) st._changed(kind, i);
        },
        'game.styleKey',
        [st, kind, i],
      );

  /// A controller's removal callback (a snapshot's recipe).
  static void Function() snapRemove(AgentStyle st, Controller c) =>
      snapFn(() => st.remove(c), 'game.styleRemove', [st, c]);

  /// The cross-fade's end (a snapshot's recipe): the new idle goes back to
  /// −600 and the ones under it go.
  static void Function() snapFadeDone(ChoreHandle h, Object st) => snapFn(
    () {
      h.controller.priority = _basePriority;
      (st as _Status).killBelow();
    },
    'game.styleFadeDone',
    [h, st],
  );

  void _listen(String key, int kind, int i) {
    final fn = snapKey(this, kind, i);
    final crc = symbolOfLua(key);
    s.onKey(agent, crc, fn);
    _callbacks.add((crc, fn));
  }

  void snapWrite(SnapWriter w) {
    w
      ..list(_callbacks, (e) {
        w.int_(e.$1);
        w.value(e.$2);
      })
      ..boolean(_disposed)
      ..list(_idleOwner, w.ref)
      ..list(_guideOwner, w.ref)
      ..list(_slots, w.ref);
  }

  void snapRead(SnapReader r) {
    r.listInto(_callbacks, () => (r.int_(), r.value()!));
    _disposed = r.boolean();
    final idle = r.list(r.ref<Controller?>);
    final guide = r.list(r.ref<Controller?>);
    final slots = r.list(r.ref<_Status?>);
    for (var i = 0; i < 5; i++) {
      _idleOwner[i] = idle[i];
      _guideOwner[i] = guide[i];
      _slots[i] = slots[i];
    }
  }

  /// The agent's destruction: its idles stop and its callbacks go (the
  /// props set outlives the agent).
  void dispose() {
    // The destruction removes the agent's controllers: each
    // owner's removal runs first, so an owned idle turns "Style Idles On"
    // off in the runtime props, which outlive the agent.
    for (final c in {..._idleOwner, ..._guideOwner}.nonNulls) {
      remove(c);
    }
    _disposed = true;
    final props = s.propsOf(agent);
    for (final (crc, fn) in _callbacks) {
      props.removeKeyCallback(crc, fn);
    }
    for (var i = 1; i <= 5; i++) {
      _stop(i);
    }
  }

  final StyleSystem sys;
  final GameAgent agent;
  GameSession get s => sys.s;
  final _idleOwner = List<Controller?>.filled(5, null);

  /// The controllers owning "Style Idle"…"Style Idle5" (debug reads).
  List<Controller?> get idleOwners => List.unmodifiable(_idleOwner);
  final _guideOwner = List<Controller?>.filled(5, null);
  final _slots = List<_Status?>.filled(5, null);

  /// Every slot's controllers: the playing idle and the ones under it.
  Iterable<Controller> _slotControllers() sync* {
    for (final st in _slots) {
      if (st == null) continue;
      yield st.controller;
      yield* st.below;
    }
  }

  Object? _value(String key) => s.propsOf(agent).get(symbolOfLua(key))?.value;
  String _str(String key) => switch (_value(key)) {
    final String v => v,
    _ => '',
  };
  bool get _idlesOn => _value(_idlesOnKey) == true;

  /// Slot [i]'s guide. With S2's guides an agent the agent map lists takes
  /// its mood idles from its own entry's face guide and its body idles from
  /// its body guide, whatever guide a key names: Ep203's Inmate3 (agent map
  /// MINECRAFTGMTALL), keyed MINECRAFTGM by the maze's `cs_Enter_1` and set
  /// to XARA from Lua, plays `skM1_idle_minecraftGMTallFearA`, its AngryA
  /// and HappyA from MINECRAFTGMTALL [ORACLE2 ep203 Prison Maze - Return,
  /// AgentGetControllers each frame].
  String _guide(int i) {
    final keyed = _str(_guideKey(i));
    if (keyed.isEmpty || !s.runtime.engine.rules.styleIdleGuides) return keyed;
    final (face, body) = _actorGuides;
    final g = keyed.endsWith('-BODY') || keyed.endsWith('-body') ? body : face;
    return g ?? keyed;
  }

  // alloc-cold: once per styled agent.
  /// The agent map entry's face and body guides (`<guide>-IDLES.prop` in
  /// its `mazStyleIdles`), null where it lists none or the slice lacks it.
  late final (String?, String?) _actorGuides = () {
    String? face, body;
    for (final f in s.agentStyleIdles[agent.name.toLowerCase()] ?? const []) {
      const tail = '-IDLES.prop';
      if (!f.toLowerCase().endsWith(tail.toLowerCase())) continue;
      final g = f.substring(0, f.length - tail.length);
      // A slice without the guide keeps the keyed one.
      if (s.runtime.props.resource('$g-IDLES.prop') == null) continue;
      if (g.toUpperCase().endsWith('-BODY')) {
        body ??= g;
      } else {
        face ??= g;
      }
    }
    return (face, body);
  }();

  /// The runtime write of "Style Idles On" (to the runtime props).
  void _setIdlesOn(bool on) {
    if (sys.manual) return;
    s.runtime
        .agentRuntimeSet(agent.name, entry: agent.data)
        .setLocal(symbolOfLua(_idlesOnKey), 'bool', on);
  }

  /// `Style::AddController` for [key]; true when registered.
  bool add(Controller c, String key) {
    for (var i = 1; i <= 5; i++) {
      if (key == _idleKey(i)) {
        if (_idleOwner[i - 1] != null) return false;
        _idleOwner[i - 1] = c;
        _setIdlesOn(true);
        return true;
      }
      if (key == _guideKey(i)) {
        if (_guideOwner[i - 1] != null) return false;
        _guideOwner[i - 1] = c;
        return true;
      }
    }
    return false;
  }

  /// `Style::RemoveController`: an owned idle slot turns the idles off (its
  /// status id is −1 in S1 [INF]); the owners clear.
  void remove(Controller c) {
    if (_disposed) return;
    for (var i = 0; i < 5; i++) {
      if (identical(_idleOwner[i], c)) {
        _idleOwner[i] = null;
        _setIdlesOn(false);
      }
      if (identical(_guideOwner[i], c)) _guideOwner[i] = null;
    }
  }

  /// The "Style Idles On" callback. With style idle guides only the mood
  /// slot's idle goes when the idles turn off; the others stop and play on
  /// from their time when they turn on again, so at a cut (the old chore's
  /// removal, the new one's add) a body idle keeps its phase and the mood
  /// idle starts over: in Ride C every cut restarts Jack's, Jesse's,
  /// Petra's and the Golem's mood idles at 0 and resumes their body idles,
  /// and the recap's cuts do the same [ORACLE2 ep202 Wonderland Ride C
  /// and the recap: AgentGetControllers each frame].
  void _idlesChanged() {
    final guides = s.runtime.engine.rules.styleIdleGuides;
    if (_idlesOn) {
      if (guides) {
        for (var i = 2; i <= 5; i++) {
          if (!sys.persistent[i - 1]) continue;
          final st = _slots[i - 1];
          if (st == null || st.controller.finished) continue;
          // Only a stopped idle plays on (a turn on with no turn off before
          // it leaves the playing ones as they are).
          if (st.controller.playing) continue;
          s.runtime.resumeChore(st.handle);
          for (final c in st.below) {
            c.play();
          }
        }
      }
      _reapplyAll();
    } else {
      for (var i = 1; i <= 5; i++) {
        if (!sys.persistent[i - 1]) continue;
        final st = _slots[i - 1];
        if (guides && i > 1 && st != null) {
          st.controller.stopNow();
          for (final c in st.below) {
            c.stopNow();
          }
        } else {
          _stop(i);
        }
      }
    }
  }

  /// `ReapplyAll`.
  void _reapplyAll() {
    for (var i = 1; i <= 5; i++) {
      if (sys.persistent[i - 1]) _apply(i);
    }
  }

  /// A null class: the slot's idle stops at once (Out override 0).
  void _stop(int i) {
    final st = _slots[i - 1];
    _slots[i - 1] = null;
    st?.killAll();
  }

  /// `Style::ApplyIdle(i)`.
  void _apply(int i) {
    if (!_idlesOn) return;
    final guideName = _guide(i);
    if (guideName.isEmpty) return;
    var idle = _str(_idleKey(i));
    // A property named like the value holds the idle (User Idle N).
    if (idle.isNotEmpty) {
      if (_value(idle) case final String v) idle = v;
    }
    String? file, className, groupName;
    Map<String, Object?>? group;
    Map<String, Object?>? cls;
    final low = idle.toLowerCase();
    double? guideFade;
    var eased = false;
    if (low.endsWith('.chore') || low.endsWith('.anm')) {
      file = idle;
    } else if (idle.isNotEmpty && s.runtime.engine.rules.styleIdleGuides) {
      className = idle;
      final entry = guideIdleEntry(s, guideName, idle);
      // A name the guide lacks changes nothing: the idle playing plays on.
      // Ep205's `use_Chest_3` keys Petra's mood `ConfusedA  ` (two trailing
      // spaces), and Minecraft2.exe keeps her SarcasticCM through it to her
      // next key [ORACLE2 ep205 Terminal Control Center, use_Chest_3 11.574 s].
      if (entry == null) return;
      file = guideIdleFile(entry);
      guideFade = guideTransitionTime(entry);
      eased = guideTransitionKind(entry) == 2;
    } else if (idle.isNotEmpty) {
      final m = RegExp(r'^(.*)\((.*)\)$').firstMatch(idle);
      className = m == null ? idle : m[1]!.trim();
      groupName = m?[2]?.trim();
      cls = _class(sys.guide(guideName), className);
      group = cls == null ? null : _group(cls, groupName);
      file = switch (group?['mIdle']) {
        {'mhChore': {'file': final String f}} when f.isNotEmpty => f,
        {'mhAnim': {'file': final String f}} when f.isNotEmpty => f,
        _ => null,
      };
    }
    final prev = _slots[i - 1];
    if (file == null) {
      _stop(i);
      return;
    }
    if (prev != null &&
        prev.className?.toLowerCase() == className?.toLowerCase() &&
        prev.group == groupName &&
        !prev.controller.finished) {
      return;
    }
    // Priority: −600, the face slot one over a live
    // previous; Fix Pop demotes the body slot's previous to −601.
    final live = prev != null && !prev.controller.finished;
    final guides = s.runtime.engine.rules.styleIdleGuides;
    var priority = _basePriority;
    if (live && i == 1 && !guides) priority = prev.controller.priority + 1;
    final h = _play(file, priority);
    if (h == null) {
      _stop(i);
      return;
    }
    // With style idle guides the idle starts at −600 and either slot's is
    // raised one over the live previous, which keeps its priority, until
    // its fade ends: Ride C's Golem's SternA plays at −599 over his AngryA
    // through its 1 s fade, then at −600, and Jack's ArmsOut at −599 over
    // his StandAction through 0.2 s [ORACLE2 ep202 Wonderland Ride C,
    // AgentGetControllers each frame].
    if (live && guides) {
      h.controller.priority = prev.controller.priority + 1;
    } else if (live && i == 2) {
      prev.controller.priority = -601;
    }
    if (!live) {
      // A finished top leaves nothing to fade out.
      prev?.killBelow();
      _slots[i - 1] = _Status(className, groupName, h);
      return;
    }
    // A change crossfades: the group's override, else the
    // transition time; an instant class changes at once.
    final override =
        guideFade ??
        switch (group?['mIdleTransitionTimeOverride']) {
          final num v when v >= 0 => v.toDouble(),
          _ => _transitionTime,
        };
    final fade = cls?['mInstantChange'] == true ? 0.0 : override;
    if (fade <= 0 && !guides) {
      prev.killAll();
      _slots[i - 1] = _Status(className, groupName, h);
      return;
    }
    if (fade <= 0) {
      // An instant change with guides plays at full weight over the
      // previous, which stays under it until a transition ends it: Jack's
      // WorryA (override 0) at −599 over his SadA until his AngryA's
      // transition [ORACLE2 ep202 Wonderland Ride C, cs_tubeRiders_7].
      _slots[i - 1] = _Status(className, groupName, h, [
        ...prev.below,
        prev.controller,
      ]);
      return;
    }
    final st = _slots[i - 1] = _Status(className, groupName, h, [
      ...prev.below,
      prev.controller,
    ]);
    // The new idle takes the previous one's time, so the two loops
    // cross-fade in step [ORACLE ep102 SorenInterior cs_potionOfSwiftness_3].
    // An eased fade measures from the idle's start, so it starts before the
    // idle takes the previous one's time (guideTransitionKind).
    if (eased) h.controller.fadeIn(fade, eased: true);
    h.controller.setTime(prev.controller.time);
    if (!eased) h.controller.fadeIn(fade);
    // The fade's end: the new idle goes back to −600, then the ones under it
    // go (see formats "Persistence and apply").
    h.controller.onFadeDone.add(snapFadeDone(h, st));
  }

  // alloc-cold: once per idle change, at a style key or transition
  /// A style idle looping at [priority]: a chore with `default` remapped to
  /// the agent, or an animation (an AnimOrChore's anim, LLUNA-BODY's) on the
  /// agent itself as an animation base layer plays [INF: the exe's play of
  /// an anim idle is untraced]; null when the slice lacks its clip.
  ChoreHandle? _play(String file, int priority) {
    if (file.toLowerCase().endsWith('.anm')) {
      return s.runtime.startBaseClip(
        agent.name,
        'Style Idle',
        file,
        priority: priority,
        scene: agent.scene.name,
        mover: !s.runtime.engine.rules.idlesMoveNothing,
      );
    }
    // A style's idle chore can live only in a later episode's archives:
    // Ep203's next-time preview gives Ivor a sarcastic key whose idle
    // (skM1_idle_ivorSarcasticA.chore) ships with Ep204 and Ep205, so the
    // exe's Ep203 mount cannot load it and nothing plays.
    if (s.slice.chore(file) == null) return null;
    final h = s.runtime.playChore(
      file,
      priority: priority,
      loop: true,
      remap: {
        'default': agent.name,
        'Default': agent.name,
        'DEFAULT': agent.name,
      },
      scene: agent.scene.name,
    );
    final engine = s.runtime.engine;
    // Minecraft2.exe's style idles move nothing (EngineRules.
    // idlesMoveNothing).
    if (engine.rules.idlesMoveNothing) {
      engine.playing.last.dropsMovers = true;
    }
    return h;
  }

  /// A StyleIdleTransitionsRes value: `<class>:Start Transition` starts
  /// that mood idle in slot 1 over the playing one, which keeps playing
  /// under it; `…:End Transition` kills the ones under it.
  void _transitionValue(String value, StyleTransition t) {
    final at = value.lastIndexOf(':');
    final className = at < 0 ? value : value.substring(0, at);
    final what = at < 0 ? '' : value.substring(at + 1);
    // A value naming no idle does nothing: nearly every transitions
    // resource opens with `:End Transition` at 0, and Ride C's Golem's
    // AngryA keeps fading out under his SternA through that one at
    // cs_adminRising_9's start [ORACLE2 ep202 Wonderland Ride C].
    if (className.isEmpty) return;
    final cur = _slots[0];
    if (what == 'End Transition') {
      if (cur != null) {
        cur.killBelow();
        cur.controller
          ..ownContribution = 1
          ..priority = _basePriority;
        _slots[0] = _Status(cur.className, cur.group, cur.handle);
      }
      t.fading = null;
      return;
    }
    if (what != 'Start Transition') return;
    // A chore with no "Style Idle" track for the agent starts no idle by its
    // transitions (formats/s2/chores.md "Transitions").
    if (t.idles == null) return;
    final to = t.target(className);
    if (cur != null &&
        !cur.controller.finished &&
        cur.className?.toLowerCase() == to.toLowerCase()) {
      return;
    }
    final guideName = _guide(1);
    final entry = guideIdleEntry(s, guideName, to);
    final file = entry == null ? null : guideIdleFile(entry);
    final h = file == null ? null : _play(file, _basePriority);
    if (h == null) return;
    final live = cur != null && !cur.controller.finished;
    // One over the playing idle while it fades in, as a key's change
    // ([_apply]): the Golem's HappyA at −599 over his SternA [ORACLE2 ep202
    // Wonderland Ride C].
    if (live) {
      h.controller
        ..setTime(cur.controller.time)
        ..priority = cur.controller.priority + 1;
    }
    // The ones under the playing idle go: Jack's SadA, under his WorryA
    // since an instant change, stops as his AngryA's transition starts
    // [ORACLE2 ep202 Wonderland Ride C, cs_tubeRiders_7].
    cur?.killBelow();
    _slots[0] = _Status(to, null, h, [if (live) cur.controller]);
    t.fading = _slots[0];
  }

  /// The cross-fade's contributions at the resource's time: the new idle
  /// its Incoming curve, the ones under it the Outgoing curve.
  void _transitionCurves(StyleTransition t) {
    final st = t.fading;
    if (st is! _Status || !identical(st, _slots[0])) return;
    final time = t.binding.time;
    if (t.incoming case final c?) {
      st.controller.ownContribution = c.evalFloat(time);
    }
    if (t.outgoing case final c?) {
      final out = c.evalFloat(time);
      for (final b in st.below) {
        b.ownContribution = out;
      }
    }
  }

  static Map<String, Object?>? _class(
    Map<String, Object?>? guide,
    String name,
  ) {
    final classes =
        ((guide?[r'$extra'] as Map?)?['classes'] as List?) ?? const [];
    final low = name.toLowerCase();
    for (final c in classes.cast<Map<String, Object?>>()) {
      if ((c['mName'] as String?)?.toLowerCase() == low) return c;
      for (final alt in (c['mAlternateNames'] as List? ?? const [])) {
        if ('$alt'.toLowerCase() == low) return c;
      }
    }
    return null;
  }

  /// The named group, else the class's default (`mDefaultPaletteGroupID`),
  /// else its first.
  static Map<String, Object?>? _group(Map<String, Object?> cls, String? name) {
    final groups = (((cls[r'$extra'] as Map?)?['groups'] as List?) ?? const [])
        .cast<Map<String, Object?>>();
    if (groups.isEmpty) return null;
    if (name != null) {
      for (final g in groups) {
        if ((g['mName'] as String?)?.toLowerCase() == name.toLowerCase()) {
          return g;
        }
      }
    }
    final id = cls['mDefaultPaletteGroupID'];
    for (final g in groups) {
      final owner = g['Baseclass_UID::Owner'];
      if (owner is Map && owner.values.contains(id)) return g;
    }
    return groups.first;
  }
}
