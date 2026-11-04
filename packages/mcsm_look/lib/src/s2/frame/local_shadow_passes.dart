import 'package:mcsm_math/ucrt.dart' as ucrt;

import '../camera_buffer.dart';
import '../frame_plan.dart';
import '../light_env_buffers.dart';
import '../light_env_model.dart';
import '../shadow_buffers.dart';
import '../simple_buffers.dart';
import 'frame_builder.dart';
import 'frame_targets.dart';
import 'local_shadow_views.dart';
import 'mesh_draws.dart';
import 'post_draws.dart';
import 'shadow_mips.dart';

double _f(double x) => ucrt.r32(x);

/// A local light's dynamic shadow map's side and its cell in the moment
/// atlas (the map and a 16-texel gutter): four cells to a 1024 layer.
/// [ORACLE2 ep201 Treasure Room Intro, eids 671–832]
const _side = 504, _cell = 520, _atlasSide = 1024;

/// The atlas layers the key light's cascades leave to local lights.
const _firstLocalLayer = 4;

/// `EnvLight - Shadow Type` of a light with its own shadow map.
const _perLight = 2;

/// VAR_CAMERA_CLIP_PLANES, which the local shadow maps' draws ask for.
const _clipPlanesBit = 1 << 13;

/// The moment blur's filter radius the local lights' blurs bind (4.5 after
/// BufferShadow's clamp in the treasure room; its source is not traced).
const _filterRadius = 4.5;

/// Local lights' dynamic shadows (formats/s2/lighting.md "Local lights'
/// shadows"): for each listed point or spot light whose Shadow Type is per
/// light and that has moving casters within its radius, the casters' default batches draw
/// into a 2-sample 504 map (a point light's four tetrahedral faces packed in
/// it, each clipped to its region), CS_EnvLightMakeEVSM_Blur4's horizontal
/// pass turns it into moments in a temporary and its vertical pass writes
/// them into the light's atlas cell, and MakeMipLevel_Array then redraws
/// the cells' mips. Static casters are in the light's stationary layer.
void s2AddLocalShadows(S2Frame f) {
  final records = f.lights.records;
  final cells = <int, List<S2AtlasRect>>{};
  var next = 0;
  for (final rec in records) {
    final l = rec.light;
    // Shadow Type 2 casts a per-light shadow map each frame; 3 (the sun
    // strikes) has only its stationary layer. [ORACLE2 ep201 Treasure Room
    // Intro: maps for propLight02–04 only]
    if (l.type > S2LightType.spot || l.shadowType != _perLight) continue;
    final casters = _casters(f, l);
    if (casters.isEmpty) continue;
    final layer = _firstLocalLayer + next ~/ 4;
    if (layer >= 16) break;
    // A layer's mips are made once its lights are drawn, before the next
    // layer's. [ORACLE2 ep201 Treasure Room Intro, passes 5–8 and 11–14]
    for (final done in [...cells.keys]) {
      if (done != layer) s2AtlasMips(f, done, cells.remove(done)!);
    }
    final x = (next % 2) * _cell, y = ((next ~/ 2) % 2) * _cell;
    next++;
    final views = l.type == S2LightType.spot
        ? [s2SpotShadowView(l)]
        : s2PointShadowViews(l);
    _lightPasses(f, l, views, casters, layer, x, y);
    (cells[layer] ??= []).add((
      x / _atlasSide,
      y / _atlasSide,
      (x + _side) / _atlasSide,
      (y + _side) / _atlasSide,
    ));
    f.lightShadows[l.name] = S2LightShadow(
      layer: layer,
      scale: _side / _atlasSide,
      offsetX: x / _atlasSide,
      offsetY: y / _atlasSide,
      matrices: l.type == S2LightType.spot
          ? s2SpotShadowMatrix(l)
          : s2PointShadowMatrices(l),
    );
  }
  for (final MapEntry(key: layer, value: rects) in cells.entries) {
    s2AtlasMips(f, layer, rects);
  }
}

/// The moving casters of light [l]: default batches of visible agents not
/// marked `Render Static`, casting env shadows, in a light group the light
/// lights (`Render EnvLight Group` among its Groups), whose bounding spheres
/// reach the light's sphere; translucent ones too (the glass block casts).
/// [ORACLE2 ep201 Treasure Room Intro, passes 4, 9, 10: one pedestal
/// object each] [INF]
List<S2MeshDraw> _casters(S2Frame f, S2EnvLight l) => [
  for (final d in s2MeshDraws(f))
    if (d.agent.keys('Render Static') != true &&
        d.agent.keys('Render EnvLight Shadow Cast Enable') != false &&
        (1 << d.group) & l.groups != 0 &&
        _reaches(d, l.position, l.radius))
      d,
];

bool _reaches(S2MeshDraw d, List<double> p, double radius) {
  final s = d.sphere;
  final dx = s.x - p[0], dy = s.y - p[1], dz = s.z - p[2];
  final r = s.r + radius;
  return dx * dx + dy * dy + dz * dz <= r * r;
}

void _lightPasses(
  S2Frame f,
  S2EnvLight l,
  List<S2LocalShadowView> views,
  List<S2MeshDraw> casters,
  int layer,
  int x,
  int y,
) {
  final c = f.context;
  final map = c.target(
    'localShadowMap',
    const S2TargetSpec(_side, _side, 'D16', samples: 2),
  );
  final temp = c.target(
    'localMomentTemp',
    const S2TargetSpec(_side, _side, 'R16G16B16A16_UNORM', storage: true),
  );
  final pass = c.renderPass(
    'localShadow ${l.name}',
    const [],
    depth: S2Attachment(map, clearDepth: 1, clearStencil: 0),
  );
  final members = f.index.members[0]!;
  for (final v in views) {
    final camera = buildS2BufferCamera(members, v.camera(_side, _side)).$1;
    for (final d in casters) {
      if (!v.reaches(d.sphere)) continue;
      final draw = s2MeshDrawPlan(
        f,
        d,
        passType: 2,
        passBits: _clipPlanesBit,
        blocks: {'BufferCamera': camera.bytes},
        viewport: [...v.viewport, 0, 1],
      );
      if (draw != null) pass.draws.add(draw);
    }
  }
  // The blurs bind the light's first view's camera, the vertical one over
  // the light's atlas cell. [ORACLE2 ep201 Treasure Room Intro, eids 671, 676]
  final first = views.first;
  final camera = buildS2BufferCamera(
    members,
    first.camera(_side, _side, clip: false, at: const [0, 0]),
  ).$1.bytes;
  final cellCamera = buildS2BufferCamera(
    members,
    first.camera(_atlasSide, _atlasSide, clip: false, at: [x, y]),
  ).$1.bytes;
  final cam = f.view;
  final shadow = buildS2BufferShadow(
    S2ShadowView.momentBlur(
      cameraView: s2ViewMatrix(cam.rotation, cam.position),
      cameraFar: _f(cam.far),
      filterRadius: _filterRadius,
      resolution: _side,
    ),
    f.index.members[9]!,
  ).bytes;
  final simple = s2SharedBufferSimple(f.index.members[11]!).bytes;
  final d = S2PostDraws(f);
  final h = c.programOrNull('CS_EnvLightMakeEVSM_Blur4_H', [
    'SHADOW_INPUT_2x',
    'SHADOW_RESOLUTION_MED',
  ]);
  final v = c.programOrNull('CS_EnvLightMakeEVSM_Blur4_V', [
    'POST_TEXTURE_ARRAY',
    'SHADOW_RESOLUTION_MED',
  ]);
  if (h != null) {
    d.dispatch(
      'localBlurH ${l.name}',
      h,
      const [1, _side, 1],
      blocks: {
        'BufferCamera': camera,
        'BufferSimple': simple,
        'BufferShadow': shadow,
      },
      textures: {
        'Sampler_sPostOutput0': S2TargetTexture(map),
        'Sampler_sPostInput1': S2TargetTexture(map),
      },
      storage: {'u0': S2ImageRef(temp)},
    );
  }
  if (v != null) {
    d.dispatch(
      'localBlurV ${l.name}',
      v,
      const [_side, 1, 1],
      blocks: {'BufferCamera': cellCamera, 'BufferShadow': shadow},
      textures: {'Sampler_sPostOutput0': S2TargetTexture(temp)},
      storage: {'u0': S2ImageRef(S2Targets.shadowAtlas, layer: layer)},
    );
  }
}
