part of 'bridge.dart';

extension _BridgeSpace on AudioBridge {
  /// [v] names an agent that exists now, or null.
  String? _agentNamed(Object? v) {
    if (v is! String || v.isEmpty) return null;
    return (agentLive?.call(v) ?? rt.slice.agent(v) != null) ? v : null;
  }

  /// The bottom scene's listener interface module (the scene's +0x3d0).
  String? _listenerModule() {
    final bottom = scenes?.bottom?.toLowerCase();
    for (final id in _listeners) {
      if (!_live(id)) continue;
      if (bottom == null || _sceneOf(id)?.toLowerCase() == bottom) return id;
    }
    return null;
  }

  (List<double>, List<double>, List<double>) _pose(String agent) {
    final m = rt.world.worldOf(agent).storage;
    return ([m[12], m[13], m[14]], [m[8], m[9], m[10]], [m[4], m[5], m[6]]);
  }

  /// The sound listener, each sound frame (see
  /// formats/telltale/sound-runtime.md, "The listener"): the listener agent is
  /// the camera's `Audio Listener Override`, else the listener interface's
  /// `Sound Listener - Listener Agent`, else the camera; the player origin the
  /// camera's `Audio Player Origin Override`, else the interface's `Sound
  /// Listener - Player Origin`, else none. A move past `Max Move Distance
  /// Before Lerp` (when > 0) glides over 0.25 s (dt capped at 0.05 s); smaller
  /// moves snap. FMOD gets the listener's position, forward = q·(0,0,1) and up
  /// = q·(0,1,0).
  void _updateListener(double dt) {
    final l = _listener;
    final cam = _camera;
    final iface = _listenerModule();
    const pre = 'Sound Listener - ';
    String? la, oa;
    if (cam != null) {
      la = _agentNamed(_value(cam, 'Audio Listener Override'));
      oa = _agentNamed(_value(cam, 'Audio Player Origin Override'));
    }
    if (iface != null) {
      la ??= _agentNamed(_value(iface, '${pre}Listener Agent'));
      oa ??= _agentNamed(_value(iface, '${pre}Player Origin'));
    }
    la ??= cam;
    final maxMove = iface == null
        ? 0.0
        : (_float(iface, '${pre}Max Move Distance Before Lerp') ?? 0);
    final maxMove2 = maxMove * maxMove;
    // What changes is sent at once (FMOD keeps the last listener).
    var glide = false;
    l
      ..originAgent = oa
      ..hasOrigin = oa != null;
    if (oa != null) {
      final (p, _, _) = _pose(oa);
      final d2 = AudioBridge._dist2(p, l.originTarget);
      if (d2 > 1e-4) {
        l.originTarget = p;
        if (maxMove > 0 && d2 > maxMove2) {
          glide = true;
        } else {
          l.originFrom = p;
          l.origin = p;
        }
      }
    }
    if (la != null) {
      final (p, f, u) = _pose(la);
      final d2 = AudioBridge._dist2(p, l.target);
      var turned = false;
      for (var i = 0; i < 3; i++) {
        if ((f[i] - l.targetForward[i]).abs() > 0.001 ||
            (u[i] - l.targetUp[i]).abs() > 0.001) {
          turned = true;
        }
      }
      if (d2 > 1e-4 || turned) {
        l
          ..target = p
          ..targetForward = f
          ..targetUp = u;
        if (maxMove > 0 && d2 > maxMove2) {
          glide = true;
        } else {
          l
            ..from = p
            ..position = p
            ..fromForward = f
            ..forward = f
            ..fromUp = u
            ..up = u;
        }
      }
    }
    if (glide) {
      l
        ..from = l.position
        ..fromForward = l.forward
        ..fromUp = l.up
        ..originFrom = l.origin
        ..timer = 0.25;
    }
    if (l.timer > 0) {
      l.timer = math.max(0, l.timer - math.min(dt, 0.05));
      final t = 1 - l.timer * 4;
      List<double> mix(List<double> a, List<double> b) => [
        for (var i = 0; i < 3; i++) a[i] + (b[i] - a[i]) * t,
      ];
      // The exe's quaternion blend as a blend of the axes [INF].
      l
        ..position = mix(l.from, l.target)
        ..forward = mix(l.fromForward, l.targetForward)
        ..up = mix(l.fromUp, l.targetUp)
        ..origin = mix(l.originFrom, l.originTarget);
    }
  }

  /// A channel's 3D attributes (see formats/telltale/sound-runtime.md, "3D" and
  /// "Player origin"): its record's agent's world position (an agent-less
  /// channel stays at the origin), moved by the player origin unless the
  /// event ignores it (the listener's direction to it, the origin's distance
  /// to it), sent to FMOD as the position relative to the listener: FMOD's
  /// listener frame has its x axis along forward × up [O: a source at +x
  /// of a listener facing +z with up +y plays left].
  void _spatial(_Channel ch, String? agent, double now) {
    if (!spatial || ch.snapshot || !ch.def.spatial) return;
    _spatialAt(
      ch,
      agent == null ? const [0.0, 0.0, 0.0] : _pose(agent).$1,
      now,
    );
  }

  /// [_spatial] for a channel at the world position [at] (a record with an
  /// explicit position: params +0x74 flag, +0x60).
  void _spatialAt(_Channel ch, List<double> at, double now) {
    if (!spatial || ch.snapshot || !ch.def.spatial) return;
    final l = _listener;
    var p = at;
    if (l.hasOrigin && !ignoresPlayerOrigin(ch.def)) {
      final o = l.origin, c = l.position;
      final dist = math.sqrt(AudioBridge._dist2(o, p));
      final v = [p[0] - c[0], p[1] - c[1], p[2] - c[2]];
      final len2 = v[0] * v[0] + v[1] * v[1] + v[2] * v[2];
      final inv = 1 / (len2 - 1e-20 >= 0 ? math.sqrt(len2) : 1.0);
      p = [for (var i = 0; i < 3; i++) c[i] + v[i] * inv * dist];
    }
    final f = l.forward, u = l.up, c = l.position;
    final r = [
      f[1] * u[2] - f[2] * u[1],
      f[2] * u[0] - f[0] * u[2],
      f[0] * u[1] - f[1] * u[0],
    ];
    final d = [p[0] - c[0], p[1] - c[1], p[2] - c[2]];
    double dot(List<double> a) => d[0] * a[0] + d[1] * a[1] + d[2] * a[2];
    final x = dot(r), y = dot(u), z = dot(f);
    final dist = math.sqrt(x * x + y * y + z * z);
    // FMOD changes the direction only when the source is off the listener's
    // vertical axis (see formats/telltale/fmod-runtime.md, "3D events").
    final az = x != 0 || z != 0 ? libm.atan2(x, z) * 180 / math.pi : ch.azimuth;
    // The event cone angle: between the event's forward and its direction
    // to the listener. GameApp.exe sends a zero forward, which FMOD reads as
    // its default +z [O: `SFX_furnaceFire_3D` reads 180 for an event at
    // +3 z of the listener, 90 at +3 x, 0 at −3 z, the same with a unit
    // forward]; 0 when the event sits on the listener [I].
    final cone = dist > 0
        ? libm.acos((-d[2] / dist).clamp(-1.0, 1.0)) * 180 / math.pi
        : 0.0;
    if (az == ch.azimuth && dist == ch.distance && cone == ch.cone) return;
    ch
      ..azimuth = az
      ..distance = dist
      ..cone = cone;
    sink.command(SetSpatial(ch.id, az, dist, cone), at: now);
  }

  /// The bottom scene's reverb interface module (the same scene the listener
  /// comes from): an episode has one per scene, and only the bottom scene's
  /// plays (see formats/telltale/sound-runtime.md, "Reverb").
  String? _reverbModule() {
    final bottom = scenes?.bottom?.toLowerCase();
    for (final id in _reverbs) {
      if (!_live(id)) continue;
      if (bottom == null || _sceneOf(id)?.toLowerCase() == bottom) return id;
    }
    return null;
  }

  void _updateReverb(_Reverb r, double now) {
    const pre = 'Sound Reverb - ';
    final module = _reverbModule();
    Object? name;
    if (_camera case final cam?) {
      final o = _value(cam, 'Audio Reverb Event Snapshot Override');
      if (AudioBridge._eventSym(o) != null) name = o;
    }
    if (module != null) name ??= _value(module, '${pre}Snapshot');
    final path = AudioBridge._eventSym(name) == null ? null : _eventPath(name);
    if (path != r.path) {
      if (r.channel case final old?) _stop(old, now);
      r
        ..path = path
        ..channel = null;
      final def = path == null ? null : _events[path];
      if (path != null && def == null) problem('no snapshot $path');
      if (def != null) {
        r.channel = _Channel(_id(), def, snapshot: true);
        sink.command(StartSnapshot(r.channel!.id, path!), at: now);
      }
    }
    if (r.channel case final ch?) {
      final v = module == null ? null : _float(module, '${pre}Intensity');
      _snapshotIntensity(ch, v ?? 1, now);
    }
  }
}
