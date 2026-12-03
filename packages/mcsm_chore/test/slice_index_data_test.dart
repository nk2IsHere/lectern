@Tags(['slicedata'])
library;

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

import 'support/slice.dart';

void main() {
  final skip = SliceOverlays.playable(slicePath)
      ? false
      : 'no slice at $slicePath';

  test('the treehouse slice indexes', () {
    final s = SliceIndex(slicePath);
    expect(s.agent('Olivia')!.skeleton, 'skM1_olivia');
    final sk = s.skeleton('skM1_olivia')!;
    expect(sk.joints.first.resourceGroups, {'AG_Root': 1.0});
    final line = s.line('101564a427adebbe')!;
    expect(
      (line.id, line.speaker, line.clip),
      (367345665, 'OLIVIA', '367345665'),
    );
    expect(s.line('4a39b7c5c3b38937')!.clip, '367076671');
    expect(s.clip('skM1_olivia', '${line.clip}.anm')!.properties, isNotEmpty);
    expect(
      s.eventPath('ecd20b51d2781b73'),
      'snapshot:/Gen Mix Snapshots/Reuben Verb',
    );
    expect(
      s.chore('env_forestTreehouse_cs_treeHouse_1.chore')!.resources,
      hasLength(139),
    );
  }, skip: skip);
}
