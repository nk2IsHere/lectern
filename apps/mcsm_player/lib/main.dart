import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:mcsm_look_scene/mcsm_look_scene.dart'
    show FrameOutputs, LookStates;
import 'package:mcsm_paths/mcsm_paths.dart'
    show
        DeclarationError,
        McsmRelease,
        PlayerMods,
        SliceOverlays,
        gameDeclarations,
        gameDir,
        mcsmPath;
import 'package:mcsm_ui/mcsm_ui.dart' show ModScreens, UiSettingsExtensions;
import 'package:prismarine_debug/prismarine_debug.dart';
import 'package:prismarine_render/prismarine_render.dart' show onGpuSubmit;

import 'src/app/capture_mode.dart';
import 'src/app/debug/slice_replay.dart';
import 'src/app/launch/args.dart';
import 'src/app/launch/launcher_settings.dart';
import 'src/app/mods/mods_mark.dart';
import 'src/app/mods/player_programs.dart';
import 'src/app/mods/programs/mod_programs.dart';
import 'src/app/mods/scripts/player_scripts.dart';
import 'src/app/platform/frame_delivery.dart';
import 'src/app/platform/frame_rate_limit.dart';
import 'src/app/platform/ui_msaa.dart';
import 'src/app/platform/window_mode.dart';
import 'src/app/player_host.dart';
import 'src/app/update/updater.dart';
import 'src/mods.dart';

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
  FrameOutputs.offscreen = _opt(argv, 'capture') != null;
  final inside = (_opt(argv, 'mods-inside') ?? '').split(',');
  for (final id in ModPrograms.shipped) {
    if (!inside.contains(id)) await ModPrograms.start(id, log: log);
  }
  registerBuildMods(screens: true, running: ModPrograms.running.values);
  UiSettingsExtensions.register(UiMsaaSetting(log: log));
  UiSettingsExtensions.register(FrameRateLimitSetting());
  UiSettingsExtensions.register(FrameDeliverySetting());
  LookStates.shared.log = log;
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
    onGpuSubmit = installGpuPassLog(passLog, skip: const ['gpu_submit.dart']);
  }
  final PlayerArgs args;
  try {
    args = PlayerArgs.parse(argv, env: Platform.environment, note: log);
  } on UsageError catch (e) {
    log('error: $e');
    exit(64);
  }
  Updater.shared.log = log;
  PlayerMods.root = args.modsRoot;
  logPlayerMods(log);
  if (args.modsRoot != null && args.capture == null && args.route == null) {
    PlayerScripts.shared = PlayerScripts(log: log);
    ModScreens.savePreview = PlayerScripts.shared!.library.previewOf;
  }
  ModsMark.start();
  if (args.modsRoot != null) {
    PlayerPrograms.shared =
        PlayerPrograms(
            copies: mcsmPath('programs'),
            run: (m, kernel) => ModPrograms.runTrusted(m, kernel, log: log),
            log: log,
            inside: inside,
          )
          ..onStart = ModsMark.setForPrograms
          // A run that draws into files has the mods of Lectern alone.
          ..held = args.capture != null || ModsMark.left;
  }
  // A run that nobody watches keeps its window where the runner put it.
  if (!args.background && args.capture == null) {
    unawaited(
      WindowModes.shared.start(
        LauncherSettings(mcsmPath('launcher.json')),
        log: log,
      ),
    );
  }
  if (McsmRelease.current case final r?) {
    log(
      'release ${r.version} (${r.commit}): tools in ${r.tools}, '
      'mods and shader sources in ${r.resources}, mods of the game folder: '
      '${_gameMods()}',
    );
  }
  // The player plays no season without the declarations of the base game.
  try {
    final d = gameDeclarations();
    log(
      'declarations: seasons ${[for (final s in d.seasons) s.id].join(', ')}, '
      '${d.slices.length} slices',
    );
  } on DeclarationError catch (e) {
    log('error: the declarations of mods/base and the mods do not read.\n$e');
    exit(1);
  }
  runZonedGuarded(
    () async {
      try {
        if (args.capture != null) {
          await PlayerPrograms.shared?.sync();
          await runCapture(args, log: log);
          exit(0);
        }
        runApp(PlayerHost(args, log: log));
      } catch (e, st) {
        log('error: $e\n$st');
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

/// The mods that the game folder's pointers reach, or why none are read.
String _gameMods() {
  try {
    final mods = [
      for (final o in SliceOverlays.listed(gameDir()))
        if (o.mod) o.name,
    ];
    return mods.isEmpty ? 'none' : mods.join(', ');
  } on StateError catch (e) {
    return 'none ($e)';
  }
}
