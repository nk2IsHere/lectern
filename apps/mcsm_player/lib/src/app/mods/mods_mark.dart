// The mark of a session with the player's mods, a file in the mods folder
// from before the session opens until it ends. A mark that the start of
// Lectern finds means that Lectern ended during such a session.
import 'dart:io';

import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:mcsm_paths/mcsm_paths.dart';

import '../platform/quit.dart';
import 'scripts/player_scripts.dart';

abstract final class ModsMark {
  static const file = '.session';

  static File? get _file => switch (PlayerMods.root) {
    final r? => File('$r/$file'),
    null => null,
  };

  static bool _left = false;

  /// True when the last run of Lectern ended during a session with mods and
  /// the player did not answer the question about it yet.
  static bool get left => _left;

  static AppLifecycleListener? _quit;

  /// Reads the mark that the last run left. From then on a quit of the
  /// program, such as a closed window, deletes the mark of this run and
  /// keeps the values of the player scripts.
  ///
  /// Lectern then ends its process itself, here on Windows and in the runner on
  /// macOS. The other answer to the request would shut the engine and Dart
  /// down, and Dart waits without end for the parts of the mods that are
  /// programs of their own.
  static void start() {
    _left = _file?.existsSync() ?? false;
    _quit ??= AppLifecycleListener(onExitRequested: () async => quit());
    onWindowClosed(_end);
  }

  /// Ends Lectern as the player asked for it, so that the next start finds no
  /// mark of this run.
  static Never quit() {
    _end();
    quitPlayer(0);
  }

  static void _end() {
    PlayerScripts.shared?.quit();
    if (!_left) clear();
  }

  /// The player answered the question about the mark.
  static void answered() {
    _left = false;
    clear();
  }

  /// Sets the mark before a session of [slice] opens, when a mod that the
  /// player added applies to it.
  static void set(String slice) {
    if (PlayerMods.active(slice).every((m) => m.shipped)) return;
    _write();
  }

  /// Sets the mark before a program of the player starts. A program can end
  /// Lectern at any time, also in the main menu, so the mark stays until
  /// Lectern ends.
  static void setForPrograms() {
    _programs = true;
    _write();
  }

  static bool _programs = false;

  static void _write() {
    try {
      _file?.writeAsStringSync('');
    } on FileSystemException {
      // Nothing asks after a crash then.
    }
  }

  /// Takes the mark away at the end of a session.
  static void sessionEnded() {
    if (!_programs) clear();
  }

  static void clear() {
    try {
      final f = _file;
      if (f != null && f.existsSync()) f.deleteSync();
    } on FileSystemException {
      // The next start asks once more.
    }
  }
}

/// Logs the player's mods in their order, each with its version and state.
void logPlayerMods(void Function(String line) log) {
  if (PlayerMods.root == null) return log("the player's mods: off in this run");
  final all = PlayerMods.all();
  if (all.isEmpty) return;
  log("the player's mods, the first on top:");
  for (final m in all) {
    final version = m.version.isEmpty ? '' : ' ${m.version}';
    log(
      '  ${m.id}$version: '
      '${m.problem ?? (m.on ? 'on' : 'off')}',
    );
  }
}
