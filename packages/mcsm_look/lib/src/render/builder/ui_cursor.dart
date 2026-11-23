import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart';

import '../buffers/camera_buffer.dart';
import '../buffers/simple_buffers.dart';
import '../frame_source.dart';
import 'frame_builder.dart';
import 'frame_targets.dart';
import 'mesh_resources.dart';
import 'ui_text.dart' show simpleObject;

// The cursor: after FinalResolve, in its pass, Minecraft2.exe draws the
// cursor texture as a SceneSimple_Texture quad over the back buffer through
// an orthographic camera of the back buffer's pixels (y down, depth 0–1,
// depth not reversed), alpha-blended. [ORACLE2 ep201 Treasure Room Intro,
// first choice: eid 3422] (formats/s2/frame.md "UI scene views")

/// The unit quad as a strip: position, then UV.
final Uint8List _quad = Float32List.fromList([
  0, 0, 0, 0, //
  0, 1, 0, 1,
  1, 0, 1, 0,
  1, 1, 1, 1,
]).buffer.asUint8List();

const _identity = <double>[1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1];

const _cursorState = DrawState(
  cull: 'none',
  depthTest: false,
  depthWrite: false,
  depthFunc: 'always',
  topology: 'triangleStrip',
  blends: [
    Blend(
      enabled: true,
      color: ['srcAlpha', 'invSrcAlpha', 'add'],
      alpha: ['srcAlpha', 'invSrcAlpha', 'add'],
    ),
  ],
);

/// The cursor's draw over the back buffer, when the source shows one.
void addCursor(BuildFrame f) {
  final src = f.source;
  if (src is! UiViews) return;
  final cursor = (src as UiViews).cursor;
  if (cursor == null) return;
  final b = f.builder;
  final bw = b.backWidth, bh = b.backHeight;
  // The hotspot in back-buffer pixels, the quad from it by the cursor's
  // offset (the player's cursorRect). [INF the window fraction]
  final x = cursor.x * bw + cursor.offsetX;
  final y = cursor.y * bh - cursor.offsetY;
  final draw = backBufferQuad(
    f,
    'cursor',
    [x, y, cursor.size, cursor.size],
    texture: cursor.texture,
    color: cursor.color,
    state: _cursorState,
  );
  if (draw == null) {
    f.context.warnings.add('cursor ${cursor.texture}: not drawn');
    return;
  }
  f.context
      .renderPass('cursor', [
        const Attachment(TargetNames.backbuffer, srgb: true),
      ])
      .draws
      .add(draw);
}

/// A quad over the back buffer in its pixels ([rect]: left, top, width,
/// height), drawn through an orthographic camera of the back buffer as the
/// cursor is: SceneSimple_Texture with [texture]'s [uv] rectangle (u0, v0,
/// u1, v1, through BufferSimple's texture matrix), or SceneSimple in
/// [color] without one. Null when the program or texture is missing.
DrawPlan? backBufferQuad(
  BuildFrame f,
  String label,
  List<double> rect, {
  String? texture,
  List<double> uv = const [0, 0, 1, 1],
  List<double> color = const [1, 1, 1, 1],
  required DrawState state,
}) {
  final info = texture == null ? null : f.builder.assets.texture(texture);
  final prog = f.context.programOrNull(
    texture == null ? 'SceneSimple' : 'SceneSimple_Texture',
  );
  if ((texture != null && info == null) || prog == null) return null;
  final b = f.builder;
  final bw = b.backWidth, bh = b.backHeight;
  final world = Float32List(16)
    ..[0] = rect[2]
    ..[5] = rect[3]
    ..[10] = 1
    ..[12] = rect[0]
    ..[13] = rect[1]
    ..[15] = 1;
  final (camera, _) = buildBufferCamera(
    f.index.members[0]!,
    CameraBufferView(
      rotation: const [0, 0, 0, 1],
      position: const [0, 0, 0],
      fovY: 0,
      near: 0,
      far: 1,
      aspect: b.width / b.height,
      width: bw,
      height: bh,
      gameWidth: b.width,
      gameHeight: b.height,
      view: _identity,
      prevView: _identity,
      reversedDepth: false,
      projection: orthoProjection(
        bw.toDouble(),
        bh.toDouble(),
        depth: 1,
        yDown: true,
      ),
    ),
  );
  final blocks = {
    'BufferCamera': camera.bytes,
    'BufferObject': simpleObject(f.index.members[3]!, world),
    'BufferSimple': buildBufferSimple(
      SimpleParams(
        color: color,
        textureMatrix0: [uv[2] - uv[0], 0, 0, uv[3] - uv[1]],
        textureMatrix1: [uv[0], uv[1]],
      ),
      f.index.members[11]!,
    ).bytes,
  };
  final tex = texture == null ? null : FileTexture(texture, srgb: info!.srgb);
  final sampler = info == null
      ? null
      : textureSampler(info.samplerState, anisotropy: 1);
  final pass = prog.passes.first;
  StageResources res(String id) {
    final s = f.index.shaders[id]!;
    final r = StageResources();
    for (final blk in s.blocks) {
      if (blocks[blk.name] case final bytes?) r.blocks[blk.name] = bytes;
    }
    if (tex != null) {
      for (final t in s.textures) {
        r.textures[t.name] = tex;
      }
      for (final (slot, _) in s.samplers) {
        r.samplers[slot] = sampler!;
      }
    }
    return r;
  }

  return DrawPlan(
    label: label,
    vertex: pass.vertex!,
    pixel: pass.pixel,
    // SceneSimple reads the position alone.
    geometry: InlineGeometry(
      _quad,
      16,
      tex == null
          ? const {0: ('R32G32_FLOAT', 0)}
          : const {0: ('R32G32_FLOAT', 0), 1: ('R32G32_FLOAT', 8)},
      4,
    ),
    state: state,
    viewport: [0, 0, bw.toDouble(), bh.toDouble(), 0, 1],
    vertexResources: res(pass.vertex!),
    pixelResources: pass.pixel == null ? StageResources() : res(pass.pixel!),
  );
}
