import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:test/test.dart';

void main() {
  // Capture runs need no wall clock: os.time/os.date read the session's
  // time source, os.clock the session clock (Σ dt).
  test(
    'os.time, os.date and os.clock follow the session, not the wall clock',
    () {
      final fx = SliceFixture()
        ..json('manifest.json', {
          'scene': 'a.scene',
          'scenes': [
            {'name': 'a.scene', 'renderPriority': 0},
          ],
          'agents': [
            {'name': 'a.scene', 'kind': 'scene', 'skeleton': null},
          ],
        });
      final out = <String>[];
      final s = GameSession(
        fx.path,
        time: () => 86400 * 365,
        dt: 0.5,
        onNewLua: (ctx) => ctx.vm.globals.set(
          'rec',
          LuaNative((L) {
            out.add(L.toStr(1) ?? 'nil');
            return 0;
          }, 'rec'),
        ),
      )..initEngine();
      s.tick();
      s.tick();
      s.lua.sm.doString(
        'rec(os.time()) rec(os.date("!%Y-%m-%d")) rec(os.clock())',
      );
      expect(out, ['31536000', '1971-01-01', '1']);
      fx.close();
    },
  );
}
