part of 'look_passes.dart';

// The soft clouds of the corrections of the original games
// (mesh/mesh_cloud_soft.frag). They take the place of S1's block clouds, whose
// boxes show as flat sheets and wedges.

/// The start of the names of the textures of S1's block clouds.
const _cloudTextures = 'tile_clouds';

/// The densest mist, whose solid side hides all but this share.
const _cloudDensest = 0.985;

/// The longest way of the view through the mist in shares of the usual
/// thickness.
const _cloudReach = 12.0;

/// A cloud layer's part in one view with the block `CloudSlab` of its draw.
final class _CloudSet {
  // alloc-cold: once per set of clouds and view.
  _CloudSet(String key, this.layer, this.joint, this.agent, this.jointKey)
    : role = FrameRole('CloudSlab $key');
  final _CloudLayer layer;

  /// The part's joint of a skinned layer in the block [jointKey]. The object of
  /// an unskinned one is that of [agent].
  final int joint;
  final String agent;
  final Uint8List? jointKey;
  final FrameRole role;
  final block = Float32List(4 * 6);
  late final Uint8List bytes = block.buffer.asUint8List();
}

/// The soft clouds of a builder.
final class _CloudState {
  // alloc-cold: once per builder.
  _CloudState();

  /// The layers by mesh, null for a mesh that is none.
  final layers = <String, _CloudLayer?>{};

  /// The clouds of the draws, and the maps of their draws by the shipped ones.
  final sets = Expando<_CloudSet>('clouds');
  final textures = Expando<Map<String, TextureRef>>('cloud textures');
  final samplers = Expando<Map<int, SamplerState>>('cloud samplers');
  final world = Matrix4.zero();
}

final _cloudStates = Expando<_CloudState>('soft clouds');

/// A cloud layer's image, the joint of each of its parts and the absorption of
/// its mist.
typedef _CloudLayer = ({
  CloudShape shape,
  TextureRef image,
  List<int> joints,
  double mist,
});

const _cloudSampler = SamplerState(
  mipLinear: false,
  address: ['clamp', 'clamp', 'clamp'],
);

extension _TtClouds on LookPasses {
  // alloc: once per builder
  _CloudState get _clouds => _cloudStates[this] ??= _CloudState();

  /// The cloud layer whose part the set [mesh] with the texture [diffuse] and
  /// the blend [kind] is, or null for another set and in a game without the
  /// corrections.
  _CloudLayer? _cloudLayerOf(
    String mesh,
    TextureRef diffuse,
    DrawBlend kind,
    bool fixes,
  ) {
    if (!fixes ||
        kind != DrawBlend.blend ||
        diffuse is! FileTexture ||
        !diffuse.stem.startsWith(_cloudTextures)) {
      return null;
    }
    final layers = _clouds.layers;
    // alloc: once per set of clouds made anew
    final stem = mesh.substring(0, mesh.lastIndexOf('#'));
    if (layers.containsKey(stem)) return layers[stem];
    return layers[stem] = _newCloudLayer(stem);
  }

  // alloc-cold: once per cloud mesh.
  _CloudLayer? _newCloudLayer(String stem) {
    final file = stem.contains('/') ? '$stem.glb' : 'meshes/$stem.glb';
    final from = sliceGameFile(slice, file);
    if (from == null) return null;
    final glb = GlbSource.of(from);
    final parts = <CloudPart>[], joints = <int>[];
    while (true) {
      final corners = glb.cornersOf(parts.length);
      if (corners == null) break;
      final colours = glb.cornerColours(parts.length);
      if (colours == null) return null;
      final joint = glb.cornerJoints(parts.length);
      joints.add(joint == null || joint.isEmpty ? -1 : joint[0].toInt());
      parts.add((corners: corners, colours: colours));
    }
    final shape = CloudShape.of(parts);
    if (shape == null) return null;
    return (
      shape: shape,
      image: ConstantTexture(
        'R8G8B8A8_UNORM',
        shape.texels,
        width: shape.width,
        height: shape.height,
      ),
      joints: joints,
      mist: _cloudMist(shape),
    );
  }

  /// The textures of a cloud set with those of its shipped draw.
  Map<String, TextureRef> _cloudTexturesOf(
    Map<String, TextureRef> shipped,
    _CloudLayer layer,
  ) =>
      // alloc: once per set of clouds
      _clouds.textures[shipped] ??= {...shipped, 'cloud_shape': layer.image};

  /// The samplers of a cloud set with those of its shipped draw.
  Map<int, SamplerState> _cloudSamplersOf(Map<int, SamplerState> shipped) =>
      // alloc: once per set of clouds
      _clouds.samplers[shipped] ??= {...shipped, 5: _cloudSampler};

  // alloc-cold: once per set of clouds and view.
  /// The part [mesh] of [layer] that [agent] shows, whose block the draw binds.
  /// [_placeClouds] gives it in every frame. A skinned part has the joints of
  /// the block [jointKey].
  _CloudSet _cloudSetOf(
    String agent,
    String mesh,
    _CloudLayer layer,
    Uint8List? jointKey,
  ) => _CloudSet(
    '$_view $agent $mesh',
    layer,
    layer.joints[int.parse(mesh.substring(mesh.lastIndexOf('#') + 1))],
    agent,
    jointKey,
  );

  /// Places the clouds among [draws] in this frame.
  void _placeClouds(List<(double, DrawPlan)> draws) {
    final sets = _clouds.sets, world = _clouds.world;
    for (var i = 0; i < draws.length; i++) {
      final set = sets[draws[i].$2];
      if (set != null) _placeCloud(set, world);
    }
  }

  void _placeCloud(_CloudSet set, Matrix4 world) {
    final key = set.jointKey;
    final Float32List? from;
    var at = 0;
    if (key == null) {
      from = _agentObjects[_view]?[set.agent]?.object;
    } else {
      from = _jointRoles[key]?.floats;
      at = set.joint * 16;
    }
    if (from == null) return;
    final m = world.storage;
    for (var k = 0; k < 16; k++) {
      m[k] = from[at + k];
    }
    // alloc: the argument of dart:math's functions is a num
    final wide = math.sqrt(m[0] * m[0] + m[1] * m[1] + m[2] * m[2]);
    if (world.invert() == 0) return;
    final b = set.block, shape = set.layer.shape;
    for (var row = 0; row < 3; row++) {
      for (var c = 0; c < 4; c++) {
        b[row * 4 + c] = m[c * 4 + row];
      }
    }
    final across = shape.texel * shape.width, down = shape.texel * shape.height;
    // The meshes that the programs read are mirrored in z.
    b[12] = 1 / across;
    b[13] = -1 / down;
    b[14] = -shape.x / across;
    b[15] = -shape.z / down;
    b[16] = shape.low;
    b[17] = shape.spread;
    b[18] = shape.thickest;
    b[19] = set.layer.mist;
    b[20] = shape.up ? 1 : -1;
    b[21] = shape.wide ? 0 : 1;
    b[22] = _cloudReach * shape.usual;
    b[23] = wide;
    giveRole(_frameBlocks, set.role, _slots.roleCopy(set.role, set.bytes));
  }

  // alloc-cold: once per cloud mesh.
  /// The absorption over one unit of the mesh with which a cloud of the usual
  /// thickness hides as much as its shipped solid side does.
  static double _cloudMist(CloudShape shape) {
    final clear = 1 - math.min<double>(shape.alpha, _cloudDensest);
    // The mean density of a column is about 0.45 of the densest place.
    return -libm.log(clear) / (0.45 * shape.usual);
  }
}
