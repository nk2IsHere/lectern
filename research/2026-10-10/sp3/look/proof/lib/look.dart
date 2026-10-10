// SP3 research proof: replaces flutter_scene's default PBR look with MCSM S1's "Mesh" effect,
// reconstructed from the disassembled t3fxpack (see the .fmat headers). Throwaway code.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_scene/fscene.dart';
import 'package:flutter_scene/gpu.dart' as gpu;
import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart';

import 'load.dart' show FileAssetBundle;
import 'paths.dart';

typedef Log = void Function(String message);

class MatInfo {
  MatInfo(this.glb);
  final String glb;
  String? lightmap;
  double hdrScale = 1;
  int alphaMode = 0;
  List<double> diffuseColor = const [1, 1, 1, 1];
  String? diffuseName; // texture stem, e.g. tile_leavesGreenB
}

/// glTF material name -> Telltale material data (from the GLB's material extras).
final materials = <String, MatInfo>{};

void collectGlbMaterials(String path, Uint8List b) {
  final bd = ByteData.sublistView(b);
  final len = bd.getUint32(12, Endian.little);
  final j = jsonDecode(utf8.decode(b.sublist(20, 20 + len))) as Map<String, dynamic>;
  final images = (j['images'] as List?) ?? const [];
  final textures = (j['textures'] as List?) ?? const [];
  for (final m in (j['materials'] as List?) ?? const []) {
    final name = m['name'] as String;
    final info = MatInfo(path);
    final extras = (m['extras'] as Map?) ?? const {};
    final tt = (extras['telltale'] as Map?) ?? const {};
    info.alphaMode = (tt['mAlphaMode'] as num?)?.toInt() ?? 0;
    final dc = tt['mDiffuseColor'] as List?;
    if (dc != null) info.diffuseColor = [for (final v in dc) (v as num).toDouble()];
    final lm = (extras['textures'] as Map?)?['lightmap'] as String?;
    if (lm != null && lm.endsWith('.png')) {
      info.lightmap = joinPath(dirOf(path), lm);
      final side = File(info.lightmap!.replaceAll(RegExp(r'\.png$'), '.json'));
      if (side.existsSync()) {
        final sj = jsonDecode(side.readAsStringSync()) as Map<String, dynamic>;
        info.hdrScale = (sj['hdrLightmapScale'] as num?)?.toDouble() ?? 1;
      }
    }
    final bct = (m['pbrMetallicRoughness'] as Map?)?['baseColorTexture'] as Map?;
    if (bct != null) {
      final src = textures[(bct['index'] as num).toInt()]['source'] as int;
      final uri = images[src]['uri'] as String;
      info.diffuseName = uri.split('/').last.replaceAll(RegExp(r'\.png$'), '');
    }
    materials[name] = info;
  }
}

class TtLight {
  TtLight(this.name, this.type, this.groups, this.color, this.minD, this.maxD, this.wrap);
  final String name;
  final int type; // 0 directional, 1 point, 2 ambient, 3 shadow-only (inferred from agent names)
  final Set<String> groups;
  final Vector3 color; // color * intensity * dimmer * diffuse intensity
  final double minD, maxD, wrap;
  Vector3 position = Vector3.zero();
  Vector3 toLight = Vector3(0, 1, 0); // directional: unit vector toward the light
}

Map<String, dynamic> _json(String path) =>
    jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

String _sym(dynamic v) => (v as Map)[r'$sym'] as String;

class Look {
  Look(this.slice, this.sceneName);
  final String slice, sceneName;
  late final Map<String, dynamic> manifest = _json(joinPath(slice, 'manifest.json'));
  late final Map<String, dynamic> sceneKeys =
      ((manifest['agents'] as List).first as Map)['keys'] as Map<String, dynamic>;

  // fog: Fog Near/Far Plane, Fog Color (rgb, a = max opacity), Fog Enabled.
  Vector4 get fogColor {
    final c = (sceneKeys['Fog Color'] as List).cast<num>();
    return Vector4(c[0].toDouble(), c[1].toDouble(), c[2].toDouble(), c[3].toDouble());
  }

  Vector4 get fogParams => Vector4(
    (sceneKeys['Fog Near Plane'] as num).toDouble(),
    (sceneKeys['Fog Far Plane'] as num).toDouble(),
    sceneKeys['Fog Enabled'] == true ? 1 : 0,
    0,
  );

  Vector3 get sceneAmbient {
    final c = (sceneKeys['Ambient Color'] as List).cast<num>();
    return Vector3(c[0].toDouble(), c[1].toDouble(), c[2].toDouble());
  }

  /// Per agent: texture-name -> light group (Render Lighting Groups in the scene record).
  /// Agents whose 'Fog Override settings' is on (their 'Fog Mesh Enabled' defaults to false in
  /// module_renderable.prop, so they are unfogged unless the agent turns it on).
  final fogOverride = <String>{};

  late final Map<String, Map<String, String>> agentGroups = () {
    final scene = _json(joinPath(slice, 'json/scene/$sceneName.scene.json'));
    final out = <String, Map<String, String>>{};
    for (final a in (scene['root'][r'$extra']['agents'] as List)) {
      final props = a['mAgentSceneProps']['props'] as List;
      for (final p in props) {
        if ((p['key'] as Map)['name'] == 'Fog Override settings' && p['value'] == true) {
          fogOverride.add(a['mAgentName'] as String);
        }
        if ((p['key'] as Map)['name'] != 'Render Lighting Groups') continue;
        final m = <String, String>{};
        for (final e in (p['value'] as Map)[r'$map'] as List) {
          final k = (e[0] as Map)['name'] as String? ?? _sym(e[0]);
          m[k] = _sym(e[1]);
        }
        out[a['mAgentName'] as String] = m;
      }
    }
    return out;
  }();

  late final List<TtLight> lights = [
    for (final a in (manifest['agents'] as List).cast<Map<String, dynamic>>())
      if (a['kind'] == 'light' && (a['keys'] as Map)['Light Turned On'] == true) _light(a),
  ];

  TtLight _light(Map<String, dynamic> a) {
    final k = a['keys'] as Map<String, dynamic>;
    final c = (k['Light Color'] as List).cast<num>();
    final s = (k['Light Intensity'] as num) * (k['Light Dimmer'] as num) *
        (k['Light Intensity Diffuse'] as num);
    return TtLight(
      a['name'] as String,
      (k['Light Type'] as Map)['mLightType'] as int,
      {for (final g in k['Light Groups'] as List) _sym(g)},
      Vector3(c[0] * s.toDouble(), c[1] * s.toDouble(), c[2] * s.toDouble()),
      (k['Light Min Distance'] as num).toDouble(),
      (k['Light Max Distance'] as num).toDouble(),
      (k['Light Wrap Around'] as num).toDouble(),
    );
  }

  static const defaultGroup = '4da51cb93be70ba1'; // crc64("default")

  Future<void> apply(Scene scene, Node root, {required Log log}) async {
    // Place lights from the realized nodes (attachments and the .fscene mirror already applied).
    for (final l in lights) {
      final n = root.getChildByName(l.name);
      if (n == null) continue;
      final g = n.globalTransform;
      l.position = g.getTranslation();
      // Telltale local +Z = toward the light; .fscene mirror makes that local -Z.
      l.toLight = (g.getRotation() * Vector3(0, 0, -1))..normalize();
    }
    scene.toneMapping = ToneMappingMode.linear;
    scene.exposure = 1.0;
    if (Platform.environment['LOOK_KEEPENV'] == null) scene.environment = EnvironmentMap.empty();

    final bundle = FileAssetBundle();
    final lightmaps = <String, gpu.Texture>{};
    final nearest = <gpu.Texture, gpu.SamplerOptions>{};
    var lm = 0, vl = 0, skipped = 0;
    Future<void> walk(Node n, String? agent) async {
      for (final c in n.getComponents<ForeignComponent>()) {
        if (c.spec.type == 'telltale.agent') agent = n.name;
      }
      final mesh = n.mesh;
      if (mesh != null) {
        for (final prim in mesh.primitives) {
          final old = prim.material;
          if (Platform.environment['LOOK_NOSWAP'] != null) continue;
          final info = materials[old.name];
          if (info == null || old is! PhysicallyBasedMaterial || info.alphaMode == 1 ||
              info.alphaMode >= 5) {
            skipped++;
            continue;
          }
          final diffuse = old.baseColorTexture?.sampledTexture;
          final alphaTest = info.alphaMode >= 2 && info.alphaMode <= 4;
          final sampler = gpu.SamplerOptions(
            minFilter: gpu.MinMagFilter.nearest,
            magFilter: gpu.MinMagFilter.nearest,
            mipFilter: gpu.MipFilter.nearest,
            widthAddressMode: gpu.SamplerAddressMode.repeat,
            heightAddressMode: gpu.SamplerAddressMode.repeat,
          );
          final PreprocessedMaterial m;
          if (info.lightmap != null) {
            m = await loadFmatMaterial('assets/materials/telltale_lightmap.fmat');
            final t = lightmaps[info.lightmap!] ??= (await Texture2D.fromAsset(
              info.lightmap!,
              content: TextureContent.data,
              sampling: const TextureSampling(mipmaps: false, addressMode: gpu.SamplerAddressMode.clampToEdge),
              bundle: bundle,
            )).sampledTexture!;
            m.parameters.setTexture('light_map', t,
                sampler: gpu.SamplerOptions(
                  minFilter: gpu.MinMagFilter.linear,
                  magFilter: gpu.MinMagFilter.linear,
                  widthAddressMode: gpu.SamplerAddressMode.clampToEdge,
                  heightAddressMode: gpu.SamplerAddressMode.clampToEdge,
                ));
            m.parameters.setVec4('lm_params', Vector4(info.hdrScale, alphaTest ? 1 : 0, 1, Platform.environment['LOOK_RED'] == null ? 0 : 1));
            m.parameters.setVec4('vertex_light', Vector4(sceneAmbient.x, sceneAmbient.y, sceneAmbient.z, 0));
            lm++;
          } else {
            m = await loadFmatMaterial('assets/materials/telltale_unlit_ambient.fmat');
            m.parameters.setVec4('params', Vector4(alphaTest ? 1 : 0, 1, 0, 0));
            _setLights(m, agent, info, n);
            vl++;
          }
          if (diffuse != null) m.parameters.setTexture('diffuse_map', diffuse, sampler: sampler);
          final dc = info.diffuseColor;
          m.parameters.setVec4('diffuse_color', Vector4(dc[0], dc[1], dc[2], dc[3]));
          m.parameters.setVec4('fog_color', fogColor);
          agentGroups; // populates fogOverride
          m.parameters.setVec4('fog_params',
              fogOverride.contains(agent) ? (fogParams..z = 0) : fogParams);
          m.doubleSided = old.doubleSided;
          prim.material = m;
        }
      }
      for (final c in n.children) {
        await walk(c, agent);
      }
    }

    await walk(root, null);
    nearest.clear();
    log('telltale look: $lm lightmapped, $vl vertex-lit, $skipped kept (blend/additive/unknown); '
        '${lights.length} lights');
  }

  void _setLights(PreprocessedMaterial m, String? agent, MatInfo info, Node node) {
    final map = agent == null ? null : agentGroups[agent];
    final groups = <String>{};
    if (map != null && map.isNotEmpty) {
      final g = info.diffuseName == null ? null : map['${info.diffuseName}.d3dtx'];
      if (g != null) {
        groups.add(g);
      } else {
        groups.addAll(map.values);
      }
    } else {
      groups.add(defaultGroup);
    }
    final center = node.globalTransform.getTranslation();
    var ambient = sceneAmbient.clone();
    final cands = <(double, TtLight)>[];
    for (final l in lights) {
      if (l.groups.intersection(groups).isEmpty) continue;
      if (l.type == 2) {
        ambient += l.color;
      } else if (l.type == 0 || l.type == 1) {
        final d = l.type == 0 ? 0.0 : (l.position - center).length;
        cands.add((l.color.length * _att(l, d), l));
      }
    }
    cands.sort((a, b) => b.$1.compareTo(a.$1));
    final px = Vector4.zero(), py = Vector4.zero(), pz = Vector4.zero();
    final r = Vector4.zero(), gg = Vector4.zero(), b = Vector4.zero();
    final a0 = Vector4.all(1), a1 = Vector4.zero(), ws = Vector4.all(1), wb = Vector4.zero();
    for (var i = 0; i < math.min(4, cands.length); i++) {
      final l = cands[i].$2;
      final p = l.type == 0 ? center + l.toLight * 1e5 : l.position;
      px[i] = p.x; py[i] = p.y; pz[i] = p.z;
      r[i] = l.color.x; gg[i] = l.color.y; b[i] = l.color.z;
      if (l.type == 1 && l.maxD > l.minD) {
        a1[i] = -1 / (l.maxD - l.minD);
        a0[i] = l.maxD / (l.maxD - l.minD);
      }
      ws[i] = 1 / (1 + l.wrap);
      wb[i] = l.wrap / (1 + l.wrap);
    }
    m.parameters
      ..setVec4('ambient', Vector4(ambient.x, ambient.y, ambient.z, 0))
      ..setVec4('light_px', px)..setVec4('light_py', py)..setVec4('light_pz', pz)
      ..setVec4('light_r', r)..setVec4('light_g', gg)..setVec4('light_b', b)
      ..setVec4('light_att0', a0)..setVec4('light_att1', a1)
      ..setVec4('light_wrap_scale', ws)..setVec4('light_wrap_bias', wb);
  }

  double _att(TtLight l, double d) {
    if (l.type != 1 || l.maxD <= l.minD) return 1;
    final a = ((l.maxD - d) / (l.maxD - l.minD)).clamp(0.0, 1.0);
    return a * a;
  }
}
