import 'package:mcsm_tool/src/slice/lua_names.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

/// A Lua 5.2 iABC instruction.
int abc(int op, int a, int b, int c) => op | a << 6 | c << 14 | b << 23;

/// A Lua 5.2 iABx instruction.
int abx(int op, int a, int bx) => op | a << 6 | bx << 14;

LuaProto proto(List<int> code, List<Object?> constants, {int protos = 0}) =>
    LuaProto(
      lineDefined: 0,
      lastLineDefined: 0,
      numParams: 0,
      isVararg: true,
      maxStackSize: 2,
      code: code,
      constants: constants,
      protos: [for (var i = 0; i < protos; i++) proto(const [], const [])],
      upvalues: const [],
      sourceName: null,
      lineInfo: const [],
      locals: const [],
      upvalueNames: const [],
    );

const closure = 37, setTabUp = 8, loadK = 1, ret = 31;

void main() {
  // CombatZombieAI.lua: `ZombieHit = function(agentName) … end` compiles to
  // CLOSURE r, proto; SETTABUP _ENV "ZombieHit" r.
  test('global functions: a main-chunk closure stored into _ENV', () {
    final main = proto(
      [
        abx(loadK, 0, 0), // local kHitReactChore = "…chore"
        abx(closure, 1, 0),
        abc(setTabUp, 0, 256 + 1, 1), // ZombieHit = function
        abx(loadK, 1, 2),
        abc(setTabUp, 0, 256 + 3, 1), // NotAFunction = "x"
        abx(closure, 1, 1),
        abc(setTabUp, 0, 256 + 4, 1), // ZombieDeath = function
        abc(ret, 0, 1, 0),
      ],
      [
        'skM1_action_zombieHitReactNoMover.chore',
        'ZombieHit',
        'x',
        'NotAFunction',
        'ZombieDeath',
      ],
      protos: 2,
    );
    expect(luaGlobalFunctions(main), {'ZombieHit', 'ZombieDeath'});
  });

  test('callback chores: each global function → the chores its script '
      'names', () {
    final files = {
      'skM1_action_zombieHitReactNoMover.chore',
      'skM1_action_zombieDies.chore',
      'zombie_lookAt_combat.chore',
      'fx_creeperExplosion.chore',
    };
    final out = luaCallbackChores([
      LuaScriptNames(
        'CombatZombieAI.lua',
        {'ZombieHit', 'ZombieDeath'},
        [
          'skM1_action_zombieHitReactNoMover.chore',
          'skM1_action_zombieDies.chore',
          'zombie_lookAt_combat', // bare: .chore appended
          'Combat Enemy - Enabled',
        ],
      ),
      LuaScriptNames(
        'CombatCreeperAI.lua',
        {'CreeperHit'},
        ['fx_creeperExplosion.chore'],
      ),
      // Names no chore: no entry.
      LuaScriptNames('Trigger.lua', {'Trigger_OnEnterChore'}, ['x']),
    ], files.contains);
    const zombie = {
      'skM1_action_zombieHitReactNoMover.chore',
      'skM1_action_zombieDies.chore',
      'zombie_lookAt_combat.chore',
    };
    expect(out, {
      'ZombieHit': zombie,
      'ZombieDeath': zombie,
      'CreeperHit': {'fx_creeperExplosion.chore'},
    });
  });
}
