import 'package:prismarine_kept/prismarine_kept.dart';

import '../frame_source.dart';
import '../lighting/light_env_model.dart';
import 'effect_passes.dart';
import 'local_shadow_casters.dart';
import 'shadow_atlas.dart';

/// The key light's cascade sets by `EnvLight - Shadow Quality`: cascade
/// count and split lambda (low, medium, high); other values draw none.
/// [formats/s2/frame.md]
const cascadeSets = [(2, 0.3), (3, 0.4), (4, 0.6)];

/// The frame's moment-atlas cells: the shadowing key light with its
/// cascades' cells (each a whole layer) and the local lights given cells.
class ShadowCells {
  ShadowCells(
    this.keyLight,
    this.keyDirection,
    this.keyRotation,
    this.cascades,
    this.local,
  );
  final EnvLight? keyLight;

  /// The place of the look's sun, or the light's own.
  final List<double>? keyDirection, keyRotation;
  final List<AtlasCell> cascades;
  final List<(EnvLight, AtlasCell)> local;
}

final _frames = Expando<ShadowCells>('s2 shadow cells');

/// The atlas allocation of [f], made once in the exe's order: the key
/// light's cascades (level 0, a layer each; cells past the count given
/// back), then each listed point or spot light with a per-light shadow and
/// casters in list order, at the level its resolution asks for
/// (localShadowResolution). With the corrections of the original games all of
/// them get a cell ([fitShadows]). [formats/s2/lighting.md]
ShadowCells shadowCells(BuildFrame f) => _frames[f] ??= _allocate(f);

/// [_allocate]'s set of the names of the frame's agents with the agents that
/// it holds.
final _alive = KeptSet<String>();
final _aliveOf = KeptList<SceneAgent>();

/// Each key light's cascade cell names, made once.
final _cascadeNames = <String, List<String>>{};

/// The lights of the frame that ask for a shadow of their own, the texels that
/// each asks for and its level in the atlas.
final _wanted = <EnvLight>[];
final _sizes = <int>[], _levels = <int>[];

/// Makes the [levels] of the shadows that ask for [sizes] texels coarser until
/// all of them fit into [layers] layers, for the corrections of the original
/// games. The game gives the lights past the last layer no shadow, and such a
/// shadow snaps in when another light leaves the view. The shadow that loses the
/// least of the texels it asks for goes first, of equal ones the last.
void fitShadows(List<int> sizes, List<int> levels, {required int layers}) {
  var free = layers * 16;
  for (var i = 0; i < levels.length; i++) {
    free -= 16 >> levels[i] * 2;
  }
  while (free < 0) {
    var next = -1, least = double.infinity;
    for (var i = 0; i < levels.length; i++) {
      final lost = (sizes[i] << levels[i]).toDouble();
      if (levels[i] < 2 && lost <= least) {
        next = i;
        least = lost;
      }
    }
    if (next < 0) return;
    final cells = 16 >> levels[next]++ * 2;
    free += cells - cells ~/ 4;
  }
}

ShadowCells _allocate(BuildFrame f) {
  final alive = _alive;
  final agents = f.source.agents;
  // The names again only when the agents are not last frame's objects.
  if (!_sameAgents(agents)) {
    alive.clear();
    _aliveOf.clear();
    for (var i = 0; i < agents.length; i++) {
      alive.add(agents[i].name);
      _aliveOf.add(agents[i]);
    }
  }
  final atlas = shadowAtlas(f)..beginFrame(alive);
  EnvLight? key;
  List<double>? dir, rotation;
  final cascades = <AtlasCell>[];
  for (final (i, l) in f.lights.keyLights.indexed) {
    if (l.type != LightType.directional || l.shadowType == 0) continue;
    if (l.shadowQuality < 0 || l.shadowQuality >= cascadeSets.length) {
      continue;
    }
    key = l;
    dir = f.lights.keyDirections[i];
    rotation = f.lights.keyRotations[i];
    final count = cascadeSets[l.shadowQuality].$1;
    final names = _cascadeNames[l.name] ??= [
      for (var c = 0; c < 4; c++) '${l.name}#$c',
    ];
    for (var c = count; c < 4; c++) {
      final had = atlas.cells.remove(names[c]);
      if (had != null) atlas.release(had);
    }
    for (var c = 0; c < count; c++) {
      final cell = atlas.cell(names[c]);
      if (atlas.allocate(cell, 0) == 0) {
        cascades.clear();
        break;
      }
      cascades.add(cell);
    }
    break;
  }
  final wanted = _wanted..clear();
  final sizes = _sizes..clear();
  final levels = _levels..clear();
  for (final rec in f.lights.records) {
    final l = rec.light;
    if (!castsLocalShadow(l)) continue;
    if (localCasters(f, l).isEmpty) continue;
    final size = localShadowResolution(
      spot: l.type == LightType.spot,
      radius: l.radius,
      outerAngle: l.outerAngle,
      quality: l.shadowQuality,
    );
    wanted.add(l);
    sizes.add(size);
    levels.add(atlas.levelFor(size));
  }
  if (f.fixes) {
    fitShadows(sizes, levels, layers: atlas.layers - cascades.length);
  }
  final local = <(EnvLight, AtlasCell)>[];
  for (var i = 0; i < wanted.length; i++) {
    final cell = atlas.cell(wanted[i].name);
    var side = atlas.allocate(cell, levels[i]);
    // Cells of earlier frames can lie apart from each other, thus a whole layer
    // may be missing where the sum fits.
    while (f.fixes && side == 0 && levels[i] < 2) {
      side = atlas.allocate(cell, ++levels[i]);
    }
    if (side > 0) local.add((wanted[i], cell));
  }
  return ShadowCells(key, dir, rotation, cascades, local);
}

bool _sameAgents(List<SceneAgent> agents) {
  final had = _aliveOf;
  if (had.length != agents.length) return false;
  for (var i = 0; i < agents.length; i++) {
    if (!identical(had[i], agents[i])) return false;
  }
  return true;
}
