// The setup's state as the player changes it, with the search for the installs
// and their checks, the folders that the player chooses and the game
// folder's choices.
import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_setup/mcsm_setup.dart';
import 'package:prismarine_jobs/prismarine_jobs.dart' show readMemory;

import 'setup_data.dart';

/// Finds the installs of both seasons and checks each, on a worker isolate.
/// Each season takes its first usable install, else its first found.
Future<Map<int, SetupInstall>> searchInstalls({String? checkout}) =>
    Isolate.run(() async {
      final found = findInstalls(SetupHost.current(checkout: checkout));
      final out = <int, SetupInstall>{};
      for (final season in const [1, 2]) {
        final of = [
          for (final c in found)
            if (c.folder.season.season == 's$season') c,
        ];
        InstallReport? first;
        InstallCandidate? firstAt;
        for (final c in of) {
          final r = await checkInstall(c.dir);
          if (r.usable) {
            out[season] = SetupInstall(report: r, store: c.store, found: of);
            break;
          }
          first ??= r;
          firstAt ??= c;
        }
        out[season] ??= SetupInstall(
          report: first,
          store: firstAt?.store,
          found: of,
        );
      }
      return out;
    });

/// The setup's state, which the setup's pages draw and change.
final class SetupController extends ChangeNotifier {
  SetupController({SetupState? state, String? folder})
    : _state =
          state ??
          SetupState(
            folder: folder ?? mcsmPath(''),
            cores: Platform.numberOfProcessors,
          ) {
    unawaited(
      freeMemoryGb().then((gb) => state = _state.copyWith(freeMemoryGb: gb)),
    );
  }

  SetupState _state;
  SetupState get state => _state;

  set state(SetupState s) {
    _state = s;
    notifyListeners();
  }

  /// The tab shown, an index of the setup's tabs.
  int tab = 0;

  void setTab(int t) {
    tab = t;
    notifyListeners();
  }

  /// Searches for the installs again and checks them.
  Future<void> search() async {
    if (_state.searching) return;
    state = _state.copyWith(searching: true);
    try {
      final found = await searchInstalls(checkout: mcsmRepo());
      // A folder that the player chose stays when the search finds none.
      state = _state.copyWith(
        installs: {
          for (final s in const [1, 2])
            s: found[s]?.report == null && _state.installs[s]?.store == null
                ? _state.installs[s] ?? found[s]!
                : found[s]!,
        },
      );
    } finally {
      state = _state.copyWith(searching: false);
    }
  }

  /// Checks the folder [dir] that the player chose for [season] and takes
  /// it. A folder of the other season goes to that season.
  Future<void> chooseInstall(int season, String dir) async {
    final r = await checkInstall(dir);
    final s = switch (r.season?.season) {
      's1' => 1,
      's2' => 2,
      _ => season,
    };
    final found = _state.installs[s]?.found ?? const [];
    state = _state.copyWith(
      installs: {
        ..._state.installs,
        s: SetupInstall(report: r, found: found),
      },
    );
  }

  /// Takes the install at [index] of the ones found for [season].
  Future<void> pickInstall(int season, int index) async {
    final found = _state.installs[season]?.found ?? const [];
    if (index < 0 || index >= found.length) return;
    final c = found[index];
    final r = await checkInstall(c.dir);
    state = _state.copyWith(
      installs: {
        ..._state.installs,
        season: SetupInstall(report: r, store: c.store, found: found),
      },
    );
  }

  /// Takes [dir] as the game folder and reads its disk's free space.
  Future<void> chooseFolder(String dir) async {
    state = _state.copyWith(folder: dir);
    await readFreeSpace();
  }

  Future<void> readFreeSpace() async {
    final free = await freeDiskBytes(_state.folder);
    if (free != null) state = _state.copyWith(freeBytes: free);
  }

  void setSeasons(SetupSeasons s) => state = _state.copyWith(seasons: s);
  void setFemale(bool v) => state = _state.copyWith(female: v);
  void setTasks(int n) => state = _state.copyWith(tasks: n);
}

/// The memory free for new work in whole GB, the OS's available memory on
/// Linux and Windows, the free, inactive and speculative pages on macOS.
/// Returns 0 when the OS does not say.
Future<int> freeMemoryGb() async {
  try {
    final r = readMemory();
    final mb = r.availableMb ?? r.cgroupRoomMb ?? r.commitRoomMb;
    if (mb != null) return mb ~/ 1024;
    if (!Platform.isMacOS) return 0;
    final out = (await Process.run('vm_stat', const [])).stdout as String;
    final page = int.tryParse(
      RegExp(r'page size of (\d+) bytes').firstMatch(out)?[1] ?? '',
    );
    var pages = 0;
    for (final k in const ['free', 'inactive', 'speculative']) {
      pages +=
          int.tryParse(
            RegExp('Pages $k:\\s+(\\d+)').firstMatch(out)?[1] ?? '',
          ) ??
          0;
    }
    return page == null ? 0 : pages * page ~/ (1 << 30);
  } on Object catch (_) {
    return 0;
  }
}
