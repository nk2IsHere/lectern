import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart' show LocationInfo, symbolOf;
import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_game/src/api/engine_misc.dart';
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:prismarine_assets/prismarine_assets.dart'
    show Ktx2Format, encodeKtx2;
import 'package:test/test.dart';

import 'support/session_fixture.dart';

/// A one-mesh glb whose set 0 has a base colour texture (or none).
Uint8List _glb(Map<String, Object?> json) {
  var j = utf8.encode(jsonEncode(json));
  j = Uint8List.fromList([...j, ...List.filled((4 - j.length % 4) % 4, 0x20)]);
  final b = BytesBuilder();
  void u32(int v) =>
      b.add((ByteData(4)..setUint32(0, v, Endian.little)).buffer.asUint8List());
  u32(0x46546c67);
  u32(2);
  u32(12 + 8 + j.length);
  u32(j.length);
  u32(0x4e4f534a);
  b.add(j);
  return b.toBytes();
}

void main() {
  late SessionFixture f;
  setUp(
    () => f = SessionFixture(
      prepare: (fx) {
        // A chore whose Hero has a properties resource named after him.
        fx.chore(
          'attach.chore',
          chore(
            'attach.chore',
            1,
            [
              resource(
                resName: symbolOf('Hero'),
                agentResource: true,
                flags: 0x8,
              ),
            ],
            [
              ('Hero', [0]),
              ('Other', <int>[]),
            ],
          ),
        );
        Directory('${fx.path}/meshes').createSync(recursive: true);
        Directory('${fx.path}/textures').createSync(recursive: true);
        File('${fx.path}/meshes/Box.glb').writeAsBytesSync(
          _glb({
            'materials': [
              {
                'name': 'Box.d3dmesh#0',
                'pbrMetallicRoughness': {
                  'baseColorTexture': {'index': 0},
                },
                'extras': {
                  'telltale': {
                    'mTxIndex': [0, -1],
                  },
                },
              },
            ],
            'textures': [
              {'source': 0},
            ],
            'images': [
              {'uri': '../textures/box_tex.ktx2'},
            ],
          }),
        );
        File('${fx.path}/textures/box_tex.ktx2').writeAsBytesSync(
          encodeKtx2(
            format: Ktx2Format.rgba8,
            width: 1,
            height: 1,
            levels: [Uint8List(4)],
            values: {'telltale.name': jsonEncode('Box_Tex.d3dtx')},
          ),
        );
        File('${fx.path}/meshes/Plain.glb').writeAsBytesSync(
          _glb({
            'materials': [
              {
                'name': 'Plain.d3dmesh#0',
                'extras': {
                  'telltale': {
                    'mTxIndex': [-1],
                  },
                },
              },
            ],
          }),
        );
      },
    ),
  );
  tearDown(() => f.close());

  test('RandomFloat and RandomInt step the RandomSeed / math.random RNG', () {
    f.run('''
      RandomSeed(7)
      rec(RandomFloat(2, 4), RandomInt(5, 1), math.random(10), RandomInt(-3, -3))
    ''');
    final r = LuaRng()..seed(7);
    final u = r.next() * 2.3283064365386963e-10;
    final fl = f32(2.0 * u + 2.0);
    final i = 1 + r.next() % 5;
    final m = r.next() % 10 + 1;
    r.next();
    expect(f.out, ['${numberToString(fl, f.session.lua.vm.profile)} $i $m -3']);
  });

  test('the Text keys are written to the agent (created if missing)', () {
    f.run('''
      TextSet("Hero", "hello"); TextSet("Hero", 12)
      TextSetScale("Hero", 1.5); TextSetWidth("Hero", 7)
      TextSetHorizAlign("Hero", 3); TextSetVertAlign("Hero", 9)
      rec(AgentGetProperty("Hero", "Text String"),
          AgentGetProperty("Hero", "Text Scale"),
          AgentGetProperty("Hero", "Text Width"))
    ''');
    expect(f.out, ['12 1.5 7']);
    final p = f.session.propsOf(f.session.scenes.findAgent('Hero')!);
    expect(
      (p.get(symbolOfLua('Text Alignment Horizontal'))!.value as Map)['mVal'],
      3,
    );
    expect(
      (p.get(symbolOfLua('Text Alignment Vertical'))!.value as Map)['mVal'],
      0,
    );
  });

  test('a text alignment key takes its value name (None is 0)', () {
    f.run('''
      TextSetHorizAlign("Hero", 1); TextSetVertAlign("Hero", 1)
      AgentSetProperty("Hero", "Text Alignment Horizontal", "Right Justified")
      AgentSetProperty("Hero", "Text Alignment Vertical", "None")
    ''');
    final p = f.session.propsOf(f.session.scenes.findAgent('Hero')!);
    int v(String k) => (p.get(symbolOfLua(k))!.value as Map)['mVal'] as int;
    expect(
      [v('Text Alignment Horizontal'), v('Text Alignment Vertical')],
      [3, 0],
    );
  });

  test('the screen inside the device: episodes keep 16:9, the '
      'menus take the window\'s aspect from the prefs [ORACLE VM 1]', () {
    // The window sizes in the prefs follow the device.
    f.session.prefs.setLocal(symbolOfLua('Window Size'), 'Vector2', [
      640.0,
      480.0,
    ]);
    f.session.setDevice(1024, 768);
    f.run('''
      local function r(v) return v.x .. "x" .. v.y end
      rec(r(RenderGetScreenResolution()), r(RenderGetDeviceResolution()))
      RenderForce_16_by_9_AspectRatio(false)
      rec(r(RenderGetScreenResolution()), RenderGetAspectRatio())
      local w = GetPreferences()["Window Size"]
      rec(r(w))
      RenderSetAspectRatio(w.x / w.y)
      rec(r(RenderGetScreenResolution()), r(GetDeviceDimensions()))
      RenderSetAspectRatio(1.7777778)
    ''');
    f.session.setDevice(2560, 1080);
    f.run('''
      local function r(v) return v.x .. "x" .. v.y end
      rec(r(RenderGetScreenResolution()), r(RenderGetDeviceResolution()))
      local v = DeviceToViewport(Vector(0.5, 0.5, 0)); rec(v.x, v.y)
    ''');
    expect(f.out, [
      '1024x768 1024x768',
      '1024x576 1.7777777910233',
      '1024x768',
      '1024x768 1024x768',
      '1920x1080 2560x1080',
      '0.5 0.5',
    ]);
  });

  test('render queries: 9 quality levels, device size, feature flags', () {
    f.session.setDevice(1280, 720);
    f.run('''
      local q = RenderGetQualityLevels()
      rec(#q, q[1], q[9])
      local d = RenderGetDeviceResolution(); rec(d.x, d.y)
      local m = RenderGetDisplayResolutions(); rec(#m, m[1].x, m[1].y, m[#m].x, m[#m].y)
      RenderSetFeatureEnabled("Shadows", false); RenderSetFeatureEnabled("nope", true)
      local v = DeviceToViewport(Vector(0.5004, 0.25, 9)); rec(v.x, v.y, v.z)
    ''');
    expect(f.out, ['9 1 9', '1280 720', '2 800 600 1280 720', '0.5 0.25 0']);
    expect(renderFeatures(f.session), {'shadows': false});
  });

  test('MeshGetDiffuseTexture: set 0\'s slot-0 texture handle, else nil', () {
    f.run('''
      tex = MeshGetDiffuseTexture("box")
      rec(MeshGetDiffuseTexture("Plain.d3dmesh"), MeshGetDiffuseTexture("none"))
    ''');
    expect(f.out, ['nil nil']);
    final lua = f.session.lua;
    expect(
      lua.objects.handleOf(lua.vm.globals.get('tex'))!.file,
      'Box_Tex.d3dtx',
    );
  });

  test(
    'SceneDeleteAgent removes the agent and its info now; tables match nothing',
    () {
      f.run('''
      SceneDeleteAgent("a", AgentFind("Hero"))
      SceneDeleteAgent("a", "other")
      rec(AgentExists("Hero"), AgentExists("Other"))
    ''');
      expect(f.out, ['true false']);
      final a = f.session.scenes.scene('a.scene')!;
      expect(a.agentData.any((d) => d.name == 'Other'), isFalse);
    },
  );

  test('PropertyGetKeyPropertySet: the root-most set defining the key', () {
    f.run('''
      local p = AgentGetProperties("Hero")
      rec(ResourceGetName(PropertyGetKeyPropertySet(p, "Speed")))
      rec(PropertyGetKeyPropertySet(p, "Nope"))
      rec(PropertyGetKeyPropertySet("module_x", "Speed") ~= nil)
    ''');
    expect(f.out, ['module_x.prop', 'nil', 'true']);
  });

  test('ChoreSetLength, ChoreRemoveAgent', () {
    f.run('''
      rec(ChoreSetLength("long", 3), ChoreGetLength("long"))
      rec(ChoreSetLength("long", -2), ChoreGetLength("long"))
      rec(ChoreSetLength("missing", 1))
      rec(ChoreRemoveAgent("attach", "other"), ChoreRemoveAgent("attach", "x"))
      local n = 0; for _ in pairs(ChoreGetAgents("attach")) do n = n + 1 end
      rec(n)
    ''');
    expect(f.out, ['true 3', 'true 0', 'false', 'true false', '1']);
  });

  test('ChoreAddAttachmentKey: a Location Info key relative to the parent', () {
    f.run('''
      ChoreAddAttachmentKey("attach", "Hero", 0.5, "Other", "")
      ChoreAddAttachmentKey("attach", "Hero", 1, nil, "", 1, true)
      ChoreAddAttachmentKey("attach", "Other", 1, nil, "")
    ''');
    final r = f.session.slice.chore('attach.chore')!.resources[0];
    final c = r.controls['Scene: Location Info']!;
    expect(c.flags, 0x5480000);
    expect(c.type, 'LocationInfo');
    final keys = c.values.keys;
    expect([for (final k in keys) (k.time, k.tangent)], [(0.5, 1), (1.0, 2)]);
    final a = LocationInfo.parse(keys[0].value)!;
    expect(a.agent, 'Other');
    expect(a.translation, [1, 2, 3]); // Hero at (1, 2, 3), Other at 0
    final b = LocationInfo.parse(keys[1].value)!;
    expect(b.attached, isFalse);
    expect(b.node, LocationInfo.rootNode);
  });

  test('event logs: the session name; flush and upload do nothing', () {
    f.run('''
      rec(GetSessionEventLogName("session"))
      ForceEventLogFlushPage("x"); rec(ProcessLogsForUpload(false))
    ''');
    expect(f.out, ['session_${f.session.time()}', 'false']);
  });

  test('AgentRemovePropertyKeyValues drops setB\'s keys that setA has', () {
    f.run('''
      AgentSetProperty("Hero", "Speed", 5)
      AgentRemovePropertyKeyValues("Hero", "module_x.prop", "Speed")
      rec(AgentGetProperty("Hero", "Speed"))
      AgentRemovePropertyKeyValues("Hero", "module_x.prop", "Speed", "x")
      rec(AgentGetProperty("Hero", "Speed"))
    ''');
    expect(f.out, ['5', '2.5']);
  });

  test(
    'ContainerRemoveElement: per-type RemoveElement, Map keys, set flag',
    () {
      final lua = f.session.lua;
      final values = {
        'arr': ('DCArray<String>', <Object?>['a', 'b', 'c']),
        'list': ('List<String>', <Object?>['x', 'y']),
        'set': ('Set<String>', <Object?>['b', 'd']),
        'map': (
          'Map<String,int,less<String>>',
          <String, Object?>{
            r'$map': <Object?>[
              <Object?>['one', 1],
              <Object?>['two', 2],
            ],
          },
        ),
      };
      for (final MapEntry(:key, value: (t, v)) in values.entries) {
        lua.vm.globals.set(key, lua.objects.pushTyped(t, v));
      }
      f.run('''
      ContainerRemoveElement(arr, 9); ContainerRemoveElement(arr, "zero")
      ContainerRemoveElement(list, 5); ContainerRemoveElement(list, -1)
      ContainerRemoveElement(set, 2); ContainerRemoveElement(set, 1)
      ContainerRemoveElement(map, "ONE"); ContainerRemoveElement(map, "two", "module_x")
    ''');
      expect(values['arr']!.$2, ['b']);
      expect(values['list']!.$2, ['y']);
      expect(values['set']!.$2, ['b']);
      expect(((values['map']!.$2 as Map)[r'$map'] as List).map((e) => e[0]), [
        'one',
      ]);
      expect(
        f.session.runtime.props.resource('module_x.prop')!.flags & 0x100,
        0x100,
      );
    },
  );

  // The player's real-time clock reads the session itself: construction must
  // not call time() (the session id is taken on first use).
  test('constructing a session does not read its clock', () {
    final fx = SliceFixture();
    fx.json('manifest.json', {'agents': <Object?>[]});
    var ready = false;
    expect(
      () => GameSession(
        fx.path,
        time: () =>
            ready ? fixedTimeSeed : throw StateError('clock read too early'),
      ),
      returnsNormally,
    );
    ready = true;
    fx.close();
  });

  // lua-runtime.md "The all-zero state": the exe's time() is never 0.
  test('time(): a timeSeed plus the clock, else the wall clock; seed 0 and '
      'two time sources are refused', () {
    final fx = SliceFixture();
    fx.json('manifest.json', {'agents': <Object?>[]});
    addTearDown(fx.close);
    final fixed = GameSession(fx.path, timeSeed: 1234)..clock = 61.5;
    expect(fixed.time(), 1295);
    final before = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final live = GameSession(fx.path).time();
    final after = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    expect(live, inInclusiveRange(before, after));
    expect(GameSession(fx.path, time: () => 7).time(), 7);
    expect(
      () => GameSession(fx.path, timeSeed: 0),
      throwsA(isA<AssertionError>()),
    );
    expect(
      () => GameSession(fx.path, time: () => 7, timeSeed: 7),
      throwsA(isA<AssertionError>()),
    );
  });
}
