import 'dart:async';
import 'dart:io';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_scene/fscene.dart' show ResourceRealizer;
import 'package:flutter_scene/scene.dart' show JointPool;
// ignore: implementation_imports
import 'package:flutter_scene/src/surface.dart' show Surface;
import 'package:mcsm_look_scene/mcsm_look_scene.dart'
    show TtGlow, TtShadows, TtMeshInstancer, AgentBounds, displayPassthrough;
import 'package:mcsm_slice_scene/mcsm_slice_scene.dart'
    show FileAssetBundle, onMissingGlb;

import 'src/app/capture_mode.dart';
import 'src/app/debug/draw_census.dart';
import 'src/app/debug/gpu_bench.dart';
import 'src/app/debug/gpu_pass_log.dart';
import 'src/app/debug/s2_replay.dart';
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
  // --gpu-bench: the per-draw cost table (debug/gpu_bench.dart), then exit.
  if (argv.contains('--gpu-bench')) {
    (await runGpuBench()).forEach(log);
    exit(0);
  }
  // MCSM_GPU_PASS_LOG=<file>: which pass submitted each command buffer
  // (debug/gpu_pass_log.dart), for reading a Metal System Trace.
  if (_opt(argv, 's2-replay') case final dir?) {
    try {
      await runS2Replay(dir, _opt(argv, 'slice')!, log: log);
      exit(0);
    } catch (e, st) {
      log('error: $e\n$st');
      exit(1);
    }
  }
  final passLog = Platform.environment['MCSM_GPU_PASS_LOG'];
  if (passLog != null && passLog.isNotEmpty) installGpuPassLog(passLog);
  // MCSM_DRAW_CENSUS=<file>[,<n>]: every draw of one frame in n
  // (debug/draw_census.dart), for counting what could be instanced.
  final census = Platform.environment['MCSM_DRAW_CENSUS'];
  if (census != null && census.isNotEmpty) installDrawCensus(census);
  // MCSM_DISPLAY_DECODE=1: the Tt look's former resolve (a decode pass to
  // linear, the resolve's sRGB encode back) instead of the display-space
  // passthrough (comparisons).
  if (Platform.environment['MCSM_DISPLAY_DECODE'] == '1') {
    displayPassthrough = false;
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
  // One set of intermediate render targets for every scene (flutter_scene
  // P11), and the targets of scenes that stopped drawing released
  // (`--shared-targets=off` keeps one set per scene).
  TtGlow.maskOverPrepassDefault = args.glowMaskOverPrepass;
  TtShadows.retainedDefault = args.retainedDraws;
  // Instanced draws (`--instancing`): one joints texture a frame for every
  // skin (flutter_scene P36), so draws differing only per agent can merge.
  JointPool.enabled = args.instancing.isNotEmpty;
  TtShadows.instancingDefault = args.instancing.isNotEmpty;
  TtShadows.instanceMaps = args.instancing.contains('maps');
  TtShadows.instanceGBuffer = args.instancing.contains('gbuffer');
  TtMeshInstancer.enabled = args.instancing.contains('colour');
  if (args.sharedTargets) {
    Surface.shareTransients = true;
    // And one GPU copy of each texture file for every scene (P12).
    ResourceRealizer.shareAssetTextures = true;
    SchedulerBinding.instance.addPersistentFrameCallback(
      (_) => Surface.endDisplayFrame(),
    );
  }
  runZonedGuarded(
    () async {
      try {
        if (args.capture != null) {
          await runCapture(args, log: log);
          exit(0);
        }
        AgentBounds.enabled = args.cull != 'off';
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
