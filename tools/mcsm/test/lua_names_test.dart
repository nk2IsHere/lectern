import 'dart:io';

import 'package:mcsm_tool/src/slice/lua_names.dart';
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('luanames'));
  tearDown(() => dir.deleteSync(recursive: true));

  test(
    'luaStringConstants yields every string constant, nested protos included',
    () {
      final chunk = buildLua52Chunk(
        code: [iABC(31, 0, 1, 0)],
        constants: ['cs_treeHouse', 1.5, 'Choice - Default'],
        protoConstants: [
          ['Dialog - Mode', true],
          ['logic_freeWalk'],
        ],
      );
      final inst = buildFakeInstall(
        '${dir.path}/game',
        archives: {
          'base.ttarch2': {'Scene.lua': chunk, 'notes.txt': chunk},
        },
        resdescs: {
          '_resdesc_50_Base.lua': resdescSource(
            name: 'Base',
            priority: 0,
            mode: 'constant',
            archives: ['base.ttarch2'],
          ),
        },
      );
      final vfs = GameVfs.mount(inst, tolerant: true);
      addTearDown(vfs.close);
      expect(luaStringConstants(vfs, inst.cipher).toSet(), {
        'cs_treeHouse',
        'Choice - Default',
        'Dialog - Mode',
        'logic_freeWalk',
      });
    },
  );

  test('luaScripts gives each script its global functions and strings', () {
    final chunk = buildLua52Chunk(
      code: [
        iABx(37, 0, 0), // CLOSURE r0, proto 0
        iABC(8, 0, 256 + 1, 0), // ZombieHit = r0
        iABC(31, 0, 1, 0),
      ],
      constants: ['skM1_action_zombieDies.chore', 'ZombieHit'],
      protoConstants: [
        ['default'],
      ],
    );
    final inst = buildFakeInstall(
      '${dir.path}/game',
      archives: {
        'base.ttarch2': {'CombatZombieAI.lua': chunk},
      },
      resdescs: {
        '_resdesc_50_Base.lua': resdescSource(
          name: 'Base',
          priority: 0,
          mode: 'constant',
          archives: ['base.ttarch2'],
        ),
      },
    );
    final vfs = GameVfs.mount(inst, tolerant: true);
    addTearDown(vfs.close);
    final s = luaScripts(vfs, inst.cipher).single;
    expect(s.script, 'CombatZombieAI.lua');
    expect(s.functions, {'ZombieHit'});
    expect(s.strings, ['skM1_action_zombieDies.chore', 'ZombieHit', 'default']);
  });
}
