import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart';

import '../frame_source.dart';
import 'effect_passes.dart';

/// Sampler_sEnlightenMap's sampler: linear, wrapping in u and v. [ORACLE2
/// ep204 Fred Town basement: the one sampler every draw that samples a map
/// binds and no other draw does]
const enlightenSampler = SamplerState(
  address: ['wrap', 'wrap', 'clamp'],
  maxLod: 15.99609375,
);

/// The frame's Enlighten map of system [system] (16 hex digits, as `Render
/// Scene Enlighten Data` names it): a two-layer RGBA8 target the runner
/// fills with this frame's solve at the frame's start (TargetSpec.initial),
/// as the exe's solve job writes the system's texture before the frame's
/// draws (formats/s2/enlighten.md "Output", "Frame alignment"). Null when
/// the frame's source has no such system this frame (no Enlighten data, or
/// Enlighten off), and then the exe binds no map.
TargetTexture? enlightenMap(BuildFrame f, String system) {
  final maps = (f.memory.passMemo[_slot] ?? _newMaps(f)) as _EnlightenMaps;
  if (!identical(maps.frame, f)) maps.begin(f);
  return maps.bySystem[system];
}

const _slot = 'enlighten maps';

// alloc-cold: once per frame memory
Object _newMaps(BuildFrame f) => f.memory.passMemo[_slot] = _EnlightenMaps();

/// The maps of the last frame asked, kept from frame to frame.
final class _EnlightenMaps {
  Object? frame;
  final bySystem = <String, TargetTexture>{};

  /// Each map's texels copied in three turns, as the frame's other role
  /// bytes are: a plan the runner records later than the next frame's build
  /// still reads its own frame's solve.
  final _copies = <List<Uint8List?>>[];
  int _turn = 0;

  void begin(BuildFrame f) {
    frame = f;
    bySystem.clear();
    final source = f.source;
    if (source is! EnlightenSource) return;
    final maps = (source as EnlightenSource).enlightenMaps;
    if (maps.isEmpty) return;
    _turn = (_turn + 1) % 3;
    for (var i = 0; i < maps.length; i++) {
      final m = maps[i];
      final name = _names.length > i ? _names[i] : _name(i);
      final spec = _specOf(name, m.width, m.height);
      f.context
        ..target(name, spec)
        ..role(_roleOf(name), _copy(i, m.texels));
      bySystem[m.system] = _textures[name] ?? _texture(name);
    }
  }

  Uint8List _copy(int i, Uint8List texels) {
    if (_copies.length <= i) _grow(i);
    final ring = _copies[i];
    final b = ring[_turn];
    if (b != null && b.length == texels.length) return b..setAll(0, texels);
    return _fresh(ring, texels);
  }

  // alloc-cold: a system index's ring, once
  void _grow(int i) {
    while (_copies.length <= i) {
      _copies.add(List<Uint8List?>.filled(3, null));
    }
  }

  // alloc-cold: a map's copy, once per size and turn
  Uint8List _fresh(List<Uint8List?> ring, Uint8List texels) =>
      ring[_turn] = Uint8List.fromList(texels);
}

/// Target names by system index, made once.
final _names = <String>[];

// alloc-cold: once per system index
String _name(int i) {
  while (_names.length <= i) {
    _names.add('enlightenMap${_names.length}');
  }
  return _names[i];
}

final _roles = <String, FrameRole>{};
FrameRole _roleOf(String name) => _roles[name] ?? _newRole(name);

// alloc-cold: once per map name
FrameRole _newRole(String name) => _roles[name] = FrameRole(name);

final _textures = <String, TargetTexture>{};

// alloc-cold: once per map name
TargetTexture _texture(String name) =>
    _textures[name] = TargetTexture(name, layers: 2);

/// A map's target spec, kept while its size holds (the codec and the
/// runner make the target again only when the spec changes).
final _specs = <String, TargetSpec>{};

TargetSpec _specOf(String name, int w, int h) {
  final had = _specs[name];
  if (had != null && had.width == w && had.height == h) return had;
  return _newSpec(name, w, h);
}

// alloc-cold: a system's map at a new size (a scene's open)
TargetSpec _newSpec(String name, int w, int h) => _specs[name] = TargetSpec(
  w,
  h,
  'R8G8B8A8_UNORM',
  layers: 2,
  initial: _roleOf(name).block,
);
