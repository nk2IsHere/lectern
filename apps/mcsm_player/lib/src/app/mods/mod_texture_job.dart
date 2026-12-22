// The preparing of a mod's textures by the bundled `mcsm` tool, for the Mods
// page.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_setup/mcsm_setup.dart' show ProcessJob;

import '../setup/tool_path.dart';

/// Runs `mcsm mods prepare` for one mod at a time and notifies its listeners
/// of each step. The textures prepared before stay in use until a run is
/// done.
final class ModTextureJob extends ChangeNotifier {
  ModTextureJob({String? tool, String? game}) : _tool = tool, _game = game;

  final String? _tool, _game;
  Process? _process;
  bool _cancelled = false, _disposed = false;
  Completer<void>? _ended;

  /// Completes once the run in work has ended.
  Future<void> get ended => _ended?.future ?? Future.value();

  /// The mod in work, null while none is.
  PlayerMod? get mod => _mod;
  PlayerMod? _mod;

  /// The textures done and all of them. Both are 0 until the first is done.
  int get done => _done;
  int get all => _all;
  int _done = 0, _all = 0;

  /// The reason that the last run failed, or null. A cancelled run has none.
  String? get failure => _failure;
  String? _failure;

  /// The ids of the mods with textures to prepare for the converted game,
  /// those that are on. It reads the description of every overlay of the
  /// game, about 0.4 seconds of work, on another isolate.
  static Future<Set<String>> wanted({String? game}) {
    final root = PlayerMods.root, dir = game ?? gameDir();
    if (root == null) return Future.value(const {});
    return Isolate.run(() {
      PlayerMods.root = root;
      return {
        for (final m in PlayerMods.all())
          if (m.on && ModTextures.wanted(m, dir)) m.id,
      };
    });
  }

  /// Prepares the textures of [m]. Returns whether they are ready. A second
  /// call while one runs returns false.
  Future<bool> run(PlayerMod m) async {
    if (_mod != null) return false;
    _mod = m;
    _done = _all = 0;
    _failure = null;
    _cancelled = false;
    _ended = Completer();
    _notify();
    final last = <String>[];
    var code = 1;
    ProcessJob? job;
    try {
      final tool = _tool ?? mcsmToolPath();
      if (tool == null) throw const ProcessException('mcsm', []);
      final p = _process = await Process.start(
        tool,
        [
          'mods',
          'prepare',
          m.dir,
          '--game=${_game ?? gameDir()}',
          '--stop-with-stdin',
        ],
        environment: {'MCSM_DATA': mcsmPath('')},
      );
      job = ProcessJob.of(p.pid);
      if (_cancelled) await p.stdin.close();
      Future<void> read(Stream<List<int>> s) async {
        await for (final l
            in s.transform(utf8.decoder).transform(const LineSplitter())) {
          if (_progress.firstMatch(l) case final x?) {
            _done = int.parse(x[1]!);
            _all = int.parse(x[2]!);
            _notify();
          } else if (l.isNotEmpty) {
            last.add(l);
          }
        }
      }

      final reads = [read(p.stdout), read(p.stderr)];
      code = await p.exitCode;
      await Future.wait(reads);
    } on IOException {
      last.add('The mcsm tool did not start.');
    } finally {
      _process = null;
      job?.close();
    }
    if (code != 0 && !_cancelled) {
      _failure = last.firstOrNull ?? 'The mcsm tool ended with code $code.';
    }
    if (code == 0) PlayerMods.forget();
    _mod = null;
    _ended?.complete();
    _notify();
    return code == 0;
  }

  static final _progress = RegExp(r'^progress: (\d+)/(\d+) ');

  /// A run that [dispose] cancelled ends after it.
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Ends the run in work. The next run of the mod goes on from its finished
  /// textures.
  void cancel() {
    if (_mod == null) return;
    _cancelled = true;
    // The tool ends once its standard input closes.
    _process?.stdin.close().ignore();
  }

  @override
  void dispose() {
    cancel();
    _disposed = true;
    super.dispose();
  }
}
