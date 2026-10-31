// Lists the shipped debug menu's buttons for a slice's episode (column,
// row, text, script, command), as the launcher lists them.
//
// dart run tool/debug_menu.dart <slice>
import 'package:mcsm_game/mcsm_game.dart';

void main(List<String> args) {
  final s = GameSession(args[0], log: (_) {}, timeSeed: fixedTimeSeed);
  final entries = s.debugMenuEntries();
  for (final (i, e) in entries.indexed) {
    print(
      [i, e.column, e.row, e.text, e.script ?? '', e.command ?? ''].join('\t'),
    );
  }
}
