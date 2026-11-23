// The overlay names, traced in Minecraft2.exe (formats/s2/overlays.md
// "Lua"): OverlayShow and the
// loading screen's show and hide queue requests for the overlay manager's
// render update; OverlayIsShowing answers the main thread's flag.
// GameApp.exe draws S1's loading screen and save indicator by the same
// rules (formats/s2/overlays.md "S1"), so the two names S1's scripts call
// bind on both exes.
import '../scenes/season.dart' show GameExe;
import '../session/session.dart';

// alloc-setup: binds once; its closures are what the scripts call.
void bindOverlayApi(LuaContext ctx) {
  final s = ctx.session;
  final b = ctx.api.tracedIn(GameExe.minecraft2);
  final both = ctx.api.bind;
  final o = s.screenOverlays;
  bool on(Object? v) => v != null && v != false;

  /// The overlay a Lua argument names: a handle's file or a name.
  String? file(Object? v) => switch (ctx.objects.handleOf(v)) {
    final h? => h.file,
    null => v is String ? v : null,
  };

  String? loading() => s.overlayPref('Loading Screen Overlay');

  both('OverlayShow', (L) {
    final f = file(L.arg(1));
    final show = on(L.arg(2));
    L.setTop(0);
    if (f != null) o.show(f, show ? 0 : 2);
    return 0;
  });
  both('OverlayShowLoadingScreen', (L) {
    final show = on(L.arg(1));
    L.setTop(0);
    if (loading() case final f?) {
      show ? o.show(f, 0) : o.hideLater(f);
    }
    return 0;
  });
  b('OverlayIsShowing', (L) {
    final f = file(L.arg(1));
    L.setTop(0);
    L.push(f != null && o.isShowing(f));
    return 1;
  });
  b('OverlayIsLoadingScreenShowing', (L) {
    L.setTop(0);
    final f = loading();
    L.push(f != null && o.isShowing(f));
    return 1;
  });
  for (final (name, hitch) in const [
    ('OverlayBump', false),
    ('OverlayBumpOnHitch', true),
  ]) {
    b(name, (L) {
      final f = file(L.arg(1));
      final t = L.toNumber(2) ?? 0;
      L.setTop(0);
      if (f != null) o.bump(f, t, onHitch: hitch);
      return 0;
    });
  }
}
