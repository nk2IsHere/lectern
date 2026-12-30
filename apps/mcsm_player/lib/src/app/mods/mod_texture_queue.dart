// The preparing of the files of the player's mods while the main menu shows.
import 'dart:async';

import 'package:mcsm_paths/mcsm_paths.dart';

import 'mod_texture_job.dart';

/// Prepares the textures of the mods that are on and the files that they
/// restore from the shipped game, one mod after another in the player's order.
/// A run that ends early goes on from its finished textures the next time.
final class ModTextureQueue {
  ModTextureQueue(
    this._changed, {
    ModTextureJob? job,
    Future<Set<String>> Function() wanted = ModTextureJob.wanted,
  }) : _job = job ?? ModTextureJob(),
       _wanted = wanted {
    _job.addListener(_changed);
  }

  final void Function() _changed;
  final ModTextureJob _job;
  final Future<Set<String>> Function() _wanted;

  /// The mods whose textures wait or are in work, by their ids.
  Set<String> _left = const {};

  /// The reasons of the runs that failed, by the mods' ids. Such a mod waits
  /// until [look] is called again.
  final _failed = <String, String>{};
  Future<void>? _work;
  bool _again = false, _closed = false;

  /// Looks for mods with files to prepare and prepares them.
  void look() {
    if (_closed || PlayerMods.all().every((m) => !m.runs)) return;
    _failed.clear();
    _again = true;
    _work ??= _run().whenComplete(() => _work = null);
  }

  Future<void> _run() async {
    while (_again && !_closed) {
      _again = false;
      _left = await _wanted();
      if (_closed) return;
      _changed();
      for (final m in PlayerMods.all()) {
        if (!_left.contains(m.id) || !m.runs) continue;
        final done = await _job.run(m);
        if (_closed) return;
        if (_job.failure case final f? when !done) _failed[m.id] = f;
        _left = {..._left}..remove(m.id);
        _changed();
        if (_again) break;
      }
    }
  }

  /// Ends the work on the mod [id], whose files are about to change. [look]
  /// takes the work up again.
  Future<void> release(String id) async {
    if (_job.mod?.id != id) return;
    _job.cancel();
    await _job.ended;
  }

  /// The count of the textures done and of all while those of [m] are
  /// prepared, both 0 while they wait. Null when nothing is to do and for a mod
  /// that comes with Lectern, whose few files are ready within seconds.
  ({int done, int all})? progressOf(PlayerMod m) => m.shipped
      ? null
      : _job.mod?.id == m.id
      ? (done: _job.done, all: _job.all)
      : m.runs && _left.contains(m.id)
      ? (done: 0, all: 0)
      : null;

  /// The reason that the textures of [m] could not be prepared, or null. The
  /// log alone has the one of a mod that comes with Lectern.
  String? failureOf(PlayerMod m) => m.shipped ? null : _failed[m.id];

  void close() {
    _closed = true;
    _job
      ..removeListener(_changed)
      ..dispose();
  }
}
