// S2's style guides through the agent map: an agent the map lists takes its
// idles from its own entry's guides whatever guide a key names. Ep203's
// Inmate3 (agent map MINECRAFTGMTALL), keyed MINECRAFTGM by the maze's
// cs_Enter_1, plays MINECRAFTGMTALL's FearA in Minecraft2.exe [ORACLE2 ep203
// Prison Maze - Return].
import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'support/session_fixture.dart';

Map<String, Object?> _key(String k, String t, Object? v) => {
  'key': {r'$sym': hex64(symbolOfLua(k))},
  'type': t,
  'value': v,
};

/// `<guide>-IDLES.prop` with one mood, Sad, playing [idle].
Map<String, Object?> _guide(String idle) => {
  'root': {
    'flags': 0,
    'parents': <Object?>[],
    'props': [
      _key('Sad', 'PropertySet', {
        'flags': 8388608,
        'parents': <Object?>[],
        'props': [
          _key('Style Idle- Mood Idle', 'AnimOrChore', {
            r'$type': 'AnimOrChore',
            'mhAnim': {r'$handle': '0000000000000000'},
            'mhChore': {r'$handle': hex64(symbolOfLua(idle)), 'file': idle},
          }),
          _key('Style Idle- Transition Kind', 'int32', 1),
          _key('Style Idle- Transition Time Override', 'float', -1.0),
        ],
      }),
    ],
  },
};

void _slice(SliceFixture fx) {
  fx.json('json/prop/module_style.prop.json', {
    'root': {
      'flags': 0,
      'parents': <Object?>[],
      'props': [
        for (final k in ['Style Guide', 'Style Idle']) _key(k, 'String', ''),
        _key('Style Idles On', 'bool', false),
      ],
    },
  });
  fx.json('json/prop/GM-IDLES.prop.json', _guide('idle_gm_sad.chore'));
  fx.json('json/prop/GMTALL-IDLES.prop.json', _guide('idle_tall_sad.chore'));
  fx.json('json/amap/_agents.amap.json', {
    'root': {
      'maAgents': {
        r'$map': [
          for (final (name, guide) in [
            ('Pig', 'GMTALL'),
            ('Cow', 'NOSUCHGUIDE'),
          ])
            [
              name,
              {
                'mzName': name,
                'mzActor': name.toUpperCase(),
                'mazStyleIdles': [
                  '$guide-BODY-IDLES.prop',
                  '$guide-IDLES.prop',
                ],
              },
            ],
        ],
      },
    },
  });
  for (final idle in ['idle_gm_sad.chore', 'idle_tall_sad.chore']) {
    fx.chore(
      idle,
      chore(
        idle,
        1,
        [
          resource(
            resName: '7777777777777777',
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
  }
  for (final agent in ['Pig', 'Cow']) {
    fx.chore(
      'mood_$agent.chore',
      chore(
        'mood_$agent.chore',
        0.5,
        [
          resource(
            resName: '8888888888888888',
            agentResource: true,
            flags: 0x8,
            values: [
              kv('String', 'Style Guide', [
                sample(0, 'GM', 1),
              ], flags: 0x05081000),
              kv('String', 'Style Idle', [
                sample(0, 'Sad', 1),
              ], flags: 0x05081000),
            ],
          ),
        ],
        [
          (agent, [0]),
        ],
      ),
    );
  }
}

void main() {
  late SessionFixture f;
  setUp(() {
    f = SessionFixture(season: 's2', prepare: _slice);
    f.run(
      'StyleIdleUsePersistentBehavior(); '
      'AgentCreate("Pig", "module_style.prop"); '
      'AgentCreate("Cow", "module_style.prop")',
    );
  });
  tearDown(() => f.close());

  List<String> idles() => [
    for (final i in f.session.runtime.engine.playing)
      if (i.data.name.startsWith('idle_')) i.data.name,
  ];

  test('a keyed guide outside the agent map entry plays the entry\'s', () {
    f.run('ChorePlay("mood_Pig.chore")');
    f.tick(2);
    expect(idles(), ['idle_tall_sad.chore']);
  });

  test('an entry whose guide the slice lacks keeps the keyed guide', () {
    f.run('ChorePlay("mood_Cow.chore")');
    f.tick(2);
    expect(idles(), ['idle_gm_sad.chore']);
  });
}
