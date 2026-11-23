// Callbacks into Lua (see formats/telltale/dialog-runtime.md, "Callbacks into
// Lua").
import 'package:prismarine_snap/prismarine_snap.dart';

import '../model/flow.dart';
import '../model/nodes.dart';
import 'host.dart';

/// Node type names (case-insensitive); anything else is 20.
const nodeTypeIds = {
  'choices': 1,
  'conditional': 2,
  'chore': 3,
  'exchange': 4,
  'exit': 5,
  'idle': 6,
  'jump': 7,
  'logic': 8,
  'script': 9,
  'sequence': 10,
  'start': 11,
  'text': 12,
  'wait': 13,
  'notes': 14,
  'cancel choices': 15,
  'parallel': 16,
  'marker': 17,
  'storyboard': 18,
  'all': 21,
  'choices child': 22,
  'conditional child': 23,
};

int nodeTypeId(String name) => nodeTypeIds[name.toLowerCase()] ?? 20;

/// The type ids a downstream visibility test's node type flags name: bit
/// t - 1 for each type id t from 1 to 19 (see formats/telltale/
/// dialog-runtime.md, "Downstream visibility").
Set<int> downstreamTypeIds(int flags) => {
  for (var t = 1; t <= 19; t++)
    if (flags & (1 << (t - 1)) != 0) t,
};

/// The callback type of a node kind.
int callbackType(NodeKind k) => switch (k) {
  NodeKind.cancelChoices => nodeTypeIds['cancel choices']!,
  NodeKind.storyBoard => nodeTypeIds['storyboard']!,
  _ => nodeTypeIds[k.json]!,
};

/// [v] as `_ui64toa` prints it (unsigned decimal).
String u64Decimal(int v) => BigInt.from(v).toUnsigned(64).toString();

/// The registries: one function name per node type for begin and end
/// (a new one replaces the old; null stores ""), and the append-only lists of
/// dialog begin/end and choices-available function refs.
class DlgCallbacks {
  final _begin = <int, String>{}, _end = <int, String>{};
  final dialogBegin = <Object?>[];
  final dialogEnd = <Object?>[];
  final choicesAvailable = <Object?>[];

  /// A snapshot of the registrations.
  void snapWrite(SnapWriter w) {
    w
      ..map(_begin, w.int_, w.str)
      ..map(_end, w.int_, w.str)
      ..values(dialogBegin)
      ..values(dialogEnd)
      ..values(choicesAvailable);
  }

  void snapRead(SnapReader r) {
    r.mapInto(_begin, r.int_, r.str);
    r.mapInto(_end, r.int_, r.str);
    r.listInto(dialogBegin, r.value);
    r.listInto(dialogEnd, r.value);
    r.listInto(choicesAvailable, r.value);
  }

  /// Drops every registration (a Lua reset drops the engine's Lua refs).
  void clear() {
    _begin.clear();
    _end.clear();
    dialogBegin.clear();
    dialogEnd.clear();
    choicesAvailable.clear();
  }

  /// `DlgSetCallbackNodeBegin/End`; an unknown type is ignored.
  void setNode({required bool begin, required String type, String? function}) {
    final t = nodeTypeId(type);
    if (t == 20) return;
    (begin ? _begin : _end)[t] = function ?? '';
  }

  /// The type's function, then `all` unless the type is a child type
  /// (22/23); each as `DoString` of the callback text.
  void fireNode(
    FlowHost host, {
    required bool begin,
    required int type,
    required FlowDoc dlg,
    required int objectId,
    required int instance,
    required int count,
  }) {
    final map = begin ? _begin : _end;
    String text(String fn) =>
        '$fn("${dlg.dlog}", "dlg_id: ${u64Decimal(objectId)}", $instance, $count);';
    final f = map[type];
    if (f != null) host.doString(text(f));
    if (type != 22 && type != 23) {
      final a = map[21];
      if (a != null) host.doString(text(a));
    }
  }

  /// `Callbacks::Call`: each ref in insertion order with the
  /// instance id; a null ref (an unresolved global) is never called.
  void fireList(FlowHost host, List<Object?> list, int instance) {
    for (final f in [...list]) {
      if (f != null) host.callFunction(f, [instance]);
    }
  }
}
