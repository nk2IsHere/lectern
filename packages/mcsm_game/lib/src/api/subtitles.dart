// Subtitle bindings (see formats/telltale/engine-api/dialog.md, "Subtitles").
import 'package:mcsm_flow/mcsm_flow.dart' show stripDirections;
import 'package:mcsm_lua/mcsm_lua.dart';

import '../lua/objects.dart';
import '../session/session.dart';
import '../ui/subtitles.dart';

/// The `SubtitleSet*Callback` setters (each replaces its slot with the
/// global resolved now) and the getters.
// alloc-setup: binds once; its closures are what the scripts call.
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

  // The subtitle's +0x28, nil when missing or −1.
  b('SubtitleGetDlgInstanceID', (L) {
    final s = sub(L);
    final id = s?.dialogInstance ?? -1;
    L.push(id == -1 ? null : id.toDouble());
    return 1;
  });
  b('SubtitleGetText', (L) {
    final s = sub(L);
    // "Strip director's comments" defaults to true.
    L.push(luaString(s == null ? '' : stripDirections(s.text)));
    return 1;
  });
  // The speaker prefix through prefs "Agent Map",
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
  // SubtitleBindDisplayAgent(id, agent): with both found, the agent's text
  // links the subtitle's resource controller (Text +0xb0), whose time and
  // length then pace its playback ([textLineProgress]).
  // SubtitleUnbindDisplayAgent clears the link, whichever line it held.
  void link(LuaThread L, {required bool bind}) {
    final agent = ctx.toAgent(L.arg(2));
    final s = sub(L);
    if (s == null || agent == null) return;
    agent.textLine = bind ? s.binding : null;
  }

  b('SubtitleBindDisplayAgent', (L) {
    link(L, bind: true);
    return 0;
  });
  b('SubtitleUnbindDisplayAgent', (L) {
    link(L, bind: false);
    return 0;
  });
}
