// Choices: registration, the choice pass, DlgSelectChoice, DlgGetChoices
// (REPORT-executor Q1, Q10; REPORT-rules Q2).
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

/// The Choices node at status 1 (0x7c11d0).
int registerChoices(DlgInstance inst, FlowDoc dlg, ChoicesNode node) {
  final m = inst.m;
  final ctx = inst.ctx;
  ctx.choices.remove(node.id)?.release();
  // The visibility pass: a throw-away instance per child (0x7beb80).
  final visible = <FlowChild>[];
  for (final c in node.choices) {
    final probe = ChoiceInstance(m, dlg, c);
    final v = m.isVisible(c.visibility, c.id);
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

/// The choice pass (0x7c1490) for [inst]: per registered Choices node, the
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
        if (pre.link.isNull || !m.isVisible(pre.visibility, pre.id)) continue;
        m.noteExecuted(pre.visibility, pre.id);
        if (!ci.child.link.isNull) pending.add((reg.dlg, ci.child.link.id));
        target = pre.link.id;
        break;
      }
      for (final post in reg.node.postChoice) {
        if (post.link.isNull || !m.isVisible(post.visibility, post.id)) {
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

/// Registration's Evaluation A (0x7c0990 → 0x7cc950 → 0x7cb940, criteria
/// Flags 1): from [choice]'s link target to the first visible node whose
/// class-flag word has bit 0; with none the choice is not registered
/// [EXE 0x7c0e05]. Words [EXE vtable slot 3]: Exchange 0x51, Choices 0x61,
/// Logic/Chore/Exit/Idle/Script/Wait 0x01 have it; Conditional 0x62 (its
/// first visible case's chain is searched), Jump 0x02, Start 0x42, Text
/// 0x54, Notes 0x48 don't. Modelled as a walk like [presentationProps]; a
/// visible Jump, Sequence, Parallel or Marker counts as a match (their
/// evaluation is untraced: the choice stays, as before). It matters once a
/// choice's Conditional has used up its diesOff cases: Ep108's Clutch talk
/// in env_snowyVillage (choice 94fe2aa6ccd806c2, whose two cases carry the
/// topic texts) drops out instead of staying as a blank option that loops.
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
              if (!m.isVisible(c.visibility, c.id)) continue;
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

/// Registration's Evaluation B (0x7c0990 → DlgVisitorPropCollector
/// 0x642310 / 0x6421d0, criteria class Jump): from [choice], the
/// presentation keys of the choice and of every object the mode-2 walk
/// visits (nodes along the chain, a Conditional's first visible case and its
/// chain, a Sequence's current element and its chain, nested), up to a Jump
/// with `mChoiceTransparency` 0; later objects win, parents' defaults aren't
/// copied. `DlgGetChoices` reports this set [EXE 0x70c467]. Modelled as a
/// walk: unlike the exe's evaluation it takes no context or input ids
/// [INFERRED]. The children visited (cases, elements) give their props as
/// the visitor's child visit 0x642310 does. In S1 this changes
/// env_wildernessMine b1dbcd3130cfacc1 (text on its cases) and three choices
/// whose text sits on Sequence elements: Ep106 env_creepyMansionInterior_
/// dinner's CassieSparklezChoices b724e83763af556d ("Cassie, you got upset
/// before.") and ShadowDanChoices 073c70715b0cf392, env_ellieCourtyard
/// f6d2ddc2ce849066 (one text per element) [ORACLE 2026-11-01, Wine:
/// DlgGetChoices and DlgChoicesGetDisplayProps]. The Sequence's element
/// comes from [sequencePeekTarget] on the Choices' own instance [inst]
/// (null: Sequences are passed over).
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
            if (!m.isVisible(c.visibility, c.id)) continue;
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
