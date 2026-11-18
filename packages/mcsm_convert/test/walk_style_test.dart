import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

import 'support/walk_fixtures.dart';

void main() {
  styleGuideTests();

  // forestStage's crowd chores key "Style Guide" = GENERICJESSE on the
  // announcer; the Style component then plays that guide's idle chores on
  // it with default/Default/DEFAULT remapped (see formats/telltale/
  // engine-api/walking.md "Style idles").
  styledAgentTest(
    'a style guide\'s idle chores play on the agent it is set on',
    'GENERICJESSE.style',
    MetaObject(
      'StyleGuide',
      fields: {
        'mIdle': MetaObject(
          'AnimOrChore',
          fields: {
            'mhAnim': const MetaHandle(0),
            'mhChore': h('idle_angry.chore'),
          },
        ),
      },
    ),
  );
  // S2's guide is `<guide>-IDLES.prop`: an embedded set per mood, which
  // the style system starts without a chore naming it (the colossus's
  // moods in Ep202's BeaconTownDamaged).
  styledAgentTest(
    'an S2 guide\'s mood idles play on the agent it is set on',
    'GENERICJESSE-IDLES.prop',
    ps([], {
      'AngryA': (
        'PropertySet',
        ps([], {
          'Style Idle- Mood Idle': (
            'AnimOrChore',
            MetaObject(
              'AnimOrChore',
              fields: {
                'mhAnim': const MetaHandle(0),
                'mhChore': h('idle_angry.chore'),
              },
            ),
          ),
        }),
      ),
    }),
  );
}

void styledAgentTest(String name, String guideFile, Object guide) {
  test(name, () {
    MetaObject guideTrack(String guide) => MetaObject(
      'KeyframedValue<String>',
      fields: {
        'Baseclass_AnimatedValueInterface<T>': MetaObject(
          'AnimatedValueInterface<String>',
          fields: {
            'Baseclass_AnimationValueInterfaceBase': MetaObject(
              'AnimationValueInterfaceBase',
              fields: {'mName': MetaSymbol(crc64OfName('Style Guide'))},
            ),
          },
        ),
        'mSamples': [
          MetaObject(
            'KeyframedValue<String>::Sample',
            fields: {'mValue': guide},
          ),
        ],
      },
    );
    final styled = MetaObject(
      'ChoreResource',
      fields: {
        'mhObject': MetaHandleBase(0, crc64OfName('Animation')),
        'mbEmbedded': false,
        'mControlAnimation': MetaObject(
          'Animation',
          fields: {
            'mValues': [guideTrack('GENERICJESSE')],
          },
        ),
      },
    );
    final g = SliceWalk(
      MemSource(
        world(
          more: [
            agent('AnnouncerB', ps(['skM1_announcerB.prop'], {})),
          ],
          files: {
            'a.dlog': dlog(['root.chore']),
            // Ghost isn't in the scene: no Style component, no idles (and
            // no gaps for them).
            'root.chore': rawChore(
              [styled],
              [
                ('AnnouncerB', [0]),
                ('Ghost', [0]),
              ],
            ),
            'skM1_announcerB.prop': character('skM1_announcerB.skl', [
              'an.d3dmesh',
            ]),
            guideFile: guide,
            'idle_angry.chore': chore(
              agents: [
                ('default', [0]),
                ('Default', [1]),
              ],
              resources: [('moodAngryA.anm', null), ('handsUp.anm', null)],
            ),
          },
        ),
        extraNames: [
          ...skls,
          'skM1_announcerB.skl',
          'an.d3dmesh',
          'moodAngryA.anm',
          'handsUp.anm',
        ],
      ),
    ).walk('a.scene');
    expect(
      {
        for (final b in g.animations)
          if (b.agent == 'AnnouncerB') (b.animation, b.skeleton),
      },
      {
        ('moodAngryA.anm', 'skM1_announcerB.skl'),
        ('handsUp.anm', 'skM1_announcerB.skl'),
      },
    );
    expect(g.gaps, isEmpty);
    expect(g.unresolved.where((u) => u.kind == 'agent'), isEmpty);
  });
}

/// Style guides: "Style Guide"…"Style Guide5" values in
/// chore tracks and property sets name `<value>.style`.
void styleGuideTests() {
  MetaObject track(String key, List<String> values) => MetaObject(
    'KeyframedValue<String>',
    fields: {
      'Baseclass_AnimatedValueInterface<T>': MetaObject(
        'AnimatedValueInterface<String>',
        fields: {
          'Baseclass_AnimationValueInterfaceBase': MetaObject(
            'AnimationValueInterfaceBase',
            fields: {'mName': MetaSymbol(crc64OfName(key)), 'mFlags': 0},
          ),
        },
      ),
      'mSamples': [
        for (final v in values)
          MetaObject('KeyframedValue<String>::Sample', fields: {'mValue': v}),
      ],
    },
  );

  test('style guide names from chore tracks and props', () {
    final root = MetaObject(
      'Chore',
      extra: {
        'values': [
          track('Style Guide', ['REUBEN']),
          track('Style Guide2', ['REUBEN-BODY', '']),
          track('Style Idle', ['DisgustA']),
        ],
        'props': ps([], {'Style Guide3': ('String', 'JESSE')}),
      },
    );
    expect(styleGuideNames(root), {'REUBEN', 'REUBEN-BODY', 'JESSE'});
  });

  test('chore texture swaps name their textures (kind 0x16 strings)', () {
    MetaObject value(int kind, String type, List<Object?> samples) =>
        MetaObject(
          'KeyframedValue<$type>',
          fields: {
            'Baseclass_AnimatedValueInterface<T>': MetaObject(
              'AnimatedValueInterface<$type>',
              fields: {
                'Baseclass_AnimationValueInterfaceBase': MetaObject(
                  'AnimationValueInterfaceBase',
                  fields: {'mFlags': kind << 24 | 0x100000},
                ),
              },
            ),
            'mSamples': samples,
          },
        );
    MetaObject smp(Object? v) =>
        MetaObject('KeyframedValue<String>::Sample', fields: {'mValue': v});
    final root = MetaObject(
      'Chore',
      extra: {
        'values': [
          value(0x16, 'String', [
            smp('obj_screenBadlandsTown_blank.d3dtx'),
            smp('obj_screenBadlandsTown_transition.d3dtx'),
          ]),
          // Another String kind is not a texture name.
          value(0x05, 'String', [smp('not_a_texture')]),
        ],
      },
    );
    expect(choreTextureNames(root), {
      'obj_screenBadlandsTown_blank.d3dtx',
      'obj_screenBadlandsTown_transition.d3dtx',
    });
  });
}
