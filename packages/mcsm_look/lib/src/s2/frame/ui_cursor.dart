import 'dart:typed_data';

import '../camera_buffer.dart';
import '../draw_buffers.dart';
import '../frame_plan.dart';
import '../simple_buffers.dart';
import 'frame_builder.dart';
import 'frame_source.dart';
import 'frame_targets.dart';
import 'mesh_resources.dart';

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

const _cursorState = S2DrawState(
  cull: 'none',
  depthTest: false,
  depthWrite: false,
  depthFunc: 'always',
  topology: 'triangleStrip',
  blends: [
    S2Blend(
      enabled: true,
      color: ['srcAlpha', 'invSrcAlpha', 'add'],
      alpha: ['srcAlpha', 'invSrcAlpha', 'add'],
    ),
  ],
);

/// The cursor's draw over the back buffer, when the source shows one.
void s2AddCursor(S2Frame f) {
  final src = f.source;
  if (src is! S2UiViews) return;
  final cursor = (src as S2UiViews).cursor;
  if (cursor == null) return;
  final info = f.builder.assets.texture(cursor.texture);
  final prog = f.context.programOrNull('SceneSimple_Texture');
  if (info == null || prog == null) {
    f.context.warnings.add('cursor ${cursor.texture}: not drawn');
    return;
  }
  final b = f.builder;
  final bw = b.backWidth, bh = b.backHeight;
  // The hotspot in back-buffer pixels, the quad from it by the cursor's
  // offset (the player's cursorRect). [INF the window fraction]
  final x = cursor.x * bw + cursor.offsetX;
  final y = cursor.y * bh - cursor.offsetY;
  final world = Float32List(16)
    ..[0] = cursor.size
    ..[5] = cursor.size
    ..[10] = 1
    ..[12] = x
    ..[13] = y
    ..[15] = 1;
  final (camera, _) = buildS2BufferCamera(
    f.index.members[0]!,
    S2CameraView(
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
      projection: s2OrthoProjection(
        bw.toDouble(),
        bh.toDouble(),
        depth: 1,
        yDown: true,
      ),
    ),
  );
  final blocks = {
    'BufferCamera': camera.bytes,
    'BufferObject': s2BufferObject(
      f.index.members[3]!,
      world,
      S2ObjectInputs.fromKeys((_) => null),
    ),
    'BufferSimple': buildS2BufferSimple(
      S2SimpleParams(color: cursor.color),
      f.index.members[11]!,
    ).bytes,
  };
  final texture = S2FileTexture(cursor.texture, srgb: info.srgb);
  final sampler = s2TextureSampler(info.samplerState, anisotropy: 1);
  final pass = prog.passes.first;
  S2Resources res(String id) {
    final s = f.index.shaders[id]!;
    final r = S2Resources();
    for (final blk in s.blocks) {
      if (blocks[blk.name] case final bytes?) r.blocks[blk.name] = bytes;
    }
    for (final t in s.textures) {
      r.textures[t.name] = texture;
    }
    for (final (slot, _) in s.samplers) {
      r.samplers[slot] = sampler;
    }
    return r;
  }

  f.context
      .renderPass('cursor', [
        const S2Attachment(S2Targets.backbuffer, srgb: true),
      ])
      .draws
      .add(
        S2DrawPlan(
          label: 'cursor',
          vertex: pass.vertex!,
          pixel: pass.pixel,
          geometry: S2InlineGeometry(_quad, 16, const {
            0: ('R32G32_FLOAT', 0),
            1: ('R32G32_FLOAT', 8),
          }, 4),
          state: _cursorState,
          viewport: [0, 0, bw.toDouble(), bh.toDouble(), 0, 1],
          vertexResources: res(pass.vertex!),
          pixelResources: pass.pixel == null ? S2Resources() : res(pass.pixel!),
        ),
      );
}
