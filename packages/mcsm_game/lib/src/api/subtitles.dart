// Subtitle bindings (REPORT-api-dialog §C).
import 'package:mcsm_flow/mcsm_flow.dart' show stripDirections;
import 'package:mcsm_lua/mcsm_lua.dart';

import '../lua/objects.dart';
import '../session.dart';
import '../subtitles.dart';

/// The `SubtitleSet*Callback` setters (each replaces its slot with the
/// global resolved now) and the getters.
void bindSubtitleApi(LuaContext ctx) {
  final subs = ctx.session.subtitles;
  final b = ctx.api.bind;

  Object? fnRef(LuaThread L) {
    final f = ctx.vm.globals.get(L.toStr(1) ?? '');
    L.setTop(0);
    return f is LuaFunction ? f : null;
  }

  b('SubtitleSetCreateCallback', (L) {
    subs.onCreate = fnRef(L);
    return 0;
  });
  b('SubtitleSetDestroyCallback', (L) {
    subs.onDestroy = fnRef(L);
    return 0;
  });
  b('SubtitleSetBeginSequenceCallback', (L) {
    subs.onBeginSequence = fnRef(L);
    return 0;
  });
  b('SubtitleSetEndSequenceCallback', (L) {
    subs.onEndSequence = fnRef(L);
    return 0;
  });

  Subtitle? sub(LuaThread L) {
    final s = subs.byId[(L.toNumber(1) ?? 0).truncate()];
    L.setTop(0);
    return s;
  }

  b('SubtitleGetDlgInstanceID', (L) {
    final s = sub(L);
    L.push(s?.dialogInstance.toDouble());
    return 1;
  });
  b('SubtitleGetText', (L) {
    final s = sub(L);
    // "Strip director's comments" defaults to true.
    L.push(luaString(s == null ? '' : stripDirections(s.text)));
    return 1;
  });
  // The speaker prefix through prefs "Agent Map" (REPORT-api-dialog §C),
  // else the prefix itself.
  b('SubtitleGetAgentName', (L) {
    final s = sub(L);
    final prefix = s?.speaker ?? '';
    L.push(luaString(ctx.session.actorToAgent(prefix) ?? prefix));
    return 1;
  });
  b('SubtitleGetLangResID', (L) {
    final s = sub(L);
    final id = s?.line?.id;
    L.push(id == null ? '' : '$id');
    return 1;
  });
  b('SubtitleBindDisplayAgent', (L) {
    L.setTop(0);
    return 0;
  });
  b('SubtitleUnbindDisplayAgent', (L) {
    L.setTop(0);
    return 0;
  });
}
