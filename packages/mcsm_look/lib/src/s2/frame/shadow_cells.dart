import '../light_env_model.dart';
import 'frame_builder.dart';
import 'local_shadow_passes.dart';
import 'shadow_atlas.dart';

/// The key light's cascade sets by `EnvLight - Shadow Quality`: cascade
/// count and split lambda (low, medium, high); other values draw none.
/// [EXE2 0x1407d8ab0, data 0x141031770–0x14103178c]
const s2CascadeSets = [(2, 0.3), (3, 0.4), (4, 0.6)];

/// `EnvLight - Shadow Type` of a local light with its own shadow map;
/// type 3 (the sun strikes) has only its stationary layer.
const _perLight = 2;

/// The frame's moment-atlas cells: the shadowing key light with its
/// cascades' cells (each a whole layer) and the local lights given cells.
class S2ShadowCells {
  S2ShadowCells(this.keyLight, this.keyDirection, this.cascades, this.local);
  final S2EnvLight? keyLight;
  final List<double>? keyDirection;
  final List<S2AtlasCell> cascades;
  final List<(S2EnvLight, S2AtlasCell)> local;
}

final _frames = Expando<S2ShadowCells>('s2 shadow cells');

/// The atlas allocation of [f], made once in the exe's order: the key
/// light's cascades (level 0, a layer each; cells past the count given
/// back), then each listed point or spot light with a per-light shadow and
/// casters in list order, at the level its resolution asks for
/// (s2LocalShadowResolution). [EXE2 0x1403d4800, 0x1407d8ab0, 0x1403d72ad]
S2ShadowCells s2ShadowCells(S2Frame f) => _frames[f] ??= _allocate(f);

S2ShadowCells _allocate(S2Frame f) {
  final atlas = s2ShadowAtlas(f)
    ..beginFrame({for (final a in f.source.agents) a.name});
  S2EnvLight? key;
  List<double>? dir;
  final cascades = <S2AtlasCell>[];
  for (final (i, l) in f.lights.keyLights.indexed) {
    if (l.type != S2LightType.directional || l.shadowType == 0) continue;
    if (l.shadowQuality < 0 || l.shadowQuality >= s2CascadeSets.length) {
      continue;
    }
    key = l;
    dir = f.lights.keyDirections[i];
    final count = s2CascadeSets[l.shadowQuality].$1;
    for (var c = count; c < 4; c++) {
      final had = atlas.cells.remove('${l.name}#$c');
      if (had != null) atlas.release(had);
    }
    for (var c = 0; c < count; c++) {
      final cell = atlas.cell('${l.name}#$c');
      if (atlas.allocate(cell, 0) == 0) {
        cascades.clear();
        break;
      }
      cascades.add(cell);
    }
    break;
  }
  final local = <(S2EnvLight, S2AtlasCell)>[];
  for (final rec in f.lights.records) {
    final l = rec.light;
    if (l.type > S2LightType.spot || l.shadowType != _perLight) continue;
    if (s2LocalCasters(f, l).isEmpty) continue;
    final level = atlas.levelFor(
      s2LocalShadowResolution(
        spot: l.type == S2LightType.spot,
        radius: l.radius,
        outerAngle: l.outerAngle,
        quality: l.shadowQuality,
      ),
    );
    final cell = atlas.cell(l.name);
    if (atlas.allocate(cell, level) > 0) local.add((l, cell));
  }
  return S2ShadowCells(key, dir, cascades, local);
}
