import 'package:prismarine_frame/prismarine_frame.dart';

import '../frame_source.dart';
import 'frame_builder.dart';
import 'frame_targets.dart';
import 'mesh_resources.dart';
import 'screen_quads.dart';

// The cursor: after FinalResolve, in its pass, Minecraft2.exe draws the
// cursor texture as a SceneSimple_Texture quad over the back buffer through
// an orthographic camera of the back buffer's pixels (y down, depth 0–1,
// depth not reversed), alpha-blended. [ORACLE2 ep201 Treasure Room Intro,
// first choice: eid 3422] (formats/s2/frame.md "UI scene views"). We draw
// it as the same rectangle with our own screen quad (screen_quads.dart).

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

/// [cursor]'s quad in a back buffer of [width] × [height] pixels: its
/// hotspot at the mouse, the quad from it by the cursor's offset, its size
/// in pixels, as both exes draw their cursor (an engine overlay).
/// [INF the window fraction]
List<double> cursorRect(GameCursor cursor, int width, int height) => [
  cursor.x * width + cursor.offsetX,
  cursor.y * height - cursor.offsetY,
  cursor.size,
  cursor.size,
];

/// The cursor's draw over the back buffer, when the source shows one.
void addCursor(BuildFrame f) {
  final src = f.source;
  if (src is! UiViews) return;
  final cursor = (src as UiViews).cursor;
  if (cursor == null) return;
  final b = f.builder;
  final draw = backBufferQuad(
    f,
    'cursor',
    cursorRect(cursor, b.backWidth, b.backHeight),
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
/// height): [texture]'s [uv] rectangle (u0, v0, u1, v1) times [color], or
/// [color] alone without one, through our own screen quad ([screenQuadDraw]).
/// Null when the texture is missing.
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
  if (texture != null && info == null) return null;
  final b = f.builder;
  return screenQuadDraw(
    label: label,
    rect: rect,
    targetWidth: b.backWidth.toDouble(),
    targetHeight: b.backHeight.toDouble(),
    // Minecraft2.exe's back buffer takes straight alpha.
    premultiplied: false,
    state: state,
    texture: texture == null ? null : FileTexture(texture, srgb: info!.srgb),
    sampler: info == null
        ? const SamplerState()
        : textureSampler(info.samplerState, anisotropy: 1),
    uv: uv,
    color: color,
  );
}
