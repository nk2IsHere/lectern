import 'package:mcsm_math/ucrt.dart' as ucrt;

import '../camera_buffer.dart';
import '../frame_plan.dart';
import '../light_env_buffers.dart';
import '../light_env_model.dart';
import '../shadow_buffers.dart';
import '../simple_buffers.dart';
import 'cin_shadow_passes.dart';
import 'frame_builder.dart';
import 'frame_targets.dart';
import 'local_shadow_views.dart';
import 'mesh_draws.dart';
import 'post_draws.dart';
import 'shadow_atlas.dart';
import 'shadow_cells.dart';
import 'shadow_mips.dart';

double _f(double x) => ucrt.r32(x);

/// A local light's dynamic shadow map's side (the atlas cell of a level-1
/// shadow, which the treasure room's lights take).
/// [ORACLE2 ep201 Treasure Room Intro, eids 671–832]
const _side = 504, _atlasSide = 1024;

/// VAR_CAMERA_CLIP_PLANES, which the local shadow maps' draws ask for.
const _clipPlanesBit = 1 << 13;

/// Local lights' dynamic shadows (formats/s2/lighting.md "Local lights'
/// shadows"): each local light the frame's atlas allocation gave a cell
/// (s2ShadowCells) draws its moving casters' default batches into a 2-sample
/// 504 map (a point light's four tetrahedral faces packed in it, each
/// clipped to its region), CS_EnvLightMakeEVSM_Blur4's horizontal pass turns
/// it into moments in a temporary and its vertical pass writes them into the
/// light's atlas cell. Lights draw layer by layer, the later-listed first
/// within a layer, and MakeMipLevel_Array redraws a layer's cells' mips
/// once its lights are drawn. [EXE2 0x1407daf80] [ORACLE2 ep201 Treasure
/// Room Intro, passes 4–14]
void s2AddLocalShadows(S2Frame f) {
  // The rigs' self-shadows come first. [ORACLE2 A2 and first choice, pass 3]
  s2AddCinShadows(f);
  final alloc = s2ShadowCells(f);
  final byLayer = <int, List<(S2EnvLight, S2AtlasCell)>>{};
  for (final (l, cell) in alloc.local) {
    (byLayer[cell.layer] ??= []).insert(0, (l, cell));
  }
  for (final layer in byLayer.keys.toList()..sort()) {
    final rects = <S2AtlasRect>[];
    for (final (l, cell) in byLayer[layer]!) {
      final x = (cell.offsetX * _atlasSide).round();
      final y = (cell.offsetY * _atlasSide).round();
      f.lightShadows[l.name] = S2LightShadow(
        layer: layer,
        scale: cell.scale,
        offsetX: cell.offsetX,
        offsetY: cell.offsetY,
        matrices: l.type == S2LightType.spot
            ? s2SpotShadowMatrix(l)
            : s2PointShadowMatrices(l),
      );
      final casters = [
        for (final d in s2LocalCasters(f, l))
          if (d.agent.keys('Render Static') != true) d,
      ];
      if (casters.isEmpty) continue;
      if (cell.side(_atlasSide) != _side) {
        // Other levels draw with other SHADOW_RESOLUTION programs, not
        // ported (the treasure room's lights all take 504 cells).
        f.context.warnings.add('${l.name}: shadow cell level ${cell.level}');
        continue;
      }
      final views = l.type == S2LightType.spot
          ? [s2SpotShadowView(l)]
          : s2PointShadowViews(l);
      _lightPasses(f, l, views, casters, layer, x, y);
      rects.add((
        x / _atlasSide,
        y / _atlasSide,
        (x + _side) / _atlasSide,
        (y + _side) / _atlasSide,
      ));
    }
    if (rects.isNotEmpty) s2AtlasMips(f, layer, rects);
  }
}

/// The casters of light [l]: default batches of visible agents casting env
/// shadows, in a light group the light lights (`Render EnvLight Group`
/// among its Groups), whose bounding spheres reach the light's sphere;
/// translucent ones too (the glass block casts). The dynamic map draws the
/// moving ones (not `Render Static`). [ORACLE2 ep201 Treasure Room Intro,
/// passes 4, 9, 10: one pedestal object each] [INF]
List<S2MeshDraw> s2LocalCasters(S2Frame f, S2EnvLight l) => [
  for (final d in s2MeshDraws(f))
    if (d.agent.keys('Render EnvLight Shadow Cast Enable') != false &&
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
  // The blur's radius from the light's softness over its lit area.
  // [EXE2 0x1403d72ad, 0x14052d310]
  var radius = s2ShadowFilterRadius(
    l.shadowSoftness,
    s2LocalShadowArea(
      spot: l.type == S2LightType.spot,
      radius: l.radius,
      outerAngle: l.outerAngle,
    ),
    _side.toDouble(),
  );
  if (radius > 4.5) radius = 4.5;
  final blur = s2ShadowBlur(radius);
  final cam = f.view;
  final shadow = buildS2BufferShadow(
    S2ShadowView.momentBlur(
      cameraView: s2ViewMatrix(cam.rotation, cam.position),
      cameraFar: _f(cam.far),
      filterRadius: radius,
      resolution: _side,
    ),
    f.index.members[9]!,
  ).bytes;
  final simple = s2SharedBufferSimple(f.index.members[11]!).bytes;
  final d = S2PostDraws(f);
  final h = c.programOrNull('CS_EnvLightMakeEVSM_Blur${blur}_H', [
    'SHADOW_INPUT_2x',
    'SHADOW_RESOLUTION_MED',
  ]);
  final v = c.programOrNull('CS_EnvLightMakeEVSM_Blur${blur}_V', [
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
