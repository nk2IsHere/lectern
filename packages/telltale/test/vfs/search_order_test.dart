import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

ArchiveSet s(
  String name,
  int priority,
  EnableMode mode,
  List<String> archives, {
  String dest = '<>',
  int dp = 0,
  String? setName,
}) => ArchiveSet(
  name: name,
  setName: setName,
  logicalName: '<$name>',
  logicalDestination: dest,
  priority: priority,
  enableMode: mode,
  version: 'trunk',
  descriptionPriority: dp,
  gameDataPriority: 0,
  archives: archives,
  descriptor: '$name.lua',
);

void main() {
  final sets = [
    s('Project', -8888, EnableMode.constant, ['project.ttarch2']),
    s('Boot', 10, EnableMode.bootable, ['boot_a.ttarch2', 'boot_b.ttarch2']),
    s('PatchBoot', 350, EnableMode.constant, ['patch.ttarch2'], dest: '<Boot>'),
    s('Ep1', 101, EnableMode.bootable, ['ep1.ttarch2']),
    s('Voice1', 130, EnableMode.localization, [
      'voice1.ttarch2',
    ], dest: '<Ep1>'),
  ];
  List<String> names(Set<String>? enabled) =>
      resolveSearchOrder(sets, enabledSets: enabled).map((e) => e.$2).toList();

  test(
    'everything enabled: highest priority location first, patches above base data',
    () {
      expect(names(null), [
        'voice1.ttarch2',
        'ep1.ttarch2',
        'patch.ttarch2',
        'boot_a.ttarch2',
        'boot_b.ttarch2',
        'project.ttarch2',
      ]);
    },
  );

  test(
    'only constant sets: bootable and localization chains are not searched',
    () {
      expect(names({}), ['project.ttarch2']);
    },
  );

  test('enabling Boot brings its constant patch with it', () {
    expect(names({'Boot'}), [
      'patch.ttarch2',
      'boot_a.ttarch2',
      'boot_b.ttarch2',
      'project.ttarch2',
    ]);
  });

  test('dedupeSets: higher descriptionPriority wins, tie keeps first', () {
    final a = s('X', 1, EnableMode.constant, ['a']);
    final b = s('X', 2, EnableMode.constant, ['b'], dp: 5);
    final c = s('X', 3, EnableMode.constant, ['c'], dp: 5);
    expect(dedupeSets([a, b, c]).single.archives, ['b']);
  });

  test('unreachable cycle is ignored', () {
    final cyc = [
      s('A', 1, EnableMode.constant, [], dest: '<B>'),
      s('B', 1, EnableMode.constant, [], dest: '<A>'),
    ];
    expect(resolveSearchOrder(cyc), isEmpty);
  });

  test('a cycle reachable from the root throws', () {
    final cyc = [
      s('A', 1, EnableMode.constant, [], dest: '<>'),
      s('B', 1, EnableMode.constant, [], dest: '<A>'),
      ArchiveSet(
        name: 'A2',
        logicalName: '<A>',
        logicalDestination: '<B>',
        priority: 1,
        enableMode: EnableMode.constant,
        version: '',
        descriptionPriority: 0,
        gameDataPriority: 0,
        archives: const [],
        descriptor: 'x',
      ),
    ];
    expect(() => resolveSearchOrder(cyc), throwsA(isA<TelltaleFormatError>()));
  });

  group('the engine orders by resource set (GameApp.exe sp2h RE)', () {
    List<String> order(List<ArchiveSet> sets, [Set<String>? enabled]) =>
        resolveSearchOrder(
          sets,
          enabledSets: enabled,
        ).map((e) => e.$2).toList();

    test(
      'on equal priority a boot-enabled constant set beats a later enable',
      () {
        // PC_P_J101 (setName JesseMale101, registered first) vs PC_P_M101 (constant).
        final sets = [
          s('Ep', 101, EnableMode.bootable, ['ep.ttarch2']),
          s(
            'PJ',
            550,
            EnableMode.localization,
            ['pj.ttarch2'],
            dest: '<Ep>',
            setName: 'JM',
          ),
          s('PM', 550, EnableMode.constant, ['pm.ttarch2'], dest: '<Ep>'),
        ];
        expect(order(sets, {'Ep', 'JM'}), [
          'pm.ttarch2',
          'pj.ttarch2',
          'ep.ttarch2',
        ]);
      },
    );

    test('a shared set takes its highest member priority for every mapping', () {
      // JesseMaleChores101 (545) and PC_P_JC101 (120) share a set: both map at
      // 545, the higher member first.
      final sets = [
        s('Ep', 101, EnableMode.bootable, ['ep.ttarch2']),
        s(
          'JC',
          120,
          EnableMode.localization,
          ['jc.ttarch2'],
          dest: '<Ep>',
          setName: 'C',
        ),
        s('M', 500, EnableMode.constant, ['m.ttarch2'], dest: '<Ep>'),
        s('C', 545, EnableMode.localization, ['c.ttarch2'], dest: '<Ep>'),
      ];
      expect(order(sets, {'Ep', 'C'}), [
        'c.ttarch2',
        'jc.ttarch2',
        'm.ttarch2',
        'ep.ttarch2',
      ]);
    });

    test('dynamic sets of equal priority keep their enable order', () {
      final sets = [
        s('Ep', 101, EnableMode.bootable, ['ep.ttarch2']),
        s('A', 200, EnableMode.localization, ['a.ttarch2'], dest: '<Ep>'),
        s('B', 200, EnableMode.localization, ['b.ttarch2'], dest: '<Ep>'),
      ];
      expect(order(sets, {'Ep', 'B', 'A'}), [
        'b.ttarch2',
        'a.ttarch2',
        'ep.ttarch2',
      ]);
      expect(order(sets, {'Ep', 'A', 'B'}).take(2), ['a.ttarch2', 'b.ttarch2']);
    });
  });
}
