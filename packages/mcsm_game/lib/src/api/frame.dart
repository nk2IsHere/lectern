// Frame and time bindings (see formats/telltale/engine-api/frame.md).
import '../scenes/season.dart' show GameExe;
import '../session/session.dart';

/// `GetFrameNumber`/`EngineGetFrameNumber`, `GetTotalTime`,
/// `SetDoPostUpdateScriptCall`.
// alloc-setup: binds once; its closures are what the scripts call.
void bindFrameApi(LuaContext ctx) {
  final s = ctx.session;
  final b = ctx.api.bind;
  for (final name in ['GetFrameNumber', 'EngineGetFrameNumber']) {
    b(name, (L) {
      L.push(s.frame.toDouble());
      return 1;
    });
  }
  b('GetTotalTime', (L) {
    L.push(s.clock);
    return 1;
  });
  b('SetDoPostUpdateScriptCall', (L) {
    final v = L.arg(1);
    s.postUpdate = v != null && v != false;
    return 0;
  });

  // Traced in Minecraft2.exe only (formats/s2/bindings.md); on another exe
  // the names keep the bindings above or their stubs.
  final mc2 = ctx.api.tracedIn(GameExe.minecraft2);
  // GetTimeScale(): the engine's time scale, which only the debug HUD's
  // SetTimeScale changes, so 1 (formats/s2/bindings.md).
  mc2('GetTimeScale', (L) {
    L.setTop(0);
    L.push(1.0);
    return 1;
  });
}
