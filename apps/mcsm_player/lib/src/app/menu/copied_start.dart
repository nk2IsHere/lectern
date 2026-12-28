// A start in a copy of a playthrough, which `Player.Start` asks for with
// `copy`. The copy is made before the episode opens.
import 'dart:async';
import 'dart:isolate';

import 'package:mcsm_game/mcsm_game.dart' show copyPlaythrough;

import 'game_menu.dart' show MenuStart;

/// Gives a way to start an episode that first makes the copy that the start
/// asks for, tells [copied] and calls [start]. A copy that fails starts
/// nothing and tells [log].
void Function(MenuStart) copiedStart(
  void Function(MenuStart) start, {
  required void Function(String line) log,
  required void Function(MenuStart start, Map<String, Object?> copy) copied,
}) {
  var copying = false;
  return (s) {
    final copy = s.start['copy'];
    if (copy is! Map) return start(s);
    if (copying) return;
    copying = true;
    final to = s.start['slot']! as String, from = copy['from']! as String;
    final save = copy['save']! as int;
    unawaited(
      _copy(copy['store']! as String, from, to, save)
          .then(
            (bundle) {
              copied(s, {'from': from, 'to': to, 'save': save});
              start((
                entry: s.entry,
                start: {'kind': 'continue', 'slot': to, 'save': bundle},
              ));
            },
            onError: (Object e) =>
                log('the copy of $from at its save $save failed: $e'),
          )
          .whenComplete(() => copying = false),
    );
  };
}

Future<String> _copy(String store, String from, String to, int save) =>
    Isolate.run(() => copyPlaythrough(store, from: from, to: to, save: save));
