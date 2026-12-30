import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:prismarine_assets/prismarine_assets.dart'
    show Ktx2Format, encodeKtx2;
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

import 'support/glb.dart';

Map<String, Object?> material(
  String name, {
  int alphaMode = 0,
  Map<String, String> textures = const {},
  int flags = 0,
  List<double> specular = const [0, 0, 0, 1],
  double glow = 0,
  int? baseColorImage,
  Map<String, Object?> extraTelltale = const {},
}) => {
  'name': name,
  'pbrMetallicRoughness': {
    if (baseColorImage != null) 'baseColorTexture': {'index': baseColorImage},
  },
  'extras': {
    'telltale': {
      'mFlags': flags,
      'mAlphaMode': alphaMode,
      'mSpecularColor': specular,
      'mGlowIntensity': glow,
      'mDiffuseColor': [1.0, 1.0, 1.0, 1.0],
      'mAmbientColor': [0.0, 0.0, 0.0, 1.0],
      'mReceiveShadowIntensity': -1.0,
      'mBoundingSphere': {
        'mCenter': [1.0, 2.0, 3.0],
        'mRadius': 4.0,
      },
      ...extraTelltale,
    },
    'textures': textures,
  },
};

/// A one-texel KTX2 texture at [path] with [values] as its `telltale.` keys.
void textureFile(String path, Map<String, Object?> values) =>
    (File(path)..parent.createSync(recursive: true)).writeAsBytesSync(
      encodeKtx2(
        format: Ktx2Format.rgba8,
        width: 1,
        height: 1,
        levels: [Uint8List(4)],
        values: {
          for (final MapEntry(:key, :value) in values.entries)
            'telltale.$key': jsonEncode(value),
        },
      ),
    );

void main() {
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('look');
    Directory('${dir.path}/meshes').createSync();
    Directory('${dir.path}/textures').createSync();
    textureFile('${dir.path}/textures/lm.ktx2', {
      'name': 'm_lightmap0.d3dtx',
      'hdrLightmapScale': 1.6,
    });
    textureFile('${dir.path}/textures/wall.ktx2', {
      'name': 'Wall_A.d3dtx',
      'hdrLightmapScale': 1.0,
      'wrapU': 'clamp',
      'wrapV': 'repeat',
    });
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Map<String, TtMaterial> read(Map<String, Object?> json) {
    final f = File('${dir.path}/meshes/m.glb')..writeAsBytesSync(glbOf(json));
    return TtMaterial.readGlb(f.path);
  }

  test('families, alpha modes, lightmap scale and UV set, vertex colour, '
      'diffuse texture name from the texture file', () {
    final m = read({
      'images': [
        {'uri': '../textures/wall.ktx2'},
      ],
      'textures': [
        {'source': 0},
      ],
      'materials': [
        material(
          'm.d3dmesh#0',
          textures: {'lightmap': '../textures/lm.ktx2'},
          baseColorImage: 0,
        ),
        material('m.d3dmesh#1', alphaMode: 3),
        material('m.d3dmesh#2', alphaMode: 1),
        material('m.d3dmesh#3', alphaMode: 9),
      ],
      'meshes': [
        {
          'extras': {
            'uvSets': {'uv0': 0, 'lightmap': 1},
          },
          'primitives': [
            {
              'material': 0,
              'attributes': {'POSITION': 0, 'TEXCOORD_1': 1},
            },
            {
              'material': 1,
              'attributes': {'POSITION': 0, 'COLOR_0': 2},
            },
          ],
        },
        {
          'primitives': [
            {
              'material': 2,
              'attributes': {'POSITION': 0, 'JOINTS_0': 3, 'WEIGHTS_0': 4},
            },
            {
              'material': 3,
              'attributes': {'POSITION': 0},
            },
          ],
        },
      ],
    });
    final lm = m['m.d3dmesh#0']!;
    expect(lm.family, Family.lightmapped);
    expect(lm.lightmapScale, closeTo(1.6, 1e-9));
    expect(lm.lightmapUvSet, 1);
    expect(lm.lightmap, endsWith('textures/lm.ktx2'));
    expect(lm.diffuseTexture, 'Wall_A.d3dtx');
    // The file the slice converted (ui_inventory_icon.d3dtx stores the
    // internal name ui_useIcon; Inventory.lua overrides it by the file's).
    expect(lm.diffuseFile, 'wall.d3dtx');
    // The T3Texture's wrap (sampler state bits 0–7, D3DSAMP_ADDRESSU/V):
    // ui_peek_arrow clamps, so its Move U
    // shows no second copy past the texture's edge.
    expect(lm.diffuseClampU, isTrue);
    expect(lm.diffuseClampV, isFalse);
    expect(m['m.d3dmesh#1']!.diffuseClampU, isFalse);
    expect(lm.sphereRadius, 4);
    expect(m['m.d3dmesh#1']!.alphaTest, isTrue);
    expect(m['m.d3dmesh#1']!.vertexColor, isTrue);
    expect(m['m.d3dmesh#1']!.family, Family.vertexLit);
    expect(m['m.d3dmesh#2']!.blend, isTrue);
    expect(m['m.d3dmesh#2']!.family, Family.skinned);
    // Every mode of the blend-state table (−1..14) is drawn.
    expect(m['m.d3dmesh#3']!.unsupported, isNot(contains('alpha mode 9')));
  });

  test(
    "an episode's mesh reads its textures' descriptions from its season",
    () {
      final game = Directory.systemTemp.createTempSync('look_game');
      addTearDown(() => game.deleteSync(recursive: true));
      File('${game.path}/s1/metadata.yml')
        ..createSync(recursive: true)
        ..writeAsStringSync('# the season\n');
      textureFile('${game.path}/s1/textures/lm.ktx2', {
        'hdrLightmapScale': 1.6,
      });
      File('${game.path}/ep/metadata.yml')
        ..createSync(recursive: true)
        ..writeAsStringSync('# an episode\ndependencies: [s1]\n');
      final f = File('${game.path}/ep/meshes/m.glb')
        ..createSync(recursive: true)
        ..writeAsBytesSync(
          glbOf({
            'materials': [
              material(
                'm.d3dmesh#0',
                textures: {'lightmap': '../textures/lm.ktx2'},
              ),
            ],
            'meshes': [
              {
                'extras': {
                  'uvSets': {'lightmap': 1},
                },
                'primitives': [
                  {
                    'material': 0,
                    'attributes': {'POSITION': 0, 'TEXCOORD_1': 1},
                  },
                ],
              },
            ],
          }),
        );
      final lm = TtMaterial.readGlb(f.path)['m.d3dmesh#0']!;
      expect(lm.lightmapScale, closeTo(1.6, 1e-9));
    },
  );

  test('the value of a light map stands for the map of a set without one, and '
      'nothing else of the set changes', () {
    final all = read({
      'materials': [
        material('m.d3dmesh#0', textures: {'lightmap': '../textures/lm.ktx2'}),
        material('m.d3dmesh#1'),
      ],
      'meshes': [
        {
          'extras': {
            'uvSets': {'lightmap': 1},
          },
          'primitives': [
            for (var i = 0; i < 2; i++)
              {
                'material': i,
                'attributes': {'POSITION': 0, 'TEXCOORD_1': 1},
              },
          ],
        },
      ],
    });
    final mapped = all['m.d3dmesh#0']!, plain = all['m.d3dmesh#1']!;
    final fx = SliceFixture();
    addTearDown(fx.close);
    fx.json('manifest.json', {
      'scene': 's.scene',
      'agents': [
        {'name': 's.scene', 'kind': 'scene', 'skeleton': null, 'keys': {}},
      ],
    });
    final scene = SceneLook.read(SliceIndex(fx.path), (_, _) => null);
    AgentLook look([List<double>? value]) => AgentLook.read(
      'A',
      (_, k) => k == 'Render Light Map Color' ? value : null,
    );
    Map<String, Vector4> rows(TtMaterial tt, AgentLook a) => ttDrawConstants(
      tt,
      a,
      scene,
      1,
      ttSpec(tt, a),
      false,
      null,
      mode: ttDrawMode(tt, a),
      instance: a.textureInstance(tt.diffuseTexture),
      emissiveKey: 1,
    );
    final value = look([0.3, 0.4, 0.5, 1]);
    expect(ttLightmapped(plain, look()), isFalse);
    expect(ttLightmapped(plain, value), isTrue);
    final had = rows(plain, look()), now = rows(plain, value);
    expect((had['mode']!.x, now['mode']!.x), (0, 1));
    expect(now['misc']!.x, 2);
    expect(now['detail_xform']!.xyz, Vector3(0.3, 0.4, 0.5));
    for (final k in had.keys) {
      if (const {'mode', 'misc', 'detail_xform'}.contains(k)) continue;
      expect(now[k], had[k], reason: k);
    }
    // A set with a map of its own keeps that.
    final own = rows(mapped, value), before = rows(mapped, look());
    for (final k in own.keys) {
      expect(own[k], before[k], reason: k);
    }
    expect(own['misc']!.x, 1);
  });

  test(
    'a set with an alpha test gives way to a camera when its agent does',
    () {
      final m = read({
        'materials': [
          material('l.d3dmesh#0', alphaMode: 2),
          material('l.d3dmesh#1'),
        ],
        'meshes': [
          {
            'primitives': [
              for (var i = 0; i < 2; i++)
                {
                  'material': i,
                  'attributes': {'POSITION': 0},
                },
            ],
          },
        ],
      });
      final fx = SliceFixture();
      addTearDown(fx.close);
      fx.json('manifest.json', {
        'scene': 's.scene',
        'agents': [
          {'name': 's.scene', 'kind': 'scene', 'skeleton': null, 'keys': {}},
        ],
      });
      final scene = SceneLook.read(SliceIndex(fx.path), (_, _) => null);
      double markOf(TtMaterial tt, {required bool gives}) {
        final a = AgentLook.read(
          'A',
          (_, k) => k == 'Render Clears Way' && gives ? true : null,
        );
        return ttMaterialParams(tt, a, scene, 1, null)['mode']!.z;
      }

      final cut = m['l.d3dmesh#0']!, whole = m['l.d3dmesh#1']!;
      expect((markOf(cut, gives: false), markOf(cut, gives: true)), (1, 2));
      expect((markOf(whole, gives: false), markOf(whole, gives: true)), (0, 0));
    },
  );

  test('alpha modes 5 (add) and 8 (alpha add) draw on the alpha path with '
      'one blend state; mode 5 has VAR_ALPHA only when alpha is '
      'forced', () {
    final m = read({
      'materials': [
        material('s.d3dmesh#0', alphaMode: 5),
        material('s.d3dmesh#1', alphaMode: 8),
        material('s.d3dmesh#2', alphaMode: 1),
        material('s.d3dmesh#3', alphaMode: 3),
        material('s.d3dmesh#4', alphaMode: 6),
      ],
      'meshes': [
        {
          'primitives': [
            for (var i = 0; i < 5; i++)
              {
                'material': i,
                'attributes': {'POSITION': 0},
              },
          ],
        },
      ],
    });
    final add = m['s.d3dmesh#0']!, alphaAdd = m['s.d3dmesh#1']!;
    for (final t in [add, alphaAdd]) {
      expect(t.blend, isTrue);
      expect(t.additive, isTrue);
      expect(t.alphaTest, isFalse);
      expect(t.unsupported, isEmpty);
    }
    expect(add.varAlpha(alphaForced: false), isFalse);
    expect(add.varAlpha(alphaForced: true), isTrue);
    expect(alphaAdd.varAlpha(alphaForced: false), isTrue);
    final alpha = m['s.d3dmesh#2']!;
    expect(alpha.additive, isFalse);
    expect(alpha.varAlpha(alphaForced: false), isTrue);
    expect(m['s.d3dmesh#3']!.varAlpha(alphaForced: false), isFalse);
    expect(m['s.d3dmesh#4']!.unsupported, isEmpty);
  });

  test('the draw\'s alpha mode: the instance\'s Alpha Mode key, then '
      'the forced map (−1/0 → 1, 5 → 8), then the eTxNoAlpha '
      'demotion', () {
    textureFile('${dir.path}/textures/opaque.ktx2', {
      'name': 'opaque.d3dtx',
      'alphaMode': 0,
    });
    final m = read({
      'images': [
        {'uri': '../textures/opaque.ktx2'},
      ],
      'textures': [
        {'source': 0},
      ],
      'materials': [
        material('c.d3dmesh#0'),
        material('c.d3dmesh#1', alphaMode: 5),
        material('c.d3dmesh#2', alphaMode: 1, baseColorImage: 0),
        material('c.d3dmesh#3', alphaMode: 1, baseColorImage: 0, flags: 0x400),
      ],
      'meshes': [
        {
          'primitives': [
            for (var i = 0; i < 4; i++)
              {
                'material': i,
                'attributes': {'POSITION': 0},
              },
          ],
        },
      ],
    });
    final cone = m['c.d3dmesh#0']!, add = m['c.d3dmesh#1']!;
    final noAlpha = m['c.d3dmesh#2']!, vertexAlpha = m['c.d3dmesh#3']!;
    expect(noAlpha.diffuseTextureAlphaMode, 0);
    // The townFairDestroyed tractor beams: mode 0, Constant Alpha 0.1.
    expect(drawAlphaMode(cone), 0);
    expect(drawAlphaMode(cone, forced: true), 1);
    // The spotlight cone: its color_FFFFFF instance's Alpha Mode 8.
    expect(drawAlphaMode(cone, instanceMode: 8), 8);
    expect(drawAlphaMode(cone, instanceMode: 5, forced: true), 8);
    expect(drawAlphaMode(add), 5);
    expect(drawAlphaMode(add, forced: true), 8);
    expect(drawAlphaMode(noAlpha), 0);
    expect(drawAlphaMode(noAlpha, forced: true), 1);
    expect(drawAlphaMode(vertexAlpha), 1);
    // The pass: Main_Alpha for a mode other than 0/3
    // before the demotion, a set Constant Alpha (even 1: the dialog
    // buttons) or Force As Alpha (the Ep103 Witherstorm); else opaque.
    expect(drawsOnAlphaPath(cone), isFalse);
    expect(drawsOnAlphaPath(cone, forced: true), isTrue);
    expect(drawsOnAlphaPath(cone, agentAlphaPath: true), isTrue);
    expect(drawsOnAlphaPath(cone, instanceMode: 3), isFalse);
    expect(drawsOnAlphaPath(cone, instanceMode: 4), isTrue);
    expect(drawsOnAlphaPath(add), isTrue);
    expect(drawsOnAlphaPath(vertexAlpha), isTrue);
    expect(drawBlendOf(0), DrawBlend.opaque);
    expect(drawBlendOf(1), DrawBlend.blend);
    expect(drawBlendOf(5), DrawBlend.add);
    expect(drawBlendOf(8), DrawBlend.add);
    expect(drawBlendOf(3), DrawBlend.opaque);
    // The blend-state table: 2 and 10 blend (the fire blocks' fx_mcFireLarge -
    // Alpha Mode 10), 11/12 add, 6/13/14 multiply, 7 inverse multiply, 9
    // reverse-subtract; 4 is opaque with the test.
    expect(drawBlendOf(2), DrawBlend.blend);
    expect(drawBlendOf(10), DrawBlend.blend);
    expect(drawBlendOf(11), DrawBlend.add);
    expect(drawBlendOf(12), DrawBlend.add);
    expect(drawBlendOf(6), DrawBlend.multiply);
    expect(drawBlendOf(13), DrawBlend.multiply);
    expect(drawBlendOf(14), DrawBlend.multiply);
    expect(drawBlendOf(7), DrawBlend.invMultiply);
    expect(drawBlendOf(9), DrawBlend.subtract);
    expect(drawBlendOf(4), DrawBlend.opaque);
    expect(modeAlphaTests(10), isFalse);
    expect(modeAlphaTests(11), isTrue);
    expect(modeAlphaTests(14), isTrue);
    expect(modeHasVarAlpha(10), isTrue);
    expect(modeHasVarAlpha(8), isTrue);
    expect(modeHasVarAlpha(5), isFalse);
    expect(modeAlphaTests(3), isTrue);
  });

  test('a normal map wins over an environment map (no S1 program has '
      'both; the swamp water, ORACLE); local transform palette entries', () {
    final m = read({
      'materials': [
        material(
          'w.d3dmesh#0',
          alphaMode: 1,
          textures: {
            'normal': '../textures/nm.ktx2',
            'environment': '../textures/env.ktx2',
          },
        ),
        material(
          'g.d3dmesh#0',
          textures: {'environment': '../textures/env.ktx2'},
        ),
        material(
          'h.d3dmesh#0',
          alphaMode: 5,
          extraTelltale: {'mLocalTransformPaletteIndex': 0},
        ),
        material(
          'b.d3dmesh#0@1',
          alphaMode: 1,
          extraTelltale: {
            'mLocalTransformPaletteIndex': 0,
            'localTransformEntry': 1,
          },
        ),
      ],
      'meshes': [
        {
          'primitives': [
            {
              'material': 0,
              'attributes': {'POSITION': 0, 'NORMAL': 1, 'TANGENT': 2},
            },
            {
              'material': 1,
              'attributes': {'POSITION': 0, 'NORMAL': 1},
            },
          ],
        },
        {
          'primitives': [
            {
              'material': 2,
              'attributes': {'POSITION': 0},
            },
          ],
        },
        {
          'extras': {
            'localTransformPalettes': [
              [
                {
                  'rotation': [0, 0, 0, 1],
                  'translation': [0, 0, 0.1],
                  'cameraFacing': 0,
                },
                {
                  'rotation': [0, 0, 0, 1],
                  'translation': [0, 0, 0.2],
                  'cameraFacing': 0,
                },
              ],
            ],
          },
          'primitives': [
            {
              'material': 3,
              'attributes': {'POSITION': 0},
            },
          ],
        },
      ],
    });
    expect(m['w.d3dmesh#0']!.normalMap, endsWith('textures/nm.ktx2'));
    expect(m['w.d3dmesh#0']!.environment, isNull);
    expect(m['g.d3dmesh#0']!.environment, endsWith('textures/env.ktx2'));
    expect(m['g.d3dmesh#0']!.localTransform, isNull);
    // A slice from before the palettes were carried: the type-0 identity
    // entry, as both single-entry palettes in S1 have.
    final halo = m['h.d3dmesh#0']!.localTransform!;
    expect(halo.cameraFacing, 0);
    expect(halo.translation.length, 0);
    final beam = m['b.d3dmesh#0@1']!.localTransform!;
    expect(beam.cameraFacing, 0);
    expect(beam.translation.z, closeTo(0.2, 1e-6));
  });

  test('a lightmap without uv0 is on set 0 (RF2); features we do not draw '
      'yet are listed', () {
    final m = read({
      'materials': [
        material(
          'n.d3dmesh#0',
          textures: {'lightmap': '../textures/lm.ktx2', 'normal': 'x.png'},
          specular: [0.5, 0.5, 0.5, 1],
          flags: 0x100000,
          glow: 1,
        ),
      ],
      'meshes': [
        {
          'extras': {
            'uvSets': {'lightmap': 0},
          },
          'primitives': [
            {
              'material': 0,
              'attributes': {'POSITION': 0, 'TEXCOORD_0': 1},
            },
          ],
        },
      ],
    });
    final n = m['n.d3dmesh#0']!;
    expect(n.lightmapUvSet, 0);
    // A normal map is drawn only with tangents (vs 294).
    expect(n.unsupported, contains('normal map without tangents'));
    expect(n.normalMap, isNull);
    expect(n.bumpHeight, 0);
    // The outline is drawn since plan 3g (its hull primitive).
    expect(n.unsupported, isNot(contains('outline')));
    // Glow is drawn since plan 3g (TtGlow): the material carries its g.
    expect(n.unsupported, isNot(contains('glow')));
    expect(n.glowIntensity, 1);
    // Specular is drawn since plan 3e2: the material carries its terms.
    expect(n.unsupported, isNot(contains('specular')));
    expect(n.specularColor.x, 0.5);
  });

  test('outline constants and the hull mark', () {
    final m = read({
      'materials': [
        material(
          'c.d3dmesh#0',
          flags: 0x3001c0,
          extraTelltale: {
            'mToonOutlineColor': [0.5, 0.5, 0.5, 1.0],
            'mToonOutlineInvertColor': [0.0, 0.0, 0.0, 1.0],
            'mToonOutlineSize': 0.8,
            'mToonMinZConstOutlineSize': 2.0,
            'mToonMaxZConstOutlineSize': 5.0,
          },
        ),
        material(
          'c.d3dmesh#0#hull',
          flags: 0x3001c0,
          extraTelltale: {'outlineHull': true},
        ),
      ],
      'meshes': [
        {
          'primitives': [
            for (final i in [0, 1])
              {
                'material': i,
                'attributes': {'POSITION': 0},
              },
          ],
        },
      ],
    });
    final c = m['c.d3dmesh#0']!;
    expect(c.outlineHull, isFalse);
    expect(c.outline.color.storage, [0.5, 0.5, 0.5, 1]);
    expect(c.outline.size, closeTo(0.8, 1e-6));
    expect((c.outline.minZ, c.outline.maxZ), (2.0, 5.0));
    expect(m['c.d3dmesh#0#hull']!.outlineHull, isTrue);
  });

  test('a lightmap without lightmap UVs is not sampled from UV1: the material '
      'lights as unlightmapped and names the gap (3e review I3)', () {
    final m = read({
      'materials': [
        material('u.d3dmesh#0', textures: {'lightmap': '../textures/lm.ktx2'}),
      ],
      'meshes': [
        {
          'extras': {
            'uvSets': {'uv0': 0, 'detail': 1},
          },
          'primitives': [
            {
              'material': 0,
              'attributes': {'POSITION': 0, 'TEXCOORD_0': 1, 'TEXCOORD_1': 2},
            },
          ],
        },
      ],
    });
    final u = m['u.d3dmesh#0']!;
    expect(u.lightmapUvSet, isNull);
    expect(u.family, Family.vertexLit);
    expect(u.unsupported, contains('lightmap without lightmap UVs'));
  });

  test('light groups: the texture\'s entry, else the most frequent group '
      '(ties to the lowest Symbol), else default (LRE §3.4)', () {
    final look = AgentLook.read('A', (agent, key) {
      if (key == 'Render Lighting Groups') {
        return {
          r'$map': [
            [
              {r'$sym': symbolOf('a.d3dtx'), 'name': 'a.d3dtx'},
              {r'$sym': '00000000000000f0'},
            ],
            [
              {r'$sym': symbolOf('b.d3dtx')},
              {r'$sym': '00000000000000aa'},
            ],
            [
              {r'$sym': symbolOf('c.d3dtx')},
              {r'$sym': '00000000000000bb'},
            ],
          ],
        };
      }
      return null;
    });
    expect(look.groupFor('A.D3DTX'), '00000000000000f0');
    // aa and bb tie at 1 each with f0: the lowest Symbol wins.
    expect(look.groupFor('zzz.d3dtx'), '00000000000000aa');
    final empty = AgentLook.read('B', (agent, key) => null);
    expect(empty.groupFor('a.d3dtx'), symbolOf('default'));
    expect(empty.alphaRef, 0.5);
    expect(empty.lightEnvNode, 'head');
  });

  // The mesh draw builder's ZWRITE on the alpha path and the Render Layer
  // sort key (formats/telltale/visual/materials.md "The alpha path's z-write").
  test('Render Layer and the alpha path\'s depth write (effDWA)', () {
    AgentLook look(Map<String, Object?> keys) =>
        AgentLook.read('a', (_, k) => keys[k]);
    final plain = look({});
    expect(plain.renderLayer, 0);
    expect(plain.blendDepthWrite, isFalse);
    // ui_mask: Constant Alpha set to 0, 3D Alpha false, Depth Write Alpha.
    final mask = look({
      'Render Constant Alpha': 0.0,
      'Render Depth Write Alpha': true,
      'Render Layer': 2,
    });
    expect(mask.renderLayer, 2);
    expect(mask.blendDepthWrite, isTrue);
    // set && 3D Alpha && Depth Write && a ∈ {0, 1}: writes.
    expect(
      look({
        'Render Constant Alpha': 1.0,
        'Render 3D Alpha': true,
      }).blendDepthWrite,
      isTrue,
    );
    // ... but not at a partial alpha (Depth Write Alpha decides).
    expect(
      look({
        'Render Constant Alpha': 0.5,
        'Render 3D Alpha': true,
      }).blendDepthWrite,
      isFalse,
    );
    // Render 3D Alpha's depth pre-draw: at a partial
    // alpha on the alpha path, not for sets with Override3DAlpha (0x2000),
    // not when the draw writes depth itself, not off the alpha path.
    final ghost = look({
      'Render Constant Alpha': 0.84,
      'Render 3D Alpha': true,
    });
    expect(ghost.predrawsDepth(0x1c0, onAlphaPath: true), isTrue);
    expect(ghost.predrawsDepth(0x21c0, onAlphaPath: true), isFalse);
    expect(ghost.predrawsDepth(0x1c0, onAlphaPath: false), isFalse);
    expect(
      look({
        'Render Constant Alpha': 1.0,
        'Render 3D Alpha': true,
      }).predrawsDepth(0x1c0, onAlphaPath: true),
      isFalse,
    );
    expect(
      look({'Render Constant Alpha': 0.5}).predrawsDepth(0, onAlphaPath: true),
      isFalse,
    );
    // Force As Alpha: Depth Write decides.
    expect(look({'Render Force As Alpha': true}).blendDepthWrite, isTrue);
    // The alpha-path flag: Constant Alpha set (>= 0, any value
    // up to and over 1) or Force As Alpha.
    expect(plain.alphaPath, isFalse);
    expect(look({'Render Constant Alpha': 1.0}).alphaPath, isTrue);
    expect(look({'Render Constant Alpha': 0.0}).alphaPath, isTrue);
    expect(look({'Render Constant Alpha': -1.0}).alphaPath, isFalse);
    expect(look({'Render Force As Alpha': true}).alphaPath, isTrue);
    expect(
      look({
        'Render Force As Alpha': true,
        'Render Depth Write': false,
        'Render Depth Write Alpha': true,
      }).blendDepthWrite,
      isFalse,
    );
  });
}
