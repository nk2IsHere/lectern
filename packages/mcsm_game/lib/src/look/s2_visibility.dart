// Which agents S2's renderer sees each frame, and so whose skeletons it
// mixes: Minecraft2.exe mixes a skeleton's pose only in the render step of
// a frame where its render object drew in the last frame or passes this
// frame's view test, so off-screen characters keep a stale pose, which
// Footsteps2 reads (formats/s2/frame.md "Skeletons mix only for drawn
// agents"). The same rule runs headless and in the player's sim, from the
// session's own state, so both agree with each other frame for frame.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:mcsm_snap/mcsm_snap.dart';

import 's2_frame_source.dart';

/// The frame's view test and the skeletons it lets mix.
class S2Visibility {
  S2Visibility(
    this.runtime, {
    required String meshDir,
    double Function()? aspect,
    bool Function(String agent)? hidden,
  }) : _meshDir = meshDir,
       _aspect = aspect ?? (() => 16 / 9),
       _hidden = hidden ?? ((_) => false),
       _source = S2RuntimeFrameSource(
         runtime,
         cameraView: () => runtime.camera.current,
       );

  final Runtime runtime;
  final String _meshDir;
  final double Function() _aspect;

  /// Whether the game hid an agent (AgentHide reaches no property).
  final bool Function(String agent) _hidden;
  final S2RuntimeFrameSource _source;

  /// Agents (lower-cased) in the shown camera's view at the last render
  /// step, and those whose skeleton mixed there (in view then, or drawn
  /// the frame before).
  var inView = <String>{};
  var mixed = <String>{};

  /// Whether a render step ran yet; before it every skeleton counts as
  /// mixed (the scene's first frame draws what it shows).
  bool ready = false;

  /// Each mesh's stored box and sphere (min, max, centre, radius) by stem;
  /// null when the slice has no bounds for it.
  final _bounds = <String, Float64List?>{};

  /// Whether [agent]'s skeleton mixed in the last render step.
  bool mixedLast(String agent) => !ready || mixed.contains(agent.toLowerCase());

  /// Whether the renderer drew [agent] in the last render step (in view).
  bool drawnLast(String agent) =>
      !ready || inView.contains(agent.toLowerCase());

  /// The render step's view test: every shown agent with a mesh whose box
  /// and sphere reach into the camera's frustum. An agent with a mesh the
  /// slice has no bounds for counts as in view.
  void update() {
    final cam = _source.camera;
    final now = <String>{};
    if (cam != null) {
      final planes = _planes(cam);
      for (final a in _source.agents) {
        if (!a.visible || a.meshes.isEmpty || _hidden(a.name)) continue;
        if (_agentInView(a, planes)) now.add(a.name.toLowerCase());
      }
    }
    // The first pass mixes what drew last frame, the second what this
    // frame's test passes (formats/s2/frame.md "Skeletons mix only for
    // drawn agents").
    mixed = {...now, ...inView};
    inView = now;
    ready = true;
  }

  bool _agentInView(S2SceneAgent a, List<double> planes) {
    for (final stem in a.meshes) {
      if (a.keys('Mesh $stem - Visible') == false) continue;
      final b = _bounds.putIfAbsent(stem, () => _readBounds(stem));
      if (b == null) return true;
      final w = a.world;
      double axis(int r) => math.sqrt(
        w[r * 4] * w[r * 4] +
            w[r * 4 + 1] * w[r * 4 + 1] +
            w[r * 4 + 2] * w[r * 4 + 2],
      );
      final scale = math.max(axis(0), math.max(axis(1), axis(2)));
      final x = b[6], y = b[7], z = b[8];
      final centre = [
        x * w[0] + y * w[4] + z * w[8] + w[12],
        x * w[1] + y * w[5] + z * w[9] + w[13],
        x * w[2] + y * w[6] + z * w[10] + w[14],
      ];
      if (s2SphereInFrustum(planes, centre, b[9] * scale) &&
          s2BoxInView(b.sublist(0, 6), w, planes)) {
        return true;
      }
    }
    return false;
  }

  /// The shown camera's six frustum planes, from the view and projection
  /// the frame's BufferCamera holds.
  List<double> _planes(S2CameraState cam) {
    final view = S2CameraView(
      rotation: cam.rotation,
      position: cam.position,
      fovY: cam.fovDegrees * math.pi / 240,
      near: cam.near,
      far: cam.far,
      aspect: _aspect(),
      width: 1280,
      height: 720,
    );
    final vp = s2MatrixMultiply(
      s2ViewMatrix(cam.rotation, cam.position),
      s2ProjectionMatrix(view),
    );
    return s2FrustumPlanes(vp);
  }

  /// A mesh's stored bounds from its `.s2vtx` header (the payload is not
  /// read).
  Float64List? _readBounds(String stem) {
    final f = File('$_meshDir/$stem.s2vtx');
    if (!f.existsSync()) return null;
    final raf = f.openSync();
    try {
      final head = raf.readSync(12);
      if (head.length < 12) return null;
      final n = ByteData.sublistView(head).getUint32(8, Endian.little);
      raf.setPositionSync(0);
      final s = S2MeshStreams.parse(raf.readSync(12 + n));
      final box = s.boundingBox, sphere = s.boundingSphere;
      if (box == null || sphere == null) return null;
      return Float64List.fromList([...box, ...sphere]);
    } on FormatException {
      return null;
    } finally {
      raf.closeSync();
    }
  }

  void snapWrite(SnapWriter w) {
    w.boolean(ready);
    for (final set in [inView, mixed]) {
      final names = set.toList()..sort();
      w.list(names, w.str);
    }
  }

  void snapRead(SnapReader r) {
    ready = r.boolean();
    inView = {for (final s in r.list(r.str)) s};
    mixed = {for (final s in r.list(r.str)) s};
  }
}
