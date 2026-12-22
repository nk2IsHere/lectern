// Texts of the game's dialogs, read along the links between the nodes. An
// evaluation of a dialog takes an id that the game counts, thus a mod's call
// makes none.
import 'package:mcsm_flow/mcsm_flow.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

// alloc-cold: a text for a mod.
/// The first value that [read] finds from the node [from] of [dlg] on. With
/// [cases] the way goes on from a conditional through its last case, which
/// is the default one.
T? readAlong<T>(
  FlowDoc dlg,
  int from,
  T? Function(FlowNode n) read, {
  bool cases = false,
}) {
  var n = dlg.node(from);
  for (var i = 0; n != null && i < 32; i++) {
    final v = read(n);
    if (v != null) return v;
    n = dlg.node(
      cases && n is ConditionalNode && n.cases.isNotEmpty
          ? n.cases.last.link.id
          : n.next.id,
    );
  }
  return null;
}

// alloc-cold: a text for a mod.
/// The text of the node [name] of the dialog [file], such as `ui_menu.dlog`,
/// or null without one.
String? dialogText(GameSession s, String file, String name) {
  final dlg = s.dialogs.byName(file);
  final start = dlg?.nodesNamed(symbolOfLua(name)).firstOrNull;
  if (dlg == null || start == null) return null;
  final line = readAlong(
    dlg,
    start.id,
    (n) => n is TextNode ? n.langId : null,
    cases: true,
  );
  return line == null ? null : s.slice.lineById(line)?.text;
}

// alloc-cold: a mod's read of the episode.
/// The `id`, `season`, `number` and `title` of the episode of [s]. A part of
/// an episode that was sliced alone has the `id` only.
Map<String, Object?> episodeFacts(GameSession s) {
  final names = SliceOverlays.of(s.slice.root).stackNames;
  try {
    final d = gameDeclarations();
    for (final e in d.slices) {
      if (!e.isEpisode || !names.contains(e.name)) continue;
      final n = d.episodeNumber(e);
      return {
        'id': e.name,
        'season': d.seasons.indexWhere((v) => v.id == e.season) + 1,
        'number': n,
        'title': ?_title(s, n),
      };
    }
  } on DeclarationError {
    // The folder's name says enough.
  }
  return {'id': baseNameOf(s.slice.root)};
}

// alloc-cold: a mod's read of the episode.
/// The title of the season's episode [n] as the game's menus have it.
String? _title(GameSession s, int? n) {
  final panel = dialogText(s, 'ui_menu.dlog', 'episodes_panelTitleEpisode$n');
  // The panel's first line is the episode's number.
  final text = panel == null
      ? dialogText(s, 'ui_menu.dlog', 'epi_title$n')
      : panel.substring(panel.indexOf('\n') + 1);
  return text?.replaceAll(_markup, '').trim();
}

final _markup = RegExp('\\^[^^]*\\^|[“”"]|\\^');
