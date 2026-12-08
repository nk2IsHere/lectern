import 'dart:io';
import 'dart:typed_data';

import 'package:args/command_runner.dart';
import 'package:mcsm_tool/src/slice/episode_profile.dart';
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

import 'support/asset_bytes.dart';

Uint8List b(String s) => Uint8List.fromList(s.codeUnits);

void main() {
  late Directory dir;
  late GameInstall inst;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('ep');
    inst = buildFakeInstall(
      dir.path,
      archives: {
        'project.ttarch2': {
          'Episode.prop': propBytes([], [
            ('SubProject - Resource Sets', 'DCArray<String>', ['UI']),
          ]),
        },
        'ep101.ttarch2': {
          'Minecraft101.prop': propBytes(['Episode.prop'], []),
          'a.scene': b('ep101'),
        },
        'ep102.ttarch2': {
          'Minecraft102.prop': propBytes([], []),
          'a.scene': b('ep102'),
          'b.scene': b('ep102 only'),
        },
        'ui.ttarch2': {'u.prop': b('ui')},
        'special.ttarch2': {
          'Special7.prop': propBytes([], [
            ('Episode - Number', 'int32', 101),
            ('SubProject - Resource Sets', 'DCArray<String>', ['Nope']),
          ]),
        },
        'noconfig.ttarch2': {'n.scene': b('n')},
        'male.ttarch2': {'m.wav': b('male')},
        'male101.ttarch2': {'v.wav': b('male101')},
        'malechores101.ttarch2': {'c.chore': b('malechores101')},
        'orphan.ttarch2': {'a.scene': b('orphan')},
      },
      resdescs: {
        '_resdesc_50_Project.lua': resdescSource(
          name: 'Project',
          priority: -8888,
          mode: 'constant',
          archives: ['project.ttarch2'],
        ),
        '_resdesc_50_UI.lua': resdescSource(
          name: 'UI',
          priority: 30,
          mode: 'bootable',
          archives: ['ui.ttarch2'],
        ),
        for (final (n, p) in [('101', 101), ('102', 102)])
          '_resdesc_50_Minecraft$n.lua': resdescSource(
            name: 'Minecraft$n',
            priority: p,
            mode: 'bootable',
            archives: ['ep$n.ttarch2'],
          ),
        '_resdesc_50_Special7.lua': resdescSource(
          name: 'Special7',
          priority: 109,
          mode: 'bootable',
          archives: ['special.ttarch2'],
        ),
        '_resdesc_50_NoConfig9.lua': resdescSource(
          name: 'NoConfig9',
          priority: 110,
          mode: 'bootable',
          archives: ['noconfig.ttarch2'],
        ),
        '_resdesc_50_JesseMale.lua': resdescSource(
          name: 'JesseMale',
          priority: 125,
          mode: 'localization',
          archives: ['male.ttarch2'],
        ),
        '_resdesc_50_JesseMale101.lua': resdescSource(
          name: 'JesseMale101',
          priority: 130,
          mode: 'localization',
          destination: '<Minecraft101>',
          archives: ['male101.ttarch2'],
        ),
        '_resdesc_50_JesseMaleChores101.lua': resdescSource(
          name: 'JesseMaleChores101',
          priority: 120,
          mode: 'localization',
          destination: '<Minecraft101>',
          archives: ['malechores101.ttarch2'],
        ),
      },
    );
  });
  tearDown(() => dir.deleteSync(recursive: true));

  final reg = MetaTypeRegistry.s1;

  test(
    'male Jesse: the episode, its config sets, and the sticky voice sets',
    () {
      final p = episodeProfile(
        inst,
        'Minecraft101',
        jesse: JesseVoice.male,
        registry: reg,
      );
      expect(p.enabledSets, {
        'Minecraft101',
        'UI',
        'JesseMale',
        'JesseMale101',
        'JesseMaleChores101',
      });
      expect(p.toJson(), {
        'episodeSet': 'Minecraft101',
        'jesse': 'male',
        'enabledSets': [
          'JesseMale',
          'JesseMale101',
          'JesseMaleChores101',
          'Minecraft101',
          'UI',
        ],
      });
    },
  );

  test(
    'an S2 install enables S2\'s male-Jesse sets: no JesseMaleChores<n>',
    () {
      File('${dir.path}/Minecraft2.exe').writeAsBytesSync(const [0x4D, 0x5A]);
      final s2 = GameInstall.open(dir.path, season: baseProfile('s2'));
      final p = episodeProfile(
        s2,
        'Minecraft101',
        jesse: JesseVoice.male,
        registry: reg, // the fake props are written with S1's descriptors
      );
      expect(p.enabledSets, {
        'Minecraft101',
        'UI',
        'JesseMale',
        'JesseMale101',
      });
    },
  );

  test('female Jesse is the base data: no JesseMale sets', () {
    final p = episodeProfile(
      inst,
      'Minecraft101',
      jesse: JesseVoice.female,
      registry: reg,
    );
    expect(p.enabledSets, {'Minecraft101', 'UI'});
  });

  test(
    'a profile mount loads the episode copy and no unregistered archive',
    () {
      final p = episodeProfile(
        inst,
        'Minecraft101',
        jesse: JesseVoice.male,
        registry: reg,
      );
      final v = p.mount(inst);
      final c = v.resolve('a.scene')!;
      expect(String.fromCharCodes(c.open().read(0, c.entry.size)), 'ep101');
      expect(v.resolve('b.scene'), isNull);
      expect(v.resolve('v.wav'), isNotNull);
      v.close();
    },
  );

  test('an unknown episode set is a usage error naming it', () {
    expect(
      () => episodeProfile(
        inst,
        'Minecraft109',
        jesse: JesseVoice.male,
        registry: reg,
      ),
      throwsA(
        isA<UsageException>().having(
          (e) => e.message,
          'm',
          contains('Minecraft109'),
        ),
      ),
    );
  });

  test('a config prop without resource sets gives just the episode', () {
    final p = episodeProfile(
      inst,
      'Minecraft102',
      jesse: JesseVoice.female,
      registry: reg,
    );
    expect(p.enabledSets, {'Minecraft102'});
  });

  test('an unknown set in the config list is a usage error naming it', () {
    expect(
      () => episodeProfile(
        inst,
        'Special7',
        jesse: JesseVoice.female,
        registry: reg,
      ),
      throwsA(
        isA<UsageException>().having((e) => e.message, 'm', contains('Nope')),
      ),
    );
  });

  test(
    'male Jesse needs the episode\'s voice sets; a missing one is named',
    () {
      expect(
        () => episodeProfile(
          inst,
          'Minecraft102',
          jesse: JesseVoice.male,
          registry: reg,
        ),
        throwsA(
          isA<UsageException>().having(
            (e) => e.message,
            'm',
            contains('JesseMale102'),
          ),
        ),
      );
    },
  );

  test('the episode number comes from "Episode - Number", not the set name', () {
    // Special7.prop says 101: male Jesse would enable JesseMale101 sets (which
    // exist), but its config list names an unknown set, so check the message order:
    // the config list is checked first.
    expect(
      () => episodeProfile(
        inst,
        'Special7',
        jesse: JesseVoice.male,
        registry: reg,
      ),
      throwsA(
        isA<UsageException>().having((e) => e.message, 'm', contains('Nope')),
      ),
    );
    expect(episodeNumber(inst, 'Special7', registry: reg), 101);
    expect(episodeNumber(inst, 'Minecraft101', registry: reg), 101);
  });

  test(
    'an episode set without a config prop is a usage error (the game refuses to boot)',
    () {
      expect(
        () => episodeProfile(
          inst,
          'NoConfig9',
          jesse: JesseVoice.female,
          registry: reg,
        ),
        throwsA(
          isA<UsageException>().having(
            (e) => e.message,
            'm',
            contains('NoConfig9.prop'),
          ),
        ),
      );
    },
  );

  test('inference: the unique episode set holding the scene', () {
    expect(inferEpisodeSet(inst, 'b.scene'), 'Minecraft102');
    expect(inferEpisodeSet(inst, 'nothing.scene'), isNull);
    expect(
      () => inferEpisodeSet(inst, 'a.scene'),
      throwsA(
        isA<UsageException>().having(
          (e) => e.message,
          'm',
          allOf(contains('Minecraft101'), contains('Minecraft102')),
        ),
      ),
    );
  });
}
