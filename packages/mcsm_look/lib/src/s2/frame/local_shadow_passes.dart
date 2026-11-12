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

const _atlasSide = 1024;

/// The blurs' resolution feature for a light's map side, which is its
/// atlas cell's: 1024 (level 0) none, 504 (level 1) MED, 244 (level 2)
/// LOW. [ORACLE2 ep201 Treasure Room Intro, eids 671–832: 504 with MED]
/// [ORACLE2 ep201 Cave Wonders Tunnels, cs_wheresPetra_1 6.933 s: the
/// 1024 maps' blurs clamp to 1023] [INF LOW for 244]
List<String> _resolution(int side) => switch (side) {
  1024 => const [],
  504 => const ['SHADOW_RESOLUTION_MED'],
  _ => const ['SHADOW_RESOLUTION_LOW'],
};

/// VAR_CAMERA_CLIP_PLANES, which the local shadow maps' draws ask for.
const s2LocalShadowClipPlanes = 1 << 13;

/// Local lights' shadows (formats/s2/lighting.md "Local lights' shadows"):
/// each light the atlas allocation gave a cell (s2ShadowCells) has a
/// 2-sample depth map as wide as its cell (a point light's four faces
/// packed in it, each clipped to its region). The exe's horizontal blur
/// takes the nearer of its moving casters' map and its static casters'
/// cached map, also when nothing moves; the port draws both sets into one
/// map bound as both inputs, which gives the same minimum. The vertical
/// blur writes the light's atlas cell; lights draw layer by layer, the
/// later-listed first, then the layer's mips. [ORACLE2 ep201 Treasure Room
/// Intro, passes 4–14] [ORACLE2 ep201 Cave Wonders Tunnels, cs_wheresPetra_1
/// 6.933 s: passes 5–27]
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
      final side = cell.side(_atlasSide);
      final views = l.type == S2LightType.spot
          ? [s2SpotShadowView(l, side: side)]
          : s2PointShadowViews(l, side: side);
      _lightPasses(f, l, views, s2LocalCasters(f, l), layer, x, y, side);
      rects.add((
        x / _atlasSide,
        y / _atlasSide,
        (x + side) / _atlasSide,
        (y + side) / _atlasSide,
      ));
    }
    if (rects.isNotEmpty) s2AtlasMips(f, layer, rects);
  }
}

/// The casters of light [l]: default batches of visible agents casting env
/// shadows, in a light group the light lights (s2LightGroupMask meeting
/// its Groups), whose bounding spheres reach the light's sphere;
/// translucent ones too (the glass block casts). The exe's dynamic map
/// draws the moving ones (not `Render Static`), its cached map the static
/// ones. [ORACLE2 ep201 Treasure Room Intro, passes 4, 9, 10: one pedestal
/// object each] [INF]
List<S2MeshDraw> s2LocalCasters(S2Frame f, S2EnvLight l) => [
  for (final d in _envCasters[f] ??= [
    for (final d in s2MeshDraws(f))
      if (d.castsEnvShadow) d,
  ])
    if (d.groupMask & l.groups != 0 && _reaches(d, l.position, l.radius)) d,
];

/// The frame's draws that cast env-light shadows, in frame order: every
/// light's casters come from them (a scan of every draw per light was).
final _envCasters = Expando<List<S2MeshDraw>>('s2 env-shadow casters');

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
  int side,
) {
  final c = f.context;
  final map = c.target(
    'localShadowMap$side',
    S2TargetSpec(side, side, 'D16', samples: 2),
  );
  final temp = c.target(
    'localMomentTemp$side',
    S2TargetSpec(side, side, 'R16G16B16A16_UNORM', storage: true),
  );
  final pass = c.renderPass(
    'localShadow ${l.name}',
    const [],
    depth: S2Attachment(map, clearDepth: 1, clearStencil: 0),
  );
  final members = f.index.members[0]!;
  for (final (i, v) in views.indexed) {
    final camera = buildS2BufferCamera(members, v.camera(side, side)).$1;
    // The view's camera by role, so its casters' draws can be kept.
    final slot = 'localShadow ${l.name} $i';
    final blocks = {
      'BufferCamera': c.role(S2FrameRole('BufferCamera $slot'), camera.bytes),
    };
    final viewport = [...v.viewport, 0.0, 1.0];
    for (final d in casters) {
      if (!v.reaches(d.sphere)) continue;
      final draw = s2MeshDrawPlan(
        f,
        d,
        passType: 2,
        passBits: s2LocalShadowClipPlanes,
        blocks: blocks,
        viewport: viewport,
        keep: slot,
      );
      if (draw != null) pass.draws.add(draw);
    }
  }
  // The blurs bind the light's first view's camera, the vertical one over
  // the light's atlas cell. [ORACLE2 ep201 Treasure Room Intro, eids 671, 676]
  final first = views.first;
  final camera = buildS2BufferCamera(
    members,
    first.camera(side, side, clip: false, at: const [0, 0], side: side),
  ).$1.bytes;
  final cellCamera = buildS2BufferCamera(
    members,
    first.camera(_atlasSide, _atlasSide, clip: false, at: [x, y], side: side),
  ).$1.bytes;
  // The blur's radius from the light's softness over its lit area.
  // [formats/s2/lighting.md]
  var radius = s2ShadowFilterRadius(
    l.shadowSoftness,
    s2LocalShadowArea(
      spot: l.type == S2LightType.spot,
      radius: l.radius,
      outerAngle: l.outerAngle,
    ),
    side.toDouble(),
  );
  if (radius > 4.5) radius = 4.5;
  final blur = s2ShadowBlur(radius);
  final cam = f.view;
  final shadow = buildS2BufferShadow(
    S2ShadowView.momentBlur(
      cameraView: s2ViewMatrix(cam.rotation, cam.position),
      cameraFar: _f(cam.far),
      filterRadius: radius,
      resolution: side,
    ),
    f.index.members[9]!,
  ).bytes;
  final simple = s2SharedBufferSimple(f.index.members[11]!).bytes;
  final d = S2PostDraws(f);
  final h = c.programOrNull('CS_EnvLightMakeEVSM_Blur${blur}_H', [
    'SHADOW_INPUT_2x',
    ..._resolution(side),
  ]);
  final v = c.programOrNull('CS_EnvLightMakeEVSM_Blur${blur}_V', [
    'POST_TEXTURE_ARRAY',
    ..._resolution(side),
  ]);
  if (h != null) {
    d.dispatch(
      'localBlurH ${l.name}',
      h,
      [1, side, 1],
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
      [side, 1, 1],
      blocks: {'BufferCamera': cellCamera, 'BufferShadow': shadow},
      textures: {'Sampler_sPostOutput0': S2TargetTexture(temp)},
      storage: {'u0': S2ImageRef(S2Targets.shadowAtlas, layer: layer)},
    );
  }
}
