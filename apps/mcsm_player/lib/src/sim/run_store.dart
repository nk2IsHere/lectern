// The store of game saves of a run and what the run's recording keeps of it.
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

import '../app/debug/saves.dart';
import '../app/launch/args.dart';
import '../app/launch/season_store.dart';

/// Opens the store of a run that begins as [start] says, or as the start of
/// [replay] says without one. Returns it with the start that the run records.
///
/// A replay of a run with a store reads the snapshot that the run made of it
/// and saves nothing. With [goesOn] the person plays on after it and the run
/// then saves in the live store ([UserStore.goOn]). A run of its own saves in
/// the live store and keeps a snapshot of it for its replays. A replay from
/// before starts were recorded has its store in memory.
({UserStore? store, Map<String, Object?>? start}) openRunStore(
  PlayerArgs a, {
  required void Function(String) log,
  InputReplay? replay,
  Map<String, Object?>? start,
  bool goesOn = false,
}) {
  final run = start ?? replay?.start;
  if (run?['store'] case final String path) {
    // A run copied from another machine without its store snapshot boots on an
    // empty store, and its snapshots, which name the store's bundles, cannot
    // be read (InputReplay's localStorePath looks under this machine's
    // saves/snapshots).
    if (!Directory(path).existsSync()) {
      log(
        'route: its store $path is not on this machine; copy it into '
        '${mcsmPath('saves/snapshots')} for its saves and snapshots',
      );
    }
    return (
      store: UserStore(
        path,
        writable: false,
        live: goesOn ? seasonStore(a.saves, a.slice) : null,
      ),
      start: run,
    );
  }
  if (replay != null && start == null) return (store: null, start: run);
  final live = seasonStore(a.saves, a.slice);
  return (
    store: live == null ? null : UserStore(live),
    start: {
      // The chosen start's fields (a save, a debug button's script and
      // command), recorded for replays.
      ...?run,
      'kind': ?run?['kind'] ?? a.start,
      if (run?['choices'] == null && a.choices != null) 'choices': a.choices,
      if (run?['jesse'] == null && a.jesse != null) 'jesse': a.jesse,
      if (live != null)
        'store': snapshotStore(
          live,
          root: '${Directory(live).absolute.parent.path}/snapshots',
        ),
    },
  );
}
