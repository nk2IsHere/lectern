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
  /// [prepare] adds files to the slice before the session opens it;
  /// [season] names the slice's season (none: S1's).
  SessionFixture({
    String? season,
    bool openA = true,
    bool preload = false,
    UserStore? store,
    int Function()? time,
    void Function(SliceFixture)? prepare,
  }) {
    fx.json('manifest.json', {
      'season': ?season,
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
        // A UI-style agent with its scene Location Info (unattached), as
        // ui_dialog_parent: AgentRestore(…, 1) writes it.
        {
          'name': 'Panel',
          'kind': 'other',
          'skeleton': null,
          'translation': [0.0, 0.0, 0.0],
          'keys': {'Scene: Location Info': _panelLocation},
          'localKeys': {
            ..._key('Scene: Location Info', 'LocationInfo', _panelLocation),
          },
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
          'parents': ['module_walk_animator.prop'],
          'keys': {
            for (final k in ['Walk Animation - Idle', 'Walk Animation - Eyes'])
              k: {
                r'$type': 'AnimOrChore',
                'mhAnim': {r'$handle': '0000000000000000'},
                'mhChore': {
                  r'$handle': 'aaaa000000000001',
                  'file': 'walker_idle.chore',
                },
              },
          },
          'localKeys': {
            // Typed slices read localKeys, not keys (fillAgentSet).
            for (final k in ['Walk Animation - Idle', 'Walk Animation - Eyes'])
              ..._key(k, 'AnimOrChore', {
                r'$type': 'AnimOrChore',
                'mhAnim': {r'$handle': '0000000000000000'},
                'mhChore': {
                  r'$handle': 'aaaa000000000001',
                  'file': 'walker_idle.chore',
                },
              }),
            ..._key('Idle Force Start', 'float', -1.0),
            ..._key('Idle Scale Range', 'TRange<float>', {
              'min': 0.85,
              'max': 1.15,
            }),
          },
        },
        {'name': 'cam1', 'kind': 'camera', 'skeleton': null},
        {'name': 'cam2', 'kind': 'camera', 'skeleton': null},
        // Not skeletal, with a WalkAnimator (the burning tree's fire, a
        // torch light): its idle plays too.
        {
          'name': 'Torch',
          'kind': 'mesh',
          'skeleton': null,
          'parents': ['module_walk_animator.prop'],
          'localKeys': {
            ..._key('Walk Animation - Idle', 'AnimOrChore', {
              r'$type': 'AnimOrChore',
              'mhAnim': {r'$handle': '0000000000000000'},
              'mhChore': {
                r'$handle': 'aaaa000000000001',
                'file': 'walker_idle.chore',
              },
            }),
          },
        },
        // Idle keys but no WalkAnimator: nothing plays them.
        {
          'name': 'Statue',
          'kind': 'character',
          'skeleton': null,
          'localKeys': {
            ..._key('Walk Animation - Idle', 'AnimOrChore', {
              r'$type': 'AnimOrChore',
              'mhAnim': {r'$handle': '0000000000000000'},
              'mhChore': {
                r'$handle': 'aaaa000000000001',
                'file': 'walker_idle.chore',
              },
            }),
          },
        },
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
        // A skeletal agent with a WalkAnimator (module_walk_animator).
        {
          'name': 'Runner',
          'kind': 'character',
          'skeleton': 'skM1_jesse.skl',
          'parents': ['module_walk_animator.prop'],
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
          'meshes': [
            {'mesh': 'ui_label.d3dmesh', 'visible': true},
          ],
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
    // The WalkAnimator module: a forward clip (run.anm, root velocity 2 m/s
    // along z), its fades and limits, the LookHere node.
    final runClip = {
      r'$type': 'AnimOrChore',
      'mhAnim': {r'$handle': hex64(symbolOfLua('run.anm')), 'file': 'run.anm'},
      'mhChore': {r'$handle': '0000000000000000'},
    };
    fx.json('json/prop/module_walk_animator.prop.json', {
      'root': {
        'flags': 0,
        'parents': [],
        'props': [
          for (final (k, t, v) in <(String, String, Object?)>[
            ('Walk Animation - Forward', 'AnimOrChore', runClip),
            (
              'Player - Run Anim',
              'AnimOrChore',
              {
                r'$type': 'AnimOrChore',
                'mhAnim': {r'$handle': '0000000000000000'},
                'mhChore': {r'$handle': '0000000000000000'},
              },
            ),
            ('Walk Animation - Fade In Time', 'float', 0.1),
            ('Walk Animation - Fade Out Time', 'float', 0.1),
            ('Walk Animator - Max Walk Speed', 'float', 10.0),
            ('Walk Animator - Enabled', 'bool', true),
            ('Walk Animation - Blend Animations', 'bool', true),
            ('Walk Speed Scale', 'float', 1.0),
            ('Turn Dampen', 'float', 12.5),
            ('Use Forward Scale Min Clamp', 'bool', false),
            ('Forward Scale Min Clamp', 'float', 1.0),
            ('Look-at Target Node Name', 'String', 'LookHere'),
            ('Look-at Target Node Position', 'Vector3', [0.0, 1.5, 0.0]),
          ])
            {
              'key': {r'$sym': hex64(symbolOfLua(k))},
              'type': t,
              'value': v,
            },
        ],
      },
    });
    fx.clip(
      'run',
      length: 1,
      sidecar: {
        'source': 'run',
        'length': 1.0,
        'values': [
          {
            'name': 'relativeNode',
            'kind': 'mover',
            'type': 'KeyframedValue<Transform>',
            'flags': 0x04000000,
            'value': kv('Transform', 'relativeNode', [
              sample(0, {
                'mRot': [0.0, 0.0, 0.0, 1.0],
                'mTrans': [0.0, 0.0, 2.0],
              }, 1),
            ], flags: 0x04000000),
          },
        ],
      },
    );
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
      preload: preload,
      store: store,
      time: time,
      // Unset: a tool's fixed time() seed, so tests are repeatable.
      timeSeed: time == null ? fixedTimeSeed : null,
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

const _panelLocation = {
  r'$type': 'LocationInfo',
  'mAttachmentAgent': '',
  'mAttachmentNode': {r'$sym': '0000000000000000'},
  'mInitialLocalTransform': {
    r'$type': 'Transform',
    'mRot': [0.0, 0.0, 0.0, 1.0],
    'mTrans': [0.0, 0.0, 0.0],
  },
};
