// Enlighten's engine names, traced in Minecraft2.exe (formats/s2/bindings.md,
// "Enlighten"): RenderEnlighten switches the per-frame update (render
// feature 11's disabled bit); RenderEnlightenTexture and RenderLightmaps
// write flags no code of the exe reads. The GPU side (the shaders sampling
// the texture) is the renderer's.
import '../enlighten/enlighten_update.dart';
import '../scenes/season.dart' show GameExe;
import '../session/session.dart';

// alloc-setup: binds once; its closures are what the scripts call.
void bindEnlightenApi(LuaContext ctx) {
  final s = ctx.session;
  final b = ctx.api.tracedIn(GameExe.minecraft2);
  // Only an exe with Enlighten's names runs its update.
  if (!ctx.api.takes('RenderEnlighten', tracedIn: GameExe.minecraft2)) {
    return;
  }
  final e = enlightenOf(s);
  // The session's render step runs the update (formats/s2/enlighten.md
  // "Where it runs").
  s.onRender = e.update;
  // A mesh's materials queue when the renderer drew it this frame: the
  // render step's view test (DrawnAgents), which runs just before.
  e.drawn = (a) => !a.hidden && (s.drawnAgents?.drawnLast(a.name) ?? true);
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
