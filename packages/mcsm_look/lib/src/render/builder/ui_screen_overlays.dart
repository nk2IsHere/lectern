import 'package:prismarine_frame/prismarine_frame.dart';

import '../frame_source.dart';
import 'frame_builder.dart';
import 'frame_targets.dart';
import 'ui_cursor.dart';

// Minecraft2.exe's screen overlays draw in passes of their own after the
// frame's render ("Progress Overlay", then "Overlay Pass"), each quad a
// rectangle of the game's view: an alpha-blended black fill for the
// loading screen's fade, an opaque background and alpha-blended sprites
// (formats/s2/overlays.md "Drawing"). The overlays sit over FinalResolve's
// picture and under the cursor. [INF the order against the cursor, which
// the loading screen and the save indicator never show beside]

DrawState _state(int blend) => DrawState(
  cull: 'none',
  depthTest: false,
  depthWrite: false,
  depthFunc: 'always',
  topology: 'triangleStrip',
  blends: [
    blend == 0
        ? const Blend(enabled: false)
        : const Blend(
            enabled: true,
            color: ['srcAlpha', 'invSrcAlpha', 'add'],
            alpha: ['srcAlpha', 'invSrcAlpha', 'add'],
          ),
  ],
);

/// The source's screen overlay quads over the back buffer, placed in the
/// game's view where FinalResolve puts it.
void addScreenOverlays(BuildFrame f) {
  final src = f.source;
  if (src is! UiViews) return;
  final quads = (src as UiViews).screenQuads;
  if (quads.isEmpty) return;
  final b = f.builder, c = f.context;
  final x0 = (b.backWidth - b.width - 1) ~/ 2;
  final y0 = (b.backHeight - b.height - 1) ~/ 2;
  final pass = c.renderPass('screenOverlays', [
    const Attachment(TargetNames.backbuffer, srgb: true),
  ]);
  for (final (i, q) in quads.indexed) {
    final r = q.rect;
    final draw = backBufferQuad(
      f,
      'overlay $i ${q.texture ?? 'fill'}',
      [
        x0 + r[0] * b.width,
        y0 + r[1] * b.height,
        r[2] * b.width,
        r[3] * b.height,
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
