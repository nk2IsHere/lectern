import 'dart:typed_data';

import 'package:flutter_scene/scene.dart';
// Per-caster shadow maps reuse flutter_scene's own shadow-map encoder and
// frame transients (0.24.3 is pinned; research/2026-10-10/sp3e2/
// REPORT-shadow-feasibility.md §1c).
// ignore: implementation_imports
import 'package:flutter_scene/src/gpu/gpu.dart' as gpu;
// ignore: implementation_imports
import 'package:flutter_scene/src/render/frame_transients.dart'
    show rendererSubmissions, uniformTransients;
// ignore: implementation_imports
import 'package:flutter_scene/src/render/render_scene.dart' show RenderItem;
// ignore: implementation_imports
import 'package:flutter_scene/src/render/shadow_encoder.dart'
    show ShadowEncoder;
import 'package:mcsm_look/mcsm_look.dart';
import 'package:vector_math/vector_math.dart';

/// A receiving TtMesh material and its static shadow constants.
class _Receiver {
  _Receiver(this.agent, this.material, this.doublesided, this.intensity);
  final String agent;
  final PreprocessedMaterial material;
  final double doublesided, intensity;
}

/// One Cast-Shadow agent of the shadow light.
class _Caster {
  _Caster(this.agent, this.node);
  final String agent;
  final Node node;
  final items = <RenderItem>[];
  final skins = <Skin>[];
}

/// S1's per-caster shadow maps (research/2026-10-10/sp3e2/
/// REPORT-shadows-specular.md §1a–1b): for the type-3 light, one 1024²
/// orthographic depth map per caster, fitted to that caster's box, rendered
/// into a tile of a 3×3 r32Float atlas between `Scene.update` and
/// `Scene.render`. [info] holds each caster's flutter_scene world → (tile u,
/// tile v, light depth − bias′) rows plus its tile, for the receivers.
class TtShadows {
  TtShadows(this.light, Iterable<(String, Node)> casters, {this.warn})
    : _casters = [for (final (a, n) in casters) _Caster(a, n)],
      atlas = gpu.gpuContext.createTexture(
        gpu.StorageMode.devicePrivate,
        tiles * tile,
        tiles * tile,
        format: gpu.PixelFormat.r32Float,
        enableRenderTargetUsage: true,
        enableShaderReadUsage: true,
      ),
      _depth = gpu.gpuContext.createTexture(
        gpu.StorageMode.deviceTransient,
        tiles * tile,
        tiles * tile,
        format: gpu.gpuContext.defaultDepthStencilFormat,
        enableRenderTargetUsage: true,
        enableShaderReadUsage: false,
      ),
      _ring = [
        for (var i = 0; i < 3; i++)
          gpu.gpuContext.createTexture(
            gpu.StorageMode.hostVisible,
            4,
            16,
            format: gpu.PixelFormat.r32g32b32a32Float,
          ),
      ];

  /// The map size (S2 §1a: 1024 at quality level 0) and the atlas grid.
  static const tile = 1024;
  static const tiles = 3;

  /// B = Scale(s, s, 1): the map is drawn into texels [0, 1022)² (1-texel
  /// gutter, S2 §1a step 5).
  static const gutterScale = 1022 / 1024;

  final TtLight light;
  final void Function(String)? warn;
  final List<_Caster> _casters;
  final _receivers = <_Receiver>[];
  Vector4? _lastShadow;
  Vector3? _lastToward;
  final gpu.Texture atlas;
  final gpu.Texture _depth;
  final List<gpu.Texture> _ring;
  var _cursor = 0;
  var _collected = false;
  var _warnedOverflow = false;
  final _rows = Float32List(4 * 16 * 4);

  /// The casters drawn this frame.
  int count = 0;

  /// This frame's caster rows (sample matrix rows u, v, z; then the tile).
  gpu.Texture get info => _ring[_cursor];

  int get casters => _casters.length;
  int get receivers => _receivers.length;

  /// Whether any of [agent]'s materials receive (tests).
  bool receives(String agent) => _receivers.any((r) => r.agent == agent);

  /// Registers an opaque TtMesh material of [agent] that receives this
  /// light's shadows (S2 §1d) with its doublesided flag and
  /// sMaterialShadowIntensity; [atlas] and [randomLookup] are bound now.
  void addReceiver(
    String agent,
    PreprocessedMaterial m, {
    required bool doublesided,
    required double intensity,
    required gpu.Texture randomLookup,
  }) {
    final nearest = gpu.SamplerOptions(
      minFilter: gpu.MinMagFilter.nearest,
      magFilter: gpu.MinMagFilter.nearest,
      mipFilter: gpu.MipFilter.nearest,
      widthAddressMode: gpu.SamplerAddressMode.clampToEdge,
      heightAddressMode: gpu.SamplerAddressMode.clampToEdge,
    );
    m.parameters
      ..setTexture('tt_shadow_atlas', atlas, sampler: nearest)
      ..setTexture(
        'random_lookup',
        randomLookup,
        sampler: gpu.SamplerOptions(
          minFilter: gpu.MinMagFilter.nearest,
          magFilter: gpu.MinMagFilter.nearest,
          mipFilter: gpu.MipFilter.nearest,
          widthAddressMode: gpu.SamplerAddressMode.repeat,
          heightAddressMode: gpu.SamplerAddressMode.repeat,
        ),
      );
    _receivers.add(_Receiver(agent, m, doublesided ? 1 : 0, intensity));
  }

  /// The render size: sRandomLookup is read at screen pixel × 20 / size.
  void setScreen(double width, double height) {
    for (final r in _receivers) {
      r.material.parameters.setVec4(
        'shadow_screen',
        Vector4(20 / width, 20 / height, tile.toDouble(), 0),
      );
    }
  }

  int itemsOf(int i) => _casters[i].items.length;

  /// One frame's maps; call after `Scene.update` (transforms and joints are
  /// final) and before `Scene.render`.
  void render(Scene scene) {
    if (!_collected) {
      _collected = true;
      final items = scene.renderScene.items;
      for (final c in _casters) {
        c.items.addAll(items.where((it) => _under(it.sourceNode, c.node)));
        _skins(c.node, c.skins);
      }
    }
    count = 0;
    if (!light.on) {
      _push();
      return;
    }
    for (final c in _casters) {
      for (final s in c.skins) {
        s.flushJointsUpload();
      }
    }
    final cb = gpu.gpuContext.createCommandBuffer();
    final pass = cb.createRenderPass(
      gpu.RenderTarget.singleColor(
        gpu.ColorAttachment(texture: atlas, clearValue: Vector4(1, 1, 1, 1)),
        depthStencilAttachment: gpu.DepthStencilAttachment(
          texture: _depth,
          depthClearValue: 1.0,
        ),
      ),
    );
    // The light's travel direction (its rotation·(0,0,1), S2 §1a step 2).
    final travel = light.direction;
    for (final c in _casters) {
      if (!_visible(c.node) || c.items.isEmpty) continue;
      if (count == tiles * tiles) {
        if (!_warnedOverflow) {
          _warnedOverflow = true;
          warn?.call(
            'look: more than ${tiles * tiles} shadow casters; the '
            'rest are not drawn',
          );
        }
        break;
      }
      final corners = _corners(c);
      if (corners == null) continue;
      final fit = fitCaster(corners, travel, light.shadowBias);
      // flutter_scene world → Telltale (F) → light NDC, mirrored in x so the
      // winding (and culling) keeps flutter_scene's handedness (F flips it).
      final toNdc =
          Matrix4.diagonal3Values(-1, 1, 1) *
          fit.viewProj *
          Matrix4.diagonal3Values(1, 1, -1);
      const s = gutterScale;
      final raster = Matrix4.identity()
        ..setRow(0, Vector4(s, 0, 0, s - 1))
        ..setRow(1, Vector4(0, s, 0, 1 - s));
      final sample = Matrix4.identity()
        ..setRow(0, Vector4(0.5 * s, 0, 0, 0.5 * s))
        ..setRow(1, Vector4(0, -0.5 * s, 0, 0.5 * s))
        ..setRow(2, Vector4(0, 0, 1, -fit.biasDepth));
      final tx = count % tiles, ty = count ~/ tiles;
      pass.setViewport(
        gpu.Viewport(x: tx * tile, y: ty * tile, width: tile, height: tile),
      );
      final eye = (corners[0] + corners[7]) * 0.5;
      final enc = ShadowEncoder(
        pass,
        uniformTransients,
        raster * toNdc,
        Vector3(eye.x, eye.y, -eye.z),
        ShadowCasterFaces.front,
      );
      for (final it in c.items) {
        enc.submit(it);
      }
      enc.flush();
      final m = sample * toNdc;
      for (var r = 0; r < 3; r++) {
        final row = m.getRow(r);
        _rows.setAll((count * 4 + r) * 4, [row.x, row.y, row.z, row.w]);
      }
      _rows.setAll((count * 4 + 3) * 4, [tx.toDouble(), ty.toDouble(), 0, 0]);
      count++;
    }
    // A tracked submit: the transient arenas upload their staged blocks first.
    rendererSubmissions.submit(cb);
    _cursor = (_cursor + 1) % _ring.length;
    _ring[_cursor].overwrite(ByteData.sublistView(_rows));
    _push();
  }

  /// This frame's values to the receivers: the info texture always, the
  /// caster count, light intensity and direction when they change.
  void _push() {
    final shadow = Vector4(count.toDouble(), 1, light.intensity, 0);
    final toward = -light.direction;
    final shadowChanged = _lastShadow != shadow;
    final towardChanged = _lastToward != toward;
    _lastShadow = shadow;
    _lastToward = toward;
    final nearest = gpu.SamplerOptions(
      minFilter: gpu.MinMagFilter.nearest,
      magFilter: gpu.MinMagFilter.nearest,
      mipFilter: gpu.MipFilter.nearest,
    );
    for (final r in _receivers) {
      final p = r.material.parameters
        ..setTexture('tt_shadow_info', info, sampler: nearest);
      if (shadowChanged) {
        p.setVec4(
          'shadow',
          Vector4(count.toDouble(), 1, light.intensity, r.doublesided),
        );
      }
      if (towardChanged) {
        p.setVec4(
          'shadow_light',
          Vector4(toward.x, toward.y, toward.z, r.intensity),
        );
      }
    }
  }

  /// The caster's box corners in the Telltale frame: its items' world bounds
  /// and, for skinned meshes, every joint ±0.3 (the spike's rule;
  /// INFERRED until the exe's animated +0x31c bounds are traced).
  List<Vector3>? _corners(_Caster c) {
    Aabb3? box;
    for (final it in c.items) {
      final b = it.worldBounds;
      if (b == null) continue;
      box == null ? box = Aabb3.copy(b) : box.hull(b);
    }
    for (final s in c.skins) {
      for (final j in s.joints) {
        if (j == null) continue;
        final p = j.globalTransform.getTranslation();
        box ??= Aabb3.minMax(p.clone(), p.clone());
        box
          ..hullPoint(p - Vector3.all(0.3))
          ..hullPoint(p + Vector3.all(0.3));
      }
    }
    if (box == null) return null;
    final mn = box.min, mx = box.max;
    return [
      for (var i = 0; i < 8; i++)
        Vector3(
          i & 1 == 0 ? mn.x : mx.x,
          i & 2 == 0 ? mn.y : mx.y,
          // flutter_scene → Telltale: F = diag(1, 1, −1).
          -(i & 4 == 0 ? mn.z : mx.z),
        ),
    ];
  }

  static bool _visible(Node n) {
    Node? c = n;
    while (c != null) {
      if (!c.visible) return false;
      c = c.parent;
    }
    return true;
  }

  static bool _under(Object? n, Node root) {
    var c = n is Node ? n : null;
    while (c != null) {
      if (identical(c, root)) return true;
      c = c.parent;
    }
    return false;
  }

  static void _skins(Node n, List<Skin> out) {
    final s = n.skin;
    if (s != null && !out.contains(s)) out.add(s);
    for (final c in n.children) {
      _skins(c, out);
    }
  }
}
