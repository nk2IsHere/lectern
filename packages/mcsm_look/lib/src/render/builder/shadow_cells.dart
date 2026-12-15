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

/// `EnvLight - Shadow Type` of a local light with its own shadow map;
/// type 3 (the sun strikes) has only its stationary layer.
const _perLight = 2;

/// The frame's moment-atlas cells: the shadowing key light with its
/// cascades' cells (each a whole layer) and the local lights given cells.
class ShadowCells {
  ShadowCells(this.keyLight, this.keyDirection, this.cascades, this.local);
  final EnvLight? keyLight;
  final List<double>? keyDirection;
  final List<AtlasCell> cascades;
  final List<(EnvLight, AtlasCell)> local;
}

final _frames = Expando<ShadowCells>('s2 shadow cells');

/// The atlas allocation of [f], made once in the exe's order: the key
/// light's cascades (level 0, a layer each; cells past the count given
/// back), then each listed point or spot light with a per-light shadow and
/// casters in list order, at the level its resolution asks for
/// (localShadowResolution). [formats/s2/lighting.md]
ShadowCells shadowCells(BuildFrame f) => _frames[f] ??= _allocate(f);

/// [_allocate]'s set of the names of the frame's agents and the agents that
/// it holds, and each key light's cascade cell names (made once, not per
/// frame).
final _alive = KeptSet<String>();
final _aliveOf = KeptList<SceneAgent>();
final _cascadeNames = <String, List<String>>{};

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
  List<double>? dir;
  final cascades = <AtlasCell>[];
  for (final (i, l) in f.lights.keyLights.indexed) {
    if (l.type != LightType.directional || l.shadowType == 0) continue;
    if (l.shadowQuality < 0 || l.shadowQuality >= cascadeSets.length) {
      continue;
    }
    key = l;
    dir = f.lights.keyDirections[i];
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
  final local = <(EnvLight, AtlasCell)>[];
  for (final rec in f.lights.records) {
    final l = rec.light;
    if (l.type > LightType.spot || l.shadowType != _perLight) continue;
    if (localCasters(f, l).isEmpty) continue;
    final level = atlas.levelFor(
      localShadowResolution(
        spot: l.type == LightType.spot,
        radius: l.radius,
        outerAngle: l.outerAngle,
        quality: l.shadowQuality,
      ),
    );
    final cell = atlas.cell(l.name);
    if (atlas.allocate(cell, level) > 0) local.add((l, cell));
  }
  return ShadowCells(key, dir, cascades, local);
}

bool _sameAgents(List<SceneAgent> agents) {
  final had = _aliveOf;
  if (had.length != agents.length) return false;
  for (var i = 0; i < agents.length; i++) {
    if (!identical(had[i], agents[i])) return false;
  }
  return true;
}
