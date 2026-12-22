// The camera and the light of the effect passes' frame for a build-time
// mod's look (look_light.dart).
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;
import 'package:prismarine_frame/prismarine_frame.dart';

import '../buffers/camera_buffer.dart';
import '../frame_look.dart';
import '../frame_source.dart';
import '../lighting/light_env.dart';
import '../lighting/light_env_model.dart';
import '../look_light.dart';
import 'block_lights.dart' show BlockLight;
import 'cascade_passes.dart' show cascadesTexture;
import 'effect_passes.dart';
import 'frame_targets.dart';
import 'mesh_draws.dart' show drawLightBlocks;
import 'post_draws.dart';
import 'shadow_cells.dart';
import 'shadow_passes.dart' show lightSlicesTexture;

const _shadowMaps = TargetTexture(TargetNames.shadowAtlas, mips: 5, layers: 16);

// alloc: once
final _view = Float64List(16), _projection = Float64List(16);

/// Fills the camera, the light and the textures of the light into [i]. A
/// [listing] has no shadow passes, so its key light has no cascades.
void fillLookLight(BuildFrame f, LookInputs i, {required bool listing}) {
  final v = f.view;
  viewMatrixInto(v.rotation, v.position, _view);
  projectionMatrixInto(v, _projection);
  i.view.set(_view, _projection, v.position, near: v.near, far: v.far);
  i
    ..[FrameInput.shadowMaps] = _shadowMaps
    ..[FrameInput.shadowCascades] = cascadesTexture
    ..[FrameInput.glassShadow] = f.glassShadow
    ..[FrameInput.lightGrid] = PostDraws.tex(TargetNames.lightGrid)
    ..[FrameInput.lightGridSlices] = lightSlicesTexture;

  final l = i.light, lights = f.lights;
  l.list = drawLightBlocks(f, 0, 0)['BufferLightEnvData_High'];
  l.mask.setAll(0, lights.maskAll[0][0]);
  final sh = lights.ambient[0];
  for (var k = 0; k < 3; k++) {
    l.ambient[k] = sh[k];
  }
  if (!listing) _key(f, i);
  _disc(f, l);
  final env = lights.environment[0];
  if (env != null && env.flags & 2 != 0) {
    for (var k = 0; k < 3; k++) {
      l.fogColour[k] = _linear(env.fogColour[k]);
    }
    final fall = (env.fogHeight - v.position[1]) * 0.01 * env.fogHeightFalloff;
    l
      ..fogStart = env.fogStart
      ..fogOpacity = _between(env.fogMaxOpacity, 0, 1)
      ..fogDensity =
          ucrt.powf(2, _between(fall, -110, 110)) * 0.01 * env.fogDensity;
  }
  // alloc: a view of the frame's scene block
  final scene = Float32List.sublistView(f.scene);
  final members = f.index.members[1]!;
  final plane = members['sColorPlaneColor']!.offset;
  for (var k = 0; k < 4; k++) {
    l.tint[k] = scene[plane + k];
  }
  final bias = members['sShadowMomentDepthBias']!.offset;
  l.shadowBias
    ..[0] = scene[bias]
    ..[1] = scene[bias + 1]
    ..[2] = scene[members['sShadowLightBleedReduction']!.offset];
}

/// The agent of the sun's or the moon's disc in a scene's sky, and the
/// distance of the disc from the agent's place along its own -z.
const _discAgent = 'obj_skydomeSoluna', _discAway = 678.0;

/// The place of the disc's agent in the last frame's list with that list's
/// length and scene, to look for it only once a scene.
int _discAt = -1, _discOf = -1;
String? _discScene;

void _disc(BuildFrame f, LookLight l) {
  final source = f.source, agents = source.agents;
  final scene = source is SceneFileSource
      ? (source as SceneFileSource).scene
      : null;
  var at = _discAt;
  if (agents.length != _discOf ||
      scene != _discScene ||
      at >= 0 && agents[at].name != _discAgent) {
    at = -1;
    for (var k = 0; k < agents.length && at < 0; k++) {
      if (agents[k].name == _discAgent) at = k;
    }
    _discAt = at;
    _discOf = agents.length;
    _discScene = scene;
  }
  if (at < 0 || !agents[at].visible) return;
  final m = agents[at].world, camera = f.view.position;
  final x = m[12] - _discAway * m[8] - camera[0];
  final y = m[13] - _discAway * m[9] - camera[1];
  final z = m[14] - _discAway * m[10] - camera[2];
  // alloc: the argument of dart:math's functions is a num
  final long = math.sqrt(x * x + y * y + z * z);
  if (long <= 0) return;
  l.disc
    ..[0] = x / long
    ..[1] = y / long
    ..[2] = z / long;
}

void _key(BuildFrame f, LookInputs i) {
  final cells = shadowCells(f);
  final EnvLight? key = cells.keyLight;
  final direction = cells.keyDirection;
  if (key == null || direction == null || cells.cascades.isEmpty) return;
  final l = i.light, layers = f.keyShadow.layers;
  final lit = key.intensity * key.dimmer * key.diffuse;
  for (var k = 0; k < 3; k++) {
    l.keyColour[k] = _linear(key.colour[k]) * lit;
    l.keyDirection[k] = -direction[k];
  }
  l.cascades = cells.cascades.length;
  for (var c = 0; c < l.cascades; c++) {
    l.cascadeLayers |= (layers[c] & 63) << (6 * c);
  }
}

double _between(double v, double low, double high) => v < low
    ? low
    : v > high
    ? high
    : v;

double _linear(double v) => ucrt.powf(v, 2.2);

/// Fills the sun and the lamps of light group 0 into [i], those that the
/// lightmaps hold among them.
void fillLookLamps(BuildFrame f, LookInputs i) {
  final l = i.light, all = f.sceneLights, out = l.lamps;
  var n = 0;
  for (var k = 0; k < all.length && n < LookLight.mostLamps; k++) {
    final e = all[k];
    // The camera chooses the glowing blocks that light a frame. Light that
    // stays, such as the one of probes, must take them from the scene.
    if (e is BlockLight) continue;
    if (e.type > LightType.directional || e.groups & 1 == 0) continue;
    if (!lightActive(e, 0, false)) continue;
    final held = !lightActive(e, 0, false, includeStatic: false);
    // The frame has one key light in a group.
    if (e.type == LightType.directional && (held || _hasSun(l, n))) continue;
    final at = n++ * LookLight.lampFloats;
    final lit = e.intensity * e.dimmer * e.diffuse;
    final inner = ucrt.cosf(e.innerAngle * 0.5);
    final outer = ucrt.cosf(e.outerAngle * 0.5);
    final d = e.axisZ;
    for (var c = 0; c < 3; c++) {
      out
        ..[at + c] = e.position[c]
        ..[at + 4 + c] = _linear(e.colour[c]) * lit
        ..[at + 8 + c] = d[c];
    }
    out
      ..[at + 3] = e.radius
      ..[at + 7] = e.falloff
      ..[at + 11] = switch (e.type) {
        LightType.point => LookLamp.point,
        LightType.spot => LookLamp.spot,
        _ => LookLamp.sun,
      }.toDouble()
      ..[at + 12] = 1 / (inner - outer > 0.0001 ? inner - outer : 0.0001)
      ..[at + 13] = outer
      ..[at + 14] = held ? 1 : 0
      ..[at + 15] = 0;
  }
  l.lampCount = n;
}

bool _hasSun(LookLight l, int n) {
  for (var k = 0; k < n; k++) {
    if (l.lamps[k * LookLight.lampFloats + 11] == LookLamp.sun) return true;
  }
  return false;
}
