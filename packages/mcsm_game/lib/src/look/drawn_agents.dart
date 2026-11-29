// Which agents the renderer sees each frame, and so whose skeletons it
// mixes ([EngineRules.skeletonsMixWhenDrawn]): Minecraft2.exe mixes a skeleton's pose only in the render step of
// a frame where its render object drew in the last frame or passes this
// frame's view test, so off-screen characters keep a stale pose, which
// Footsteps2 reads (formats/s2/frame.md "Skeletons mix only for drawn
// agents"). The same rule runs headless and in the player's sim, from the
// session's own state, so both agree with each other frame for frame.
import 'dart:collection';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_math/ucrt.dart' as ucrt;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:prismarine_jobs/prismarine_jobs.dart';
import 'package:prismarine_kept/prismarine_kept.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import 'runtime_frame_source.dart';

/// The frame's view test and the skeletons it lets mix.
class DrawnAgents {
  DrawnAgents(
    this.runtime, {
    required String slice,
    double Function()? aspect,
    bool Function(String agent)? hidden,
    CameraView? Function()? camera,
    String? Function()? scene,
  }) : _slice = slice,
       _aspect = aspect ?? (() => 16 / 9),
       _hidden = hidden ?? ((_) => false),
       _scene = scene,
       _source = RuntimeFrameSource(
         runtime,
         cameraView: camera ?? () => runtime.camera.current,
       );

  /// The shown scene, whose agents the view test sees (an episode slice
  /// tags every entry with its scene; null: the slice's main scene).
  final String? Function()? _scene;

  final Runtime runtime;
  final String _slice;
  final double Function() _aspect;

  /// Whether the game hid an agent (AgentHide reaches no property).
  final bool Function(String agent) _hidden;
  final RuntimeFrameSource _source;

  /// Agents (lower-cased) in the shown camera's view at the last render
  /// step, and those whose skeleton mixed there (in view then, or drawn
  /// the frame before).
  /// Kept sets, two for [inView] in turn (perf: two sets grown from empty
  /// and a lower-cased name per agent, a frame).
  KeptSet<String> inView = KeptSet<String>();
  KeptSet<String> _other = KeptSet<String>();
  final mixed = KeptSet<String>();

  /// The agents (lower-cased) whose skeletons [inView]'s agents draw with:
  /// each one's own, or the one it shares by `Render Share Skeleton With
  /// Agent`. A drawn sharer mixes its source's skeleton, an off-screen
  /// source included: in Minecraft2.exe the recap's crowd extra
  /// BeaconPerson24 moves with BeaconPerson12's handshake while
  /// BeaconPerson12 is out of view (formats/s2/frame.md "Skeletons mix only
  /// for drawn agents"). Kept sets in turn, as [inView]'s; derived from
  /// [inView], so a snapshot does not carry them.
  // alloc: once per session, kept from frame to frame
  KeptSet<String> _skeletons = KeptSet<String>();
  // alloc: once per session, kept from frame to frame
  KeptSet<String> _otherSkeletons = KeptSet<String>();

  /// [_skeletons] must be made again from [inView] (after [snapRead]).
  bool _skeletonsStale = false;

  /// Names lower-cased, once each.
  final _lower = <String, String>{};
  String _low(String name) => _lower[name] ??= name.toLowerCase();

  /// Whether a render step ran yet; before it every skeleton counts as
  /// mixed (the scene's first frame draws what it shows).
  bool ready = false;

  // alloc-cold: a diagnostics line now and then.
  /// Each mesh's stored box and sphere (min, max, centre, radius) by stem;
  /// [_noBox] when the slice has no bounds for it.
  /// Its caches' sizes, for the player's memory census (MCSM_MEM_LOG).
  String get census =>
      'bounds ${_bounds.length}, unions ${_unions.length}/${_unionOf.length}';

  final _bounds = <String, Float64List>{};

  /// Whether [agent]'s skeleton mixed in the last render step.
  bool mixedLast(String agent) => !ready || mixed.contains(_low(agent));

  /// Whether the renderer drew [agent] in the last render step (in view).
  bool drawnLast(String agent) => !ready || inView.contains(_low(agent));

  /// [drawnLast] made once (perf: a tear-off a frame).
  late final bool Function(String agent) inViewNow = drawnLast;

  /// Whether an agent the renderer drew in the last render step draws with
  /// [agent]'s skeleton ([_skeletons]): its own or a sharer's.
  bool skeletonDrawnLast(String agent) {
    if (!ready) return true;
    if (_skeletonsStale) _skeletonsFromInView();
    return _skeletons.contains(_low(agent));
  }

  /// [skeletonDrawnLast] made once, for the render step's mix of held
  /// skeletons (perf: a tear-off a frame).
  late final bool Function(String agent) skeletonInViewNow = skeletonDrawnLast;

  /// The render step's view test: every shown agent whose render object's
  /// box, the union of its meshes' stored boxes, reaches into the camera's
  /// frustum through its world after its root joint's skinning matrix, as
  /// the frame's camera views test it (mesh_draw_views.dart
  /// meshDrawInCameraView). An agent with a mesh the slice has no bounds
  /// for counts as in view.
  void update() {
    if (_scene case final s?) _source.scene = s();
    final cam = _source.camera;
    final now = _other..clear();
    final skeletons = _otherSkeletons..clear();
    if (_skeletonsStale) _skeletonsFromInView();
    final agents = _source.agents;
    _byName.clear();
    for (var i = 0; i < agents.length; i++) {
      _byName[agents[i].name] = agents[i];
    }
    if (cam != null) {
      final planes = _planes(cam);
      for (var i = 0; i < agents.length; i++) {
        final a = agents[i];
        if (!a.visible || a.meshes.isEmpty || _hidden(a.name)) continue;
        if (_agentInView(a, planes)) {
          now.add(_low(a.name));
          _addSkeletons(skeletons, a);
        }
      }
    }
    // The first pass mixes what drew last frame, the second what this
    // frame's test passes (formats/s2/frame.md "Skeletons mix only for
    // drawn agents").
    mixed
      ..clear()
      ..addAll(skeletons)
      ..addAll(_skeletons);
    _otherSkeletons = _skeletons;
    _skeletons = skeletons;
    _other = inView;
    inView = now;
    ready = true;
  }

  /// A frame RenderDelay holds: Minecraft2.exe's frame skips the whole
  /// render step (formats/s2/frame.md "Held frames"), so no skeleton mixes
  /// and nothing draws; what drew in the last drawn frame stays marked for
  /// the next step's first pass.
  void skip() {
    mixed.clear();
    ready = true;
  }

  /// Adds the skeletons [a] draws with to [into]: its own, and the one it
  /// shares when it names another agent's.
  void _addSkeletons(KeptSet<String> into, SceneAgent a) {
    into.add(_low(a.name));
    if (_source.skeletonSharedFrom(a) case final s?) into.add(_low(s));
  }

  // alloc-cold: once after a snapshot's restore.
  /// [_skeletons] made again from [inView] and the agents as they are now.
  void _skeletonsFromInView() {
    _skeletonsStale = false;
    _skeletons.clear();
    if (_scene case final s?) _source.scene = s();
    final agents = _source.agents;
    for (var i = 0; i < agents.length; i++) {
      final a = agents[i];
      if (inView.contains(_low(a.name))) _addSkeletons(_skeletons, a);
    }
  }

  /// The shown scene's agents by name at the last render step.
  // alloc: once per view test
  final _byName = KeptMap<String, SceneAgent>();

  /// 0.8 in float32.
  static final double _r80 = ucrt.r32(0.8);

  /// The point Minecraft2.exe's draw of probe-lit [agent] samples the
  /// Enlighten probes at (formats/s2/enlighten.md "Probe consumers"), into
  /// [out]: the origin of its `Render LightEnv Node` joint when its skeleton
  /// has one, else its render object's box (the union of its meshes')
  /// centre with y at 80 % of its height; either moved into the world by
  /// the agent's rotation and position, without its scale. False when the
  /// agent is not one of the shown scene's at the last render step or has
  /// no box (formats/s2/enlighten.md "Probe consumers").
  bool probePoint(String agent, Float64List out) {
    final a = _byName[agent];
    if (a == null) return false;
    final node = switch (a.keys('Render LightEnv Node')) {
      {r'$sym': final String s} => s,
      _ => null,
    };
    if (node == null || !_source.jointOrigin(a.name, node, out)) {
      final box = _unionOf[a.meshes] ??= _union(a.meshes) ?? _noBox;
      if (identical(box, _noBox)) return false;
      final x0 = ucrt.r32(box[0]), y0 = ucrt.r32(box[1]);
      final z0 = ucrt.r32(box[2]), x1 = ucrt.r32(box[3]);
      final y1 = ucrt.r32(box[4]), z1 = ucrt.r32(box[5]);
      out
        ..[0] = ucrt.r32(ucrt.r32(x1 + x0) * 0.5)
        ..[1] = ucrt.r32(ucrt.r32(ucrt.r32(y1 - y0) * _r80) + y0)
        ..[2] = ucrt.r32(ucrt.r32(z1 + z0) * 0.5);
    }
    // v + 2w(q × v) + 2 q × (q × v), then the position.
    final q = a.rotation, p = a.position;
    final x = out[0], y = out[1], z = out[2];
    final qx = q[0], qy = q[1], qz = q[2], qw = q[3];
    final tx = 2 * (qy * z - qz * y),
        ty = 2 * (qz * x - qx * z),
        tz = 2 * (qx * y - qy * x);
    out
      ..[0] = x + qw * tx + (qy * tz - qz * ty) + p[0]
      ..[1] = y + qw * ty + (qz * tx - qx * tz) + p[1]
      ..[2] = z + qw * tz + (qx * ty - qy * tx) + p[2];
    return true;
  }

  bool _agentInView(SceneAgent a, List<double> planes) {
    // `Render Cull` off: never culled, so drawn every frame it shows.
    if (a.keys('Render Cull') == false) return true;
    // By the mesh list itself first (a source keeps it while the agent's
    // keys hold): its stems joined made a string a frame (perf).
    final kept = _unionOf[a.meshes] ??= _union(a.meshes) ?? _noBox;
    final box = identical(kept, _noBox) ? null : kept;
    // The view world into scratch: the test reads it at once (perf).
    return box == null || boxInView(box, viewWorldOf(a, _viewWorld), planes);
  }

  /// [meshes]' union box (by their stems joined), null when one lacks
  /// bounds.
  Float64List? _union(List<String> meshes) {
    final key = meshes.join('\n');
    if (_unions.containsKey(key)) return _unions[key];
    final u = Float64List.fromList([
      double.infinity,
      double.infinity,
      double.infinity,
      -double.infinity,
      -double.infinity,
      -double.infinity,
    ]);
    for (final stem in meshes) {
      final b = _bounds[stem] ??= _readBounds(stem) ?? _noBox;
      if (identical(b, _noBox)) return _unions[key] = null;
      for (var c = 0; c < 3; c++) {
        u[c] = math.min(u[c], b[c]);
        u[3 + c] = math.max(u[3 + c], b[3 + c]);
      }
    }
    return _unions[key] = u;
  }

  /// Each mesh list's union box, by its stems; null when one lacks bounds.
  final _unions = <String, Float64List?>{};

  /// [_unions] by the list object ([_noBox]: no box).
  final _unionOf = HashMap<List<String>, Float64List>.identity();
  static final _noBox = Float64List(0);

  /// The shown camera's six frustum planes, from the view and projection
  /// the frame's BufferCamera holds.
  List<double> _planes(CameraState cam) {
    final view = CameraBufferView(
      rotation: cam.rotation,
      position: cam.position,
      fovY: cam.fovDegrees * math.pi / 240,
      near: cam.near,
      far: cam.far,
      aspect: _aspect(),
      width: 1280,
      height: 720,
    );
    final vp = matrixMultiply(
      viewMatrix(cam.rotation, cam.position),
      projectionMatrix(view),
    );
    return frustumPlanes(vp);
  }

  // alloc-cold: once per scene about to open
  /// Reads [stems]' bounds on [pool]'s background workers for the view
  /// tests to come (a scene about to open: the first render step after its
  /// open read ~0.15 s of heads for `adv_beaconTownDamaged`). Fills the
  /// cache only: the bounds are the file's either way.
  void readAhead(Iterable<String> stems, JobPool pool) {
    final want = [
      for (final s in stems.toSet())
        if (!_bounds.containsKey(s) && _readingAhead.add(s)) s,
    ];
    for (var at = 0; at < want.length; at += 64) {
      final part = want.sublist(at, math.min(at + 64, want.length));
      pool
          .run(
            _boundsJob(_slice, part),
            priority: JobPriority.background,
            label: 'mesh bounds',
          )
          .then((boxes) {
            for (var i = 0; i < part.length; i++) {
              _bounds[part[i]] ??= boxes[i] ?? _noBox;
            }
          }, onError: (Object _) {})
          .whenComplete(() => _readingAhead.removeAll(part));
    }
  }

  final _readingAhead = <String>{};

  /// The worker's half of [readAhead] (static: it must not capture this).
  static List<Float64List?> Function() _boundsJob(
    String dir,
    List<String> stems,
  ) =>
      () => [for (final s in stems) _boundsOf(dir, s)];

  Float64List? _readBounds(String stem) => _boundsOf(_slice, stem);

  /// A mesh's stored bounds from its glb's head (the binary chunk is not
  /// read).
  static Float64List? _boundsOf(String slice, String stem) {
    final f = File(sliceFile(slice, 'meshes/$stem.glb'));
    if (!f.existsSync()) return null;
    final raf = f.openSync();
    try {
      final head = raf.readSync(20);
      if (head.length < 20) return null;
      final n = ByteData.sublistView(head).getUint32(12, Endian.little);
      raf.setPositionSync(0);
      final s = MeshStreams.parse(raf.readSync(20 + n));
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
    inView
      ..clear()
      ..addAll(r.list(r.str));
    mixed
      ..clear()
      ..addAll(r.list(r.str));
    _skeletonsStale = true;
  }
}

final _viewWorld = Float32List(16);
