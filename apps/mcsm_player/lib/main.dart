import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';

import 'src/app/args.dart';
import 'src/app/capture_mode.dart';
import 'src/app/realtime_mode.dart';
import 'src/app/session.dart';

// print, not debugPrint: throttled lines are lost at exit().
// ignore: avoid_print
void log(String message) => print('mcsm_player: $message');

Future<void> main(List<String> argv) async {
  WidgetsFlutterBinding.ensureInitialized();
  final PlayerArgs args;
  try {
    args = PlayerArgs.parse(argv);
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
        final session = await Session.open(args, log: log);
        runApp(PlayerApp(session, until: args.until, log: log));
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
