import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

import 'support/walk_fixtures.dart';

/// An S2 mesh: one embedded material naming [texture], and T3MeshData's
/// material entry pointing at it by handle.
MetaObject meshS2(String texture) => MetaObject(
  'D3DMesh',
  extra: {
    'internalResources': [
      (
        MetaSymbol(crc64OfName('mat0')),
        'PropertySet',
        ps([], {
          'Material - Diffuse Texture': ('Handle<T3Texture>', h(texture)),
        }),
      ),
    ],
    'meshData': MetaObject(
      'T3MeshData',
      fields: {
        'mMaterials': [
          MetaObject(
            'T3MeshMaterial',
            fields: {'mhMaterial': MetaHandle(crc64OfName('mat0'))},
          ),
        ],
      },
    ),
  },
);

MetaObject key(String name, String cls) => MetaObject(
  'PreloadPackage::ResourceKey',
  fields: {
    'mResourceName': MetaSymbol(crc64OfName(name)),
    'mMetaClassDescriptionCrc': MetaU64(crc64OfName(cls)),
    'mRenderQualities': [0xffffffff],
  },
);

MetaObject sceneResources(List<MetaObject> keys) => MetaObject(
  'PreloadPackage::RuntimeDataScene',
  fields: {'mResources': keys},
);

void main() {
  test('an S2 mesh: its embedded materials are not files and their textures '
      'join the closure', () {
    final g = SliceWalk(
      MemSource(
        {
          'a.scene': scene([
            agent(
              'box',
              ps([], {'D3D Mesh': ('Handle<D3DMesh>', h('box.d3dmesh'))}),
            ),
          ]),
          'box.d3dmesh': meshS2('box.d3dtx'),
        },
        extraNames: ['box.d3dtx'],
      ),
    ).walk('a.scene');
    expect(g.files['d3dtx'], {'box.d3dtx'});
    expect(g.unresolved, isEmpty);
  });

  test(
    'a scene\'s preload packages join the closure with what they list; '
    'an unknown sound event is a reference, an unknown texture unresolved',
    () {
      final g = SliceWalk(
        MemSource(
          {
            'a.scene': scene([agent('a.scene', ps([], {}))]),
            'a.scene.preloadpackagerts': sceneResources([
              key('walk.bgh', 'BlendGraph'),
              key('unknownEvent', 'SoundEventData'),
              key('gone.d3dtx', 'T3Texture'),
            ]),
            'a.scene_lowend.preloadpackagerts': sceneResources([
              key('walk.bgh', 'BlendGraph'),
            ]),
          },
          extraNames: ['walk.bgh'],
        ),
      ).walk('a.scene', preloadPackages: true);
      expect(g.files['preloadpackagerts'], {
        'a.scene.preloadpackagerts',
        'a.scene_lowend.preloadpackagerts',
      });
      expect(g.files['bgh'], {'walk.bgh'});
      expect(g.references.single.kind, 'SoundEventData');
      final u = g.unresolved.single;
      expect(u.ref, hex64(crc64OfName('gone.d3dtx')));
      expect(u.reason, 'name not in install');
    },
  );

  test('without preloadPackages (S1) the packages stay out', () {
    final g = SliceWalk(
      MemSource({
        'a.scene': scene([agent('a.scene', ps([], {}))]),
        'a.scene.preloadpackagerts': sceneResources([]),
      }),
    ).walk('a.scene');
    expect(g.files['preloadpackagerts'], isNull);
  });

  test(
    'a dialog\'s preload package stays out when its scene is not walked',
    () {
      MetaObject dialogResources(String file) => MetaObject(
        'PreloadPackage::RuntimeDataDialog',
        fields: {
          'mDialogResourceVectors': [
            MetaObject(
              'PreloadPackage::RuntimeDataDialog::DlgObjIdAndResourceVector',
              fields: {
                'mVector': [
                  MetaObject(
                    'PreloadPackage::RuntimeDataDialog::DialogResourceInfo',
                    fields: {'mResourceKey': key(file, 'T3Texture')},
                  ),
                ],
              },
            ),
          ],
        },
      );
      final g =
          SliceWalk(
            MemSource(
              {
                'a.scene': scene([
                  agent(
                    'a.scene',
                    ps([], {
                      'Here': ('Handle<Dlg>', h('here.dlog')),
                      'There': ('Handle<Dlg>', h('there.dlog')),
                    }),
                  ),
                ]),
                'here.dlog': MetaObject('Dlg'),
                'there.dlog': MetaObject('Dlg'),
                'here.dlog.preloadpackagertd': dialogResources('here.d3dtx'),
                'there.dlog.preloadpackagertd': dialogResources('there.d3dtx'),
              },
              extraNames: ['here.d3dtx', 'there.d3dtx'],
            ),
          ).walk(
            'a.scene',
            preloadPackages: true,
            dialogHomes: {'here.dlog': 'a.scene', 'there.dlog': 'b.scene'},
          );
      expect(g.files['preloadpackagertd'], {'here.dlog.preloadpackagertd'});
      expect(g.files['d3dtx'], {'here.d3dtx'});
    },
  );
}
