import 'dart:convert';
import 'dart:io';

import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'support/session_fixture.dart';

Map<String, Object?> _prop(String key, String type, Object? value) => {
  'key': {r'$sym': hex64(symbolOfLua(key))},
  'type': type,
  'value': value,
};

Map<String, Object?> _aoc({String? anim, String? chore}) {
  Map<String, Object?> h(String? f) => f == null
      ? {r'$handle': '0000000000000000'}
      : {r'$handle': hex64(symbolOfLua(f)), 'file': f};
  return {r'$type': 'AnimOrChore', 'mhAnim': h(anim), 'mhChore': h(chore)};
}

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
        // An embedded set inheriting the parent prop's set for the same key
        // through an unnamed handle (the lens props' DOF settings).
        fx.json('json/prop/child_y.prop.json', {
          'root': {
            'flags': 0,
            'parents': [
              {
                r'$handle': hex64(symbolOfLua('set_y.prop')),
                'file': 'set_y.prop',
              },
            ],
            'props': [
              _prop('Sub', 'PropertySet', {
                r'$type': 'PropertySet',
                'version': 2,
                'flags': 8388608,
                'parents': [
                  {r'$handle': 'edc3860abf5c8615'},
                ],
                'props': [_prop('Own', 'int32', 5)],
              }),
            ],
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
              // AnimOrChore values (the widgets' "Widget - Chore Show").
              _prop('Show', 'AnimOrChore', _aoc(chore: 'long.chore')),
              _prop('Pose', 'AnimOrChore', _aoc(anim: 'pose.anm')),
              _prop(
                'Both',
                'AnimOrChore',
                _aoc(anim: 'pose.anm', chore: 'short.chore'),
              ),
              _prop(
                'Unloadable',
                'AnimOrChore',
                _aoc(anim: 'pose.anm', chore: 'missing.chore'),
              ),
              _prop('Gone', 'AnimOrChore', _aoc(chore: 'missing.chore')),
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

  test(
    'PropertyHasKeyCallback without a function: any callback on the key',
    () {
      f.run('''
      rec(PropertyHasKeyCallback("set_y", "Label"))
      PropertyAddKeyCallback("set_y", "Label", function() end)
      rec(PropertyHasKeyCallback("set_y", "Label"), PropertyHasKeyCallback("set_y", "Other"))
    ''');
      expect(f.out, ['false', 'true false']);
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

  test(
    'RandomSeed seeds the engine RNG, which survives a LoadScript reset',
    () {
      f.run('RandomSeed(42); a = math.random(1000); b = math.random(1000)');
      f.run(
        'RandomSeed(42); rec(math.random(1000) == a, math.random(1000) == b)',
      );
      f.run('RandomSeed(42); math.random(1000)');
      final next = f.session.rng.next();
      f.session.rng.seed(42);
      f.session.rng.next();
      expect(f.session.rng.next(), next);
      expect(f.out, ['true true']);
      f.session.loadScript('none');
      f.session.scriptManagerStep();
      expect(identical(f.session.lua.vm.rng, f.session.rng), isTrue);
    },
  );

  test('RandomSeed takes the low 32 bits; 0 there seeds from time() '
      '[ORACLE 2026-10-31]', () {
    f.close();
    f = SessionFixture(time: () => 1793417331);
    // Six `math.random(1, 65536) - 1` after each seed, as the exe gave them
    // with time() at 1793417331 [ORACLE harness].
    String draws(String seed) {
      f.out.clear();
      f.run(
        'RandomSeed($seed) local t = {} for i = 1, 6 do '
        't[i] = math.random(1, 65536) - 1 end rec(table.concat(t, " "))',
      );
      return f.out.single;
    }

    expect(draws('0'), '19279 57788 59266 41881 53675 5220');
    expect(draws('4294967296 + 5'), '19279 57788 59266 41881 53675 5220');
    expect(draws('1793318400'), '52702 18258 17220 18525 30631 12147');
    expect(draws('1'), '2056 1 2056 1 2113 64');
    expect(draws('65536'), '256 1 256 1 257 2305');
    expect(draws('-1'), '2041 4080 2056 1 61495 79');
    expect(draws('2.9'), '4098 12326 28782 61694 28924 61898');
  });

  test('a run with no route seeds time() from fixedTimeSeed plus the game '
      'clock, never the all-zero RNG state', () {
    // The fixture's default, as the tools and captures have it.
    expect(f.session.timeSeed, fixedTimeSeed);
    expect(f.session.time(), fixedTimeSeed);
    f.session.clock = 2.75;
    expect(f.session.time(), fixedTimeSeed + 2);
    f.session.clock = 0;
    String draws(String seed) {
      f.out.clear();
      f.run(
        'RandomSeed($seed) local t = {} for i = 1, 6 do '
        't[i] = math.random(1, 65536) - 1 end rec(table.concat(t, " "))',
      );
      return f.out.single;
    }

    // Project.lua's RandomSeed(0) at clock 0: the exe's draws after
    // RandomSeed(1793318400) [ORACLE harness], not seed 0's all
    // zeros.
    expect(draws('0'), '52702 18258 17220 18525 30631 12147');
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

  group('the agent chain and the C1 property calls (REPORT-api-rest)', () {
    test(
      "writes through mProps land in the runtime props; PropertyIsLocal follows the owner",
      () {
        f.run('''
        local h = AgentFind("Hero")
        h.mProps["Count"] = 3
        local rt = AgentGetRuntimeProperties(h)
        rec(PropertyIsLocal(h.mProps, "Count"), PropertyIsLocal(rt, "Count"), rt["Count"],
            PropertyIsLocal(AgentGetSceneProperties(h), "Game Selectable"))
        rec(rawequal(PropertyGetValuePropertySet(h.mProps, "Count"), rt),
            ResourceGetName(PropertyGetValuePropertySet(h.mProps, "Speed")),
            PropertyGetValuePropertySet(h.mProps, "Nope"))
        local first = AgentGetClassProperties(h)
        rec(ResourceGetName(first), select("#", AgentGetClassProperties(h)))
        rec(PropertyGetKeyType(h.mProps, "Count") == "int32", PropertyGetKeyType(h.mProps, "Nope"))
        rec(type(AgentGetTransientProperties(h)), AgentGetTransientProperties("Nope"))
      ''');
        expect(f.out, [
          'false true 3 true',
          'true module_x.prop nil',
          'module_x.prop 1',
          'true nil',
          'table nil',
        ]);
      },
    );

    test(
      'PropertyMakeLocal copies into the target and fires callbacks with the same value',
      () {
        f.run('''
        function OnSpeed(k, v) rec("cb", v) end
        local h = AgentFind("Hero")
        PropertyAddKeyCallback(h.mProps, "Speed", OnSpeed)
        rec(PropertyMakeLocal(h.mProps, "Speed"), PropertyMakeLocal(h.mProps, "Nope"),
            PropertyIsLocal(AgentGetRuntimeProperties(h), "Speed"),
            PropertyMakeLocal("set_y", "Label"))
      ''');
        f.session.flush();
        expect(f.out, ['true false true false', 'cb 2.5']);
      },
    );

    test('PropertyMakeLocal of an embedded set makes an inheriting copy', () {
      f.run('''
        Create("logical:<Project>/Properties/e.prop")
        PropertyAddGlobal("e", "set_y")
        rec(PropertyMakeLocal("e", "Sub"), PropertyMakeLocal("e", "Sub"))
        local sub = PropertyGet("e", "Sub")
        rec(PropertyGet(sub, "Deep"), PropertyIsLocal(sub, "Deep"))
      ''');
      expect(f.out, ['true false', 'true false']);
    });

    test('PropertyClearKeys drops the keys and every callback record', () {
      f.run('''
        function OnLabel() rec("cb") end
        PropertyAddKeyCallback("set_y", "Label", OnLabel)
        PropertyClearKeys("set_y")
        rec(PropertyGet("set_y", "Label"), PropertyGet("set_y", "Inherited"),
            PropertyHasKeyCallback("set_y", "Label", OnLabel))
      ''');
      expect(f.out, ['nil 4 false']);
    });

    test(
      'PropertyImportKeyValues creates keys and takes the parents; ImportLocal only the keys',
      () {
        f.run('''
        Create("logical:<Project>/Properties/dst.prop")
        Create("logical:<Project>/Properties/dst2.prop")
        PropertyImportKeyValues("dst", "set_y")
        rec(PropertyGet("dst", "Label"), PropertyIsLocal("dst", "Label"), PropertyGet("dst", "Inherited"),
            PropertyHasGlobal("dst", "base_y"))
        PropertyImportLocalKeyValues("dst2", "set_y")
        rec(PropertyGet("dst2", "Label"), PropertyGet("dst2", "Inherited"))
      ''');
        expect(f.out, ['hello true 4 true', 'hello nil']);
      },
    );

    test('a multi-key callback is registered per key of the key source', () {
      f.run('''
        function OnAny(k, v) rec("any", v) end
        PropertyAddMultiKeyCallback("set_y", "base_y", "OnAny")
        PropertySet("set_y", "Inherited", 6)
      ''');
      f.session.flush();
      f.run('''
        PropertyRemoveMultiKeyCallback("set_y", "base_y", OnAny)
        PropertySet("set_y", "Inherited", 7)
      ''');
      f.session.flush();
      expect(f.out, ['any 6']);
    });

    test('ContainerClear and ContainerGetElementName', () {
      f.run('''
        local names, pairs = PropertyGet("set_y", "Names"), PropertyGet("set_y", "Pairs")
        rec(ContainerGetElementName(names, 7), ContainerGetElementName(pairs, 1),
            ContainerGetElementName(pairs, -3), ContainerGetElementName(pairs, 9),
            ContainerGetElementName(nil, 0))
        ContainerClear(names); rec(ContainerGetNumElements(PropertyGet("set_y", "Names")))
      ''');
      expect(f.out, ['7 two one  ', '0']);
    });
  });

  test(
    "an unnamed parent of an embedded set is the parent prop's set for that key",
    () {
      f.run('''
      local sub = PropertyGet("child_y", "Sub")
      rec(PropertyGet(sub, "Own"), PropertyGet(sub, "Deep"))
    ''');
      expect(f.out, ['5 true']);
    },
  );

  // PushTypedValue's AnimOrChore branch: the value reaches Lua as the handle
  // table of its chore (+0x4) when that loads, else of its animation (+0x0),
  // else nil — never a generic "T3 Object". Widget.Show plays "Widget -
  // Chore Show" through ChorePlay with it (see formats/telltale/engine-api/
  // frame.md, "AnimOrChore").
  test(
    'an AnimOrChore reads as its chore\'s handle, else its animation\'s',
    () {
      String obj(String f) =>
          '"Cached Object: ${BigInt.from(symbolOfLua(f)).toUnsigned(64)}"';
      f.run('''
      local show = PropertyGet("set_y", "Show")
      rec(ResourceGetName(show), ChoreGetAgents(show)[0])
      rec(tostring(PropertyGet("set_y", "Pose")))
      rec(ResourceGetName(PropertyGet("set_y", "Both")))
      rec(tostring(PropertyGet("set_y", "Unloadable")), PropertyGet("set_y", "Gone"))
    ''');
      expect(f.out, [
        'long.chore Hero',
        obj('pose.anm'),
        'short.chore',
        '${obj('pose.anm')} nil',
      ]);
    },
  );

  group('ResourceGetName of a handle to any slice file', () {
    test(
      'a skeleton, mesh or texture handle names its file; a missing one is nil',
      () {
        final g = SessionFixture(
          prepare: (SliceFixture fx) {
            final m = File('${fx.path}/manifest.json');
            final j = jsonDecode(m.readAsStringSync()) as Map<String, Object?>;
            j['files'] = {
              'skl': ['skM1_x.skl'],
              'd3dmesh': ['skM1_x_head.d3dmesh'],
            };
            m.writeAsStringSync(jsonEncode(j));
            Map<String, Object?> h(String f) => {
              r'$handle': hex64(symbolOfLua(f)),
              'file': f,
            };
            fx.json('json/prop/skel_y.prop.json', {
              'root': {
                'flags': 0,
                'parents': [],
                'props': [
                  _prop('Skeleton File', 'Handle<Skeleton>', h('skM1_x.skl')),
                  _prop('Mesh', 'Handle<D3DMesh>', h('SKM1_X_HEAD.d3dmesh')),
                  _prop('Gone', 'Handle<D3DMesh>', h('nope.d3dmesh')),
                ],
              },
            });
          },
        );
        addTearDown(g.close);
        // Mouth.lua builds "Mesh <skeleton>_mouth<X> - Visible" from this.
        g.run('''
        local p = "skel_y.prop"
        rec(FileStripExtension(ResourceGetName(PropertyGet(p, "Skeleton File"))))
        rec(ResourceGetName(PropertyGet(p, "Mesh")), ResourceGetName(PropertyGet(p, "Gone")))
      ''');
        expect(g.out, ['skM1_x', 'skM1_x_head.d3dmesh nil']);
      },
    );
  });
}
