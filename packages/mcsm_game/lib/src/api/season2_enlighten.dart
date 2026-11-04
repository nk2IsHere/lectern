// S2's Enlighten engine names (formats/s2/bindings.md, "Enlighten"):
// RenderEnlighten switches the per-frame update (render feature 11's
// disabled bit); RenderEnlightenTexture and RenderLightmaps write flags no
// code of the exe reads. The GPU side (the shaders sampling the texture)
// comes with S2's look.
import '../enlighten/enlighten_update.dart';
import '../session/session.dart';

void bindSeason2Enlighten(LuaContext ctx) {
  final s = ctx.session;
  final b = ctx.api.bind;
  final e = enlightenOf(s);
  // The session's render step runs the update (formats/s2/enlighten.md
  // "Where it runs").
  s.onRender = e.update;
  // A mesh's materials queue when the renderer drew it this frame: the
  // render step's view test (S2Visibility), which runs just before.
  e.drawn = (a) => !a.hidden && (s.s2Visibility?.drawnLast(a.name) ?? true);
  bool on(Object? v) => v != null && v != false;
  // Each reads its first argument as a boolean, clears the stack and
  // returns nothing.
  b('RenderEnlighten', (L) {
    e.disabled = !on(L.arg(1));
    L.setTop(0);
    return 0;
  });
  b('RenderEnlightenTexture', (L) {
    e.textureFlag = on(L.arg(1));
    L.setTop(0);
    return 0;
  });
  b('RenderLightmaps', (L) {
    e.lightmapsFlag = on(L.arg(1));
    L.setTop(0);
    return 0;
  });
}
