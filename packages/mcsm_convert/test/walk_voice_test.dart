import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

import 'support/walk_fixtures.dart';

void main() {
  test('voice lines bind lipsync clips to the speaking agent', () {
    final g = SliceWalk(
      MemSource(
        world(
          files: {
            'a.dlog': dlog(['root.chore']),
            'a_english.landb': landb([42]),
            'root.chore': chore(
              agents: [
                ('Olivia', [0]),
              ],
              resources: [('42.lang', null)],
            ),
          },
        ),
        extraNames: [...skls, '42.anm'],
      ),
    ).walk('a.scene');
    final lip = g.animations.singleWhere((a) => a.animation == '42.anm');
    expect((lip.skeleton, lip.agent), ('skM1_olivia.skl', 'Olivia'));
    expect(lip.via, startsWith('lipsync:42'));
    expect(g.unresolved.where((u) => u.kind == 'handle'), isEmpty);
  });

  test('unresolved references are listed with a reason', () {
    final g = SliceWalk(
      MemSource(
        world(
          more: [
            agent(
              'obj_sword',
              ps([], {
                'D3D Mesh': ('Handle<D3DMesh>', h('sword.d3dmesh')),
                'Mystery': ('Handle<Chore>', const MetaHandle(0x1234)),
              }),
            ),
          ],
          files: {
            'a.dlog': dlog(['root.chore']),
            'root.chore': chore(
              agents: [
                ('ghost', [0]),
                ('obj_sword', [1]),
              ],
              resources: [('wave.anm', null), ('swing.anm', null)],
            ),
          },
        ),
        extraNames: [...skls, 'wave.anm', 'swing.anm', 'sword.d3dmesh'],
      ),
    ).walk('a.scene');
    Unresolved one(String kind) =>
        g.unresolved.singleWhere((u) => u.kind == kind);
    expect(one('handle').ref, hex64(0x1234));
    expect(one('agent').ref, 'ghost');
    expect(one('agent').reason, contains('runtime'));
    // A skeleton-less agent's clip is a prop clip (sidecar only), not
    // unresolved (REPORT-attachments §7.1).
    expect(g.unresolved.where((u) => u.kind == 'animation'), isEmpty);
    final swing = g.animations.singleWhere((b) => b.animation == 'swing.anm');
    expect(swing.skeleton, isNull);
    expect(swing.agent, 'obj_sword');
  });

  test(
    'voice lines use LanguageRes explicit handles before the <id> convention',
    () {
      MetaObject line(int id, {String? anim, int flags = 0}) => MetaObject(
        'LanguageRes',
        fields: {
          'mID': id,
          'mFlags': flags,
          'mhAnimation': MetaHandle(anim == null ? 0 : crc64OfName(anim)),
          'mhVoiceData': const MetaHandle(0),
        },
      );
      final lang = MetaObject(
        'LanguageDB',
        fields: {
          'mLanguageResources': MetaMap([
            (42, line(42, anim: '99.anm')),
            (43, line(43)),
            (44, line(44, flags: 32)),
          ]),
        },
      );
      final g = SliceWalk(
        MemSource(
          world(
            files: {
              'a.dlog': dlog(['root.chore']),
              'a_english.landb': lang,
              'root.chore': chore(
                agents: [
                  ('Olivia', [0, 1, 2]),
                ],
                resources: [
                  ('42.lang', null),
                  ('43.lang', null),
                  ('44.lang', null),
                ],
              ),
            },
          ),
          extraNames: [...skls, '99.anm'],
        ),
      ).walk('a.scene');
      expect(
        g.animations.map((a) => (a.animation, a.agent)),
        contains(('99.anm', 'Olivia')),
      );
      final voice = g.unresolved.where((u) => u.kind == 'voiceLine');
      expect(voice.map((u) => u.ref), [
        '43',
      ], reason: '44 is flagged no-animation');
    },
  );
}
