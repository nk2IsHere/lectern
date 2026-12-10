import 'dart:collection';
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

  /// Each map's texels in a ring of three copies, as the frame's other role
  /// bytes are: a plan the runner records later than the next frame's build
  /// still reads its own frame's solve.
  final _copies = <_MapCopies>[];

  void begin(BuildFrame f) {
    frame = f;
    bySystem.clear();
    final source = f.source;
    if (source is! EnlightenSource) return;
    final maps = (source as EnlightenSource).enlightenMaps;
    if (maps.isEmpty) return;
    final slots = f.context.slots;
    for (var i = 0; i < maps.length; i++) {
      final m = maps[i];
      final name = _names.length > i ? _names[i] : _name(i);
      final spec = _specOf(name, m.width, m.height);
      if (_copies.length <= i) _grow(i);
      f.context
        ..target(name, spec)
        ..role(_roleOf(name), _copies[i].give(m.texels, m.version, slots));
      bySystem[m.system] = _textures[name] ?? _texture(name);
    }
  }

  // alloc-cold: a system index's ring, once
  void _grow(int i) {
    while (_copies.length <= i) {
      _copies.add(_MapCopies());
    }
  }
}

/// One map's ring of three copies of its texels.
final class _MapCopies {
  // alloc-cold: once per system index
  _MapCopies();

  final _blocks = List<Uint8List?>.filled(3, null);
  final _words = List<Int64List?>.filled(3, null);
  int _at = 0;

  /// The words of each texels object given, by the object. The sim's blocks
  /// come back, and their views with them.
  final _texelWords = HashMap<Uint8List, Int64List?>.identity();

  /// The source's version of the last copy's bytes, −1 for none.
  int _version = -1;

  /// [texels] in the ring: the last copy while it holds the same bytes,
  /// marked steady in [slots], else the next copy written, marked
  /// rewritten. A copy is written again three changes on at the soonest.
  /// The texels of the last copy's [version] are its bytes without a
  /// compare (EnlightenMap.version).
  Uint8List give(Uint8List texels, int version, FrameSlots? slots) {
    final last = _blocks[_at];
    if (last != null &&
        ((version >= 0 &&
                version == _version &&
                last.length == texels.length) ||
            _same(_words[_at]!, last, texels))) {
      _version = version;
      slots?.markSteady(last);
      return last;
    }
    _version = version;
    _at = (_at + 1) % 3;
    var b = _blocks[_at];
    if (b == null || b.length != texels.length) b = _fresh(texels.length);
    b.setAll(0, texels);
    slots?.markRewritten(b);
    return b;
  }

  // alloc-cold: a map's copy, once per size and turn
  Uint8List _fresh(int length) {
    final b = _blocks[_at] = Uint8List(length);
    _words[_at] = b.buffer.asInt64List(0, length >> 3);
    return b;
  }

  bool _same(Int64List words, Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    final w = _wordsOf(b);
    if (w == null) {
      for (var i = 0; i < a.length; i++) {
        if (a[i] != b[i]) return false;
      }
      return true;
    }
    for (var i = 0; i < w.length; i++) {
      if (words[i] != w[i]) return false;
    }
    for (var i = w.length << 3; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// [b]'s whole words, or null when [b] does not start on a word.
  Int64List? _wordsOf(Uint8List b) {
    final had = _texelWords[b];
    if (had != null || _texelWords.containsKey(b)) return had;
    return _newWords(b);
  }

  // alloc-cold: a sim block's texels seen for the first time
  Int64List? _newWords(Uint8List b) {
    if (_texelWords.length > 64) _texelWords.clear();
    return _texelWords[b] = b.offsetInBytes % 8 != 0
        ? null
        : b.buffer.asInt64List(b.offsetInBytes, b.length >> 3);
  }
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
