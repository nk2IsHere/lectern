// The mods of the Mods page that are programs. Each is compiled and started in the
// background, one of the player only when the player trusts that very file.
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_programs/compile.dart' show CompileException;
import 'package:prismarine_programs/host.dart' show ProgramException;

import 'program_state.dart';

/// A mod's program that runs.
abstract interface class RunningProgram {
  /// The reason that it ended, or null while it runs.
  String? get endReason;

  /// Called with the reason when it ends by itself.
  set onEnd(void Function(String reason) told);

  /// Ends it and takes what it added out of Lectern.
  Future<void> stop();
}

/// Compiles the program [kernel] of [m] and starts it. [kernel] is a copy of
/// the file that the player trusts, which nothing else writes to.
typedef ProgramRunner =
    Future<RunningProgram> Function(PlayerMod m, File kernel);

/// The programs of the mods of the Mods page: those in the player's folder and
/// those of Lectern itself, which need no word of the player.
final class PlayerPrograms extends ChangeNotifier {
  PlayerPrograms({
    required this.run,
    required this.copies,
    this.log,
    this.inside = const [],
  });

  /// The programs of this run of Lectern, or null in a run without the player's
  /// mods.
  static PlayerPrograms? shared;

  /// Starts the programs of the mods that are on. The options must be known by
  /// now, as a program gets them at its start.
  static void begin({required bool developer}) {
    if (shared case final programs?) {
      programs.developer = developer;
      unawaited(programs.sync());
    }
  }

  final ProgramRunner run;

  /// The mods of Lectern whose code inside Lectern takes part in the place of
  /// their program.
  final List<String> inside;

  /// The folder for the copies of the trusted files.
  final String copies;
  final void Function(String line)? log;

  /// Called before each start of a program of the player.
  void Function()? onStart;

  /// Whether Developer Options is on, which the player's own work needs.
  bool developer = false;

  /// Whether the player still has to say what happens with the mods after a run
  /// that ended during them. No program of theirs starts before that.
  bool held = false;

  final _running = <String, ({String hash, RunningProgram program})>{};
  final _starting = <String, String>{};
  final _failed = <String, ({String hash, ProgramState state})>{};
  Future<void> _work = Future.value();

  /// The mods whose program runs.
  Iterable<String> get running => _running.keys;

  /// The state of the program of [m], which has one.
  ProgramState stateOf(PlayerMod m) {
    final p = m.program!;
    if (!p.fits) {
      return (stage: ProgramStage.otherVersion, reason: versionsOf(p));
    }
    if (!m.isConfirmed) {
      return (
        stage: ModTrust.knows(m.dir)
            ? ProgramStage.changed
            : ProgramStage.waits,
        reason: '',
      );
    }
    if (held && !m.shipped) return (stage: ProgramStage.held, reason: '');
    if (_starting[m.id] == m.programHash) {
      return (stage: ProgramStage.compiles, reason: '');
    }
    if (_failed[m.id] case final f? when f.hash == m.programHash) {
      return f.state;
    }
    if (_running[m.id]?.program.endReason case final why?) {
      return (stage: ProgramStage.stopped, reason: reasonOf(why));
    }
    return (stage: ProgramStage.ready, reason: '');
  }

  /// Makes the running programs those of the mods that take part now. A program
  /// that is in work already goes on. With [again] one that failed or ended
  /// starts again.
  Future<void> sync({bool again = false}) {
    if (!held) _takeOwnWork();
    if (again) _failed.clear();
    return _work = _work.then((_) => _sync(again: again));
  }

  /// Takes the present program of each folder that the player marked as own
  /// work.
  void _takeOwnWork() {
    if (!developer) return;
    PlayerMods.forget();
    var changed = false;
    for (final m in PlayerMods.all()) {
      if (m.program == null || m.isConfirmed || !ModTrust.isOwn(m.dir)) {
        continue;
      }
      ModTrust.setOwn(m.dir, m.programHash);
      changed = true;
    }
    if (changed) PlayerMods.forget();
  }

  Future<void> _sync({required bool again}) async {
    final wanted = {
      for (final m in PlayerMods.all())
        if (m.program != null && m.runs)
          if (m.shipped ? !inside.contains(m.id) : !held) m.id: m,
    };
    for (final id in _running.keys.toList()) {
      final r = _running[id]!;
      final stays =
          wanted[id]?.programHash == r.hash &&
          !(again && r.program.endReason != null);
      if (stays) continue;
      _running.remove(id);
      await r.program.stop();
      notifyListeners();
    }
    for (final m in wanted.values) {
      if (_running.containsKey(m.id)) continue;
      if (_failed[m.id]?.hash == m.programHash) continue;
      await _start(m);
    }
  }

  Future<void> _start(PlayerMod m) async {
    final hash = m.programHash;
    _starting[m.id] = hash;
    notifyListeners();
    File? copy;
    try {
      // What runs is a copy of the bytes that have this hash, as another
      // program can write to the mod's folder at any time.
      final bytes = File('${m.dir}/${ModProgram.file}').readAsBytesSync();
      final trusted = m.shipped || ModTrust.has(hash);
      if (ModProgram.hashOf(bytes) != hash || !trusted) {
        PlayerMods.forget();
        return;
      }
      copy = File('$copies/$hash.$pid.dill');
      copy
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(bytes);
      if (!m.shipped) onStart?.call();
      final program = await run(m, copy);
      _running[m.id] = (hash: hash, program: program);
      log?.call('mod ${m.id}: started');
      void ended(String reason) {
        log?.call('mod ${m.id}: stopped. ${reasonOf(reason)}');
        // The call that finds the end can belong to a build of the menu.
        scheduleMicrotask(notifyListeners);
      }

      program.onEnd = ended;
      if (program.endReason case final reason?) ended(reason);
    } on CompileException catch (e) {
      if (e.reason.contains('Unable to write')) {
        _fail(m, ProgramStage.stopped, _noRoom('The disk may be full.'));
        return;
      }
      _fail(
        m,
        ProgramStage.broken,
        e.reason.replaceAll(copy?.path ?? '', ModProgram.file),
      );
    } on ProgramException catch (e) {
      _fail(m, ProgramStage.stopped, reasonOf(e.reason));
    } on FileSystemException catch (e) {
      final why = e.osError?.message ?? e.message;
      _fail(m, ProgramStage.stopped, _noRoom('$why.'));
    } on Exception catch (e) {
      _fail(m, ProgramStage.stopped, '$e');
    } finally {
      _starting.remove(m.id);
      try {
        copy?.deleteSync();
      } on FileSystemException {
        // The copy holds nothing that the mod's folder does not.
      }
      notifyListeners();
    }
  }

  String _noRoom(String why) => 'Lectern could not write into $copies. $why';

  void _fail(PlayerMod m, ProgramStage stage, String reason) {
    log?.call('mod ${m.id}: not started. $reason');
    _failed[m.id] = (
      hash: m.programHash,
      state: (stage: stage, reason: reason),
    );
  }
}
