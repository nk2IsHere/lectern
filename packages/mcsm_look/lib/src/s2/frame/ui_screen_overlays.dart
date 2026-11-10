import '../frame_plan.dart';
import 'frame_builder.dart';
import 'frame_source.dart';
import 'frame_targets.dart';
import 'ui_cursor.dart';

// Minecraft2.exe's screen overlays draw in passes of their own after the
// frame's render ("Progress Overlay", then "Overlay Pass"), each quad a
// rectangle of the game's view: an alpha-blended black fill for the
// loading screen's fade, an opaque background and alpha-blended sprites
// (formats/s2/overlays.md "Drawing"). The overlays sit over FinalResolve's
// picture and under the cursor. [INF the order against the cursor, which
// the loading screen and the save indicator never show beside]

S2DrawState _state(int blend) => S2DrawState(
  cull: 'none',
  depthTest: false,
  depthWrite: false,
  depthFunc: 'always',
  topology: 'triangleStrip',
  blends: [
    blend == 0
        ? const S2Blend(enabled: false)
        : const S2Blend(
            enabled: true,
            color: ['srcAlpha', 'invSrcAlpha', 'add'],
            alpha: ['srcAlpha', 'invSrcAlpha', 'add'],
          ),
  ],
);

/// The source's screen overlay quads over the back buffer, placed in the
/// game's view where FinalResolve puts it.
void s2AddScreenOverlays(S2Frame f) {
  final src = f.source;
  if (src is! S2UiViews) return;
  final quads = (src as S2UiViews).screenQuads;
  if (quads.isEmpty) return;
  final b = f.builder, c = f.context;
  final x0 = (b.backWidth - c.width - 1) ~/ 2;
  final y0 = (b.backHeight - c.height - 1) ~/ 2;
  final pass = c.renderPass('screenOverlays', [
    const S2Attachment(S2Targets.backbuffer, srgb: true),
  ]);
  for (final (i, q) in quads.indexed) {
    final r = q.rect;
    final draw = s2BackBufferQuad(
      f,
      'overlay $i ${q.texture ?? 'fill'}',
      [
        x0 + r[0] * c.width,
        y0 + r[1] * c.height,
        r[2] * c.width,
        r[3] * c.height,
      ],
      texture: q.texture,
      uv: q.uv,
      color: q.color,
      state: _state(q.blend),
    );
    if (draw == null) {
      c.warnings.add('screen overlay ${q.texture}: not drawn');
      continue;
    }
    pass.draws.add(draw);
  }
}
