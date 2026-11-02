// Frame and time bindings (see formats/telltale/engine-api/frame.md).
import '../session/session.dart';

/// `GetFrameNumber`/`EngineGetFrameNumber`, `GetTotalTime`,
/// `SetDoPostUpdateScriptCall`.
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
}
