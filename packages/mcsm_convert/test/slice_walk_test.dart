import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

import 'support/walk_fixtures.dart';

void main() {
  test(
    'character agent: skeleton, meshes, scene override hides a mesh, attachment',
    () {
      final g = SliceWalk(
        MemSource(
          {
            'a.scene': scene([
              agent(
                'Jesse',
                ps(
                  ['skM1_jesse.prop'],
                  {
                    'Mesh skM1_jesse_hat - Visible': ('bool', false),
                    'Scene: Location Info': (
                      'LocationInfo',
                      loc('group', [1, 2, 3]),
                    ),
                  },
                ),
              ),
              agent('group', ps([], {})),
            ]),
            'skM1_jesse.prop': ps([], {
              'Skeleton File': ('Handle<Skeleton>', h('skM1_jesse.skl')),
              'D3D Mesh List': (
                'DCArray<Handle<D3DMesh>>',
                [h('skM1_jesse_torso.d3dmesh'), h('skM1_jesse_hat.d3dmesh')],
              ),
              'Mesh skM1_jesse_hat - Visible': ('bool', true),
            }),
          },
          extraNames: [
            'skM1_jesse.skl',
            'skM1_jesse_torso.d3dmesh',
            'skM1_jesse_hat.d3dmesh',
          ],
        ),
      ).walk('a.scene');
      final j = g.agents.firstWhere((a) => a.name == 'Jesse');
      expect(j.kind, AgentKind.character);
      expect(j.skeleton, 'skM1_jesse.skl');
      expect(j.meshes, [
        ('skM1_jesse_torso.d3dmesh', true),
        ('skM1_jesse_hat.d3dmesh', false),
      ]);
      expect(j.meshProp, 'skM1_jesse.prop');
      expect(j.attachAgent, 'group');
      expect(j.attachNode, crc64OfName('group'));
      expect(j.translation, [1, 2, 3]);
      expect(j.rotation, [0, 0, 0, 1]);
      expect(j.props, ['skM1_jesse.prop']);
    },
  );

  test(
    'a name known outside this boot is reported as such, not as missing',
    () {
      MemSource src() => MemSource({
        'a.scene': scene([
          agent(
            'a.scene',
            ps([], {'Later': ('Handle<Chore>', h('later.chore'))}),
          ),
        ]),
      });
      final g = SliceWalk(
        src(),
        outsideBoot: (crc) =>
            crc == crc64OfName('later.chore') ? 'later.chore' : null,
      ).walk('a.scene');
      final u = g.unresolved.singleWhere((u) => u.from == 'a.scene');
      expect(u.ref, 'later.chore');
      expect(u.reason, 'named, but not in this boot');
      // Without the lookup, the old report stands.
      final g2 = SliceWalk(src()).walk('a.scene');
      expect(g2.unresolved.single.reason, 'name not in install');
    },
  );

  test('closure: meshes pull their textures; files grouped by extension', () {
    final g = SliceWalk(
      MemSource(
        world(
          files: {
            'j.d3dmesh': MetaObject(
              'D3DMesh',
              fields: {
                'mTextures': [
                  [
                    MetaObject('T', fields: {'mName': h('t.d3dtx')}),
                  ],
                ],
              },
            ),
          },
        ),
        extraNames: [...skls, 't.d3dtx'],
      ),
    ).walk('a.scene');
    expect(g.files['d3dtx'], {'t.d3dtx'});
    expect(g.files['d3dmesh'], containsAll(['j.d3dmesh', 'o.d3dmesh']));
    expect(
      g.files['prop'],
      containsAll(['skM1_jesse.prop', 'skM1_olivia.prop']),
    );
    expect(g.files['scene'], {'a.scene'});
  });

  test(
    'a skinned prop with a single D3D Mesh is a character with a mesh prop',
    () {
      final g = SliceWalk(
        MemSource(
          {
            'a.scene': scene([
              agent('obj_head', ps(['obj_head.prop'], {})),
            ]),
            'obj_head.prop': ps([], {
              'Skeleton File': ('Handle<Skeleton>', h('obj_head.skl')),
              'D3D Mesh': ('Handle<D3DMesh>', h('obj_head.d3dmesh')),
            }),
          },
          extraNames: ['obj_head.skl', 'obj_head.d3dmesh'],
        ),
      ).walk('a.scene');
      final a = g.agents.single;
      expect(a.kind, AgentKind.character);
      expect(a.meshProp, 'obj_head.prop');
    },
  );

  test('sprites are followed to their textures', () {
    final g = SliceWalk(
      MemSource(
        world(
          more: [
            agent(
              'fx',
              ps([], {'Sprite': ('Handle<ParticleSprite>', h('s.sprite'))}),
            ),
          ],
          files: {
            's.sprite': MetaObject(
              'ParticleSprite',
              fields: {'t': h('fx.d3dtx')},
            ),
          },
        ),
        extraNames: [...skls, 'fx.d3dtx'],
      ),
    ).walk('a.scene');
    expect(g.files['d3dtx'], contains('fx.d3dtx'));
  });

  test('non-finite transforms are unresolved, never NaN', () {
    final g = SliceWalk(
      MemSource({
        'a.scene': scene([
          agent(
            'Odd',
            ps([], {
              'Scene: Location Info': (
                'LocationInfo',
                loc('', [double.nan, 1, double.infinity]),
              ),
            }),
          ),
        ]),
      }),
    ).walk('a.scene');
    expect(g.agents.single.translation, [0, 1, 0]);
    expect(g.unresolved.where((u) => u.kind == 'transform'), hasLength(2));
  });

  test('overlay scenes (UI.lua SceneAdd, e.g. ui_overlay.scene): their '
      'agents follow the main scene\'s, tagged with their scene; the overlay '
      'scene\'s own agent is not listed; their props are walked', () {
    final g = SliceWalk(
      MemSource({
        ...world(),
        'ui_x.scene': scene([
          agent('ui_x.scene', ps([], {})),
          agent('ui_fade', ps(['ui_fade.prop'], {})),
        ]),
        'ui_fade.prop': ps([], {}),
      }, extraNames: skls),
    ).walk('a.scene', overlayScenes: ['ui_x.scene']);
    final names = [for (final a in g.agents) a.name];
    expect(names.last, 'ui_fade');
    expect(names, isNot(contains('ui_x.scene')));
    expect(g.agents.last.scene, 'ui_x.scene');
    expect(g.agents.first.scene, isNull);
    expect(g.files['prop'], contains('ui_fade.prop'));
  });

  test('extra roots are walked with their closure and add no agents', () {
    final g = SliceWalk(
      MemSource({
        'a.scene': scene([agent('Hero', ps([], {}))]),
        'project_audio.prop': ps(['module_base.prop'], {}),
        'module_base.prop': ps([], {}),
      }),
    ).walk('a.scene', extraRoots: ['project_audio.prop']);
    expect(g.files['prop'], {'project_audio.prop', 'module_base.prop'});
    expect([for (final a in g.agents) a.name], ['Hero']);
  });
}
