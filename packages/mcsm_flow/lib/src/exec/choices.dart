// Choices: registration, the choice pass, DlgSelectChoice, DlgGetChoices
// (REPORT-executor Q1, Q10; REPORT-rules Q2).
import '../model/flow.dart';
import '../model/nodes.dart';
import '../model/props.dart';
import 'callbacks.dart';
import 'commands.dart';
import 'conditions.dart';
import 'instance.dart';
import 'manager.dart';
import 'symbol.dart';

/// A `DlgChoiceInstance`: the choice child and its condition set.
class ChoiceInstance {
  ChoiceInstance(DlgManager m, this.dlg, this.child)
    : conditions = ConditionSetInstance(m, child.conditions);
  final FlowDoc dlg;
  final FlowChild child;
  final ConditionSetInstance conditions;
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

  /// The first line of the choice's chain (4d resolves its text).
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
    for (final c in visible) ChoiceInstance(m, dlg, c),
  ]);
  ctx.choices[node.id] = reg;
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
        _entry(reg, ci, timed),
];

DlgChoiceEntry _entry(ChoiceRegistration reg, ChoiceInstance ci, bool timed) {
  final t = ci.conditions.time;
  final indefinite = t == null || t.durationClass != 1;
  return DlgChoiceEntry(
    choiceId: ci.conditions.inputId,
    objectId: 'dlg_id: ${u64Decimal(ci.child.id)}',
    dlg: reg.dlg,
    child: ci.child,
    props: {
      for (final p in ci.child.props.user?.props ?? const <FlowProp>[])
        if (p.key.crc == kChoiceDisplayText || p.key.crc == kChoiceIcon)
          p.key.crc: p,
    },
    firstLineLangId: _firstLine(reg.dlg, ci.child),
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

/// The first line along the choice's chain (0x7bf3f0, INFERRED: the first
/// Exchange line reached by `next`).
int? _firstLine(FlowDoc dlg, FlowChild c) {
  var n = dlg.node(c.link.id);
  for (var guard = 0; n != null && guard <= dlg.nodes.length; guard++) {
    if (n is ExchangeNode && n.lines != null && n.lines!.lines.isNotEmpty) {
      return n.lines!.lines.first.langId;
    }
    n = dlg.node(n.next.id);
  }
  return null;
}

/// The presentation keys (module_dlg_choice_presentation.prop):
/// `Choice Display Text` and `Choice Icon`.
const kChoiceDisplayText = 0xbf8120cd40f4b410;
final kChoiceIcon = symbolOf('Choice Icon');
