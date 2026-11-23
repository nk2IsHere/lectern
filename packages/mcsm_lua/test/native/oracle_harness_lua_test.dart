import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:prismarine_lua_native/prismarine_lua_native.dart';
import 'package:test/test.dart';

/// The exe harness's helper library (tools/oracle/harness/native/src/harness.lua)
/// in our model of the exe's Lua (gameApp profile: float32 numbers, the
/// non-raising `error`, the empty `debug.traceback`), with the engine bindings
/// it calls stubbed in Lua. The DLL loads the same text into GameApp.exe.
void main() {
  Uint8List text(String s) => Uint8List.fromList(utf8.encode(s));
  final source = File(
    '../../tools/oracle/harness/native/src/harness.lua',
  ).readAsStringSync();

  late LuaVm vm;
  late LuaTable h;

  dynamic json(Object? v) => jsonDecode(v as String);
  dynamic callH(String name, List<Object?> args) =>
      json(vm.call(h.get(name), args).single);

  setUp(() {
    vm = LuaVm(
      config: LuaProfile.gameApp,
      compiler: const NativeLuaCompiler(mode: LuaNumberMode.float32),
    );
    // Stub bindings and a GameDialog-like file with locals captured as upvalues.
    vm.call(
      vm.load(
        text(r'''
local scenes = { "adv_test.scene", "ui_dialog.scene" }
function SceneGetActiveSceneNames() return scenes end
function SetScenes(t) scenes = t end
local mMappedChoices = { { ["Choice Display Text"] = "Yes", ["Choice ID"] = 6 }, nil, { ["First Line"] = "No way" } }
local mDefaultChoice = mMappedChoices[3]
local mChoiceIndex = 2
function Dialog_ActivateChoice(i) return mMappedChoices[i], mChoiceIndex end
function Dialog_ActivateDefaultChoice() return mDefaultChoice end
'''),
        '=stubs',
      ),
      const [],
    );
    h =
        vm.call(vm.load(text(source), '=mcsm.harness'), const []).single
            as LuaTable;
  });

  test(
    'run: values as JSON (float32 exact, integers, strings, nested tables)',
    () {
      final r = callH('run', [
        'return 1, 0.1, "a\\"b\\n", {x = 1, y = {2, 3}}, nil, true, {}',
      ]);
      expect(r['ok'], isTrue);
      final v = r['result'] as List;
      expect(v[0], 1);
      // 0.1 as float32 is 0.100000001 (9 significant digits round-trip a float32).
      expect(v[1], closeTo(0.100000001, 1e-12));
      expect(v[2], 'a"b\n');
      expect(v[3], {
        'x': 1,
        'y': [2, 3],
      });
      expect(v[4], isNull);
      expect(v[5], isTrue);
      expect(v[6], isEmpty);
    },
  );

  test(
    'run: compile and runtime errors come back as messages with a location',
    () {
      final c = callH('run', ['return =']);
      expect(c['ok'], isFalse);
      expect(c['error'], contains('harness'));
      final e = callH('run', ['local t = nil; return t.x']);
      expect(e['ok'], isFalse);
      expect(e['error'], contains('attempt to index'));
      expect(
        e['error'],
        contains('['),
        reason: 'frames listed although debug.traceback returns ""',
      );
    },
  );

  test('run: chunks see H and the globals', () {
    expect(
      callH('run', [
        'return H ~= nil, type(SceneGetActiveSceneNames)',
      ])['result'],
      [true, 'function'],
    );
  });

  test('truthy: expression or chunk', () {
    expect(callH('truthy', ['1 + 1 == 2'])['result'], isTrue);
    expect(callH('truthy', ['false'])['result'], isNull);
    expect(callH('truthy', ['local x = 3 return x'])['result'], 3);
  });

  test('call: JSON arguments, cycles and NaN/inf', () {
    expect(
      callH('call', ['get', '["SceneGetActiveSceneNames"]'])['result'],
      r'$function',
    );
    expect(callH('call', ['run', '[]'])['ok'], isFalse);
    final r = callH('run', ['local t = {}; t.self = t; return t, 0/0, 1/0']);
    expect(r['result'][0], {'self': r'$cycle'});
    expect(r['result'][1], 'nan');
    expect(r['result'][2], 'inf');
  });

  test('decode: the JSON the DLL sends', () {
    final r = callH('run', [
      r'return H.decode([[{"a":[1,2.5,"xé"],"b":true,"c":null}]])',
    ]);
    expect(r['result'][0], {
      'a': [1, 2.5, 'xé'],
      'b': true,
    });
  });

  test(
    'choices: mapped choices with the default as "...", only while shown',
    () {
      // No dialog scene/buttons known: nothing counts as shown.
      expect(callH('call', ['choices', '[]'])['result'], isEmpty);
      final all = callH('call', ['choices', '[true]'])['result'] as List;
      expect(all.map((c) => c['index']), [1, 3]);
      expect(all[0]['text'], 'Yes');
      expect(all[1]['text'], '...');
      expect(all[1]['default'], isTrue);
    },
  );

  test('drain: scene open and close events, user events', () {
    final first = callH('call', ['drain', '[]'])['result'] as List;
    expect(first.map((e) => e['scene']).toSet(), {
      'adv_test.scene',
      'ui_dialog.scene',
    });
    expect(first.every((e) => e['initial'] == true), isTrue);
    vm.call(
      vm.load(text('SetScenes({ "ui_dialog.scene", "adv_next.scene" })'), '=t'),
      const [],
    );
    callH('run', ['H.emit({type = "probe", n = 1})']);
    final second = callH('call', ['drain', '[]'])['result'] as List;
    expect(
      second,
      containsAll([
        {'type': 'scene_open', 'scene': 'adv_next.scene'},
        {'type': 'scene_close', 'scene': 'adv_test.scene'},
        {'type': 'probe', 'n': 1},
      ]),
    );
  });
}
