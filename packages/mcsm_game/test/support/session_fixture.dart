// A GameSession over a synthetic slice: scenes `a.scene` (Hero, Other with a
// Selectable box, two cameras, a hidden prop) and `b.scene` (Widget), chores
// `long.chore` (Hero, 10 s) and `short.chore` (Hero, 0.1 s), the `.prop`s
// `module_x` and `module_selectable`; globals
// `rec(...)` (records its arguments' text in [out]) and `PHASE()`.
import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart';

Map<String, Object?> _key(String name, String type, Object? value) => {
  hex64(symbolOfLua(name)): {'type': type, 'value': value},
};

class SessionFixture {
  /// [prepare] adds files to the slice before the session opens it.
  SessionFixture({bool openA = true, void Function(SliceFixture)? prepare}) {
    fx.json('manifest.json', {
      'scene': 'a.scene',
      'scenes': [
        {'name': 'a.scene', 'renderPriority': 0},
        {'name': 'b.scene', 'renderPriority': -5},
        {'name': 'ui_test.scene', 'renderPriority': 50},
      ],
      'agents': [
        {'name': 'a.scene', 'kind': 'scene', 'skeleton': null},
        {
          'name': 'Hero',
          'kind': 'other',
          'skeleton': null,
          'translation': [1.0, 2.0, 3.0],
          'parents': ['module_x.prop'],
          'localKeys': {
            ..._key('Game Selectable', 'bool', false),
            ..._key('Count', 'int32', 1),
          },
        },
        {
          'name': 'Other',
          'kind': 'other',
          'skeleton': null,
          'parents': ['module_selectable.prop'],
        },
        {
          'name': 'Lamp',
          'kind': 'other',
          'skeleton': null,
          'startVisible': false,
          'attachAgent': 'Hero',
        },
        {
          'name': 'Walker',
          'kind': 'character',
          'skeleton': null,
          'keys': {
            'Walk Animation - Idle': {
              r'$type': 'AnimOrChore',
              'mhAnim': {r'$handle': '0000000000000000'},
              'mhChore': {
                r'$handle': 'aaaa000000000001',
                'file': 'walker_idle.chore',
              },
            },
          },
        },
        {'name': 'cam1', 'kind': 'camera', 'skeleton': null},
        {'name': 'cam2', 'kind': 'camera', 'skeleton': null},
        {
          'name': 'b.scene',
          'kind': 'scene',
          'skeleton': null,
          'scene': 'b.scene',
        },
        {
          'name': 'Widget',
          'kind': 'other',
          'skeleton': null,
          'scene': 'b.scene',
        },
        // A UI scene: its camera and a selectable text agent.
        {
          'name': 'ui_test.scene',
          'kind': 'scene',
          'skeleton': null,
          'scene': 'ui_test.scene',
        },
        {
          'name': 'ui_cam',
          'kind': 'camera',
          'skeleton': null,
          'scene': 'ui_test.scene',
          'localKeys': {..._key('Camera Push', 'bool', true)},
        },
        {
          'name': 'ui_label',
          'kind': 'other',
          'skeleton': null,
          'scene': 'ui_test.scene',
          'parents': ['module_selectable.prop'],
        },
      ],
    });
    fx.json('json/prop/module_x.prop.json', {
      'root': {
        'flags': 0,
        'parents': [],
        'props': [
          {
            'key': {r'$sym': hex64(symbolOfLua('Speed'))},
            'type': 'float',
            'value': 2.5,
          },
        ],
      },
    });
    // The Selectable module: a ±0.5 box, selectable.
    fx.json('json/prop/module_selectable.prop.json', {
      'root': {
        'flags': 0,
        'parents': [],
        'props': [
          for (final (k, t, v) in [
            ('Game Selectable', 'bool', true),
            ('Extents Min', 'Vector3', [-0.5, -0.5, -0.5]),
            ('Extents Max', 'Vector3', [0.5, 0.5, 0.5]),
          ])
            {
              'key': {r'$sym': hex64(symbolOfLua(k))},
              'type': t,
              'value': v,
            },
        ],
      },
    });
    fx.chore(
      'walker_idle.chore',
      chore(
        'walker_idle.chore',
        2,
        [
          resource(
            resName: '4444444444444444',
            agentResource: true,
            flags: 0x8,
            values: [
              kv('float', 'Speed', [sample(0, 1.0, 1)]),
            ],
          ),
        ],
        [
          ('default', [0]),
        ],
      ),
    );
    for (final (name, len) in [('long.chore', 10.0), ('short.chore', 0.1)]) {
      fx.chore(
        name,
        chore(
          name,
          len,
          [
            resource(
              resName: '3333333333333333',
              agentResource: true,
              flags: 0x8,
              priority: 100,
              values: [
                kv('float', 'Speed', [sample(0, 2.5, 1)]),
              ],
            ),
          ],
          [
            ('Hero', [0]),
          ],
        ),
      );
    }
    prepare?.call(fx);
    session = GameSession(
      fx.path,
      log: log.add,
      onNewLua: (lua) {
        lua.vm.globals
          ..set(
            'rec',
            LuaNative((L) {
              final n = L.getTop();
              out.add(
                [
                  for (var i = 1; i <= n; i++) L.toLString(i) ?? 'nil',
                ].join(' '),
              );
              return 0;
            }, 'rec'),
          )
          ..set(
            'PHASE',
            LuaNative((L) {
              L.push(session.phase);
              return 1;
            }, 'PHASE'),
          );
      },
    );
    if (openA) {
      session.runMain('function a() end SceneOpen("a")');
      session.tick();
    }
  }

  final fx = SliceFixture();
  late final GameSession session;
  final out = <String>[];

  /// The session's dev log (ScriptErrors).
  final log = <String>[];

  void run(String src) => session.runMain(src);
  void tick([int n = 1]) {
    for (var i = 0; i < n; i++) {
      session.tick();
    }
  }

  void close() => fx.close();
}
