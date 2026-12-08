// The steps of `mcsm game update` and `mcsm game import` for overlays made
// over other files than this game folder holds (game_rebase.dart) and for
// overlays without the Metal libraries that this Mac can compile
// (game_metal.dart).

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_shaders/prismarine_shaders.dart' show MetalCompiler;

import 'game_metadata.dart';
import 'game_metal.dart';
import 'game_rebase.dart';
import 'game_season_balance.dart' show markUnbalanced;

/// The declared seasons, which overlays lie on.
List<String> get _seasons => [for (final p in gameProfiles()) p.season];

/// The season of the overlay [name] of [game], or null.
String? seasonOfOverlay(String game, String name) =>
    overlaysBeneath(game, name).where(_seasons.contains).firstOrNull;

/// Rebases the overlay [src] (the overlay [name] of [game], or one to take
/// in from [sources] or another folder) over this folder's season
/// ([rebaseView], [placeRebased]) and marks the season for its balance.
/// Returns false with a line to [out] when a file that it reads is not
/// found or it records none. It is then made again from the install.
bool rebuildForeign(
  String game,
  String name, {
  String? src,
  List<String> sources = const [],
  required String? commit,
  required StringSink out,
}) {
  src ??= '$game/$name';
  final view = rebaseView(src, '$game/$name', game, sources: sources);
  final season =
      SliceOverlays.dependenciesOf(
        overlayMetadata(src),
      ).where(_seasons.contains).firstOrNull ??
      'its season';
  if (view == null) {
    out.writeln(
      '$name: no record of the files that it reads from $season; to be made '
      'again from the install',
    );
    return false;
  }
  if (view.missing.isNotEmpty) {
    out.writeln(
      '$name: ${view.missing.length} files that it reads from $season are '
      'not in this game folder (${view.missing.first}); to be made again '
      'from the install',
    );
    return false;
  }
  final id = contentsOf(SliceOverlays.metadataOf('$game/$season'));
  final kept = placeRebased(game, name, src, view.files, (
    at: commit,
    step:
        '${DateTime.now().toUtc().toIso8601String().substring(0, 10)}: '
        'rebased over $season${id == null ? '' : ' $id'} of this game folder '
        '(mcsm game ${src == '$game/$name' ? 'update' : 'import'})',
  ));
  markUnbalanced(game, season);
  out.writeln('$name: rebased over $season, $kept files of its own');
  return true;
}

/// The overlays of [game] of [names] (all when null) whose Metal libraries
/// this computer compiles, none without the Metal compiler.
List<String> metalToAdd(String game, {Set<String>? names}) =>
    MetalCompiler.find() == null
    ? const []
    : [
        for (final o in overlaysWithoutMetal(game))
          if (names == null || names.contains(o)) o,
      ];

/// Compiles the Metal libraries of the overlay [name] of [game]
/// ([addMetalLibraries]) with a line to [out]. Returns false when the
/// compiler is missing or the step failed.
Future<bool> addMetal(
  String game,
  String name, {
  required StringSink out,
}) async {
  final metal = MetalCompiler.find();
  if (metal == null) return false;
  try {
    final r = await addMetalLibraries('$game/$name', metal);
    out.writeln(
      '$name: Metal libraries added, ${r.libraries}'
      '${r.refused == 0 ? '' : ', ${r.refused} sources refused by the compiler'}',
    );
    return true;
  } on Object catch (e) {
    out.writeln('$name: its Metal libraries failed ($e); as it was');
    return false;
  }
}
