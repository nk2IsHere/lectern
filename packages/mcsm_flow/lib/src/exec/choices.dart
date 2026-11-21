// Choices: registration, the choice pass, DlgSelectChoice, DlgGetChoices
// (see formats/telltale/dialog-choices.md).
import '../model/flow.dart';
import '../model/ids.dart';
import '../model/nodes.dart';
import '../model/props.dart';
import 'callbacks.dart';
import 'commands.dart';
import 'conditions.dart';
import 'instance.dart';
import 'manager.dart';
import 'node_instances.dart';
import 'symbol.dart';

/// A `DlgChoiceInstance`: the choice child and its condition set.
class ChoiceInstance {
  ChoiceInstance(DlgManager m, this.dlg, this.child, {this.presentation})
    : conditions = ConditionSetInstance(m, child.conditions);

  /// A choice instance a snapshot's restore makes.
  ChoiceInstance.snapNew(
    this.dlg,
    this.child,
    this.conditions,
    this.presentation,
  );
  final FlowDoc dlg;
  final FlowChild child;
  final ConditionSetInstance conditions;

  /// The registration entry's presentation set (+0x80): Evaluation B's
  /// `Choice Display Text` / `Choice Icon`, by Symbol. Null on the
  /// visibility pass's throw-away instances.
  final Map<int, FlowProp>? presentation;
  void release() => conditions.release();
}

/// One Choices node's registered choices (`"dlg active instance choices"`).
class ChoiceRegistration {
  ChoiceRegistration(this.dlg, this.node, this.choices);
  final FlowDoc dlg;
  final ChoicesNode node;
  final List<ChoiceInstance> choices;
  void release() {
    for (final c in choices) {
      c.release();
    }
  }
}

/// One `DlgGetChoices` entry.
class DlgChoiceEntry {
  DlgChoiceEntry({
    required this.choiceId,
    required this.objectId,
    required this.dlg,
    required this.child,
    required this.props,
    required this.firstLineLangId,
    this.total,
    this.remaining,
  });

  /// `"Choice ID"`: the input condition's id (for `selectChoice`).
  final int? choiceId;

  /// `"Choice Object ID"`: `"dlg_id: <u64 decimal>"`.
  final String objectId;
  final FlowDoc dlg;
  final FlowChild child;

  /// The presentation keys set on the choice itself (`Choice Display Text`,
  /// `Choice Icon`), by Symbol.
  final Map<int, FlowProp> props;

  /// The first line of the first visible Exchange the choice reaches
  /// ("First Line": a mode-2 evaluation; 4d resolves and strips its text).
  final int? firstLineLangId;

  /// Timed entries: the duration (−1 indefinite) and the time left (10000
  /// indefinite).
  final double? total, remaining;
}

/// The Choices node at status 1.
int registerChoices(DlgInstance inst, FlowDoc dlg, ChoicesNode node) {
  final m = inst.m;
  final ctx = inst.ctx;
  ctx.choices.remove(node.id)?.release();
  // The visibility pass: a throw-away instance per child.
  final visible = <FlowChild>[];
  for (final c in node.choices) {
    final probe = ChoiceInstance(m, dlg, c);
    final v = m.isVisible(c.visibility, c.id, dlg: dlg);
    probe.release();
    if (v) visible.add(c);
  }
  final reg = ChoiceRegistration(dlg, node, [
    for (final c in visible)
      if (reachesRegistrable(m, dlg, c))
        ChoiceInstance(
          m,
          dlg,
          c,
          presentation: presentationProps(m, dlg, c, inst: inst),
        ),
  ]);
  ctx.choices[node.id] = reg;
  for (final f in m.onChoicesRegistered) {
    f(ctx.id, reg);
  }
  if (reg.choices.any((c) => c.conditions.hasInput)) {
    m.callbacks.fireList(m.host, m.callbacks.choicesAvailable, ctx.id);
  }
  return 3;
}

/// The choice pass for [inst]: per registered Choices node, the
/// first choice whose conditions hold jumps (pre → choice → post).
void choicePass(DlgInstance inst) {
  final m = inst.m;
  final ctx = inst.ctx;
  for (final key in [...ctx.choices.keys]) {
    final reg = ctx.choices[key];
    if (reg == null) continue;
    for (final ci in reg.choices) {
      if (!ci.conditions.test()) continue;
      for (final f in m.onChoiceTaken) {
        f(ctx.id, reg, reg.choices.indexOf(ci));
      }
      m.callbacks.fireNode(
        m.host,
        begin: true,
        type: 22,
        dlg: reg.dlg,
        objectId: ci.child.id,
        instance: 0,
        count: 0,
      );
      m.noteExecuted(ci.child.visibility, ci.child.id);
      var target = ci.child.link.id;
      final pending = <(FlowDoc, int)>[];
      for (final pre in reg.node.preChoice) {
        if (pre.link.isNull ||
            !m.isVisible(pre.visibility, pre.id, dlg: reg.dlg)) {
          continue;
        }
        m.noteExecuted(pre.visibility, pre.id);
        if (!ci.child.link.isNull) pending.add((reg.dlg, ci.child.link.id));
        target = pre.link.id;
        break;
      }
      for (final post in reg.node.postChoice) {
        if (post.link.isNull ||
            !m.isVisible(post.visibility, post.id, dlg: reg.dlg)) {
          continue;
        }
        m.noteExecuted(post.visibility, post.id);
        pending.add((reg.dlg, post.link.id));
      }
      ctx.queue.post(
        DlgCommand(
          DlgCommandType.jump,
          dlg: reg.dlg,
          target: target,
          pending: pending,
        ),
      );
      ctx.choices.remove(key)?.release();
      break;
    }
  }
}

/// `DlgGetChoices` entries for [inst].
List<DlgChoiceEntry> choiceEntries(DlgInstance inst, {bool timed = false}) => [
  for (final reg in inst.ctx.choices.values)
    for (final ci in reg.choices)
      if (timed ? ci.conditions.time != null : ci.conditions.hasInput)
        _entry(inst.m, reg, ci, timed),
];

DlgChoiceEntry _entry(
  DlgManager m,
  ChoiceRegistration reg,
  ChoiceInstance ci,
  bool timed,
) {
  final t = ci.conditions.time;
  final indefinite = t == null || t.durationClass != 1;
  return DlgChoiceEntry(
    choiceId: ci.conditions.inputId,
    objectId: 'dlg_id: ${u64Decimal(ci.child.id)}',
    dlg: reg.dlg,
    child: ci.child,
    props: ci.presentation ?? presentationProps(m, reg.dlg, ci.child),
    firstLineLangId: m.firstLineLangId(reg.dlg, ci.child),
    total: timed ? (indefinite ? -1 : t.seconds) : null,
    remaining: timed
        ? (indefinite
              ? 10000
              : (t.seconds - ci.conditions.timeElapsed)
                    .clamp(0, t.seconds)
                    .toDouble())
        : null,
  );
}

/// Registration's Evaluation A: from [choice]'s link target to the first
/// visible node whose class-flag word has bit 0; with none the choice is not
/// registered, so a Conditional whose diesOff cases have died drops its
/// choice (see formats/telltale/dialog-choices.md, "Evaluation A").
/// Modelled as a walk like [presentationProps]; a visible Jump, Sequence,
/// Parallel or Marker counts as a match, as their evaluation is untraced.
bool reachesRegistrable(DlgManager m, FlowDoc dlg, FlowChild choice) {
  final seen = <int>{};
  bool walk(int id) {
    var cur = id;
    while (cur != nullDlgObjId && seen.add(cur)) {
      final n = dlg.node(cur);
      if (n == null) return false;
      if (m.isVisible(n.visibility, n.id)) {
        switch (n) {
          case ConditionalNode():
            for (final c in n.cases) {
              if (!m.isVisible(c.visibility, c.id, dlg: dlg)) continue;
              if (dlg.node(c.link.id) == null) continue;
              if (walk(c.link.id)) return true;
              break;
            }
          case StartNode() || TextNode() || NotesNode():
            break;
          default:
            return true;
        }
      }
      cur = n.next.id;
    }
    return false;
  }

  return walk(choice.link.id);
}

/// The presentation keys (module_dlg_choice_presentation.prop):
/// `Choice Display Text` and `Choice Icon`.
const kChoiceDisplayText = 0xbf8120cd40f4b410;
final kChoiceIcon = symbolOf('Choice Icon');

/// Registration's Evaluation B: from [choice], the presentation keys of the
/// choice and of every object the mode-2 walk visits (chain nodes, a
/// Conditional's first visible case, a Sequence's current element), up to a
/// Jump with `mChoiceTransparency` 0; later objects win (see
/// formats/telltale/dialog-choices.md, "Evaluation B") [ORACLE ep106
/// Mansion Dinner Freewalk]. Modelled as a walk without context or input
/// ids [INF]. The Sequence's element comes from [sequencePeekTarget] on the
/// Choices' own instance [inst] (null: Sequences are passed over).
Map<int, FlowProp> presentationProps(
  DlgManager m,
  FlowDoc dlg,
  FlowChild choice, {
  DlgInstance? inst,
}) {
  final out = <int, FlowProp>{};
  void take(FlowObjectProps p) {
    if (p.flags & 1 == 0) return;
    for (final fp in p.user?.props ?? const <FlowProp>[]) {
      if (fp.key.crc == kChoiceDisplayText || fp.key.crc == kChoiceIcon) {
        out[fp.key.crc] = fp;
      }
    }
  }

  final seen = <int>{};
  // True when the walk stopped at a matching Jump.
  bool walk(int id) {
    var cur = id;
    while (cur != nullDlgObjId && seen.add(cur)) {
      final n = dlg.node(cur);
      if (n == null) return false;
      if (m.isVisible(n.visibility, n.id)) {
        take(n.props);
        if (n is JumpNode && n.choiceTransparency == 0) return true;
        if (n is ConditionalNode) {
          for (final c in n.cases) {
            if (!m.isVisible(c.visibility, c.id, dlg: dlg)) continue;
            if (dlg.node(c.link.id) == null) continue;
            take(c.props);
            if (walk(c.link.id)) return true;
            break;
          }
        }
        if (n is SequenceNode && inst != null) {
          final e = sequencePeekTarget(inst, dlg, n);
          if (e != null && dlg.node(e.link.id) != null) {
            take(e.props);
            if (walk(e.link.id)) return true;
          }
        }
      }
      cur = n.next.id;
    }
    return false;
  }

  take(choice.props);
  walk(choice.link.id);
  return out;
}
