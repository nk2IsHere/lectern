// A ScriptManager over a real VM (gameApp profile unless given, the native compiler) with
// the thread API bound and a `rec(...)` global that records its arguments.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_lua_native/prismarine_lua_native.dart';

class Harness {
  Harness({LuaProfile profile = LuaProfile.gameApp}) {
    vm = LuaVm(
      config: profile,
      compiler: const NativeLuaCompiler(mode: LuaNumberMode.float32),
    );
    sm = ScriptManager(
      vm,
      frameNumber: () => frame,
      flushCounter: () => flushes,
      log: log.add,
    );
    bindThreadApi(vm, sm, frameTime: () => dt);
    vm.globals.set(
      'rec',
      LuaNative((L) {
        final n = L.getTop();
        out.add(
          [for (var i = 1; i <= n; i++) L.toLString(i) ?? luaTypeName(L.arg(i))]
              .join(' '),
        );
        return 0;
      }, 'rec'),
    );
  }

  late final LuaVm vm;
  late final ScriptManager sm;
  int frame = 0, flushes = 0;
  double dt = 1 / 30;
  final log = <String>[];
  final out = <String>[];

  Uint8List bytes(String s) => Uint8List.fromList(latin1.encode(s));

  /// Runs [src] on the main state (a main pcall).
  void run(String src) => sm.pcallMain(vm.load(bytes(src), '=test'), const []);

  /// One frame's ScriptManager step.
  void walk([double? step]) {
    frame++;
    if (step != null) dt = step;
    sm.walk(dt);
  }
}

extension HarnessFns on Harness {
  /// Binds `requireOf(mod, part)`, which gives a `Mod.Require` for the Lua
  /// files of `mods/<mod>` with the global `Mod`. Those of the folder `part`, a
  /// season's or an episode's, come first.
  void bindMods() {
    vm.globals.set(
      'readMod',
      LuaNative((L) {
        final file = File('${mcsmRepo()}/mods/${L.toLString(1)}');
        L.push(file.existsSync() ? file.readAsStringSync() : null);
        return 1;
      }, 'readMod'),
    );
    run('''
      function requireOf(mod, part)
        local done = {}
        return function(name)
          if done[name] == nil then
            local text = part and readMod(mod .. "/" .. part .. "/" .. name) or readMod(mod .. "/" .. name)
            local file = assert(load(text, "=" .. mod .. "/" .. name))
            done[name] = file(nil, Mod) or true
          end
          return done[name]
        end
      end
    ''');
  }

  /// A native returning the current frame number.
  LuaNative frameFn() => LuaNative((L) {
    L.push(frame.toDouble());
    return 1;
  }, 'FRAME');

  /// A native that blocks like ChorePlayAndWait (a controller wait).
  LuaNative blockingWaitFn() => LuaNative(
    (L) => sm.yieldOn(L, ScriptThread.controllerWait, (_) {}),
    'BLOCK',
  );
}
