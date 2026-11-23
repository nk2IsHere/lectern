// The Text2 component's source string (see formats/telltale/engine-api/
// dialog.md, "Text agents' strings"): a text agent shows the first visible
// Text node a mode-3 evaluation reaches from its "Text Dialog 2.0 Node Name"
// in its own "Text Dialog 2.0 File", else its "Text String". Resolution is
// lazy: a File or Node Name change only marks it dirty; the layout
// (drawing, TextGetExtents) resolves.
import 'package:mcsm_flow/mcsm_flow.dart' show DlgStartName, TextNode;
import 'package:mcsm_lua/mcsm_lua.dart' show f32;
import 'package:mcsm_runtime/mcsm_runtime.dart' show PropSet;
import 'package:prismarine_snap/prismarine_snap.dart';

import '../lua/objects.dart' show luaString, symbolOfLua;
import '../scenes/scenes.dart';
import '../session/session.dart';

final _string = symbolOfLua('Text String');
final _file = symbolOfLua('Text Dialog 2.0 File');
final _node = symbolOfLua('Text Dialog 2.0 Node Name');

/// One text agent's dialog text (layout object T: +0x9c, +0xa0, +0xbc,
/// dirty +0xd8).
class AgentText {
  AgentText(this.s, this.agent) {
    // A changed value marks the dialog text dirty.
    s.onKey(agent, _file, snapKey(this));
    s.onKey(agent, _node, snapKey(this));
    // Registration pushes the current values in.
    _changed();
  }

  /// A text a snapshot's restore makes (its state follows).
  AgentText.snapNew(this.s, this.agent);

  /// The key callback that marks the text dirty (a snapshot's recipe).
  static void Function(PropSet, int) snapKey(AgentText t) =>
      snapFn((PropSet _, int _) => t._changed(), 'game.textKey', [t]);

  void snapWrite(SnapWriter w) {
    w
      ..strOrNull(_dlg)
      ..str(_name)
      ..boolean(dirty)
      ..str(resolved);
  }

  void snapRead(SnapReader r) {
    _dlg = r.strOrNull();
    _name = r.str();
    dirty = r.boolean();
    resolved = r.str();
  }

  final GameSession s;
  final GameAgent agent;
  String? _dlg;
  String _name = '';
  bool dirty = false;

  /// The resolved dialog text (Lua bytes), "" when none.
  String resolved = '';

  void _changed() {
    final p = s.propsOf(agent);
    final dlg = switch (p.get(_file)?.value) {
      {'file': final String f} when f.isNotEmpty => f,
      final String f when f.isNotEmpty => f,
      _ => null,
    };
    final name = switch (p.get(_node)?.value) {
      final String n => n,
      _ => '',
    };
    if (dlg == _dlg && name == _name) return;
    _dlg = dlg;
    _name = name;
    dirty = true;
  }

  /// Re-resolve when dirty; null file, an unloaded dialog or an
  /// empty name keep "" (no evaluation). The evaluation (one context id,
  /// mode 3, first visible Text node) runs from the first node of that name.
  void resolve() {
    if (!dirty) return;
    dirty = false;
    resolved = '';
    final file = _dlg;
    if (file == null || _name.isEmpty) return;
    final dlg = s.dialogs.byName(
      file.toLowerCase().endsWith('.dlog') ? file : '$file.dlog',
    );
    if (dlg == null) return;
    final r = s.dlg.evaluate(
      dlg,
      DlgStartName(symbolOfLua(_name)),
      'text',
      update: true,
    );
    if (r == null) return;
    final node = r.dlg.node(r.nodeId);
    if (node is! TextNode) return;
    resolved = luaString(s.slice.lineById(node.langId)?.text ?? '');
  }

  /// The source string as Lua bytes: the dialog text when non-empty, else
  /// "Text String".
  String get text {
    if (resolved.isNotEmpty) return resolved;
    return switch (s.propsOf(agent).get(_string)?.value) {
      final String t => luaString(t),
      _ => '',
    };
  }
}

/// The playback fraction a Text2 agent linked to a subtitle line shows
/// (formats/telltale/visual/text.md, "Playback", Percent To Display ≥ 1): with the linked
/// resource controller's length over 0.75 s, `time / (length − 0.75)`
/// saturated, else 1 (float32 as the exe). Null without a link; the draw
/// then takes Percent To Display alone (`textPlayback`, mcsm_look).
double? textLineProgress(GameAgent a) {
  final rc = a.textLine?.controller;
  if (rc == null) return null;
  final len = f32(rc.length);
  if (!(len > 0.75)) return 1;
  var p = f32(f32(rc.time) / f32(len - 0.75));
  if (!(p >= 0)) p = 0;
  if (f32(p - 1) >= 0) p = 1;
  return p;
}
