part of 'look_binding.dart';

class _Draw {
  _Draw(
    this.node,
    this.material,
    this.tt,
    this.statics,
    this.spec, {
    required this.agent,
    required this.group,
    required this.asset,
  }) {
    variants[asset] = material;
  }

  /// The depth layer that settles exact ties with a stage duplicate of its
  /// agent ([_LookLayers._assignCoplanarLayers]); 0 for most draws.
  int coplanarLayer = 0;
  final Node node;
  final String agent, group;

  /// The render-to-texture keys of its texture instance under [renderKeysOf]
  /// (an AgentLook's answers never change; perf: two keyed lookups per draw
  /// per frame, render_textures.dart).
  AgentLook? renderKeysOf;
  TextureRenderKeys? renderKeys;

  /// The primitive drawn: hidden while its diffuse texture's `- Visible`
  /// key is false (AgentLook.textureVisible).
  MeshPrimitive? prim;

  /// `Render 3D Alpha`'s depth pre-draw of [prim] (AgentLook.predrawsDepth):
  /// a second mesh component on [node], made the first time the set needs
  /// it and shown while it does; [preDepthWanted] is this update's answer.
  MeshComponent? preDepth;
  MeshPrimitive? preDepthPrim;
  Future<void>? preDepthLoading;
  bool preDepthWanted = false;

  /// The TtMesh material the set draws with now ([asset]); the set swaps
  /// between [variants] as its alpha mode moves between the opaque, blend
  /// and add paths (drawAlphaMode: the texture instance's Alpha Mode key,
  /// forced alpha).
  PreprocessedMaterial material;
  String asset;
  final variants = <String, PreprocessedMaterial>{};
  final loading = <String, Future<void>>{};
  final TtMaterial tt;

  /// The alpha mode it drew with last update (drawAlphaMode).
  int mode = 0;

  /// In the look's glow draws.
  bool inGlow = false;

  /// A variant finished loading: the next update swaps it in if it is
  /// still the one wanted.
  bool variantLoaded = false;

  /// The material constants last written (agent and scene keys, exposure).
  Map<String, Vector4> statics;

  /// The specular constants (agent keys × material) and whether the
  /// VAR_SPECULAR_LIGHT variant is on (it depends on the frame's slots).
  SpecParams spec;
  bool specOn = false;

  /// The emissive and diffuse maps (the glow mask's emissive variants), and
  /// the lightmap (a material swap binds them again).
  gpu.Texture? emissiveMap, diffuseMap, lightMap;

  /// The environment, normal or detail map (TtMesh's `aux_map`).
  gpu.Texture? auxMap;

  /// The diffuse sampler, and the texture stem the Shader* calls put on
  /// this set's instance (null: its own).
  gpu.SamplerOptions? diffuseSampler;
  String? shownTexture;

  /// The set's outline hull material, when the hull reads the diffuse
  /// alpha (VAR_ALPHA or ALPHA_TEST): it samples the texture the set shows.
  PreprocessedMaterial? hull;

  /// The texture stem the Shader* calls put on this set (null: its own).
  String? overrideTexture;

  /// ShaderHideTexture hid this set's instance.
  bool textureHidden = false;

  /// The render target its texture instance samples this frame
  /// (LookBinding.renderTextures), or null.
  RenderTexture? renderTarget;

  /// The agent look this set's texture keys were last read from, and what
  /// they were: an [AgentLook] is rebuilt when the agent's properties change
  /// and caches each key itself, so for the same look they can't differ.
  AgentLook? keysOf;
  int uvEpoch = 0, instanceEpoch = 0, emissiveEpoch = 0;

  /// The emissive texture's file name (null: none).
  late final String? emissiveFile = tt.emissive == null
      ? null
      : _file(tt.emissive!);

  /// [readKeys] read the texture instance's keys again for the same look
  /// (their epoch moved) since the update last looked.
  bool instanceRead = false;
  late Vector4 uvKeys;

  /// The diffuse texture matrix's 2×2 with [uvKeys] (`uv_rot`; identity
  /// without Rotate or Shear keys).
  late Vector4 uvRot;
  late Vector3 tintKeys;
  late bool visibleKey;
  late TextureInstanceKeys instanceKeys;
  late double emissiveKey;

  /// The detail map's texture matrix and `- Alpha` (sDetailAlpha) under
  /// [keysOf] ([detailParams]); identity and 0 without a detail map.
  int detailUvEpoch = 0, detailInstanceEpoch = 0;
  TextureMatrix detailMatrix = TextureMatrix.identity;
  double detailAlpha = 0;

  /// [readKeys] read new keys since the update last looked.
  bool keysRead = false;

  /// `<stem> - Texture` on the look (null: the set's own or its Shader*
  /// override, [overrideTexture], which changes on its own).
  String? lookTexture;

  /// Reads [look]'s texture keys for this set unless they were read from it.
  void readKeys(AgentLook look) {
    if (identical(keysOf, look)) {
      // The look stayed but this texture's UV keys or instance keys moved
      // (LookFrame.refresh).
      final epoch = look.textureTransformEpochOf(tt.diffuseTexture);
      if (uvEpoch != epoch) {
        uvEpoch = epoch;
        keysRead = true;
        uvKeys = look.textureTransform(tt.diffuseTexture);
        uvRot = look.textureRotation(tt.diffuseTexture);
      }
      final ie = look.textureInstanceEpochOf(tt.diffuseTexture);
      if (instanceEpoch != ie) {
        instanceEpoch = ie;
        instanceRead = true;
        instanceKeys = look.textureInstance(tt.diffuseTexture);
      }
      final ee = look.textureInstanceEpochOf(emissiveFile);
      if (emissiveEpoch != ee) {
        emissiveEpoch = ee;
        instanceRead = true;
        emissiveKey = look.emissiveIntensity(emissiveFile);
      }
      if (tt.detailTexture case final detail?) {
        // The glint's Move V moves every frame (written below without a
        // rebuild, as uv_xform); its Alpha goes through the inputs.
        final de = look.textureTransformEpochOf(detail);
        if (detailUvEpoch != de) {
          detailUvEpoch = de;
          keysRead = true;
          detailMatrix = look.textureMatrix(detail);
        }
        final di = look.textureInstanceEpochOf(detail);
        if (detailInstanceEpoch != di) {
          detailInstanceEpoch = di;
          instanceRead = true;
          detailAlpha = look.textureInstance(detail).alpha;
        }
      }
      return;
    }
    keysOf = look;
    uvEpoch = look.textureTransformEpochOf(tt.diffuseTexture);
    instanceEpoch = look.textureInstanceEpochOf(tt.diffuseTexture);
    emissiveEpoch = look.textureInstanceEpochOf(emissiveFile);
    keysRead = true;
    uvKeys = look.textureTransform(tt.diffuseTexture);
    uvRot = look.textureRotation(tt.diffuseTexture);
    tintKeys = look.textureDiffuse(tt.diffuseTexture);
    visibleKey = look.textureVisible(tt.diffuseTexture);
    instanceKeys = look.textureInstance(tt.diffuseTexture);
    emissiveKey = look.emissiveIntensity(emissiveFile);
    if (tt.detailTexture case final detail?) {
      detailUvEpoch = look.textureTransformEpochOf(detail);
      detailInstanceEpoch = look.textureInstanceEpochOf(detail);
      detailMatrix = look.textureMatrix(detail);
      detailAlpha = look.textureInstance(detail).alpha;
    }
    lookTexture =
        look.textureKey(tt.diffuseTexture) ?? look.textureKey(tt.diffuseFile);
  }

  // The last `/` or `\` separated part (perf: a split by a RegExp per draw
  // whenever a look was re-read).
  static String _file(String path) {
    final i = math.max(path.lastIndexOf('/'), path.lastIndexOf('\\'));
    return i < 0 ? path : path.substring(i + 1);
  }

  /// The set's glow this frame: the instance's Glow Intensity when ≥ 0, else
  /// mGlowIntensity (0x6a1fd0), × sVertexAlpha (the agent's × the
  /// instance's Alpha; REPORT-glow §2.1).
  double glow(AgentLook look) =>
      (instanceKeys.glow >= 0 ? instanceKeys.glow : tt.glowIntensity) *
      look.vertexAlpha *
      instanceKeys.alpha;
}

/// A triangle set's outline hull (converter 3g-r2) and its material.
/// An agent's bounds centre (_LookLayers._agentMid) and what it was
/// computed from: each node's world transform version and mesh.
class _KeptMid {
  _KeptMid(List<Node> nodes, this.mid)
    : versions = Int64List.fromList([
        // ignore: invalid_use_of_internal_member
        for (final n in nodes) n.worldTransformVersion,
      ]),
      meshes = [for (final n in nodes) n.mesh];
  final Vector3 mid;
  final Int64List versions;
  final List<Mesh?> meshes;

  bool matches(List<Node> nodes) {
    if (nodes.length != versions.length) return false;
    for (var i = 0; i < nodes.length; i++) {
      final n = nodes[i];
      // ignore: invalid_use_of_internal_member
      if (n.worldTransformVersion != versions[i] ||
          !identical(n.mesh, meshes[i])) {
        return false;
      }
    }
    return true;
  }
}

class _Outline {
  _Outline(this.agent, this.material, this.tt, this.prim, {this.set});
  final String agent;
  final PreprocessedMaterial material;
  final TtMaterial tt;

  /// Its set's draw, when the hull reads the diffuse alpha: the hull takes
  /// the set's sTextureMatrix (the VS's c12/c13) and texture.
  final _Draw? set;
  final uvXform = Vector4(1, 1, 0, 0), uvRot = Vector4(1, 0, 0, 1);

  /// The hull's primitive: hidden while the outline isn't drawn (perf: its
  /// vertex stage then collapses every vertex behind the camera, so it drew
  /// nothing, in every pass that took it).
  final MeshPrimitive prim;

  /// What its outline buffer was last written from (the look and whether
  /// it was shown), and its material constants (look, scene look, exposure,
  /// FX plane): the same inputs write the same values (perf: every hull's
  /// constants were rewritten every frame).
  AgentLook? bufferLook;
  bool? bufferShown;
  AgentLook? constantsLook;
  int constantsInstance = -1;
  SceneLook? constantsScene;
  double constantsExposure = double.nan;
  final constantsPlane = Vector4.zero();
}

class _Object {
  _Object(this.look);
  final LookObject look;

  /// The debug key of its packed constants ([LookBinding.debugPacked]).
  late final String id = '${look.agent}|${look.group}|${look.lightmapped}';
  final draws = <_Draw>[];
  Node? agentNode, lightEnvNode;

  /// The material constants' inputs last frame (fog, colours, alpha,
  /// exposure).
  List<Object?>? inputs;

  /// The agent look and the draw count [inputs] were built from.
  AgentLook? inputsLook;
  int inputsDraws = -1;

  /// This object's lighting constants last packed (reused while its
  /// lighting is unchanged; per object — a re-created runtime agent of the
  /// same name has its own materials to fill).
  Map<String, Vector4>? packed;

  /// The light-group state whose sphere this object lights by (shared with
  /// the agent's other object of the same group, lightmapped or not).
  late final _GroupBound bound;

  /// What its last update read (LookBinding._unchanged).
  _ObjectInputs? last;
}

class _ObjectInputs {
  AgentLook? look;
  SceneLook? scene;
  int textures = -1, group = -1;
  Int64List versions = Int64List(0);
}

/// A render object's light-group state's bounding sphere (state +0x98
/// centre, +0xa4 radius): every triangle set of the agent in that light
/// group, lightmapped or not. 0x69d9c0 zeroes it and merges each
/// material's sphere into it with 0x999ff0 (the material's own sphere is its
/// sets' merged by 0x69b0c0); 0x688350 then places the centre by the agent's
/// transform for the light gather (0x6b8ee0). We merge the sets in set order,
/// which is the same when each set has its own material.
class _GroupBound {
  final draws = <_Draw>[];

  /// The frame [center]/[radius] were last merged for.
  int frame = -1;
  final center = Vector3.zero();
  double radius = 0;
  final _c = Vector3.zero();

  /// The render object holds a skinned mesh (render object +0x334, set by
  /// 0x69c080 when any of its meshes has D3DMesh flag 0x800000, which
  /// 0x6a0ce4 copies to the mesh entry's +0x197): 0x688350 then scales the
  /// radius by 1.1f (0x6acb9c–0x6acbfc) [ORACLE: 35 of the first 60 TownFair
  /// spheres have it].
  bool deformable = false;
}

/// One look object (agent × light group × lightmapped) as the frame
/// recorder reads it: its lighting inputs and result ([look]), the constants
/// last packed for its materials, the materials themselves and whether any
/// of its draws is shown.
class LookObjectView {
  LookObjectView(
    this.look,
    this.agentNode,
    this.packed,
    this.materials, {
    required this.shown,
  });
  final LookObject look;
  final Node? agentNode;
  final Map<String, Vector4>? packed;
  final List<PreprocessedMaterial> materials;
  final bool shown;
}
