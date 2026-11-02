import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:mcsm_tool/src/slice/slice_audit.dart';
import 'package:test/test.dart';

void main() {
  test('clip audit: unbound plays, failed and missing clips, grouped', () {
    final audit = sliceClipAudit(
      gaps: [
        ClipGap(
          'skM1_action_jesseHitReactNoMover.anm',
          'default',
          'chore:skM1_action_zombieHitReactNoMover.chore#0@default',
          'not in scene (runtime-only)',
        ),
        ClipGap(
          'wave.anm',
          'Zombie',
          'chore:a.chore#3@Zombie',
          'not in scene adv_wilderness.scene',
        ),
        ClipGap(
          'wave.anm',
          'Zombie',
          'chore:b.chore#1@Zombie',
          'not in scene adv_wilderness.scene',
        ),
      ],
      assets: [
        {
          'source': 'broken.anm',
          'kind': 'animation',
          'status': 'failed',
          'error': 'bad track',
          'skeleton': 'skM1_zombie.skl',
          'via': ['chore:c.chore#0@Zombie01'],
        },
        {
          'source': 'ok.anm',
          'kind': 'animation',
          'status': 'converted',
          'outputs': ['animations/skM1_zombie/ok.glb'],
          'skeleton': 'skM1_zombie.skl',
          'via': ['chore:d.chore#0@Zombie01'],
        },
        {
          'source': 'lost.anm',
          'kind': 'animation',
          'status': 'converted',
          'outputs': ['animations/skM1_zombie/lost.glb'],
          'skeleton': 'skM1_zombie.skl',
          'via': ['chore:e.chore#0@Zombie01'],
        },
        {'source': 'x.d3dtx', 'kind': 'texture', 'status': 'failed'},
      ],
      exists: (rel) => rel != 'animations/skM1_zombie/lost.glb',
    );
    expect(audit['count'], 4);
    expect(audit['byReason'], {
      'agent runtime-only': 1,
      'agent not in its scene': 1,
      'conversion failed': 1,
      'output missing': 1,
    });
    final gaps = (audit['gaps'] as List).cast<Map<String, Object?>>();
    final wave = gaps.singleWhere((g) => g['animation'] == 'wave.anm');
    expect(wave['agent'], 'Zombie');
    expect(wave['skeleton'], isNull);
    expect(wave['via'], ['chore:a.chore#3@Zombie', 'chore:b.chore#1@Zombie']);
    final broken = gaps.singleWhere((g) => g['animation'] == 'broken.anm');
    expect(broken['skeleton'], 'skM1_zombie.skl');
    expect(broken['reason'], 'conversion failed: bad track');
    expect(
      gaps.singleWhere((g) => g['animation'] == 'lost.anm')['reason'],
      'output missing',
    );
  });
}
