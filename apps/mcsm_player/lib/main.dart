import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_scene/fscene.dart' show mipJobThreadRole;
// ignore: implementation_imports
import 'package:flutter_scene/src/render/frame_transients.dart'
    show rendererSubmissions;
import 'package:mcsm_slice_scene/mcsm_slice_scene.dart' show onMissingGlb;
import 'package:prismarine_debug/prismarine_debug.dart';
import 'package:prismarine_jobs/prismarine_jobs.dart'
    show lowerThreadQos, restoreThreadQos;
import 'package:prismarine_scene/prismarine_scene.dart' show FileAssetBundle;

import 'src/app/capture_mode.dart';
import 'src/app/debug/slice_replay.dart';
import 'src/app/launch/args.dart';
import 'src/app/player_host.dart';

// print, not debugPrint: throttled lines are lost at exit().
void log(String message) {
  final line = 'mcsm_player: $message';
  // ignore: avoid_print
  print(line);
  try {
    _logFile?.writeStringSync('$line\n');
  } on FileSystemException {
    // The console still has it.
  }
}

/// `MCSM_LOG_FILE=<file>`: the player's log lines also go there, written at
/// once (so they survive exit()). A Windows GUI program started from
/// Explorer, a scheduled task or SSH has no console for its output.
final RandomAccessFile? _logFile = () {
  final path = Platform.environment['MCSM_LOG_FILE'];
  if (path == null || path.isEmpty) return null;
  try {
    // Append: each isolate that logs opens it (the sim, the recorder's
    // encoders), and a truncating open emptied what the others wrote.
    return File(path).openSync(mode: FileMode.append);
  } on FileSystemException {
    return null;
  }
}();

Future<void> main(List<String> argv) async {
  WidgetsFlutterBinding.ensureInitialized();
  // Texture mip chains built during play run in the background role, off
  // the frame's threads (prismarine_jobs; flutter_scene P22).
  mipJobThreadRole = (lower: lowerThreadQos, restore: restoreThreadQos);
  // MCSM_GPU_PASS_LOG=<file>: which pass submitted each command buffer
  // (debug/gpu_pass_log.dart), for reading a Metal System Trace.
  if (_opt(argv, 'plan-replay') case final dir?) {
    try {
      await runPlanReplay(dir, _opt(argv, 'slice')!, log: log);
      exit(0);
    } catch (e, st) {
      log('error: $e\n$st');
      exit(1);
    }
  }
  final passLog = Platform.environment['MCSM_GPU_PASS_LOG'];
  if (passLog != null && passLog.isNotEmpty) {
    rendererSubmissions.debugOnSubmit = installGpuPassLog(
      passLog,
      skip: const ['frame_transients.dart'],
    );
  }
  // A file the slice names but lacks (data the game never shipped) is
  // drawn as the exe does and named in the log, never an error.
  FileAssetBundle.onMissing = (m) => log('warning: $m');
  onMissingGlb = (m) => log('warning: $m');
  final PlayerArgs args;
  try {
    args = PlayerArgs.parse(argv, env: Platform.environment);
  } on UsageError catch (e) {
    log('error: $e');
    exit(64);
  }
  runZonedGuarded(
    () async {
      try {
        if (args.capture != null) {
          await runCapture(args, log: log);
          exit(0);
        }
        runApp(PlayerHost(args, log: log));
      } catch (e) {
        log('error: $e');
        exit(1);
      }
    },
    (e, st) {
      log('error: $e\n$st');
      exit(1);
    },
  );
}

/// `--<name>=<value>` from [argv], for the debug modes read before the
/// player's own arguments.
String? _opt(List<String> argv, String name) {
  for (final a in argv) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}
