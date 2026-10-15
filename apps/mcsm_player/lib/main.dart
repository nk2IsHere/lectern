import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:mcsm_look_scene/mcsm_look_scene.dart' show AgentBounds;

import 'src/app/args.dart';
import 'src/app/capture_mode.dart';
import 'src/app/debug/gpu_bench.dart';
import 'src/app/player_host.dart';

// print, not debugPrint: throttled lines are lost at exit().
// ignore: avoid_print
void log(String message) => print('mcsm_player: $message');

Future<void> main(List<String> argv) async {
  WidgetsFlutterBinding.ensureInitialized();
  // --gpu-bench: the per-draw cost table (debug/gpu_bench.dart), then exit.
  if (argv.contains('--gpu-bench')) {
    (await runGpuBench()).forEach(log);
    exit(0);
  }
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
        AgentBounds.enabled = args.cull != 'off';
        runApp(PlayerHost(args, log: log));
      } catch (e) {
        log('error: $e');
        exit(1);
      }
    },
    (e, _) {
      log('error: $e');
      exit(1);
    },
  );
}
