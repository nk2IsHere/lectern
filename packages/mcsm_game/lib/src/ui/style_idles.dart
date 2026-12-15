// S2's style idles ("Use New Style Idles", project_auto_acting.prop): a
// guide is the property set `<guide>-IDLES.prop` (as
// StyleGuideSetMoodGroupIdle names it) whose keys are the idle names, each
// an embedded set with the idle chore and its transition settings; a
// chore's StyleIdleTransitionsRes resources start an agent's mood idle
// ahead of its Style Idle key and cross-fade it by their Incoming and
// Outgoing curves (formats/s2/chores.md "Style idles").
import 'package:mcsm_chore/mcsm_chore.dart'
    show ChoreAgentInst, ChoreInst, Curve, ResourceBinding;
import 'package:mcsm_runtime/mcsm_runtime.dart' show PropSet;
import 'package:prismarine_snap/prismarine_snap.dart';

import '../lua/objects.dart' show symbolOfLua;
import '../scenes/scenes.dart';
import '../session/session.dart';

/// The StyleIdleTransitionsRes class's type Symbol.
const styleIdleTransitionsType = 'aa9e970095a20b0e';

final _idleKey = symbolOfLua('Style Idle- Mood Idle');
final _transitionTimeKey = symbolOfLua('Style Idle- Transition Time Override');
final _transitionKindKey = symbolOfLua('Style Idle- Transition Kind');

final _entries = Expando<PropSet>('style idle entry');

/// The idle entry [idle] of guide [guide] (`<guide>-IDLES.prop`), or null.
PropSet? guideIdleEntry(GameSession s, String guide, String idle) {
  final props = s.runtime.props.resource('$guide-IDLES.prop');
  final v = props?.get(symbolOfLua(idle))?.value;
  if (v is! Map<Object?, Object?>) return null;
  final cached = _entries[v];
  if (cached != null) return cached;
  final e = s.runtime.props.detached('embedded');
  s.runtime.props.fill(e, v);
  return _entries[v] = e;
}

/// The entry's idle (`Style Idle- Mood Idle`, an AnimOrChore): its chore
/// file, else its animation (LLUNA-BODY's are all `.anm`), or null.
String? guideIdleFile(PropSet entry) => switch (entry.get(_idleKey)?.value) {
  {'mhChore': {'file': final String f}} when f.isNotEmpty => f,
  {'mhAnim': {'file': final String f}} when f.isNotEmpty => f,
  _ => null,
};

/// The entry's cross-fade time when set (≥ 0), else null.
/// The entry's `Style Idle- Transition Kind`: 2 fades the idle in on the
/// eased curve of its own time, measured from its start before it takes the
/// previous idle's time, so a previous idle a second or more into its loop
/// hands over at once. Radar's body idle `radar` (kind 2, 1 s) takes
/// StandAction's time 0.3 and its weight rises 0.296, 0.336, … 0.982, 1 at
/// its times 0.333 … 0.967, 1.0; Jesse's `jesse` at Ride C's cut takes his
/// StandTense's 1.033 and is at full weight on its first update; kind 1
/// fades linearly [ORACLE2 ep202 Wonderland Ride C, AgentGetControllers
/// each frame].
int guideTransitionKind(PropSet entry) =>
    switch (entry.get(_transitionKindKey)?.value) {
      final num v => v.toInt(),
      _ => 1,
    };

double? guideTransitionTime(PropSet entry) =>
    switch (entry.get(_transitionTimeKey)?.value) {
      final num v when v >= 0 => v.toDouble(),
      _ => null,
    };

/// One StyleIdleTransitionsRes binding of a playing chore on an agent. Its
/// curves are read from the binding at first use (a snapshot's restore makes
/// it before the binding's agent instance is filled).
class StyleTransition {
  StyleTransition(this.agent, this.binding);

  final GameAgent agent;
  final ResourceBinding binding;

  late final List<Curve<double>> _floats = [
    for (final c in binding.resource.controls.values)
      if (c.floats != null) c.floats!,
  ];
  late final Curve<double>? incoming = _floats.isNotEmpty ? _floats[0] : null;
  late final Curve<double>? outgoing = _floats.length > 1 ? _floats[1] : null;
  late final Curve<Object?>? names = binding.resource.controls.values
      .where((c) => c.type == 'String')
      .firstOrNull
      ?.values;

  /// The agent's "Style Idle" track in the same chore, if any.
  late final Curve<Object?>? idles = _idlesOf(binding);

  /// The idle a transition starting now goes to: the value of the agent's
  /// next "Style Idle" key when this transition or a later one of the
  /// resource names it, whatever this one's own name says; else its name.
  /// Baked names can be stale: Olivia's `AngryA:Start Transition` at 10.83 s
  /// in the treasure room's intro leads to her SternA key at 17.65 s (named
  /// by the transition at 17.40 s), and the exe starts SternA; her
  /// `SternA:Start Transition` at 5.47 s in cs_thanksGuys_1, while SternA
  /// plays, starts nothing, and her next key there, HappyA at 8.72 s, which
  /// no transition names, starts at its key [ORACLE2 ep201 Treasure Room
  /// Intro]. [INF: the rule fits every transition of the four branches]
  String target(String named) {
    final keys = idles;
    final t = binding.time;
    String? next;
    for (var i = 0; keys != null && i < keys.length; i++) {
      if (keys.timeAt(i) > t) {
        next = '${keys.valueAt(i)}';
        break;
      }
    }
    if (next == null) return named;
    // This transition's key is the last one at or before the time.
    final start = '${next.toLowerCase()}:start transition';
    final marks = names;
    if (marks == null) return named;
    var from = 0;
    for (var i = 0; i < marks.length; i++) {
      if (marks.timeAt(i) <= t) from = i;
    }
    for (var i = from; i < marks.length; i++) {
      if ('${marks.valueAt(i)}'.toLowerCase() == start) return next;
    }
    return named;
  }

  /// The value last acted on, and the slot status its start made.
  String? acted;
  Object? fading;

  /// The value at the resource's current time.
  String now() {
    final c = names;
    if (c == null || c.isEmpty) return '';
    return '${c.step(binding.time)}';
  }

  bool get dead => binding.controller.finished;

  /// A nested chore's transition acts only while the resource that plays
  /// the nested chore contributes: before its block the nested chore runs
  /// at its first time with contribution 0, and its transition then starts
  /// nothing (the recap's `env_previouslyOn_cs_beaconTown_6` plays
  /// `bg_beaconTown_cs_stampyStacyIntro_1` twice; the second from 1.2229 s
  /// at nested 3.279 s, where Stacy's `HappyDefault:Start Transition`
  /// runs, and the exe starts her ConfusedA at that block's start, not at
  /// the chore's) [ORACLE2 ep202 recap debug start].
  bool get muted {
    if (binding.agentInst.inst.parent == null) return false;
    final p = binding.controller.parent;
    return p != null && p.contribution <= 0;
  }
}

/// The agent's "Style Idle" track among [b]'s agent instance's bindings.
Curve<Object?>? _idlesOf(ResourceBinding b) {
  Curve<Object?>? idles;
  for (final x in b.agentInst.bindings) {
    final c = x.resource.controls['Style Idle'];
    if (c != null && c.type == 'String') idles = c.values;
  }
  return idles;
}

/// Adds the codec of a playing transition to [reg]: its agent and binding
/// make it (the curves come from the binding), then what it acted on.
void registerStyleTransitionSnap(SnapRegistry reg) =>
    reg.codec<StyleTransition>(
      'game.StyleTransition',
      writeNew: (w, o) {
        w
          ..ref(o.agent)
          ..ref(o.binding);
      },
      make: (r) {
        final a = r.ref<GameAgent>();
        final b = r.ref<ResourceBinding>();
        return StyleTransition(a, b);
      },
      write: (w, o) {
        w
          ..strOrNull(o.acted)
          ..ref(o.fading);
      },
      read: (r, o) {
        o
          ..acted = r.strOrNull()
          ..fading = r.ref<Object?>();
      },
    );

/// The StyleIdleTransitionsRes bindings of [inst]'s agents with a Style,
/// and through each nested chore's one agent, its own: a nested chore's
/// transitions start the idle as the chore's do, on the nested chore's
/// time (the recap's `bg_beaconTown_cs_finishedFreebuild_4` in
/// `env_previouslyOn_cs_beaconTown_4`: Nell's HappyDefault starts at its
/// `HappyDefault:Start Transition`, 0.53 s before its key) [ORACLE2 ep202
/// recap debug start].
Iterable<StyleTransition> styleTransitionsOf(
  GameSession s,
  ChoreInst inst,
  bool Function(GameAgent) styled,
) sync* {
  for (final ai in inst.agents) {
    final a = s.scenes.findAgent(ai.sceneAgent);
    if (a == null || !styled(a)) continue;
    yield* _transitionsOf(a, ai);
  }
}

Iterable<StyleTransition> _transitionsOf(GameAgent a, ChoreAgentInst ai) sync* {
  for (final b in ai.bindings) {
    if (b.resource.typeCrc == styleIdleTransitionsType) {
      yield StyleTransition(a, b);
    }
    for (final n in b.nested?.agents ?? const <ChoreAgentInst>[]) {
      yield* _transitionsOf(a, n);
    }
  }
}
