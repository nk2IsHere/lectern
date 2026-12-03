import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_shaders/prismarine_shaders.dart';

import '../slice/shader_bundle.dart';

/// impellerc for mcsm's slices and cooks: `PRISMARINE_IMPELLERC`, else the
/// one of the release that holds this tool ([McsmRelease]), else the one
/// prismarine records for the player (its engine in use, in
/// `apps/mcsm_player/.dart_tool/prismarine/engine.json`), else an engine
/// build under the data folder ([engineRoots]). The player's game step runs
/// the slicer and the cook with prismarine's environment, which names none.
/// It lives outside the slicer's sources: where impellerc comes from changes
/// no slice, so it makes no episode stale (game_remake.dart).
String? mcsmImpellerc() {
  final env = Platform.environment['PRISMARINE_IMPELLERC'];
  if (env != null && File(env).existsSync()) return env;
  if (McsmRelease.current?.tool('impellerc') case final imp?) return imp;
  if (mcsmRepo() case final repo?) {
    final f = File('$repo/apps/mcsm_player/.dart_tool/prismarine/engine.json');
    if (f.existsSync()) {
      if ((jsonDecode(f.readAsStringSync()) as Map)['impellerc']
          case final String imp when File(imp).existsSync()) {
        return imp;
      }
    }
  }
  return findImpellerc(engineRoots: engineRoots(mcsmData()));
}
