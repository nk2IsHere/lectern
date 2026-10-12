import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'support/session_fixture.dart';

Map<String, Object?> _prop(String key, String type, Object? value) => {
  'key': {r'$sym': hex64(symbolOfLua(key))},
  'type': type,
  'value': value,
};

void main() {
  late SessionFixture f;
  setUp(() {
    f = SessionFixture(
      prepare: (SliceFixture fx) {
        fx.json('json/prop/base_y.prop.json', {
          'root': {
            'flags': 0,
            'parents': [],
            'props': [_prop('Inherited', 'int32', 4)],
          },
        });
        fx.json('json/prop/set_y.prop.json', {
          'root': {
            'flags': 0,
            'parents': [
              {
                r'$handle': hex64(symbolOfLua('base_y.prop')),
                'file': 'base_y.prop',
              },
            ],
            'props': [
              _prop('Names', 'DCArray<String>', ['a', 'b', 'c']),
              _prop('Pairs', 'Map<String,int,less<String>>', {
                r'$map': [
                  ['one', 1],
                  ['two', 2],
                ],
              }),
              _prop('Sub', 'PropertySet', {
                r'$type': 'PropertySet',
                'version': 2,
                'flags': 0,
                'parents': [],
                'props': [_prop('Deep', 'bool', true)],
              }),
              _prop('Label', 'String', 'hello'),
            ],
          },
        });
      },
    );
  });
  tearDown(() => f.close());

  test(
    'a set by bare name, by file, by handle; an agent table is not a set',
    () {
      f.run('''
      rec(PropertyGet("module_x", "Speed"), PropertyGet("module_x.prop", "Speed"),
          PropertyGet(AgentFind("Hero").mProps, "Speed"), PropertyGet(AgentFind("Hero"), "Speed"),
          PropertyGet("nope", "Speed"), PropertyGet("set_y", "Nope"))
    ''');
      expect(f.out, ['2.5 2.5 2.5 nil nil nil']);
    },
  );

  test(
    'PropertySet: a parent-only key gets a local override; missing keys and nil do nothing',
    () {
      f.run('''
      PropertySet("set_y", "Inherited", 9)
      PropertySet("set_y", "Nope", 1)
      PropertySet("set_y", "Label", nil)
      rec(PropertyGet("set_y", "Inherited"), PropertyGet("base_y", "Inherited"),
          PropertyExists("set_y", "Nope"), PropertyGet("set_y", "Label"))
    ''');
      expect(f.out, ['9 4 false hello']);
    },
  );

  test(
    'PropertyCreate: type names, existing keys kept, unknown types ignored',
    () {
      f.run('''
      PropertyCreate("set_y", "Flag", "bool", true)
      PropertyCreate("set_y", "Count", "int")
      PropertyCreate("set_y", "Label", "int", 5)
      PropertyCreate("set_y", "Odd", "NoSuchType", 1)
      rec(PropertyGet("set_y", "Flag"), PropertyGet("set_y", "Count"),
          PropertyGet("set_y", "Label"), PropertyExists("set_y", "Odd"))
      PropertySet("set_y", "Count", "12abc"); rec(PropertyGet("set_y", "Count"))
    ''');
      expect(f.out, ['true 0 hello false', '12']);
    },
  );

  test(
    'PropertyExists searches parents unless told not to; PropertyRemove is local',
    () {
      f.run('''
      rec(PropertyExists("set_y", "Inherited"), PropertyExists("set_y", "Inherited", false),
          PropertyExists(nil, "Inherited"))
      PropertySet("set_y", "Inherited", 9); PropertyRemove("set_y", "Inherited")
      rec(PropertyGet("set_y", "Inherited"))
    ''');
      expect(f.out, ['true false false', '4']);
    },
  );

  test(
    'an embedded PropertySet reads as a set handle that keys can be created in',
    () {
      f.run('''
      local sub = PropertyGet("set_y", "Sub")
      rec(PropertyGet(sub, "Deep"), rawequal(sub, PropertyGet("set_y", "Sub")))
      PropertyCreate(sub, "Made", "bool", false)
      rec(PropertyGet(PropertyGet("set_y", "Sub"), "Made"))
      PropertyCreate("set_y", "Fresh", "PropertySet")
      local fresh = PropertyGet("set_y", "Fresh")
      PropertyCreate(fresh, "X", "float", 1.5)
      rec(PropertyGet(PropertyGet("set_y", "Fresh"), "X"))
    ''');
      expect(f.out, ['true true', 'false', '1.5']);
    },
  );

  test('containers: 0-based, keyed lookup, insertion', () {
    f.run('''
      local names = PropertyGet("set_y", "Names")
      rec(ContainerGetNumElements(names), ContainerGetElement(names, 0), ContainerGetElement(names, 2),
          ContainerGetElement(names, 3), ContainerGetNumElements(nil))
      local pairs = PropertyGet("set_y", "Pairs")
      rec(ContainerGetElement(pairs, "two"), ContainerGetElement(pairs, 0))
      ContainerInsertElement(names, "d")
      rec(ContainerGetNumElements(PropertyGet("set_y", "Names")))
    ''');
    expect(f.out, ['3 a c nil 0', '2 1', '4']);
  });

  test('PropertyAddGlobal adds a parent; HasGlobal sees it', () {
    f.run('''
      PropertyAddGlobal("set_y", "module_x")
      rec(PropertyGet("set_y", "Speed"), PropertyHasGlobal("set_y", "module_x"),
          PropertyHasGlobal("set_y", "base_y"), PropertyHasGlobal("module_x", "set_y"))
    ''');
    expect(f.out, ['2.5 true true false']);
  });

  test(
    'key callbacks: names resolve at registration, duplicates are ignored, threads at the flush',
    () {
      f.run('''
      function OnKey(k, v) rec("key", k == "Label", v, GetCurrentThread() ~= nil) end
      PropertyAddKeyCallback("set_y", "Label", "OnKey")
      PropertyAddKeyCallback("set_y", "Label", OnKey)
      rec(PropertyHasKeyCallback("set_y", "Label", OnKey))
      PropertySet("set_y", "Label", "a"); PropertySet("set_y", "Label", "b")
    ''');
      f.session.flush();
      f.run('''
      PropertyRemoveKeyCallback("set_y", "Label", OnKey)
      rec(PropertyHasKeyCallback("set_y", "Label", OnKey))
      PropertySet("set_y", "Label", "c")
    ''');
      f.session.flush();
      expect(f.out, ['true', 'key true b true', 'false']);
    },
  );

  test('Create makes an empty resource once; ResourceExists; file names', () {
    f.run('''
      rec(Create("logical:<Project>/Properties/silo.prop"), Create("logical:<Project>/Properties/silo.prop"))
      rec(ResourceExists("silo.prop"), ResourceExists("module_x.prop"), ResourceExists("module_x"),
          ResourceExists(AgentFind("Hero")), ResourceExists("nope.prop"))
      PropertyCreate("silo.prop", "A", "bool", true); rec(PropertyGet("silo", "A"))
      rec(FileStripExtension("a.b.c"), FileSetExtension("x", "lua"), FileSetExtension("x.prop", ".lua"))
    ''');
    expect(f.out, [
      'true false',
      'true true false true false',
      'true',
      'a.b x.lua x.lua',
    ]);
  });

  test('platform and boot-time calls return what the PC retail exe does', () {
    f.run('''
      rec(IsToolBuild(), IsRunningFromMaya(), GetUserSystemLanguage())
      rec(WalkAnimatorUseCurrentPriorities("x"), WalkAnimatorUsePrioritiesVer2(1, 2))
      local a, b = TextGetExtents(AgentFind("Hero")); rec(a.x, a.y, b.x, b.y)
      rec(SoundPlay("ios_click.wav"))
    ''');
    expect(f.out, ['false false english', 'x 1 2', '0 0 0 0', 'nil']);
  });

  test('input mappers: activation pends; DeactivateAll skips pending ones', () {
    f.run('InputMapperActivate("map_a"); InputMapperActivate("map_b")');
    final input = f.session.input;
    expect(input.pending, ['map_a.imap', 'map_b.imap']);
    input.mergePending();
    f.run('InputMapperActivate("map_c"); InputMapperDeactivateAll()');
    expect(input.active, isEmpty);
    expect(input.pending, ['map_c.imap']);
    f.run('InputMapperActivate("map_c", false)');
    expect(input.pending, isEmpty);
  });

  test('RandomSeed seeds the engine RNG, which survives a LoadScript reset', () {
    f.run('RandomSeed(42); a = math.random(1000); b = math.random(1000)');
    f.run('RandomSeed(42); rec(math.random(1000) == a, math.random(1000) == b)');
    f.run('RandomSeed(42); math.random(1000)');
    final next = f.session.rng.next();
    f.session.rng.seed(42);
    f.session.rng.next();
    expect(f.session.rng.next(), next);
    expect(f.out, ['true true']);
    f.session.loadScript('none');
    f.session.scriptManagerStep();
    expect(identical(f.session.lua.vm.rng, f.session.rng), isTrue);
  });

  test('a Map<String,PropertySet> insert copies a set given by its handle', () {
    f.run('''
      PropertyCreate("set_y", "Sets", "Map<String,PropertySet,less<String>>")
      local m = PropertyGet("set_y", "Sets")
      m:insert("copy", PropertyGet("set_y", "Sub"))
      rec(PropertyGet(m.copy, "Deep"), m:size())
    ''');
    expect(f.out, ['true 1']);
  });
}
