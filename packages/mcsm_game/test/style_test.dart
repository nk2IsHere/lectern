import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'support/session_fixture.dart';

Map<String, Object?> _key(String k, String t, Object? v) => {
  'key': {r'$sym': hex64(symbolOfLua(k))},
  'type': t,
  'value': v,
};

Map<String, Object?> _class(String name, String idle) => {
  'mName': name,
  'mInstantChange': false,
  'mDefaultPaletteGroupID': 1,
  'mAlternateNames': <Object?>[],
  r'$extra': {
    'groups': [
      {
        'Baseclass_UID::Owner': {'miUniqueID': 1},
        'mName': 'Default',
        'mIdle': {
          r'$type': 'AnimOrChore',
          'mhAnim': {r'$handle': '0000000000000000'},
          'mhChore': {r'$handle': hex64(symbolOfLua(idle)), 'file': idle},
        },
        'mIdleTransitionTimeOverride': -1.0,
      },
    ],
  },
};

/// module_style.prop, the guide TEST (Sad → idle_sad, Happy → idle_happy),
/// and mood chores writing Pig's "Style Guide"/"Style Idle" (flags
/// 0x05081000: persistent kind 5 + style 0x1000).
void _styleSlice(SliceFixture fx) {
  fx.json('json/prop/module_style.prop.json', {
    'root': {
      'flags': 0,
      'parents': <Object?>[],
      'props': [
        for (final k in [
          'Style Guide',
          'Style Idle',
          'Style Guide2',
          'Style Idle2',
        ])
          _key(k, 'String', ''),
        _key('Style Idles On', 'bool', false),
      ],
    },
  });
  fx.json('json/style/TEST.style.json', {
    'root': {
      r'$extra': {
        'classes': [
          _class('Sad', 'idle_sad.chore'),
          _class('Happy', 'idle_happy.chore'),
        ],
      },
    },
  });
  for (final idle in ['idle_sad.chore', 'idle_happy.chore']) {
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
  for (final (name, mood) in [
    ('mood.chore', 'Sad'),
    ('mood2.chore', 'Happy'),
  ]) {
    fx.chore(
      name,
      chore(
        name,
        0.5,
        [
          resource(
            resName: '8888888888888888',
            agentResource: true,
            flags: 0x8,
            values: [
              kv('String', 'Style Guide', [
                sample(0, 'TEST', 1),
              ], flags: 0x05081000),
              kv('String', 'Style Idle', [
                sample(0, mood, 1),
              ], flags: 0x05081000),
            ],
          ),
        ],
        [
          ('Pig', [0]),
        ],
      ),
    );
  }
  // A cutscene whose style values sit only in a nested chore, as the mine's
  // master cuts (`(9-10) env_wildernessMine_cs_bridgeEscape_8.chore` nests
  // the original) and `env_wildernessMine_cs_bridgeEscape_26.chore` (its
  // moods are in the nested `env_wildernessMine_bridgeEscapeFalling2.chore`).
  fx.chore(
    'outer.chore',
    chore(
      'outer.chore',
      0.5,
      [
        resource(
          resName: hex64(symbolOfLua('mood.chore')),
          file: 'mood.chore',
          typeCrc: '72b05ee52ab65857',
          resLength: 0.5,
          values: [
            kv('float', 'Time', [sample(0, 0.0), sample(0.5, 1.0)]),
          ],
        ),
      ],
      [
        ('Pig', [0]),
      ],
    ),
  );
}

/// The Style component (REPORT-style): a chore's style values turn the
/// idles on and pick the guide's idle; its end turns them off; the next
/// style chore replays the persisted values.
void main() {
  late SessionFixture f;
  setUp(() {
    f = SessionFixture(prepare: _styleSlice);
    f.run(
      'StyleIdleUsePersistentBehavior(); AgentCreate("Pig", "module_style.prop")',
    );
  });
  tearDown(() => f.close());

  List<(String, int, bool)> idles() => [
    for (final i in f.session.runtime.engine.playing)
      if (i.data.name.startsWith('idle_'))
        (i.data.name, i.controller.priority, i.controller.looping),
  ];

  test('a style chore turns the idles on: the guide\'s idle loops at -600', () {
    f.run('ChorePlay("mood.chore")');
    f.tick(2);
    expect(idles(), [('idle_sad.chore', -600, true)]);
  });

  test('style values inside a nested chore register with the playing chore '
      '(the nested mixers enter the agent instance\'s mixers, 0x7e09a5–0x7e09b6, '
      'whose 0x1000 AddAnimation reads, 0x95fef1–0x95ff81): the mine '
      'cutscenes\' moods', () {
    f.run('ChorePlay("outer.chore")');
    f.tick(2);
    expect(idles(), [('idle_sad.chore', -600, true)]);
    // The playing (outer) chore owns the idle: its end turns the idles off.
    f.tick(30);
    expect(idles(), isEmpty);
  });

  test(
    'its end turns them off; the next style chore replays the persisted idle',
    () {
      f.run('ChorePlay("mood.chore")');
      f.tick(30);
      expect(idles(), isEmpty);
      f.run('ChorePlay("mood.chore")');
      f.tick(2);
      expect(idles(), [('idle_sad.chore', -600, true)]);
    },
  );

  test(
    'a new class crossfades: the old idle goes after the 0.2 s transition',
    () {
      f.run('ChorePlay("mood.chore")');
      f.tick(2);
      f.run('ChorePlay("mood2.chore")');
      f.tick(2);
      expect(
        idles().map((i) => i.$1),
        containsAll(['idle_sad.chore', 'idle_happy.chore']),
      );
      f.tick(10);
      expect(idles().map((i) => i.$1), ['idle_happy.chore']);
    },
  );

  test(
    'a crossfade starts the new idle at the old one\'s time, one over it, '
    'and drops it back to -600 when the fade ends (exe: Gabriel SurpriseA '
    '0.768 -> WorryA 0.768 at -599, then -600)',
    () {
      f.run('ChorePlay("mood.chore")');
      f.tick(5);
      double timeOf(String n) => f.session.runtime.engine.playing
          .singleWhere((i) => i.data.name == n)
          .controller
          .time;
      final sad = timeOf('idle_sad.chore');
      expect(sad, greaterThan(0.05));
      f.run('ChorePlay("mood2.chore")');
      f.tick(1);
      expect(
        timeOf('idle_happy.chore'),
        closeTo(timeOf('idle_sad.chore'), 0.04),
      );
      expect(idles(), contains(('idle_happy.chore', -599, true)));
      f.tick(8);
      expect(idles(), [('idle_happy.chore', -600, true)]);
    },
  );

  test('idles going off mid-crossfade stop the whole slot: the idle being '
      'faded out goes too (Jesse kept HappyA after use_reuben)', () {
    f.run('ChorePlay("mood.chore")');
    f.tick(10);
    // Happy crossfades in over 0.2 s; mood.chore (the owner) ends at 0.5 s,
    // inside the fade, and turns the idles off.
    f.run('ChorePlay("mood2.chore")');
    f.tick(2);
    expect(
      idles().map((i) => i.$1),
      containsAll(['idle_sad.chore', 'idle_happy.chore']),
    );
    f.tick(30);
    expect(idles(), isEmpty);
  });

  test(
    'a destroyed agent\'s idles stop; re-created, it plays one idle per slot',
    () {
      f.run('ChorePlay("mood.chore")');
      f.tick(2);
      f.run('AgentDestroy("Pig")');
      f.tick(2);
      expect(idles(), isEmpty);
      f.run('AgentCreate("Pig", "module_style.prop"); ChorePlay("mood.chore")');
      f.tick(2);
      expect(idles(), [('idle_sad.chore', -600, true)]);
    },
  );
}
