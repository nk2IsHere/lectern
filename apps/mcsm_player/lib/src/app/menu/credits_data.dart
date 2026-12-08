// The seasons' credits as the game's credits scenes build them from each
// episode's ui_credits<episode> dialog and its texts. S1 shows the text
// node of the dialog's `text_title` start on the title agent and the one of
// `text_credits` on the roll's agent [SRC S1 Credits.lua]. S2 joins the text
// chains of the dialog's `Department Credits Text` folder, then the
// `text_legal` and `text_final` texts, each after the number of empty
// lines its node's props give, and shows `text_episodeTitle` on the title
// agent [SRC S2 Credits.lua, PopulateCreditText; Dialog.lua,
// Dialog_GetTextInChain].
import 'dart:convert';
import 'dart:ui' show Color;

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import '../setup/setup_declared.dart' show seasonEngine, seasonIdOf;

/// The CRC64 symbols of the start nodes' names, as the flows keep them
/// where the symbol table lacks the name [LOCAL ui_credits105.flow].
const _textTitle = '8fdd19feb34f22e6';
const _textCredits = '9fb9278086937681';
const _episodeTitle = '3b476bb12738b045';
const _legal = '170a9a1b79c083af';
const _final = '0b95b595d0d19f3d';
const _departmentSpacing = 'c5673862852d161d';

/// The credits text agents' colour, (0.9, 0.9, 0.85) [SRC Credits.lua,
/// ui_credits_text.prop and ui_creditsClosing_text.prop].
const _creditsColor = Color.fromRGBO(230, 230, 217, 1);

/// S1's credits draw in Mojang Bitmap with ui_text.prop's shadow, the
/// title 1.1 times as large [SRC S1 ui_credits_text.prop, Credits.lua].
const _rollStyle = UiTextStyle(
  font: 'GameplayDisplaySmall',
  color: _creditsColor,
  shadowHeight: 3,
  shadowColor: Color(0xB3000000),
);

/// S2's credits draw in ui_text.prop's GameplayBodySmall, the roles and the
/// title in their own markup [SRC S2 ui_text.prop].
const _chainStyle = UiTextStyle(
  font: 'GameplayBodySmall',
  color: _creditsColor,
  shadowHeight: 2,
  shadowColor: Color(0xCC000000),
);

/// The credits of [season]'s episodes in story order, each labelled by
/// [label]. An episode without its dialog or texts is left out.
List<UiCredits> seasonCredits(int season, String Function(int) label) {
  final dir = '${gameDir()}/${seasonIdOf(season)}';
  final out = <UiCredits>[];
  for (var e = 1; e <= 9; e++) {
    final ep = season * 100 + e;
    final flow = overlayGameFile(dir, 'flows/ui_credits$ep.flow.json');
    final landb = overlayGameFile(
      dir,
      'json/landb/ui_credits${ep}_english.landb.json',
    );
    if (flow == null || landb == null) continue;
    try {
      final d = _Dialog(
        jsonDecode(flow.readAsString()) as Map,
        landbTexts(jsonDecode(landb.readAsString()) as Map),
      );
      out.add(
        seasonEngine(season) == TracedExe.gameApp
            ? _seasonOne(d, label(e))
            : _seasonTwo(d, label(e)),
      );
    } on Object {
      continue;
    }
  }
  return out;
}

/// S1's title agent shows the episode's own title, such as "Episode 5:
/// Order Up!", which labels the picker in place of [label].
UiCredits _seasonOne(_Dialog d, String label) {
  final title = d.textAt(_textTitle);
  return UiCredits(
    label: title.isEmpty ? label : title,
    title: '',
    blocks: [d.textAt(_textCredits).replaceAll('\t', '').trimRight()],
    gaps: const [0],
    style: _rollStyle,
    titleStyle: _rollStyle.copyWith(glyphScale: 1.1),
  );
}

UiCredits _seasonTwo(_Dialog d, String label) {
  final blocks = <String>[];
  final gaps = <int>[];
  final between = d.newlines(_departmentSpacing) ?? 1;
  for (final head in d.folderHeads('Department Credits Text')) {
    final t = d.chainText(head);
    if (t.isEmpty) continue;
    blocks.add(t);
    gaps.add(blocks.length == 1 ? 2 : between);
  }
  for (final n in [_legal, _final]) {
    final t = d.textAt(n);
    if (t.isEmpty) continue;
    blocks.add(t);
    gaps.add(d.newlines(n) ?? 1);
  }
  return UiCredits(
    label: label,
    title: d.textAt(_episodeTitle),
    blocks: blocks,
    gaps: gaps,
    style: _chainStyle,
    titleStyle: _chainStyle,
  );
}

/// The texts of a language database by their ids.
Map<int, String> landbTexts(Map landb) {
  final out = <int, String>{};
  final map = ((landb['root'] as Map)['mLanguageResources'] as Map)[r'$map'];
  for (final e in (map as List).cast<List>()) {
    final r = e[1] as Map;
    out[e[0] as int] =
        ((r['mResolvedLocalData'] as Map)['mText'] as String?) ?? '';
  }
  return out;
}

/// A credits dialog's nodes and texts.
final class _Dialog {
  _Dialog(Map flow, this.texts)
    : folders = (flow['folders'] as List).cast<Map>(),
      nodes = {
        for (final n in (flow['nodes'] as List).cast<Map>())
          n['id'] as String: n,
      };

  final List<Map> folders;
  final Map<String, Map> nodes;
  final Map<int, String> texts;

  static String? _sym(Object? name) => (name as Map?)?[r'$sym'] as String?;

  Map? _named(String sym) =>
      nodes.values.where((n) => _sym(n['name']) == sym).firstOrNull;

  static String? _next(Map n) => (n['next'] as Map?)?['to'] as String?;

  /// The first text node from [id] on, past starts and other nodes.
  Map? _textFrom(String? id) {
    for (var i = 0; id != null && i < 64; i++) {
      final n = nodes[id];
      if (n == null) return null;
      if (n['kind'] == 'text') return n;
      id = _next(n);
    }
    return null;
  }

  String _text(Map n) => texts[n['langId'] as int] ?? '';

  /// The text of the first text node after the start named [sym].
  String textAt(String sym) {
    final start = _named(sym);
    final t = start == null ? null : _textFrom(_next(start));
    return t == null ? '' : _text(t);
  }

  /// The texts of the chain from [head] joined by line breaks.
  String chainText(String head) {
    final out = <String>[];
    var t = _textFrom(head);
    while (t != null) {
      out.add(_text(t));
      t = _textFrom(_next(t));
    }
    return out.join('\n');
  }

  /// The nodes the children of the folder named [name] link to, in order.
  List<String> folderHeads(String name) => [
    for (final f in folders)
      if ((f['name'] as Map?)?['name'] == name)
        for (final c in (f['children'] as List).cast<Map>())
          if ((c['link'] as Map?)?['to'] case final String to) to,
  ];

  /// The `Number of Newlines` user prop of the start named [sym].
  int? newlines(String sym) {
    final props = ((_named(sym)?['props'] as Map?)?['user'] as Map?)?['props'];
    for (final p in (props as List? ?? const []).cast<Map>()) {
      if ((p['key'] as Map?)?['name'] == 'Number of Newlines') {
        return (p['value'] as num?)?.toInt();
      }
    }
    return null;
  }
}
